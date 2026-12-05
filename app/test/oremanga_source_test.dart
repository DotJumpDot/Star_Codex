import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:star_codex/core/net/rate_limiter.dart';
import 'package:star_codex/core/net/safe_http.dart';
import 'package:star_codex/data/sources/oremanga/oremanga_source.dart';
import 'package:star_codex/data/sources/source_api.dart';

/// Oremanga adapter against fixtures trimmed from the REBUILT Next.js site
/// (probed live 2026-12-06): `/manga/<slug>` series, `/latest/page/N` feed,
/// `/api/v1/search?q=` hits, and the chapter page's RSC flight payload.
/// Everything runs offline through the injectable SafeHttp fetcher; the
/// recorded request URIs pin the wire format.
String fixture(String name) =>
    File('test/fixtures/$name').readAsStringSync(encoding: utf8);

const seriesUrl =
    'https://www.oremanga.net/manga/sister-in-law-of-the-heroine-in-a-childcare-novel';

SafeHttp httpServing(String body, {List<Uri>? calls}) => SafeHttp(
      rateLimiter: RateLimiter(seed: 1),
      delay: (_) async {},
      fetcher: (uri, options) async {
        calls?.add(uri);
        return Response<List<int>>(
          requestOptions: RequestOptions(path: uri.toString()),
          statusCode: 200,
          data: utf8.encode(body),
        );
      },
    );

void main() {
  group('feed tiles', () {
    test('updates tile: url/title/cover/type/hint/absolute stamp', () {
      final items =
          parseOremangaUpdateTiles(fixture('oremanga_v2_home.html'));
      expect(items.length, 2);
      final first = items.first;
      expect(
          first.url,
          'https://www.oremanga.net/manga/'
          'oshi-ni-sasageru-dungeon-gourmet-saikyou-tansakusha-vtuber-ni-naru');
      expect(first.title,
          'Oshi ni Sasageru Dungeon Gourmet ~Saikyou Tansakusha VTuber ni Naru~');
      // The Next image optimizer wrapper is unwrapped to the media URL.
      expect(
          first.coverUrl,
          'https://www.oremanga.net/media/series/'
          'fb66dc17-b762-43b7-bbac-fa786caddf34/cover-883d0764.webp');
      expect(first.type, 'manga');
      expect(first.chapterCountHint, 4); // "ตอน 4.5"
      expect(
          DateTime.fromMillisecondsSinceEpoch(first.lastUpdatedMs!)
              .toUtc()
              .toIso8601String(),
          '2026-12-05T18:05:09.717Z');
      expect(items[1].type, 'manhua'); // มังฮัว badge
      expect(items[1].chapterCountHint, 944);
    });

    test('recent stamps carry the tile <time dateTime>', () {
      final stamps =
          parseOremangaRecentStamps(fixture('oremanga_v2_home.html'));
      expect(stamps.length, 2);
      expect(stamps.first.stampMs,
          DateTime.utc(2026, 12, 5, 18, 5, 9, 717).millisecondsSinceEpoch);
      expect(stamps.first.url, startsWith('https://www.oremanga.net/manga/'));
      expect(stamps.first.chapterCountHint, 4);
    });

    test('genre menu from /genre/ anchors, deduped by term', () {
      final genres = parseOremangaGenres(fixture('oremanga_v2_home.html'));
      expect(genres.map((g) => g.term),
          containsAll(['action', 'fantasy', 'manhwa']));
      expect(genres.firstWhere((g) => g.term == 'fantasy').name, 'Fantasy');
    });
  });

  group('genre cards', () {
    test('h3 title, cover, and the site 18+ badge', () {
      final cards = parseOremangaCards(fixture('oremanga_v2_genre.html'));
      expect(cards.length, 2);
      expect(cards.first.url,
          'https://www.oremanga.net/manga/'
          'drawing-saikyou-mangaka-wa-oekaki-skill-de-isekai-musou-suru');
      expect(cards.first.title,
          'Drawing: Saikyou Mangaka Wa Oekaki Skill De Isekai Musou Suru!');
      expect(cards.first.isAdult, isTrue);
      expect(cards[1].url, 'https://www.oremanga.net/manga/op');
      expect(cards[1].isAdult, isFalse);
    });
  });

  group('search hits', () {
    test('JSON endpoint rows: url/title/type/rating/latest/newest stamp', () {
      final hits =
          parseOremangaSearchJson(fixture('oremanga_v2_search.json'));
      expect(hits.length, 2);
      expect(hits.first.url, seriesUrl);
      expect(hits.first.type, 'manhwa');
      expect(hits.first.isAdult, isFalse); // contentRating "all"
      expect(hits.first.chapterCountHint, 39);
      expect(hits.first.coverUrl,
          startsWith('https://www.oremanga.net/media/series/'));
      expect(hits[1].isAdult, isTrue); // contentRating "18"
    });

    test('a non-JSON body is an empty result, not a crash', () {
      expect(parseOremangaSearchJson('<html>Just a moment…</html>'), isEmpty);
    });
  });

  group('detail', () {
    final d = parseOremangaDetail(
        fixture('oremanga_v2_series.html'), seriesUrl);

    test('title/type/status/tags/cover (empty synopsis stays null)', () {
      expect(d.title, 'Sister-in-Law of the Heroine in a Childcare Novel');
      expect(d.type, 'manhwa');
      expect(d.status, 'ongoing');
      expect(d.tags, containsAll(['Manga', 'Fantasy', 'Romance', 'Drama']));
      expect(d.tags, isNot(contains('ล่าสุด'))); // the panel sort button
      expect(
          d.coverUrl,
          'https://www.oremanga.net/media/series/'
          '330eb81e-5cab-4a24-812f-ae073c19e099/cover-9fc2fb78.webp');
      expect(d.description, isNull);
    });

    test('the panel total synthesizes the hidden chapters (39)', () {
      expect(d.chapters.length, 39);
      expect(d.chapters.first.number, 1);
      expect(d.chapters.last.number, 39);
      for (var i = 1; i < d.chapters.length; i++) {
        expect(d.chapters[i].number,
            greaterThan(d.chapters[i - 1].number));
      }
      final listed = d.chapters.firstWhere((c) => c.number == 10);
      expect(listed.url, '$seriesUrl/chapter-10');
      expect(listed.uploadedAt, isNotNull);
      final hidden = d.chapters.firstWhere((c) => c.number == 8);
      expect(hidden.url, '$seriesUrl/chapter-8');
      expect(hidden.title, 'ตอนที่ 8');
      expect(hidden.uploadedAt, isNull);
    });

    test('no title → SourceException(parse)', () {
      expect(
          () => parseOremangaDetail('<html></html>', seriesUrl),
          throwsA(isA<SourceException>()
              .having((e) => e.kind, 'kind', SourceErrorKind.parse)));
    });
  });

  group('chapter pages', () {
    test('flight payload split across chunks: 52 ordered URLs', () {
      final urls = parseOremangaPages(fixture('oremanga_v2_chapter.html'));
      expect(urls.length, 52);
      expect(urls.first,
          'https://img.oremanga.net/2026/09/d3/TSXEZBH4VM-1789107939.jpg');
      expect(urls.last,
          'https://img.oremanga.net/2026/09/ed/M6O3T9Q7LR-1789108019.jpg');
      expect(urls.toSet().length, 52);
      expect(urls.every((u) => u.startsWith('https://img.oremanga.net/')),
          isTrue);
    });

    test('a puzzle page is skipped, the rest stay ordered', () {
      final urls =
          parseOremangaPages(fixture('oremanga_v2_chapter_puzzle.html'));
      expect(urls, [
        'https://img.oremanga.net/2026/09/00/AAA-1789108425.jpg',
        'https://img.oremanga.net/2026/09/02/CCC-1789108427.jpg',
      ]);
    });

    test('no payload → the rendered <img data-pg> fallback', () {
      final urls =
          parseOremangaPages(fixture('oremanga_v2_chapter_img.html'));
      expect(urls, [
        'https://img.oremanga.net/2026/09/03/DDD-1789108004.jpg',
        'https://img.oremanga.net/2026/09/04/EEE-1789108005.jpg',
      ]);
    });

    test('nothing at all → empty list', () {
      expect(parseOremangaPages('<html><body><p>none</p></body></html>'),
          isEmpty);
    });
  });

  group('OremangaSource', () {
    test('legacy chapter URLs rewrite to /manga/<slug>/chapter-<n>', () {
      expect(
          oremangaLegacyChapterUrl('https://www.oremanga.net/'
              'the-lazy-prince-becomes-a-genius/'
              '160-the-lazy-prince-becomes-a-genius/'),
          'https://www.oremanga.net/manga/'
          'the-lazy-prince-becomes-a-genius/chapter-160');
      expect(
          oremangaLegacyChapterUrl('https://www.oremanga.net/'
              'some-series/4.5-some-series/'),
          'https://www.oremanga.net/manga/some-series/chapter-4.5');
      const current = 'https://www.oremanga.net/manga/x/chapter-5';
      expect(oremangaLegacyChapterUrl(current), current);
      const other = 'https://www.oremanga.net/foo/bar/';
      expect(oremangaLegacyChapterUrl(other), other);
    });

    test('pages() requests the rewritten URL for a stored legacy row', () async {
      final calls = <Uri>[];
      final source =
          OremangaSource(httpServing(fixture('oremanga_v2_chapter.html'),
              calls: calls));
      final pages = await source.pages('https://www.oremanga.net/'
          'sister-in-law-of-the-heroine-in-a-childcare-novel/'
          '5-sister-in-law-of-the-heroine-in-a-childcare-novel/');
      expect(calls.single.toString(), '$seriesUrl/chapter-5');
      expect(pages.imageUrls.length, 52);
    });

    test('a paid chapter throws parse instead of reading the preview', () async {
      // The gate lives inside the escaped flight string, so flip it there.
      final body = fixture('oremanga_v2_chapter_puzzle.html').replaceFirst(
          r'\"access\":\"free\"', r'\"access\":\"paid\"');
      final source = OremangaSource(httpServing(body));
      await expectLater(
          source.pages('$seriesUrl/chapter-1'),
          throwsA(isA<SourceException>()
              .having((e) => e.kind, 'kind', SourceErrorKind.parse)));
    });

    test('a chapter page with no page list throws parse', () async {
      final source =
          OremangaSource(httpServing('<html><body>none</body></html>'));
      await expectLater(
          source.pages('$seriesUrl/chapter-2'),
          throwsA(isA<SourceException>()
              .having((e) => e.kind, 'kind', SourceErrorKind.parse)));
    });

    test('latest pages the site listing (/latest, /latest/page/N)', () async {
      final calls = <Uri>[];
      final source =
          OremangaSource(httpServing(fixture('oremanga_v2_home.html'),
              calls: calls));
      final first = await source.latest();
      final second = await source.latest(page: 2);
      expect(calls[0].toString(), 'https://www.oremanga.net/latest');
      expect(calls[1].toString(), 'https://www.oremanga.net/latest/page/2');
      expect(first.length, 2);
      expect(second.length, 2);
    });

    test('search uses the JSON endpoint and forwards the page', () async {
      final calls = <Uri>[];
      final source =
          OremangaSource(httpServing(fixture('oremanga_v2_search.json'),
              calls: calls));
      final hits = await source.search('Childcare');
      expect(calls.single.path, '/api/v1/search');
      expect(calls.single.queryParameters['q'], 'Childcare');
      expect(calls.single.queryParameters.containsKey('page'), isFalse);
      expect(hits.length, 2);
      await source.search('Childcare', page: 2);
      expect(calls.last.queryParameters['page'], '2');
    });
  });
}
