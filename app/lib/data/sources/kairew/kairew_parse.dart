import 'dart:convert';

import 'package:html/dom.dart' as html_dom;
import 'package:html/parser.dart' as html_parser;

import '../../../core/utils/thai.dart';
import '../source_api.dart';

/// Kairew's card/reader *shapes* are parsed here; the network lives in
/// `kairew_source.dart`. Everything is JSON-in-Inertia or plain JSON from
/// `/api/search/books/all` — no server-rendered markup beyond the
/// `data-page` shell.

/// One tag/category row of the site's own filter dictionary
/// (`data.filters` on every search/feed response).
class KairewFilters {
  KairewFilters({required this.tagNames, required this.categories});

  final Map<int, String> tagNames;
  final List<KairewCategory> categories;

  static KairewFilters? from(Object? raw) {
    if (raw is! Map<String, Object?>) return null;
    final tags = <int, String>{};
    final rawTags = raw['tag_list'];
    if (rawTags is List) {
      for (final t in rawTags) {
        if (t is! Map<String, Object?>) continue;
        final id = (t['id'] as num?)?.toInt();
        final value = t['value'];
        if (id != null && value is String && value.trim().isNotEmpty) {
          tags[id] = value.trim();
        }
      }
    }
    final cats = <KairewCategory>[];
    final rawCats = raw['category_list'];
    if (rawCats is List) {
      for (final c in rawCats) {
        if (c is! Map<String, Object?>) continue;
        final id = (c['id'] as num?)?.toInt();
        final value = c['value'];
        if (id != null && value is String && value.trim().isNotEmpty) {
          cats.add(KairewCategory(id, value.trim()));
        }
      }
    }
    if (tags.isEmpty && cats.isEmpty) return null;
    return KairewFilters(tagNames: tags, categories: cats);
  }
}

class KairewCategory {
  const KairewCategory(this.id, this.value);

  final int id;
  final String value;
}

/// One Inertia shell page: the component name plus `props` (null when the
/// page carries no `data-page` payload at all — a Cloudflare interstitial
/// or a broken shell).
class KairewInertiaPage {
  const KairewInertiaPage(this.component, this.props);

  final String? component;
  final Map<String, Object?>? props;
}

/// Parses `<div id="app" data-page="{…}">`. [package:html] decodes the
/// attribute's HTML entities, so the JSON comes out directly; a second
/// attempt through the fragment parser covers shells that double-encode.
KairewInertiaPage? kairewInertiaPage(String body) {
  final doc = html_parser.parse(body);
  final raw = doc.getElementById('app')?.attributes['data-page'];
  if (raw == null || raw.isEmpty) return null;
  Object? decoded;
  try {
    decoded = jsonDecode(raw);
  } on FormatException {
    try {
      decoded = jsonDecode(html_parser.parseFragment(raw).text ?? '');
    } on FormatException {
      return null;
    }
  }
  if (decoded is! Map<String, Object?>) return null;
  final component = decoded['component'];
  final props = decoded['props'];
  return KairewInertiaPage(
    component is String ? component : null,
    props is Map<String, Object?> ? props : null,
  );
}

/// Card tag ids that mark yaoi in the site's dictionary: cartoon 36/65,
/// novel 41 (all three are named ยาโอย (Yaoi) / Yaoi).
const kairewYaoiTagIds = <int>{36, 41, 65};

/// A tag-name set is yaoi when the site's dictionary name carries the
/// marker the app's yaoi filter matches (`yaoi`/`วาย`).
bool kairewIsYaoiName(String name) {
  final n = name.toLowerCase();
  return n.contains('yaoi') || n.contains('วาย');
}

/// `type` mapping. Only `cartoon` and `novel` exist; novel stays novel,
/// a comic reads its card category/tag names for a mังฮวา/มังงะจีน/มังงะ
/// marker and otherwise defaults to `manhwa` (the catalog is manhwa-heavy,
/// probed 2026-12-03: the tag dictionary carries no platform names).
String kairewSeriesType(String? rawType, List<String> names,
    {String? category}) {
  if ((rawType ?? '').trim().toLowerCase() == 'novel') return 'novel';
  final all = [
    ...names,
    ?category,
  ].join(' ').toLowerCase();
  if (all.contains('manhua') || all.contains('มังงะจีน')) return 'manhua';
  if (all.contains('manhwa') || all.contains('มังฮวา')) return 'manhwa';
  if (all.contains('มังงะ') || all.contains('manga')) return 'manga';
  return 'manhwa';
}

/// One listing card → `SourceSeries`. Returns null for rows with no id or
/// title (never fabricate a card). Cards carry NO update timestamp: the
/// feed's order is the only recency signal (spec §3/§10), so
/// `lastUpdatedMs` stays null.
SourceSeries? kairewSeriesFromCard(
  Map<String, Object?> item, {
  required Map<int, String> tagNames,
  required String base,
}) {
  final id = (item['id'] as num?)?.toInt();
  final title = (item['name'] as String?)?.trim() ?? '';
  if (id == null || title.isEmpty) return null;
  final type = (item['type'] as String?)?.trim() ?? 'cartoon';

  final category = item['category'];
  final categoryName =
      category is Map ? (category['value'] as String?)?.trim() : null;

  final tagIds = <int>[
    for (final t in (item['tags'] as List? ?? const []))
      if (t is num) t.toInt(),
  ];
  final genres = <String>[];
  for (final tid in tagIds) {
    final name = tagNames[tid];
    if (name != null && name.isNotEmpty && !genres.contains(name)) {
      genres.add(name);
    }
  }
  // The yaoi marker must reach the tab's regex even when the dictionary
  // row is missing from a trimmed response.
  if (tagIds.any(kairewYaoiTagIds.contains) &&
      !genres.any(kairewIsYaoiName)) {
    genres.add('Yaoi');
  }

  final image = item['image'];
  final cover =
      image is Map ? (image['path'] as String?)?.trim() : null;

  final original = item['original'];
  final rawSlug =
      original is Map ? (original['name_url'] as String?) ?? '' : '';
  final writer = item['writer'];
  final username =
      writer is Map ? (writer['username'] as String?) ?? '' : '';
  final slug = _slugify(rawSlug);

  final url = '$base/$type/'
      '${Uri.encodeComponent(username.isEmpty ? 'writer' : username)}/'
      '$id-${slug.isEmpty ? 'book' : slug}';

  return SourceSeries(
    url: url,
    title: title,
    coverUrl: (cover == null || cover.isEmpty) ? null : cover,
    chapterCountHint: (item['share_episode_count'] as num?)?.toInt(),
    type: kairewSeriesType(type, genres, category: categoryName),
    genres: genres,
    isAdult: item['is_age_18_plus'] == true,
  );
}

/// `share_datetime` is Thai local time (UTC+7) with no zone marker —
/// convert to a real epoch (spec §10). `created_at` can be months apart
/// for re-shared episodes, so it is NOT used.
int? kairewShareMs(String? raw) {
  if (raw == null) return null;
  final m = RegExp(r'^(\d{4})-(\d{2})-(\d{2})[ T](\d{2}):(\d{2}):(\d{2})')
      .firstMatch(raw.trim());
  if (m == null) return null;
  final local = DateTime.utc(
    int.parse(m.group(1)!),
    int.parse(m.group(2)!),
    int.parse(m.group(3)!),
    int.parse(m.group(4)!),
    int.parse(m.group(5)!),
    int.parse(m.group(6)!),
  );
  return local.subtract(const Duration(hours: 7)).millisecondsSinceEpoch;
}

/// Episode rows (`/api/books/{book}/search-episode?q=`) → chapters.
/// ONLY `price_type == "free"` survives: `follow` (unlock-by-follow) and
/// `buy` (coin) are paywalled (spec §7, decision D). Rows arrive ascending;
/// the sort is defensive, with the episode id as a deterministic tie-break
/// (Dart's sort is unstable).
List<SourceChapter> kairewFreeChapters(
  List<Object?> rows, {
  required String type,
  required int bookId,
  required String base,
}) {
  final out = <SourceChapter>[];
  var index = 0;
  for (final raw in rows) {
    index++;
    if (raw is! Map<String, Object?>) continue;
    if (raw['price_type'] != 'free') continue;
    final episodeId = (raw['id'] as num?)?.toInt();
    if (episodeId == null) continue;
    final name = (raw['name'] as String?)?.trim() ?? '';
    final number = parseChapterNumber(name) ?? index.toDouble();
    out.add(SourceChapter(
      url: '$base/$type/book/$bookId/read/$episodeId',
      title: name.isEmpty ? 'ตอนที่ ${formatChapterNumber(number)}' : name,
      number: number,
      uploadedAt: kairewShareMs(raw['share_datetime'] as String?),
    ));
  }
  out.sort((a, b) {
    final byNumber = a.number.compareTo(b.number);
    return byNumber != 0 ? byNumber : a.url.compareTo(b.url);
  });
  return out;
}

/// Reader `props.episode.episode_image[]` → absolute page URLs ordered by
/// the site's own `order` field (spec §8). The host is
/// `image5.kairew.com`; paths are absolute but a relative path still
/// resolves against [base].
List<String> kairewPageUrls(
  Map<String, Object?> episode, {
  required String base,
}) {
  final raw = episode['episode_image'];
  if (raw is! List) return const [];
  final rows = <Map<String, Object?>>[
    for (final r in raw)
      if (r is Map<String, Object?>) r,
  ];
  rows.sort((a, b) => _intOf(a['order']).compareTo(_intOf(b['order'])));
  final out = <String>[];
  for (final row in rows) {
    final space = row['space'];
    final path = space is Map ? (space['path'] as String?) : null;
    if (path == null || path.trim().isEmpty) continue;
    final p = path.trim();
    out.add(p.startsWith('http') ? p : Uri.parse(base).resolve(p).toString());
  }
  return out;
}

/// Novel chapter HTML → plain paragraphs (`\n\n`). `<br>` becomes a line
/// break, `&nbsp;`/spacer paragraphs collapse away, inline `data:` images
/// carry no text and drop out, Thai text is kept as-is.
String? kairewNovelParagraphs(String html) {
  final fragment = html_parser.parseFragment(html);
  final paragraphs = <String>[];
  for (final node in fragment.nodes) {
    final text = _nodeText(node)
        .replaceAll('\u00A0', ' ')
        .replaceAll(RegExp(r'[ \t]+'), ' ');
    final lines = [
      for (final line in text.split('\n'))
        if (line.trim().isNotEmpty) line.trim(),
    ];
    if (lines.isNotEmpty) paragraphs.add(lines.join('\n'));
  }
  if (paragraphs.isEmpty) return null;
  return paragraphs.join('\n\n');
}

/// Book id lives at the head of the detail URL's last segment
/// (`/cartoon/writer/10283-kanako`); the id alone resolves the book, the
/// username/slug are decorative (spec §6).
int? kairewBookIdFromUrl(String url) {
  final segments = Uri.tryParse(url)?.pathSegments ?? const <String>[];
  if (segments.isEmpty) return null;
  final m = RegExp(r'^(\d+)').firstMatch(segments.last);
  return m == null ? null : int.tryParse(m.group(1)!);
}

/// Comic vs novel is decided by the reader URL itself
/// (`/{type}/book/{id}/read/{episode_id}`).
bool kairewIsNovelChapterUrl(String url) {
  final segments = Uri.tryParse(url)?.pathSegments ?? const <String>[];
  return segments.isNotEmpty && segments.first == 'novel';
}

String _nodeText(html_dom.Node node) {
  if (node is html_dom.Text) return node.text;
  if (node is html_dom.Element) {
    final name = node.localName;
    if (name == 'script' || name == 'style') return '';
    if (name == 'br') return '\n';
  }
  final sb = StringBuffer();
  for (final child in node.nodes) {
    sb.write(_nodeText(child));
  }
  return sb.toString();
}

int _intOf(Object? raw) => (raw as num?)?.toInt() ?? 0;

String _slugify(String raw) => raw
    .trim()
    .toLowerCase()
    .replaceAll(RegExp(r'[^a-z0-9]+'), '-')
    .replaceAll(RegExp(r'^-+|-+$'), '');
