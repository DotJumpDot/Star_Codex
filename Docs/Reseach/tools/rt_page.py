"""Print the listing meta block and first rows of a readtoon discover page."""
import sys, re, json
src = open('C:/Users/jamej/AppData/Local/Temp/sc-probe/tools/flight_outline.py', encoding='utf-8').read().replace('\nmain()\n', '\n')
ns = {}
exec(compile(src, 'fo', 'exec'), ns)
fl = ns['flight_of'](ns['load_text'](sys.argv[1]))
i = fl.find('"meta":{')
while i >= 0:
    try:
        m = json.loads(ns['extract'](fl, i + 7))
    except Exception:
        m = None
    if isinstance(m, dict) and 'currentPage' in m:
        print('meta:', json.dumps(m))
        break
    i = fl.find('"meta":{', i + 1)
j = fl.find('"content":{"content":[')
if j < 0:
    j = fl.find('"content":[', fl.find('"contentType"'))
if j >= 0:
    k = fl.find('[', j + 9)
    raw = ns['extract'](fl, k)
    try:
        rows = json.loads(raw)
    except Exception:
        rows = []
    print('rows:', len(rows))
    for r in rows[:3]:
        print(' ', r.get('slug'), '|', (r.get('title') or '')[:40], '|', r.get('chapter_at'), '|',
              'genres=', [g.get('slug') for g in (r.get('genres') or [])])
else:
    print('content array not found')
for tok in ('"sort":"', '"order":"', '"pageCount":', '"totalCount":', '"nextPage":', '"isLastPage":'):
    p = fl.find(tok)
    if p >= 0:
        print(tok, fl[p:p + 60].split(',')[0])
