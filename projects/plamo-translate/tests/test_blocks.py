import unittest

from plamo_paste.blocks import Line, join_lines


def texts(*lines):
    return [block.text for block in join_lines([Line(*box, text) for *box, text in lines])]


class BlocksTest(unittest.TestCase):
    def test_columns_stay_apart(self):
        self.assertEqual(texts(
            (0, 0, 300, 20, "Deep networks are hard to train. We pre-"), (320, 5, 620, 25, "When deeper networks start"),
            (0, 24, 300, 44, "sent a framework."), (320, 29, 620, 49, "converging, a problem appears."),
        ), ["Deep networks are hard to train. We present a framework.", "When deeper networks start converging, a problem appears."])

    def test_indent_and_heading_start_a_paragraph(self):
        self.assertEqual(texts(
            (100, 0, 180, 20, "Abstract"), (0, 24, 300, 44, "We present a residual framework for"),
            (0, 48, 180, 68, "deep networks."), (25, 72, 300, 92, "The depth is important."),
        ), ["Abstract", "We present a residual framework for deep networks.", "The depth is important."])

    def test_centered_capitals_are_one_sentence(self):
        self.assertEqual(texts(
            (20, 0, 180, 20, "OH, YEAH? THEN WHY"), (45, 24, 155, 44, "AM I STILL"), (60, 48, 140, 68, "HERE?"),
        ), ["Oh, yeah? Then why am I still here?"])
        self.assertEqual(texts(
            (0, 0, 180, 20, "YOU COULD HAVE GRADUATED"), (37, 21, 140, 41, "A LONG TIME AGO!"),
        ), ["You could have graduated a long time ago!"])

    def test_japanese_lines_join_without_a_space(self):
        self.assertEqual(texts((0, 0, 300, 20, "深いネットワークは訓練が難し"), (0, 24, 100, 44, "いです。")), ["深いネットワークは訓練が難しいです。"])


if __name__ == "__main__":
    unittest.main()
