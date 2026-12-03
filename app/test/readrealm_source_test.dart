import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:star_codex/core/net/rate_limiter.dart';
import 'package:star_codex/core/net/safe_http.dart';
import 'package:star_codex/data/sources/readrealm/readrealm_parse.dart';
import 'package:star_codex/data/sources/readrealm/readrealm_source.dart';

/// ReadRealm adapter against fixtures trimmed from live captures
/// (api.readrealm.co / readrealm.co, probed 2026-12-03). Everything runs
/// offline through the injectable SafeHttp fetcher; the recorded
/// (uri, body) calls are asserted to pin the wire format.
String fixture(String name) =>
    File('test/fixtures/readrealm/$name').readAsStringSync();

class FakeApi {
  final handlers = <bool Function(Uri, Object?)>[];
  final responses = <List<int>>[];
  final calls = <(Uri, Object?)>[];

  void on(bool Function(Uri, Object?) match, String body) {
    handlers.add(match);
    responses.add(utf8.encode(body));
  }

  List<Uri> get urls => [for (final (uri, _) in calls) uri];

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
            data: utf8.encode('{"statusCode":404,"message":"Not Found"}'),
          );
        },
      );
}

const _comicId = '3E8jmDbO0KpexZwR5qpa';
const _novelId = 'kAQapdyO69XZzXZNwE6o';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late FakeApi api;
  late ReadrealmSource source;

  void wire() {
    api = FakeApi();
    api.on(
      (u, _) =>
          u.path.endsWith('/getSearchBook') &&
          u.queryParameters['searchType'] == 'comic' &&
          u.queryParameters['searchSort'] == 'update' &&
          u.queryParameters['searchText'] == '' &&
          u.queryParameters['searchCategory'] == '' &&
          u.queryParameters['page'] == '1',
      fixture('search_comic.json'),
    );
    api.on(
      (u, _) =>
          u.path.endsWith('/getSearchBook') &&
          u.queryParameters['searchType'] == 'novel' &&
          u.queryParameters['searchSort'] == 'update' &&
          u.queryParameters['searchText'] == '' &&
          u.queryParameters['searchCategory'] == '' &&
          u.queryParameters['page'] == '1',
      fixture('search_novel.json'),
    );
    api.on(
      (u, _) =>
          u.path.endsWith('/getSearchBook') &&
          u.queryParameters['searchSort'] == 'popular' &&
          u.queryParameters['searchType'] == 'comic',
      fixture('search_comic.json'),
    );
    api.on(
      (u, _) =>
          u.path.endsWith('/getSearchBook') &&
          u.queryParameters['searchSort'] == 'popular' &&
          u.queryParameters['searchType'] == 'novel',
      fixture('search_novel.json'),
    );
    api.on(
      (u, _) =>
          u.path.endsWith('/getSearchBook') &&
          u.queryParameters['searchText'] == 'การ' &&
          u.queryParameters['searchType'] == 'comic',
      fixture('search_text.json'),
    );
    api.on(
      (u, _) =>
          u.path.endsWith('/getSearchBook') &&
          u.queryParameters['searchText'] == 'การ' &&
          u.queryParameters['searchType'] == 'novel',
      '[]',
    );
    api.on(
      (u, _) =>
          u.path.endsWith('/getSearchBook') &&
          u.queryParameters['searchCategory'] == '3' &&
          u.queryParameters['searchType'] == 'comic',
      fixture('genre_comic.json'),
    );
    api.on(
      (u, _) =>
          u.path.endsWith('/getSearchBook') &&
          u.queryParameters['searchCategory'] == '3' &&
          u.queryParameters['searchType'] == 'novel',
      '[]',
    );
    api.on((u, _) => u.path.endsWith('/getComicsUpdate'),
        fixture('comics_update.json'));
    api.on((u, _) => u.path.endsWith('/getNovelsUpdate'),
        fixture('novels_update.json'));
    api.on(
      (u, _) =>
          u.path.endsWith('/getBookHomePage') &&
          u.queryParameters['book_type'] == 'comic',
      fixture('detail_comic.json'),
    );
    api.on(
      (u, _) =>
          u.path.endsWith('/getBookHomePage') &&
          u.queryParameters['book_type'] == 'novel' &&
          u.queryParameters['book_id'] == _novelId,
      fixture('detail_novel.json'),
    );
    api.on(
      (u, _) =>
          u.path.endsWith('/getBookHomePage') &&
          u.queryParameters['book_id'] == 'EpMXA9DOaA7VOVdkZoKe',
      fixture('detail_novel_nc.json'),
    );
    api.on(
      (u, _) =>
          u.path.endsWith('/getListChaptersSectionPage') &&
          u.queryParameters['book_id'] == 'EpMXA9DOaA7VOVdkZoKe',
      '{"isLastRead":null,"data":[]}',
    );
    api.on(
      (u, _) =>
          u.path.endsWith('/getListChaptersSectionPage') &&
          u.queryParameters['book_id'] == _comicId &&
          u.queryParameters['start_index'] == '1',
      fixture('chapters_all_free.json'),
    );
    api.on(
      (u, _) =>
          u.path.endsWith('/getListChaptersSectionPage') &&
          u.queryParameters['book_id'] == _novelId &&
          u.queryParameters['start_index'] == '1',
      fixture('chapters_novel_p1.json'),
    );
    api.on(
      (u, _) =>
          u.path.endsWith('/getListChaptersSectionPage') &&
          u.queryParameters['book_id'] == _novelId &&
          u.queryParameters['start_index'] == '51',
      fixture('chapters_novel_p2.json'),
    );
    api.on((u, _) => u.path.startsWith('/comic/chapter/'),
        fixture('reader_comic.html'));
    api.on((u, _) => u.path.startsWith('/novel/chapter/'),
        fixture('reader_novel.html'));
    source = ReadrealmSource(api.http());
  }

  setUp(wire);

  group('README: listing cards', () {
    test('comic vs novel type, cover, genres, chapter hint', () async {
      final items = await source.latest();
      final comic = items.firstWhere((s) => s.url.endsWith('/comic/Xm5MEjRdOnw7Vg6Ay8ZW'));
      // The site calls this comic a manhua (`book_comic_type`) — the finer
      // type wins over the manhwa fallback.
      expect(comic.type, 'manhua');
      expect(comic.coverUrl,
          startsWith('https://image.readrealm.co/comics-cover/'));
      expect(comic.chapterCountHint, 102);
      expect(comic.genres, ['ฮาเร็ม', 'อดีต,อนาคต']); // categories 17 + 8
      expect(comic.isAdult, isFalse);
      final novel = items.firstWhere(
          (s) => s.url.endsWith('/novel/A8VKrvDQnjdezqGj5xk4'));
      expect(novel.type, 'novel');
      expect(novel.coverUrl,
          startsWith('https://image.readrealm.co/novels-cover/'));
      expect(novel.genres, ['กำลังภายใน', 'ระบบ']);
    });

    test('NC rating becomes isAdult (real NC card fixture)', () {
      final card =
          readrealmCardFromJson(jsonDecode(fixture('search_novel_nc.json'))[0]);
      expect(card, isNotNull);
      expect(card!.series.isAdult, isTrue);
      expect(card.series.type, 'novel');
      expect(card.series.genres, isNotEmpty);
    });

    test('series URL is the canonical /comic|/novel page (not the API)', () {
      final card =
          readrealmCardFromJson(jsonDecode(fixture('search_comic.json'))[0]);
      expect(card!.series.url, 'https://readrealm.co/comic/Xm5MEjRdOnw7Vg6Ay8ZW');
    });
  });

  group('latest', () {
    test('requests both types + update windows, merges by ISO stamp desc',
        () async {
      final items = await source.latest();
      expect(api.calls, hasLength(4));
      final search = api.urls.where((u) => u.path.endsWith('/getSearchBook'));
      expect(search, hasLength(2));
      for (final u in search) {
        // `page` is mandatory on this API (missing → 500).
        expect(u.queryParameters['page'], '1');
        expect(u.queryParameters['searchSort'], 'update');
        expect(u.queryParameters['searchType'], isIn(['comic', 'novel']));
      }
      expect(
          api.urls.where((u) => u.path.endsWith('/getComicsUpdate')), hasLength(1));
      expect(
          api.urls.where((u) => u.path.endsWith('/getNovelsUpdate')), hasLength(1));

      // Stamps come from the update windows (search cards carry none).
      final first = items.first;
      expect(first.lastUpdatedMs,
          DateTime.parse('2026-12-03T14:27:25.719Z').millisecondsSinceEpoch);
      // Every stamped pair is in non-increasing order; a stamped card
      // always precedes a card without a stamp.
      var seenUnstamped = false;
      int? previous;
      for (final s in items) {
        if (s.lastUpdatedMs == null) {
          seenUnstamped = true;
          continue;
        }
        expect(seenUnstamped, isFalse, reason: 'stamped after unstamped');
        if (previous != null) {
          expect(s.lastUpdatedMs, lessThanOrEqualTo(previous));
        }
        previous = s.lastUpdatedMs;
      }
      // 6 cards, no duplicates.
      expect(items, hasLength(6));
      expect(items.map((s) => s.url).toSet(), hasLength(6));
      // The stale comic (Oct 30) sorts below the Dec 3 updates.
      expect(items.last.url, endsWith('/comic/Xm5MEjRdOnw7Vg6Ay8ZW'));
    });

    test('popular: searchSort=popular, no update windows, views desc merge',
        () async {
      final items = await source.latest(popular: true);
      expect(api.calls, hasLength(2));
      for (final u in api.urls) {
        expect(u.queryParameters['searchSort'], 'popular');
      }
      // 86972 (comic) > 27903 > 22750 > 9634 (novel) > 1251 > 59.
      expect(items.first.url, endsWith('/comic/Xm5MEjRdOnw7Vg6Ay8ZW'));
      expect(items.last.url, endsWith('/novel/xaovw2EO4ZNQ3LbpBm7g'));
    });
  });

  test('search: searchText + both types', () async {
    final results = await source.search('การ');
    expect(api.calls, hasLength(2));
    for (final u in api.urls) {
      expect(u.path.endsWith('/getSearchBook'), isTrue);
      expect(u.queryParameters['searchText'], 'การ');
      expect(u.queryParameters['page'], '1');
    }
    expect(results.map((s) => s.url).toSet(),
        contains('https://readrealm.co/comic/pRbKaMELO7n0xglzP41q'));
    expect(results.map((s) => s.url).toSet(), hasLength(results.length));
  });

  test('genres: the 22-name array, term = index, yaoi at 15', () async {
    final genres = await source.genres();
    expect(genres, hasLength(22));
    expect(genres[15].term, '15');
    expect(genres[15].name, 'วาย (Yaoi)');
    expect(genres[21].name, 'ระบบ');
  });

  test('browseGenre: searchCategory=<index> + both types', () async {
    final results = await source.browseGenre('3');
    final search = api.urls.where((u) => u.path.endsWith('/getSearchBook'));
    expect(search, hasLength(2));
    for (final u in search) {
      expect(u.queryParameters['searchCategory'], '3');
      expect(u.queryParameters['searchType'], isIn(['comic', 'novel']));
    }
    expect(results.first.url,
        'https://readrealm.co/comic/MvyBR09xzMMqYbd1NrqE');
  });

  test('detail comic: fields + all-free chapter list ascending', () async {
    final detail = await source.detail('https://readrealm.co/comic/$_comicId');
    expect(detail.title, 'หลังจากเข้าสู่ระบบได้ 30 วัน ฉันสามารถทำลายดวงดาวได้');
    expect(detail.type, 'manhwa');
    expect(detail.status, 'ongoing');
    expect(detail.description, contains('พนักงานบริษัท'));
    expect(detail.description, isNot(contains('<p>')));
    expect(detail.tags, ['ระบบ', 'แอคชั่น']);
    expect(detail.coverUrl,
        startsWith('https://image.readrealm.co/comics-cover/'));
    expect(detail.chapters, hasLength(20));
    expect(detail.chapters.first.number, 1);
    expect(detail.chapters.last.number, 20);
    expect(detail.chapters.first.url,
        'https://readrealm.co/comic/chapter/6d7mRYPMYX1L0w1yxe5Z');
    expect(detail.chapters.first.uploadedAt, isNotNull); // "1 ปีที่แล้ว"
  });

  test('detail novel: pages start_index 1 → 51, keeps FREE rows only',
      () async {
    final detail = await source.detail('https://readrealm.co/novel/$_novelId');
    expect(detail.type, 'novel');
    final chapterCalls = [
      for (final u in api.urls)
        if (u.path.endsWith('/getListChaptersSectionPage')) u,
    ];
    expect(chapterCalls.map((u) => u.queryParameters['start_index']),
        ['1', '51']);
    for (final u in chapterCalls) {
      expect(u.queryParameters['sort'], 'asc');
      expect(u.queryParameters['book_type'], 'novel');
    }
    // Page 1: 50/50 free. Page 2 (trimmed capture): 5 of 20 free.
    // 50 priced rows are dropped, none requested as pages.
    expect(detail.chapters, hasLength(55));
    expect(detail.chapters.first.number, 1);
    expect(detail.chapters.last.number, 70);
    for (var i = 1; i < detail.chapters.length; i++) {
      expect(detail.chapters[i].number,
          greaterThanOrEqualTo(detail.chapters[i - 1].number));
    }
    expect(detail.chapters.first.url,
        'https://readrealm.co/novel/chapter/vlgP3Zm7wkML37EKqaw0');
  });

  test('detail NC novel: 18+ tag for the browse filter', () async {
    final detail = await source
        .detail('https://readrealm.co/novel/EpMXA9DOaA7VOVdkZoKe');
    expect(detail.tags, contains('18+'));
    expect(detail.tags, containsAll(['เกิดใหม่', 'ฮาเร็ม'])); // 20 + 17
    expect(detail.chapters, isEmpty);
  });

  test('pages comic: ordered absolute CDN URLs (flight chapter_content)',
      () async {
    final pages = await source.pages(
        'https://readrealm.co/comic/chapter/6d7mRYPMYX1L0w1yxe5Z');
    expect(pages.imageUrls, hasLength(5));
    expect(pages.imageUrls.first,
        'https://image.readrealm.co/comics-content/2025/1/3/uxnaouelwa2xkapi.ija3gx3y8az5kmte');
    expect(pages.imageUrls[1],
        'https://image.readrealm.co/comics-content/2025/1/3/wtungzw8jbs7zbm4.9lra4wmsc6ch87xo');
    for (final u in pages.imageUrls) {
      expect(u, startsWith('https://image.readrealm.co/'));
    }
  });

  test('pages novel: empty list, no reader fetch', () async {
    final pages = await source.pages(
        'https://readrealm.co/novel/chapter/b9ky13JezVVjZeVm850g');
    expect(pages.imageUrls, isEmpty);
    expect(api.calls, isEmpty);
  });

  test('novelText: flight row → HTML → \\n\\n paragraphs', () async {
    final text =
        await source.novelText('https://readrealm.co/novel/chapter/b9ky13JezVVjZeVm850g');
    expect(text, isNotNull);
    expect(text!, startsWith('"ฉัน... ข้ามมิติมาเหรอเนี่ย?'));
    expect(text.contains('\n\n'), isTrue);
    expect(text.contains('<p>'), isFalse);
  });

  test('novelText on a comic URL returns null without a request', () async {
    expect(
        await source.novelText(
            'https://readrealm.co/comic/chapter/6d7mRYPMYX1L0w1yxe5Z'),
        isNull);
    expect(api.calls, isEmpty);
  });
}
