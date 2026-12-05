import '../../../core/net/net_exception.dart';
import '../../../core/net/safe_http.dart';
import '../source_api.dart';
import 'oremanga_parse.dart';
import 'oremanga_reader.dart';

export 'oremanga_parse.dart';
export 'oremanga_reader.dart';

/// oremanga.net — rebuilt on Next.js App Router (probed live 2026-12-06;
/// the 2026-11-03 WordPress theme is gone — every old selector counts 0).
///
/// - series: `/manga/<slug>` (old `/series/<Slug>/` 301s here);
/// - chapters: `/manga/<slug>/chapter-<n>` — the old
///   `/<slug>/<n>-<slug>/` shape answers 404, hence the reader-side shim
///   in [OremangaSource.pages] for rows stored before the rebuild;
/// - feed: `/latest/page/N` ("อัปเดตล่าสุด", 24 tiles per page; the
///   homepage renders the first 12 of the same listing);
/// - search: the public `GET /api/v1/search?q=` JSON endpoint — the site's
///   `/?s=` no longer searches (it returns the homepage) and `/search` is
///   a client-rendered shell;
/// - genres: `/genre/<term>/page/N`;
/// - chapter pages ship the page list in the RSC flight payload
///   (`"pages":[{"index","src","puzzle"}]`), with only page 1 rendered as
///   an `<img data-pg>`; see [oremanga_parse.dart] and
///   [oremanga_reader.dart] for the rules.
///
/// Images on `img.oremanga.net` answer 200 with or without a Referer.
class OremangaSource implements Source {
  OremangaSource(this.http);

  final SafeHttp http;

  @override
  String get id => 'oremanga';
  @override
  String get name => 'Oremanga';
  @override
  String get baseUrl => oremangaBase;
  @override
  String get referer => '$baseUrl/';
  @override
  String? get imageReferer => referer;
  @override
  bool get supportsNovels => false;

  /// Page URLs are permanent media paths (`/2026/09/<bucket>/<hash>.jpg`)
  /// with no signature or expiry — cached lists stay valid.
  @override
  bool get pageUrlsExpire => false;

  @override
  Future<List<SourceSeries>> latest({
    int page = 1,
    bool popular = false,
  }) async {
    // Page 1 is `/latest`, not the homepage: the homepage's "อัปเดตล่าสุด"
    // section renders only the first 12 of the same 24 tiles that
    // `/latest/page/1` lists, so paging from the homepage would drop
    // entries 13–24 for good. `/latest/page/N` is the site's own
    // continuation. No popularity ordering is used for this source.
    final uri = page <= 1
        ? Uri.parse('$baseUrl/latest')
        : Uri.parse('$baseUrl/latest/page/$page');
    return parseOremangaUpdateTiles(await _fetch(uri));
  }

  @override
  Future<List<SourceSeries>> search(String query, {int page = 1}) async {
    final q = query.trim();
    if (q.isEmpty) return const [];
    // `/?s=` renders the homepage; `/search` is a client shell whose hits
    // only exist in this JSON endpoint (24 per page, `hasMore`).
    final uri = Uri.parse('$baseUrl/api/v1/search').replace(
      queryParameters: {
        'q': q,
        if (page > 1) 'page': '$page',
      },
    );
    return parseOremangaSearchJson(await _fetch(uri));
  }

  @override
  Future<SourceSeriesDetail> detail(String sourceUrl) async {
    return parseOremangaDetail(await _fetch(Uri.parse(sourceUrl)), sourceUrl);
  }

  @override
  Future<ChapterPages> pages(String chapterUrl) async {
    // Rows saved by installs that read the old site still carry its 404ing
    // chapter URLs; rewrite before the request so those chapters open.
    final target = oremangaLegacyChapterUrl(chapterUrl);
    final urls = parseOremangaPages(await _fetch(Uri.parse(target)));
    if (urls.isEmpty) {
      throw SourceException(
        id,
        SourceErrorKind.parse,
        detail: 'no reader pages on $target',
      );
    }
    return ChapterPages(imageUrls: urls);
  }

  @override
  Future<String?> novelText(String chapterUrl) async => null;

  @override
  Future<List<SourceRecentStamp>> recentStamps() async =>
      parseOremangaRecentStamps(await _fetch(Uri.parse('$baseUrl/')));

  @override
  Future<List<SourceGenre>> genres() async =>
      parseOremangaGenres(await _fetch(Uri.parse('$baseUrl/')));

  @override
  Future<List<SourceSeries>> browseGenre(String term, {int page = 1}) async {
    final slug = Uri.encodeComponent(term);
    final uri = page <= 1
        ? Uri.parse('$baseUrl/genre/$slug')
        : Uri.parse('$baseUrl/genre/$slug/page/$page');
    return parseOremangaCards(await _fetch(uri));
  }

  Future<String> _fetch(Uri uri) async {
    try {
      return await http.getHtml(uri, referer: referer);
    } on NetException catch (e) {
      throw _netError(e, uri);
    }
  }

  SourceException _netError(NetException e, Uri uri) {
    if (e.statusCode == 403) return SourceException.cloudflare(id);
    if (e.statusCode == 404) {
      return SourceException(id, SourceErrorKind.notFound, detail: '$uri');
    }
    return SourceException(id, SourceErrorKind.network, detail: e.toString());
  }
}
