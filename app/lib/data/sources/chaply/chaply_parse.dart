/// Pure parsers for the Chaply JSON API + its RSC flight / novel HTML
/// (no I/O — fixture-tested). [ChaplySource] owns the HTTP.
library;

import 'dart:convert';

import 'package:html/parser.dart' as html_parser;

import '../../../core/utils/thai.dart';
import '../source_api.dart';

const chaplyBase = 'https://www.chaply.net';
const chaplyApi = 'https://api.chaply.net/api';

String _str(Object? v) => v is String ? v : (v == null ? '' : '$v');

int? _intOf(Object? v) {
  if (v is num) return v.toInt();
  return int.tryParse(_str(v).trim());
}

/// Chaply dates arrive as ISO-8601 UTC strings (detail/episodes) or Unix
/// SECONDS numbers (search/category listings). Normalize to epoch ms; a
/// value above 1e11 is already milliseconds.
int? chaplyTimestampMs(Object? raw) {
  if (raw is num) {
    final value = raw.toInt();
    if (value <= 0) return null;
    return value > 100000000000 ? value : value * 1000;
  }
  if (raw is String) {
    final s = raw.trim();
    if (s.isEmpty) return null;
    final numeric = int.tryParse(s);
    if (numeric != null) return chaplyTimestampMs(numeric);
    return DateTime.tryParse(s)?.millisecondsSinceEpoch;
  }
  return null;
}

String? chaplyCoverUrl(Object? raw) {
  final value = _str(raw).trim();
  if (value.isEmpty) return null;
  if (value.startsWith('http')) return value;
  return value.startsWith('/') ? '$chaplyBase$value' : null;
}

/// Card genres. `categories` is a list of `{id,name,slug}` maps on the
/// latest/detail endpoints and a list of SLUG strings on
/// `/api/search` + `/api/categories/<slug>/contents` — both are used.
/// The site's BL marker (`bl-gl` / `BL`) additionally contributes
/// "Boys Love" so the Mix tab's yaoi filter (regex `boys love`) drops it
/// before any detail fetch.
List<String> chaplyGenresFrom(Object? raw) {
  if (raw is! List) return const [];
  final out = <String>[];
  var hasBl = false;
  for (final entry in raw) {
    String label;
    String slug;
    if (entry is Map) {
      label = _str(entry['name']).trim();
      slug = _str(entry['slug']).trim();
    } else {
      label = _str(entry).trim();
      slug = label;
    }
    final lower = slug.toLowerCase();
    if (lower == 'bl-gl' || lower == 'bl') hasBl = true;
    if (label.isNotEmpty && !out.contains(label)) out.add(label);
  }
  if (hasBl && !out.contains('Boys Love')) out.add('Boys Love');
  return out;
}

/// One listing card (feed, search, genre browse — all share the item
/// shape modulo the category/timestamp encodings handled above).
SourceSeries? chaplySeriesFromJson(Object? raw) {
  if (raw is! Map) return null;
  final title = _str(raw['title']).trim();
  final slug = _str(raw['slug']).trim();
  final wireType = _str(raw['type']).trim().toUpperCase();
  if (title.isEmpty || slug.isEmpty) return null;
  if (wireType != 'COMICS' && wireType != 'NOVEL') return null;
  final kind = wireType == 'NOVEL' ? 'novel' : 'manhwa';
  final rating = _str(raw['contentRating']).trim().toUpperCase();
  return SourceSeries(
    url: '$chaplyBase/${wireType == 'NOVEL' ? 'novels' : 'comics'}'
        '/${Uri.encodeComponent(slug)}',
    title: title,
    coverUrl: chaplyCoverUrl(raw['coverUrl']),
    chapterCountHint: _intOf(raw['totalEpisode']),
    type: kind,
    lastUpdatedMs: chaplyTimestampMs(raw['lastEpisodeAt']),
    genres: chaplyGenresFrom(raw['categories']),
    isAdult: rating.isNotEmpty && rating != 'NORMAL',
  );
}

/// `/api/contents/<slug>` data → detail fields (chapters are fetched from
/// the separate episodes endpoint by the adapter).
class ChaplyDetailData {
  const ChaplyDetailData({
    required this.id,
    required this.title,
    required this.altTitles,
    required this.description,
    required this.tags,
    required this.type,
    required this.status,
    required this.coverUrl,
  });

  final String id;
  final String title;
  final List<String> altTitles;
  final String? description;
  final List<String> tags;
  final String type;
  final String? status;
  final String? coverUrl;
}

ChaplyDetailData? chaplyDetailFromJson(Object? raw) {
  if (raw is! Map) return null;
  final id = _str(raw['id']).trim();
  final title = _str(raw['title']).trim();
  if (id.isEmpty || title.isEmpty) return null;
  final wireType = _str(raw['type']).trim().toUpperCase();
  final rating = _str(raw['contentRating']).trim().toUpperCase();
  final tags = <String>[...chaplyGenresFrom(raw['categories'])];
  for (final t in raw['tags'] as List? ?? const []) {
    final name = _str(t).trim();
    if (name.isNotEmpty && !tags.contains(name)) tags.add(name);
  }
  if (rating.isNotEmpty && rating != 'NORMAL' && !tags.contains('18+')) {
    tags.add('18+');
  }
  final altTitles = <String>[
    for (final a in raw['alterTitle'] as List? ?? const [])
      if (_str(a).trim().isNotEmpty) _str(a).trim(),
  ];
  final details = chaplyHtmlToText(_str(raw['description']));
  final short = _str(raw['shortDescription']).trim();
  final status = switch (_str(raw['contentStatus']).trim().toUpperCase()) {
    'ONGOING' => 'ongoing',
    'COMPLETED' => 'completed',
    _ => null,
  };
  return ChaplyDetailData(
    id: id,
    title: title,
    altTitles: altTitles,
    description: details.isNotEmpty ? details : (short.isEmpty ? null : short),
    tags: tags,
    type: wireType == 'NOVEL' ? 'novel' : 'manhwa',
    status: status,
    coverUrl: chaplyCoverUrl(raw['coverUrl']),
  );
}

/// One `/api/episodes/list/<contentId>` page → FREE chapters only.
/// Rows are ascending from chapter 1; `isFree == true` (price "0") is the
/// authoritative free marker — a locked row (`isFree:false, price:"2"`)
/// serves an empty reader server-side, so it is never requested
/// (decision D, no paywall work). [startIndex] is the 0-based row offset
/// of the page, used only as the number fallback.
List<SourceChapter> chaplyChaptersFromPage(
  Object? items, {
  required String seriesSlug,
  required String bookType,
  required int startIndex,
}) {
  if (items is! List) return const [];
  final out = <SourceChapter>[];
  for (var i = 0; i < items.length; i++) {
    final row = items[i];
    if (row is! Map) continue;
    if (row['isFree'] != true) continue;
    final id = _str(row['id']).trim();
    if (id.isEmpty) continue;
    final title = _str(row['title']).trim();
    final number = parseChapterNumber(title) ?? (startIndex + i + 1).toDouble();
    out.add(SourceChapter(
      // /comics/<series-slug>/<episode-id> (or /novels/…).
      url: '$chaplyBase/$bookType/${Uri.encodeComponent(seriesSlug)}/$id',
      title: title.isEmpty ? 'ตอนที่ ${formatChapterNumber(number)}' : title,
      number: number,
      uploadedAt: chaplyTimestampMs(row['createdAt']),
    ));
  }
  return out;
}

/// Joins the `self.__next_f.push([1,"…"])` chunks into one decoded flight
/// payload (each chunk body is a JSON-escaped string).
String chaplyJoinFlight(String body) {
  final out = StringBuffer();
  for (final m in RegExp(r'self\.__next_f\.push\(\[1,"((?:[^"\\]|\\.)*)"\]\)')
      .allMatches(body)) {
    try {
      out.write(jsonDecode('"${m.group(1)!}"') as String);
    } on Exception {
      // A malformed chunk must not kill the whole payload join.
    }
  }
  return out.toString();
}

/// Comic reader page list: the flight blob
/// `{"type":"comics","items":[{"key":"https://img1.chaply.net/…jpg",…}]}`
/// → ordered absolute URLs (no token, no Referer — spec §8).
List<String> chaplyComicImages(String flight) {
  const marker = '{"type":"comics","items":[';
  final start = flight.indexOf(marker);
  if (start < 0) return const [];
  final end = _balancedObjectEnd(flight, start);
  if (end < 0) return const [];
  final blob = flight.substring(start, end);
  try {
    final decoded = jsonDecode(blob);
    if (decoded is Map && decoded['items'] is List) {
      final out = <String>[];
      for (final item in decoded['items'] as List) {
        if (item is! Map) continue;
        final key = _str(item['key']).trim();
        if (key.startsWith('http')) out.add(key);
      }
      if (out.isNotEmpty) return out;
    }
  } on FormatException {
    // Fall through to the tolerant scan below.
  }
  final out = <String>[];
  for (final m in RegExp(r'"key":"((?:[^"\\]|\\.)*)"').allMatches(blob)) {
    final url = _unescape(m.group(1)!);
    if (url.startsWith('http')) out.add(url);
  }
  return out;
}

/// Novel reader body: the server-rendered `div.tiptap ProseMirror` (or a
/// bare `.ProseMirror`) paragraphs, in order. Still font-ciphered —
/// [chaplyDecode] turns it into Thai. Empty when no prose div is present.
List<String> chaplyNovelParagraphs(String body) {
  final doc = html_parser.parse(body);
  final div =
      doc.querySelector('div.tiptap') ?? doc.querySelector('div.ProseMirror');
  if (div == null) return const [];
  final out = <String>[];
  for (final p in div.querySelectorAll('p')) {
    final text = p.text
        .replaceAll('\u00A0', ' ')
        .replaceAll(RegExp(r'[ \t]+'), ' ')
        .trim();
    if (text.isNotEmpty) out.add(text);
  }
  return out;
}

/// HTML (site descriptions) → plain-text paragraphs separated by `\n\n`.
String chaplyHtmlToText(String html) {
  if (html.trim().isEmpty) return '';
  final fragment = html_parser.parseFragment(html);
  final paragraphs = <String>[];
  for (final node in fragment.nodes) {
    final text = (node.text ?? '')
        .replaceAll('\u00A0', ' ')
        .replaceAll(RegExp(r'[ \t]+'), ' ')
        .trim();
    if (text.isNotEmpty) paragraphs.add(text);
  }
  return paragraphs.join('\n\n');
}

String _unescape(String s) {
  if (!s.contains(r'\')) return s;
  try {
    return jsonDecode('"$s"') as String;
  } on Exception {
    return s;
  }
}

/// Index just past the `}` that closes the object opened at [start].
int _balancedObjectEnd(String s, int start) {
  var depth = 0;
  var inString = false;
  var escaped = false;
  for (var i = start; i < s.length; i++) {
    final ch = s[i];
    if (inString) {
      if (escaped) {
        escaped = false;
      } else if (ch == '\\') {
        escaped = true;
      } else if (ch == '"') {
        inString = false;
      }
      continue;
    }
    if (ch == '"') {
      inString = true;
    } else if (ch == '{') {
      depth++;
    } else if (ch == '}') {
      depth--;
      if (depth == 0) return i + 1;
    }
  }
  return -1;
}
