import unittest

from Reference.rewrap_markdown import rewrap


class TaskListTests(unittest.TestCase):
    def test_issue_9(self):
        first = "- [x] cloud users stay signed in on their first page load after the hub address move, fix is in"
        second = "this release; don't release yed95 without it (CNG 2026-12-16)."
        source = first + "\n      " + second + "\n"
        joined = first + " " + second + "\n"
        self.assertEqual(rewrap(source, 0), joined)
        self.assertEqual(rewrap(source, 72), rewrap(joined, 72))

    def test_continuation_columns(self):
        for marker in ("[ ]", "[x]", "[X]", "[-]"):
            with self.subTest(marker=marker):
                first = f"- {marker} one"
                self.assertEqual(rewrap(first + "\n      two\n  three\n      four\n", 0),
                                 first + " two three four\n")

    def test_nested_and_quoted(self):
        source = "> - parent\n>   1. [ ] one\n>          two\n"
        self.assertEqual(rewrap(source, 0), "> - parent\n>   1. [ ] one two\n")

    def test_preserve_block_boundaries(self):
        for source in (
            "- ordinary\n      code\n",
            "- [x] done\n\n      code\n",
            "- [ ] task\n      - child\n",
            "- [x] task\n  - child\n      - grandchild\n",
            "- [x] task\n  ```\n      code\n  ```\n",
        ):
            with self.subTest(source=source):
                self.assertEqual(rewrap(source, 0), source)
