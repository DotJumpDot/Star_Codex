import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:star_codex/core/net/rate_limiter.dart';
import 'package:star_codex/core/net/safe_http.dart';
import 'package:star_codex/data/sources/kairew/kairew_parse.dart';
import 'package:star_codex/data/sources/kairew/kairew_source.dart';
import 'package:star_codex/data/sources/source_api.dart';

/// Trimmed real captures from kairew.com (2026-12-03) committed under
/// test/fixtures/kairew/ — the adapter runs offline through the injectable
/// SafeHttp fetcher.
String fixture(String name) =>
    File('test/fixtures/kairew/$name').readAsStringSync();

const _snapshot = '43561581ba82cfe63249a0eb413ec1aa89b5496a';

/// Fake transport: routes matched in registration order; every call is
/// recorded so tests assert the exact query the adapter builds. Error
/// statuses throw the same DioException shape the real transport produces.
class FakeApi {
  final routes = <(bool Function(Uri), int, String)>[];
  final calls = <Uri>[];

  void on(bool Function(Uri) match, String body, {int status = 200}) {
    routes.add((match, status, body));
  }

  SafeHttp http() => SafeHttp(
        rateLimiter: RateLimiter(seed: 1),
        fetcher: (uri, options) async {
          calls.add(uri);
          for (final (match, status, body) in routes) {
            if (!match(uri)) continue;
            if (status >= 400) {
              throw DioException(
                requestOptions: RequestOptions(path: uri.toString()),
                response: Response<List<int>>(
                  requestOptions: RequestOptions(path: uri.toString()),
                  statusCode: status,
                  data: utf8.encode(body),
                ),
                type: DioExceptionType.badResponse,
              );
            }
            return Response<List<int>>(
              requestOptions: RequestOptions(path: uri.toString()),
              statusCode: status,
              data: utf8.encode(body),
            );
          }
          throw DioException(
            requestOptions: RequestOptions(path: uri.toString()),
            response: Response<List<int>>(
              requestOptions: RequestOptions(path: uri.toString()),
              statusCode: 404,
            ),
            type: DioExceptionType.badResponse,
          );
        },
      );
}

bool _list(Uri u) => u.path == '/api/search/books/all';
String? _q(Uri u, String key) => u.queryParameters[key];

String _listBody({
  required List<Object?> items,
  Object? filters,
  String? snapshot,
  int page = 1,
  int perPage = 28,
  int total = 0,
  bool hasMore = false,
}) =>
    jsonEncode({
      'success': true,
      'data': {
        'entity': 'book',
        'items': items,
        'filters': filters ??
            {
              'tag_list': [],
              'category_list': [],
            },
        'page': page,
        'per_page': perPage,
        'total': total,
        'has_more': hasMore,
        'snapshot': snapshot,
      },
    });

/// The full real filter dictionary wrapped in a listing envelope (the
/// `genres()` probe is a `per_page=1` search call).
String _filtersBody() => _listBody(
      items: const [],
      filters: jsonDecode(fixture('filters.json')),
      snapshot: _snapshot,
      perPage: 1,
      total: 8706,
      hasMore: true,
    );

/// Default live-shaped routes. First match wins, so a test may prepend its
/// own route (e.g. a 409) before calling this.
FakeApi _defaultApi() {
  final api = FakeApi();
  api.on(
      (u) =>
          _list(u) &&
          _q(u, 'page') == '1' &&
          _q(u, 'filter_special_list[]') == 'update' &&
          _q(u, 'snapshot') == null,
      fixture('feed_update_p1.json'));
  api.on(
      (u) => _list(u) && _q(u, 'snapshot') == _snapshot && _q(u, 'page') == '2',
      fixture('feed_update_p2.json'));
  api.on(
      (u) =>
          _list(u) &&
          _q(u, 'filter_special_list[]') == 'hit' &&
          _q(u, 'snapshot') == null,
      fixture('feed_update_p1.json'));
  api.on(
      (u) => _list(u) && _q(u, 'q') == 'สุดยอดอัจฉริยะไร้พ่าย',
      fixture('search_6635.json'));
  api.on((u) => _list(u) && _q(u, 'q') == 'Ultimate',
      fixture('search_ultimate.json'));
  api.on((u) => _list(u) && _q(u, 'filter_tag[]') == '36',
      fixture('feed_update_p1.json'));
  api.on((u) => _list(u) && _q(u, 'filter_category[]') == '4',
      fixture('search_ultimate.json'));
  // The genres() probe: one cheap listing call carries the dictionary.
  api.on((u) => _list(u) && _q(u, 'per_page') == '1', _filtersBody());
  // Any other lookup (e.g. 10283's status probe): an empty page.
  api.on(
      (u) => _list(u),
      _listBody(items: const [], page: 1, total: 0));
  api.on((u) => u.path == '/api/books/6635/search-episode',
      fixture('episodes_6635.json'));
  api.on((u) => u.path == '/api/books/10283/search-episode',
      fixture('episodes_10283.json'));
  api.on((u) => u.path == '/api/books/2252/search-episode',
      fixture('episodes_novel_2252.json'));
  api.on((u) => u.path == '/cartoon/MKTall/6635-ultimate-prodigy',
      fixture('detail_6635.html'));
  api.on((u) => u.path == '/cartoon/unknownprince/10283-kanako',
      fixture('detail_10283.html'));
  api.on((u) => u.path == '/cartoon/book/6635/read/234629',
      fixture('read_6635.html'));
  api.on((u) => u.path == '/novel/book/2252/read/74577',
      fixture('read_novel_2252.html'));
  api.on((u) => u.path == '/cartoon/book/10283/read/413340',
      fixture('read_locked.html'));
  return api;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('KairewSource (offline via fixtures)', () {
    late FakeApi api;
    late KairewSource source;

    setUp(() {
      api = _defaultApi();
      source = KairewSource(api.http());
    });

    test('metadata: session-cookie site, image referer, page re-resolve',
        () {
      expect(source.id, 'kairew');
      expect(source.imageReferer, 'https://kairew.com/');
      expect(
        source.pageUrlsExpire,
        isTrue,
        reason: 'pages() is the reader-page GET that creates the image '
            'session grant — it must run on every open, not only the first',
      );
    });

    test('latest: update section with eighteen_mode and the real card fields',
        () async {
      final items = await source.latest();
      final call = api.calls.single;
      expect(call.path, '/api/search/books/all');
      expect(call.queryParameters['entity'], 'book');
      expect(call.queryParameters['page'], '1');
      expect(call.queryParameters['per_page'], '28');
      expect(call.queryParameters['eighteen_mode'], 'true');
      expect(call.queryParameters['filter_special_list[]'], 'update');
      expect(call.queryParameters.containsKey('snapshot'), isFalse);

      expect(items, hasLength(4));
      final comic = items.firstWhere((s) => s.url.contains('/6635-'));
      expect(comic.url,
          'https://kairew.com/cartoon/MKTall/6635-ultimate-prodigy');
      expect(comic.title, contains('สุดยอดอัจฉริยะไร้พ่าย'));
      expect(comic.type, 'manhwa');
      expect(comic.isAdult, isFalse);
      expect(comic.genres,
          containsAll(['Action', 'ศิลปะการต่อสู้ (Martial Arts)']));
      expect(comic.chapterCountHint, 24);
      expect(comic.lastUpdatedMs, isNull); // cards carry no timestamp
      expect(comic.coverUrl,
          startsWith('https://image5.kairew.com/uploads/book_cover/6635@'));
    });

    test('latest: novel cards stay novel; 18+ and yaoi flags resolve',
        () async {
      final items = await source.latest();
      final novel = items.firstWhere((s) => s.url.contains('/10047-'));
      expect(novel.type, 'novel');
      expect(novel.isAdult, isTrue);
      // Tag 41 (novel Yaoi) must surface under the dictionary's own name.
      expect(novel.genres, contains('ยาโอย (Yaoi)'));
      expect(novel.genres, contains('18+'));

      final yaoiOnly = items.firstWhere((s) => s.url.contains('/10275-'));
      expect(yaoiOnly.type, 'novel');
      expect(yaoiOnly.genres, contains('ยาโอย (Yaoi)'));

      final adultComic = items.firstWhere((s) => s.url.contains('/10283-'));
      expect(adultComic.type, 'manhwa');
      expect(adultComic.isAdult, isTrue);
      expect(adultComic.genres.contains('18+'), isTrue);
    });

    test('latest(popular: true) asks for the hit section', () async {
      await source.latest(popular: true);
      expect(api.calls.single.queryParameters['filter_special_list[]'], 'hit');
      expect(api.calls.single.queryParameters['eighteen_mode'], 'true');
    });

    test('paging: page 2 echoes the snapshot returned with page 1', () async {
      await source.latest(page: 2);
      expect(api.calls, hasLength(2));
      expect(api.calls[0].queryParameters['page'], '1');
      expect(api.calls[1].queryParameters['page'], '2');
      expect(api.calls[1].queryParameters['snapshot'], _snapshot);
      final items = await source.latest(page: 2);
      expect(items, hasLength(3));
    });

    test('paging: 409 SNAPSHOT_EXPIRED restarts once from page 1', () async {
      final api = FakeApi();
      var firstPageOne = true;
      api.on(
          (u) {
            if (!(_list(u) && _q(u, 'page') == '1')) return false;
            final first = firstPageOne;
            firstPageOne = false;
            return first;
          },
          fixture('feed_update_p1.json'));
      api.on((u) => _list(u) && _q(u, 'page') == '1',
          _listBody(items: const [], snapshot: 'freshsnap0001', total: 8645));
      api.on(
          (u) => _list(u) && _q(u, 'snapshot') == _snapshot,
          fixture('snapshot_expired.json'),
          status: 409);
      api.on((u) => _list(u) && _q(u, 'snapshot') == 'freshsnap0001',
          fixture('feed_update_p2.json'));
      final source = KairewSource(api.http());

      final items = await source.latest(page: 2);
      expect(items, hasLength(3));
      expect(api.calls.map((u) => u.queryParameters['page']), ['1', '2', '1', '2']);
      expect(api.calls[1].queryParameters['snapshot'], _snapshot);
      expect(api.calls[3].queryParameters['snapshot'], 'freshsnap0001');
    });

    test('search: q + paging params, cards parsed like the feed', () async {
      final items = await source.search('Ultimate');
      final call = api.calls.single;
      expect(call.queryParameters['q'], 'Ultimate');
      expect(call.queryParameters['entity'], 'book');
      expect(call.queryParameters['eighteen_mode'], 'true');
      expect(items, hasLength(3));
      expect(items.first.type, isNotNull);
      expect(await source.search('   '), isEmpty);
    });

    test('genres: dictionary from data.filters (tags + categories)', () async {
      final genres = await source.genres();
      expect(api.calls.single.queryParameters['per_page'], '1');
      expect(genres, hasLength(54)); // 46 real tags + 8 categories
      expect(
        genres.any((g) => g.name == 'ยาโอย (Yaoi)' && g.term == 'tag:36'),
        isTrue,
      );
      expect(
        genres.any((g) => g.name == 'นิยายแปลไทย' && g.term == 'cat:4'),
        isTrue,
      );
    });

    test('browseGenre maps tag:/cat: terms to server-side filters', () async {
      await source.browseGenre('tag:36');
      expect(api.calls.single.queryParameters['filter_tag[]'], '36');
      await source.browseGenre('cat:4', page: 1);
      expect(api.calls.last.queryParameters['filter_category[]'], '4');
      expect(await source.browseGenre('bogus'), isEmpty);
      expect(await source.browseGenre('tag:'), isEmpty);
      expect(api.calls, hasLength(2));
    });

    test('detail: book page + status lookup + free chapters only', () async {
      final detail =
          await source.detail('https://kairew.com/cartoon/MKTall/6635-ultimate-prodigy');
      expect(detail.title, startsWith('สุดยอดอัจฉริยะไร้พ่าย'));
      expect(detail.type, 'manhwa');
      expect(detail.status, 'ongoing'); // resolved from the card lookup
      expect(detail.tags,
          containsAll(['Action', 'ศิลปะการต่อสู้ (Martial Arts)']));
      expect(detail.description, isNotEmpty);
      expect(detail.coverUrl, startsWith('https://image5.kairew.com/'));
      expect(detail.altTitles, isEmpty); // original.name equals name

      // Book 6635 has 24 episodes: 5 free, 8 follow, 11 buy → 5 kept.
      expect(detail.chapters, hasLength(5));
      expect(detail.chapters.map((c) => c.number), [0, 1, 2, 3, 4]);
      expect(detail.chapters.first.title, '00');
      expect(detail.chapters.first.url,
          'https://kairew.com/cartoon/book/6635/read/234629');
      expect(
        detail.chapters.first.uploadedAt,
        DateTime.utc(2026, 8, 15, 13, 30, 41).millisecondsSinceEpoch,
      );

      // The chapter list comes from search-episode (complete list), never
      // from the page-1-only /episodes endpoint.
      expect(
        api.calls.any((u) => u.path.endsWith('/6635/search-episode')),
        isTrue,
      );
      expect(api.calls.any((u) => u.path.endsWith('/6635/episodes')),
          isFalse);
      expect(api.calls.last.queryParameters['q'], '');
    });

    test('detail: a fully locked book yields zero chapters', () async {
      final detail = await source.detail(
          'https://kairew.com/cartoon/unknownprince/10283-kanako');
      expect(detail.title, 'คานาโกะกับคุณลุง');
      expect(detail.chapters, isEmpty); // 1 follow + 3 buy, no free row
      expect(detail.tags,
          containsAll(['18+', 'NC (มีฉากผู้ใหญ่)', 'Adult', 'Smut']));
      expect(detail.status, isNull); // lookup found no matching card
    });

    test('pages: free comic chapter → ordered absolute image URLs', () async {
      final pages =
          await source.pages('https://kairew.com/cartoon/book/6635/read/234629');
      expect(pages.imageUrls, hasLength(7));
      expect(pages.imageUrls.first,
          'https://image5.kairew.com/uploads/episode/234629/4284085@6a806a02058ef.webp');
      expect(pages.imageUrls.last,
          'https://image5.kairew.com/uploads/episode/234629/4284091@6a806a02f0716.webp');
      expect(pages.imageUrls.every((u) => u.startsWith('https://')), isTrue);
    });

    test('pages: novel chapter returns an empty page list (no fetch)',
        () async {
      final pages =
          await source.pages('https://kairew.com/novel/book/2252/read/74577');
      expect(pages.imageUrls, isEmpty);
      expect(api.calls, isEmpty);
    });

    test('pages: locked chapter (Member/Login) throws notFound', () async {
      await expectLater(
        () => source
            .pages('https://kairew.com/cartoon/book/10283/read/413340'),
        throwsA(isA<SourceException>()
            .having((e) => e.kind, 'kind', SourceErrorKind.notFound)),
      );
    });

    test('novelText: reader HTML → paragraphs, data: images dropped',
        () async {
      final text =
          await source.novelText('https://kairew.com/novel/book/2252/read/74577');
      expect(text, isNotNull);
      expect(text, startsWith('<บทนำ>'));
      expect(text, contains('ในยามวิกาลอันเงียบสงัด'));
      expect(text, contains('\n\n'));
      expect(text, isNot(contains('<p')));
      expect(text, isNot(contains('data:image')));
      expect(text, isNot(contains('&nbsp;')));
    });

    test('chapters: novel episode rows keep only free, ascending', () {
      final rows =
          jsonDecode(fixture('episodes_novel_2252.json')) as List<Object?>;
      final chapters = kairewFreeChapters(
        rows,
        type: 'novel',
        bookId: 2252,
        base: 'https://kairew.com',
      );
      // 12 free rows + 3 paid (buy) rows in the fixture → 12 kept.
      expect(chapters, hasLength(12));
      expect(chapters.map((c) => c.number), [for (var i = 1; i <= 12; i++) i]);
      expect(
        chapters.every((c) =>
            c.url.startsWith('https://kairew.com/novel/book/2252/read/')),
        isTrue,
      );
      expect(chapters.first.uploadedAt, isNotNull);
    });

    test('detail: HTTP 409 on a page fetch is a network error, not a crash',
        () async {
      final api = FakeApi();
      api.on((u) => u.path == '/cartoon/x/999-bad',
          fixture('snapshot_expired.json'),
          status: 409);
      final source = KairewSource(api.http());
      await expectLater(
        () => source.detail('https://kairew.com/cartoon/x/999-bad'),
        throwsA(isA<SourceException>()
            .having((e) => e.kind, 'kind', SourceErrorKind.network)),
      );
    });

    test('listing page 1 answering 409 is a network error, no restart',
        () async {
      final api = FakeApi();
      api.on((u) => _list(u), fixture('snapshot_expired.json'), status: 409);
      final source = KairewSource(api.http());
      await expectLater(
        () => source.latest(),
        throwsA(isA<SourceException>()
            .having((e) => e.kind, 'kind', SourceErrorKind.network)),
      );
      expect(api.calls, hasLength(1));
    });

    test('a Cloudflare challenge page surfaces as SourceException.cloudflare',
        () async {
      final api = FakeApi();
      api.on(
          (u) => _list(u),
          '<!DOCTYPE html><html><head><title>Just a moment...</title></head>'
          '<body></body></html>');
      final source = KairewSource(api.http());
      await expectLater(
        () => source.latest(),
        throwsA(isA<SourceException>()
            .having((e) => e.kind, 'kind', SourceErrorKind.cloudflare)),
      );
    });
  });
}
