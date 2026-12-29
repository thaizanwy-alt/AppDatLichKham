"""Offline engineering tests. Never open a patient file."""
import io
import unittest
from PIL import Image
from research_v3 import predict, preprocess
from inspect_v3_state import inspect


class ReconstructionTests(unittest.TestCase):
    def test_no_untrained_prediction(self):
        with self.assertRaisesRegex(ValueError, "MODEL_MISSING"):
            predict(None, b"")

    def test_reference_only(self):
        result = inspect()
        self.assertFalse(result["loaded"])
        self.assertFalse(result["inference_executed"])
        self.assertEqual(result["state_entries"], 244)

    def test_geometry_and_normalization(self):
        from torchvision import transforms
        buf = io.BytesIO()
        Image.new("RGB", (280, 224), (255, 0, 0)).save(buf, "PNG")
        x = preprocess(buf.getvalue(), transforms)
        self.assertEqual(tuple(x.shape), (1, 3, 224, 224))
        self.assertAlmostEqual(x[0, 0, 0, 0].item(), (123/255-.485)/.229, places=5)
        self.assertAlmostEqual(x[0, 0, 112, 112].item(), (1-.485)/.229, places=5)

    def test_invalid_shape(self):
        buf = io.BytesIO()
        Image.new("RGB", (12, 12)).save(buf, "PNG")
        with self.assertRaisesRegex(ValueError, "SYNTHETIC_ONLY"):
            preprocess(buf.getvalue(), None)
