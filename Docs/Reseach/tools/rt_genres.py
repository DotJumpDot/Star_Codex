"""Broader extraction: genre objects with content counts and age_rating contexts."""
import sys, re
src = open('C:/Users/jamej/AppData/Local/Temp/sc-probe/tools/flight_outline.py', encoding='utf-8').read().replace('\nmain()\n', '\n')
ns = {}
exec(compile(src, 'fo', 'exec'), ns)
fl = ns['flight_of'](ns['load_text'](sys.argv[1]))
gj = fl.find('"genres":[')
if gj >= 0:
    arr = ns['extract'](fl, gj + len('"genres"'))
    import json
    try:
        g = json.loads(arr)
        print('genres array len', len(g))
        for x in g:
            print('  %-22s %-34s content=%s' % (x.get('slug'), (x.get('name') or '')[:34], x.get('content')))
    except Exception as e:
        print('parse fail', e, arr[:300])
vals = {}
for m in re.finditer(r'"age_rating","value":"([^"]+)"', fl):
    vals[m.group(1)] = vals.get(m.group(1), 0) + 1
print('age_rating values:', vals)
for m in re.finditer(r'"ageRating":"([^"]+)"', fl):
    vals['camel:' + m.group(1)] = 1
print('ageRating camel:', vals)
# content type tokens
ct = {}
for m in re.finditer(r'"contentType":"([a-z]+)"', fl):
    ct[m.group(1)] = ct.get(m.group(1), 0) + 1
print('contentType:', ct)
