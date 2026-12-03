import 'dart:convert';

import 'package:html/parser.dart' as html_parser;

import '../source_api.dart';

/// ReadToon is a Next.js App-Router site (Turbopack): every page ships its
/// data in the RSC flight payload — the `self.__next_f.push([1,"…"])`
/// script chunks, JSON-string-escaped and split at arbitrary byte
/// boundaries, therefore joined then scanned (same shape Toonary uses).
///
/// Pages and the record each one carries (probed 2026-12-03):
/// - `/discover/<manga|novel>` (page 2+ `?page=N`): one props row
///   `["$","$L29",null,{"contentType":…,"content":{"content":[rows],
///   "meta":…},"genres":[filter list]}]`. Listing rows are snake_case with
///   `chapter_at` (ISO), `chapters` (newest few, `is_paid`/`price`),
///   `genres[].name`, `attributes[]` (`age_rating` R marks adult),
///   `thumbnail_url` relative to `https://w.nobuild.pro/`.
/// - `/content/<slug>`: one props row `{"content":{…}}` with the
///   camelCase detail record (`title`, `description` HTML, `genres`,
///   `attributes`, `chapters`, `thumbnailUrl`).
/// - `/content/<slug>/<no>`: the page carries a `{chapter:{…},
///   contentSlug, chapterNo}` row, but the adapter never fetches it —
///   the reader exchange works from the chapter URL alone
///   (`readtoon_reader.dart`), novels included.
///
/// The flight rows are NOT reliably line-prefixed: on the captured novel
/// detail the `1c:` row follows a rendered `</div>` with no newline, so
/// the row scanner accepts `^`, `\n` and `>` before a short hex prefix
/// and validates every candidate with a JSON decode.
const readtoonCdn = 'https://w.nobuild.pro';
const readtoonImageCdn = 'https://wd.nobuild.pro';

final RegExp _pushRe =
    RegExp(r'self\.__next_f\.push\(\[1,"((?:[^"\\]|\\.)*)"\]\)');
final RegExp _rowMarkRe = RegExp(r'(?:^|[\n>])([0-9a-f]{1,3}):');

/// Joins the escaped flight chunks into the decoded payload stream.
String joinReadtoonFlight(String body) {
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

/// Every flight value that is standalone JSON (module references such as
/// `I[123,…]` and plain strings are skipped).
List<Object?> readtoonFlightRows(String flight) {
  final out = <Object?>[];
  for (final m in _rowMarkRe.allMatches(flight)) {
    final start = m.end;
    var end = flight.indexOf('\n', start);
    if (end < 0) end = flight.length;
    try {
      out.add(jsonDecode(flight.substring(start, end)));
    } on FormatException {
      // Not a JSON row.
    }
  }
  return out;
}

Map<String, Object?>? _propsOf(Object? row) {
  if (row is Map<String, Object?>) return row;
  if (row is List && row.length > 3 && row[3] is Map<String, Object?>) {
    return row[3] as Map<String, Object?>;
  }
  return null;
}

List<Map<String, Object?>> _propRows(String body) {
  final out = <Map<String, Object?>>[];
  for (final row in readtoonFlightRows(joinReadtoonFlight(body))) {
    final props = _propsOf(row);
    if (props != null) out.add(props);
  }
  return out;
}

/// The discover page's listing props (contentType/content/genres), or
/// null when the payload has no listing row (parse failure / empty shell).
Map<String, Object?>? readtoonListingProps(String body) {
  for (final props in _propRows(body)) {
    final content = props['content'];
    if (props['contentType'] is String &&
        content is Map<String, Object?> &&
        content['content'] is List) {
      return props;
    }
  }
  return null;
}

/// The detail record (`/content/<slug>`), or null when absent.
Map<String, Object?>? readtoonDetailRecord(String body) {
  for (final props in _propRows(body)) {
    final content = props['content'];
    if (content is Map<String, Object?> && content['chapters'] is List) {
      return content;
    }
  }
  return null;
}

/// Listing rows → cards. [catalog] is the catalog that was requested
/// (`manga`/`novel`): listing rows carry no type, and every ReadToon
/// comic is a vertical-scroll webtoon → `manhwa`; novels → `novel`.
List<SourceSeries> parseReadtoonListing(String body,
    {required String catalog}) {
  final props = readtoonListingProps(body);
  if (props == null) return const [];
  final content = props['content'] as Map<String, Object?>;
  final type = catalog == 'novel' ? 'novel' : 'manhwa';
  final out = <SourceSeries>[];
  final seen = <String>{};
  for (final raw in content['content'] as List<Object?>) {
    if (raw is! Map<String, Object?>) continue;
    final slug = (raw['slug'] as String?)?.trim() ?? '';
    final title = (raw['title'] as String?)?.trim() ?? '';
    if (slug.isEmpty || title.isEmpty) continue;
    if (!seen.add(slug)) continue;
    final attrs = readtoonAttributes(raw['attributes']);
    out.add(SourceSeries(
      url: 'https://readtoon.com/content/$slug',
      title: title,
      coverUrl: readtoonCdnUrl(raw['thumbnail_url']),
      chapterCountHint: readtoonChapterHint(raw['chapters']),
      type: type,
      lastUpdatedMs: readtoonIsoToMs(raw['chapter_at']),
      genres: readtoonGenreNames(raw['genres']),
      isAdult: attrs['age_rating'] == 'R',
    ));
  }
  return out;
}

/// The genre filter list embedded in a discover page (34 entries; the
/// same slugs for both catalogs, `uncolored` is manga-only).
List<SourceGenre> parseReadtoonGenres(String body) {
  final props = readtoonListingProps(body);
  final raw = props?['genres'];
  if (raw is! List) return const [];
  final out = <SourceGenre>[];
  final seen = <String>{};
  for (final g in raw) {
    if (g is! Map<String, Object?>) continue;
    final term = (g['slug'] as String?)?.trim() ?? '';
    var name = (g['name'] as String?)?.trim() ?? '';
    if (term.isEmpty || !seen.add(term)) continue;
    if (name.isEmpty) name = term;
    out.add(SourceGenre(name: name, term: term));
  }
  return out;
}

/// Detail record → [SourceSeriesDetail]. Free chapters only (decision D:
/// paid rows are never requested); ascending by number; chapter URL
/// `/content/<slug>/<no>`.
SourceSeriesDetail? parseReadtoonDetail(String body, String sourceUrl) {
  final content = readtoonDetailRecord(body);
  if (content == null) return null;

  final title = (content['title'] as String?)?.trim() ?? '';
  final slug = (content['slug'] as String?)?.trim() ?? _slugFromUrl(sourceUrl);
  final attrs = readtoonAttributes(content['attributes']);
  final genres = readtoonGenreNames(content['genres']);

  final description = _readtoonHtmlToText(content['description'] as String?) ??
      _plainText(content['shortDescription'] as String?);
  final alt = (attrs['alternative_title'] ?? '').trim();

  final tags = <String>[
    ...genres,
    for (final e in attrs.entries)
      // The alt title is a title (altTitles), the age rating is mapped
      // to the app's stored "18+" marker instead of a raw "G"/"R" chip.
      if (e.key != 'alternative_title' &&
          e.key != 'age_rating' &&
          e.value.trim().isNotEmpty)
        e.value.trim(),
    if (attrs['age_rating'] == 'R') '18+',
  ];

  final chapters = <SourceChapter>[];
  final seen = <String>{};
  for (final raw in content['chapters'] as List<Object?>) {
    if (raw is! Map<String, Object?>) continue;
    if (raw['isPaid'] != false) continue; // free rows only
    final no = (raw['no'] as num?)?.toDouble();
    if (no == null) continue;
    final url = 'https://readtoon.com/content/$slug/${fmtReadtoonNo(no)}';
    if (!seen.add(url)) continue;
    final name = (raw['name'] as String?)?.trim() ?? '';
    chapters.add(SourceChapter(
      url: url,
      title: 'ตอนที่ ${fmtReadtoonNo(no)}${name.isEmpty ? '' : '  $name'}',
      number: no,
      uploadedAt: readtoonIsoToMs(raw['publishedAt'] ?? raw['createdAt']),
    ));
  }
  chapters.sort((a, b) => a.number.compareTo(b.number));

  return SourceSeriesDetail(
    title: title.isNotEmpty ? title : (slug.isEmpty ? sourceUrl : slug),
    altTitles: alt.isEmpty ? const [] : [alt],
    description: description,
    tags: tags,
    type: content['type'] == 'novel' ? 'novel' : 'manhwa',
    status: _normalizeStatus(attrs['status']),
    coverUrl: readtoonCdnUrl(content['thumbnailUrl']),
    chapters: chapters,
  );
}

/// Novel chapter body: the decrypted payload's `result.text` is sanitized
/// HTML with one `<p>` per paragraph (`white-space: pre-wrap`). The site
/// renders it into a client-built `div.prose`, so it is parsed as a
/// fragment and paragraphs are joined by blank lines.
String? parseReadtoonNovelHtml(String? html) {
  if (html == null || html.trim().isEmpty) return null;
  final fragment = html_parser.parseFragment(html);
  final paragraphs = <String>[];
  final pNodes = fragment.querySelectorAll('p');
  if (pNodes.isNotEmpty) {
    for (final p in pNodes) {
      final text = _plainText(p.text);
      if (text != null) paragraphs.add(text);
    }
  } else {
    for (final node in fragment.nodes) {
      final text = _plainText(node.text);
      if (text != null) paragraphs.add(text);
    }
  }
  return paragraphs.isEmpty ? null : paragraphs.join('\n\n');
}

// --- shared field helpers ----------------------------------------------------

/// `[{"key":"age_rating","value":"R"}, …]` → `{age_rating: R}`.
Map<String, String> readtoonAttributes(Object? raw) {
  final out = <String, String>{};
  if (raw is! List) return out;
  for (final a in raw) {
    if (a is! Map<String, Object?>) continue;
    final key = a['key'];
    final value = a['value'];
    if (key is String && value is String && key.isNotEmpty) {
      out[key] = value;
    }
  }
  return out;
}

/// Genre names off a card/detail record (bilingual, e.g.
/// "Yaoi มังงะวาย" — the Mix tab's yaoi regex matches them).
List<String> readtoonGenreNames(Object? raw) {
  final out = <String>[];
  if (raw is! List) return out;
  for (final g in raw) {
    if (g is! Map<String, Object?>) continue;
    final name = (g['name'] as String?)?.trim() ?? '';
    if (name.isNotEmpty) out.add(name);
  }
  return out;
}

/// Relative CDN paths (`content/<id>/<uuid>.webp`) resolve against
/// `https://w.nobuild.pro`; the detail record's cover carries a leading
/// slash, the reader flight's does not — both end up absolute.
String? readtoonCdnUrl(Object? raw) {
  if (raw is! String) return null;
  var path = raw.trim();
  if (path.isEmpty) return null;
  if (path.startsWith('http://') || path.startsWith('https://')) return path;
  while (path.startsWith('/')) {
    path = path.substring(1);
  }
  if (path.isEmpty) return null;
  return '$readtoonCdn/$path';
}

int? readtoonIsoToMs(Object? iso) {
  if (iso is! String || iso.isEmpty) return null;
  return DateTime.tryParse(iso)?.millisecondsSinceEpoch;
}

/// `920.0` → `920`, `155.5` → `155.5` for URL building.
String fmtReadtoonNo(double no) =>
    no == no.roundToDouble() ? no.toInt().toString() : no.toString();

/// Newest FREE chapter number among a listing row's newest chapters.
/// Paid rows never supply the hint (their number is not readable).
int? readtoonChapterHint(Object? chapters) {
  if (chapters is! List) return null;
  double? best;
  for (final c in chapters) {
    if (c is! Map<String, Object?>) continue;
    if (c['is_paid'] != false) continue;
    final no = (c['no'] as num?)?.toDouble();
    if (no != null && (best == null || no > best)) best = no;
  }
  return best?.toInt();
}

/// `attributes.status` is the story status (`ongoing`/`completed`); the
/// record's own `status` is the publication state (`published`).
String? _normalizeStatus(String? raw) {
  final v = raw?.trim().toLowerCase();
  if (v == null || v.isEmpty) return null;
  return switch (v) {
    'completed' || 'complete' || 'finished' || 'จบ' => 'completed',
    'ongoing' || 'publishing' || 'ไม่จบ' => 'ongoing',
    _ => v,
  };
}

String _slugFromUrl(String url) {
  final segs = Uri.tryParse(url)?.pathSegments ?? const <String>[];
  final i = segs.indexOf('content');
  if (i >= 0 && i + 1 < segs.length) return segs[i + 1];
  return '';
}

String? _plainText(String? raw) {
  if (raw == null) return null;
  final text = raw
      .replaceAll('\u00A0', ' ')
      .replaceAll(RegExp(r'[ \t]+'), ' ')
      .trim();
  return text.isEmpty ? null : text;
}

/// Detail description arrives as HTML (`<p>…</p>`); the app renders the
/// field as plain text, so block-level nodes become `\n\n` paragraphs
/// (same treatment as the other HTML adapters).
String? _readtoonHtmlToText(String? html) {
  if (html == null || html.trim().isEmpty) return null;
  final fragment = html_parser.parseFragment(html);
  final paragraphs = <String>[];
  for (final node in fragment.nodes) {
    final text = _plainText(node.text);
    if (text != null) paragraphs.add(text);
  }
  return paragraphs.isEmpty ? null : paragraphs.join('\n\n');
}
