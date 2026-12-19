"""The article under "Read next": the one named, else the next older one, and never a page that isn't live."""
import pathlib
import sys
import unittest

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parents[1]))
import build


class ReadNext(unittest.TestCase):
    items = [{"slug": "a"}, {"slug": "b", "read_next": "a"}, {"slug": "c"}]

    def test_named(self):
        self.assertEqual(build.read_next(self.items[1], self.items)["slug"], "a")

    def test_else_next_older_and_round(self):
        self.assertEqual(build.read_next(self.items[0], self.items)["slug"], "b")
        self.assertEqual(build.read_next(self.items[2], self.items)["slug"], "a")

    def test_unknown_or_itself_stops_the_build(self):
        for wrong in ("draft", "c"):
            items = self.items[:2] + [{"slug": "c", "read_next": wrong}]
            with self.assertRaises(SystemExit):
                build.read_next(items[2], items)


if __name__ == "__main__":
    unittest.main()
