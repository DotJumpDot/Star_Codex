import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:star_codex/core/net/rate_limiter.dart';
import 'package:star_codex/core/net/safe_http.dart';
import 'package:star_codex/data/sources/chaply/chaply_font.dart';
import 'package:star_codex/data/sources/chaply/chaply_parse.dart';
import 'package:star_codex/data/sources/chaply/chaply_source.dart';

/// Chaply adapter against fixtures trimmed from live captures
/// (api.chaply.net / www.chaply.net, probed 2026-12-03). Everything runs
/// offline through the injectable SafeHttp fetcher; the recorded
/// (uri, body) calls are asserted to pin the wire format.
String fixture(String name) =>
    File('test/fixtures/chaply/$name').readAsStringSync();

class FakeApi {
  final handlers = <bool Function(Uri, Object?)>[];
  final responses = <List<int>>[];
  final calls = <(Uri, Object?)>[];

  void on(bool Function(Uri, Object?) match, String body) {
    handlers.add(match);
    responses.add(utf8.encode(body));
  }

  List<(Uri, Object?)> get posts =>
      [for (final call in calls) if (call.$2 != null) call];

  SafeHttp http() => SafeHttp(
        rateLimiter: RateLimiter(seed: 1),
        delay: (_) async {},
        fetcher: (uri, options) async {
          final body = options.extra?['safe_http_body'];
          calls.add((uri, body));
          for (var i = 0; i < handlers.length; i++) {
            if (handlers[i](uri, body)) {
              return Response<List<int>>(
                requestOptions:
                    RequestOptions(path: uri.toString(), data: body),
                statusCode: 200,
                data: responses[i],
              );
            }
          }
          return Response<List<int>>(
            requestOptions: RequestOptions(path: uri.toString()),
            statusCode: 404,
            data: utf8.encode('{"success":false,"message":"Not Found"}'),
          );
        },
      );
}

const _comicContentId = 'cml3o2t5l111o6kqyewuptc89';
const _novelContentId = 'cmx66vf7c1gvht5umuia12t0k';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late FakeApi api;
  late ChaplySource source;

  void wire() {
    api = FakeApi();
    api.on(
      (u, b) =>
          u.path == '/api/search' &&
          b is Map &&
          b['title'] == null &&
          b['pageIndex'] == 0,
      fixture('feed.json'),
    );
    api.on(
      (u, b) =>
          u.path == '/api/search' &&
          b is Map &&
          b['title'] == null &&
          b['pageIndex'] == 1,
      fixture('feed_page2.json'),
    );
    api.on(
      (u, b) => u.path == '/api/search' && b is Map && b['title'] == 'dragon',
      fixture('search.json'),
    );
    api.on((u, _) => u.path == '/api/contents/thedemongod',
        fixture('detail_comic.json'));
    api.on(
      (u, _) => u.path ==
          '/api/contents/the-grand-duke-of-the-norths-crazy-son-in-law',
      fixture('detail_novel.json'),
    );
    for (var page = 0; page <= 2; page++) {
      final p = page;
      api.on(
        (u, b) =>
            u.path == '/api/episodes/list/$_comicContentId' &&
            b is Map &&
            b['pageIndex'] == p,
        fixture('episodes_p$p.json'),
      );
    }
    api.on((u, b) => u.path == '/api/episodes/list/$_novelContentId',
        fixture('episodes_novel.json'));
    api.on((u, _) => u.path == '/api/categories', fixture('categories.json'));
    api.on((u, _) => u.path == '/api/categories/fantasy/contents',
        fixture('genre_fantasy.json'));
    api.on((u, _) => u.path.startsWith('/comics/'),
        fixture('reader_comic.html'));
    api.on((u, _) => u.path.startsWith('/novels/'),
        fixture('reader_novel.html'));
    source = ChaplySource(api.http());
  }

  setUp(wire);

  group('feed', () {
    test('POST /api/search: no type, latest_episode, pageIndex = page-1',
        () async {
      final items = await source.latest();
      expect(api.posts, hasLength(1));
      final (uri, body) = api.posts.single;
      expect(uri.path, '/api/search');
      final map = body as Map;
      expect(map.containsKey('type'), isFalse); // mixed comics + novels
      expect(map['sortBy'], 'latest_episode');
      expect(map['pageIndex'], 0);
      expect(map['pageSize'], 20);

      expect(items, hasLength(3));
      final novel = items.firstWhere((s) => s.type == 'novel');
      expect(novel.url,
          'https://www.chaply.net/novels/the-grand-duke-of-the-norths-crazy-son-in-law');
      expect(novel.chapterCountHint, 20);
      // Unix-SECOND lastEpisodeAt → epoch ms.
      expect(novel.lastUpdatedMs, 1796304774000);
      expect(novel.genres, ['action', 'fantasy']); // slug cards
      expect(novel.isAdult, isFalse);

      final comic =
          items.firstWhere((s) => s.url.endsWith('/60-frames-my-own-time'));
      expect(comic.type, 'manhwa');
      expect(comic.url, 'https://www.chaply.net/comics/60-frames-my-own-time');
      expect(comic.lastUpdatedMs, 1796306143000);
      expect(comic.coverUrl, startsWith('https://img'));
    });

    test('paging: page 2 asks pageIndex 1', () async {
      await source.latest(page: 2);
      expect((api.posts.single.$2 as Map)['pageIndex'], 1);
    });

    test('ADULTPLUS card → isAdult, manhwa', () {
      final raw =
          jsonDecode(fixture('feed_adult.json'))['data']['items'][0] as Map;
      final series = chaplySeriesFromJson(raw);
      expect(series, isNotNull);
      expect(series!.isAdult, isTrue);
      expect(series.type, 'manhwa');
    });

    test('BL marker also contributes Boys Love for the yaoi filter', () {
      expect(chaplyGenresFrom(['bl-gl', 'action']),
          containsAll(['bl-gl', 'action', 'Boys Love']));
      expect(chaplyGenresFrom(['fantasy']), isNot(contains('Boys Love')));
    });
  });

  test('search: title + relevance, no type', () async {
    final results = await source.search('dragon');
    final (uri, body) = api.posts.single;
    expect(uri.path, '/api/search');
    final map = body as Map;
    expect(map['title'], 'dragon');
    expect(map.containsKey('type'), isFalse);
    expect(map['sortBy'], 'relevance');
    expect(map['pageIndex'], 0);
    expect(results, hasLength(3));
    expect(results.first.url, startsWith('https://www.chaply.net/comics/'));
  });

  test('genres: /api/categories → 32 slug terms', () async {
    final genres = await source.genres();
    expect(genres, hasLength(32));
    final fantasy = genres.firstWhere((g) => g.term == 'fantasy');
    expect(fantasy.name, 'แฟนตาซี');
    expect(genres.first.term, 'romance');
    expect(genres.first.name, 'โรแมนซ์');
  });

  test('browseGenre: /api/categories/<slug>/contents, 1-based page', () async {
    final items = await source.browseGenre('fantasy', page: 2);
    final call = api.calls.single;
    expect(call.$1.path, '/api/categories/fantasy/contents');
    expect(call.$1.queryParameters['page'], '2');
    expect(call.$1.queryParameters['pageSize'], '20');
    expect(items, hasLength(3));
    expect(items.first.type, 'manhwa');
    // Category browse stamps are Unix seconds too.
    expect(items.first.lastUpdatedMs, 1796039477000);
  });

  test('detail comic: fields + FREE chapters only, ascending', () async {
    final detail = await source.detail('https://www.chaply.net/comics/thedemongod');
    expect(detail.title, 'เทพมาร');
    expect(detail.type, 'manhwa');
    expect(detail.status, 'ongoing');
    expect(detail.coverUrl, startsWith('https://img1.chaply.net/media/'));
    expect(detail.tags, ['แอกชัน', 'กำลังภายใน']);
    expect(detail.description, isNot(contains('<p>')));

    // All three episode pages were read; page 0 has 20/20 free, page 1
    // 17/20, page 2 0/15 locked → 37 kept, 18 dropped.
    final episodeCalls = [
      for (final (uri, body) in api.calls)
        if (uri.path.startsWith('/api/episodes/list/')) (body as Map)['pageIndex'],
    ];
    expect(episodeCalls, [0, 1, 2]);
    expect(detail.chapters, hasLength(37));
    expect(detail.chapters.first.number, 1);
    expect(detail.chapters.last.number, 37);
    for (var i = 1; i < detail.chapters.length; i++) {
      expect(detail.chapters[i].number,
          greaterThanOrEqualTo(detail.chapters[i - 1].number));
    }
    expect(detail.chapters.first.url,
        'https://www.chaply.net/comics/thedemongod/cmmdl00n009w86ksb77yylpjt');
    expect(detail.chapters.first.uploadedAt,
        DateTime.parse('2026-03-05T14:49:14.556Z').millisecondsSinceEpoch);
  });

  test('detail novel: 20 free chapters with /novels/ URLs', () async {
    final detail = await source.detail(
        'https://www.chaply.net/novels/the-grand-duke-of-the-norths-crazy-son-in-law');
    expect(detail.type, 'novel');
    expect(detail.tags, containsAll(['แอกชัน', 'แฟนตาซี']));
    expect(detail.chapters, hasLength(20));
    expect(detail.chapters.first.number, 1);
    expect(detail.chapters.last.number, 20);
    expect(
        detail.chapters.first.url,
        'https://www.chaply.net/novels/the-grand-duke-of-the-norths-crazy-son-in-law/'
        'cmx6745t71fzvt5uirzqywmju');
  });

  test('ADULTPLUS detail → 18+ tag for the browse filter', () {
    final data = jsonDecode(fixture('detail_adult.json'))['data'];
    final info = chaplyDetailFromJson(data);
    expect(info, isNotNull);
    expect(info!.tags, containsAll(['Adult', 'Ecchi', '18+']));
    expect(info.type, 'manhwa');
  });

  test('pages comic: ordered absolute img*.chaply.net URLs', () async {
    final pages = await source.pages(
        'https://www.chaply.net/comics/overlord-of-sichuan/cmmdl00n009w86ksb77yylpjt');
    expect(pages.imageUrls, hasLength(5));
    expect(pages.imageUrls.first,
        'https://img2.chaply.net/media/2026/03/05/45459da8-388b-44e9-a563-e6693a38db6a.jpg');
    expect(pages.imageUrls[1],
        'https://img2.chaply.net/media/2026/03/05/69d01c01-ca4d-4857-b53e-efd7f196466a.jpg');
    for (final u in pages.imageUrls) {
      expect(u, startsWith('https://img'));
      expect(u, contains('.chaply.net/media/'));
    }
  });

  test('pages novel: empty list, no reader fetch', () async {
    final pages = await source.pages(
        'https://www.chaply.net/novels/the-grand-duke-of-the-norths-crazy-son-in-law/cmx6745t71fzvt5uirzqywmju');
    expect(pages.imageUrls, isEmpty);
    expect(api.calls, isEmpty);
  });

  test('novelText: tiptap paragraphs decoded from the PUA cipher', () async {
    final text = await source.novelText(
        'https://www.chaply.net/novels/the-grand-duke-of-the-norths-crazy-son-in-law/cmx6745t71fzvt5uirzqywmju');
    expect(text, isNotNull);
    expect(text!, startsWith('บทที่ 1 ลูกเขยแต่งเข้าบ้าน'));
    expect(text, contains('ฉันเรียนจบจากสถาบันด้วยคะแนนอันดับต้นๆ'));
    expect(text.contains('\n\n'), isTrue);
    expect(text.contains('<p>'), isFalse);
    // No cipher left over.
    expect(text.runes.where((r) => r >= 0xE000 && r <= 0xF8FF), isEmpty);
  });

  test('PUA table covers every codepoint of the sample chapter', () {
    final body = fixture('reader_novel.html');
    final used = <int>{
      for (final rune in body.runes)
        if (rune >= 0xE000 && rune <= 0xF8FF) rune,
    };
    expect(used, hasLength(40));
    final unmapped = used.where((r) => !chaplyPuaMap.containsKey(r)).toList();
    expect(unmapped, isEmpty,
        reason: 'unmapped: ${unmapped.map((r) => r.toRadixString(16))}');
  });

  test('decode leaves an unmapped PUA codepoint untouched', () {
    expect(chaplyDecode('A\uE0FFB'), 'A\uE0FFB');
    expect(chaplyDecode('\uE013\uE010\uE010\u0E35\u0E48 10'),
        'บทที่ 10'); // spec §9 sample: E013 E010 E010 + ี ่
  });

  test('timestamps: Unix seconds, ISO strings and ms all normalize', () {
    expect(chaplyTimestampMs(1796304774), 1796304774000);
    expect(chaplyTimestampMs(1796304774000), 1796304774000);
    expect(chaplyTimestampMs('2026-12-02T14:02:55.723Z'),
        DateTime.parse('2026-12-02T14:02:55.723Z').millisecondsSinceEpoch);
    expect(chaplyTimestampMs(null), isNull);
  });
}
