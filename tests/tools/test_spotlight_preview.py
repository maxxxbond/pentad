import base64
import importlib.util
import json
import os
from pathlib import Path
import shutil
import struct
import subprocess
import sys
import tempfile
import unittest
from unittest.mock import mock_open, patch


ROOT = Path(__file__).resolve().parents[2]
HELPER = ROOT / 'tools' / 'pentad_shelf_preview.py'
SPEC = importlib.util.spec_from_file_location('shelf_preview', HELPER)
preview = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(preview)


@unittest.skipUnless(sys.platform == 'linux', 'Pentad uses Linux file descriptors and mountinfo')
class SpotlightPreview(unittest.TestCase):
    def setUp(self):
        scratch = tempfile.TemporaryDirectory()
        self.addCleanup(scratch.cleanup)
        self.here = Path(scratch.name).resolve()

    def run_job(self, uri, path=None):
        env = dict(os.environ, HOME=str(self.here), XDG_CACHE_HOME=str(self.here / 'cache'))
        if path is not None:
            env['PATH'] = path
        job = subprocess.run([sys.executable, '-I', str(HELPER)], input=json.dumps({'quickLook': uri}),
                             text=True, capture_output=True, timeout=6, env=env)
        self.assertEqual(job.returncode, 0, job.stderr)
        self.assertFalse((self.here / 'cache' / 'thumbnails').exists())
        return json.loads(job.stdout)

    def assert_preview(self, uri):
        result = self.run_job(uri)
        self.assertTrue(result['available'])
        self.assertTrue(result['image'].startswith('data:image/png;base64,'))
        image = base64.b64decode(result['image'].partition(',')[2], validate=True)
        self.assertEqual(image[:8], b'\x89PNG\r\n\x1a\n')
        self.assertLessEqual(max(struct.unpack('>II', image[16:24])), 768)

    @unittest.skipUnless(shutil.which('pdftoppm'), 'PDF renderer not installed')
    def test_pdf_page_and_missing_decoder(self):
        target = self.here / 'Q1 #3 %?.pdf'
        shutil.copyfile(ROOT / 'quickshell/tests/fixtures/shelf-preview.pdf', target)
        self.assert_preview(target.as_uri())
        self.assertEqual(self.run_job(target.as_uri(), path=''), {'available': True})

    @unittest.skipUnless(importlib.util.find_spec('gi'), 'PyGObject not installed')
    def test_picture(self):
        self.assert_preview((ROOT / 'quickshell/assets/wallpapers/dusk.jpg').as_uri())

    def test_large_deleted_and_malformed(self):
        item = self.here / 'gallery.jpg'
        item.write_bytes(b'not a picture')
        # A .jpg suffix does not make these bytes a supported image.
        self.assertEqual(self.run_job(item.as_uri()), {'available': True, 'reason': 'unsupported-format'})
        with item.open('wb') as stream:
            stream.truncate(64_000_000)
        self.assertEqual(self.run_job(item.as_uri()), {'available': True, 'reason': 'too-large'})
        item.unlink()
        self.assertEqual(self.run_job(item.as_uri()), {'available': False})

    def test_never_open_remote_links_fifos_or_directories(self):
        fifo, link, parent = (self.here / name for name in ['fifo.jpg', 'link.jpg', 'alias'])
        os.mkfifo(fifo)
        link.symlink_to(fifo)
        parent.symlink_to(self.here)
        for uri in [fifo.as_uri(), link.as_uri(), (parent / fifo.name).as_uri(), self.here.as_uri(),
                    'file://nas/share.jpg', 'file:////nas/share.jpg', 'smb://nas/share.jpg', 'file:///tmp/%00.jpg']:
            with self.subTest(uri=uri):
                self.assertEqual(self.run_job(uri), {'available': False})

    def test_offline_mount_rejected_before_touching_the_path(self):
        table = ('1 0 0:1 / / rw - ext4 /dev/sda rw\n'
                 '2 1 0:2 / /mnt/Drive\\040A rw - nfs4 host:/share rw\n'
                 '3 1 0:3 / /mnt/ssh rw - fuse.sshfs host:/share rw\n')
        with patch('builtins.open', mock_open(read_data=table)), patch.object(preview.os, 'open') as touch:
            for uri in ['file:///mnt/Drive%20A/q.pdf', 'file:///mnt/ssh/q.pdf']:
                with self.assertRaises(ValueError):
                    preview.local_source(uri)
            touch.assert_not_called()
            self.assertFalse(preview.remote_mount('/mnt/ssh-local/q.pdf'))
