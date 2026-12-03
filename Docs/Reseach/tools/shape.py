import json, sys

path = sys.argv[1]
d = json.load(open(path, encoding='utf-8'))

def shape(o, depth=0, maxdepth=3):
    pad = '  ' * depth
    if isinstance(o, dict):
        for k, v in o.items():
            t = type(v).__name__
            if isinstance(v, (dict, list)) and depth < maxdepth:
                n = len(v)
                print('%s%s: %s(%d)' % (pad, k, t, n))
                if isinstance(v, list) and v and isinstance(v[0], dict):
                    print('%s  [0]:' % pad)
                    shape(v[0], depth + 2, maxdepth)
                elif isinstance(v, dict):
                    shape(v, depth + 1, maxdepth)
            else:
                s = repr(v)
                if len(s) > 80:
                    s = s[:77] + '...'
                print('%s%s: %s = %s' % (pad, k, t, s))
    elif isinstance(o, list):
        print('%slist(%d)' % (pad, len(o)))

print('TOP keys:', list(d.keys()) if isinstance(d, dict) else type(d))
for k, v in (d.items() if isinstance(d, dict) else []):
    if isinstance(v, list):
        print('  %s: list(%d)' % (k, len(v)))
    elif isinstance(v, dict):
        print('  %s: dict keys=%s' % (k, list(v.keys())))
    else:
        print('  %s: %r' % (k, v))
print('--- shape of data[0] ---')
if isinstance(d, dict) and isinstance(d.get('data'), list) and d['data']:
    shape(d['data'][0], 0, 2)
