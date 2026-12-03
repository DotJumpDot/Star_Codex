"""Decode Nuxt 3 __NUXT_DATA__ devalue payload from a saved page.

Usage: python -I -X utf8 nuxt_decode.py <saved-file> [path ...]
Prints top-level data keys; with path args prints resolved sub-values
(e.g. data.comics-catalog-initial.catalogue).
"""
import sys, re, json

raw = open(sys.argv[1], encoding='utf-8', errors='replace').read().strip()
if raw.startswith('"'):
    try:
        raw = json.loads(raw)
    except Exception:
        pass
m = re.search(r'<script[^>]*id="__NUXT_DATA__"[^>]*>(.*?)</script>', raw, re.S)
if not m:
    print('no __NUXT_DATA__ script')
    raise SystemExit
arr = json.loads(m.group(1))
cache = {}
SPECIAL = {-1: None, -2: None, -3: float('nan'), -4: float('inf'),
           -5: float('-inf'), -6: -0.0}
WRAPPERS = ('ShallowReactive', 'Reactive', 'ShallowRef', 'Ref', 'EmptyRef',
            'ShallowReactiveArray', 'ReactiveArray')


def get(i, depth=0):
    if not isinstance(i, int):
        return i
    if i < 0:
        return SPECIAL.get(i)
    if i in cache:
        return cache[i]
    if depth > 60:
        return '<deep>'
    v = arr[i]
    if isinstance(v, dict):
        out = {k: get(x, depth + 1) for k, x in v.items()}
    elif isinstance(v, list):
        if len(v) == 2 and isinstance(v[0], str) and v[0] in WRAPPERS:
            out = get(v[1], depth + 1)
        elif v and v[0] == 'Set':
            out = [get(x, depth + 1) for x in v[1:]]
        elif v and v[0] == 'Map':
            out = {str(get(v[j], depth + 1)): get(v[j + 1], depth + 1)
                   for j in range(1, len(v) - 1, 2)}
        elif v and v[0] == 'Date':
            out = {'__date': get(v[1], depth + 1)}
        elif v and isinstance(v[0], str) and v[0] in ('BigInt', 'RegExp', 'URL'):
            out = get(v[1], depth + 1)
        else:
            out = [get(x, depth + 1) for x in v]
    else:
        out = v
    cache[i] = out
    return out


root = get(1)
if not isinstance(root, dict):
    print('root is', type(root))
    print(json.dumps(root, ensure_ascii=False)[:1500])
    raise SystemExit
print('root keys:', list(root.keys()))
data = root.get('data', root)
print('data keys:', list(data.keys()) if isinstance(data, dict) else type(data))
for p in sys.argv[2:]:
    cur = data
    for part in p.split('.'):
        if isinstance(cur, dict):
            cur = cur.get(part)
        elif isinstance(cur, list):
            cur = cur[int(part)]
        else:
            cur = None
            break
    print('\n== ' + p)
    print(json.dumps(cur, ensure_ascii=False, default=str)[:4000])
