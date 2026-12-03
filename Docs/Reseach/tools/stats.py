import json, sys, collections

d = json.load(open('api_series.txt', encoding='utf-8'))
data = d['data']
print('count', len(data))
print('types', collections.Counter(x['type'] for x in data))
print('adult', collections.Counter(x['isAdult'] for x in data))
print('ageRating', collections.Counter(x['ageRating'] for x in data))
print('origin', collections.Counter(x['originLanguage'] for x in data))
print('completion', collections.Counter(x['completionStatus'] for x in data))
# order check
le = [x['lastEpisodePublishedAt'] for x in data]
up = [x['updatedAt'] for x in data]
print('sorted by lastEpisodePublishedAt desc?', all(le[i] >= le[i+1] for i in range(len(le)-1) if le[i] and le[i+1]))
print('sorted by updatedAt desc?', all(up[i] >= up[i+1] for i in range(len(up)-1) if up[i] and up[i+1]))
print('first 5 lastEpisodePublishedAt', le[:5])
print('min/max', min(x for x in le if x), max(x for x in le if x))
cats = collections.Counter()
for x in data:
    for c in x['categories']:
        cats[c] += 1
print('distinct categories', len(cats))
for k, v in cats.most_common(60):
    print('  %-40s %d' % (k, v))
