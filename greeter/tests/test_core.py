"""Protocol and trust-boundary tests; no login service, passwords or PAM accessed."""
import json
import os
import struct
import tempfile
import unittest
from pathlib import Path
from types import SimpleNamespace
from pentad_greeter import ipc, policy

S=ipc.Session("wayland:hyprland.desktop","Hyprland",("/usr/bin/Hyprland",),("XDG_SESSION_TYPE=wayland",))
SUCCESS={"type":"success"}
AUTH_ERR={"type":"error","error_type":"auth_error","description":"sensitive server detail"}
ERROR={"type":"error","error_type":"error"}
def auth(style,message="Authentication"):
    return {"type":"auth_message","auth_message_type":style,"auth_message":message}

class ProtocolTests(unittest.TestCase):
    def setUp(self):
        self.sent=[];self.started=[];self.valid=True
        self.login=ipc.Login(self.sent.append,lambda:None,lambda u,s:self.valid,self.started.append)
        self.login.started=lambda u,s:self.started.append((u,s))
        self.login.connected()
    def begin(self):
        self.assertTrue(self.login.begin("demo",S))
        self.assertFalse(self.login.begin("demo",S))
        self.assertEqual(self.sent[-1],{"type":"create_session","username":"demo"})
    def test_fragmented_frames(self):
        f=ipc.Frames(); encoded=ipc.encode(auth("visible","Nämé"))
        self.assertEqual(f.feed(encoded[:2]),[])
        self.assertEqual(f.feed(encoded[2:9]),[])
        self.assertEqual(f.feed(encoded[9:]+ipc.encode(SUCCESS)),[auth("visible","Nämé"),SUCCESS])
    def test_malformed_frames(self):
        for body in (b'{"type":"success","type":"error"}',b'[]',b'\xff',b'{"a":'):
            with self.subTest(body=body),self.assertRaises(ipc.ProtocolError):
                ipc.Frames().feed(struct.pack("=I",len(body))+body)
        for size in (0,ipc.MAX_FRAME+1):
            with self.assertRaises(ipc.ProtocolError):
                ipc.Frames().feed(struct.pack("=I",size))
    def test_multi_prompt_flow(self):
        self.begin()
        self.login.receive(auth("visible","Account"))
        serial=self.login.prompt_serial
        self.assertFalse(self.login.answer("demo",serial-1))
        self.assertTrue(self.login.answer("demo",serial))
        self.login.receive(auth("secret","Password"))
        self.assertFalse(self.login.answer("x",serial))
        self.assertFalse(self.login.answer("",self.login.prompt_serial))
        self.assertFalse(self.login.answer("x\0",self.login.prompt_serial))
        self.assertTrue(self.login.answer("fixture-value",self.login.prompt_serial))
        self.assertEqual(self.sent[-1],{"type":"post_auth_message_response","response":"fixture-value"})
        self.login.receive(auth("info","Info"))
        self.assertTrue(self.login.answer(None,self.login.prompt_serial))
        self.assertEqual(self.sent[-1],{"type":"post_auth_message_response"})
        self.login.receive(auth("error","Try again"))
        self.assertTrue(self.login.answer(None,self.login.prompt_serial))
        self.assertEqual(self.started,[])
        self.login.receive(SUCCESS)
        self.assertEqual(self.sent[-1],{"type":"start_session","cmd":list(S.command),"env":list(S.environment)})
        self.assertEqual(self.started,[])
        self.login.receive(SUCCESS)
        self.assertEqual(self.started,[("demo",S)])
        self.assertFalse(self.login.begin("demo",S))
    def test_auth_failure_can_retry_after_cleanup(self):
        self.begin();self.login.receive(AUTH_ERR)
        self.assertEqual(self.sent[-1],{"type":"cancel_session"})
        self.login.receive(ERROR)
        self.assertEqual(self.login.state,"idle")
        self.assertNotIn("sensitive",self.login.notice)
        self.begin()
    def test_cancel_pending_success_cannot_launch(self):
        self.begin();self.assertTrue(self.login.cancel())
        self.assertEqual(self.sent[-1]["type"],"create_session")
        self.login.receive(SUCCESS)
        self.assertEqual(self.sent[-1],{"type":"cancel_session"})
        self.login.receive(SUCCESS)
        self.assertEqual(self.login.state,"idle")
        self.assertEqual(self.started,[])
    def test_cancel_failure_terminal(self):
        self.begin();self.login.receive(auth("secret"));self.login.cancel()
        self.login.receive(ERROR)
        self.assertEqual(self.login.state,"fatal")
        self.assertEqual(self.login.notice,"Login cleanup could not be confirmed.")
    def test_changed_session_blocks_launch(self):
        self.begin();self.valid=False;self.login.receive(SUCCESS)
        self.assertEqual(self.sent[-1]["type"],"cancel_session")
    def test_unknown_prompt_fails(self):
        self.begin()
        with self.assertRaises(ipc.ProtocolError):
            self.login.receive(auth("fancy"))
    def test_timeout_and_disconnect_are_terminal_and_clear_state(self):
        self.begin();self.login.fail()
        self.assertEqual((self.login.state,self.login.inflight,self.login.user,self.login.session),("fatal","","",None))
        self.assertEqual(self.login.notice,"Login service unavailable.")
        self.assertFalse(self.login.begin("demo",S))
    def test_pam_control_plaintext(self):
        self.assertEqual(ipc.prompt_text("Test\u202e\x1b\nOK"),"Test\nOK")
    def test_empty_only_opt_in(self):
        self.login.allow_empty=True;self.begin();self.login.receive(auth("secret"))
        self.assertTrue(self.login.answer("",self.login.prompt_serial))

class PolicyTests(unittest.TestCase):
    def setUp(self):
        self.tmp=tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup);self.root=Path(self.tmp.name).resolve();self.uid=os.getuid()
    def write(self,location,data,mode=0o644):
        p=self.root/location;p.parent.mkdir(parents=True,exist_ok=True);p.write_text(data);p.chmod(mode);return p
    def test_users_read_passwd_only(self):
        self.write("etc/passwd","root:x:0:0:Root:/root:/bin/bash\ndemo:x:1001:1000:Demo User,Fixture:/home/demo-fixture:/bin/bash\n"
                   "greeter:x:1002:1000:Greeter:/var/lib/greetd:/bin/bash\n"
                   "disabled:x:1003:1000:Disabled:/home/no:/usr/bin/nologin\n")
        self.assertEqual(policy.users(self.root,self.uid,1002),[policy.User("demo","Demo User",1001)])
    def session(self,name,cmd):
        return self.write("usr/share/wayland-sessions/"+name+".desktop",f"[Desktop Entry]\nType=Application\nName={name}\nExec={cmd}\nDesktopNames={name};\n")
    def test_trusted_session_selection(self):
        self.write("usr/bin/Hyprland","fixture",0o755)
        self.session("hyprland","Hyprland --config=/etc/hypr.conf")
        self.session("inject","Hyprland ; touch /tmp/x")
        self.session("userhome","/home/demo/evil")
        self.session("fieldcode","Hyprland %f")
        self.session("shell","/bin/sh -c whoami")
        x=self.session("writable","Hyprland");x.chmod(0o666)
        link=self.root/"usr/share/wayland-sessions/link.desktop";link.symlink_to(x)
        found=policy.sessions(self.root,self.uid)
        self.assertEqual(len(found),1)
        self.assertEqual(found[0].command,("/usr/bin/Hyprland","--config=/etc/hypr.conf"))
    def test_x11_session_requires_separate_x_server(self):
        self.write("usr/bin/Plasma","fixture",0o755)
        self.write("usr/share/xsessions/plasma.desktop","[Desktop Entry]\nType=Application\nName=Plasma\nExec=Plasma\n")
        self.assertEqual(policy.sessions(self.root,self.uid),[])
    def test_trusted_ancestor(self):
        p=self.write("etc/pentad-greeter/config", "x")
        p.parent.chmod(0o777)
        with self.assertRaises(policy.PolicyError):
            policy.read_text(p,self.root,self.uid)
    def test_admin_defaults_and_config(self):
        p=self.write("etc/pentad-greeter/greeter.toml",'[keyboard]\nlayout="de"\n[defaults]\nuser="demo"\nremember=false\n')
        c=policy.read_config(p,self.root,self.uid);self.assertEqual(c.physical_layout,"de");self.assertFalse(c.remember)
        self.assertEqual(policy.choose(["a","b"],"b","a",lambda x:x),"b")
    def test_bad_layout_wallpaper(self):
        for data in ('[keyboard]\nlayout="de,us"\n','[appearance]\nwallpaper="/home/somebody/private.jpg"\n'):
            p=self.write("etc/pentad-greeter/greeter.toml",data)
            with self.assertRaises(policy.PolicyError):
                policy.read_config(p,self.root,self.uid)
    def test_keymap_real_command_contract(self):
        calls=[]
        def fixture(argv,**kwargs):
            calls.append(argv);return SimpleNamespace(returncode=0,stdout=b"xkb_keymap { }")
        policy.validate_keymap(policy.Config(physical_layout="de"),fixture)
        self.assertEqual(calls[0][:9],["/usr/bin/xkbcli","compile-keymap","--rules","evdev","--model","pc105","--layout","de","--variant"])
        with self.assertRaises(policy.PolicyError):
            policy.validate_keymap(policy.Config(),lambda *a,**k:SimpleNamespace(returncode=1,stdout=b""))
    def test_remember_whitelist_atomic_permissions(self):
        p=self.root/"state";p.mkdir(mode=0o700)
        store=policy.Remember(p,self.uid,trusted_root=self.root,trusted_owner=self.uid)
        self.assertTrue(store.save("demo","wayland:x.desktop","dark"))
        self.assertEqual(store.read(),{"user":"demo","session":"wayland:x.desktop","scheme":"dark"})
        target=p/"choices.json";self.assertEqual(target.stat().st_mode&0o777,0o600)
        target.write_text(json.dumps({"user":"b","answer":"never read"}))
        self.assertEqual(store.read(),{"user":"b"})
        target.unlink();target.symlink_to(self.write("other","{}"))
        self.assertEqual(store.read(),{})
        self.assertFalse(store.save("a","b","light"))
    def test_mutable_parent_blocked(self):
        p=self.root/"parent/state";p.mkdir(parents=True,mode=0o700);p.parent.chmod(0o777)
        store=policy.Remember(p,self.uid,trusted_root=self.root,trusted_owner=self.uid)
        self.assertEqual(store.read(),{})
        self.assertFalse(store.save("a","b","dark"))
if __name__=="__main__": unittest.main()
