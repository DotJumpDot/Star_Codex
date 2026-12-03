import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:star_codex/core/net/rate_limiter.dart';
import 'package:star_codex/core/net/safe_http.dart';
import 'package:star_codex/data/sources/webtoon/webtoon_parse.dart';
import 'package:star_codex/data/sources/webtoon/webtoon_source.dart';

/// WEBTOON Thai adapter against fixtures trimmed from the LIVE pages
/// (probed 2026-12-03: weekday schedule, Canvas browse, Originals/Canvas
/// series pages incl. pagination, viewer, both search sections, genre
/// navs). One Canvas card in `canvas_list.html` carries the site's own
/// "อัป" badge block injected verbatim from the Originals card — no live
/// Canvas card showed the badge at probe time.
void main() {
  final dir = '${Directory.current.path}/test/fixtures/webtoons';
  String fixture(String name) =>
      File('$dir/$name').readAsStringSync(encoding: utf8);

  final schedule = fixture('originals_schedule.html');
  final canvas = fixture('canvas_list.html');
  final canvasBl = fixture('canvas_bl_card.html');
  final searchOriginals = fixture('search_originals.html');
  final searchCanvas = fixture('search_canvas.html');
  final seriesP1 = fixture('series_originals_p1.html');
  final completedHeader = fixture('series_completed_header.html');
  final canvasSeriesP1 = fixture('series_canvas_p1.html');
  final canvasSeriesP2 = fixture('series_canvas_p2.html');
  final viewer = fixture('viewer.html');
  final genresOriginals = fixture('genres_originals.html');
  final genresCanvas = fixture('genres_canvas.html');

  const seriesUrl =
      'https://www.webtoons.com/th/drama/my-desire-is-not-a-sin/list?title_no=9709';
  String pageUrl(String base, int page) => Uri.parse(base)
      .replace(queryParameters: {
        ...Uri.parse(base).queryParameters,
        'page': '$page',
      })
      .toString();

  group('listing parsers', () {
    test('originals schedule: fields, day stamps, no stamp without a day', () {
      final day = DateTime(2026, 12, 2); // local midnight
      final items = parseWebtoonOriginalsCards(
        schedule,
        dayMidnightMs: day.millisecondsSinceEpoch,
      );
      expect(items.length, 4);
      final first = items.first;
      expect(first.url, seriesUrl);
      expect(first.title, 'ปรารถนาตราบาป');
      expect(first.coverUrl, startsWith('https://webtoon-phinf.pstatic.net/'));
      expect(first.type, 'manhwa');
      expect(first.isAdult, isFalse);
      expect(first.genres, contains('ดราม่า'));
      expect(first.lastUpdatedMs, day.millisecondsSinceEpoch);
      expect(items[1].lastUpdatedMs, day.millisecondsSinceEpoch - 60000);
      // The 4th card carries no "อัป" badge — the weekday stamp must not
      // depend on it.
      expect(items[3].title, 'Overgeared');
      expect(items[3].lastUpdatedMs, day.millisecondsSinceEpoch - 3 * 60000);
      // Per-genre catalogue (no day context) → honest null stamps.
      expect(
        parseWebtoonOriginalsCards(schedule)
            .every((s) => s.lastUpdatedMs == null),
        isTrue,
      );
    });

    test('canvas cards: square cover, adult flag, only the badge is stamped',
        () {
      final midnight = DateTime(2026, 12, 3).millisecondsSinceEpoch;
      final items = parseWebtoonCanvasCards(
        canvas,
        todayMidnightMs: midnight,
      );
      expect(items.length, 3);
      expect(items.first.url, contains('/th/canvas/'));
      expect(items.first.url, contains('title_no='));
      expect(items.first.type, 'manhwa');
      expect(items.first.isAdult, isTrue);
      expect(items.first.coverUrl, contains('type=f164_164'));
      expect(items[0].lastUpdatedMs, isNull);
      expect(items[1].lastUpdatedMs, midnight - 60000);
      expect(items[2].lastUpdatedMs, isNull);
      // Page 2 keeps the canvas update order monotonic.
      final paged = parseWebtoonCanvasCards(
        canvas,
        todayMidnightMs: midnight,
        indexOffset: 20,
      );
      expect(paged[1].lastUpdatedMs, midnight - 21 * 60000);
    });

    test('BL/GL card carries the Thai yaoi marker for the Mix filter', () {
      final items = parseWebtoonCanvasCards(
        canvasBl,
        todayMidnightMs: DateTime(2026, 12, 3).millisecondsSinceEpoch,
      );
      expect(items.single.genres, contains('LGBTQ+ / Y'));
      expect(items.single.genres, contains('วาย'));
    });

    test('search cards: fields from both sections, no stamps', () {
      final originals = parseWebtoonSearchCards(searchOriginals);
      expect(originals.length, 3);
      expect(originals.first.url, contains('/th/'));
      expect(originals.first.url, contains('title_no='));
      expect(originals.first.title, isNotEmpty);
      expect(originals.first.coverUrl, startsWith('https://'));
      expect(originals.first.type, 'manhwa');
      expect(originals.first.lastUpdatedMs, isNull);

      final canvasCards = parseWebtoonSearchCards(searchCanvas);
      expect(canvasCards.length, 3);
      expect(canvasCards.first.url, contains('/th/canvas/'));
      expect(canvasCards.first.isAdult, isTrue);
      expect(canvasCards.first.type, 'manhwa');
    });

    test('genre navs: prefixed terms + Thai names', () {
      final originals = parseWebtoonOriginalsGenres(genresOriginals);
      expect(originals.first.term, 'o:romance');
      expect(originals.first.name, 'ออริจินัล · โรแมนซ์');
      expect(originals.map((g) => g.term), contains('o:web_novel'));
      expect(originals.map((g) => g.term), contains('o:tiptoon'));
      expect(originals.length, 15);

      final canvasTabs = parseWebtoonCanvasGenres(genresCanvas);
      expect(canvasTabs.first.term, 'c:ALL');
      expect(canvasTabs.first.name, 'Canvas · ทั้งหมด');
      expect(canvasTabs.map((g) => g.term), contains('c:ROMANTIC_FANTASY'));
      expect(canvasTabs.length, 26);
    });
  });

  group('detail parsers', () {
    test('originals header: title/genre/status/summary/cover', () {
      final d = parseWebtoonDetailHeader(seriesP1, seriesUrl);
      expect(d.title, 'ปรารถนาตราบาป');
      expect(d.type, 'manhwa');
      expect(d.status, 'ongoing');
      expect(d.tags, contains('ดราม่า'));
      expect(d.description, contains('อีอันและมูยอล'));
      // The trimmed fixture keeps no og:image meta → the span.thmb img
      // fallback answers (the Canvas header test exercises og:image).
      expect(
        d.coverUrl,
        'https://webtoon-phinf.pstatic.net/20260206_46/'
        '1770360919499SgpnX_PNG/72.png',
      );
      expect(d.chapters, isEmpty); // merged by the source class
    });

    test('completed status comes from txt_ico_completed', () {
      final d = parseWebtoonDetailHeader(completedHeader, seriesUrl);
      expect(d.status, 'completed');
    });

    test('canvas header: h3 title, both genres, og description, no status',
        () {
      final d = parseWebtoonDetailHeader(
        canvasSeriesP1,
        'https://www.webtoons.com/th/canvas/x/list?title_no=1111112',
      );
      expect(d.title, '#ปฏิบัติการเลิกรักฉบับแฮมเตอร์');
      expect(d.tags, ['LGBTQ+ / Y', 'ตลก']);
      expect(d.status, isNull);
      expect(d.description, contains('ร้อยคนทัก'));
      expect(d.coverUrl, startsWith('https://swebtoon-phinf.pstatic.net/'));
    });

    test('chapter rows: site order, numbers, titles, dates', () {
      final rows = parseWebtoonChapterRows(seriesP1);
      expect(rows.length, 10);
      expect(rows.first.number, 45);
      expect(rows.first.title, 'Ep.45');
      expect(rows.first.url, contains('/ep45/viewer?title_no=9709'));
      expect(
        rows.first.uploadedAt,
        DateTime(2026, 12, 2, 20).millisecondsSinceEpoch,
      );
      expect(rows.last.number, 36);
    });

    test('page hint from serviceEpisodeNoList, page numbers from paginate', () {
      expect(parseWebtoonChapterPageHint(seriesP1), 5); // 45 episodes
      expect(parseWebtoonChapterPageNumbers(seriesP1), {2, 3, 4, 5});
      expect(parseWebtoonChapterPageHint(canvasSeriesP1), isNull);
    });

    test('locked/paid rows are dropped defensively', () {
      final withLocks = seriesP1
          .replaceFirst(
            '<li class="_episodeItem detail_list_item" id="episode_45" '
            'data-episode-no="45">',
            '<li class="_episodeItem detail_list_item" id="episode_45" '
            'data-episode-no="45"><span class="ico_lock3"></span>',
          )
          .replaceFirst(
            '<li class="_episodeItem detail_list_item" id="episode_44" '
            'data-episode-no="44">',
            '<li class="_episodeItem detail_list_item" id="episode_44" '
            'data-episode-no="44"><span class="ico_money"></span>',
          );
      final rows = parseWebtoonChapterRows(withLocks);
      expect(rows.length, 8);
      expect(rows.any((c) => c.number == 45 || c.number == 44), isFalse);
    });

    test('viewer pages use data-url, never the placeholder src', () {
      final urls = parseWebtoonPageImages(viewer);
      expect(urls.length, 5);
      expect(
        urls.first,
        'https://webtoon-phinf.pstatic.net/20261123_119/'
        '1795409856667JHXJW_JPEG/17954098566365205_0001.jpg?type=q90',
      );
      expect(urls[1], endsWith('_0002.jpg?type=q90'));
      expect(urls.any((u) => u.contains('bg_transparency')), isFalse);
      expect(urls.every((u) => u.startsWith('https://')), isTrue);
    });
  });

  group('WebtoonSource', () {
    test('identity + image referer (the page CDN 403s without it)', () {
      final src = WebtoonSource(_Fake().http);
      expect(src.id, 'webtoon');
      expect(src.name, 'WEBTOON');
      expect(src.baseUrl, 'https://www.webtoons.com');
      expect(src.referer, 'https://www.webtoons.com/');
      expect(src.imageReferer, 'https://www.webtoons.com/');
      expect(src.supportsNovels, isFalse);
      expect(src.pageUrlsExpire, isFalse);
    });

    test('latest: weekday comes from the injected clock (Wed + Thu)', () async {
      final fake = _Fake()
        ..route('/th/originals/wednesday?sortOrder=UPDATE', schedule)
        ..route('/th/originals/thursday?sortOrder=UPDATE', schedule)
        ..route('/th/originals/monday?sortOrder=UPDATE', schedule)
        ..route('/th/canvas/list?genreTab=ALL&sortOrder=UPDATE&page=1', canvas)
        ..route('/th/canvas/list?genreTab=ALL&sortOrder=UPDATE&page=3', canvas);
      final src =
          WebtoonSource(fake.http, now: () => DateTime(2026, 12, 2, 10));

      final wed = await src.latest();
      expect(fake.requests, hasLength(2));
      expect(
        _single(fake.requests, '/th/originals/').toString(),
        'https://www.webtoons.com/th/originals/wednesday?sortOrder=UPDATE',
      );
      expect(
        _single(fake.requests, '/th/canvas/list').toString(),
        'https://www.webtoons.com/th/canvas/list'
        '?genreTab=ALL&sortOrder=UPDATE&page=1',
      );
      // 4 Originals cards then 3 Canvas cards.
      expect(wed.length, 7);
      expect(wed.first.title, 'ปรารถนาตราบาป');
      expect(wed[4].url, contains('/th/canvas/'));
      expect(wed[4].lastUpdatedMs, isNull);
      expect(wed[5].lastUpdatedMs,
          DateTime(2026, 12, 2).millisecondsSinceEpoch - 60000);

      final thu = WebtoonSource(fake.http, now: () => DateTime(2026, 12, 3));
      await thu.latest();
      expect(
        _single(fake.requests.sublist(2), '/th/originals/').toString(),
        'https://www.webtoons.com/th/originals/thursday?sortOrder=UPDATE',
      );

      // page 3 = two days before Wednesday = Monday, canvas page 3.
      final p3 = WebtoonSource(fake.http, now: () => DateTime(2026, 12, 2));
      final items = await p3.latest(page: 3);
      expect(
        _single(fake.requests.sublist(4), '/th/originals/').toString(),
        'https://www.webtoons.com/th/originals/monday?sortOrder=UPDATE',
      );
      expect(
        _single(fake.requests.sublist(4), '/th/canvas/list').toString(),
        'https://www.webtoons.com/th/canvas/list'
        '?genreTab=ALL&sortOrder=UPDATE&page=3',
      );
      // The Originals day stamp follows the page's day.
      expect(items.first.lastUpdatedMs,
          DateTime(2026, 11, 30).millisecondsSinceEpoch);
    });

    test('latest: popular switches both requests to MANA', () async {
      final fake = _Fake()
        ..route('/th/originals/thursday?sortOrder=MANA', schedule)
        ..route('/th/canvas/list?genreTab=ALL&sortOrder=MANA&page=1', canvas);
      final src = WebtoonSource(fake.http, now: () => DateTime(2026, 12, 3));
      final items = await src.latest(popular: true);
      expect(
        _single(fake.requests, '/th/originals/').toString(),
        'https://www.webtoons.com/th/originals/thursday?sortOrder=MANA',
      );
      expect(
        _single(fake.requests, '/th/canvas/list').toString(),
        'https://www.webtoons.com/th/canvas/list'
        '?genreTab=ALL&sortOrder=MANA&page=1',
      );
      expect(items.length, 7);
    });

    test('latest: page 8 has no Originals day (canvas only)', () async {
      final fake = _Fake()
        ..route('/th/canvas/list?genreTab=ALL&sortOrder=UPDATE&page=8', canvas);
      final src = WebtoonSource(fake.http, now: () => DateTime(2026, 12, 3));
      final items = await src.latest(page: 8);
      expect(fake.requests, hasLength(1));
      expect(fake.requests.single.toString(),
          'https://www.webtoons.com/th/canvas/list?genreTab=ALL&sortOrder=UPDATE&page=8');
      expect(items.length, 3);
      // Badge stamp uses the global page offset: 7*20 + 1.
      expect(items[1].lastUpdatedMs,
          DateTime(2026, 12, 3).millisecondsSinceEpoch - 141 * 60000);
    });

    test('search: both sections, same page, keyword preserved', () async {
      final fake = _Fake()
        ..route('/th/search/originals?keyword=%E0%B8%A3%E0%B8%B1%E0%B8%81&page=1',
            searchOriginals)
        ..route('/th/search/canvas?keyword=%E0%B8%A3%E0%B8%B1%E0%B8%81&page=1',
            searchCanvas);
      final src = WebtoonSource(fake.http, now: () => DateTime(2026, 12, 3));
      final items = await src.search('รัก');
      expect(fake.requests, hasLength(2));
      expect(
        fake.requests.where((u) => u.path == '/th/search/originals').single
            .queryParameters,
        {'keyword': 'รัก', 'page': '1'},
      );
      expect(
        fake.requests.where((u) => u.path == '/th/search/canvas').single
            .queryParameters,
        {'keyword': 'รัก', 'page': '1'},
      );
      expect(items.length, 6); // 3 Originals + 3 Canvas
      expect(items.first.url, contains('title_no='));
      expect(items.last.url, contains('/th/canvas/'));
    });

    test('genres: two nav sources, prefixed terms', () async {
      final fake = _Fake()
        ..route('/th/genres', genresOriginals)
        ..route('/th/canvas/list?genreTab=ALL&sortOrder=UPDATE', genresCanvas);
      final src = WebtoonSource(fake.http);
      final genres = await src.genres();
      expect(fake.requests, hasLength(2));
      expect(fake.requests.map((u) => u.path).toSet(),
          {'/th/genres', '/th/canvas/list'});
      expect(genres.first.term, 'o:romance');
      expect(genres.map((g) => g.term), contains('c:ALL'));
      expect(genres.length, 41); // 15 Originals + 26 Canvas tabs
      expect(
        genres.every((g) => g.term.startsWith('o:') || g.term.startsWith('c:')),
        isTrue,
      );
    });

    test('browseGenre: canvas pages keep the tab + page, badge offset',
        () async {
      final fake = _Fake()
        ..route('/th/canvas/list?genreTab=ROMANCE&sortOrder=UPDATE&page=2',
            canvas);
      final src = WebtoonSource(fake.http, now: () => DateTime(2026, 12, 3));
      final items = await src.browseGenre('c:ROMANCE', page: 2);
      expect(fake.requests.single.toString(),
          'https://www.webtoons.com/th/canvas/list?genreTab=ROMANCE&sortOrder=UPDATE&page=2');
      expect(items[1].lastUpdatedMs,
          DateTime(2026, 12, 3).millisecondsSinceEpoch - 21 * 60000);
    });

    test('browseGenre: originals single page, no day stamp, page>1 empty',
        () async {
      final fake = _Fake()
        ..route('/th/genres/horror?sortOrder=UPDATE', schedule);
      final src = WebtoonSource(fake.http, now: () => DateTime(2026, 12, 3));
      final items = await src.browseGenre('o:horror');
      expect(fake.requests.single.toString(),
          'https://www.webtoons.com/th/genres/horror?sortOrder=UPDATE');
      expect(items.every((s) => s.lastUpdatedMs == null), isTrue);
      final empty = await src.browseGenre('o:horror', page: 2);
      expect(empty, isEmpty);
      expect(fake.requests, hasLength(1)); // no request for the empty page
    });

    test('detail: every Originals page fetched once, ascending chapters',
        () async {
      final fake = _Fake()..route(seriesUrl, seriesP1);
      for (var p = 2; p <= 5; p++) {
        fake.route(pageUrl(seriesUrl, p), fixture('series_originals_p$p.html'));
      }
      final src = WebtoonSource(fake.http, now: () => DateTime(2026, 12, 3));
      final d = await src.detail(seriesUrl);

      expect(d.title, 'ปรารถนาตราบาป');
      expect(d.status, 'ongoing');
      expect(d.type, 'manhwa');
      expect(d.tags, contains('ดราม่า'));
      expect(d.chapters, hasLength(45));
      expect(d.chapters.first.number, 1);
      expect(d.chapters.last.number, 45);
      for (var i = 1; i < d.chapters.length; i++) {
        expect(d.chapters[i].number, greaterThan(d.chapters[i - 1].number));
      }
      expect(fake.requests, hasLength(5));
      expect(
        fake.requests
            .map((u) => u.queryParameters['page'] ?? '1')
            .toSet(),
        {'1', '2', '3', '4', '5'},
      );
    });

    test('detail: canvas walk finds page 2 and dedupes the overlapping row',
        () async {
      const base =
          'https://www.webtoons.com/th/canvas/x/list?title_no=1111112';
      final fake = _Fake()
        ..route(base, canvasSeriesP1)
        ..route(pageUrl(base, 2), canvasSeriesP2);
      final src = WebtoonSource(fake.http, now: () => DateTime(2026, 12, 3));
      final d = await src.detail(base);

      expect(d.title, '#ปฏิบัติการเลิกรักฉบับแฮมเตอร์');
      expect(d.tags, ['LGBTQ+ / Y', 'ตลก']);
      expect(d.status, isNull);
      expect(d.description, isNotNull);
      // ep7 repeats on both pages (same viewer URL) → one row kept; ep12
      // has no episode row on the site at all.
      expect(d.chapters, hasLength(15));
      expect(
        d.chapters.map((c) => c.number).toList(),
        [2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 13, 14, 15, 16, 17],
      );
      expect(fake.requests, hasLength(2));
      expect(fake.requests.every((u) => u.path == '/th/canvas/x/list'), isTrue);
    });

    test('pages: ordered absolute data-url list, referer on every request',
        () async {
      const viewerUrl =
          'https://www.webtoons.com/th/fantasy/omniscient-reader/'
          '313-ep51/viewer?title_no=2106&episode_no=315';
      final fake = _Fake()..route(viewerUrl, viewer);
      final src = WebtoonSource(fake.http);
      final pages = await src.pages(viewerUrl);
      expect(pages.imageUrls, hasLength(5));
      expect(pages.imageUrls.first, contains('17954098566365205_0001.jpg'));
      expect(pages.imageUrls.last, endsWith('_0005.jpg?type=q90'));
      expect(fake.referers.every((r) => r == 'https://www.webtoons.com/'),
          isTrue);
    });
  });
}

/// The one recorded request whose URL contains [needle].
Uri _single(List<Uri> uris, String needle) =>
    uris.where((u) => u.toString().contains(needle)).single;

/// Routing fake for [SafeHttp]'s injectable fetcher (no loopback server —
/// PLAN/04 forbids it). Keys are the exact request URLs; the site always
/// answers 200 with the fixture body, and every request + Referer header
/// is recorded for URL/header assertions.
class _Fake {
  final Map<String, String> _routes = {};
  final requests = <Uri>[];
  final referers = <String?>[];

  _Fake route(String url, String body) {
    _routes[url.startsWith('http') ? url : 'https://www.webtoons.com$url'] =
        body;
    return this;
  }

  late final SafeHttp http = SafeHttp(
    rateLimiter: RateLimiter(seed: 1),
    fetcher: (uri, options) async {
      requests.add(uri);
      referers.add(options.headers?['Referer'] as String?);
      final body = _routes[uri.toString()];
      if (body == null) {
        return Response<List<int>>(
          requestOptions: RequestOptions(path: uri.toString()),
          statusCode: 404,
          data: Uint8List(0),
        );
      }
      return Response<List<int>>(
        requestOptions: RequestOptions(path: uri.toString()),
        statusCode: 200,
        data: Uint8List.fromList(utf8.encode(body)),
      );
    },
    delay: (_) async {},
  );
}
