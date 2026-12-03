import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:star_codex/core/net/rate_limiter.dart';
import 'package:star_codex/core/net/safe_http.dart';
import 'package:star_codex/data/sources/nuxtshop/configs.dart';
import 'package:star_codex/data/sources/nuxtshop/nuxtshop_parse.dart';
import 'package:star_codex/data/sources/nuxtshop/nuxtshop_source.dart';
import 'package:star_codex/data/sources/source_api.dart';

/// Fixtures are trimmed real captures from pengi.co / duckki.net
/// (2026-12-03): one `project/search` response per catalog kind, the
/// detail payload (pengi's SSR `__NUXT_DATA__`, duckki's info-by-slug),
/// the episode lists including their locked rows, and the reader pages.
String fixture(String name) =>
    File('test/fixtures/nuxtshop/$name').readAsStringSync();

/// Fake transport: matches (uri, JSON body) → canned body; records every
/// call so tests can assert URLs and request bodies.
class FakeApi {
  final handlers = <bool Function(Uri, Object?)>[];
  final responses = <List<int>>[];
  final calls = <(Uri, Object?)>[];

  void on(bool Function(Uri, Object?) match, String body) {
    handlers.add(match);
    responses.add(utf8.encode(body));
  }

  List<Object?> bodiesFor(String path) => [
        for (final call in calls)
          if (call.$1.path == path) call.$2,
      ];

  SafeHttp http() => SafeHttp(
        rateLimiter: RateLimiter(seed: 1),
        fetcher: (uri, Options options) async {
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
            data: utf8.encode('{"message":"Not Found"}'),
          );
        },
      );
}

const _emptySearch =
    '{"statusCode":200,"statusMessage":"succeed","data":[]}';

/// Site-specific coordinates the fixtures were cut from.
class _Site {
  const _Site({
    required this.comicProjectId,
    required this.detailPath,
    required this.comicReadPath,
    required this.novelReadPath,
    required this.genreTerm,
    required this.genreName,
    required this.comicPath,
    required this.comicType,
    required this.comicStamp,
    required this.comicChapters,
    required this.comicGenre,
    required this.adultPath,
    required this.adultType,
  });
  final String comicProjectId;
  final String detailPath;
  final String comicReadPath;
  final String novelReadPath;
  final String genreTerm;
  final String genreName;

  /// A real comic card from that site's catalogue capture.
  final String comicPath;
  final String comicType;
  final int comicStamp;
  final int comicChapters;
  final String comicGenre;

  /// A real 18+ card (the site's `nsfw:"nsfw"` row).
  final String adultPath;
  final String adultType;
}

const _sites = {
  'pengi': _Site(
    comicProjectId: '3a762defd79307a4443a97c96a2b9755',
    detailPath: '/info/hiowkaojungmanga/'
        'the-god-tier-guardian-and-the-love-of-six-princesses',
    comicReadPath: '/read/c5116e01ea9200bb75e037c21f99c1fd',
    novelReadPath: '/read/57faa1b99f33936d4fc4bcaca4affbb3',
    genreTerm: 'yuri',
    genreName: 'Yuri',
    comicPath: '/info/yummanga/'
        'saijaku-to-yobareta-kentoushi-no-game-chishiki-musou',
    comicType: 'manga',
    comicStamp: 1796216562016,
    comicChapters: 10,
    comicGenre: 'fantasy',
    adultPath: '/info/ReturnTraslator/megami-no-kago-wo-ukeshi-mama-no-saga',
    adultType: 'manga',
  ),
  'duckki': _Site(
    comicProjectId: '201f5139aed1299142e10ab62807f01b',
    detailPath: '/info/xiaoyun69/the-misfit-of-the-martial-world',
    comicReadPath: '/read/3a119dd14b2a55ba0020358a983e2053',
    novelReadPath: '/read/163f81e96d0f86f1f3ac5e1f7ce0d374',
    genreTerm: 'murim',
    genreName: 'Murim',
    comicPath: '/info/xiaoyun69/the-misfit-of-the-martial-world',
    comicType: 'manhwa',
    comicStamp: 1796265176753,
    comicChapters: 55,
    comicGenre: 'murim',
    adultPath: '/info/zentrix_manga/--79',
    adultType: 'manhwa',
  ),
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  for (final config in nuxtshopConfigs) {
    final site = _sites[config.id]!;
    final prefix = config.id;

    group('nuxtshop ${config.id}', () {
      late FakeApi api;
      late NuxtshopSource source;

      setUp(() {
        api = FakeApi();
        bool Function(Uri, Object?) byType(String type) =>
            (uri, body) =>
                uri.path == '/api/frontend/project/search' &&
                body is Map &&
                body['type'] == type;
        api.on(byType('comic'), fixture('${prefix}_search.json'));
        api.on(byType('novel'), fixture('${prefix}_search_novel.json'));
        api.on(byType('comic_original'), _emptySearch);
        api.on(byType('novel_original'), _emptySearch);
        api.on(
            (uri, body) =>
                uri.path == '/api/frontend/project/episode/list' &&
                body is Map &&
                body['project_id'] == site.comicProjectId,
            fixture('${prefix}_episodes.json'));
        api.on(
            (uri, body) =>
                uri.path == '/api/frontend/project/info-by-slug' &&
                body is Map &&
                body['username'] == 'xiaoyun69',
            fixture('duckki_info.json'));
        api.on((uri, _) => uri.path == site.detailPath,
            fixture('pengi_detail.html'));
        api.on((uri, _) => uri.path == site.comicReadPath,
            fixture('${prefix}_reader.html'));
        api.on((uri, _) => uri.path == site.novelReadPath,
            fixture('${prefix}_novel_reader.html'));
        source = NuxtshopSource(config, api.http());
      });

      test('identity and capabilities', () {
        expect(source.id, config.id);
        expect(source.name, config.name);
        expect(source.baseUrl, config.baseUrl);
        expect(source.referer, '${config.baseUrl}/');
        expect(source.imageReferer, '${config.baseUrl}/');
        expect(source.supportsNovels, isTrue);
        expect(source.pageUrlsExpire, isFalse);
      });

      test('latest: one search call per catalog, sort updated, merged', () async {
        final series = await source.latest();
        final bodies = api.bodiesFor('/api/frontend/project/search');
        expect(bodies, hasLength(config.catalogs.length));
        for (final body in bodies) {
          final map = body as Map;
          expect(map['sort'], 'updated');
          expect(map['limit'], 15);
          expect(map['page'], 1);
          expect(map['status'], isNull);
          expect(map['nsfw'], isNull);
          expect(map['genre'], isNull);
        }
        expect(
          bodies.map((b) => (b as Map)['type']).toSet(),
          {for (final c in config.catalogs) c.type},
        );
        if (config.id == 'pengi') {
          for (final body in bodies) {
            expect((body as Map)['audience'], 'adult');
          }
        } else {
          for (final body in bodies) {
            expect((body as Map).containsKey('audience'), isFalse);
          }
        }

        // 3 comic rows + 1 novel row on pengi; 2 + 1 on duckki.
        expect(series, hasLength(config.id == 'pengi' ? 4 : 3));
        // Newest first across the merged catalogs.
        final stamps = [
          for (final s in series)
            if (s.lastUpdatedMs != null) s.lastUpdatedMs!,
        ];
        expect(stamps, orderedEquals([...stamps]..sort((a, b) => b - a)));

        // Comic row fields (a real card from that site's catalogue).
        final comic = series.firstWhere(
            (s) => s.url == '${config.baseUrl}${site.comicPath}');
        expect(comic.title, isNotEmpty);
        expect(comic.type, site.comicType);
        expect(comic.lastUpdatedMs, site.comicStamp);
        expect(comic.chapterCountHint, site.comicChapters);
        expect(comic.coverUrl, startsWith('https://'));
        expect(comic.genres, contains(site.comicGenre));
        expect(comic.isAdult, isFalse);

        // The 18+ card (the site's `nsfw:"nsfw"` row) is marked, not hidden.
        final adult = series.firstWhere(
            (s) => s.url == '${config.baseUrl}${site.adultPath}');
        expect(adult.isAdult, isTrue);
        expect(adult.type, site.adultType);
        // The yaoi marker rides the card, so the Mix tab's filter can
        // drop the title before any detail fetch.
        expect(
          series.any((s) => s.genres.contains('yaoi')),
          isTrue,
        );

        // A novel catalog row opens the text reader.
        final novel = series.firstWhere((s) => s.type == 'novel');
        expect(novel.url, startsWith('${config.baseUrl}/info/'));
        expect(novel.lastUpdatedMs, isNotNull);
      });

      test('latest(page: 2) forwards the page', () async {
        await source.latest(page: 2);
        final bodies = api.bodiesFor('/api/frontend/project/search');
        expect(bodies, hasLength(config.catalogs.length));
        for (final body in bodies) {
          expect((body as Map)['page'], 2);
        }
      });

      test('search: text travels in the body, genre stays an empty list',
          () async {
        await source.search('god');
        final bodies = api.bodiesFor('/api/frontend/project/search');
        expect(bodies, hasLength(config.catalogs.length));
        for (final body in bodies) {
          final map = body as Map;
          expect(map['search'], 'god');
          expect(map['sort'], 'updated');
          expect(map['page'], 1);
          expect(map['genre'], isEmpty);
          expect(map.containsKey('genre'), isTrue);
        }
      });

      test('browseGenre: the verified slug array filter', () async {
        await source.browseGenre(site.genreTerm);
        final bodies = api.bodiesFor('/api/frontend/project/search');
        expect(bodies, hasLength(config.catalogs.length));
        for (final body in bodies) {
          final map = body as Map;
          expect(map['search'], isNull);
          expect(map['genre'], [site.genreTerm]);
        }
      });

      test('genres: verified slugs as terms, readable labels', () async {
        final genres = await source.genres();
        expect(genres, hasLength(config.genres.length));
        final term = genres.firstWhere((g) => g.term == site.genreTerm);
        expect(term.name, site.genreName);
        final yaoi = genres.firstWhere((g) => g.term == 'yaoi');
        expect(yaoi.name, 'Yaoi');
        for (final g in genres) {
          expect(g.term, isNotEmpty);
          expect(g.name, isNotEmpty);
        }
      });

      test('detail: record fields + free chapters only, ascending', () async {
        final detail = await source.detail('${config.baseUrl}${site.detailPath}');
        if (config.id == 'pengi') {
          expect(detail.title,
              '[ อ่านฟรี 15 ตอนแรก ] หกเจ้าหญิงตกหลุมรักอัศวินเทพ');
          expect(detail.tags,
              containsAll(['fantasy', 'adventure', 'school', 'action', 'harem']));
          expect(detail.type, 'manga');
          expect(detail.chapters, hasLength(15)); // 16 rows, ep16 is `sell:true`
        } else {
          expect(detail.title, 'จอมยุทธ์นอกคอกแห่งยุทธภพ');
          expect(detail.tags, containsAll(['murim', 'martial arts']));
          expect(detail.type, 'manhwa');
          expect(detail.chapters, hasLength(6)); // 8 rows, ep7-8 are locked
        }
        expect(detail.status, 'ongoing');
        expect(detail.description, isNotNull);
        expect(detail.description, isNotEmpty);
        expect(detail.coverUrl, startsWith('https://'));
        expect(detail.chapters.map((c) => c.number),
            orderedEquals(List.generate(detail.chapters.length, (i) => i + 1)));
        final first = detail.chapters.first;
        expect(first.url, '${config.baseUrl}${site.comicReadPath}');
        expect(first.title, startsWith('ตอนที่ 1'));
        expect(first.uploadedAt, isNotNull);
        // Episode bodies carry the guest read shape.
        final bodies = api.bodiesFor('/api/frontend/project/episode/list');
        expect(bodies, hasLength(1));
        final body = bodies.single as Map;
        expect(body['project_id'], site.comicProjectId);
        expect(body['type'], 'info');
        expect(body.containsKey('token'), isTrue);
        expect(body['token'], isNull);
        if (config.id == 'pengi') {
          expect(body['audience'], 'general');
        } else {
          expect(body.containsKey('audience'), isFalse);
        }
      });

      test('novel episode list: only `sell:false` rows survive', () {
        final chapters = parseNuxtshopEpisodes(
          jsonDecode(fixture('${prefix}_novel_episodes.json')),
          config.baseUrl,
        );
        // pengi: 8 rows → 5 free; duckki: 5 trimmed rows → 3 free
        // (episodes 1/199/200 free, 201/202 locked).
        expect(chapters, hasLength(config.id == 'pengi' ? 5 : 3));
        final numbers = chapters.map((c) => c.number).toList();
        expect(numbers, orderedEquals([...numbers]..sort()));
        if (config.id == 'pengi') {
          expect(chapters.first.url,
              '${config.baseUrl}/read/57faa1b99f33936d4fc4bcaca4affbb3');
          expect(chapters.first.title, 'ตอนที่ 1  เล่ม 1 บทที่ 1');
          expect(chapters.first.uploadedAt, isNotNull);
        } else {
          expect(chapters.first.title, 'ตอนที่ 1'); // name == number
          expect(chapters.last.number, 200); // 201/202 are locked
        }
      });

      test('pages: ordered absolute reader images of a free chapter',
          () async {
        final pages = await source.pages('${config.baseUrl}${site.comicReadPath}');
        expect(pages.imageUrls, hasLength(4));
        for (final url in pages.imageUrls) {
          expect(url, startsWith('https://'));
        }
        if (config.id == 'pengi') {
          // data-lazy-src wins over the data: placeholder, order by page no.
          expect(pages.imageUrls, [
            'https://sv10.pengi.co/373b2e5659c23d86fee721157c8876237e1b4b53.webp',
            'https://sv10.pengi.co/f26ff92e2420dd5f2d974e4e820a8e7093a6c03e.webp',
            'https://sv10.pengi.co/002b6b6aaecb874f6451089336136ae02bbe751f.webp',
            'https://sv10.pengi.co/005d2aef18342339e4d830f3e559c324.webp',
          ]);
        } else {
          expect(pages.imageUrls, [
            'https://cdn.duckki.net/6655cb227b43bea7388d9c2ddb6a00b9.webp',
            'https://cdn.duckki.net/d0d633aa7c1a34ecb27353d93a8ed96e.webp',
            'https://cdn.duckki.net/39ae795050697e6fc4c3068dc9f856e1.webp',
            'https://cdn.duckki.net/4296fa50d95ff30808ae82bd12f9c854.webp',
          ]);
        }
      });

      test('novel chapter: prose paragraphs + empty page list', () async {
        final url = '${config.baseUrl}${site.novelReadPath}';
        final pages = await source.pages(url);
        expect(pages.imageUrls, isEmpty);
        final text = await source.novelText(url);
        expect(text, isNotNull);
        final paragraphs = text!.split('\n\n');
        expect(paragraphs, hasLength(4));
        for (final p in paragraphs) {
          expect(p.trim(), isNotEmpty);
        }
        if (config.id == 'pengi') {
          expect(paragraphs.first, '1 เริ่มจะหลงยัยตัวเล็กคนนี้เข้าให้แล้ว');
        } else {
          expect(paragraphs.first, 'เบื้องใต้ต้นโอ๊ก ตอนที่ 1');
          expect(paragraphs[1], startsWith('แม็กซิมิเลียน คาลิปส์'));
        }
      });

      test('a Cloudflare challenge page surfaces as cloudflare', () async {
        final cf = SafeHttp(
          rateLimiter: RateLimiter(seed: 1),
          fetcher: (uri, options) async => Response<List<int>>(
            requestOptions: RequestOptions(path: uri.toString()),
            statusCode: 200,
            data: utf8.encode(
                '<html><head><title>Just a moment...</title></head></html>'),
          ),
        );
        final blocked = NuxtshopSource(config, cf);
        await expectLater(
          blocked.latest(),
          throwsA(isA<SourceException>().having(
            (e) => e.kind,
            'kind',
            SourceErrorKind.cloudflare,
          )),
        );
      });
    });
  }

  test('detail record builder: fields, status mapping, 18+ tag', () {
    final detail = nuxtshopDetailFromRecord(
      {
        'title': 'จอมยุทธ์นอกคอกแห่งยุทธภพ',
        'title_england': 'The Misfit of the Martial World',
        'title_original': '-',
        'nsfw': 'nsfw',
        'type': 'manhwa',
        'status': 'completed',
        'synopsis': '<p>เรื่องย่อ</p>',
        'genre': ['murim', 'martial arts'],
        'cover_picture': 'https://cdn.duckki.net/x.webp',
      },
      const [],
      baseUrl: 'https://duckki.net',
    );
    expect(detail.title, 'จอมยุทธ์นอกคอกแห่งยุทธภพ');
    expect(detail.altTitles, ['The Misfit of the Martial World']);
    expect(detail.description, '<p>เรื่องย่อ</p>');
    expect(detail.tags, containsAll(['murim', 'martial arts', '18+']));
    expect(detail.type, 'manhwa');
    expect(detail.status, 'completed');
    expect(detail.coverUrl, 'https://cdn.duckki.net/x.webp');
  });
}
