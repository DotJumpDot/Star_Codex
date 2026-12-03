import 'dart:convert';

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:html/dom.dart' as html_dom;
import 'package:html/parser.dart' as html_parser;

import '../../../core/utils/thai.dart';
import '../source_api.dart';

/// Pure parsers for the "Nuxtshop" platform family (pengi.co, duckki.net).
/// No I/O — fixture-tested; the source class feeds them captured bodies.
///
/// Data shapes (probed 2026-12-03):
/// - Listings/search: `{statusCode, statusMessage, data:[row…]}`; a row
///   carries `slug`, `title`, `nsfw` ("general"|"nsfw"), `type`
///   (manga|manhua|manhwa|novel|novel_original), `genre` (slugs),
///   `update_date`/`create_date` (epoch ms), `cover_picture`,
///   `total_chapter` and `editor.username` (the series URL is
///   `/info/<editor.username>/<slug>`).
/// - Episodes: `{episode_list:[…]}`; `sell` is the free/locked marker
///   (free = `sell:false`), `episode` the number, `create_date` the epoch
///   ms stamp, `uid` the reader id (`/read/<uid>`).
/// - pengi's detail page SSRs the project into a Nuxt `__NUXT_DATA__`
///   devalue array; duckki answers `info-by-slug` with the same record.

/// Decodes the Nuxt `__NUXT_DATA__` devalue flat array (Nuxt 3's
/// `unflatten` format: index 0 is the root, object/array members are
/// indices into the array, `["ShallowReactive", n]`-style markers wrap
/// reactive refs). Returns null when the page carries no payload.
@visibleForTesting
Object? decodeNuxtshopNuxtData(String html) {
  final match = RegExp(
    r'<script[^>]*id="__NUXT_DATA__"[^>]*>(.*?)</script>',
    dotAll: true,
  ).firstMatch(html);
  if (match == null) return null;
  Object? flat;
  try {
    flat = jsonDecode(match.group(1)!);
  } on FormatException {
    return null;
  }
  if (flat is! List) return null;
  return _hydrate(flat, 0, 0);
}

const _nuxtMarkers = {
  'Reactive',
  'ShallowReactive',
  'Ref',
  'ShallowRef',
  'EmptyRef',
  'EmptyShallowRef',
  'NuxtError',
};

/// Hydrates one devalue node. Shared references are common (a string can
/// be referenced from several records), so no global "seen" set — only a
/// depth guard against a malformed/cyclic payload.
Object? _hydrate(List<Object?> flat, int index, int depth) {
  if (depth > 64 || index < 0 || index >= flat.length) return null;
  final value = flat[index];
  if (value is List) {
    if (value.isNotEmpty && value.first is String) {
      final marker = value.first as String;
      if (_nuxtMarkers.contains(marker) &&
          value.length > 1 &&
          value[1] is int) {
        return _hydrate(flat, value[1] as int, depth + 1);
      }
      // Date/Set/Map/RegExp nodes are not used by these payloads.
      return value;
    }
    return [
      for (final e in value)
        if (e is int) _hydrate(flat, e, depth + 1) else e,
    ];
  }
  if (value is Map) {
    return {
      for (final e in value.entries)
        e.key.toString():
            e.value is int ? _hydrate(flat, e.value as int, depth + 1) : e.value,
    };
  }
  return value;
}

/// The `project.data` record off a pengi detail page's Nuxt payload
/// (`data["project-info:<user>:<slug>"].project.data`). Null when the page
/// does not embed it (e.g. a client-only render).
Map<String, Object?>? pengiProjectRecord(String html) {
  final root = decodeNuxtshopNuxtData(html);
  if (root is! Map) return null;
  final data = root['data'];
  if (data is! Map) return null;
  for (final entry in data.entries) {
    if (!entry.key.toString().startsWith('project-info:')) continue;
    final info = entry.value;
    if (info is! Map) continue;
    final project = info['project'];
    if (project is! Map) continue;
    final record = project['data'];
    if (record is Map) return Map<String, Object?>.from(record);
  }
  return null;
}

/// One listing row → [SourceSeries]; null when the row cannot form a
/// stable series URL (no slug/editor) or carries no title.
@visibleForTesting
SourceSeries? nuxtshopSeriesFromRow(
  Map<Object?, Object?> row,
  String baseUrl, {
  required bool novelCatalog,
}) {
  final slug = (row['slug'] as String?)?.trim() ?? '';
  final editor = row['editor'];
  final username =
      editor is Map ? (editor['username'] as String?)?.trim() ?? '' : '';
  final title = (row['title'] as String?)?.trim() ?? '';
  if (slug.isEmpty || username.isEmpty || title.isEmpty) return null;
  return SourceSeries(
    url: '$baseUrl/info/$username/$slug',
    title: title,
    coverUrl: nuxtshopAbsolute(baseUrl, row['cover_picture'] as String?),
    chapterCountHint: (row['total_chapter'] as num?)?.toInt(),
    type: nuxtshopListingType(row['type'] as String?, novelCatalog: novelCatalog),
    lastUpdatedMs: (row['update_date'] as num?)?.toInt(),
    genres: _stringList(row['genre']),
    isAdult: row['nsfw'] == 'nsfw',
  );
}

/// Listing type: novel catalogs are 'novel'; comic rows keep the site's
/// finer type (manga/manhua/manhwa) and fall back to the family default
/// 'manhwa' (vertical webtoons) when the row carries none.
@visibleForTesting
String? nuxtshopListingType(String? raw, {required bool novelCatalog}) {
  final type = raw?.trim().toLowerCase();
  if (novelCatalog || type == 'novel' || type == 'novel_original') {
    return 'novel';
  }
  if (type == 'manga' || type == 'manhua' || type == 'manhwa') return type;
  return 'manhwa';
}

/// Detail type: only what the record itself says; null when unknown.
@visibleForTesting
String? nuxtshopDetailType(String? raw) {
  final type = raw?.trim().toLowerCase();
  if (type == 'novel' || type == 'novel_original') return 'novel';
  if (type == 'manga' || type == 'manhua' || type == 'manhwa') return type;
  return null;
}

/// Rows of one `project/search` response → series (order preserved).
List<SourceSeries> parseNuxtshopListing(
  Object? json,
  String baseUrl, {
  required bool novelCatalog,
}) {
  final data = json is Map ? json['data'] : null;
  if (data is! List) return const [];
  final out = <SourceSeries>[];
  final seen = <String>{};
  for (final raw in data) {
    if (raw is! Map) continue;
    final series = nuxtshopSeriesFromRow(raw, baseUrl,
        novelCatalog: novelCatalog);
    if (series == null || !seen.add(series.url)) continue;
    out.add(series);
  }
  return out;
}

/// One project record (pengi Nuxt `project.data` / duckki `info-by-slug`
/// `data`) + the chapter list → [SourceSeriesDetail].
SourceSeriesDetail nuxtshopDetailFromRecord(
  Map<Object?, Object?> record,
  List<SourceChapter> chapters, {
  required String baseUrl,
}) {
  final title = (record['title'] as String?)?.trim() ?? '';
  final synopsis = (record['synopsis'] as String?)?.trim() ?? '';
  final alt = <String>[];
  for (final raw in [record['title_england'], record['title_original']]) {
    final value = (raw as String?)?.trim() ?? '';
    if (value.isEmpty || value == '-' || value == title) continue;
    if (!alt.contains(value)) alt.add(value);
  }
  final genres = _stringList(record['genre']);
  return SourceSeriesDetail(
    title: title,
    altTitles: alt,
    description: synopsis.isEmpty ? null : synopsis,
    tags: [
      ...genres,
      // Stored "18+" tag: the browse chip/adult filter read stored tags
      // (browse_merge.adultMarkers), not the listing flag, after a detail
      // fetch. Same convention as nekopost.
      if (record['nsfw'] == 'nsfw') '18+',
    ],
    type: nuxtshopDetailType(record['type'] as String?),
    status: nuxtshopStatus(record['status'] as String?),
    coverUrl: nuxtshopAbsolute(
      baseUrl,
      record['cover_picture'] as String?,
    ),
    chapters: chapters,
  );
}

/// Site status → the app's normalized form.
@visibleForTesting
String? nuxtshopStatus(String? raw) {
  switch (raw?.trim().toLowerCase()) {
    case 'active':
    case 'ongoing':
    case 'publishing':
      return 'ongoing';
    case 'completed':
    case 'complete':
    case 'end':
      return 'completed';
  }
  return null;
}

/// `episode_list` → chapters. FREE ROWS ONLY (`sell:false` — decision D:
/// coin-locked episodes are dropped, never requested), ascending by
/// episode number, reader URL `/read/<uid>`, stamp `create_date`.
List<SourceChapter> parseNuxtshopEpisodes(Object? json, String baseUrl) {
  final list = json is Map ? json['episode_list'] : null;
  if (list is! List) return const [];
  final out = <SourceChapter>[];
  for (final raw in list) {
    if (raw is! Map) continue;
    if (raw['sell'] != false) continue;
    final uid = (raw['uid'] as String?)?.trim() ?? '';
    if (uid.isEmpty) continue;
    final number = (raw['episode'] as num?)?.toDouble() ?? 0;
    final label = 'ตอนที่ ${formatChapterNumber(number)}';
    final name = (raw['name'] as String?)?.trim() ?? '';
    out.add(SourceChapter(
      url: '$baseUrl/read/$uid',
      title: (name.isEmpty || name == formatChapterNumber(number))
          ? label
          : '$label  $name',
      number: number,
      uploadedAt: (raw['create_date'] as num?)?.toInt(),
    ));
  }
  out.sort((a, b) => a.number.compareTo(b.number));
  return out;
}

/// Ordered ABSOLUTE page image URLs off a reader page.
///
/// pengi marks every page `<img data-reader-page="N" …>` — only the first
/// few are hydrated (`src`), the rest carry a `data:` placeholder with the
/// real URL in `data-lazy-src`; the parser prefers the lazy URL and orders
/// by the page attribute. duckki renders all pages as `<img data-lazy-src>`
/// inside its `max-w-[800px]` reader column (no page attribute).
List<String> parseNuxtshopReaderImages(String html) {
  final doc = html_parser.parse(html);
  final pageImgs = doc.querySelectorAll('img[data-reader-page]');
  if (pageImgs.isNotEmpty) {
    final entries = <(int, String)>[];
    for (final img in pageImgs) {
      final page = int.tryParse(img.attributes['data-reader-page'] ?? '') ?? 0;
      final url = _imageUrl(img);
      if (url != null) entries.add((page, url));
    }
    entries.sort((a, b) => a.$1.compareTo(b.$1));
    return [for (final entry in entries) entry.$2];
  }
  final out = <String>[];
  for (final img in doc.querySelectorAll('img[data-lazy-src]')) {
    final url = _imageUrl(img);
    if (url != null) out.add(url);
  }
  return out;
}

/// Reader image URL: `data-lazy-src` (the real page) wins over `src` (a
/// `data:` SVG placeholder until lazy-loading hydrates it).
String? _imageUrl(html_dom.Element img) {
  final lazy = img.attributes['data-lazy-src']?.trim() ?? '';
  if (lazy.startsWith('http')) return lazy;
  final src = img.attributes['src']?.trim() ?? '';
  if (src.startsWith('http')) return src;
  return null;
}

/// Novel chapter body: the `div.prose` block → paragraphs joined by
/// `\n\n`. duckki renders one `<p style="white-space:pre-wrap">` per
/// paragraph (blank ones are `<p><br></p>`); pengi renders bare `<div>`
/// blocks separated by `<div><br></div>` with the lead paragraph as the
/// prose element's own text node. Null when the page has no prose block
/// (a comic chapter).
String? parseNuxtshopNovelText(String html) {
  final doc = html_parser.parse(html);
  final prose = doc.querySelector('div.prose');
  if (prose == null) return null;
  final paragraphs = <String>[];
  final ps = prose.querySelectorAll('p');
  if (ps.isNotEmpty) {
    for (final p in ps) {
      _addParagraph(paragraphs, p.text);
    }
  } else {
    for (final node in prose.nodes) {
      _addParagraph(paragraphs, node.text ?? '');
    }
  }
  if (paragraphs.isEmpty) return null;
  return paragraphs.join('\n\n');
}

void _addParagraph(List<String> out, String raw) {
  final text = raw
      .replaceAll('\u00A0', ' ')
      .replaceAll(RegExp(r'[ \t]+'), ' ')
      .trim();
  if (text.isNotEmpty) out.add(text);
}

/// Resolves a site-provided URL against [baseUrl]; rejects `data:`/other
/// schemes. Null for empty values.
@visibleForTesting
String? nuxtshopAbsolute(String baseUrl, String? raw) {
  final value = raw?.trim() ?? '';
  if (value.isEmpty || value.startsWith('data:')) return null;
  final uri = Uri.tryParse(value);
  if (uri == null) return null;
  if (uri.hasScheme) {
    if (uri.scheme != 'http' && uri.scheme != 'https') return null;
    return uri.toString();
  }
  return Uri.parse(baseUrl).resolve(value).toString();
}

List<String> _stringList(Object? raw) {
  if (raw is! List) return const [];
  final seen = <String>{};
  return [
    for (final e in raw)
      if (e is String && e.trim().isNotEmpty && seen.add(e.trim())) e.trim(),
  ];
}
