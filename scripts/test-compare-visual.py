#!/usr/bin/env python3
import importlib.util
from pathlib import Path
import unittest
from PIL import Image

spec = importlib.util.spec_from_file_location("visual", Path(__file__).with_name("compare-visual.py"))
visual = importlib.util.module_from_spec(spec)
spec.loader.exec_module(visual)


class VisualComparisonTests(unittest.TestCase):
    def setUp(self):
        self.a = Image.new("RGB", (10, 10), (0, 0, 0))
        self.b = Image.new("RGB", (10, 10), (20, 20, 20))
        self.region = {"android": [0, 0, 10, 10], "mac": [0, 0, 10, 10]}

    def test_difference_and_mask(self):
        result, diff = visual.compare(self.a, self.b, self.region, [[0, 0, 5, 10]])
        self.assertEqual(result["pixels"], 50)
        self.assertEqual(result["mean_absolute_rgb"], 20)
        self.assertEqual(result["fraction_over_16"], 1)
        self.assertEqual(diff.getpixel((0, 0)), (0, 0, 0))
        self.assertEqual(diff.getpixel((9, 9)), (20, 20, 20))

    def test_invalid_regions(self):
        with self.assertRaises(ValueError):
            visual.compare(self.a, self.b, self.region, [[0, 0, 11, 10]])
        with self.assertRaises(ValueError):
            visual.compare(self.a, self.b, self.region, [[0, 0, 10, 10]])
        with self.assertRaises(ValueError):
            visual.compare(self.a, self.b, {"android": [0, 0, 10, 10], "mac": [1, 0, 10, 10]}, [])


if __name__ == "__main__":
    unittest.main()
