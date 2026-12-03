"""Print a short structural excerpt of the novel prose div."""
import sys, re, json
src = open('C:/Users/jamej/AppData/Local/Temp/sc-probe/tools/flight_outline.py', encoding='utf-8').read().replace('\nmain()\n', '\n')
ns = {}
exec(compile(src, 'fo', 'exec'), ns)
html = ns['load_text'](sys.argv[1])
i = html.find('class="prose mx-auto')
seg = html[i:i + 900]
seg = seg.replace('</p>', '</p>\n').replace('<br', '\n<br')
print(seg[:900])
