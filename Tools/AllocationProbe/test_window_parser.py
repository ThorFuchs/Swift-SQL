"""Controls for rejecting corrupt allocation-window reports."""
import sys
from pathlib import Path
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from allocation_window import parse_window

VALID = ('SWIFT_SQL_WINDOW malloc=1 calloc=0 realloc=0 free=0 posix_memalign=0 '
         'malloc_nonnull=1 malloc_requested=7 calloc_nonnull=0 calloc_requested=0 '
         'realloc_nonnull=0 realloc_requested=0 posix_nonnull=0 posix_requested=0\n')


class WindowParserTests(unittest.TestCase):
    def test_valid(self):
        self.assertEqual(parse_window(VALID)['malloc_requested'], 7)

    def test_corrupt_reports_rejected(self):
        cases = ('', VALID + VALID, VALID.replace('malloc=1', 'malloc=bad'),
                 VALID.replace('malloc=1', 'malloc=0'),
                 VALID.replace('free=0', 'free=0 free=0'),
                 VALID.replace('calloc=0 ', ''))
        for report in cases:
            with self.subTest(report=report), self.assertRaises(RuntimeError):
                parse_window(report)


if __name__ == '__main__':
    unittest.main()
