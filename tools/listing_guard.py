#!/usr/bin/env python3
"""Store listing guard.

An app's listing is stamped from a template, and the template used to carry a
real product's words. This fails the gate when a listing still holds another
product's copy, when a placeholder was never filled, or when the Android and
iOS descriptions describe different products.

Run from the app repo root: python3 tools/listing_guard.py
"""

import pathlib
import re
import sys

META = pathlib.Path('fastlane/metadata')

# Words that only ever belonged to the app the template was cut from.
TEMPLATE_MARKERS = [
    'cleaning schedule',
    'cleaning reminder',
    'room-by-room',
    '142 tasks',
    'guests never surprise',
    '15 minutes is enough',
    'housework',
    'chore list',
    'move-out checklist',
    "commercial driver's license",
    'knowledge-test prep',
]

# A placeholder that must be filled before a listing can ship.
PLACEHOLDER_MARKERS = [
    '__APP_NAME__',
    '__SUBTITLE__',
    '__DESCRIPTION__',
    '__KEYWORDS__',
    '__PROMO__',
    '__RELEASE_NOTES__',
    '__CHANGELOG__',
    'lorem ipsum',
]

STOPWORDS = {
    'the', 'and', 'for', 'with', 'your', 'you', 'that', 'this', 'from', 'into',
    'كل', 'على', 'في', 'من', 'إلى', 'مع', 'التي', 'هذا', 'هذه',
}


def text_files():
    if not META.is_dir():
        return []
    return sorted(p for p in META.rglob('*') if p.is_file() and p.suffix == '.txt')


def read(path):
    try:
        return path.read_text(encoding='utf-8')
    except UnicodeDecodeError:
        return ''


def tokens(value):
    words = re.findall(r'[^\W\d_]{4,}', value.lower())
    return {w for w in words if w not in STOPWORDS}


def main():
    problems = []
    files = text_files()
    if not files:
        problems.append('no fastlane/metadata text files found')
    for path in files:
        body = read(path).lower()
        for marker in TEMPLATE_MARKERS:
            if marker in body:
                problems.append(f'{path}: carries the template product\'s copy ("{marker}")')
        for marker in PLACEHOLDER_MARKERS:
            if marker.lower() in body:
                problems.append(f'{path}: unfilled placeholder {marker}')

    # The product test: the two stores must describe the same app. A shared
    # word count below three means one of them is still another product's text.
    ios_desc = read(META / 'ios' / 'en-US' / 'description.txt')
    and_desc = read(META / 'android' / 'en-US' / 'full_description.txt')
    if ios_desc.strip() and and_desc.strip():
        shared = tokens(ios_desc) & tokens(and_desc)
        if len(shared) < 3:
            problems.append(
                'iOS description and Android full description look like '
                f'different products (only {len(shared)} shared words)'
            )

    if problems:
        print('listing guard failed:')
        for p in problems:
            print('  -', p)
        return 1
    print(f'listing guard ok: {len(files)} metadata files, no template copy, '
          'no placeholders, Android and iOS agree')
    return 0


if __name__ == '__main__':
    sys.exit(main())
