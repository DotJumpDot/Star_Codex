import sys, re, json
src = open(sys.argv[1] if False else 'tools/flight_outline.py', encoding='utf-8').read().replace('\nmain()\n', '\n')
ns = {}
exec(compile(src, 'fo', 'exec'), ns)
text = ns['load_text'](sys.argv[1])
fl = ns['flight_of'](text)
recs = []
for m in re.finditer(r'\{"id":\d+', fl):
    try:
        obj = json.loads(ns['extract'](fl, m.start()))
    except Exception:
        continue
    if isinstance(obj, dict) and 'chapters' in obj and 'slug' in obj:
        recs.append(obj)
print('content records:', len(recs))
for r in recs:
    ch = r.get('chapters') or []
    ar = {v['key']: v['value'] for v in (r.get('attributes') or [])}
    free = [c['no'] for c in ch if not c.get('isPaid')]
    print(' %-44s type=%-6s chAt=%s free=%d/%d rating=%-4s status=%-9s genres=%d' % (
        (r.get('slug') or '')[:44], r.get('type'), (r.get('chapterAt') or '')[:16],
        len(free), len(ch), str(ar.get('age_rating')), str(ar.get('status')), len(r.get('genres') or [])))
if recs:
    times = [r.get('chapterAt') or '' for r in recs]
    print('newest-first?', times == sorted(times, reverse=True))
    i = fl.find('{"id":')
    print('--- 500 chars before first record ---')
    print(fl[max(0, i - 500):i])
for k in ['"sort"', '"page"', '"pageSize"', '"total"', '"hasMore"', '"nextCursor"', '"totalCount"', '"limit"']:
    j = fl.find(k)
    if j >= 0:
        print(k, '->', fl[j:j + 80])
print('--- pagination / sort controls in HTML ---')
print('query links:', sorted(set(re.findall(r'href="(/discover/manga\?[^"]+)"', text)))[:12])
print('sort tokens:', sorted(set(re.findall(r'(?:sort|order|sortBy)=[A-Za-z_]+', text)))[:12])
print('page tokens:', sorted(set(re.findall(r'[?&]page=\d+', text)))[:12])
