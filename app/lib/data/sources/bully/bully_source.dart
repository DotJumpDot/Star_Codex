import '../../../core/net/net_exception.dart';
import '../../../core/net/safe_http.dart';
import '../source_api.dart';
import 'bully_parse.dart';

export 'bully_parse.dart';

/// bully-manga.com — rebuilt on Next.js App Router (probed live 2026-12-06;
/// the old static engine's `.mc-*`/`.sh-*` selectors and `IMAGE_MAP` all
/// count 0, so the source returned empty feeds and searches).
///
/// - feed: `/genres/all`, page N `/genres/all/<N>` (the `?page=` form
///   serves page 1 again — never used). Cards are `article.card[data-slug]`.
/// - search: `/search?keyword=<q>&page=<N>`, server-rendered cards.
/// - genres: `/genres/<Term>[/<N>]`; the menu is the facet nav.
/// - detail: `/<slug>` with a server-rendered chapter WINDOW; the page's
///   own total fills the rest by URL pattern (see [parseBullyDetail]).
/// - pages: `/<slug>-ep<N>` (stored rows already use this shape) with the
///   ordered list in the RSC flight payload; the rendered `<img class="pg">`
///   tags are brand-logo placeholders.
///
/// No Cloudflare challenge was observed on the probed pages.
class BullyMangaSource implements Source {
  BullyMangaSource(this.http);

  final SafeHttp http;

  @override
  String get id => 'bully-manga';
  @override
  String get name => 'Bully Manga';
  @override
  String get baseUrl => bullyBase;
  @override
  String get referer => '$baseUrl/';
  @override
  String? get imageReferer => referer;
  @override
  bool get supportsNovels => false;

  /// Page URLs are permanent media paths (`/img/backcat/<slug>-ep<N>_<p>.jpg`)
  /// with no signature or expiry — cached lists stay valid.
  @override
  bool get pageUrlsExpire => false;

  @override
  Future<List<SourceSeries>> latest({
    int page = 1,
    bool popular = false,
  }) async {
    // The site has no popularity ordering; update order is the feed's own.
    final uri = page <= 1
        ? Uri.parse('$baseUrl/genres/all')
        : Uri.parse('$baseUrl/genres/all/$page');
    return parseBullyCards(await _fetch(uri), baseUrl: baseUrl);
  }

  @override
  Future<List<SourceSeries>> search(String query, {int page = 1}) async {
    final q = query.trim();
    if (q.isEmpty) return const [];
    final uri = Uri.parse('$baseUrl/search').replace(
      queryParameters: {'keyword': q, 'page': '$page'},
    );
    return parseBullyCards(await _fetch(uri), baseUrl: baseUrl);
  }

  @override
  Future<SourceSeriesDetail> detail(String sourceUrl) async {
    final detail = parseBullyDetail(
      await _fetch(Uri.parse(sourceUrl)),
      sourceUrl,
      baseUrl: baseUrl,
    );
    if (detail == null) {
      throw SourceException(
        id,
        SourceErrorKind.parse,
        detail: 'no bully series data on $sourceUrl',
      );
    }
    return detail;
  }

  @override
  Future<ChapterPages> pages(String chapterUrl) async {
    // Old-site rows already carry the new `/<slug>-ep<N>` URLs; request the
    // stored URL as-is.
    final target = bullyChapterUrl(chapterUrl);
    final urls = parseBullyPages(await _fetch(Uri.parse(target)));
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

  /// The feed's newest-chapter rows carry relative labels ("วันนี้",
  /// "5 วัน"); anchored at fetch time they are good browse-age hints.
  @override
  Future<List<SourceRecentStamp>> recentStamps() async {
    final body = await _fetch(Uri.parse('$baseUrl/genres/all'));
    return parseBullyRecentStamps(body, baseUrl: baseUrl);
  }

  @override
  Future<List<SourceGenre>> genres() async =>
      parseBullyGenres(await _fetch(Uri.parse('$baseUrl/genres/all')));

  @override
  Future<List<SourceSeries>> browseGenre(String term, {int page = 1}) async {
    final slug = Uri.encodeComponent(term);
    final uri = page <= 1
        ? Uri.parse('$baseUrl/genres/$slug')
        : Uri.parse('$baseUrl/genres/$slug/$page');
    return parseBullyCards(await _fetch(uri), baseUrl: baseUrl);
  }

  Future<String> _fetch(Uri uri) async {
    final String body;
    try {
      body = await http.getHtml(uri, referer: referer);
    } on NetException catch (e) {
      if (e.statusCode == 403) throw SourceException.cloudflare(id);
      if (e.statusCode == 404) {
        throw SourceException(id, SourceErrorKind.notFound, detail: '$uri');
      }
      throw SourceException(id, SourceErrorKind.network, detail: e.toString());
    }
    if (looksLikeCloudflarePage(body)) throw SourceException.cloudflare(id);
    return body;
  }
}
