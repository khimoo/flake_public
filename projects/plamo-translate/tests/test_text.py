import unittest

from plamo_paste.text import split_parts, unwrap


class TextTest(unittest.TestCase):
    def test_lines_of_a_pdf_paragraph_are_joined(self):
        self.assertEqual(unwrap(
            "Deeper neural networks are more difficult to train. We\n"
            "present a residual learning framework to ease the train-\n"
            "ing of networks that are substantially deeper than those\n"
            "ImageNet needs.\n"
            "\n"
            "The \ufb01rst result."
        ), "Deeper neural networks are more difficult to train. We present a residual learning framework to ease the "
           "training of networks that are substantially deeper than those ImageNet needs.\n\nThe first result.")

    def test_lines_of_a_list_stay(self):
        for text in (
            "How I learned to cook in 30 days\nWhy nobody talks about the new law",
            "- One item that is quite long, as here\n- Another item",
            "一行目です\n二行目です",
        ):
            self.assertEqual(unwrap(text), text)

    def test_parts_end_with_a_line_or_a_sentence(self):
        for text, parts in (
            ("Title\n\nIt works, e.g. here. We use Fig. 1. Ok.\nEnd", ["Title\n\nIt works, e.g. here. ", "We use Fig. 1. Ok.\nEnd"]),
            ("これは長めの一つ目の文章になっています。「はい。」と言った。終わり。", ["これは長めの一つ目の文章になっています。", "「はい。」と言った。終わり。"]),
        ):
            self.assertEqual(split_parts(text, 20), parts)


if __name__ == "__main__":
    unittest.main()
