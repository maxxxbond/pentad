import io
import json
import os
import struct
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

from pentad_greeter import appearance as A,policy
from pentad_greeter import appearance_client as C

PIXELS=bytes([0,72,48,255])*12
META={"version":1,"palette":policy.DARK,"wallpaper":{"width":4,"height":3},"fill":"fit","tint":.22,"show_date":False,"clock_size":90,"card_radius":20}

class SnapshotTests(unittest.TestCase):
    def setUp(self):
        self.temp=tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.root=Path(self.temp.name).resolve()
        self.uid=os.getuid()
        folder=self.root/"var/lib/pentad-greeter"
        folder.mkdir(parents=True)
        self.store=A.SnapshotStore(folder/"appearance",root=self.root,owner=self.uid)
        self.config=self.root/"etc/pentad-greeter/greeter.toml"
        self.config.parent.mkdir(parents=True)
    def cfg(self,text):
        self.config.write_text(text)
        return policy.read_config(self.config,self.root,self.uid)
    def publish(self,meta=META,pixels=PIXELS):
        self.assertTrue(self.store.publish(meta,pixels))
    def test_roundtrip(self):
        body=A.encode_request(META,PIXELS)
        self.assertEqual(A.read_request(io.BytesIO(body)),(META,PIXELS))
        for bad in (body[:-1],body+b"x",b"WRONG"+body, A.MAGIC+struct.pack(">I",A.MAX_HEADER+1)):
            with self.assertRaises(policy.PolicyError):A.read_request(io.BytesIO(bad))
    def test_strict_metadata_and_pixel_bounds(self):
        for changes in ({"wallpaper":{"width":1921,"height":1}},{"wallpaper":{"width":True,"height":1}},
                        {"poweroff":True},{"avatar":"/etc/passwd"},{"command":["sh"]},{"version":True},
                        {"palette":{}},{"clock_size":1000},{"tint":float("nan")},{"fill":"arbitrary"}):
            with self.subTest(changes=changes),self.assertRaises(policy.PolicyError):
                A.encode_request(dict(META,**changes),PIXELS)
        with self.assertRaises(policy.PolicyError): A.encode_request(META,PIXELS+b"x")
        with self.assertRaises(policy.PolicyError): A.parse_json(b'{"version":1,"version":2}')
    def test_pixel_data_reencoded_and_root_owned_format(self):
        self.publish()
        meta,path=self.store.read();self.assertEqual(meta,META)
        self.assertEqual(Path(path).read_bytes(),A.canonical_png(4,3,PIXELS))
        self.assertEqual(Path(path).stat().st_mode&0o777,0o644)
        self.assertEqual(Path(path).parent.stat().st_mode&0o777,0o755)
        self.assertNotIn(str(self.root), (Path(path).parent/"snapshot.json").read_text())
    def test_admin_override_field_by_field(self):
        self.publish()
        auto=self.cfg("[keyboard]\nlayout='de'\n")
        self.assertEqual(auto.scheme,"synced");self.assertEqual(auto.fill,"fit")
        self.assertEqual(auto.clock_size,90);self.assertFalse(auto.show_date)
        self.assertEqual(auto.tint,.22);self.assertEqual(auto.card_radius,20)
        pinned=self.cfg('[appearance]\nscheme="light"\nwallpaper=""\ntint=0.1\n[display]\nclock_size=102\nshow_date=true\n[auth]\nallow_empty_response=false\n')
        self.assertEqual(pinned.scheme,"light");self.assertEqual(pinned.wallpaper,"")
        self.assertEqual(pinned.tint,.1);self.assertEqual(pinned.clock_size,102);self.assertTrue(pinned.show_date)
        self.assertFalse(pinned.allow_empty)
    def test_publish_failure_does_not_replace_pointer(self):
        self.publish();before=self.store.pointer()
        with patch.object(self.store,"replace_pointer",side_effect=OSError("simulated failure")):
            with self.assertRaises(OSError): self.store.publish(dict(META,fill="center"),PIXELS)
        self.assertEqual(self.store.pointer(),before)
        self.assertEqual(self.store.read()[0]["fill"],"fit")
        self.assertEqual([p.name for p in self.store.path.glob("gen-*")],[before["current"]])
    def test_rollback_atomic(self):
        self.publish();first=self.store.pointer()["current"]
        self.publish(dict(META,fill="center"))
        second=self.store.pointer()["current"]
        self.assertNotEqual(first,second)
        self.assertEqual(self.store.pointer()["previous"],first)
        self.assertTrue(self.store.rollback())
        self.assertEqual(self.store.pointer(),{"current":first,"previous":second})
        self.assertEqual(self.store.read()[0]["fill"],"fit")
        self.assertTrue(self.store.rollback());self.assertEqual(self.store.read()[0]["fill"],"center")
    def test_reject_unsafe_store_and_lock(self):
        other=self.root/"other";other.mkdir()
        self.store.path.symlink_to(other,target_is_directory=True)
        with self.assertRaises((OSError,ValueError)): self.store.publish(META,PIXELS)
        self.assertEqual(list(other.iterdir()),[])
        self.store.path.unlink();self.store.path.mkdir()
        target=other/"untouched";target.write_text("test")
        (self.store.path/".lock").symlink_to(target)
        with self.assertRaises((OSError,ValueError)): self.store.publish(META,PIXELS)
        self.assertEqual(target.read_text(),"test")
    def test_reject_untrusted_parent_and_owner(self):
        self.store.path.parent.chmod(0o777)
        with self.assertRaises(policy.PolicyError): self.store.publish(META,PIXELS)
        self.store.path.parent.chmod(0o755)
        wrong=A.SnapshotStore(self.store.path,root=self.root,owner=self.uid+1)
        with self.assertRaises(policy.PolicyError):wrong.publish(META,PIXELS)
    def test_corrupt_pointer_falls_back_to_admin_and_blocks_publish(self):
        self.publish()
        (self.store.path/"current.json").write_text('{"current":"../etc","previous":null}')
        self.assertEqual(self.store.read(),({},""))
        self.assertEqual(self.cfg('[appearance]\nscheme="light"\n').scheme,"light")
        with self.assertRaises(policy.PolicyError):self.store.publish(META,PIXELS)
    def test_cancelled_authorization_no_local_mutation(self):
        calls=[]
        class Result: returncode=126
        def fake(argv,**kwargs):calls.append((argv,kwargs));return Result()
        self.assertEqual(C.send_request("publish",A.encode_request(META,PIXELS),runner=fake),126)
        self.assertEqual(calls[0][0],[C.PKEXEC,C.HELPER,"publish"])
        self.assertNotIn("shell",calls[0][1])
        self.assertFalse(self.store.path.exists())
    def test_staged_partial_and_rollback_preserve_previous(self):
        self.publish()
        original=self.store.pointer()
        with patch.object(A,"write_new",side_effect=OSError("disk full")):
            with self.assertRaises(OSError):self.store.publish(META,PIXELS)
        self.assertEqual(self.store.pointer(),original)
        self.assertFalse(list(self.store.path.glob(".stage-*")))
    def test_palette_only_and_bounded_retention(self):
        for i in range(6):
            self.publish(dict(META,wallpaper=None,clock_size=90+i),b"")
        self.assertEqual(self.store.read()[1],"")
        self.assertLessEqual(len(list(self.store.path.glob("gen-*"))),3)
        self.assertTrue(self.store.rollback())
    def test_avatar_only_trusted_admin_snapshot(self):
        avatar=self.config.parent/"avatar.png"
        avatar.write_bytes(A.canonical_png(4,3,PIXELS))
        cfg=self.cfg(f'[appearance.avatars]\ndemo="{avatar}"\n')
        self.assertEqual(cfg.avatars,{"demo":str(avatar)})
        avatar.chmod(0o666)
        with self.assertRaises(policy.PolicyError):self.cfg(f'[appearance.avatars]\ndemo="{avatar}"\n')
        avatar.chmod(0o644);link=avatar.with_name("link.png");link.symlink_to(avatar)
        with self.assertRaises(policy.PolicyError):self.cfg(f'[appearance.avatars]\ndemo="{link}"\n')
    def test_client_rejects_nonregular_and_oversized_source(self):
        src=self.root/"source";src.write_bytes(b"012345")
        self.assertEqual(C.read_source(src,6),b"012345")
        with self.assertRaises(policy.PolicyError):C.read_source(src,5)
        link=self.root/"link";link.symlink_to(src)
        with self.assertRaises(OSError):C.read_source(link,10)
        fifo=self.root/"fifo";os.mkfifo(fifo)
        with self.assertRaises(policy.PolicyError):C.read_source(fifo,10)

if __name__=="__main__":unittest.main()
