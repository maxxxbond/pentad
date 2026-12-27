"""Real ImageMagick I/O, source protection, and orientation for the Image converter."""
import os
import shutil
import sys
import tempfile
import unittest
from pathlib import Path

sys.path.append(str(Path(__file__).resolve().parents[2] / 'tools'))
from pentad_file_tool import execute
from pentad_tool_core import ToolError

try:
    from PIL import Image, ImageChops, ImageOps
except ImportError:
    Image = None


@unittest.skipUnless(Image and shutil.which('magick'), 'Pillow and ImageMagick required')
class ImageGeometry(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name)
        self.source = self.root / 'proof.png'
        im = Image.new('RGBA', (120, 80))
        im.putdata([(x * 2, y * 3, 45, 70 + x % 140) for y in range(80) for x in range(120)])
        im.save(self.source)
        self.original = self.source.read_bytes()

    def op(self, op, files=None, **options):
        return execute({'operation':'image.' + op, 'inputs':[f.as_uri() for f in files or [self.source]], 'options':options})

    def output(self, result):
        return Image.open(self.root / result['outputs'][0]['name'])

    def test_custom_quick_sizes_fit_fill_and_no_upscale(self):
        cases = [({'size':'73'}, (73,49)), ({'size':'50%'}, (60,40)), ({'size':2000}, (120,80)),
                 ({'mode':'fit','width':55,'height':61}, (55,37)), ({'mode':'fill','width':55,'height':55}, (55,55)),
                 ({'mode':'fill','width':2000,'height':2000}, (80,80)), ({'mode':'fill','width':1,'height':800}, (1,80))]
        for options,size in cases:
            with self.subTest(options=options), self.output(self.op('resize', **options)) as img:
                self.assertEqual(img.size,size)
                self.assertIn('A',img.convert('RGBA').getbands())
                self.assertLess(img.convert('RGBA').getpixel((0,0))[3],255)
        self.assertEqual(self.source.read_bytes(),self.original)

    def test_crop_and_shrink_preserve_pixels_alpha_orientation_no_overwrites(self):
        f = self.op('frame', preview=True)
        self.assertTrue(f['preview'].startswith('data:image/jpeg;base64,'))
        self.assertFalse(f['outputs'])
        o = dict(x=17, y=11, cropWidth=64, cropHeight=48, sourceStamp=f['sourceStamp'])
        with Image.open(self.source) as im: expected = im.crop((17,11,81,59))
        with self.output(self.op('crop', **o)) as out:
            self.assertEqual(out.size,(64,48)); self.assertEqual(out.convert('RGBA').tobytes(),expected.tobytes())
        with self.output(self.op('crop', outputSize='31', **o)) as out: self.assertEqual(out.size,(31,23))
        with self.output(self.op('crop', outputSize='999', **o)) as out: self.assertEqual(out.size,(64,48))
        self.assertEqual(sorted(p.name for p in self.root.glob('*crop*')),['proof-crop (2).png','proof-crop (3).png','proof-crop.png'])
        self.assertEqual(self.source.read_bytes(),self.original)
        # Compare actual pixels, not just transposed dimensions. Use high-quality JPEG with real EXIF orientation.
        for orientation in (2,3,4,5,6,7,8):
            src=self.root / f'orient{orientation}.jpg'
            with Image.open(self.source) as im:
                exif=im.getexif(); exif[274]=orientation
                im.convert('RGB').save(src,quality=100,subsampling=0,exif=exif)
            with Image.open(src) as orig: exp=ImageOps.exif_transpose(orig).crop((10,20,30,55)).convert('RGB')
            f=self.op('frame',[src]); self.assertEqual((f['width'],f['height']), (80,120) if orientation>=5 else (120,80))
            with self.output(self.op('crop',[src], x=10,y=20,cropWidth=20,cropHeight=35,sourceStamp=f['sourceStamp'])) as out:
                diff=ImageChops.difference(out.convert('RGB'),exp).getextrema()
                self.assertEqual(out.size,exp.size); self.assertLessEqual(max(v[1] for v in diff),6,orientation)
                self.assertIn(out.getexif().get(274), (None,1))

    def test_invalid_stale_batch_cancel(self):
        f=self.op('frame'); o=dict(x=0,y=0,cropWidth=10,cropHeight=10,sourceStamp=f['sourceStamp'])
        for bad in [dict(x=-1),dict(cropWidth=0),dict(cropWidth=121),dict(sourceStamp='stale'),dict(outputSize='1x2')]:
            with self.subTest(bad=bad), self.assertRaises(ToolError): self.op('crop', **dict(o,**bad))
        for bad in ('',0,-2,True,3.8,'640x480!',32769):
            with self.subTest(bad=bad), self.assertRaises(ToolError): self.op('resize',size=bad)
        with self.assertRaises(ToolError): self.op('crop',[self.source,self.source],**o)
        with self.assertRaises(ToolError): self.op('resize', mode='fill',width=56,height=0)
        os.utime(self.source, ns=(self.source.stat().st_atime_ns,self.source.stat().st_mtime_ns+10000000))
        with self.assertRaisesRegex(ToolError,'changed'): self.op('crop',**o)
        # A cancelled scope is never allowed to publish.
        from pentad_tool_core import CancelScope, Cancelled, bind_scope
        scope=CancelScope(); scope.cancel()
        with bind_scope(scope), self.assertRaises(Cancelled): self.op('resize', size=45)
        self.assertEqual(self.source.read_bytes(),self.original)
        self.assertEqual(list(self.root.iterdir()),[self.source])

    def test_apng_cannot_be_flattened_silently_by_a_first_frame_only_coder(self):
        # Both are real animated PNGs, including the everyday .png extension.
        first, second = Image.new('RGBA',(120,85),'red'), Image.new('RGBA',(120,85),'blue')
        for suffix in ('.png','.apng'):
            path=self.root / ('motion'+suffix)
            first.save(path, format='PNG', save_all=True, append_images=[second], duration=240, loop=0)
            original=path.read_bytes()
            with Image.open(path) as src: self.assertEqual(src.n_frames,2)
            stat=path.stat()
            stamp=f'{stat.st_dev}:{stat.st_ino}:{stat.st_size}:{stat.st_mtime_ns}:{stat.st_ctime_ns}'
            for op, files, options in [
                ('frame',[path],{'preview':True}),
                ('crop',[path],dict(x=2,y=3,cropWidth=22,cropHeight=19,sourceStamp=stamp)),
                ('resize',[self.source,path],dict(mode='fill',width=22,height=19)),
                ('resize',[path],dict(mode='fit',width=22,height=19)),
                ('resize',[path],dict(size='40')),
            ]:
                with self.subTest(suffix=suffix,op=op,options=options), self.assertRaisesRegex(ToolError,'without losing frames'):
                    self.op(op,files,**options)
            self.assertEqual(path.read_bytes(),original)
            self.assertEqual(self.source.read_bytes(),self.original)
            self.assertFalse(any('crop' in f.name or 'fill-' in f.name or 'fit-' in f.name or f.name.startswith('.pentad-tool-') for f in self.root.iterdir()))

    def test_malformed_png_header_stops_before_decoder_or_output(self):
        path=self.root/'malformed.dat'
        path.write_bytes(b'\x89PNG\r\n\x1a\n'+b'\xff\xff\xff\xffIHDR')
        with self.assertRaisesRegex(ToolError, 'PNG header'): self.op('frame',[path],preview=True)
        self.assertEqual(sorted(self.root.iterdir()),sorted([path,self.source]))

    def test_animation_rejected_for_crop_preparation_and_batch_fill_rolls_back(self):
        a,b=Image.new('RGB',(16,16),'red'),Image.new('RGB',(16,16),'blue'); gif=self.root/'loop.gif'
        a.save(gif,save_all=True,append_images=[b],duration=100,loop=0)
        with self.assertRaisesRegex(ToolError,'single still'): self.op('frame',[gif],preview=True)
        with self.assertRaisesRegex(ToolError,'single still'): self.op('resize',[self.source,gif],mode='fill',width=32,height=32)
        self.assertEqual(sorted(self.root.iterdir()),sorted([self.source,gif]))

if __name__ == '__main__':
    unittest.main()
