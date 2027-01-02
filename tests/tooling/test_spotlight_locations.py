"""Saved local references use metadata and a single typed reveal method, never open/run."""
import os
import sys
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch
sys.path.insert(0,str(Path(__file__).resolve().parents[2]/'tools'))
import pentad_spotlight as s


class SavedLocationTest(unittest.TestCase):
    def test_strict_canonical_uri(self):
        for uri in ['file:///','file:////tmp/x','file://host/a','file://localhost/tmp/a','https://x/a','file:///tmp/%2Fetc',
                    'file:///tmp/%2e%2e/a','file:///tmp/../a','file:///tmp//a','file:///tmp/a/','file:///tmp/a%00',
                    'file:///tmp/%E2%80%AE','file:///tmp/%FF','file:///tmp/a%','file:///tmp/a?secret','file:///tmp/a#x',
                    'file:///tmp/a b','file:///tmp/%5c','file:///tmp/%2F','file:///tmp/%61']:
            self.assertIsNone(s.saved_location_path(uri),uri)
        self.assertEqual(s.saved_location_path("file:///tmp/%D0%BA%D1%81%20-%20a%25%3F%23%2C.txt"),'/tmp/кс - a%?#,.txt')
        self.assertEqual(s.saved_location_path("file:///tmp/a!'()"),"/tmp/a!'()")
    def test_kind_symlink_and_metadata_only(self):
        with tempfile.TemporaryDirectory() as tmp:
            root=Path(tmp);file=root/'-кс x%?#,.desktop';file.write_text('fixture not executed');file.chmod(0o700)
            folder=root/'some folder';folder.mkdir(); symlink=root/'link';symlink.symlink_to(file)
            fifo=root/'pipe';os.mkfifo(fifo)
            # Path.as_uri escapes all non-unreserved punctuation, same as our example.
            with patch.object(s,'show_saved_location',return_value=True) as adapter:
                for kind,path in [('reveal-file',file),('reveal-folder',folder)]:
                    result=s.handle({'operation':'reveal-saved-location','kind':kind,'uri':path.as_uri()},root/'unused','')
                    self.assertTrue(result['ok'])
                self.assertEqual([x.args[0] for x in adapter.call_args_list],[file.as_uri(),folder.as_uri()])
                adapter.reset_mock()
                for kind,path in [('reveal-folder',file),('reveal-file',folder),('reveal-file',symlink),('reveal-file',fifo),('reveal-file',root/'missing')]:
                    self.assertEqual(s.reveal_saved_location(kind,path.as_uri()),{'ok':False,'reason':'location-unavailable'})
                self.assertEqual(s.reveal_saved_location('open',file.as_uri()),{'ok':False,'reason':'invalid-location'})
                self.assertEqual(s.reveal_saved_location('reveal-file','http://example.test/a'),{'ok':False,'reason':'invalid-location'})
                self.assertEqual(adapter.call_count,0)
                self.assertFalse((root/'unused').exists())
            with patch.object(s,'show_saved_location',return_value=False) as adapter:
                self.assertEqual(s.reveal_saved_location('reveal-file',file.as_uri()),{'ok':False,'reason':'file-manager-unavailable'})
                adapter.assert_called_once_with(file.as_uri())
    def test_no_session_no_spawn(self):
        with patch.dict(os.environ,{},clear=True),patch.object(s.subprocess,'run') as command,patch.object(s.subprocess,'Popen') as spawn:
            self.assertFalse(s.show_saved_location('file:///tmp/a'))
            command.assert_not_called();spawn.assert_not_called()

if __name__=='__main__':unittest.main()
