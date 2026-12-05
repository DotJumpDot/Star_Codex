import 'dart:convert';

import 'package:html/dom.dart' as html_dom;
import 'package:html/parser.dart' as html_parser;

import '../../../core/utils/thai.dart';
import '../source_api.dart';

/// Pure parsers for the rebuilt oremanga.net (Next.js App Router, probed
/// live 2026-12-06). The site keeps everything in the server-rendered HTML
/// plus the RSC flight payload; nothing here does network or state.
const oremangaBase = 'https://www.oremanga.net';

// --- vocabulary -------------------------------------------------------------

/// The site labels types in Thai on tiles and in the detail header
/// (`มังงะ`/`มังฮวา`/`มังฮัว`); the search API uses the English slug.
String? oremangaTypeOf(String? raw) {
  final v = raw?.trim() ?? '';
  if (v.isEmpty) return null;
  switch (v) {
    case 'มังงะ':
      return 'manga';
    case 'มังฮวา':
      return 'manhwa';
    case 'มังฮัว':
      return 'manhua';
  }
  final lower = v.toLowerCase();
  return switch (lower) {
    'manga' => 'manga',
    'manhwa' => 'manhwa',
    'manhua' => 'manhua',
    _ => null,
  };
}

/// Detail header status text: `กำลังออก` (ongoing) / `จบแล้ว` (completed).
String? oremangaStatusOf(String? raw) {
  final v = raw?.trim() ?? '';
  if (v.isEmpty) return null;
  if (v.startsWith('กำลังออก')) return 'ongoing';
  if (v.startsWith('จบ')) return 'completed';
  final lower = v.toLowerCase();
  return switch (lower) {
    'ongoing' || 'publishing' => 'ongoing',
    'completed' || 'complete' || 'finished' => 'completed',
    _ => null,
  };
}

/// Cover `<img>` sources point at Next's optimizer
/// (`/_next/image?url=<encoded absolute>&w=…`); the reader wants the media
/// URL itself, so the `url` query parameter is unwrapped first.
String? oremangaCoverUrl(String? raw) {
  var u = raw?.trim() ?? '';
  if (u.isEmpty) return null;
  u = u.replaceAll('&amp;', '&');
  if (u.contains('/_next/image')) {
    final inner = Uri.tryParse(u)?.queryParameters['url'];
    if (inner != null && inner.isNotEmpty) u = inner;
  }
  if (u.startsWith('http://') || u.startsWith('https://')) return u;
  return Uri.parse(oremangaBase).resolve(u).toString();
}

int? _isoMs(String? iso) {
  if (iso == null || iso.isEmpty) return null;
  return DateTime.tryParse(iso)?.millisecondsSinceEpoch;
}

/// `<time dateTime="…">` — the DOM lowercases attribute names, but accept
/// the source spelling too.
String? _timeAttr(html_dom.Element? time) {
  if (time == null) return null;
  return time.attributes['datetime'] ?? time.attributes['dateTime'];
}

/// `/manga/<slug>` exactly (chapter links have one more segment and are
/// rejected). Absolute URLs are accepted as well.
String? _seriesPath(String? href) {
  if (href == null || href.isEmpty) return null;
  final u = Uri.tryParse(href);
  if (u == null) return null;
  final segs = u.pathSegments.where((s) => s.isNotEmpty).toList();
  if (segs.length != 2 || segs[0] != 'manga') return null;
  return '/manga/${segs[1]}';
}

html_dom.Element? _closestLi(html_dom.Element e) {
  html_dom.Node? n = e.parent;
  while (n != null) {
    if (n is html_dom.Element && n.localName == 'li') return n;
    n = n.parent;
  }
  return null;
}

bool _hasAdultBadge(html_dom.Element root) {
  for (final s in root.querySelectorAll('span')) {
    if (s.text.trim() == '18+') return true;
  }
  return false;
}

// --- listings ---------------------------------------------------------------

/// One tile of the "อัปเดตล่าสุด" grid (`/latest`, `/latest/page/N`, and the
/// homepage section). Tiles are `li > a[href="/manga/<slug>"]` carrying a
/// cover, a title span and a short chapter `<ul>` whose rows hold the label
/// and an absolute `<time dateTime>`. The same function reads the genre
/// grid too, whose cards swap the title span for an `h3` and omit chapters.
List<SourceSeries> parseOremangaUpdateTiles(String body) =>
    _tiles(body, updates: true);

/// Genre-page cards: cover + `h3`, an `18+` badge on adult titles, no
/// chapter rows (so no type/chapter hint).
List<SourceSeries> parseOremangaCards(String body) =>
    _tiles(body, updates: false);

List<SourceSeries> _tiles(String body, {required bool updates}) {
  final doc = html_parser.parse(body);
  final scope = updates
      ? (doc.querySelector('section[aria-labelledby="latest"]') ??
          doc.querySelector('ol.grid') ??
          doc.documentElement)
      : (doc.querySelector('ul.grid-cols-2') ?? doc.documentElement);
  if (scope == null) return const [];
  final out = <SourceSeries>[];
  final seen = <String>{};
  for (final a in scope.querySelectorAll('a[href]')) {
    final path = _seriesPath(a.attributes['href']);
    if (path == null) continue;
    final li = _closestLi(a);
    if (li == null) continue;
    final titleEl = (updates
            ? (li.querySelector('span.line-clamp-2') ?? li.querySelector('h3'))
            : (li.querySelector('h3') ?? li.querySelector('span.line-clamp-2'))) ??
        a.querySelector('span.line-clamp-2');
    final title = titleEl?.text.trim() ?? '';
    if (title.isEmpty || !seen.add(path)) continue;
    final chapterA = li.querySelector('a[href*="/chapter-"]');
    out.add(SourceSeries(
      url: '$oremangaBase$path',
      title: title,
      coverUrl: oremangaCoverUrl(li.querySelector('img')?.attributes['src']),
      chapterCountHint: parseChapterNumber(
              chapterA?.querySelector('span.truncate')?.text ?? '')
          ?.toInt(),
      type: _tileType(li),
      lastUpdatedMs: _isoMs(_timeAttr(li.querySelector('time'))),
      isAdult: _hasAdultBadge(li),
    ));
  }
  return out;
}

String? _tileType(html_dom.Element li) {
  for (final s in li.querySelectorAll('span.absolute')) {
    final type = oremangaTypeOf(s.text);
    if (type != null) return type;
  }
  return null;
}

/// Absolute stamps for the browse feed's age chips — the rebuilt homepage
/// renders `<time dateTime>` inside its update tiles, so no relative-label
/// anchoring is needed any more.
List<SourceRecentStamp> parseOremangaRecentStamps(String body) {
  final doc = html_parser.parse(body);
  final scope = doc.querySelector('section[aria-labelledby="latest"]') ??
      doc.querySelector('ol.grid') ??
      doc.documentElement;
  if (scope == null) return const [];
  final out = <SourceRecentStamp>[];
  final seen = <String>{};
  for (final a in scope.querySelectorAll('a[href]')) {
    final path = _seriesPath(a.attributes['href']);
    if (path == null) continue;
    final li = _closestLi(a);
    if (li == null) continue;
    final title = (li.querySelector('span.line-clamp-2') ??
            li.querySelector('h3'))
        ?.text
        .trim() ??
        '';
    final stamp = _isoMs(_timeAttr(li.querySelector('time')));
    if (title.isEmpty || stamp == null || !seen.add(path)) continue;
    final chapterA = li.querySelector('a[href*="/chapter-"]');
    out.add(SourceRecentStamp(
      title,
      '$oremangaBase$path',
      stamp,
      coverUrl: oremangaCoverUrl(li.querySelector('img')?.attributes['src']),
      chapterCountHint:
          parseChapterNumber(chapterA?.querySelector('span.truncate')?.text ?? '')
              ?.toInt(),
    ));
  }
  return out;
}

/// Footer genre menu on any page: `/genre/<term>` anchors, deduped by term.
/// Terms may be ASCII slugs or the site's hex-encoded Thai slugs; either is
/// passed back verbatim to [Source.browseGenre].
List<SourceGenre> parseOremangaGenres(String body) {
  final doc = html_parser.parse(body);
  final out = <SourceGenre>[];
  final seen = <String>{};
  for (final a in doc.querySelectorAll('a[href*="/genre/"]')) {
    final segs = Uri.tryParse(a.attributes['href'] ?? '')?.pathSegments ?? const <String>[];
    final parts = segs.where((s) => s.isNotEmpty).toList();
    final name = a.text.trim();
    if (parts.isEmpty || name.isEmpty) continue;
    final term = parts.last;
    if (!seen.add(term)) continue;
    out.add(SourceGenre(name: name, term: term));
  }
  return out;
}

/// Search hits from `GET /api/v1/search?q=…&page=N`:
/// `{"hits":[{"slug","titleTh","titleEn","type","latestChapter",
/// "contentRating","cover","lastChapterAt"}],"total","page","hasMore"}`.
List<SourceSeries> parseOremangaSearchJson(String body) {
  Object? decoded;
  try {
    decoded = jsonDecode(body);
  } on FormatException {
    return const [];
  }
  if (decoded is! Map) return const [];
  final hits = decoded['hits'];
  if (hits is! List) return const [];
  final out = <SourceSeries>[];
  final seen = <String>{};
  for (final h in hits) {
    if (h is! Map) continue;
    final slug = (h['slug'] as String?)?.trim() ?? '';
    if (slug.isEmpty) continue;
    final url = '$oremangaBase/manga/$slug';
    if (!seen.add(url)) continue;
    var title = (h['titleTh'] as String?)?.trim() ?? '';
    if (title.isEmpty) title = (h['titleEn'] as String?)?.trim() ?? '';
    if (title.isEmpty) continue;
    final latest = h['latestChapter'];
    out.add(SourceSeries(
      url: url,
      title: title,
      coverUrl: oremangaCoverUrl(h['cover'] as String?),
      chapterCountHint: latest is num ? latest.toInt() : null,
      type: oremangaTypeOf(h['type'] as String?),
      lastUpdatedMs: _isoMs(h['lastChapterAt'] as String?),
      // "15" is a teen rating; only "18" is the adult shelf.
      isAdult: h['contentRating'] == '18',
    ));
  }
  return out;
}

// --- detail -----------------------------------------------------------------

/// Series page (`/manga/<slug>`): `h1` title, a `<p>` header line
/// `<type> · <status>`, the `series-cover` image, a `p.whitespace-pre-line`
/// synopsis (empty on some titles), `rounded-full` genre chips, and the
/// chapter panel `section[aria-labelledby="chapters"]` whose server HTML
/// lists only a WINDOW (first + newest ~30) of the chapters. The panel's
/// `h2 .tnum` carries the true total, and the missing numbers are
/// synthesized by URL pattern (a wrong guess only breaks that one row in
/// the reader; verified chapter-8/9 URLs answer 200 on the live site).
SourceSeriesDetail parseOremangaDetail(String body, String sourceUrl) {
  final doc = html_parser.parse(body);
  final h1 = doc.querySelector('h1');
  final title = h1?.text.trim() ?? '';
  if (h1 == null || title.isEmpty) {
    throw SourceException(
      'oremanga',
      SourceErrorKind.parse,
      detail: 'no series title on $sourceUrl',
    );
  }

  var typeLine = '';
  final kids = h1.parent?.children ?? const <html_dom.Element>[];
  final at = kids.indexOf(h1);
  if (at > 0) typeLine = kids[at - 1].text.trim();
  final parts = typeLine.split('·').map((s) => s.trim()).toList();
  final type = parts.isEmpty ? null : oremangaTypeOf(parts.first);
  final status = parts.length > 1 ? oremangaStatusOf(parts[1]) : null;

  final desc = doc.querySelector('p.whitespace-pre-line')?.text.trim() ?? '';
  final tags = <String>[];
  for (final a in doc.querySelectorAll('a[href*="/genre/"]')) {
    if (!(a.attributes['class'] ?? '').contains('rounded-full')) continue;
    final name = a.text.trim();
    if (name.isNotEmpty && !tags.contains(name)) tags.add(name);
  }

  final chapters = <SourceChapter>[];
  final numbers = <double>{};
  String? slug;
  for (final a in doc.querySelectorAll(
      'section[aria-labelledby="chapters"] ol li a[href*="/chapter-"]')) {
    final href = a.attributes['href'] ?? '';
    final segs = Uri.tryParse(href)?.pathSegments.where((s) => s.isNotEmpty).toList() ??
        const <String>[];
    if (segs.length < 3) continue;
    slug ??= segs[1];
    final label = a.querySelector('span.tnum')?.text.trim() ?? '';
    final number = parseChapterNumber(label);
    if (number == null || !numbers.add(number)) continue;
    chapters.add(SourceChapter(
      url: '$oremangaBase/${segs.join('/')}',
      title: label.isEmpty ? 'ตอนที่ ${formatChapterNumber(number)}' : label,
      number: number,
      uploadedAt: _isoMs(_timeAttr(a.querySelector('time'))),
    ));
  }
  chapters.sort((a, b) => a.number.compareTo(b.number));

  // The panel header's total counts chapters the HTML never renders; fill
  // every missing integer up to the largest listed number, never past the
  // site's own total.
  final total = int.tryParse(
      doc.querySelector('#chapters .tnum')?.text.trim() ?? '');
  if (total != null && slug != null && chapters.length < total) {
    final max = chapters.isEmpty ? total.toDouble() : chapters.last.number;
    for (var n = 1.0; n <= max && chapters.length < total; n += 1) {
      if (numbers.contains(n)) continue;
      chapters.add(SourceChapter(
        url: '$oremangaBase/manga/$slug/chapter-${formatChapterNumber(n)}',
        title: 'ตอนที่ ${formatChapterNumber(n)}',
        number: n,
      ));
    }
    chapters.sort((a, b) => a.number.compareTo(b.number));
  }

  return SourceSeriesDetail(
    title: title,
    // The rebuilt detail page has no second-title field; the search API's
    // titleEn is the only English copy and is not reachable from here.
    description: desc.isEmpty ? null : desc,
    tags: tags,
    type: type,
    status: status,
    coverUrl: oremangaCoverUrl(
        doc.querySelector('div.series-cover img')?.attributes['src']),
    chapters: chapters,
  );
}

// --- legacy URLs ------------------------------------------------------------

/// Legacy chapter URLs stored by installs that read the old WordPress site:
/// `/<slug>/<n>-<slug>/` (no redirect on the rebuilt site — it answers
/// 404). The rewritten `/manga/<slug>/chapter-<n>` is what the reader must
/// request. Anything else is returned unchanged.
String oremangaLegacyChapterUrl(String url) {
  final u = Uri.tryParse(url);
  if (u == null) return url;
  final segs = u.pathSegments.where((s) => s.isNotEmpty).toList();
  if (segs.length != 2) return url;
  final m = RegExp(r'^(\d+(?:\.\d+)?)-(.+)$').firstMatch(segs[1]);
  if (m == null || m.group(2) != segs[0]) return url;
  return '$oremangaBase/manga/${segs[0]}/chapter-${m.group(1)}';
}
