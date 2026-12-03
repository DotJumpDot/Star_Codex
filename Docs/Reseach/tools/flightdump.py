import re, json, sys

path = sys.argv[1]
h = open(path, encoding='utf-8').read()

# Next.js flight chunks: self.__next_f.push([1,"<json string>"])
chunks = []
idx = 0
needle = 'self.__next_f.push([1,"'
while True:
    i = h.find(needle, idx)
    if i < 0:
        break
    j = i + len(needle)
    buf = []
    esc = False
    while j < len(h):
        c = h[j]
        if esc:
            buf.append(c)
            esc = False
        elif c == '\\':
            buf.append(c)
            esc = True
        elif c == '"':
            break
        else:
            buf.append(c)
        j += 1
    raw = '"' + ''.join(buf) + '"'
    try:
        chunks.append(json.loads(raw))
    except Exception as e:
        chunks.append('<<ERR %s>>' % e)
    idx = j + 1

text = ''.join(chunks)
out = sys.argv[2] if len(sys.argv) > 2 else None
if out:
    open(out, 'w', encoding='utf-8').write(text)
print('chunks=%d total=%d' % (len(chunks), len(text)))
