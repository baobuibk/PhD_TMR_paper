#!/usr/bin/env python3
"""Compare all DUT signature copies with a pinned upstream word reference."""
import argparse
from pathlib import Path
import re


def check_signature(actual, expected, bounds, copies=3):
    reference = Path(expected).read_text().split()
    if not reference or any(not re.fullmatch(r'[0-9a-fA-F]{8}', w) for w in reference):
        raise ValueError('invalid reference signature')
    first, end = [int(x, 16) for x in Path(bounds).read_text().split()]
    if end - first != 4 * len(reference):
        raise ValueError('reference size differs from signature address range')
    rows = Path(actual).read_text().splitlines()
    if len(rows) != len(reference):
        raise ValueError(f'word count {len(rows)} != {len(reference)}')
    for i, (line, expected_word) in enumerate(zip(rows, reference)):
        columns = line.split()
        if len(columns) != copies + 1 or any(not re.fullmatch(r'[0-9a-fA-F]{8}', w) for w in columns):
            raise ValueError(f'word {i}: malformed row or X/Z in signature')
        if int(columns[0], 16) != first + 4 * i:
            raise ValueError(f'word {i}: noncontiguous address')
        for copy, value in enumerate(columns[1:]):
            if int(value, 16) != int(expected_word, 16):
                raise ValueError(f'word {i}, copy {copy}, address {columns[0]}: got {value}, expected {expected_word}')
    return len(reference)


def main():
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument('actual')
    p.add_argument('expected')
    p.add_argument('bounds')
    p.add_argument('--copies', type=int, choices=[1, 3], default=3)
    a = p.parse_args()
    try:
        words = check_signature(a.actual, a.expected, a.bounds, a.copies)
    except (OSError, ValueError) as error:
        print(f'TEST_FAIL [SIGNATURE] {error}')
        raise SystemExit(1)
    print(f'[SIGNATURE] PASS words={words} copies={a.copies}')


if __name__ == '__main__':
    main()
