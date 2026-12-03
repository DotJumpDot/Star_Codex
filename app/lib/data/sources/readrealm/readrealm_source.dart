import 'dart:convert';

import '../../../core/net/net_exception.dart';
import '../../../core/net/safe_http.dart';
import '../source_api.dart';
import 'readrealm_parse.dart';

/// ReadRealm (readrealm.co) — Thai manga + novel site on a Next.js 14
/// App Router front end with a clean public JSON API at
/// `https://api.readrealm.co` (probed 2026-12-03; no auth, no Cloudflare
/// challenge for plain GETs). Both catalogs (`book_type` `comic` and
/// `novel`) ship enabled; `supportsNovels` is true.
///
/// Endpoints used:
///  - feed/search/genre: `GET /reader/book/getSearchBook` — `searchType`
///    (`comic`|`novel`) and `page` (1-based, 20/page) are MANDATORY, an
///    empty `searchType` or a missing `page` answers HTTP 500. The cards
///    carry title/cover/categories/rating but NO timestamp, so exact
///    newest-first stamps for the two merged type lists come from the
///    fixed window endpoints `getComicsUpdate` (30) + `getNovelsUpdate`
///    (40) and are merged by card ID; items outside that window keep a
///    null stamp (spec §10 — the site exposes no other per-series date).
///  - detail: `GET /reader/book/getBookHomePage?book_type=&book_id=`.
///  - chapters: `GET /reader/book/getListChaptersSectionPage?book_type=
///    &book_id=&start_index=<1-based chapter ordinal>&sort=asc` — 50 rows
///    per call; the list mixes free (`book_chapter_price "0"`) and
///    coin-locked (>0) rows, and ONLY free rows are kept (decision D, no
///    paywall work; a locked reader page is gated server-side anyway).
///  - comic pages + novel text: the chapter HTML page's RSC flight
///    payload (`self.__next_f.push`) — there is no content API. Comic
///    image URL = `https://image.readrealm.co/<fileName>` (absolute,
///    ordered, no Referer/token); novel text is an HTML string stored in
///    a flight row, decoded to `\n\n` paragraphs.
///
/// Series URL = the site's canonical `/comic/<book_ID>` / `/novel/<book_ID>`
/// page; chapter URL = `/comic/chapter/<ID>` / `/novel/chapter/<ID>`.
/// Genres = the site's hardcoded 22-name list, indexed by `book_category`
/// values.
class ReadrealmSource implements Source {
  ReadrealmSource(this.http);

  final SafeHttp http;

  @override
  String get id => 'readrealm';
  @override
  String get name => 'ReadRealm';
  @override
  String get baseUrl => readrealmBase;
  @override
  String get referer => '$readrealmBase/';

  /// The image CDN serves bytes without any Referer (spec §8) — sending
  /// none keeps the app's image fetches identical to the site's own.
  @override
  String? get imageReferer => null;

  @override
  bool get supportsNovels => true;

  @override
  bool get pageUrlsExpire => false;

  @override
  Future<List<SourceSeries>> search(String query, {int page = 1}) async {
    final text = query.trim();
    final lists = await Future.wait([
      _searchBook(type: 'comic', page: page, text: text),
      _searchBook(type: 'novel', page: page, text: text),
    ]);
    final seen = <String>{};
    return [
      for (final list in lists)
        for (final card in list)
          if (seen.add(card.series.url)) card.series,
    ];
  }

  /// Latest = the comic + novel `searchSort=update` pages merged
  /// newest-first by the update stamp (deduped). `popular` asks both
  /// types for `searchSort=popular` (views desc) and merges globally by
  /// view count instead.
  @override
  Future<List<SourceSeries>> latest({int page = 1, bool popular = false}) async {
    final sort = popular ? 'popular' : 'update';
    final cards = await Future.wait([
      _searchBook(type: 'comic', page: page, sort: sort),
      _searchBook(type: 'novel', page: page, sort: sort),
    ]);
    if (popular) return readrealmMergePopular(cards[0], cards[1]);
    return readrealmMergeNewestFirst(
        cards[0], cards[1], await _updateStamps());
  }

  @override
  Future<SourceSeriesDetail> detail(String sourceUrl) async {
    final (bookType, bookId) = _seriesIds(sourceUrl);
    final json = await _getJson(
      Uri.parse('$readrealmApi/reader/book/getBookHomePage').replace(
        queryParameters: {'book_type': bookType, 'book_id': bookId},
      ),
    );
    final info = readrealmDetailFromJson(json, bookType: bookType);
    if (info == null) {
      throw SourceException(
        id,
        SourceErrorKind.notFound,
        detail: 'no book at $sourceUrl',
      );
    }
    return SourceSeriesDetail(
      title: info.title,
      description: info.description,
      tags: info.tags,
      type: info.type,
      status: info.status,
      coverUrl: info.coverUrl,
      chapters: await _chapters(bookType, bookId),
    );
  }

  @override
  Future<ChapterPages> pages(String chapterUrl) async {
    final uri = Uri.tryParse(chapterUrl);
    final segments = uri?.pathSegments ?? const <String>[];
    if (uri == null || segments.length < 2) {
      throw SourceException(
        id,
        SourceErrorKind.parse,
        detail: 'bad chapter url: $chapterUrl',
      );
    }
    // Novels are text: the reader shows [novelText], never image pages.
    if (segments.first == 'novel') {
      return const ChapterPages(imageUrls: []);
    }
    if (segments.first != 'comic') {
      throw SourceException(
        id,
        SourceErrorKind.parse,
        detail: 'bad chapter url: $chapterUrl',
      );
    }
    final body = await _getHtml(uri);
    final urls = readrealmComicImages(readrealmJoinFlight(body));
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
    if (uri == null || segments.isEmpty || segments.first != 'novel') {
      return null;
    }
    final html = readrealmNovelHtml(readrealmJoinFlight(await _getHtml(uri)));
    if (html == null) return null;
    final text = readrealmHtmlToText(html);
    return text.isEmpty ? null : text;
  }

  @override
  Future<List<SourceGenre>> genres() async => [
        for (var i = 0; i < readrealmCategories.length; i++)
          SourceGenre(name: readrealmCategories[i], term: '$i'),
      ];

  /// Stamps already ride the listings/update windows — no grid needed
  /// beyond [latest]'s merge.
  @override
  Future<List<SourceRecentStamp>> recentStamps() async => const [];

  @override
  Future<List<SourceSeries>> browseGenre(String term, {int page = 1}) async {
    final cards = await Future.wait([
      _searchBook(type: 'comic', page: page, category: term),
      _searchBook(type: 'novel', page: page, category: term),
    ]);
    return readrealmMergeNewestFirst(
        cards[0], cards[1], await _updateStamps());
  }

  // --- wire -------------------------------------------------------------

  /// One `getSearchBook` page. All filter params ride along (the site
  /// sends empty strings); `page` is mandatory.
  Future<List<ReadrealmCard>> _searchBook({
    required String type,
    int page = 1,
    String text = '',
    String category = '',
    String sort = 'update',
  }) async {
    final uri = Uri.parse('$readrealmApi/reader/book/getSearchBook').replace(
      queryParameters: {
        'searchText': text,
        'searchType': type,
        'searchCategory': category,
        'searchStatus': '',
        'searchRating': '',
        'searchComicType': '',
        'searchSort': sort,
        'page': '$page',
      },
    );
    final json = await _getJson(uri);
    if (json is! List) {
      throw SourceException(
        id,
        SourceErrorKind.parse,
        detail: 'getSearchBook returned ${json.runtimeType}',
      );
    }
    final out = <ReadrealmCard>[];
    for (final raw in json) {
      final card = readrealmCardFromJson(raw);
      if (card != null) out.add(card);
    }
    return out;
  }

  /// Series URL → (book_type, book_ID) for the detail endpoint.
  (String, String) _seriesIds(String sourceUrl) {
    final segments = Uri.tryParse(sourceUrl)?.pathSegments ?? const <String>[];
    if (segments.length >= 2 &&
        (segments[0] == 'comic' || segments[0] == 'novel')) {
      return (segments[0], segments[1]);
    }
    throw SourceException(
      id,
      SourceErrorKind.parse,
      detail: 'bad series url: $sourceUrl',
    );
  }

  /// The full chapter list: 50-row windows from `start_index` until a
  /// short page. Free rows only, sorted ascending by number.
  Future<List<SourceChapter>> _chapters(String bookType, String bookId) async {
    final entries = <(double, int, SourceChapter)>[];
    var startIndex = 1;
    for (var guard = 0; guard < 400; guard++) {
      final json = await _getJson(
        Uri.parse('$readrealmApi/reader/book/getListChaptersSectionPage')
            .replace(queryParameters: {
          'book_type': bookType,
          'book_id': bookId,
          'start_index': '$startIndex',
          'sort': 'asc',
        }),
      );
      final rows = json is Map ? json['data'] : null;
      if (rows is! List) {
        throw SourceException(
          id,
          SourceErrorKind.parse,
          detail: 'no chapter data at start_index=$startIndex',
        );
      }
      for (final chapter in readrealmChaptersFromPage(
        rows,
        bookType: bookType,
        startIndex: startIndex,
      )) {
        entries.add((chapter.number, entries.length, chapter));
      }
      if (rows.length < 50) break;
      startIndex += 50;
    }
    entries.sort((a, b) {
      final byNumber = a.$1.compareTo(b.$1);
      return byNumber != 0 ? byNumber : a.$2.compareTo(b.$2);
    });
    return [for (final entry in entries) entry.$3];
  }

  /// ID → ISO update stamp from the two fixed window feeds (best-effort:
  /// a failure only costs the stamps, never the feed).
  Future<Map<String, int>> _updateStamps() async {
    final out = <String, int>{};
    for (final path in const [
      '/reader/comics/getComicsUpdate',
      '/reader/novels/getNovelsUpdate',
    ]) {
      try {
        final json = await _getJson(Uri.parse('$readrealmApi$path'));
        if (json is! List) continue;
        for (final raw in json) {
          if (raw is! Map) continue;
          final url = readrealmSeriesUrl(raw);
          final ms = readrealmIsoMs(raw['book_chapter_last_publish']);
          if (url != null && ms != null) out[url] = ms;
        }
      } on SourceException {
        // Stamps are a hint; the feed still renders without them.
      }
    }
    return out;
  }

  // --- HTTP -------------------------------------------------------------

  Future<Object?> _getJson(Uri uri) async {
    final body = await _getHtml(uri);
    try {
      return jsonDecode(body);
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
      if (e.statusCode == 404) {
        throw SourceException(
          id,
          SourceErrorKind.notFound,
          detail: 'HTTP 404 at $uri',
        );
      }
      throw SourceException(id, SourceErrorKind.network, detail: e.toString());
    }
  }
}
