"""List discover rows with their genres/age_rating, flag adult/yaoi rows."""
import sys, re, json
src = open('C:/Users/jamej/AppData/Local/Temp/sc-probe/tools/flight_outline.py', encoding='utf-8').read().replace('\nmain()\n', '\n')
ns = {}
exec(compile(src, 'fo', 'exec'), ns)
fl = ns['flight_of'](ns['load_text'](sys.argv[1]))
j = fl.find('"content":{"content":[')
if j < 0:
    j = fl.find('"content":[', fl.find('"contentType"'))
k = fl.find('[', j + 9)
rows = json.loads(ns['extract'](fl, k))
print('rows', len(rows))
for r in rows:
    attrs = {x['key']: x['value'] for x in (r.get('attributes') or [])}
    gs = [g['slug'] for g in (r.get('genres') or [])]
    flag = 'ADULT' if ('adult' in gs or attrs.get('age_rating') not in ('G', 'PG-13')) else ''
    print(' %-40s ar=%-6s %s %s' % ((r.get('slug') or '')[:40], attrs.get('age_rating'), ','.join(gs[:5]), flag))
