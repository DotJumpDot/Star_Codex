// LIVE probe for the rebuilt oremanga.net adapter (dev tool, NOT part of the
// suite: `flutter test` only scans test/, so this file is never run
// implicitly).
//
//   cd app && flutter test tool/oremanga_probe_test.dart
//
// It drives the REAL adapter over the REAL network (dio lane, Windows/Dart)
// and prints the numbers the 2026-12-06 fix is judged by: the update-tile
// count, the reported series' chapter count (hidden chapters synthesized
// from the panel total), the page counts for chapters 5/10/15/20/35, and the
// magic bytes of one page image. Read-only, one request per step.
//
// ignore_for_file: avoid_print — a probe prints its report by design.

import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';

import 'package:star_codex/core/net/safe_http.dart';
import 'package:star_codex/data/sources/oremanga/oremanga_source.dart';

String? imageKind(Uint8List b) {
  if (b.length < 12) return null;
  String s(int start, int end) => String.fromCharCodes(b.sublist(start, end));
  if (b[0] == 0xFF && b[1] == 0xD8 && b[2] == 0xFF) return 'jpeg';
  if (b[0] == 0x89 && b[1] == 0x50 && b[2] == 0x4E && b[3] == 0x47) return 'png';
  if (s(0, 4) == 'RIFF' && s(8, 12) == 'WEBP') return 'webp';
  if (s(0, 4) == 'GIF8') return 'gif';
  return 'not-image:${s(0, 4)}';
}

const seriesUrl =
    'https://www.oremanga.net/manga/sister-in-law-of-the-heroine-in-a-childcare-novel';

void main() {
  test('oremanga live probe: feed → detail → chapters 5/10/15/20/35 → image',
      () async {
    final http = SafeHttp();
    final src = OremangaSource(http);

    final feed = await src.latest();
    print('LIVE oremanga feed tiles: ${feed.length}');
    if (feed.isNotEmpty) {
      print('LIVE oremanga feed first: ${feed.first.title} '
          '(${feed.first.type ?? '?'})');
    }

    final detail = await src.detail(seriesUrl);
    print('LIVE oremanga chapters: ${detail.chapters.length} '
        '(first ${detail.chapters.first.number}, '
        'last ${detail.chapters.last.number}, '
        'type ${detail.type ?? '?'}, status ${detail.status ?? '?'})');

    for (final n in [5, 10, 15, 20, 35]) {
      final chapter =
          detail.chapters.firstWhere((c) => c.number == n.toDouble());
      final pages = await src.pages(chapter.url);
      print('LIVE oremanga ch$n pages: ${pages.imageUrls.length}');
      if (n == 5) {
        final bytes = await http.getBytes(
          Uri.parse(pages.imageUrls.first),
          referer: src.imageReferer,
        );
        print('LIVE oremanga image: ${imageKind(bytes)} (${bytes.length}B)');
      }
    }
  }, timeout: const Timeout(Duration(minutes: 3)));
}
