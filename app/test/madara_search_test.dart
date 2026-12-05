import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:html/parser.dart' as html_parser;
import 'package:star_codex/core/net/rate_limiter.dart';
import 'package:star_codex/core/net/safe_http.dart';
import 'package:star_codex/data/sources/madara/configs.dart';
import 'package:star_codex/data/sources/madara/madara_source.dart';

/// Search answers with SEARCH results only (user report 2026-12-06: a
/// search on the main feed "still shows the normal feed").
///
/// nano-manga 301s a search with no match to its homepage. The classic
/// parser used to take `.page-item-detail` rows too — the homepage's
/// latest grid — so every search without a nano hit injected ~20 of the
/// feed's own (dated) titles above the real hits.
void main() {
  final dir = '${Directory.current.path}\\test\\fixtures';
  String fixture(String name) =>
      File('$dir\\$name').readAsStringSync(encoding: utf8);

  SafeHttp serving(String Function(Uri uri) body) => SafeHttp(
        rateLimiter: RateLimiter(seed: 1),
        fetcher: (uri, options) async => Response<List<int>>(
          requestOptions: RequestOptions(path: uri.toString()),
          statusCode: 200,
          data: Uint8List.fromList(utf8.encode(body(uri))),
        ),
        delay: (_) async {},
      );

  /// nano-manga's own behavior, probed 2026-12-06: the search URL answers
  /// 301 → `/`, the homepage answers 200 with its latest grid.
  SafeHttp redirectingSearchToHome() => SafeHttp(
        rateLimiter: RateLimiter(seed: 1),
        fetcher: (uri, options) async {
          if (uri.queryParameters.containsKey('s')) {
            return Response(
              requestOptions: RequestOptions(path: uri.toString()),
              statusCode: 301,
              headers: Headers.fromMap({'location': ['/']}),
            );
          }
          return Response<List<int>>(
            requestOptions: RequestOptions(path: uri.toString()),
            statusCode: 200,
            data: Uint8List.fromList(utf8.encode(fixture('slow_tiles.html'))),
          );
        },
        delay: (_) async {},
      );

  group('classic layout — search rows only', () {
    final nano = madaraConfigs.firstWhere((c) => c.id == 'nano-manga');
    MadaraSource nanoServing() =>
        MadaraSource(nano, serving((_) => fixture('nano_series.html')));

    test('archive/homepage rows are the feed, never search hits', () {
      final body = fixture('nano_archive_rows.html');
      expect(nanoServing().parseClassicRows(body), isNotEmpty);
      expect(nanoServing().parseClassicSearchRows(body), isEmpty);
    });

    test('real search rows still parse, and only those', () {
      final body = fixture('lc_search_rows.html');
      final rows = nanoServing().parseClassicSearchRows(body);
      expect(rows, isNotEmpty);
      final doc = html_parser.parse(body);
      final searchLinks = doc
          .querySelectorAll('.c-tabs-item__content a[href]')
          .map((a) => a.attributes['href'])
          .whereType<String>()
          .toSet();
      for (final r in rows) {
        expect(searchLinks, contains(r.url));
      }
    });

    test('the classic FEED still reads its archive rows', () async {
      // search() leaving the shared parser must not take the feed with it.
      final nano = madaraConfigs.firstWhere((c) => c.id == 'nano-manga');
      final source = MadaraSource(
        nano,
        serving((uri) => uri.path.contains('/manga/')
            ? fixture('nano_archive_rows.html')
            : '<html><body>home</body></html>'),
      );
      final items = await source.latest();
      expect(items.map((s) => s.title), contains('Black Haze'));
      expect(items, hasLength(2));
    });
  });

  group('redirect guard', () {
    test('classic: a search sent to the homepage is empty', () async {
      final nano = madaraConfigs.firstWhere((c) => c.id == 'nano-manga');
      final rows = await MadaraSource(nano, redirectingSearchToHome())
          .search('no such title');
      expect(rows, isEmpty);
    });

    test('modern theme: same grid on home and search, still empty', () async {
      // slow_tiles.html carries the `.listupd .bsx` grid both pages use —
      // a selector cannot tell them apart, the final URL can.
      final slow = madaraConfigs.firstWhere((c) => c.id == 'slow-manga');
      final rows = await MadaraSource(slow, redirectingSearchToHome())
          .search('no such title');
      expect(rows, isEmpty);
    });

    test('a search answered on its own URL parses normally', () async {
      final slow = madaraConfigs.firstWhere((c) => c.id == 'slow-manga');
      final source = MadaraSource(
        slow,
        serving((uri) => fixture('slow_tiles.html')),
      );
      expect(await source.search('healing'), isNotEmpty);
    });
  });
}
