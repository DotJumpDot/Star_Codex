import 'package:star_codex/data/sources/source_api.dart';

/// Canned in-memory Source for repo/widget tests — never touches the
/// network, never goes through safe_http.
class FakeSource implements Source {
  FakeSource(
    this.id, {
    Map<String, List<SourceSeries>>? searchResults,
    List<SourceSeries>? latestResults,
    Map<String, List<SourceSeries>>? genreResults,
    List<SourceGenre>? genreList,
    Map<String, SourceSeriesDetail>? details,
    Map<String, List<String>>? pagesResults,
    Map<String, String>? novelTexts,
    this.error,
    this.urlsExpire = false,
  }) : searchResults = searchResults ?? {},
       latestResults = latestResults ?? const [],
       genreResults = genreResults ?? {},
       genreList = genreList ?? const [],
       details = details ?? {},
       // Mutable copies so tests can seed maps after construction.
       pagesResults = Map.of(pagesResults ?? const {}),
       novelTexts = Map.of(novelTexts ?? const {});

  @override
  final String id;

  /// Keyed by trimmed query; missing key → empty results.
  final Map<String, List<SourceSeries>> searchResults;
  final List<SourceSeries> latestResults;
  final Map<String, List<SourceSeries>> genreResults;
  final List<SourceGenre> genreList;
  final Map<String, SourceSeriesDetail> details;

  /// Keyed by chapter URL; missing key → parse error (empty list).
  final Map<String, List<String>> pagesResults;

  /// Keyed by chapter URL; missing key → null (doc 06: image+null = bug).
  final Map<String, String> novelTexts;

  /// When non-null, every network call throws it (Cloudflare simulation).
  /// Mutable so tests can flip a source offline mid-run.
  Object? error;

  /// Drives [pageUrlsExpire] (nekopost-style signed-URL sources).
  final bool urlsExpire;

  /// Optional per-source latency for the progressive-feed test (the
  /// repo emits partial pages as each source lands).
  Duration latestDelay = Duration.zero;

  int searchCalls = 0;
  int detailCalls = 0;
  int pagesCalls = 0;
  int novelCalls = 0;
  bool latestPopular = false; // last ordering the repo asked for
  List<String> searchedQueries = [];

  @override
  String get name => id;
  @override
  String get baseUrl => 'https://example.com/$id';
  @override
  String get referer => 'https://example.com/$id/';
  @override
  String? get imageReferer => referer;
  @override
  bool get supportsNovels => false;

  @override
  bool get pageUrlsExpire => urlsExpire;

  @override
  Future<List<SourceSeries>> search(String query, {int page = 1}) async {
    searchCalls++;
    searchedQueries.add(query);
    if (error != null) throw error!;
    return searchResults[query] ?? const [];
  }

  @override
  Future<List<SourceSeries>> latest({
    int page = 1,
    bool popular = false,
  }) async {
    latestPopular = popular;
    if (latestDelay > Duration.zero) await Future<void>.delayed(latestDelay);
    if (error != null) throw error!;
    return page == 1 ? latestResults : const [];
  }

  @override
  Future<List<SourceGenre>> genres() async {
    if (error != null) throw error!;
    return genreList;
  }

  @override
  Future<List<SourceSeries>> browseGenre(String term, {int page = 1}) async {
    if (error != null) throw error!;
    return page == 1 ? (genreResults[term] ?? const []) : const [];
  }

  @override
  Future<SourceSeriesDetail> detail(String sourceUrl) async {
    detailCalls++;
    if (error != null) throw error!;
    return details[sourceUrl] ??
        const SourceSeriesDetail(title: 'detail?', chapters: []);
  }

  @override
  Future<ChapterPages> pages(String chapterUrl) async {
    pagesCalls++;
    if (error != null) throw error!;
    final urls = pagesResults[chapterUrl];
    if (urls == null || urls.isEmpty) {
      throw SourceException(id, SourceErrorKind.parse, detail: 'no pages');
    }
    return ChapterPages(imageUrls: urls);
  }

  @override
  Future<String?> novelText(String chapterUrl) async {
    novelCalls++;
    if (error != null) throw error!;
    return novelTexts[chapterUrl];
  }

  /// Optional homepage-grid stamps — null (default) = no-op like the
  /// production engines without a grid.
  List<SourceRecentStamp>? recentStampsResult;

  @override
  Future<List<SourceRecentStamp>> recentStamps() async =>
      recentStampsResult ?? const [];
}

/// Distinct results per page — pagination (loadMore / auto-fill) tests.
/// A page number missing from [pagesByNo] is empty (the source ended).
class PagedSource extends FakeSource {
  PagedSource(super.id, {required this.pagesByNo, super.details});

  final Map<int, List<SourceSeries>> pagesByNo;

  @override
  Future<List<SourceSeries>> latest({
    int page = 1,
    bool popular = false,
  }) async {
    if (error != null) throw error!;
    return pagesByNo[page] ?? const [];
  }
}
