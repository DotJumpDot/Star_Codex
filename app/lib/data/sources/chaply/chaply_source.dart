import 'dart:convert';

import '../../../core/net/net_exception.dart';
import '../../../core/net/safe_http.dart';
import '../source_api.dart';
import 'chaply_font.dart';
import 'chaply_parse.dart';

/// Chaply (www.chaply.net) — Thai comics + novels on a Next.js 15 App
/// Router front end with a public Laravel-style JSON API at
/// `https://api.chaply.net/api` (probed 2026-12-03; reads need no auth or
/// cookies, but the Cloudflare zone rejects non-browser clients — the
/// app's desktop-Chrome UA passes, plain curl 403s "Attention Required").
/// Both catalogs are enabled; `supportsNovels` is true.
///
/// Endpoints used:
///  - feed: `POST /api/search` WITHOUT `type` → one mixed comics+novels
///    list. Ordering by `lastEpisodeAt` desc requires
///    `sortBy:"latest_episode"` (the default relevance order is NOT
///    chronological — live probe 2026-12-03; `pageIndex` is 0-based,
///    `pageSize` 20, and paging is real). Cards carry Unix-second
///    timestamps and category SLUGS. No server-side popularity exists in
///    the JSON API (`/ranking` is SSR-only), so `popular` is ignored.
///  - search: same endpoint with `title` + `sortBy:"relevance"`, no
///    `type` (both catalogs in one list).
///  - genres: `GET /api/categories`; browse via
///    `GET /api/categories/<slug>/contents?page=<1-based>&pageSize=20`
///    (curated order, ignores type/rating filters).
///  - detail: `GET /api/contents/<slug>` (id, title, HTML description,
///    categories, contentStatus/contentRating, cover).
///  - chapters: `POST /api/episodes/list/<contentId>` `{"pageIndex":N}` —
///    20 ascending rows/page with correct pagination. `isFree == true`
///    (price "0") rows are the authoritative free marker; locked rows
///    (`isFree:false, price:"2"`) are dropped and never requested
///    (decision D — their reader is empty server-side anyway).
///  - comic pages: the reader HTML's RSC flight blob
///    `{"type":"comics","items":[{"key":"https://img1.chaply.net/…jpg"}]}`
///    → ordered absolute URLs (no Referer/token; hosts img1–img4).
///  - novel text: the server-rendered `div.tiptap` paragraphs, decoded
///    from the site's Private-Use-Area font cipher with
///    [chaplyPuaMap] (see chaply_font.dart).
///
/// Series URL = `/comics/<slug>` / `/novels/<slug>`; chapter URL =
/// `/comics/<slug>/<episode-id>` / `/novels/<slug>/<episode-id>`.
class ChaplySource implements Source {
  ChaplySource(this.http);

  final SafeHttp http;

  @override
  String get id => 'chaply';
  @override
  String get name => 'Chaply';
  @override
  String get baseUrl => chaplyBase;
  @override
  String get referer => '$chaplyBase/';

  /// `img*.chaply.net` serves bytes with or without a Referer (spec §8) —
  /// send none.
  @override
  String? get imageReferer => null;

  @override
  bool get supportsNovels => true;

  @override
  bool get pageUrlsExpire => false;

  @override
  Future<List<SourceSeries>> latest({int page = 1, bool popular = false}) async {
    // `sortBy:"latest_episode"` is what makes the mixed list chronological;
    // `popular` has no JSON-API equivalent (the /ranking pages are SSR).
    final json = await _postJson(Uri.parse('$chaplyApi/search'), {
      'pageIndex': page - 1,
      'pageSize': 20,
      'sortBy': 'latest_episode',
    });
    return _cards(json);
  }

  @override
  Future<List<SourceSeries>> search(String query, {int page = 1}) async {
    final json = await _postJson(Uri.parse('$chaplyApi/search'), {
      'title': query.trim(),
      'pageIndex': page - 1,
      'pageSize': 20,
      'sortBy': 'relevance',
    });
    return _cards(json);
  }

  @override
  Future<SourceSeriesDetail> detail(String sourceUrl) async {
    final uri = Uri.tryParse(sourceUrl);
    final segments = uri?.pathSegments ?? const <String>[];
    if (segments.length < 2 ||
        (segments[0] != 'comics' && segments[0] != 'novels')) {
      throw SourceException(
        id,
        SourceErrorKind.parse,
        detail: 'bad series url: $sourceUrl',
      );
    }
    final bookType = segments[0]; // comics | novels
    final slug = segments[1];
    final json = await _getJson(
      Uri.parse('$chaplyApi/contents/${Uri.encodeComponent(slug)}'),
    );
    final data = json is Map ? json['data'] : null;
    final info = chaplyDetailFromJson(data);
    if (info == null) {
      throw SourceException(
        id,
        SourceErrorKind.notFound,
        detail: 'no content at $sourceUrl',
      );
    }
    return SourceSeriesDetail(
      title: info.title,
      altTitles: info.altTitles,
      description: info.description,
      tags: info.tags,
      type: info.type,
      status: info.status,
      coverUrl: info.coverUrl,
      chapters: await _chapters(info.id, slug, bookType),
    );
  }

  @override
  Future<ChapterPages> pages(String chapterUrl) async {
    final uri = Uri.tryParse(chapterUrl);
    final segments = uri?.pathSegments ?? const <String>[];
    if (uri == null || segments.isEmpty) {
      throw SourceException(
        id,
        SourceErrorKind.parse,
        detail: 'bad chapter url: $chapterUrl',
      );
    }
    if (segments.first == 'novels') {
      return const ChapterPages(imageUrls: []);
    }
    if (segments.first != 'comics') {
      throw SourceException(
        id,
        SourceErrorKind.parse,
        detail: 'bad chapter url: $chapterUrl',
      );
    }
    final body = await _getHtml(uri);
    final urls = chaplyComicImages(chaplyJoinFlight(body));
    if (urls.isEmpty) {
      throw SourceException(
        id,
        SourceErrorKind.parse,
        detail: 'no chapter images on $chapterUrl',
      );
    }
    return ChapterPages(imageUrls: urls);
  }

  @override
  Future<String?> novelText(String chapterUrl) async {
    final uri = Uri.tryParse(chapterUrl);
    final segments = uri?.pathSegments ?? const <String>[];
    if (uri == null || segments.isEmpty || segments.first != 'novels') {
      return null;
    }
    final paragraphs = chaplyNovelParagraphs(await _getHtml(uri));
    if (paragraphs.isEmpty) return null;
    // The body is font-ciphered (PUA codepoints) — decode to Thai.
    return chaplyDecode(paragraphs.join('\n\n'));
  }

  @override
  Future<List<SourceGenre>> genres() async {
    final json = await _getJson(Uri.parse('$chaplyApi/categories'));
    final list = json is Map ? json['data'] : json;
    if (list is! List) {
      throw SourceException(
        id,
        SourceErrorKind.parse,
        detail: 'categories returned ${json.runtimeType}',
      );
    }
    final out = <SourceGenre>[];
    for (final raw in list) {
      if (raw is! Map) continue;
      final name = '${raw['name'] ?? ''}'.trim();
      final slug = '${raw['slug'] ?? ''}'.trim();
      if (name.isEmpty || slug.isEmpty) continue;
      out.add(SourceGenre(name: name, term: slug));
    }
    return out;
  }

  @override
  Future<List<SourceSeries>> browseGenre(String term, {int page = 1}) async {
    final uri =
        Uri.parse('$chaplyApi/categories/${Uri.encodeComponent(term)}/contents')
            .replace(queryParameters: {
      'page': '$page', // 1-based on this endpoint
      'pageSize': '20',
    });
    return _cards(await _getJson(uri));
  }

  @override
  Future<List<SourceRecentStamp>> recentStamps() async => const [];

  // --- wire -------------------------------------------------------------

  /// The full chapter list, page by page (`hasNextPage`), free rows only,
  /// sorted ascending by number.
  Future<List<SourceChapter>> _chapters(
    String contentId,
    String seriesSlug,
    String bookType,
  ) async {
    final entries = <(double, int, SourceChapter)>[];
    var pageIndex = 0;
    for (var guard = 0; guard < 500; guard++) {
      final json = await _postJson(
        Uri.parse('$chaplyApi/episodes/list/${Uri.encodeComponent(contentId)}'),
        {'pageIndex': pageIndex},
      );
      final data = json is Map ? json['data'] : null;
      final items = data is Map ? data['items'] : null;
      if (items is! List) {
        throw SourceException(
          id,
          SourceErrorKind.parse,
          detail: 'no episode items at pageIndex=$pageIndex',
        );
      }
      for (final chapter in chaplyChaptersFromPage(
        items,
        seriesSlug: seriesSlug,
        bookType: bookType,
        startIndex: pageIndex * 20,
      )) {
        entries.add((chapter.number, entries.length, chapter));
      }
      final pagination = data is Map ? data['pagination'] : null;
      final hasNext =
          pagination is Map && pagination['hasNextPage'] == true;
      if (!hasNext || items.isEmpty) break;
      pageIndex++;
    }
    entries.sort((a, b) {
      final byNumber = a.$1.compareTo(b.$1);
      return byNumber != 0 ? byNumber : a.$2.compareTo(b.$2);
    });
    return [for (final entry in entries) entry.$3];
  }

  /// `{success, data:{items}}` (feed/search/genre) → series cards.
  List<SourceSeries> _cards(Object? json) {
    final data = json is Map ? json['data'] : null;
    final items = data is Map ? data['items'] : null;
    if (items is! List) {
      throw SourceException(
        id,
        SourceErrorKind.parse,
        detail: 'no items in response',
      );
    }
    final out = <SourceSeries>[];
    for (final raw in items) {
      final series = chaplySeriesFromJson(raw);
      if (series != null) out.add(series);
    }
    return out;
  }

  Future<Object?> _getJson(Uri uri) async => _decode(await _getHtml(uri), uri);

  Future<Object?> _postJson(Uri uri, Map<String, Object?> body) async {
    String text;
    try {
      final bytes = await http.postJson(uri, body, referer: referer);
      text = utf8.decode(bytes, allowMalformed: true);
    } on NetException catch (e) {
      throw _mapNet(e, uri);
    }
    if (looksLikeCloudflarePage(text)) {
      throw SourceException.cloudflare(id);
    }
    return _decode(text, uri);
  }

  Object? _decode(String text, Uri uri) {
    try {
      return jsonDecode(text);
    } on FormatException {
      throw SourceException(
        id,
        SourceErrorKind.parse,
        detail: 'non-JSON body at $uri',
      );
    }
  }

  Future<String> _getHtml(Uri uri) async {
    try {
      final body = await http.getHtml(uri, referer: referer);
      if (looksLikeCloudflarePage(body)) {
        throw SourceException.cloudflare(id);
      }
      return body;
    } on NetException catch (e) {
      throw _mapNet(e, uri);
    }
  }

  SourceException _mapNet(NetException e, Uri uri) {
    if (e.statusCode == 404) {
      return SourceException(
        id,
        SourceErrorKind.notFound,
        detail: 'HTTP 404 at $uri',
      );
    }
    return SourceException(id, SourceErrorKind.network, detail: e.toString());
  }
}
