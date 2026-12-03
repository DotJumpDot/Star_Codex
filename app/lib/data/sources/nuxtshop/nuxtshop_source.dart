import 'dart:convert';

import '../../../core/net/net_exception.dart';
import '../../../core/net/safe_http.dart';
import '../source_api.dart';
import 'configs.dart';
import 'nuxtshop_parse.dart';

/// Adapter for the "Nuxtshop" platform family (pengi.co + duckki.net —
/// same Nuxt 3 + Pinia engine, probed 2026-12-03). One parameterized
/// adapter, per-site configs in configs.dart.
///
/// What the sites serve:
/// - A public JSON API under `/api/frontend/project/…` (no login, no
///   token for free content):
///   `POST search`      — catalogue / infinite scroll / text search / the
///                        genre filter (body `sort:"updated"`, `page`,
///                        `limit:15`, one `type` per request);
///   `POST episode/list`— the FULL chapter list in one response;
///   `POST info-by-slug`— duckki's detail record (pengi SSRs the same
///                        record into the detail page's `__NUXT_DATA__`).
/// - The reader page `/read/<episodeUid>` renders every page image in
///   the HTML (pengi `data-reader-page` + `data-lazy-src`, duckki
///   `data-lazy-src` inside the `max-w-[800px]` column); novels render
///   the text into `div.prose` instead.
///
/// Field mapping: listing rows are the site's own project records —
/// `slug` + `editor.username` build the canonical series page
/// `/info/<user>/<slug>`, `update_date` is the epoch-ms stamp, `genre[]`
/// carries the genre slugs (so the Mix tab's yaoi filter works from the
/// card), `nsfw` == "nsfw" marks adult titles. Detail: `synopsis` (HTML),
/// `genre[]`, `status` (active→ongoing), `type` (manga/manhua/manhwa/
/// novel), `cover_picture`.
///
/// Free vs locked (decision D, PLAN_NOTES 2026-10-23): episode rows carry
/// `sell` — free = `sell:false`, coin-locked = `sell:true` (+`price`).
/// ONLY free rows reach the chapter list and locked content is never
/// requested. `access` is false for guests on every row and is NOT the
/// marker.
///
/// Cloudflare: both sites AND their image hosts (sv10.pengi.co,
/// cdn.duckki.net) answer 403 "Attention Required!" to non-browser
/// clients (re-probed 2026-12-03) — the app's WAF ladder carries the JSON
/// fetches and the image pipeline (imageReferer = site origin).
class NuxtshopSource implements Source {
  NuxtshopSource(this.config, this.http);

  final NuxtshopConfig config;
  final SafeHttp http;

  @override
  String get id => config.id;
  @override
  String get name => config.name;
  @override
  String get baseUrl => config.baseUrl;
  @override
  String get referer => '$baseUrl/';
  @override
  String? get imageReferer => referer;
  @override
  bool get supportsNovels => true;

  @override
  // Page URLs are permanent (`/<hash>.webp`, no token/expiry).
  bool get pageUrlsExpire => false;

  /// Newest-updated series across EVERY catalog in one list (pengi:
  /// comic + novel + comic_original + novel_original; duckki: comic +
  /// novel). Each catalog is queried with `sort:"updated"`; the merged
  /// list is re-sorted on `update_date` so the four streams interleave.
  /// The sites expose no verified popular sort on this endpoint — the
  /// homepage `project/list` popular section is not a paged feed — so
  /// [popular] returns the same update order.
  @override
  Future<List<SourceSeries>> latest({int page = 1, bool popular = false}) =>
      _merged(search: null, genre: null, page: page);

  /// Text search, same multi-catalog merge. The API fixes `type` per
  /// request, so one request per catalog per page (4 on pengi, 2 on
  /// duckki).
  @override
  Future<List<SourceSeries>> search(String query, {int page = 1}) =>
      _merged(search: query.trim(), genre: null, page: page);

  /// Genre filter — the search endpoint's `genre` array (verified slugs:
  /// pengi ยูริ → ["yuri"], duckki กำลังภายใน / ยุทธภพ → ["murim"]).
  @override
  Future<List<SourceSeries>> browseGenre(String term, {int page = 1}) =>
      _merged(search: null, genre: [term], page: page);

  Future<List<SourceSeries>> _merged({
    required String? search,
    required List<String>? genre,
    required int page,
  }) async {
    final lists = await Future.wait([
      for (final catalog in config.catalogs)
        _searchCatalog(catalog, search: search, genre: genre, page: page),
    ]);
    final seen = <String>{};
    final out = <SourceSeries>[];
    for (final list in lists) {
      for (final series in list) {
        if (seen.add(series.url)) out.add(series);
      }
    }
    // Newest first across catalogs; rows without a stamp stay last.
    out.sort((a, b) {
      final am = a.lastUpdatedMs;
      final bm = b.lastUpdatedMs;
      if (am == null && bm == null) return 0;
      if (am == null) return 1;
      if (bm == null) return -1;
      return bm.compareTo(am);
    });
    return out;
  }

  Future<List<SourceSeries>> _searchCatalog(
    NuxtshopCatalog catalog, {
    required String? search,
    required List<String>? genre,
    required int page,
  }) async {
    final json = await _postJson(
      config.searchUri,
      config.searchBody(
        type: catalog.type,
        search: search,
        genre: genre,
        page: page,
      ),
    );
    return parseNuxtshopListing(
      json,
      baseUrl,
      novelCatalog: catalog.isNovel,
    );
  }

  @override
  Future<SourceSeriesDetail> detail(String sourceUrl) async {
    final uri = Uri.parse(sourceUrl);
    final Map<String, Object?> record;
    if (config.detailMode == NuxtshopDetailMode.nuxtPage) {
      // pengi: the public detail page SSRs the project into __NUXT_DATA__.
      final html = await _getHtml(uri);
      final parsed = pengiProjectRecord(html);
      if (parsed == null) {
        throw SourceException(
          id,
          SourceErrorKind.parse,
          detail: 'no project payload on $sourceUrl',
        );
      }
      record = parsed;
    } else {
      final (username, slug) = _userSlug(uri, sourceUrl);
      final json = await _postJson(
        config.infoBySlugUri,
        config.infoBody(username, slug),
      );
      final data = json['data'];
      if (data is! Map) {
        throw SourceException(
          id,
          SourceErrorKind.notFound,
          detail: 'no project for $username/$slug',
        );
      }
      record = Map<String, Object?>.from(data);
    }

    final projectId = (record['uid'] as String?)?.trim() ?? '';
    if (projectId.isEmpty) {
      throw SourceException(
        id,
        SourceErrorKind.parse,
        detail: 'project without uid on $sourceUrl',
      );
    }
    final chapters = await _episodes(projectId);
    return nuxtshopDetailFromRecord(record, chapters, baseUrl: baseUrl);
  }

  /// duckki detail URL `/info/<editorUsername>/<slug>` → its two path
  /// segments (the info-by-slug body keys).
  (String, String) _userSlug(Uri uri, String sourceUrl) {
    final segs = uri.pathSegments;
    if (segs.length < 3 || segs[0] != 'info') {
      throw SourceException(
        id,
        SourceErrorKind.parse,
        detail: 'bad series url: $sourceUrl',
      );
    }
    return (segs[1], segs[2]);
  }

  Future<List<SourceChapter>> _episodes(String projectId) async {
    final json = await _postJson(
      config.episodeListUri,
      config.episodeBody(projectId),
    );
    return parseNuxtshopEpisodes(json, baseUrl);
  }

  /// Reader content markers, split per kind: a comic page only counts its
  /// reader column's images (the Nuxt shell carries unrelated UI images
  /// with the same lazy attribute), a novel only its prose block. Waiting
  /// on the wrong marker would read the shell before the content paints.
  static const _comicReady =
      'img[data-reader-page], div[class*="max-w-[800px]"] img[data-lazy-src]';
  static const _novelReady = 'div.prose';

  /// Rendered-DOM fetch for reader pages (see [SafeHttp.getRenderedHtml]):
  /// pengi/duckki hand a plain HTTP client an empty Nuxt shell — the page
  /// images/text are painted client-side (probed 2026-12-04).
  Future<String> _renderedReader(Uri uri, {required String readySelector}) async {
    try {
      return await http.getRenderedHtml(
        uri,
        referer: referer,
        readySelector: readySelector,
      );
    } on NetException catch (e) {
      throw _mapNet(uri, e);
    }
  }

  @override
  Future<ChapterPages> pages(String chapterUrl) async {
    final uri = Uri.parse(chapterUrl);
    final body = await _getHtml(uri);
    final images = parseNuxtshopReaderImages(body);
    if (images.isNotEmpty) return ChapterPages(imageUrls: images);
    // Novel chapter: the same page renders text, no page images.
    if (parseNuxtshopNovelText(body) != null) {
      return const ChapterPages(imageUrls: []);
    }
    // Client-rendered reader (the normal shape on both sites): parse the
    // hydrated DOM instead of the shell.
    final rendered =
        await _renderedReader(uri, readySelector: _comicReady);
    final renderedImages = parseNuxtshopReaderImages(rendered);
    if (renderedImages.isNotEmpty) {
      return ChapterPages(imageUrls: renderedImages);
    }
    if (parseNuxtshopNovelText(rendered) != null) {
      return const ChapterPages(imageUrls: []);
    }
    throw SourceException(
      id,
      SourceErrorKind.parse,
      detail: 'no reader content on $chapterUrl',
    );
  }

  @override
  Future<String?> novelText(String chapterUrl) async {
    final uri = Uri.parse(chapterUrl);
    final body = await _getHtml(uri);
    final text = parseNuxtshopNovelText(body);
    if (text != null) return text;
    return parseNuxtshopNovelText(
        await _renderedReader(uri, readySelector: _novelReady));
  }

  /// No homepage recent-grid: the JSON API's `update_date` stamps already
  /// ride every listing row.
  @override
  Future<List<SourceRecentStamp>> recentStamps() async => const [];

  /// No genre-list endpoint exists — neither site ships the client-side
  /// picker's label→slug map in its HTML, so [NuxtshopConfig.genres]
  /// exposes only the verified slug vocabulary harvested from real card
  /// payloads (the term IS the API filter value).
  @override
  Future<List<SourceGenre>> genres() async => [
        for (final slug in config.genres)
          SourceGenre(name: _genreLabel(slug), term: slug),
      ];

  static String _genreLabel(String slug) => slug
      .split(RegExp(r'[-\s]+'))
      .where((part) => part.isNotEmpty)
      .map((part) => part[0].toUpperCase() + part.substring(1))
      .join(' ');

  Future<String> _getHtml(Uri uri) async {
    try {
      final body = await http.getHtml(uri, referer: referer);
      if (looksLikeCloudflarePage(body)) throw SourceException.cloudflare(id);
      return body;
    } on NetException catch (e) {
      throw _mapNet(uri, e);
    }
  }

  Future<Map<String, Object?>> _postJson(
    Uri uri,
    Map<String, Object?> body,
  ) async {
    final String text;
    try {
      final bytes = await http.postJson(uri, body, referer: referer);
      text = utf8.decode(bytes, allowMalformed: true);
    } on NetException catch (e) {
      throw _mapNet(uri, e);
    }
    if (looksLikeCloudflarePage(text)) throw SourceException.cloudflare(id);
    Object? decoded;
    try {
      decoded = jsonDecode(text);
    } on FormatException {
      throw SourceException(
        id,
        SourceErrorKind.parse,
        detail: 'non-JSON response at $uri [${_bodyShape(text)}]',
      );
    }
    if (decoded is! Map) {
      throw SourceException(
        id,
        SourceErrorKind.parse,
        detail: 'unexpected JSON shape at $uri [${_bodyShape(text)}]',
      );
    }
    return Map<String, Object?>.from(decoded);
  }

  /// Structural tag of an unexpected body for site-break diagnostics:
  /// an HTML title tells a challenge page ("Just a moment...") from the
  /// site's own SPA shell; a short text prefix covers everything else.
  /// Never dumps more than a tag (2026-12-03: duckki answered non-JSON
  /// after its challenge had cleared).
  static String _bodyShape(String text) {
    final t = text.trimLeft();
    if (t.startsWith('<')) {
      final title = RegExp(r'<title[^>]*>([^<]{0,60})', caseSensitive: false)
          .firstMatch(t)
          ?.group(1)
          ?.trim();
      return 'html(${title == null || title.isEmpty ? 'no-title' : title},'
          '${text.length}B)';
    }
    final head = t.length > 40 ? t.substring(0, 40) : t;
    return 'text(${text.length}B):$head';
  }

  SourceException _mapNet(Uri uri, NetException e) {
    final status = e.statusCode;
    // Cloudflare answers 403 (block/challenge) or 429/503 (rate/edge).
    if (status == 403 || status == 429 || status == 503) {
      return SourceException(
        id,
        SourceErrorKind.cloudflare,
        detail: 'HTTP $status at $uri',
      );
    }
    if (status == 404) {
      return SourceException(
        id,
        SourceErrorKind.notFound,
        detail: 'HTTP 404 at $uri',
      );
    }
    return SourceException(id, SourceErrorKind.network, detail: e.toString());
  }
}
