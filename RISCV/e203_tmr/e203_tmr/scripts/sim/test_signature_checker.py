#!/usr/bin/env python3
"""Negative checks for the independent architectural signature oracle."""
from pathlib import Path
import tempfile
import unittest
from check_signature import check_signature


class SignatureCheckerTest(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name)
        self.actual = self.root / 'actual.sig'
        self.expected = self.root / 'expected.reference'
        self.bounds = self.root / 'bounds.signature'
        self.expected.write_text('12345678\nabcdef01\n')
        self.bounds.write_text('80001000 80001008\n')
        self.good = ['80001000 12345678 12345678 12345678',
                     '80001004 abcdef01 abcdef01 abcdef01']

    def verify(self, rows):
        self.actual.write_text('\n'.join(rows) + '\n')
        return check_signature(self.actual, self.expected, self.bounds)

    def test_all_copies_match(self):
        self.assertEqual(self.verify(self.good), 2)

    def test_one_copy_wrong(self):
        with self.assertRaisesRegex(ValueError, 'copy 1'):
            self.verify(['80001000 12345678 12345679 12345678', self.good[1]])

    def test_all_copies_agree_but_wrong(self):
        with self.assertRaises(ValueError):
            self.verify(['80001000 00000000 00000000 00000000', self.good[1]])

    def test_unknown_bits(self):
        with self.assertRaisesRegex(ValueError, 'X/Z'):
            self.verify(['80001000 xxxxxxxx 12345678 12345678', self.good[1]])

    def test_truncated_or_empty(self):
        for rows in [[], self.good[:1]]:
            with self.subTest(rows=rows), self.assertRaises(ValueError):
                self.verify(rows)

    def test_wrong_address(self):
        with self.assertRaisesRegex(ValueError, 'address'):
            self.verify([self.good[0], self.good[1].replace('80001004', '80001008')])

    def test_missing_dump(self):
        with self.assertRaises(FileNotFoundError):
            check_signature(self.actual, self.expected, self.bounds)

    def test_missing_copy(self):
        with self.assertRaises(ValueError):
            self.verify(['80001000 12345678', self.good[1]])


if __name__ == '__main__':
    unittest.main()
