"""Inspect a readtoon chapter flight: chapter object keys + text-bearing fields."""
import sys, re, json
src = open('C:/Users/jamej/AppData/Local/Temp/sc-probe/tools/flight_outline.py', encoding='utf-8').read().replace('\nmain()\n', '\n')
ns = {}
exec(compile(src, 'fo', 'exec'), ns)
fl = ns['flight_of'](ns['load_text'](sys.argv[1]))
recs = []
for m in re.finditer(r'\{"(?:id|no|contentId)":[^}]{0,80}"chapter"', fl):
    pass
i = fl.find('"chapter":{')
if i >= 0:
    obj = json.loads(ns['extract'](fl, i + 10))
    print('chapter keys:', list(obj.keys()))
    for k, v in obj.items():
        s = json.dumps(v, ensure_ascii=False) if not isinstance(v, str) else v
        print('  %-14s len=%-6d %s' % (k, len(s), s[:100].replace('\n', ' ')))
else:
    print('no chapter object')
# long string values in flight
longs = sorted(set(re.findall(r'"((?:[^"\\]|\\.){400,})"', fl)), key=len, reverse=True)
print('long string values:', len(longs))
for s in longs[:3]:
    print('  len', len(s), 'head:', s[:160].replace('\n', ' '))
print('has <p> in flight:', '<p>' in fl, '| has text nodes list:', '"paragraphs"' in fl, '"text":' in fl)
