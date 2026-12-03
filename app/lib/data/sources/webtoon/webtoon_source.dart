import 'dart:math' show max;

import '../../../core/net/net_exception.dart';
import '../../../core/net/safe_http.dart';
import '../source_api.dart';
import 'webtoon_parse.dart';

/// WEBTOON Thai — https://www.webtoons.com/th (LINE WEBTOON Thailand,
/// probed live 2026-12-03; spec `Docs/Reseach/webtoons.md`).
///
/// Plain server-rendered HTML, no Cloudflare / captcha / login. Two
/// catalogs, both image comics:
///  - **Originals** — official series incl. the `web_novel` ("นิยาย") and
///    `tiptoon` ("ทิปตูน") genres, which are IMAGE episodes too (the
///    viewer renders `#_imageList` exactly like a comic), hence `type` is
///    always `'manhwa'` and [supportsNovels] stays false.
///  - **Canvas** — user-published series (this is where the 18+ titles
///    live; `data-title-unsuitable-for-children="true"` on the card).
///
/// FEED: the site has no global newest-first page, so [latest] merges two
/// requests per app page — the Originals weekday schedule
/// `/th/originals/<weekday>?sortOrder=…` for the day `page-1` days before
/// today (7 days max), then Canvas browse
/// `/th/canvas/list?genreTab=ALL&sortOrder=…&page=N`. Listing cards carry
/// NO timestamps (only `span.badge_up2` = "updated today"), so Originals
/// cards are stamped at that day's LOCAL midnight minus their position in
/// minutes (keeps the site's order inside the day while the app's time
/// sort still places whole days correctly), and Canvas cards only when
/// they carry the "อัป" badge. [popular] switches both to `sortOrder=MANA`.
///
/// DETAIL: `/th/<genre>/<slug>/list?title_no=N` (Originals) or
/// `/th/canvas/<slug>/list?title_no=N` (Canvas) — the exact href the
/// site links, which is the series identity. Title `h1.subj`/`h3.subj`,
/// genres `h2.genre`/`p.genre`, synopsis `p.summary` (Canvas:
/// `og:description`), status from `p.day_info span.txt_ico_completed` /
/// `span.txt_ico_up`, cover `og:image` (or `span.thmb img`). Chapters:
/// `ul#_listUl > li._episodeItem`, 10 per page; every page is fetched
/// (page count from the inline `serviceEpisodeNoList`, else the
/// `div.paginate a.pg_page`/`pg_next` window), rows ascend by
/// `data-episode-no`, date `span.date` (Thai month abbreviations).
///
/// FREE vs LOCKED: the Thai service is entirely free (`isAvailableCoinShop
/// :false`, `episodeList.js` hardcodes `FREE_POLICY`, no lock/coin markup
/// in any probed list), so every row is returned — but rows carrying
/// `.ico_lock3` / `.ico_money` / `._btnLock` are dropped defensively and
/// their URLs are never requested.
///
/// READER: the viewer URL MUST keep its full path (the short `/th/viewer`
/// forms 404). Page images come from `div#_imageList img._images`
/// `data-url` (absolute, `webtoon-phinf.pstatic.net`); `src` is a
/// transparent placeholder. The image CDN 403s unless the request carries
/// exactly `Referer: https://www.webtoons.com/` → [imageReferer].
class WebtoonSource implements Source {
  WebtoonSource(this.http, {DateTime Function()? now})
      : _now = now ?? DateTime.now;

  final SafeHttp http;

  /// Injectable clock (the weekday feed is derived from "today").
  final DateTime Function() _now;

  @override
  String get id => 'webtoon';
  @override
  String get name => 'WEBTOON';
  @override
  String get baseUrl => 'https://www.webtoons.com';
  @override
  String get referer => '$baseUrl/';
  @override
  String? get imageReferer => referer;
  @override
  bool get supportsNovels => false;
  @override
  bool get pageUrlsExpire => false;

  @override
  Future<List<SourceSeries>> latest({
    int page = 1,
    bool popular = false,
  }) async {
    if (page < 1) return const [];
    final sort = popular ? 'MANA' : 'UPDATE';
    final today = _now();
    final midnight = DateTime(today.year, today.month, today.day);

    final requests = <Future<String>>[];
    DateTime? scheduleDay;
    if (page <= 7) {
      // The weekday schedule for the day `page - 1` days ago: page 1 is
      // today's schedule, page 7 the oldest day of the week.
      scheduleDay = midnight.subtract(Duration(days: page - 1));
      requests.add(_fetch(Uri.parse(
        '$baseUrl/th/originals/${webtoonWeekdaySlugs[scheduleDay.weekday - 1]}'
        '?sortOrder=$sort',
      )));
    }
    requests.add(_fetch(Uri.parse(
      '$baseUrl/th/canvas/list?genreTab=ALL&sortOrder=$sort&page=$page',
    )));
    final bodies = await Future.wait(requests);

    final out = <SourceSeries>[];
    if (scheduleDay != null) {
      out.addAll(parseWebtoonOriginalsCards(
        bodies.first,
        dayMidnightMs: scheduleDay.millisecondsSinceEpoch,
      ));
    }
    out.addAll(parseWebtoonCanvasCards(
      bodies.last,
      todayMidnightMs: midnight.millisecondsSinceEpoch,
      indexOffset: (page - 1) * 20,
    ));
    return _dedupe(out);
  }

  @override
  Future<List<SourceSeries>> search(String query, {int page = 1}) async {
    final keyword = query.trim();
    if (keyword.isEmpty || page < 1) return const [];
    // The combined `/th/search` preview only shows 12+10 cards and does
    // not paginate; the dedicated sections paginate (30 Originals / 28
    // Canvas per page), so page N asks both and merges.
    final bodies = await Future.wait([
      _fetch(Uri.parse('$baseUrl/th/search/originals').replace(
        queryParameters: {'keyword': keyword, 'page': '$page'},
      )),
      _fetch(Uri.parse('$baseUrl/th/search/canvas').replace(
        queryParameters: {'keyword': keyword, 'page': '$page'},
      )),
    ]);
    return _dedupe([
      for (final body in bodies) ...parseWebtoonSearchCards(body),
    ]);
  }

  @override
  Future<SourceSeriesDetail> detail(String sourceUrl) async {
    final base = Uri.parse(sourceUrl);
    final bodies = <int, String>{1: await _fetch(base)};
    final header = parseWebtoonDetailHeader(bodies[1]!, sourceUrl);

    final pageCount = await _chapterPageCount(base, bodies);
    // Remaining pages with at most 3 in flight (SafeHttp's per-host
    // politeness queue is stricter still: 2 concurrent, ~700 ms apart).
    final pending = [
      for (var p = 2; p <= pageCount; p++)
        if (!bodies.containsKey(p)) p,
    ];
    var cursor = 0;
    Future<void> worker() async {
      while (true) {
        final i = cursor++;
        if (i >= pending.length) return;
        final p = pending[i];
        bodies[p] = await _fetch(_pageUri(base, p));
      }
    }

    await Future.wait([
      for (var w = 0; w < 3 && w < pending.length; w++) worker(),
    ]);

    // Merge pages; dedupe by chapter URL (an out-of-range page clamps to
    // the last one on this site) and ascend by the site's episode number.
    final byUrl = <String, SourceChapter>{};
    for (final body in bodies.values) {
      for (final chapter in parseWebtoonChapterRows(body)) {
        byUrl[chapter.url] = chapter;
      }
    }
    final chapters = byUrl.values.toList()
      ..sort((a, b) => a.number.compareTo(b.number));

    return SourceSeriesDetail(
      title: header.title,
      altTitles: header.altTitles,
      description: header.description,
      tags: header.tags,
      type: header.type,
      status: header.status,
      coverUrl: header.coverUrl,
      chapters: chapters,
    );
  }

  /// Total chapter-list pages. The Originals pages embed the site's own
  /// full episode-number array (`serviceEpisodeNoList`) → exact count.
  /// Canvas pages don't, so the `div.paginate` window is walked: fetch
  /// the highest advertised page until it stops advertising a higher one
  /// (the window slides in blocks of ten; fetched pages are kept, so the
  /// walk costs no extra requests for the pages themselves).
  Future<int> _chapterPageCount(Uri base, Map<int, String> bodies) async {
    final hint = parseWebtoonChapterPageHint(bodies[1]!);
    if (hint != null) return max(1, hint);
    var pageCount = 1;
    var target = parseWebtoonChapterPageNumbers(bodies[1]!)
        .fold<int>(1, (a, b) => max(a, b));
    // The window slides in blocks of ten, so N/10 probes reach N pages;
    // the guard only bounds a pathological (or looping) paginate block.
    var guard = 0;
    while (guard++ < 400) {
      if (target > pageCount) pageCount = target;
      if (target <= 1 || bodies.containsKey(target)) break;
      final body = await _fetch(_pageUri(base, target));
      bodies[target] = body;
      final next = parseWebtoonChapterPageNumbers(body)
          .fold<int>(1, (a, b) => max(a, b));
      if (next <= target) break;
      target = next;
    }
    return pageCount;
  }

  @override
  Future<ChapterPages> pages(String chapterUrl) async {
    final urls = parseWebtoonPageImages(await _fetch(Uri.parse(chapterUrl)));
    if (urls.isEmpty) {
      throw SourceException(
        id,
        SourceErrorKind.parse,
        detail: 'no #_imageList data-url images on $chapterUrl',
      );
    }
    return ChapterPages(imageUrls: urls);
  }

  @override
  Future<String?> novelText(String chapterUrl) async => null;

  @override
  Future<List<SourceRecentStamp>> recentStamps() async => const [];

  @override
  Future<List<SourceGenre>> genres() async {
    // The two catalogs expose their genre navs on different pages: the
    // Originals nav lives on any /th/genres… page, the Canvas tabs on
    // /th/canvas/list. Terms are prefixed so browseGenre can dispatch.
    final bodies = await Future.wait([
      _fetch(Uri.parse('$baseUrl/th/genres')),
      _fetch(Uri.parse('$baseUrl/th/canvas/list?genreTab=ALL&sortOrder=UPDATE')),
    ]);
    return [
      ...parseWebtoonOriginalsGenres(bodies[0]),
      ...parseWebtoonCanvasGenres(bodies[1]),
    ];
  }

  @override
  Future<List<SourceSeries>> browseGenre(String term, {int page = 1}) async {
    if (page < 1) return const [];
    if (term.startsWith('c:')) {
      final tab = term.substring(2).trim();
      if (tab.isEmpty) return const [];
      final today = _now();
      final midnight = DateTime(today.year, today.month, today.day);
      final body = await _fetch(Uri.parse(
        '$baseUrl/th/canvas/list?genreTab=$tab&sortOrder=UPDATE&page=$page',
      ));
      return parseWebtoonCanvasCards(
        body,
        todayMidnightMs: midnight.millisecondsSinceEpoch,
        indexOffset: (page - 1) * 20,
      );
    }
    if (term.startsWith('o:')) {
      final code = term.substring(2).trim();
      // The whole genre arrives on one page (no pagination on the site).
      if (code.isEmpty || page > 1) return const [];
      final body = await _fetch(
        Uri.parse('$baseUrl/th/genres/$code?sortOrder=UPDATE'),
      );
      return parseWebtoonOriginalsCards(body);
    }
    return const [];
  }

  Uri _pageUri(Uri base, int page) => base.replace(
        queryParameters: {...base.queryParameters, 'page': '$page'},
      );

  List<SourceSeries> _dedupe(List<SourceSeries> items) {
    final seen = <String>{};
    return [
      for (final s in items)
        if (seen.add(s.url)) s,
    ];
  }

  Future<String> _fetch(Uri uri) async {
    final String body;
    try {
      body = await http.getHtml(uri, referer: referer);
    } on NetException catch (e) {
      if (e.statusCode == 404) {
        throw SourceException(id, SourceErrorKind.notFound, detail: '$uri');
      }
      throw SourceException(id, SourceErrorKind.network, detail: e.toString());
    }
    // No Cloudflare on this site today; the app's WAF ladder owns the
    // retry when a challenge ever appears.
    if (looksLikeCloudflarePage(body)) throw SourceException.cloudflare(id);
    return body;
  }
}
