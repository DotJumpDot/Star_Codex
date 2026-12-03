"""Collect genre names/slugs, attribute values and type values from a saved readtoon page."""
import sys, re, json
sys.path.insert(0, sys.argv[2] if len(sys.argv) > 2 else 'C:/Users/jamej/AppData/Local/Temp/sc-probe/tools')
src = open('C:/Users/jamej/AppData/Local/Temp/sc-probe/tools/flight_outline.py', encoding='utf-8').read().replace('\nmain()\n', '\n')
ns = {}
exec(compile(src, 'fo', 'exec'), ns)
text = ns['load_text'](sys.argv[1])
fl = ns['flight_of'](text)
genres = {}
for m in re.finditer(r'\{"name":"([^"]{1,40})","slug":"([a-z0-9\-]+)"\}', fl):
    genres[m.group(2)] = m.group(1)
print('genre pairs:', len(genres))
for slug in sorted(genres):
    print('  %-24s %s' % (slug, genres[slug][:40]))
arts = set()
for m in re.finditer(r'"key":"(age_rating|original|status|type)","value":"([^"]{1,30})"', fl):
    arts.add((m.group(1), m.group(2)))
print('attribute pairs:', sorted(arts))
types = {}
for m in re.finditer(r'"type":"([a-z]+)"', fl):
    types[m.group(1)] = types.get(m.group(1), 0) + 1
print('type counts:', types)
print('has yaoi token:', 'yaoi' in fl.lower())
for m in re.finditer(r'.{80}[Yy]aoi.{80}', fl):
    print('yaoi ctx:', m.group(0)[:200])
    break
