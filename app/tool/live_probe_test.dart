// LIVE probe for the 2026-12-03 sources (dev tool, NOT part of the suite:
// `flutter test` only scans test/, so this file is never run implicitly).
//
//   cd app && flutter test tool/live_probe_test.dart
//
// It drives the REAL adapters over the REAL network (dio lane, Windows/Dart)
// — the unit suites only replay captured fixtures. For every site it walks
// feed → detail → free chapter → pages, fetches ONE page image and checks
// the magic bytes, and prints one summary line per site. Read-only, free
// chapters only, non-adult entries only (adult rows are counted, never
// opened). Android-only lanes (cronet/webview) are NOT exercised here; a
// site that needs the WAF ladder may fail on Windows by design.

// ignore_for_file: avoid_print — a probe prints its report by design.

import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';

import 'package:star_codex/core/net/session_cookies.dart';
import 'package:star_codex/core/net/safe_http.dart';
import 'package:star_codex/data/sources/chaply/chaply_source.dart';
import 'package:star_codex/data/sources/kairew/kairew_source.dart';
import 'package:star_codex/data/sources/nuxtshop/configs.dart';
import 'package:star_codex/data/sources/nuxtshop/nuxtshop_source.dart';
import 'package:star_codex/data/sources/readrealm/readrealm_source.dart';
import 'package:star_codex/data/sources/readtoon/readtoon_source.dart';
import 'package:star_codex/data/sources/source_api.dart';
import 'package:star_codex/data/sources/webtoon/webtoon_source.dart';

String? imageKind(Uint8List b) {
  if (b.length < 12) return null;
  String s(int start, int end) => String.fromCharCodes(b.sublist(start, end));
  if (b[0] == 0xFF && b[1] == 0xD8 && b[2] == 0xFF) return 'jpeg';
  if (b[0] == 0x89 && b[1] == 0x50 && b[2] == 0x4E && b[3] == 0x47) return 'png';
  if (s(0, 4) == 'RIFF' && s(8, 12) == 'WEBP') return 'webp';
  if (s(0, 4) == 'GIF8') return 'gif';
  return s(0, 4).codeUnits.any((c) => c < 9 || c > 126) ? null : 'not-image:${s(0, 4)}';
}

/// feed → detail → newest free chapter → pages → one image.
/// Returns a one-line summary; throws on a real breakage.
Future<String> walk(Source source, SafeHttp http,
    {bool probePages = true}) async {
  final feed = await source.latest();
  if (feed.isEmpty) throw StateError('empty feed');
  final adult = feed.where((s) => s.isAdult).length;
  final first = feed.firstWhere((s) => !s.isAdult, orElse: () => feed.first);
  final detail = await source.detail(first.url);
  final line = StringBuffer(
      'feed=${feed.length} (18+=${adult}) chapters=${detail.chapters.length} '
      'type=${detail.type ?? '?'}');
  if (detail.chapters.isEmpty || !probePages) return line.toString();
  final chapter = detail.chapters.last; // newest free chapter
  final pages = await source.pages(chapter.url);
  if (pages.imageUrls.isEmpty) {
    final text = await source.novelText(chapter.url);
    line.write(' novel=${text?.length ?? 0}chars');
    return line.toString();
  }
  line.write(' pages=${pages.imageUrls.length}');
  final image = await http
      .getBytes(Uri.parse(pages.imageUrls.first),
          referer: source.imageReferer)
      .timeout(const Duration(seconds: 40));
  line.write(' image=${imageKind(image) ?? '?'}(${image.length}B)');
  return line.toString();
}

void main() {
  // Plain test() bodies (no widget binding): real HTTP is allowed.
  final http = SafeHttp();

  setUpAll(SessionCookies.clear);

  test('webtoon: feed → detail → pages → image (Referer rule)',
      () async {
    final src = WebtoonSource(http);
    final line = await walk(src, http);
    print('LIVE webtoon: $line');
  }, timeout: const Timeout(Duration(minutes: 6)));

  test('kairew: feed → detail → pages → image (session cookies)',
      () async {
    final src = KairewSource(http);
    try {
      final line = await walk(src, http);
      final jar = SessionCookies.of('kairew.com');
      print('LIVE kairew: $line cookies=${jar.keys.join('+')}');
    } finally {
      print('LIVE kairew jar after: ${SessionCookies.of('kairew.com').keys}');
    }
  }, timeout: const Timeout(Duration(minutes: 6)));

  test('readtoon: feed → detail → pages (AES) → image + adult listing',
      () async {
    final src = ReadtoonSource(http);
    final line = await walk(src, http);
    var adultGenre = 'n/a';
    try {
      final genres = await src.genres();
      final adult = genres.where((g) =>
          '${g.term} ${g.name}'.toLowerCase().contains('adult'));
      if (adult.isNotEmpty) {
        final rows = await src.browseGenre(adult.first.term);
        adultGenre = '${adult.first.term}->${rows.length}';
      }
    } on SourceException catch (e) {
      adultGenre = 'err:${e.kind.name}';
    }
    print('LIVE readtoon: $line adultGenre=$adultGenre '
        'cookie=${SessionCookies.of('readtoon.com')}');
  }, timeout: const Timeout(Duration(minutes: 6)));

  test('readrealm: feed → detail → pages → image', () async {
    final src = ReadrealmSource(http);
    final line = await walk(src, http);
    print('LIVE readrealm: $line');
  }, timeout: const Timeout(Duration(minutes: 8)));

  test('chaply: feed → detail → pages/novel → image', () async {
    final src = ChaplySource(http);
    final line = await walk(src, http);
    print('LIVE chaply: $line');
  }, timeout: const Timeout(Duration(minutes: 8)));

  test('pengi + duckki: feed (WAF ladder may be required)', () async {
    for (final config in nuxtshopConfigs) {
      final src = NuxtshopSource(config, http);
      try {
        final feed = await src.latest();
        print('LIVE ${config.id}: feed=${feed.length} '
            'first="${feed.isEmpty ? '' : feed.first.title}"');
      } on SourceException catch (e) {
        print('LIVE ${config.id}: FAILED ${e.kind.name} ${e.detail ?? ''}');
      }
    }
  }, timeout: const Timeout(Duration(minutes: 4)));
}
