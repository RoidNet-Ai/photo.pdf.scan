#!/usr/bin/env python3
"""Fail when a locale the app declares has no content in that language.

The app declares its interface languages; its content lives in bundled data.
This gate reads both, from the manifest in l10n_content.json at the repo root,
and reports, per declared locale, what share of the content a user actually
reads is available in that language. A locale with no content at all is
chrome-only, and that is what fails the build.

Language-neutral content is declared, never guessed. A year, a numeric answer
or a proper name is the same in every language, so the gate does not compare
text across locales at all: a field is either translatable and declared with the
shape that carries its languages, or it is listed under "neutral" and never
counted. Nothing here can pass by accident because two strings happened to be
equal.

Manifest shape (l10n_content.json):

  {
    "locales": ["en", "ar"],
    "min_coverage": 1.0,
    "known_gaps": {"en": {"todo": "todo-01ABC...", "note": "English pages not written yet"}},
    "sources": [
      {"kind": "json", "path": "assets/stories/stories.json",
       "neutral": ["id", "minutes"],
       "fields": [
         {"name": "title", "style": "suffix", "suffix": {"en": "En", "ar": "Ar"}},
         {"name": "pages", "style": "single", "language": "ar"}]},
      {"kind": "string_table", "path": "lib/core/strings.dart",
       "tables": {"en": "_en", "ar": "_ar"}},
      {"kind": "dart_tuples", "path": "lib/templates.dart",
       "pattern": "\\(Bag\\.\\w+, '([^']*)', '([^']*)'\\)",
       "groups": {"1": "en", "2": "ar"}},
      {"kind": "dart_single_language", "path": "lib/core/questions.dart",
       "pattern": "\\n  Q\\(", "language": "ar"}
    ]
  }

Field styles for "json":
  map     the value is an object keyed by locale, e.g. {"en": "...", "ar": "..."}
  suffix  one key per locale, named base + suffix, e.g. titleEn / titleAr
  single  one plain value, in the language given by "language"
  sidecar the same unit carries one key per locale, e.g. "en": "...", "ar": "..."

A source may carry "only_locales": ["ar"] when the content in it exists for
those locales alone, so it is not counted against the others.

A known gap is a debt with an owner, not a mute switch. Each entry names the
todo that carries the fix, and the gate fails as soon as that locale is covered:
the entry cannot outlive the fix, because the build goes red with the one line
to delete. The value may be a plain string or {"todo": ..., "note": ...}.

Exit codes: 0 everything declared is covered (or only declared known gaps are
open), 1 a declared locale is below min_coverage, 2 the manifest or a source
could not be read.
"""
import argparse
import glob
import json
import os
import re
import sys


def as_text(v):
    """Text of a field: a string, or a list of strings joined."""
    if isinstance(v, str):
        return v if v.strip() else None
    if isinstance(v, list):
        parts = [x for x in v if isinstance(x, str) and x.strip()]
        return ' '.join(parts) if parts else None
    return None


def load_json(path):
    with open(path, encoding='utf-8') as f:
        return json.load(f)


def walk(node, visit):
    if isinstance(node, dict):
        for k, v in node.items():
            visit(k, v)
            walk(v, visit)
    elif isinstance(node, list):
        for v in node:
            walk(v, visit)


def count_suffix_json(root, src, locales):
    """Suffix fields need sibling lookups, so this pass walks items as objects."""
    files = sorted(glob.glob(os.path.join(root, src['path'])))
    if not files:
        raise SystemExit(f'no files matched {src["path"]}')
    neutral = set(src.get('neutral', []))
    expected = [c for c in locales if c in src.get('only_locales', locales)]
    suffix_fields = [f for f in src.get('fields', []) if f['style'] == 'suffix']
    map_fields = [f for f in src.get('fields', []) if f['style'] == 'map']
    single_fields = [f for f in src.get('fields', []) if f['style'] == 'single']
    sidecar_fields = [f for f in src.get('fields', []) if f['style'] == 'sidecar']
    hits = {c: 0 for c in locales}
    expected_units = {c: 0 for c in locales}
    total = 0

    def visit_item(obj):
        nonlocal total
        if not isinstance(obj, dict):
            return
        for spec in suffix_fields:
            present_any = any(
                as_text(obj.get(spec['name'] + s)) for s in spec['suffix'].values())
            if not present_any:
                continue
            total += 1
            for c in expected:
                expected_units[c] += 1
                if as_text(obj.get(spec['name'] + spec['suffix'].get(c, ''))):
                    hits[c] += 1
        for spec in map_fields:
            v = obj.get(spec['name'])
            if not isinstance(v, dict):
                continue
            total += 1
            for c in expected:
                expected_units[c] += 1
                if as_text(v.get(c)):
                    hits[c] += 1
        for spec in sidecar_fields:
            present = any(as_text(obj.get(k)) for k in spec['keys'].values())
            if not present:
                continue
            total += 1
            for c in expected:
                expected_units[c] += 1
                if as_text(obj.get(spec['keys'].get(c, ''))):
                    hits[c] += 1
        for spec in single_fields:
            v = as_text(obj.get(spec['name']))
            if not v:
                continue
            total += 1
            for c in expected:
                expected_units[c] += 1
            if spec['language'] in hits:
                hits[spec['language']] += 1
        for k, v in obj.items():
            if k in neutral:
                continue
            if isinstance(v, list):
                for x in v:
                    visit_item(x)
            elif isinstance(v, dict):
                visit_item(v)

    for path in files:
        data = load_json(path)
        if isinstance(data, list):
            for item in data:
                visit_item(item)
        elif isinstance(data, dict):
            for v in data.values():
                if isinstance(v, list):
                    for item in v:
                        visit_item(item)
                elif isinstance(v, dict):
                    visit_item(v)
    return hits, expected_units, total


def count_string_table(root, src, locales):
    path = os.path.join(root, src['path'])
    text = open(path, encoding='utf-8').read()
    keys = {}
    for c in locales:
        marker = src['tables'].get(c)
        if not marker:
            keys[c] = set()
            continue
        m = re.search(re.escape(marker) + r'\s*=\s*\{(.*?)\n\s*\};', text, re.S)
        if not m:
            raise SystemExit(f'{src["path"]}: table {marker} not found')
        keys[c] = set(re.findall(r"^\s*'([^']+)':", m.group(1), re.M))
    reference = max(keys.values(), key=len) if keys else set()
    total = len(reference)
    hits = {c: len(keys[c] & reference) for c in locales}
    expected = {c: total for c in locales}
    return hits, expected, total


def count_dart_tuples(root, src, locales):
    path = os.path.join(root, src['path'])
    text = open(path, encoding='utf-8').read()
    rows = re.findall(src['pattern'], text)
    if not rows:
        raise SystemExit(f'{src["path"]}: pattern matched nothing')
    hits = {c: 0 for c in locales}
    total = len(rows)
    for row in rows:
        groups = row if isinstance(row, tuple) else (row,)
        for idx, code in src['groups'].items():
            val = groups[int(idx) - 1]
            if isinstance(val, str) and val.strip():
                hits[code] += 1
    expected = {c: total for c in locales}
    return hits, expected, total


def count_dart_single(root, src, locales):
    path = os.path.join(root, src['path'])
    text = open(path, encoding='utf-8').read()
    n = len(re.findall(src['pattern'], text))
    if n == 0:
        raise SystemExit(f'{src["path"]}: pattern matched nothing')
    hits = {c: (n if c == src['language'] else 0) for c in locales}
    expected = {c: n for c in locales}
    return hits, expected, n


KINDS = {
    'json': count_suffix_json,
    'string_table': count_string_table,
    'dart_tuples': count_dart_tuples,
    'dart_single_language': count_dart_single,
}


SELF_TEST_CASES = [
    # name, manifest, files, expect_exit
    ('chrome-only locale fails',
     {'locales': ['en', 'ar'], 'sources': [
         {'kind': 'json', 'path': 'data.json',
          'fields': [{'name': 'q', 'style': 'single', 'language': 'en'}]}]},
     {'data.json': [{'q': 'What is the capital?'}, {'q': 'How many provinces?'}]},
     1),
    ('language-neutral field does not fail',
     {'locales': ['en', 'ar'], 'sources': [
         {'kind': 'json', 'path': 'data.json',
          'neutral': ['year'],
          'fields': [{'name': 'text', 'style': 'sidecar', 'keys': {'en': 'en', 'ar': 'ar'}}]}]},
     {'data.json': [{'en': 'Confederation', 'ar': 'الاتحاد', 'year': 1867},
                    {'en': 'Charter', 'ar': 'الميثاق', 'year': 1982}]},
     0),
    ('partial coverage fails at full minimum',
     {'locales': ['en', 'ar'], 'sources': [
         {'kind': 'json', 'path': 'data.json',
          'fields': [{'name': 'title', 'style': 'suffix', 'suffix': {'en': 'En', 'ar': 'Ar'}},
                     {'name': 'body', 'style': 'single', 'language': 'en'}]}]},
     {'data.json': [{'titleEn': 'One', 'titleAr': 'واحد', 'body': 'text'},
                    {'titleEn': 'Two', 'titleAr': 'اثنان', 'body': 'more'}]},
     1),
    ('stale known gap fails',
     {'locales': ['en', 'ar'], 'known_gaps': {'ar': 'todo-x: fixed since'},
      'sources': [{'kind': 'json', 'path': 'data.json',
                   'fields': [{'name': 'text', 'style': 'sidecar', 'keys': {'en': 'en', 'ar': 'ar'}}]}]},
     {'data.json': [{'en': 'One', 'ar': 'واحد'}, {'en': 'Two', 'ar': 'اثنان'}]},
     1),
    ('declared known gap passes, strict fails',
     {'locales': ['en', 'ar'], 'known_gaps': {'ar': 'todo-x: not written yet'},
      'sources': [{'kind': 'json', 'path': 'data.json',
                   'fields': [{'name': 'q', 'style': 'single', 'language': 'en'}]}]},
     {'data.json': [{'q': 'Only English'}]},
     0),
]


def self_test():
    import tempfile
    failures = []
    for name, manifest, files, want in SELF_TEST_CASES:
        with tempfile.TemporaryDirectory() as tmp:
            for rel, data in files.items():
                p = os.path.join(tmp, rel)
                os.makedirs(os.path.dirname(p) or tmp, exist_ok=True)
                with open(p, 'w', encoding='utf-8') as f:
                    json.dump(data, f)
            with open(os.path.join(tmp, 'l10n_content.json'), 'w', encoding='utf-8') as f:
                json.dump(manifest, f)
            cwd = os.getcwd()
            os.chdir(tmp)
            try:
                got = main(['--manifest', 'l10n_content.json'])
            finally:
                os.chdir(cwd)
            if got != want:
                failures.append(f'{name}: expected exit {want}, got {got}')
    strict_want = 1
    name, manifest, files, _ = SELF_TEST_CASES[4]
    with tempfile.TemporaryDirectory() as tmp:
        for rel, data in files.items():
            with open(os.path.join(tmp, rel), 'w', encoding='utf-8') as f:
                json.dump(data, f)
        with open(os.path.join(tmp, 'l10n_content.json'), 'w', encoding='utf-8') as f:
            json.dump(manifest, f)
        cwd = os.getcwd()
        os.chdir(tmp)
        try:
            got = main(['--manifest', 'l10n_content.json', '--strict'])
        finally:
            os.chdir(cwd)
        if got != strict_want:
            failures.append(f'known gap under --strict: expected exit {strict_want}, got {got}')
    if failures:
        print('SELF TEST FAILED')
        for f in failures:
            print('  ' + f)
        return 1
    print(f'self test: {len(SELF_TEST_CASES) + 1} cases pass')
    return 0


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument('--manifest', default='l10n_content.json')
    ap.add_argument('--strict', action='store_true',
                    help='ignore declared known gaps and fail on them too')
    ap.add_argument('--json', action='store_true', dest='as_json')
    ap.add_argument('--self-test', action='store_true',
                    help='run the built-in fixtures and exit')
    args = ap.parse_args(argv)

    if args.self_test:
        return self_test()

    root = os.getcwd()
    manifest_path = os.path.join(root, args.manifest)
    if not os.path.exists(manifest_path):
        print(f'no manifest at {args.manifest}', file=sys.stderr)
        return 2
    manifest = load_json(manifest_path)
    locales = manifest['locales']
    min_cov = float(manifest.get('min_coverage', 1.0))
    known = manifest.get('known_gaps', {})
    sources = manifest.get('sources', [])
    if not sources:
        print('manifest declares no content sources', file=sys.stderr)
        return 2

    hits = {c: 0 for c in locales}
    expected = {c: 0 for c in locales}
    total = 0
    detail = []
    for src in sources:
        kind = src['kind']
        fn = KINDS.get(kind)
        if fn is None:
            print(f'unknown source kind {kind}', file=sys.stderr)
            return 2
        h, exp, t = fn(root, src, locales)
        for c in locales:
            hits[c] += h[c]
            expected[c] += exp[c]
        total += t
        detail.append({'source': src['path'], 'kind': kind, 'items': t,
                       'per_locale': {c: h[c] for c in locales}})

    if total == 0:
        print('content sources matched nothing to count', file=sys.stderr)
        return 2

    coverage = {c: (hits[c] / expected[c]) if expected[c] else 1.0 for c in locales}
    failed = []
    stale = []
    for c in locales:
        if coverage[c] + 1e-9 < min_cov:
            if c in known and not args.strict:
                continue
            failed.append(c)
        elif c in known:
            stale.append(c)

    report = {
        'locales': locales,
        'content_units': total,
        'coverage': {c: round(coverage[c], 4) for c in locales},
        'counts': {c: hits[c] for c in locales},
        'expected': {c: expected[c] for c in locales},
        'min_coverage': min_cov,
        'known_gaps': known,
        'failed': failed,
        'stale_known_gaps': stale,
        'sources': detail,
    }
    if args.as_json:
        print(json.dumps(report, indent=1, ensure_ascii=False))
    else:
        print(f'content units: {total} across {len(sources)} sources')
        for c in locales:
            state = 'ok'
            if coverage[c] + 1e-9 < min_cov:
                state = 'KNOWN GAP' if c in known and not args.strict else 'FAIL'
            elif c in known:
                state = 'STALE KNOWN GAP'
            gap = known.get(c)
            gap_detail = ''
            if gap and (coverage[c] + 1e-9 < min_cov or c in stale):
                if isinstance(gap, dict):
                    gap_detail = f'  [{gap.get("todo", "no todo")}] {gap.get("note", "")}'
                else:
                    gap_detail = f'  {gap}'
            print(f'  {c}: {coverage[c] * 100:6.1f}%  ({hits[c]}/{expected[c]})  {state}{gap_detail}')
        for c in stale:
            gap = known[c]
            todo = gap.get('todo') if isinstance(gap, dict) else gap
            print(f'STALE: {c} is now covered, so its known_gaps entry exempts nothing. '
                  f'Delete it from the manifest ({todo}).')
        for d in detail:
            print(f'  - {d["kind"]:20s} {d["source"]}: {d["items"]} units '
                  + ' '.join(f'{c}={d["per_locale"][c]}' for c in locales))
        if failed:
            print(f'FAIL: chrome-only or incomplete content for: {", ".join(failed)}')
        if stale:
            print(f'FAIL: known_gaps entries that have outlived their fix: {", ".join(stale)}')
    return 1 if (failed or stale) else 0


if __name__ == '__main__':
    sys.exit(main())
