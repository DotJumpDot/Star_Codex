import 'dart:convert';

import 'package:html/dom.dart' as html_dom;
import 'package:html/parser.dart' as html_parser;

import '../../../core/utils/thai.dart';
import '../source_api.dart';

/// Pure parsers for the rebuilt bully-manga.com (Next.js App Router, probed
/// live 2026-12-06). The old custom engine (`.mc-*` cards, `IMAGE_MAP`) is
/// gone: listings are `article.card[data-slug]`, and the reader page list
/// ships in the RSC flight payload. Nothing here does network I/O.
const bullyBase = 'https://bully-manga.com';

/// The site's card/detail type labels. Listing metas combine type + country
/// ("มังงะเกาหลี", "มังงะจีน") and sometimes append genres after a middle
/// dot ("มังงะ · ต่อสู้"); the detail badge says just "มังงะ".
String? bullyTypeOf(String? raw) {
  final v = raw?.trim() ?? '';
  if (v.isEmpty) return null;
  final lower = v.toLowerCase();
  if (v.contains('เกาหลี') || lower.contains('manhwa')) return 'manhwa';
  if (v.contains('จีน') || lower.contains('manhua')) return 'manhua';
  if (v.startsWith('มังงะ') || lower.startsWith('manga')) return 'manga';
  return null;
}

/// Relative chapter labels on cards/series rows: "วันนี้", "เมื่อวาน", or a
/// bare "N วัน" (the rebuilt site dropped the "ที่แล้ว" marker). The site
/// shows nothing finer than a DAY on its cards, so "today" can only mean
/// "the moment we fetched" — callers inject [nowMs] in tests; `now - N·unit`
/// matches the old adapter's approximation. That fetch-moment value is a
/// FIRST SIGHTING, not a date: the browse repo keeps it sticky
/// (`feed_sticky.dart`) and the chapter store only ever tightens it
/// (`tightenStamp`) — a refetch must never read the same chapter as new.
int? bullyStampMs(String? raw, {int? nowMs}) {
  final s = raw?.trim() ?? '';
  if (s.isEmpty) return null;
  final now = nowMs ?? DateTime.now().millisecondsSinceEpoch;
  if (s == 'วันนี้' || s == 'เมื่อสักครู่') return now;
  if (s == 'เมื่อวาน') return now - const Duration(days: 1).inMilliseconds;
  return parseRelativeStamp(s, nowMs: now);
}

/// Whether a card/row label is only DAY-precise ("วันนี้", "เมื่อวาน",
/// "N วัน", "N สัปดาห์" …): its stamp is a first-sighting estimate
/// ([bullyStampMs]), so a stored date for the same chapter is allowed to
/// tighten it. Minute/hour labels are precise enough to stand alone.
bool bullyLabelIsDayLevel(String? raw) {
  final s = raw?.trim() ?? '';
  if (s == 'วันนี้' || s == 'เมื่อวาน') return true;
  if (s.isEmpty || s == 'เมื่อสักครู่') return false;
  return RegExp(r'\d+\s*(วัน|สัปดาห์|เดือน|ปี)').hasMatch(s);
}

/// The series page's ONE exact time: the stats block's "อัปเดต" cell
/// renders `<time datetime="2026-12-06T20:53:48">18 นาทีที่แล้ว</time>`
/// (live 2026-12-06) — the newest chapter's publish time. Chapter ROWS
/// carry only relative text. The attribute has no offset: the site
/// renders Bangkok wall time, the device zone of this app's user. Null
/// when the page has none (then the newest row's label is all we have).
int? bullySeriesUpdatedMs(html_dom.Document doc) {
  final attr = doc
          .querySelector('dl.d-stats time[datetime]')
          ?.attributes['datetime']
          ?.trim() ??
      '';
  if (attr.isEmpty) return null;
  return DateTime.tryParse(attr)?.millisecondsSinceEpoch;
}

final RegExp _chapterPathRe = RegExp(r'-ep\d+(?:\.\d+)?$');

// --- listings ---------------------------------------------------------------

/// Series cards from the `/genres/all` feed, a genre page, or a search page
/// (all render `article.card[data-slug]`). Cover rides in `data-src` behind
/// a placeholder on lazy cards. The newest chapter row (`a.card__go`) gives
/// both the hint and the tile's relative date.
List<SourceSeries> parseBullyCards(
  String body, {
  String baseUrl = bullyBase,
  int? nowMs,
}) {
  final doc = html_parser.parse(body);
  final out = <SourceSeries>[];
  final seen = <String>{};
  for (final card in doc.querySelectorAll('article.card')) {
    final anchor = card.querySelector('h3.card__title a[href]');
    final url = _resolveUrl(baseUrl, anchor?.attributes['href'] ?? '');
    final title = anchor?.text.trim() ?? '';
    if (anchor == null || url == null || title.isEmpty) continue;
    // Defensive: the old search index also returned chapter pages.
    final segs = _safePathSegments(url);
    if (segs == null || segs.isEmpty || _chapterPathRe.hasMatch(segs.last)) {
      continue;
    }
    if (!seen.add(url)) continue;

    final img = card.querySelector('.card__cover img') ?? card.querySelector('img');
    final dateText =
        card.querySelector('.card__eps a.card__go span')?.text.trim() ?? '';
    out.add(
      SourceSeries(
        url: url,
        title: title,
        coverUrl: _cleanUrl(img?.attributes['data-src'], baseUrl) ??
            _cleanUrl(img?.attributes['src'], baseUrl),
        chapterCountHint: parseChapterNumber(
          card.querySelector('span.card__ch.num')?.text ?? '',
        )?.toInt(),
        type: bullyTypeOf(card.querySelector('p.card__meta')?.text),
        lastUpdatedMs: bullyStampMs(dateText, nowMs: nowMs),
        lastUpdatedIsDayLevel: bullyLabelIsDayLevel(dateText),
        isAdult: _hasAdultBadge(card),
      ),
    );
  }
  return out;
}

/// Genre menu from the facet nav: `a[href="/genres/<Term>"]`, deduped by
/// term; `all` is the feed itself, not a genre.
List<SourceGenre> parseBullyGenres(String body) {
  final doc = html_parser.parse(body);
  final out = <SourceGenre>[];
  final seen = <String>{};
  for (final a in doc.querySelectorAll('a[href*="/genres/"]')) {
    final segs = _safePathSegments(a.attributes['href'] ?? '');
    final name = a.text.trim();
    if (segs == null || segs.length != 2 || segs.first != 'genres') continue;
    if (name.isEmpty) continue;
    final term = segs[1];
    if (term == 'all' || !seen.add(term)) continue;
    out.add(SourceGenre(name: name, term: term));
  }
  return out;
}

// --- detail -----------------------------------------------------------------

/// Series page (`/<slug>`): `h1.d-title` carries a `span.d-title__pre`
/// prefix ("มังงะ เรื่อง ") to strip, `a.status.d-type` the type,
/// `p.d-sum` the synopsis (with literal `**` markers), `a.chip` the genre
/// tags, and `a.ch` the server-rendered chapter WINDOW. The page's own
/// total (`dl.d-stats` "ตอนทั้งหมด", `small.num` "N ตอน") is authoritative:
/// missing chapter numbers are synthesized by the permanent
/// `/<slug>-ep<N>` URL pattern, like the oremanga rebuild. The server shows
/// no publication status, so [SourceSeriesDetail.status] stays null.
SourceSeriesDetail? parseBullyDetail(
  String body,
  String sourceUrl, {
  String baseUrl = bullyBase,
  int? nowMs,
}) {
  final doc = html_parser.parse(body);
  final h1 = doc.querySelector('h1.d-title');
  if (h1 == null) return null;
  final pre = h1.querySelector('.d-title__pre')?.text ?? '';
  var title = h1.text.trim();
  if (pre.isNotEmpty && title.startsWith(pre)) {
    title = title.substring(pre.length).trim();
  }
  if (title.isEmpty) return null;

  final typeAnchor = doc.querySelector('a.d-type');
  final type = bullyTypeOf(typeAnchor?.text) ??
      _typeFromGenreHref(typeAnchor?.attributes['href']);

  final desc = doc.querySelector('p.d-sum')?.text.trim().replaceAll('**', '');
  final tags = <String>[];
  for (final a in doc.querySelectorAll('a.chip')) {
    final name = a.text.trim();
    if (name.isNotEmpty && !tags.contains(name)) tags.add(name);
  }

  final chapters = <SourceChapter>[];
  final numbers = <double>{};
  for (final a in doc.querySelectorAll('a.ch[href]')) {
    final href = a.attributes['href'] ?? '';
    final url = _resolveUrl(sourceUrl, href);
    if (url == null) continue;
    final noEl = a.querySelector('span.ch__no');
    // The newest row carries a nested <small>ล่าสุด</small> badge; it is
    // not part of the label.
    noEl?.querySelector('small')?.remove();
    final label = noEl?.text.trim() ?? '';
    final number =
        parseChapterNumber(label) ?? _epNumberFromHref(href);
    if (number == null || !numbers.add(number)) continue;
    chapters.add(
      SourceChapter(
        url: url,
        title: label.isEmpty ? 'ตอนที่ ${formatChapterNumber(number)}' : label,
        number: number,
        uploadedAt: bullyStampMs(
          a.querySelector('span.ch__meta time')?.text,
          nowMs: nowMs,
        ),
      ),
    );
  }

  final total = _chapterTotal(doc);
  final slug = _slugOf(sourceUrl);
  if (total != null && slug != null && chapters.length < total &&
      total > 0 && total <= 20000) {
    for (var n = 1.0; n <= total; n += 1) {
      if (numbers.contains(n)) continue;
      chapters.add(
        SourceChapter(
          url: '$baseUrl/$slug-ep${n.toInt().toString().padLeft(4, '0')}',
          title: 'ตอนที่ ${formatChapterNumber(n)}',
          number: n,
        ),
      );
    }
  }
  chapters.sort((a, b) => a.number.compareTo(b.number));

  // The header's exact "updated" time belongs to the newest chapter. Its
  // row label is only day-precise ("วันนี้" → the fetch moment); the
  // exact value is what lets the stored date tighten to the truth
  // instead of staying at first sighting.
  final updatedMs = bullySeriesUpdatedMs(doc);
  if (updatedMs != null && chapters.isNotEmpty) {
    final last = chapters.last;
    chapters[chapters.length - 1] = SourceChapter(
      url: last.url,
      title: last.title,
      number: last.number,
      uploadedAt: updatedMs,
    );
  }

  return SourceSeriesDetail(
    title: title,
    // The rebuilt page shows no second title.
    description: (desc == null || desc.isEmpty) ? null : desc,
    tags: tags,
    type: type,
    // No status field on the rebuilt series page (probed 2026-12-06).
    status: null,
    coverUrl: _cleanUrl(
          doc.querySelector('.d-cover img')?.attributes['data-src'],
          baseUrl,
        ) ??
        _cleanUrl(doc.querySelector('.d-cover img')?.attributes['src'], baseUrl),
    chapters: chapters,
  );
}

/// `dl.d-stats` "ตอนทั้งหมด" (comma-grouped), else the chapter panel's
/// `small.num` "1,200 ตอน". Null when neither parses.
int? _chapterTotal(html_dom.Document doc) {
  for (final stat in doc.querySelectorAll('dl.d-stats .stat')) {
    if (stat.querySelector('dt')?.text.trim() != 'ตอนทั้งหมด') continue;
    final raw = stat.querySelector('dd')?.text.replaceAll(',', '').trim() ?? '';
    final n = int.tryParse(raw);
    if (n != null) return n;
  }
  final small = doc.querySelector('.chapters__ttl small.num')?.text ?? '';
  final m = RegExp(r'([\d,]+)\s*ตอน').firstMatch(small);
  return m == null ? null : int.tryParse(m.group(1)!.replaceAll(',', ''));
}

double? _epNumberFromHref(String href) {
  final m = RegExp(r'-ep(\d+(?:\.\d+)?)$').firstMatch(href);
  return m == null ? null : double.tryParse(m.group(1)!);
}

String? _typeFromGenreHref(String? href) {
  final segs = href == null ? null : _safePathSegments(href);
  if (segs == null || segs.length < 2) return null;
  return bullyTypeOf(segs.last);
}

String? _slugOf(String url) {
  final segs = _safePathSegments(url);
  if (segs == null) return null;
  final parts = segs.where((s) => s.isNotEmpty).toList();
  return parts.isEmpty ? null : parts.last;
}

// --- reader pages -----------------------------------------------------------

final RegExp _pushRe =
    RegExp(r'self\.__next_f\.push\(\[1,"((?:[^"\\]|\\.)*)"\]\)');

/// `self.__next_f.push([1,"…"])` chunk bodies, concatenated in page order —
/// a record can straddle two chunks, so join before looking for a key. A
/// malformed chunk is skipped so one bad push cannot sink the payload.
String joinBullyFlight(String body) {
  final out = StringBuffer();
  for (final m in _pushRe.allMatches(body)) {
    try {
      out.write(jsonDecode('"${m.group(1)!}"') as String);
    } on FormatException {
      // A malformed chunk must not kill the whole payload join.
    }
  }
  return out.toString();
}

/// Ordered page image URLs for one chapter page. The flight payload's
/// `"images":[…]` array is the only source — the rendered `<img class="pg">`
/// tags are placeholders pointing at `/static/brand/bully-logo-512.webp`.
/// Paths are relative (`/img/backcat/<slug>-ep<N>_<page>.jpg`) and are
/// absolutized against [baseUrl].
List<String> parseBullyPages(String body, {String baseUrl = bullyBase}) {
  final flight = joinBullyFlight(body);
  final key = RegExp(r'"images"\s*:\s*\[').firstMatch(flight);
  if (key == null) return const [];
  final raw = _balancedArray(flight, key.start);
  if (raw == null) return const [];
  Object? decoded;
  try {
    decoded = jsonDecode(raw);
  } on FormatException {
    return const [];
  }
  if (decoded is! List) return const [];
  final out = <String>[];
  for (final e in decoded) {
    if (e is! String) continue;
    final url = _cleanUrl(e, baseUrl);
    if (url != null && !out.contains(url)) out.add(url);
  }
  return out;
}

/// Balanced `[...]` starting at the first `[` after [from], quote-aware so a
/// bracket inside a string cannot end it early.
String? _balancedArray(String s, int from) {
  final start = s.indexOf('[', from);
  if (start < 0) return null;
  var depth = 0;
  var inString = false;
  var escaped = false;
  for (var i = start; i < s.length; i++) {
    final c = s[i];
    if (inString) {
      if (escaped) {
        escaped = false;
      } else if (c == '\\') {
        escaped = true;
      } else if (c == '"') {
        inString = false;
      }
      continue;
    }
    if (c == '"') {
      inString = true;
    } else if (c == '[') {
      depth++;
    } else if (c == ']') {
      depth--;
      if (depth == 0) return s.substring(start, i + 1);
    }
  }
  return null;
}

// --- helpers ----------------------------------------------------------------

bool _hasAdultBadge(html_dom.Element card) {
  for (final s in card.querySelectorAll('span, b, em')) {
    if (s.text.trim() == '18+') return true;
  }
  return false;
}

/// Resolve [href] against [base]; malformed hrefs (raw Thai, broken %)
/// return null instead of throwing — one bad anchor must never kill a whole
/// listing.
String? _resolveUrl(String base, String href) {
  if (href.isEmpty) return null;
  try {
    final resolved = Uri.parse(base).resolve(href);
    if (!resolved.isScheme('http') && !resolved.isScheme('https')) {
      return null;
    }
    return resolved.toString();
  } on Exception {
    return null;
  }
}

List<String>? _safePathSegments(String href) {
  try {
    return Uri.parse(href).pathSegments;
  } on Exception {
    return null;
  }
}

/// Null for anything the app cannot render (data: URIs, AVIF — Flutter's
/// engine has no AVIF decoder; callers fall through to the next candidate).
String? _cleanUrl(String? raw, String baseUrl) {
  if (raw == null || raw.isEmpty || raw.startsWith('data:')) return null;
  if (raw.toLowerCase().endsWith('.avif')) return null;
  return _resolveUrl(baseUrl, raw);
}

/// Stamps from the feed's newest-chapter rows for the browse age chips.
/// Best-effort hints only: the labels are relative and anchored at fetch.
List<SourceRecentStamp> parseBullyRecentStamps(
  String body, {
  String baseUrl = bullyBase,
  int? nowMs,
}) {
  final doc = html_parser.parse(body);
  final out = <SourceRecentStamp>[];
  final seen = <String>{};
  for (final card in doc.querySelectorAll('article.card')) {
    final anchor = card.querySelector('h3.card__title a[href]');
    final url = _resolveUrl(baseUrl, anchor?.attributes['href'] ?? '');
    final title = anchor?.text.trim() ?? '';
    if (url == null || title.isEmpty || !seen.add(url)) continue;
    final stamp = bullyStampMs(
      card.querySelector('.card__eps a.card__go span')?.text,
      nowMs: nowMs,
    );
    if (stamp == null) continue;
    final img = card.querySelector('.card__cover img') ?? card.querySelector('img');
    final dateText = card.querySelector('.card__eps a.card__go span')?.text;
    out.add(
      SourceRecentStamp(
        title,
        url,
        stamp,
        dayLevel: bullyLabelIsDayLevel(dateText),
        coverUrl: _cleanUrl(img?.attributes['data-src'], baseUrl) ??
            _cleanUrl(img?.attributes['src'], baseUrl),
        chapterCountHint: parseChapterNumber(
          card.querySelector('span.card__ch.num')?.text ?? '',
        )?.toInt(),
      ),
    );
  }
  return out;
}

/// Chapter URLs stored by installs that read the old site already match the
/// rebuilt engine (`/<slug>-ep<N>`), so the reader requests them verbatim —
/// this hook only pins that stay (no shim, unlike oremanga's rewrite).
String bullyChapterUrl(String storedUrl) => storedUrl;
