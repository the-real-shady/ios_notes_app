import unittest

from crops import blocks
from PIL import Image, ImageDraw


class CropTests(unittest.TestCase):
    def test_blank_page(self):
        self.assertEqual(list(blocks(Image.new("L", (800, 1200), 255), [])), [])

    def test_crossing_formula(self):
        page = Image.new("L", (1200, 800), 255)
        draw = ImageDraw.Draw(page)
        for y in range(80, 750, 100):
            for x in (100, 660):
                draw.rectangle((x, y, x + 420, y + 20), fill=0)
        formula = (310, 320, 890, 460)
        draw.line((310, 390, 889, 390), fill=0, width=4)
        crops = list(blocks(page, [formula]))
        self.assertGreater(len(crops), 1)
        self.assertTrue(
            any(x <= 310 and y <= 320 and r >= 890 and b >= 460 for x, y, r, b in crops)
        )

    def test_line_tail_across_columns(self):
        page = Image.new("L", (1200, 800), 255)
        draw = ImageDraw.Draw(page)
        draw.rectangle((170, 15, 529, 50), fill=0)
        draw.rectangle((570, 15, 650, 50), fill=0)
        draw.rectangle((100, 300, 520, 720), fill=0)
        draw.rectangle((560, 300, 980, 720), fill=0)
        crops = list(blocks(page, []))
        self.assertTrue(any(x <= 170 and r >= 651 and y <= 15 for x, y, r, b in crops))
