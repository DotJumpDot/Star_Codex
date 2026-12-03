"""Outline the RSC flight payload embedded in a saved Next.js page.

Usage: python -I -X utf8 flight_outline.py <saved-page-file>

Read-only analysis helper for site research; prints compact structural
summaries (array lengths, item keys, short samples) so whole pages never
need to be read by hand.
"""
import collections
import json
import re
import sys

FLIGHT_RE = re.compile(r'self\.__next_f\.push\(\[1,"((?:[^"\\]|\\.)*)"\]\)')


def load_text(path):
    raw = open(path, encoding='utf-8', errors='replace').read()
    stripped = raw.strip()
    # A browser tool may store the page as a JSON-encoded string.
    if stripped.startswith('"'):
        try:
            return json.loads(raw)
        except Exception:
            pass
    return raw


def flight_of(html):
    parts = []
    for match in FLIGHT_RE.finditer(html):
        try:
            parts.append(json.loads('"' + match.group(1) + '"'))
        except Exception:
            parts.append(match.group(1))
    return ''.join(parts)


def extract(flight, start):
    """Return the balanced JSON value that starts at `start`."""
    depth = 0
    i = start
    in_str = False
    esc = False
    n = len(flight)
    while i < n:
        c = flight[i]
        if in_str:
            if esc:
                esc = False
            elif c == '\\':
                esc = True
            elif c == '"':
                in_str = False
        else:
            if c == '"':
                in_str = True
            elif c in '[{':
                depth += 1
            elif c in ']}':
                depth -= 1
                if depth == 0:
                    return flight[start:i + 1]
        i += 1
    return flight[start:]


def find_all(hay, needle):
    out = []
    i = hay.find(needle)
    while i >= 0:
        out.append(i)
        i = hay.find(needle, i + len(needle))
    return out


def main():
    text = load_text(sys.argv[1])
    print('file chars:', len(text))
    flight = flight_of(text)
    print('flight chunks:', len(FLIGHT_RE.findall(text)), '| flight chars:', len(flight))
    for key in ('"episodes":[', '"genres":[', '"images":[', '"chapters":[',
                '"pages":[', '"items":[', '"list":[', '"tags":[',
                '"categories":[', '"genre":[', '"thumbnails":['):
        idxs = find_all(flight, key)
        if not idxs:
            continue
        print('\n==', key, 'arrays:', len(idxs))
        for i in idxs[:4]:
            raw = extract(flight, i + len(key) - 1)
            try:
                arr = json.loads(raw)
            except Exception as exc:
                print('  parse error', str(exc)[:60], '| raw head:', raw[:140])
                continue
            if not isinstance(arr, list):
                print('  not a list')
                continue
            print('  len', len(arr))
            if arr and isinstance(arr[0], dict):
                print('  item keys:', list(arr[0].keys()))
                for sample in (arr[0], arr[-1]):
                    print('  sample:', json.dumps(sample, ensure_ascii=False)[:420])
                if 'premium' in arr[0]:
                    counts = collections.Counter(
                        str(x.get('premium')) for x in arr if isinstance(x, dict))
                    print('  premium counts:', dict(counts))
            elif arr:
                print('  sample:', json.dumps(arr[:4], ensure_ascii=False)[:300])
    keys = collections.Counter(
        re.findall(r'"([A-Za-z_][A-Za-z0-9_]{1,30})":', flight))
    print('\n== top flight keys:', keys.most_common(70))


main()
