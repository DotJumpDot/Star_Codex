"""Find comic page image URLs in a saved readtoon chapter page."""
import sys, re, json
src = open('C:/Users/jamej/AppData/Local/Temp/sc-probe/tools/flight_outline.py', encoding='utf-8').read().replace('\nmain()\n', '\n')
ns = {}
exec(compile(src, 'fo', 'exec'), ns)
html = ns['load_text'](sys.argv[1])
fl = ns['flight_of'](html)
for key in ('"images":', '"pages":', '"chapterImages":', '"imageUrls":', '"images"'):
    i = fl.find(key)
    print(key, 'found at', i)
    if i >= 0:
        print('  ctx:', fl[max(0, i - 120):i + 500].replace('\n', ' ')[:620])
i = fl.find('"chapter":{')
if i >= 0:
    obj = json.loads(ns['extract'](fl, i + 10))
    print('chapter keys:', list(obj.keys()))
    for k, v in obj.items():
        s = v if isinstance(v, str) else json.dumps(v, ensure_ascii=False)
        print('  %-14s len=%-6d %s' % (k, len(s or ''), str(s)[:90].replace('\n', ' ')))
srcs = re.findall(r'<img[^>]+src="([^"]+)"', html)
print('img tags:', len(srcs))
for s in srcs[:14]:
    print('  img:', s[:150])
loads = re.findall(r'(?:loading|data-src|srcSet|srcset)="([^"]{0,160})"', html)
print('lazy attrs:', len(loads))
