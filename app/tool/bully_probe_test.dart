// LIVE probe for the rebuilt bully-manga.com adapter (dev tool, NOT part of
// the suite: `flutter test` only scans test/, so this file is never run
// implicitly).
//
//   cd app && flutter test tool/bully_probe_test.dart
//
// It drives the REAL adapter over the REAL network (dio lane, Windows/Dart)
// and prints the numbers the 2026-12-06 rewrite is judged by: feed tile
// count, search hits for "one piece", the One Piece chapter total (the
// server window is filled from the site's own total), a recent chapter's
// page count, and the magic bytes of ONE page image. Read-only; five
// requests total.
//
// ignore_for_file: avoid_print — a probe prints its report by design.

import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';

import 'package:star_codex/core/net/safe_http.dart';
import 'package:star_codex/data/sources/bully/bully_source.dart';

String? imageKind(Uint8List b) {
  if (b.length < 12) return null;
  String s(int start, int end) => String.fromCharCodes(b.sublist(start, end));
  if (b[0] == 0xFF && b[1] == 0xD8 && b[2] == 0xFF) return 'jpeg';
  if (b[0] == 0x89 && b[1] == 0x50 && b[2] == 0x4E && b[3] == 0x47) return 'png';
  if (s(0, 4) == 'RIFF' && s(8, 12) == 'WEBP') return 'webp';
  if (s(0, 4) == 'GIF8') return 'gif';
  return 'not-image:${s(0, 4)}';
}

const seriesUrl = 'https://bully-manga.com/one-piece';

void main() {
  test('bully live probe: feed → search → detail → pages → image',
      () async {
    final http = SafeHttp();
    final src = BullyMangaSource(http);

    final feed = await src.latest();
    print('LIVE bully feed tiles: ${feed.length}');
    if (feed.isNotEmpty) {
      print('LIVE bully feed first: ${feed.first.title} '
          '(${feed.first.type ?? '?'})');
    }

    final hits = await src.search('one piece');
    print('LIVE bully search "one piece": ${hits.length}');

    final detail = await src.detail(seriesUrl);
    print('LIVE bully chapters: ${detail.chapters.length} '
        '(first ${detail.chapters.first.number}, '
        'last ${detail.chapters.last.number}, '
        'type ${detail.type ?? '?'}, status ${detail.status ?? '?'})');
    // The header's exact "อัปเดต" time (2026-12-06): the newest chapter
    // must carry a real clock time, not the fetch moment.
    final newestAt = detail.chapters.last.uploadedAt;
    if (newestAt != null) {
      final ago = DateTime.now().millisecondsSinceEpoch - newestAt;
      print('LIVE bully newest chapter time: '
          '${DateTime.fromMillisecondsSinceEpoch(newestAt).toIso8601String()} '
          '(${(ago / 60000).round()} min before the probe)');
    } else {
      print('LIVE bully newest chapter time: NONE');
    }

    final chapter = detail.chapters.last; // newest chapter
    final pages = await src.pages(chapter.url);
    print('LIVE bully chapter ${chapter.number} pages: '
        '${pages.imageUrls.length}');

    if (pages.imageUrls.isNotEmpty) {
      final bytes = await http.getBytes(
        Uri.parse(pages.imageUrls.first),
        referer: src.imageReferer,
      );
      print('LIVE bully image: ${imageKind(bytes)} (${bytes.length}B)');
    }
  }, timeout: const Timeout(Duration(minutes: 3)));
}
