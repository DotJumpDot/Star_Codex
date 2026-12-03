"""Inspect a saved page: meta/generator, script hosts, link patterns, classes, JSON blobs."""
import sys, re, json
raw = open(sys.argv[1], encoding='utf-8', errors='replace').read().strip()
if raw.startswith('"'):
    try:
        raw = json.loads(raw)
    except Exception:
        pass
print('chars', len(raw))
for m in re.finditer(r'<meta[^>]+>', raw[:4000]):
    print('meta:', m.group(0)[:160])
print('--- scripts')
srcs = re.findall(r'<script[^>]+src="([^"]+)"', raw)
for s in srcs[:25]:
    print(' ', s[:160])
print('scripts total:', len(srcs))
print('--- link hosts')
hosts = re.findall(r'href="(https?://[^/"]+)', raw)
from collections import Counter
print(Counter(hosts).most_common(15))
print('--- sample hrefs')
for h in re.findall(r'href="([^"#]+)"', raw)[:40]:
    print(' ', h[:160])
print('--- ids/classes sample')
cls = re.findall(r'class="([^"]{3,90})"', raw)
print(Counter(cls).most_common(12))
print('--- json-ish blobs')
for pat in ('__NEXT_DATA__', '__NUXT__', 'application/ld+json', 'window.__', 'data-page', 'Inertia'):
    i = raw.find(pat)
    print(pat, '->', i)
