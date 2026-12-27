"""Exercise actual two-picture JPEG and ordinary JPEG with real ICC/EXIF metadata."""
import shutil
import sys
import tempfile
import unittest
from pathlib import Path

sys.path.append(str(Path(__file__).resolve().parents[2] / 'tools'))
from pentad_file_tool import execute
from pentad_tool_core import ToolError
from pentad_tool_image import _stamp

FIX = Path(__file__).resolve().parents[1] / 'fixtures' / 'image-geometry' / 'multipicture.jpg'
try:
    from PIL import Image, ImageCms
except ImportError:
    Image = None


def app(tag, payload):
    return bytes((0xff, tag)) + (len(payload) + 2).to_bytes(2, 'big') + payload


class MpoGeometry(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.dir = Path(tmp.name)

    def op(self, op, files, **options):
        return execute({'operation':'image.'+op, 'inputs':[f.as_uri() for f in files], 'options':options})

    def reject_all(self, src, err):
        opts = dict(x=1, y=2, cropWidth=9, cropHeight=8, sourceStamp=_stamp(src))
        for op, options in [('frame',{'preview':True}), ('crop',opts),
                            ('resize',{'size':'22'}), ('resize',{'size':'50%'}),
                            ('resize',dict(mode='fill',width=22,height=19)),
                            ('resize',dict(mode='fit',width=22,height=19))]:
            with self.subTest(op=op,options=options), self.assertRaisesRegex(ToolError,err):
                self.op(op,[src],**options)

    def test_real_mpo_name_does_not_change_guard(self):
        data = FIX.read_bytes()
        for suffix in ('.jpg','.jpeg','.mpo','.png','.bin'):
            src=self.dir/('images'+suffix); src.write_bytes(data)
            self.reject_all(src,'without losing frames')
            self.assertEqual(list(self.dir.iterdir()),[src]); self.assertEqual(src.read_bytes(),data)
            src.unlink()

    def test_invalid_headers_and_duplicate_or_truncated_mpf(self):
        src=self.dir/'bad.jpeg'; soi=b'\xff\xd8'
        still_prefix = FIX.read_bytes()[2:]
        for data in (soi + b'\xff\xe2\0\1', soi + b'\xff\xe2\xff\xffMPF\0',
                     soi + app(0xe2,b'MPF'), soi + app(0xe2,b'MPFx'), soi + app(0xe2,b'MP'), soi + b'\xff'*5000,
                     soi + b'\xff\xd9', soi + b'\xff\x00', soi + b'\xff\xda\0\x02'):
            src.write_bytes(data); self.reject_all(src,'JPEG header')
            self.assertEqual(list(self.dir.iterdir()),[src])
        # Leading ordinary APP2 (e.g. ICC), padded markers, and duplicate MPF.
        for data in (soi+app(0xe2,b'ICC_PROFILE\0\1\1')+still_prefix,
                     soi+b'\xff'*12+app(0xe2,b'MPF\0')+still_prefix):
            src.write_bytes(data); self.reject_all(src,'without losing frames')
            self.assertEqual(list(self.dir.iterdir()),[src])

    @unittest.skipUnless(Image, 'Pillow required to independently decode both MPO frames')
    def test_fixture_has_two_distinct_real_images(self):
        with Image.open(FIX) as im:
            self.assertEqual(im.n_frames,2); self.assertEqual(im.size,(42,28))
            r,g,b=im.convert('RGB').getpixel((5,5)); self.assertGreater(r-b,200)
            im.seek(1); r,g,b=im.convert('RGB').getpixel((5,5)); self.assertGreater(b-r,200)

    @unittest.skipUnless(shutil.which('magick'), 'ImageMagick required for rollback')
    def test_batch_rollback_after_good_output(self):
        import subprocess
        good=self.dir/'good.png'; src=self.dir/'motion.jpg'; src.write_bytes(FIX.read_bytes())
        subprocess.run(['magick','-size','48x36','xc:green',str(good)],check=True)
        before={p.name:p.read_bytes() for p in (src,good)}
        for options in (dict(size='22'),dict(size='50%'),dict(mode='fill',width=9,height=8),dict(mode='fit',width=9,height=8)):
            with self.assertRaisesRegex(ToolError,'without losing frames'): self.op('resize',[good,src],**options)
            self.assertEqual({p.name:p.read_bytes() for p in self.dir.iterdir()},before)

    @unittest.skipUnless(Image and shutil.which('magick'), 'Pillow and ImageMagick required for real ordinary JPEG export')
    def test_progressive_still_keeps_pixels_exif_and_icc_without_false_match(self):
        src=self.dir/'plain.jpg'; im=Image.new('RGB',(42,28),'red'); exif=im.getexif(); exif[274]=6; exif[315]='Fixture Attribution'
        icc=ImageCms.ImageCmsProfile(ImageCms.createProfile('sRGB')).tobytes()
        im.save(src,format='JPEG',progressive=True,exif=exif,icc_profile=icc,quality=95)
        data=src.read_bytes(); data=data[:2]+app(0xfe,b'MPF\0 text, not an index')+data[2:]; src.write_bytes(data)
        f=self.op('frame',[src],preview=True); self.assertEqual((f['width'],f['height']),(28,42))
        for op,options,expected in [('crop',dict(x=1,y=2,cropWidth=9,cropHeight=8,sourceStamp=f['sourceStamp']),(9,8)),
                                    ('resize',dict(mode='fill',width=9,height=8),(9,8)),
                                    ('resize',dict(mode='fit',width=9,height=8),(5,8)),
                                    ('resize',dict(size='21'),(14,21))]:
            with self.subTest(op=op,options=options):
                result=self.op(op,[src],**options); out=self.dir/result['outputs'][0]['name']
                with Image.open(out) as rendered:
                    self.assertEqual(rendered.size,expected)
                    self.assertEqual(rendered.getexif().get(315),'Fixture Attribution')
                    self.assertIn(rendered.getexif().get(274),(1,None)); self.assertEqual(rendered.info.get('icc_profile'),icc)
                self.assertEqual(src.read_bytes(),data)


if __name__=='__main__': unittest.main()
