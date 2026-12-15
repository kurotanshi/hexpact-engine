"""Run with python3 -m unittest discover -s tests -p test_cutout.py."""
import unittest

import numpy as np
from PIL import Image

from tests import engine_theme  # noqa: F401  (before any tool reads the theme)
from tools.cutout import cutout, fit, tile


class CutoutTest(unittest.TestCase):
    def test_key_and_restore(self):
        image = Image.new("RGB", (64, 64), "white")
        with self.assertRaises(ValueError):
            cutout(image)
        image.paste("navy", (18, 18, 58, 58))
        image.paste("white", (30, 30, 40, 40))
        self.assertEqual(cutout(image).getpixel((15, 15))[3], 0)
        restored = cutout(image, keep=((35, 35),))
        self.assertEqual(restored.getpixel((15, 15))[3], 255)
        self.assertEqual(fit(restored, (64, 64), 5, 4).getbbox()[3], 60)
        with self.assertRaises(ValueError):
            tile(restored, 1)

    def test_tile_board(self):
        # Exercise the actual converter without depending on an artist's sample folder.
        block = Image.new("RGBA", (192, 176), "navy")
        mask = np.asarray(tile(block, 0.2))[:, :, 3] > 0
        self.assertEqual(mask.shape, (88, 96))
        face = mask[:64] & mask[24:]
        self.assertEqual(face.sum(), 96 * 48)
        cover = np.zeros((208, 528), dtype=int)
        for row in range(4):
            for col in range(5):
                x, y = 96 * col + 48 * (row % 2), 48 * row
                cover[y:y+64, x:x+96] += face
        self.assertEqual(cover.max(), 1)
        self.assertEqual(cover[16:192, 48:480].min(), 1)
