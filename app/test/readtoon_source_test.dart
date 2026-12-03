import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:star_codex/core/net/rate_limiter.dart';
import 'package:star_codex/core/net/safe_http.dart';
import 'package:star_codex/data/sources/readtoon/readtoon_crypto.dart';
import 'package:star_codex/data/sources/readtoon/readtoon_flight.dart';
import 'package:star_codex/data/sources/readtoon/readtoon_reader.dart';
import 'package:star_codex/data/sources/readtoon/readtoon_source.dart';
import 'package:star_codex/data/sources/source_api.dart';

/// Real captures trimmed to the rows each assertion needs (readtoon.com,
/// probed 2026-12-03). The flight pages are JSON-encoded outerHTML
/// captures split back into two `self.__next_f.push` chunks.
String fixture(String name) =>
    File('test/fixtures/readtoon/$name').readAsStringSync();

const _chapterUrl =
    'https://readtoon.com/content/reborn-rich-the-youngest-son/195';
const _robotKey = 'U2FsdGVkX18BAgMEBQYHCBrhtFFmZA+r8Y+rGmqDLXtkU6CkBYbBlIIe6IS'
    'p+/1gPN5R1YSFGEVTjlvtzqqL1Gl/NgHKMyB7US5czEnsXrU=';

/// Fake transport: matches URL (+ POST body) → canned bytes, recording
/// every call so tests can assert the wire format.
class FakeApi {
  final handlers = <bool Function(Uri, Object?)>[];
  final bodies = <List<int>>[];
  final builders = <String Function(Uri, Object?)?>[];
  final calls = <(Uri, Object?)>[];

  void on(bool Function(Uri, Object?) match, String body,
      {String Function(Uri, Object?)? build}) {
    handlers.add(match);
    bodies.add(utf8.encode(body));
    builders.add(build);
  }

  SafeHttp http() => SafeHttp(
        rateLimiter: RateLimiter(seed: 1),
        fetcher: (uri, options) async {
          final body = options.extra?['safe_http_body'];
          calls.add((uri, body));
          for (var i = 0; i < handlers.length; i++) {
            if (handlers[i](uri, body)) {
              final built = builders[i]?.call(uri, body);
              return Response<List<int>>(
                requestOptions:
                    RequestOptions(path: uri.toString(), data: body),
                statusCode: 200,
                data: built != null ? utf8.encode(built) : bodies[i],
              );
            }
          }
          return Response<List<int>>(
            requestOptions: RequestOptions(path: uri.toString()),
            statusCode: 404,
            data: utf8.encode('{"message":"Not Found"}'),
          );
        },
        delay: (_) async {},
      );
}

String trpcJson(Object? payload) =>
    jsonEncode({'result': {'data': {'json': payload}}});

/// Serves the two-call reader exchange for [payload] (the decrypted
/// chapter JSON). The key response is encrypted with the request's own
/// timestamp; the decrypt response with the derived chapter key — and the
/// stub VERIFIES the client's `air` decrypts back to that key.
void stubExchange(FakeApi api, Map<String, Object?> payload) {
  final e = fixture('crypto_e.txt');
  final s = fixture('crypto_s.txt');
  final stage1 = jsonEncode(<String, Object?>{
    'bot': false,
    'html': encryptCryptoJs(e, passphrase: readtoonSvgPassphrase),
    'body': encryptCryptoJs(s, passphrase: e),
  });
  api.on((u, _) => u.path == '/api/trpc/chapter.getEncryptKey', '',
      build: (uri, _) {
    final input = jsonDecode(uri.queryParameters['input']!)
        as Map<String, Object?>;
    final js = input['json'] as Map<String, Object?>;
    final ts = js['timestamp'] as int;
    return trpcJson(
        '[uuid-key]${encryptCryptoJs(stage1, passphrase: '${ts}0')}');
  });
  api.on((u, _) => u.path == '/api/trpc/chapter.decryptChapter', '',
      build: (uri, body) {
    final map = body as Map<String, Object?>;
    final js = map['json'] as Map<String, Object?>;
    expect(decryptCryptoJs(js['air'] as String, passphrase: '0'), e);
    return trpcJson(<String, Object?>{
      'data': '[uuid-data]${encryptCryptoJs(jsonEncode(payload), passphrase: s)}',
    });
  });
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('readtoon crypto (CryptoJS-compatible AES)', () {
    final e = fixture('crypto_e.txt');
    final s = fixture('crypto_s.txt');

    test('captured getEncryptKey payload decrypts with "<timestamp>0"', () {
      final stage1 = decryptCryptoJs(
        fixture('crypto_enc_key.b64'),
        passphrase: '17962664050',
      );
      expect(stage1, fixture('crypto_stage1.json'));
      final map = jsonDecode(stage1) as Map<String, Object?>;
      expect(map['bot'], false);
      expect(map['html'], isA<String>());
      expect(map['body'], isA<String>());
    });

    test('html leg = fixed SVG literal; body leg = the per-chapter key', () {
      expect(
        decryptCryptoJs(fixture('crypto_enc_html.b64'),
            passphrase: readtoonSvgPassphrase),
        e,
      );
      expect(
        decryptCryptoJs(fixture('crypto_enc_body.b64'), passphrase: e),
        s,
      );
    });

    test('captured air decrypts back to the chapter key with "0"', () {
      expect(decryptCryptoJs(fixture('crypto_air.b64'), passphrase: '0'), e);
    });

    test('captured decryptChapter payload → the 26 ordered page paths', () {
      final images = jsonDecode(
        decryptCryptoJs(fixture('crypto_enc_images.b64'), passphrase: s),
      ) as Map<String, Object?>;
      expect(images['type'], 'manga');
      expect(images['base'], 'https://wd.nobuild.pro');
      final result = images['result'] as List<Object?>;
      expect(result, hasLength(26));
      expect(
        result.first,
        'content/724d8c1e-eedc-4bd5-9ffe-78a29e66f6e1/195/'
        '5e0104ab-050f-45cd-b857-f856ee719d3c.webp',
      );
      // The page list on disk is the same decrypted result.
      final expected =
          jsonDecode(fixture('crypto_images.json')) as Map<String, Object?>;
      expect(result, expected['result']);
    });

    test('encrypt matches the CryptoJS/OpenSSL bytes for a fixed salt', () {
      final salt = Uint8List.fromList([1, 2, 3, 4, 5, 6, 7, 8]);
      expect(encryptCryptoJs(e, passphrase: '0', salt: salt), _robotKey);
      expect(decryptCryptoJs(_robotKey, passphrase: '0'), e);
    });

    test('strips exactly the one leading [uuid]', () {
      expect(stripReadtoonUuidPrefix('[abc-123]U2FsdGVkX1+x'), 'U2FsdGVkX1+x');
      expect(stripReadtoonUuidPrefix('U2FsdGVkX1+x'), 'U2FsdGVkX1+x');
    });
  });

  group('readtoon flight parsers', () {
    test('manga listing: stamp, type, cover, genres, paid hint ignored', () {
      final items = parseReadtoonListing(fixture('listing_manga.html'),
          catalog: 'manga');
      expect(items, hasLength(3));
      final invincible = items.firstWhere(
          (s) => s.url == 'https://readtoon.com/content/theinvincibleman');
      expect(invincible.title, 'บุรุษไร้พ่าย');
      expect(invincible.type, 'manhwa');
      expect(invincible.isAdult, isFalse);
      expect(invincible.genres, contains('Action แอ็คชั่น'));
      expect(
        invincible.coverUrl,
        'https://w.nobuild.pro/content/32106/'
        'b3e673c8-c877-4aef-9402-e58070c8d6d9.webp',
      );
      expect(
        invincible.lastUpdatedMs,
        DateTime.parse('2026-12-03T02:34:22.000Z').millisecondsSinceEpoch,
      );
      // Newest three chapters are paid → no free hint.
      expect(invincible.chapterCountHint, isNull);

      // #5 is paid; the newest FREE chapter is #4.
      final club = items.firstWhere((s) =>
          s.url ==
          'https://readtoon.com/content/theclubreleasedmewithoutknowingiregressed');
      expect(club.chapterCountHint, 4);

      // Adult rows: age_rating R + the adult/yaoi genre names.
      final adult =
          items.firstWhere((s) => s.url == 'https://readtoon.com/content/4i85oesc');
      expect(adult.isAdult, isTrue);
      expect(adult.genres,
          containsAll(['Adult ผู้ใหญ่', 'Yaoi มังงะวาย', 'Ecchi ลามก']));
    });

    test('novel listing: type novel, yaoi marker, stamps', () {
      final items = parseReadtoonListing(fixture('listing_novel.html'),
          catalog: 'novel');
      expect(items, hasLength(3));
      expect(items.every((s) => s.type == 'novel'), isTrue);
      final kiss = items.firstWhere(
          (s) => s.url == 'https://readtoon.com/content/kiss-the-ground-novel');
      expect(kiss.genres, contains('Yaoi มังงะวาย'));
      expect(
        kiss.lastUpdatedMs,
        DateTime.parse('2026-12-03T02:15:00.000Z').millisecondsSinceEpoch,
      );
      expect(kiss.chapterCountHint, isNull); // newest three paid
      final completed = items.firstWhere(
          (s) => s.url == 'https://readtoon.com/content/p-2jdd2cfbcpusi2io6b');
      expect(
        completed.lastUpdatedMs,
        DateTime.parse('2026-12-03T02:15:01.000Z').millisecondsSinceEpoch,
      );
    });

    test('genre filter list: 34 real slugs with bilingual names', () {
      final genres = parseReadtoonGenres(fixture('listing_manga.html'));
      expect(genres, hasLength(34));
      expect(genres.first.name, 'Action แอ็คชั่น');
      expect(genres.first.term, 'action');
      expect(genres.map((g) => g.term), containsAll(['adult', 'yaoi', 'manhwa']));
    });

    test('manga detail: free chapters only, ascending, HTML → text', () {
      final d = parseReadtoonDetail(
        fixture('detail_manga.html'),
        'https://readtoon.com/content/reborn-rich-the-youngest-son',
      )!;
      expect(d.title, contains('Reborn Rich'));
      expect(d.type, 'manhwa');
      expect(d.status, 'ongoing');
      expect(
        d.coverUrl,
        'https://w.nobuild.pro/content/32496/'
        '2e88641d-6860-4137-973a-a8909c1b301f.webp',
      );
      expect(d.description, isNotNull);
      expect(d.description, contains('ยุนฮยอนอู'));
      expect(d.description, isNot(contains('<p>')));
      expect(d.tags, contains('Manhwa มังงะเกาหลี'));
      expect(d.tags, isNot(contains('18+')));
      // 24 rows in the capture; only #194 and #195 are free.
      expect(d.chapters, hasLength(2));
      expect(d.chapters.map((c) => c.number), [194.0, 195.0]);
      expect(d.chapters.map((c) => c.number), isNot(contains(217.0)));
      expect(d.chapters.first.url,
          'https://readtoon.com/content/reborn-rich-the-youngest-son/194');
      expect(d.chapters.first.title, 'ตอนที่ 194');
      expect(
        d.chapters.last.uploadedAt,
        DateTime.parse('2026-12-02T07:29:51.000Z').millisecondsSinceEpoch,
      );
    });

    test('novel detail: novel type, attributes as tags, free subset ascending',
        () {
      final d = parseReadtoonDetail(
        fixture('detail_novel.html'),
        'https://readtoon.com/content/cunning-fish-of-the-forest-novel',
      )!;
      expect(d.type, 'novel');
      // The site's detail record for this title carries no alt title (the
      // listing row does) — altTitles stays empty rather than guessed.
      expect(d.altTitles, isEmpty);
      expect(d.status, 'ongoing');
      expect(d.tags, containsAll(['kr', 'ongoing', 'Manhwa มังงะเกาหลี']));
      expect(d.chapters.map((c) => c.number), [48.0, 49.0, 50.0]);
      expect(d.chapters.last.url,
          'https://readtoon.com/content/cunning-fish-of-the-forest-novel/50');
    });

    test('adult detail: age_rating R becomes the stored "18+" tag', () {
      final d = parseReadtoonDetail(
        fixture('detail_adult.html'),
        'https://readtoon.com/content/4i85oesc',
      )!;
      expect(d.tags, contains('18+'));
      expect(d.tags, contains('Adult ผู้ใหญ่'));
      expect(d.chapters.map((c) => c.number), [1.0, 2.0, 3.0, 4.0]);
    });

    test('novel prose HTML → paragraphs joined by blank lines', () {
      final text = parseReadtoonNovelHtml(fixture('novel_text.html'));
      expect(text, isNotNull);
      expect(text, contains('#050'));
      expect(text, contains('บทที่ 48'));
      expect(text, contains('ในบรรดาเสื้อผ้า'));
      expect(text, contains('\n\n'));
      expect(text, isNot(contains('&nbsp;')));
      expect(text, isNot(contains('\u00A0')));
      expect(parseReadtoonNovelHtml(null), isNull);
      expect(parseReadtoonNovelHtml('  '), isNull);
    });

    test('row scanner accepts a row glued after rendered HTML', () {
      final rows = readtoonFlightRows(
          r'</div>1c:["$","$L36",null,{"content":{"chapters":[]}}]');
      expect(rows, hasLength(1));
    });
  });

  group('ReadtoonSource (offline via fixtures)', () {
    late FakeApi api;
    late ReadtoonSource source;

    setUp(() {
      api = FakeApi();
      api.on((u, _) => u.path == '/discover/manga',
          fixture('listing_manga.html'));
      api.on((u, _) => u.path == '/discover/novel',
          fixture('listing_novel.html'));
      api.on((u, _) => u.path == '/content/reborn-rich-the-youngest-son',
          fixture('detail_manga.html'));
      source = ReadtoonSource(api.http());
    });

    test('latest: both catalogs merged newest-first, types tagged', () async {
      final items = await source.latest();
      expect(items, hasLength(6));
      expect(
        api.calls.map((c) => c.$1.path),
        ['/discover/manga', '/discover/novel'],
      );
      expect(api.calls.every((c) => c.$1.query.isEmpty), isTrue);
      // Newest stamp across both catalogs is the R-rated manga row.
      expect(items.first.url, 'https://readtoon.com/content/4i85oesc');
      expect(items.first.type, 'manhwa');
      expect(items.last.url,
          'https://readtoon.com/content/theclubreleasedmewithoutknowingiregressed');
      expect(items.where((s) => s.type == 'novel'), hasLength(3));
      expect(items.map((s) => s.url).toSet(), hasLength(6));
    });

    test('latest page 2: ?page=2 on both catalogs', () async {
      await source.latest(page: 2);
      expect(
        api.calls.map((c) => c.$1.queryParameters['page']),
        ['2', '2'],
      );
    });

    test('search: one content.list call per catalog with the spec body',
        () async {
      api.on(
        (u, body) =>
            u.path == '/api/trpc/content.list' &&
            (jsonDecode(u.queryParameters['input']!)
                    as Map)['json']['contentType'] ==
                'manga',
        fixture('search_manga.json'),
      );
      api.on(
        (u, body) =>
            u.path == '/api/trpc/content.list' &&
            (jsonDecode(u.queryParameters['input']!)
                    as Map)['json']['contentType'] ==
                'novel',
        trpcJson({'content': <Object?>[], 'meta': <String, Object?>{}}),
      );
      final results = await source.search('one');
      expect(results, hasLength(2));
      expect(results.first.url, 'https://readtoon.com/content/one-room-tas');
      expect(results.first.type, 'manhwa');
      expect(results.first.chapterCountHint, isNull); // rows are paid
      expect(api.calls.where((c) => c.$1.path == '/api/trpc/content.list'),
          hasLength(2));
      for (final (uri, _) in api.calls) {
        expect(uri.path, '/api/trpc/content.list');
        final input = jsonDecode(uri.queryParameters['input']!)
            as Map<String, Object?>;
        final js = input['json'] as Map<String, Object?>;
        expect(js['q'], 'one');
        expect(js['sort'], 'relevant');
        expect(js['limit'], 24);
        expect(js['page'], 1);
        expect(js['order'], 'desc');
        expect(js['contentType'], anyOf('manga', 'novel'));
      }
    });

    test('genres: from the discover flight filter list', () async {
      final list = await source.genres();
      expect(list, hasLength(34));
      expect(api.calls.single.$1.path, '/discover/manga');
    });

    test('browseGenre: both catalog genre pages, merged', () async {
      api.on((u, _) => u.path == '/discover/manga/genre/yaoi',
          fixture('listing_manga.html'));
      api.on((u, _) => u.path == '/discover/novel/genre/yaoi',
          fixture('listing_novel.html'));
      final items = await source.browseGenre('yaoi');
      expect(items, hasLength(6));
      expect(
        api.calls.map((c) => c.$1.path),
        ['/discover/manga/genre/yaoi', '/discover/novel/genre/yaoi'],
      );
      await source.browseGenre('yaoi', page: 2);
      expect(api.calls.last.$1.queryParameters['page'], '2');
    });

    test('detail: fetches the canonical series URL', () async {
      final d = await source.detail(
          'https://readtoon.com/content/reborn-rich-the-youngest-son');
      expect(d.chapters, hasLength(2));
      expect(api.calls.single.$1.path,
          '/content/reborn-rich-the-youngest-son');
    });

    test('cloudflare challenge body → SourceException.cloudflare', () async {
      final challenged = FakeApi();
      challenged.on((u, _) => true,
          '<html><head><title>Just a moment...</title></head></html>');
      final src = ReadtoonSource(challenged.http());
      await expectLater(
        src.latest(),
        throwsA(isA<SourceException>().having(
            (e) => e.kind, 'kind', SourceErrorKind.cloudflare)),
      );
    });

    test('novel chapter pages(): empty image list from the decrypt exchange',
        () async {
      stubExchange(api, <String, Object?>{
        'type': 'novel',
        'result': <String, Object?>{'text': fixture('novel_text.html')},
      });
      final pages = await source.pages(
          'https://readtoon.com/content/cunning-fish-of-the-forest-novel/50');
      expect(pages.imageUrls, isEmpty);
      expect(api.calls, hasLength(2)); // key + decrypt, no page fetch
      final input = jsonDecode(
              api.calls.first.$1.queryParameters['input']!)
          as Map<String, Object?>;
      final js = input['json'] as Map<String, Object?>;
      expect(js['contentSlug'], 'cunning-fish-of-the-forest-novel');
      expect(js['chapterNo'], 50);
    });

    test('novelText: result.text HTML → paragraphs', () async {
      stubExchange(api, <String, Object?>{
        'type': 'novel',
        'result': <String, Object?>{'text': fixture('novel_text.html')},
      });
      final text = await source.novelText(
          'https://readtoon.com/content/cunning-fish-of-the-forest-novel/50');
      expect(text, contains('#050'));
      expect(text, contains('บทที่ 48'));
      expect(text, contains('ในบรรดาเสื้อผ้า'));
      expect(text, contains('\n\n'));
    });

    test('comic pages(): full tRPC exchange with the wire format asserted',
        () async {
      final e = fixture('crypto_e.txt');
      stubExchange(api, <String, Object?>{
        'type': 'manga',
        'base': 'https://wd.nobuild.pro',
        'result': <String>[
          'content/724d8c1e/195/a.webp',
          'content/724d8c1e/195/b.webp',
        ],
      });

      final pages = await source.pages(_chapterUrl);
      expect(pages.imageUrls, [
        'https://wd.nobuild.pro/content/724d8c1e/195/a.webp',
        'https://wd.nobuild.pro/content/724d8c1e/195/b.webp',
      ]);
      expect(api.calls, hasLength(2)); // key + decrypt, no page fetch

      final keyCall = api.calls
          .firstWhere((c) => c.$1.path == '/api/trpc/chapter.getEncryptKey');
      final input = jsonDecode(keyCall.$1.queryParameters['input']!)
          as Map<String, Object?>;
      final keyJson = input['json'] as Map<String, Object?>;
      expect(keyJson['contentSlug'], 'reborn-rich-the-youngest-son');
      expect(keyJson['chapterNo'], 195);
      expect(keyJson['timestamp'], isA<int>());
      expect(
        DateTime.now().millisecondsSinceEpoch -
            (keyJson['timestamp'] as int) * 1000,
        lessThan(120000),
      );

      final postCall = api.calls
          .firstWhere((c) => c.$1.path == '/api/trpc/chapter.decryptChapter');
      expect(postCall.$1.query, isEmpty);
      final body = postCall.$2 as Map<String, Object?>;
      final bodyJson = body['json'] as Map<String, Object?>;
      expect(bodyJson['contentSlug'], 'reborn-rich-the-youngest-son');
      expect(bodyJson['chapterNo'], 195);
      expect(bodyJson['token'], isNull);
      expect(bodyJson['air'], startsWith('U2FsdGVkX1'));
      // The stubbed server already checked air → chapter key (helper).
      expect(bodyJson['air'], isNot(equals(e)));
      final meta = body['meta'] as Map<String, Object?>;
      expect(meta['v'], 1);
      expect((meta['values'] as Map<String, Object?>)['token'], ['undefined']);
    });

    test('captured chapter payload decrypts to the 26-page list', () async {
      api.on((u, _) => u.path == '/api/trpc/chapter.getEncryptKey',
          fixture('trpc_get_encrypt_key.json'));
      api.on((u, _) => u.path == '/api/trpc/chapter.decryptChapter',
          fixture('trpc_decrypt_chapter.json'));
      final urls = await decryptChapterPages(
        http: api.http(),
        referer: 'https://readtoon.com/',
        slug: 'reborn-rich-the-youngest-son',
        no: 195,
        timestamp: 1796266405,
      );
      expect(urls, hasLength(26));
      expect(
        urls.first,
        'https://wd.nobuild.pro/content/724d8c1e-eedc-4bd5-9ffe-78a29e66f6e1/'
        '195/5e0104ab-050f-45cd-b857-f856ee719d3c.webp',
      );
      expect(urls.every((u) => u.startsWith('https://wd.nobuild.pro/content/')),
          isTrue);
      final keyCall = api.calls
          .firstWhere((c) => c.$1.path == '/api/trpc/chapter.getEncryptKey');
      final input = jsonDecode(keyCall.$1.queryParameters['input']!)
          as Map<String, Object?>;
      expect((input['json'] as Map<String, Object?>)['timestamp'], 1796266405);
    });
  });
}
