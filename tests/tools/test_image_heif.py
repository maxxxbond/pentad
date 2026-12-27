"""HEIF's primary still is not proof of a single frame: exercise actual file operations."""
import shutil
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

sys.path.append(str(Path(__file__).resolve().parents[2] / 'tools'))
from pentad_file_tool import execute
from pentad_tool_core import ToolError
from pentad_tool_heif import check_heif
from pentad_tool_image import _stamp

FIX = Path(__file__).resolve().parents[1] / 'fixtures' / 'image-geometry'


def box(tag, data):
    return (len(data) + 8).to_bytes(4, 'big') + tag + data


class HeifGeometry(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.dir = Path(tmp.name)

    def op(self, op, files, **options):
        return execute({'operation': 'image.' + op, 'inputs': [p.as_uri() for p in files], 'options': options})

    def test_collection_and_timed_hevc_or_av1_are_never_flattened(self):
        for name in ('animated.avif', 'sequence-poster.heic', 'collection.heic'):
            data = (FIX / name).read_bytes()
            for ext in (Path(name).suffix, '.png', '.jpeg'):
                src = self.dir / ('input' + ext)
                src.write_bytes(data)
                for op, options in [('frame', {'preview': True}), ('resize', {'size': '50%'}),
                                    ('resize', {'mode': 'fit', 'width': 8, 'height': 9}),
                                    ('resize', {'mode': 'fill', 'width': 8, 'height': 9}),
                                    ('crop', dict(x=1, y=2, cropWidth=8, cropHeight=9, sourceStamp=_stamp(src)))]:
                    with self.subTest(name=name, ext=ext, op=op), self.assertRaisesRegex(ToolError, 'without losing frames'):
                        self.op(op, [src], **options)
                self.assertEqual(list(self.dir.iterdir()), [src])
                self.assertEqual(src.read_bytes(), data)
                src.unlink()

    def test_sequence_signal_survives_missing_or_misleading_brand_and_padding(self):
        data = (FIX/'animated.avif').read_bytes()
        # Removing the sequence brands must not hide a real movie track; an ftyp
        # box need not be the first bytes we see. Field match, never payload search.
        for source in (data.replace(b'avis', b'avif').replace(b'msf1', b'mif1'),
                       box(b'free', bytes(1200)) + data,
                       (FIX/'alpha.avif').read_bytes().replace(b'miaf', b'msf1')):
            src = self.dir/'slot.bin'; src.write_bytes(source)
            with self.assertRaisesRegex(ToolError, 'without losing frames'):
                self.op('frame', [src])
        src.write_bytes(box(b'free', b'moov avis msf1') + (FIX/'alpha.avif').read_bytes())
        self.assertTrue(check_heif(src))

    def test_box_bounds_limits_and_ambiguous_containers(self):
        src = self.dir/'slot.jpg'
        still = (FIX/'alpha.avif').read_bytes()
        for data in (b'\0\0\0\1ftyp'+(2**62).to_bytes(8,'big'),
                     b'\0\0\0\x04ftyp', box(b'ftyp', b'avif'+bytes(4)),
                     still[:-5], box(b'free', b'')*1024+still,
                     still.replace(b'auxl',b'xxxx'), still.replace(b'pitm',b'xxxx')):
            src.write_bytes(data)
            with self.assertRaises(ToolError): self.op('resize',[src],size='9')
            self.assertEqual(list(self.dir.iterdir()), [src])

    def test_static_primary_and_alpha_auxiliary_are_not_two_frames(self):
        for name in ('alpha.avif', 'still.heic'):
            self.assertTrue(check_heif(FIX/name))

    @unittest.skipUnless(shutil.which('magick'), 'ImageMagick is required for export')
    def test_decodable_stills_export_selected_pixels_and_alpha_or_report_missing_writer(self):
        coders = subprocess.check_output(['magick','-list','format'], text=True)
        checked = 0
        for name, fmt in [('still.heic','HEIC'), ('alpha.avif','AVIF')]:
            mode = next((fields[2] for line in coders.splitlines()
                         if len(fields := line.split()) > 2 and fields[0].rstrip('*') == fmt), '')
            if 'r' not in mode:
                continue
            checked += 1
            for ext in ('.png', Path(name).suffix):
                src = self.dir/('still'+ext)
                data = (FIX/name).read_bytes(); src.write_bytes(data)
                frame = self.op('frame', [src], preview=True)
                self.assertEqual((frame['width'], frame['height']), (16, 16))
                options = dict(x=1, y=2, cropWidth=8, cropHeight=7, sourceStamp=frame['sourceStamp'])
                if ext != '.png' and 'w' not in mode:
                    with self.assertRaises(ToolError): self.op('crop', [src], **options)
                else:
                    result = self.op('crop', [src], **options)
                    out = self.dir/result['outputs'][0]['name']
                    if ext != '.png': self.assertTrue(check_heif(out))
                    decoded = subprocess.check_output(['magick', str(out), '-format','%m %w %h %[fx:a]','info:'],text=True).split()
                    self.assertEqual(decoded[:3], ['PNG' if ext == '.png' else fmt, '8', '7'])
                    if fmt == 'AVIF': self.assertAlmostEqual(float(decoded[3]),135/255,delta=.025)
                    out.unlink()
                self.assertEqual(list(self.dir.iterdir()), [src]); self.assertEqual(src.read_bytes(),data)
                src.unlink()
        if not checked: self.skipTest('No HEIF/AVIF still decoder present')

    @unittest.skipUnless(shutil.which('magick'), 'ImageMagick is required for edit/rollback')
    def test_mixed_batch_rolls_back_first_export_and_preserves_every_original(self):
        good = self.dir/'ordinary.png'
        subprocess.run(['magick', '-size', '16x16', 'xc:green', str(good)], check=True)
        src = self.dir/'motion.png'
        for name in ('animated.avif', 'sequence-poster.heic', 'collection.heic'):
            src.write_bytes((FIX/name).read_bytes())
            for options in (dict(mode='fill',width=8,height=8), dict(mode='fit',width=8,height=8), dict(size=8)):
                before = {p.name:p.read_bytes() for p in (src, good)}
                with self.assertRaisesRegex(ToolError, 'without losing frames'):
                    self.op('resize', [good, src], **options)
                self.assertEqual({p.name:p.read_bytes() for p in self.dir.iterdir()}, before)


if __name__ == '__main__':
    unittest.main()
