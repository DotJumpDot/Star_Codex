"""Summarize lists inside a Nuxt payload: lengths, item keys, nsfw/type counts, sample."""
import sys, re, json, collections

raw = open(sys.argv[1], encoding='utf-8', errors='replace').read().strip()
if raw.startswith('"'):
    try:
        raw = json.loads(raw)
    except Exception:
        pass
m = re.search(r'<script[^>]*id="__NUXT_DATA__"[^>]*>(.*?)</script>', raw, re.S)
arr = json.loads(m.group(1))
cache = {}
SPECIAL = {-1: None, -2: None}


def get(i, d=0):
    if not isinstance(i, int):
        return i
    if i < 0:
        return SPECIAL.get(i)
    if i in cache:
        return cache[i]
    if d > 60:
        return '<deep>'
    v = arr[i]
    if isinstance(v, dict):
        out = {k: get(x, d + 1) for k, x in v.items()}
    elif isinstance(v, list):
        if len(v) == 2 and isinstance(v[0], str) and v[0] in (
                'ShallowReactive', 'Reactive', 'ShallowRef', 'Ref', 'EmptyRef'):
            out = get(v[1], d + 1)
        elif v and v[0] == 'Set':
            out = [get(x, d + 1) for x in v[1:]]
        else:
            out = [get(x, d + 1) for x in v]
    else:
        out = v
    cache[i] = out
    return out


root = get(1)
data = root['data'] if isinstance(root, dict) and 'data' in root else root


def walk(obj, path=''):
    if isinstance(obj, list):
        print('%s: list len %d' % (path, len(obj)))
        dicts = [x for x in obj if isinstance(x, dict)]
        if dicts:
            print('  item keys:', list(dicts[0].keys())[:25])
            for key in ('nsfw', 'type', 'status', 'public'):
                c = collections.Counter(str(x.get(key)) for x in dicts)
                if len(c) > 1 or (len(c) == 1 and list(c)[0] != 'None'):
                    print('  %s counts:' % key, dict(c))
        if dicts:
            s = json.dumps(dicts[0], ensure_ascii=False)
            print('  sample:', s[:300])
    elif isinstance(obj, dict):
        for k, v in obj.items():
            walk(v, path + '.' + k if path else k)


walk(data)
