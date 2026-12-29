import io
import unittest

from PIL import Image, ImageDraw
from skin_demo import decode


class QualityGate(unittest.TestCase):
    def test_decode(self):
        for size, details in [(64, True), (256, False), (256, True)]:
            blob = io.BytesIO()
            image = Image.new('RGB', (size, size), 'white')
            if details:
                ImageDraw.Draw(image).rectangle((1, 1, size//2, size//2), fill='black')
            image.save(blob, format='JPEG')
            if size == 256 and details:
                self.assertEqual(decode(blob.getvalue()).size, (256, 256))
            else:
                with self.assertRaises(ValueError):
                    decode(blob.getvalue())

    def test_invalid_data(self):
        with self.assertRaises(OSError):
            decode(b'not an image')
