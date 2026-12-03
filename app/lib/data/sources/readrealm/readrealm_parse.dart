/// Pure parsers for the ReadRealm JSON API + its Next.js RSC flight
/// payloads (no I/O — fixture-tested). [ReadrealmSource] owns the HTTP.
library;

import 'dart:convert';

import 'package:html/parser.dart' as html_parser;

import '../../../core/utils/thai.dart';
import '../source_api.dart';

const readrealmBase = 'https://readrealm.co';
const readrealmApi = 'https://api.readrealm.co';
const readrealmImageBase = 'https://image.readrealm.co';

/// The 22 genre names hardcoded in the site's search JS (module 97716) —
/// the array INDEX is the `searchCategory` value and the value stored in
/// `book_category.category_main` / `.category_secondary` (probed
/// 2026-12-03: category "0" is real romance in listings).
const List<String> readrealmCategories = [
  'รักโรแมนติก',
  'ดราม่า',
  'ตลก,คอมเมดี้',
  'แฟนตาซี',
  'เกมออนไลน์',
  'กำลังภายใน',
  'แอคชั่น',
  'ผจญภัย',
  'อดีต,อนาคต',
  'โบราณ,ย้อนยุค',
  'ไซไฟ,วิทยาศาสตร์',
  'ระทึกขวัญ',
  'สืบสวน',
  'สะท้อนชีวิต',
  'แฟนฟิค (FanFiction)',
  'วาย (Yaoi)',
  'ยูริ (Yuri)',
  'ฮาเร็ม',
  'ต่างโลก',
  'ชีวิตในโรงเรียน',
  'เกิดใหม่',
  'ระบบ',
];

String _str(Object? v) => v is String ? v : (v == null ? '' : '$v');

int? _intOf(Object? v) {
  if (v is num) return v.toInt();
  return int.tryParse(_str(v).trim());
}

/// ISO-8601 UTC ("2026-12-02T22:49:02.424Z") → epoch ms.
int? readrealmIsoMs(Object? raw) {
  if (raw is! String || raw.isEmpty) return null;
  return DateTime.tryParse(raw)?.millisecondsSinceEpoch;
}

/// `book_category.category_main` / `.category_secondary` (an index into
/// [readrealmCategories]) → display name.
String? readrealmCategoryName(Object? raw) {
  final index = _intOf(raw);
  if (index == null || index < 0 || index >= readrealmCategories.length) {
    return null;
  }
  return readrealmCategories[index];
}

/// Card genres: main + secondary names, in the site's order, deduped.
List<String> readrealmGenresFrom(Object? category) {
  if (category is! Map) return const [];
  final out = <String>[];
  for (final key in const ['category_main', 'category_secondary']) {
    final name = readrealmCategoryName(category[key]);
    if (name != null && !out.contains(name)) out.add(name);
  }
  return out;
}

/// `/comic/<book_ID>` or `/novel/<book_ID>` — the site's canonical series
/// pages (singular `comic`/`novel`, NOT the `/comics` landing page).
String? readrealmSeriesUrl(Object? raw) {
  if (raw is! Map) return null;
  final type = _str(raw['book_type']);
  final id = _str(raw['book_ID']);
  if (id.isEmpty || (type != 'comic' && type != 'novel')) return null;
  return '$readrealmBase/$type/$id';
}

String? _coverUrl(Object? cover) {
  if (cover is! Map) return null;
  final name = _str(cover['fileName']).trim();
  if (name.isEmpty) return null;
  return name.startsWith('http') ? name : '$readrealmImageBase/$name';
}

/// `book_comic_type` (search responses only) when it is one of the three
/// app types; otherwise the binding fallback 'manhwa' for comics.
String? _comicSubtype(Object? raw) {
  final value = _str(raw).trim().toLowerCase();
  return const {'manga', 'manhwa', 'manhua'}.contains(value) ? value : null;
}

/// A listing card: the wire model plus the view count (used only to merge
/// the two popular lists into one global views-desc order).
class ReadrealmCard {
  const ReadrealmCard(this.series, this.views);

  final SourceSeries series;
  final int views;
}

/// One `getSearchBook` (or update-feed) item → card. Null when the row is
/// not a readable series (missing ID/title/type).
ReadrealmCard? readrealmCardFromJson(Object? raw) {
  if (raw is! Map) return null;
  final url = readrealmSeriesUrl(raw);
  final title = _str(raw['book_subject']).trim();
  if (url == null || title.isEmpty) return null;
  final type = _str(raw['book_type']);
  return ReadrealmCard(
    SourceSeries(
      url: url,
      title: title,
      coverUrl: _coverUrl(raw['book_cover']),
      // Search cards carry no chapter timestamp/last-chapter fields — the
      // update endpoints' ISO stamp is merged in by the source (spec §11).
      chapterCountHint: _intOf(raw['book_chapter_count']),
      type: type == 'novel' ? 'novel' : (_comicSubtype(raw['book_comic_type']) ?? 'manhwa'),
      lastUpdatedMs: readrealmIsoMs(raw['book_chapter_last_publish']),
      genres: readrealmGenresFrom(raw['book_category']),
      isAdult: _str(raw['book_rating']) == 'NC',
    ),
    _intOf(raw['book_views_count']) ?? 0,
  );
}

/// Newest-first across the two type lists. Stamped cards sort by stamp
/// desc (ties keep the server order); cards without a stamp follow in
/// server order (the site exposes no date for them).
List<SourceSeries> readrealmMergeNewestFirst(
  List<ReadrealmCard> comics,
  List<ReadrealmCard> novels,
  Map<String, int> stamps,
) {
  final seen = <String>{};
  final all = <SourceSeries>[];
  for (final card in [...comics, ...novels]) {
    if (seen.add(card.series.url)) all.add(card.series);
  }
  final stamped = <(int, int, SourceSeries)>[];
  final rest = <SourceSeries>[];
  for (var i = 0; i < all.length; i++) {
    final series = all[i];
    final ms = series.lastUpdatedMs ?? stamps[series.url];
    if (ms == null) {
      rest.add(series);
    } else {
      stamped.add((ms, i, _restamped(series, ms)));
    }
  }
  stamped.sort((a, b) {
    final byStamp = b.$1.compareTo(a.$1);
    return byStamp != 0 ? byStamp : a.$2.compareTo(b.$2);
  });
  return [
    for (final entry in stamped) entry.$3,
    ...rest,
  ];
}

/// Global views-desc order across both popular lists (the site's own
/// `searchSort=popular` is per type; cards carry `book_views_count`).
List<SourceSeries> readrealmMergePopular(
  List<ReadrealmCard> comics,
  List<ReadrealmCard> novels,
) {
  final seen = <String>{};
  final all = <ReadrealmCard>[];
  for (final card in [...comics, ...novels]) {
    if (seen.add(card.series.url)) all.add(card);
  }
  final indexed = <(int, int, SourceSeries)>[];
  for (var i = 0; i < all.length; i++) {
    indexed.add((all[i].views, i, all[i].series));
  }
  indexed.sort((a, b) {
    final byViews = b.$1.compareTo(a.$1);
    return byViews != 0 ? byViews : a.$2.compareTo(b.$2);
  });
  return [for (final entry in indexed) entry.$3];
}

SourceSeries _restamped(SourceSeries s, int ms) => SourceSeries(
      url: s.url,
      title: s.title,
      coverUrl: s.coverUrl,
      chapterCountHint: s.chapterCountHint,
      type: s.type,
      lastUpdatedMs: ms,
      genres: s.genres,
      isAdult: s.isAdult,
      isAi: s.isAi,
    );

/// `getBookHomePage` payload → the detail fields (chapters are fetched
/// separately; the adapter pages the chapter endpoint itself).
class ReadrealmDetailData {
  const ReadrealmDetailData({
    required this.title,
    required this.description,
    required this.tags,
    required this.type,
    required this.status,
    required this.coverUrl,
  });

  final String title;
  final String? description;
  final List<String> tags;
  final String type;
  final String status;
  final String? coverUrl;
}

ReadrealmDetailData? readrealmDetailFromJson(Object? raw,
    {required String bookType}) {
  if (raw is! Map) return null;
  final title = _str(raw['book_subject']).trim();
  if (title.isEmpty) return null;
  // book_details is the story HTML; book_synopsis is a plain tagline. Use
  // the story when present, else the tagline (they often duplicate).
  final details = readrealmHtmlToText(_str(raw['book_details']));
  final synopsis = _str(raw['book_synopsis']).trim();
  final description = details.isNotEmpty
      ? details
      : (synopsis.isEmpty ? null : synopsis);
  final tags = <String>[...readrealmGenresFrom(raw['book_category'])];
  for (final t in raw['book_tag'] as List? ?? const []) {
    final name = _str(t).trim();
    if (name.isNotEmpty && !tags.contains(name)) tags.add(name);
  }
  // Detail-level 18+ marker for the browse "hide 18+" filter (the card
  // filter reads stored tags — browse_merge.dart adultMarkers).
  if (_str(raw['book_rating']) == 'NC' && !tags.contains('18+')) {
    tags.add('18+');
  }
  return ReadrealmDetailData(
    title: title,
    description: description,
    tags: tags,
    type: bookType == 'novel' ? 'novel' : 'manhwa',
    status: raw['book_status'] == true ? 'completed' : 'ongoing',
    coverUrl: _coverUrl(raw['book_cover']),
  );
}

/// One `getListChaptersSectionPage` page → FREE chapters only
/// (`book_chapter_price == "0"`; priced rows are coin-locked and never
/// requested — decision D). [startIndex] is the 1-based chapter ordinal
/// the page started at, used as the number fallback and in the URL shape.
List<SourceChapter> readrealmChaptersFromPage(
  Object? rows, {
  required String bookType,
  required int startIndex,
}) {
  if (rows is! List) return const [];
  final out = <SourceChapter>[];
  for (var i = 0; i < rows.length; i++) {
    final row = rows[i];
    if (row is! Map) continue;
    final price = num.tryParse(_str(row['book_chapter_price']).trim());
    if (price == null || price != 0) continue;
    final id = _str(row['book_chapter_ID']).trim();
    if (id.isEmpty) continue;
    final title = _str(row['book_chapter_title']).trim();
    final number = parseChapterNumber(title) ?? (startIndex + i).toDouble();
    out.add(SourceChapter(
      url: '$readrealmBase/$bookType/chapter/$id',
      title: title.isEmpty ? 'ตอนที่ ${formatChapterNumber(number)}' : title,
      number: number,
      // Pre-formatted Thai relative label ("4 ชั่วโมงที่แล้ว") — an
      // approximation anchored at now; null when no marker parses.
      uploadedAt: parseSiteDate(_str(row['book_chapter_publish'])),
    ));
  }
  return out;
}

/// Joins the `self.__next_f.push([1,"…"])` chunks into one decoded flight
/// payload (each chunk body is a JSON-escaped string).
String readrealmJoinFlight(String body) {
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

/// Comic reader pages: `data.chapter_content[].fileName` in array order →
/// absolute `https://image.readrealm.co/<fileName>` URLs (no token, no
/// Referer — spec §8). Empty when the flight carries no content array
/// (a locked chapter is gated server-side).
List<String> readrealmComicImages(String flight) {
  const marker = '"chapter_content":[';
  final start = flight.indexOf(marker);
  if (start < 0) return const [];
  final array = _balancedArray(flight, start + marker.length - 1);
  if (array == null) return const [];
  final out = <String>[];
  for (final m in RegExp(r'"fileName":"((?:[^"\\]|\\.)*)"').allMatches(array)) {
    final name = _unescape(m.group(1)!);
    if (name.isEmpty) continue;
    out.add(name.startsWith('http') ? name : '$readrealmImageBase/$name');
  }
  return out;
}

/// Novel reader HTML: `chapter_content` is a flight row REFERENCE
/// (`"$6b"`); the text lives in row `6b:T<hexlen>,<p>…`. Also accepts an
/// inline HTML string (a shape the site may switch back to). Null when
/// neither is present.
String? readrealmNovelHtml(String flight) {
  final ref = RegExp(r'"chapter_content":"\$([0-9a-fA-F]+)"').firstMatch(flight);
  if (ref != null) {
    final row = RegExp('^${ref.group(1)}:T[0-9a-fA-F]+,(.*)\$', multiLine: true)
        .firstMatch(flight);
    if (row != null) return row.group(1)!.replaceAll('\r', '');
  }
  final inline =
      RegExp(r'"chapter_content":"((?:[^"\\]|\\.)*)"').firstMatch(flight);
  if (inline != null) {
    final html = _unescape(inline.group(1)!);
    if (html.contains('<')) return html;
  }
  return null;
}

/// HTML → plain-text paragraphs separated by `\n\n` (the reader renders
/// text only; tags and nbsp entities are stripped).
String readrealmHtmlToText(String html) {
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

/// Scans forward from `start` (the opening `[`) capturing the balanced
/// array body, respecting strings and escapes.
String? _balancedArray(String s, int start) {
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
    } else if (ch == '[') {
      depth++;
    } else if (ch == ']') {
      depth--;
      if (depth == 0) return s.substring(start, i + 1);
    }
  }
  return null;
}
