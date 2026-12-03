"""All genres arrays from a readtoon flight payload."""
import sys, re, json
src = open('C:/Users/jamej/AppData/Local/Temp/sc-probe/tools/flight_outline.py', encoding='utf-8').read().replace('\nmain()\n', '\n')
ns = {}
exec(compile(src, 'fo', 'exec'), ns)
fl = ns['flight_of'](ns['load_text'](sys.argv[1]))
seen = set()
i = fl.find('"genres":[')
n = 0
while i >= 0:
    raw = ns['extract'](fl, i + 9)
    try:
        g = json.loads(raw)
    except Exception:
        g = None
    if isinstance(g, list) and len(g) > 3:
        n += 1
        print('== genres array', n, 'len', len(g))
        for x in g:
            if isinstance(x, dict):
                print('  %-22s %-36s content=%s' % (x.get('slug'), (x.get('name') or '')[:36], x.get('content')))
    i = fl.find('"genres":[', i + 1)
print('arrays found:', n)
