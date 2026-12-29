import tempfile
import unittest
from pathlib import Path
from inspect_v3_state import inspect, select_state


class StateTest(unittest.TestCase):
    def test_refuse_unverified_bytes_before_load(self):
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / "invalid.bin"
            path.write_bytes(b"not a checkpoint")
            with self.assertRaisesRegex(ValueError, "BEST_SHA256"):
                inspect(path)

    def test_ambiguous_and_inexact_keys(self):
        for bad in [{"a": 1, "b": 2}, {}, {"x": {"a": 1}, "y": {"a": 1}}]:
            with self.subTest(bad=bad), self.assertRaisesRegex(ValueError, "KEYS"):
                select_state(bad, {"a": 1}, object)

    def test_tensor_contract(self):
        import torch
        ref = {"a": torch.zeros(2)}
        name, state = select_state({"model": ref}, ref, torch.Tensor)
        self.assertEqual(name, "model")
        self.assertIs(state, ref)
        for bad in (torch.zeros(3), torch.zeros(2).double(), torch.tensor([0., float("nan")])):
            with self.assertRaises(ValueError):
                select_state({"a": bad}, ref, torch.Tensor)
