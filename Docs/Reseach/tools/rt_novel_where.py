"""Find where the novel chapter text lives: chapter.content object + reader DOM classes."""
import sys, re, json
src = open('C:/Users/jamej/AppData/Local/Temp/sc-probe/tools/flight_outline.py', encoding='utf-8').read().replace('\nmain()\n', '\n')
ns = {}
exec(compile(src, 'fo', 'exec'), ns)
html = ns['load_text'](sys.argv[1])
fl = ns['flight_of'](html)
i = fl.find('"chapter":{')
obj = json.loads(ns['extract'](fl, i + 10))
print('chapter.content =', json.dumps(obj['content'], ensure_ascii=False)[:700])
print()
for pat in ('prose', 'chapter-content', 'novel-content', 'reading', 'whitespace-pre', 'leading-', 'text-base'):
    for m in list(re.finditer(re.escape(pat), html))[:2]:
        print('--', pat, 'at', m.start())
        print(html[max(0, m.start() - 120):m.start() + 120].replace('\\n', ' ')[:260])
