"""Fake controllers, SDK codecs, and an isolated socketpair. No TCP listener or device."""
import copy
import os
import socket
import struct
import threading
import time
import sys
import tempfile
import unittest
from pathlib import Path
from types import SimpleNamespace as NS
from unittest.mock import MagicMock, patch

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "tools"))
import pentad_lighting as L


class Color:
    def __init__(self, value):
        self.red, self.green, self.blue = bytes.fromhex(value.lstrip("#"))

    @classmethod
    def fromHEX(cls, value):
        return cls(value)


class Device:
    def __init__(self, name="Keyboard", location="usb:1", flags=48, mode="Direct", kind=1):
        self.name = name
        self.metadata = NS(vendor="Fixture", serial="sample", location=location)
        self.type = NS(name="KEYBOARD")
        self.colors = [Color("aa3311"), Color("113355")]
        self.leds = [NS(name="LED 1",value=1), NS(name="LED 2",value=2)]
        self.zones = []
        self.data = NS(leds=self.leds,zones=self.zones)
        self.active_mode = 0
        self.modes = [NS(id=0, value=0, name=mode, flags=flags, speed=None, direction=None,
                         brightness_min=10, brightness_max=90, brightness=70, color_mode=kind,
                         colors=[Color("aa3311")] if kind == 2 else None)]
        self.calls = []
        self.ignore = False
        self.live = copy.deepcopy(self.colors)

    def show(self):
        self.calls.append("show")
        if not self.ignore:
            self.live = copy.deepcopy(self.colors)

    def set_mode(self, mode, save=False, force=False):
        assert not save and force
        self.calls.append("mode")
        if not self.ignore:
            self.modes = [mode]


class LegacyDevice(Device):
    def set_mode(self, mode, save=False):
        raise AssertionError("This device must never be given a forced mode update")


class Client:
    def __init__(self):
        self.devices = [Device(), Device("Mouse","usb:2",32)]
        self.updates = 0

    def update(self):
        self.updates += 1
        for d in self.devices:
            d.colors = copy.deepcopy(d.live)


class Lighting(unittest.TestCase):
    def setUp(self):
        self.folder = tempfile.TemporaryDirectory()
        self.addCleanup(self.folder.cleanup)
        self.journal = L.Journal(self.folder.name)
        self.client = Client()
        self.adapter = L.Adapter(self.client, Color)

    def runop(self, op="list", rows=(), **kw):
        return L.perform(self.adapter, self.journal,
                         dict(operation=op, targets={r["id"]:r["revision"] for r in rows}, **kw))["devices"]

    def test_list_does_not_send_and_unsupported_brightness_hidden(self):
        first, second = self.runop()
        self.assertTrue(first["mixed"])
        self.assertEqual((first["brightness"], second["brightness"]),(75,-1))
        self.assertFalse(any(d.calls for d in self.client.devices))
        self.assertEqual(self.journal.load(),{})

    def test_master_round_trip_exact_multicolor_and_identity_not_index(self):
        rows = self.runop()
        after = self.runop("off", rows)
        self.assertTrue(all(d["saved"] and not d["on"] for d in after))
        self.assertEqual(self.journal.path.stat().st_mode & 0o777, 0o600)
        self.client.devices.reverse()  # device enumeration is not identity
        restored = self.runop("restore", after)
        self.assertEqual(sorted(restored,key=lambda d:d["id"]), sorted(rows,key=lambda d:d["id"]))
        self.assertEqual(self.journal.load(),{})
        self.assertEqual([L.color(c) for c in self.client.devices[0].live],["#aa3311","#113355"])

    def test_no_touch_if_effect_or_unknown_physical_identity_or_duplicate(self):
        a,b = self.client.devices
        a.modes[0].name="Chase"; b.metadata.serial=b.metadata.location=""
        rows = self.runop()
        self.assertEqual([r["reason"] for r in rows],["effect","identity"])
        with self.assertRaisesRegex(L.LightingError,"changed"): self.runop("off", rows)
        self.client.devices=[Device(),Device()]
        self.assertTrue(all(not r["writable"] for r in self.runop()))
        self.assertFalse(any(d.calls for d in self.client.devices))

    def test_readonly_unmapped_mode_and_bad_color(self):
        self.client.devices[0].modes[0].flags=0
        a,b=self.runop()
        self.assertFalse(a["writable"])
        with self.assertRaisesRegex(L.LightingError,"bad-request"): self.runop("color",[b],color="none")
        with self.assertRaisesRegex(L.LightingError,"unsupported"): self.runop("brightness",[b],percent=20)

    def test_per_device_color_brightness_and_no_fake_dimming(self):
        a,b=self.runop()
        a2,b2=self.runop("color",[b],color="#eeeeaa")
        self.assertEqual(b2["color"],"#eeeeaa"); self.assertEqual(a,a2)
        a3,b3=self.runop("brightness",[a2],percent=25)
        self.assertEqual(a3["brightness"],25); self.assertEqual(b2,b3)
        self.assertEqual(self.client.devices[0].modes[0].brightness,30)
        self.assertEqual(self.client.devices[1].calls,["show"])

    def test_static_mode_specific_round_trip(self):
        self.client.devices=[Device(mode="Static", flags=64,kind=2)]
        old=self.runop();off=self.runop("off",old);new=self.runop("restore",off)
        self.assertEqual(new,old)
        self.assertEqual(self.client.devices[0].calls,["mode","mode"])

    def test_external_update_topology_and_brightness_guard(self):
        rows=self.runop(); self.client.devices[1].live[0]=Color("111100")
        with self.assertRaisesRegex(L.LightingError,"changed"): self.runop("off",rows)
        self.assertFalse(any(d.calls for d in self.client.devices))
        off,_=self.runop("off",self.runop()[:1])
        self.client.devices[0].leds.reverse()
        with self.assertRaisesRegex(L.LightingError,"changed"): self.runop("restore",[off])
        self.assertEqual(self.client.devices[0].calls,["show"])

    def test_readonly_brightness_is_still_a_restore_guard(self):
        self.client.devices = [LegacyDevice()]
        row = self.runop()[0]
        self.assertEqual(row["brightness"],-1)
        off = self.runop("off", [row])[0]
        self.assertEqual(self.journal.load()[row["id"]]["brightness"],[10,90,70])
        with self.assertRaisesRegex(L.LightingError,"held"):
            self.runop("brightness", [off], percent=25)
        self.client.devices[0].modes[0].brightness = 15
        fresh = self.runop()[0]
        self.assertFalse(fresh["writable"])
        with self.assertRaisesRegex(L.LightingError,"changed"):
            self.runop("restore",[fresh])
        self.assertEqual(self.client.devices[0].calls,["show"])

    def test_duplicate_led_names_with_distinct_values_and_ambiguous_leds(self):
        self.client.devices = [Device()]
        d = self.client.devices[0]
        d.leds[0].name = d.leds[1].name = "RGB"
        d.leds[0].value, d.leds[1].value = 41,99
        off = self.runop("off", self.runop())[0]
        d.leds.reverse()
        self.assertFalse(self.runop()[0]["writable"])
        with self.assertRaisesRegex(L.LightingError,"changed"):
            self.runop("restore",[off])
        self.assertEqual(d.calls,["show"])
        d.leds[0].value = d.leds[1].value
        ambiguous = self.runop()[0]
        self.assertFalse(ambiguous["writable"])
        self.assertFalse(ambiguous["revision"])

    def test_disconnect_and_externally_changed_after_mute_never_restore(self):
        off,_=self.runop("off",self.runop()[:1])
        dev=self.client.devices.pop(0)
        state=L.perform(self.adapter,self.journal,{"operation":"list"})
        self.assertEqual(state["missingSaved"],1)
        with self.assertRaisesRegex(L.LightingError,"changed"): self.runop("restore",[off])
        dev.live[0]=Color("ee0022"); self.client.devices.append(dev)
        row=self.runop()[-1]; self.assertFalse(row["writable"]); self.assertTrue(row["saved"])
        with self.assertRaisesRegex(L.LightingError,"changed"): self.runop("restore",[row])
        self.assertEqual(dev.calls,["show"])
        self.assertTrue(row["canRelease"])
        self.runop("release",[row])
        self.assertEqual(dev.calls,["show"])  # keeping the outside change is not a hardware write
        self.assertTrue(self.runop()[-1]["writable"])
        self.assertFalse(self.runop()[-1]["saved"])

    def test_no_success_for_unsupported_readback_and_recovery(self):
        self.client.devices[1].ignore=True
        with self.assertRaisesRegex(L.LightingError,"unconfirmed"): self.runop("off",self.runop())
        rows=self.runop(); self.assertTrue(all(r["saved"] for r in rows))
        self.client.devices[1].ignore=False
        restored=self.runop("restore",rows)  # second never changed; remove redundant intent
        self.assertTrue(all(r["on"] and not r["saved"] for r in restored))

    def test_corrupt_store_never_mutates_or_overwrites(self):
        self.journal.path.write_text("invalid");self.journal.path.chmod(0o600)
        with self.assertRaisesRegex(L.LightingError,"storage"): self.runop()
        self.assertEqual(self.journal.path.read_text(),"invalid")
        self.assertFalse(any(d.calls for d in self.client.devices))

    def test_state_not_writable_in_shared_runtime(self):
        with tempfile.TemporaryDirectory() as path:
            os.chmod(path,0o755)
            with self.assertRaisesRegex(L.LightingError,"storage"): L.Journal(path)

    def test_actual_sdk_serializer_if_installed_no_socket(self):
        try:
            from openrgb import orgb, utils as u
        except ImportError:
            self.skipTest("optional openrgb-python is not installed")
        mode = u.ModeData(0, "Direct", 1, u.ModeFlags.HAS_PER_LED_COLOR|u.ModeFlags.HAS_BRIGHTNESS,
                          None,None,0,100,None,None,None,75,None,u.ModeColors.PER_LED,None)
        packet = u.ControllerData("Keyboard",u.MetaData("Vendor","Keyboard","1","demo","fake:0"),
                                  u.DeviceType.KEYBOARD,[u.LEDData("LED0",0)],[],[mode],[u.RGBColor(255,1,16)],0)
        bus=MagicMock()
        bus.protocol_version=bus.version=bus._protocol_version=bus._version=bus.sdk_version=4
        dev=orgb.Device(packet,0,bus)
        # Reuse the actual SDK object and packet encoder with an inert in-memory sink.
        adapter=L.Adapter(NS(devices=[dev],update=lambda:None),u.RGBColor)
        old=adapter.inventory()[0][4]
        adapter.apply(dev,old,L.black(old))
        self.assertTrue(any("UPDATE" in str(c) and "LED" in str(c) for c in bus.send_header.call_args_list))
        bus.reset_mock()
        old=L.mode_info(dev)[0]
        if old["brightness"] is not None:
            adapter.apply(dev,old,dict(old,brightness=[0,100,20]))
            self.assertTrue(any("UPDATEMODE" in str(c) for c in bus.send_header.call_args_list))
            self.assertFalse(any("SAVEMODE" in str(c) for c in bus.send_header.call_args_list))


class FakeHeadless:
    """A Unix socketpair models the wire server; no listener, discovery, or hardware."""
    def __init__(self, utils, version=6, drop=None, notify=None, describe=None):
        self.u = utils
        self.version = version
        self.negotiated = None
        self.drop = drop
        self.notify = notify
        self.describe = describe
        self.frames=[]
        self.failure=None
        self.left,self.right = socket.socketpair()
        self.mode = utils.ModeData(0, "Direct", 1, utils.ModeFlags.HAS_PER_LED_COLOR|utils.ModeFlags.HAS_BRIGHTNESS,
                               None,None,0,100,None,None,None,75,None,utils.ModeColors.PER_LED,None)
        self.packet = utils.ControllerData("Keyboard",utils.MetaData("Vendor","Keyboard","1","demo","fake:0"),
                                      utils.DeviceType.KEYBOARD,[utils.LEDData("RGB",41),utils.LEDData("RGB",99)],
                                      [],[self.mode],[utils.RGBColor(255,1,16),utils.RGBColor(255,20,3)],0)

    def recv(self,n):
        data=bytearray()
        while len(data)<n:
            part=self.right.recv(n-len(data))
            if not part: return b""
            data+=part
        return bytes(data)

    def serve(self):
        try:
            while True:
                header=self.recv(16)
                if not header: break
                magic,index,code,size=struct.unpack("<4sIII",header)
                assert magic==b"ORGB" and index==0
                body=self.recv(size); self.frames.append((code,body))
                if code==self.drop or code in (150,200):  # headless does not reply to optional requests
                    continue
                if code==40:
                    self.negotiated=min(self.version,struct.unpack("<I",body)[0])
                    response=struct.pack("<I",self.version)
                elif code==50:
                    assert body==b"Pentad Lighting\0"; continue
                elif code==0:
                    response=struct.pack("<I",1)
                elif code==1:
                    assert struct.unpack("<I",body)==(self.negotiated,)
                    response=self.describe(self.negotiated) if self.describe else self.packet.pack(self.negotiated)
                elif code==1050:
                    n, count=struct.unpack_from("<IH",body)
                    assert n==len(body) and count==len(self.packet.leds)
                    self.packet.colors=[self.u.RGBColor(*body[j:j+3]) for j in range(6,n,4)]
                    continue
                elif code==1101:
                    n,i=struct.unpack_from("<II",body)
                    assert n==len(body) and i==0
                    self.mode=self.u.ModeData.unpack(iter(body[8:]),self.negotiated,0)
                    self.packet.modes=[self.mode]
                    continue
                else:
                    raise AssertionError(code)
                if self.notify==code:
                    self.right.sendall(struct.pack("<4sIII",b"ORGB",0,100,0))
                    self.notify=None
                frame=struct.pack("<4sIII",b"ORGB",0,code,len(response))+response
                # Deliberately split header/body boundaries to exercise exact reads.
                self.right.sendall(frame[:7]);self.right.sendall(frame[7:])
        except (BrokenPipeError, ConnectionResetError):
            pass
        except BaseException as exc:
            self.failure=exc
        finally:
            self.right.close()

    def __enter__(self):
        self.thread=threading.Thread(target=self.serve,daemon=True); self.thread.start()
        return self

    def connector(self, address, timeout):
        assert address==("127.0.0.1",6742) and timeout<=1.5
        return self.left

    def __exit__(self, *exc):
        self.left.close(); self.thread.join(1)
        if self.failure: raise self.failure
        assert not self.thread.is_alive()


class WireVerification(unittest.TestCase):
    def setUp(self):
        try:
            from openrgb import utils
        except ImportError:
            self.skipTest("optional openrgb-python is not installed")
        self.u=utils
        self.folder=tempfile.TemporaryDirectory()
        self.addCleanup(self.folder.cleanup)
        self.journal=L.Journal(self.folder.name)

    def test_headless_negotiation_fragmented_packets_exact_restore(self):
        original=None
        for version in (3,4,5,6):
            with self.subTest(version=version), FakeHeadless(self.u,version=version) as server:
                client=L.WireClient(self.u.ControllerData,connect=server.connector)
                adapter=L.Adapter(client,self.u.RGBColor)
                def perform(op,rows=(),**kwargs):
                    return L.perform(adapter,self.journal,dict(operation=op,targets={r["id"]:r["revision"] for r in rows},**kwargs))["devices"]
                original=perform("list")
                self.assertEqual(client.version,min(version,4))
                muted=perform("off",original)
                self.assertTrue(muted[0]["saved"] and not muted[0]["on"])
                self.assertEqual(perform("restore",muted),original)
                dimmed=perform("brightness", original,percent=20)
                self.assertEqual(dimmed[0]["brightness"],20)
                self.assertEqual([L.color(c) for c in server.packet.colors],["#ff0110","#ff1403"])
                codes=[c for c,_ in server.frames]
                self.assertNotIn(200,codes);self.assertNotIn(150,codes)
                self.assertIn(1050,codes);self.assertIn(1101,codes)
                client.disconnect()

    def test_real_wire_led_value_swap_blocks_restore(self):
        with FakeHeadless(self.u) as server:
            client=L.WireClient(self.u.ControllerData,connect=server.connector)
            adapter=L.Adapter(client,self.u.RGBColor)
            before=L.perform(adapter,self.journal,{"operation":"list"})["devices"][0]
            muted=L.perform(adapter,self.journal,{"operation":"off","targets":{before["id"]:before["revision"]}})["devices"][0]
            # Both LEDs are named RGB, but their SDK hardware values differ.
            server.packet.leds.reverse()
            changed=L.perform(adapter,self.journal,{"operation":"list"})["devices"][0]
            self.assertTrue(changed["saved"])
            self.assertFalse(changed["writable"])
            self.assertTrue(changed["canRelease"])
            with self.assertRaisesRegex(L.LightingError,"changed"):
                L.perform(adapter,self.journal,{"operation":"restore","targets":{muted["id"]:muted["revision"]}})
            self.assertEqual(len([1 for code,_ in server.frames if code==1050]),1)
            client.disconnect()

    @staticmethod
    def matrix_controller(version, *, height=1, width=2, matrix_length=16,
                          trailing=b"", color_count=2, terminate=True):
        """Independent wire fixture from the documented controller table.

        The dimensions are only integer fields. Even a very large declared height
        produces the same two-cell body: never construct a matrix from test input.
        """
        def string(value):
            return struct.pack("<H",len(value)+1)+value+b"\0"
        metadata = b"".join(string(x) for x in (b"Keyboard",b"Fixture",b"Device",b"1",b"123",b"fake:0"))
        mode = string(b"Direct") + struct.pack("<iI",1,32)
        mode += bytes(8 + (8 if version>=3 else 0) + 8 + 4 + (4 if version>=3 else 0))
        mode += struct.pack("<IIH",0,1,0)  # direction, per-LED color mode, no separate colors
        zones = struct.pack("<H",1) + string(b"Keys") + struct.pack("<IIIIHII",2,2,2,2,matrix_length,height,width)
        zones += struct.pack("<II",0,1)  # two entries, independently of the declared dimensions
        if version>=4:
            zones += struct.pack("<H",1) + string(b"Part") + struct.pack("<III",1,0,2)
        leds = struct.pack("<H",2) + string(b"RGB") + struct.pack("<I",41) + string(b"RGB") + struct.pack("<I",99)
        colors = struct.pack("<H",color_count) + bytes.fromhex("ff011000ff140300")
        body = struct.pack("<I",5) + metadata + struct.pack("<Hi",1,0) + mode + zones + leds + colors + trailing
        body = struct.pack("<I",len(body)+4)+body
        if not terminate:
            body=body.replace(b"Keyboard\0",b"Keyboardx",1)
        return body

    def test_valid_matrix_and_segment_layouts_all_supported_versions(self):
        for version in (1,2,3,4,5,6):
            with self.subTest(version=version), FakeHeadless(self.u,version=version,describe=self.matrix_controller) as server:
                client=L.WireClient(self.u.ControllerData,connect=server.connector)
                rows=L.Adapter(client,self.u.RGBColor).inventory()
                self.assertEqual(len(rows),1)
                self.assertIsNotNone(rows[0][4])
                raw=rows[0][3].data
                self.assertEqual(raw.zones[0].matrix_map,[[0,1]])
                self.assertEqual([led.value for led in raw.leds],[41,99])
                self.assertEqual(len(raw.zones[0].segments or []),1 if version>=4 else 0)
                client.disconnect()

    def test_malformed_controller_payloads_rejected_before_decoder(self):
        # Four extra bytes with both packet and controller lengths updated reproduce
        # the reviewer finding. Include malformed dimensions/lengths and a count.
        cases = {
            "trailing": {"trailing": bytes(4)},
            "huge_declared_height": {"height": 0x7fffffff},
            "zero_width": {"width": 0},
            "wrong_dimensions": {"height": 2, "width": 2},
            "short_matrix_length": {"matrix_length": 4},
            "wrong_matrix_length": {"matrix_length": 20},
            "truncated_colors": {"color_count": 3},
            "overlimit_declared_colors": {"color_count": 65535},
            "unterminated_name": {"terminate":False},
        }
        for name, options in cases.items():
            with self.subTest(name=name), FakeHeadless(self.u, describe=lambda v:self.matrix_controller(v,**options)) as server:
                guard=MagicMock()
                guard.unpack.side_effect=AssertionError("Malformed payload reached third-party parser")
                client=L.WireClient(guard,connect=server.connector)
                with self.assertRaisesRegex(L.WireError,"unreadable"):
                    client.update()
                guard.unpack.assert_not_called()
                self.assertEqual(client.devices,[])
                self.assertNotIn(1050,[code for code,_ in server.frames])
                client.disconnect()

    def test_silent_server_deadline_and_topology_change_abort(self):
        started=time.monotonic()
        with FakeHeadless(self.u,drop=40) as server:
            with self.assertRaises(TimeoutError):
                L.WireClient(self.u.ControllerData,connect=server.connector,budget=.12)
        self.assertLess(time.monotonic()-started,.8)
        with FakeHeadless(self.u,notify=1) as server:
            client=L.WireClient(self.u.ControllerData,connect=server.connector)
            with self.assertRaisesRegex(L.WireError,"changed"):
                client.update()
            self.assertNotIn(1050,[c for c,_ in server.frames])
            client.disconnect()
