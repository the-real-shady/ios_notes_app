import unittest

from PIL import Image
from retry import PIXEL_LIMIT, reason, zoom


class RetryTests(unittest.TestCase):
    def test_inconsistent_square(self):
        for d, expected in [(16, None), (25, "inconsistent-square")]:
            answer = rf"x ^ {{ 2 }} = \frac {{ 9 }} {{ {d} }}   x = \frac {{3}}{{4}}"
            self.assertEqual(reason({"answer": answer, "output_tokens": 30}), expected)

    def test_only_flag_ambiguous_digits_with_context(self):
        for prefix, expected in [("", None), (r"\sigma=Q/S", "ambiguous-symbol")]:
            self.assertEqual(
                reason(
                    {
                        "answer": prefix + r"E=\frac{16}{2\varepsilon_0}",
                        "output_tokens": 20,
                    }
                ),
                expected,
            )

    def test_zoom(self):
        (small,) = zoom(Image.new("L", (250, 100)))
        self.assertEqual(small.size, (500, 200))
        parts = list(zoom(Image.new("L", (1300, 760))))
        self.assertEqual(len(parts), 2)
        for part in parts:
            self.assertLessEqual(part.width * part.height, PIXEL_LIMIT)
            self.assertGreater(part.width, 1300)
