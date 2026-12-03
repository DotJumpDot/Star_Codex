"""Print free/paid example chapters for the first content record on a readtoon page."""
import sys, re, json
src = open('C:/Users/jamej/AppData/Local/Temp/sc-probe/tools/flight_outline.py', encoding='utf-8').read().replace('\nmain()\n', '\n')
ns = {}
exec(compile(src, 'fo', 'exec'), ns)
fl = ns['flight_of'](ns['load_text'](sys.argv[1]))
rec = None
for m in re.finditer(r'\{"id":\d+', fl):
    try:
        obj = json.loads(ns['extract'](fl, m.start()))
    except Exception:
        continue
    if isinstance(obj, dict) and 'chapters' in obj and 'slug' in obj:
        rec = obj
        break
if not rec:
    print('no record')
    raise SystemExit
ch = rec['chapters']
free = [c for c in ch if not c.get('isPaid')]
paid = [c for c in ch if c.get('isPaid')]
print('slug', rec['slug'], 'type', rec.get('type'), 'free', len(free), 'paid', len(paid))
for label, lst in (('free-first', free[:2]), ('paid-first', paid[:2]), ('paid-last', paid[-2:]), ('free-last', free[-2:])):
    print('--', label)
    for c in lst:
        print('  keys:', list(c.keys()))
        print('  no=%r name=%r isPaid=%r price=%r createdAt=%r publishedAt=%r uuid=%r' % (
            c.get('no'), (c.get('name') or '')[:40], c.get('isPaid'), c.get('price'),
            c.get('createdAt'), c.get('publishedAt'), c.get('uuid')))
        break
print('chapter url shape sample:', rec['slug'], '/', free[0].get('no') if free else '?')
