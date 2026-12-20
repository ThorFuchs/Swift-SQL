"""Controls that native FTS5 option checks reject changed behaviors."""
import sys
from pathlib import Path
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from sqlite_oracle import verify_fts5_options


class FTS5OracleControls(unittest.TestCase):
    def test_phrase_restriction_detects_wrong_detail(self):
        with self.assertRaisesRegex(AssertionError, 'expected FTS5 option error did not occur'):
            verify_fts5_options('CREATE VIRTUAL TABLE fts_options USING fts5(title, body, detail=full, columnsize=1)', [],
                                {'detail': 'column', 'columnSize': True})

    def test_columnsize_shadow_table_detects_wrong_setting(self):
        with self.assertRaisesRegex(AssertionError, 'columnsize shadow table differs'):
            verify_fts5_options('CREATE VIRTUAL TABLE fts_options USING fts5(title, body, detail=full, columnsize=1)', [],
                                {'detail': 'full', 'columnSize': False})

    def test_column_restriction_detects_wrong_detail(self):
        with self.assertRaisesRegex(AssertionError, 'expected FTS5 option error did not occur'):
            verify_fts5_options('CREATE VIRTUAL TABLE fts_options USING fts5(title, body, detail=column, columnsize=0)', [],
                                {'detail': 'none', 'columnSize': False})


if __name__ == '__main__':
    unittest.main()
