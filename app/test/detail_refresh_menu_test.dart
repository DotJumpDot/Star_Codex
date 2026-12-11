import 'dart:io' as io;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:sqflite/sqflite.dart' show Database;

import 'package:star_codex/core/i18n/i18n.dart';
import 'package:star_codex/core/providers.dart';
import 'package:star_codex/core/utils/title_norm.dart';
import 'package:star_codex/data/dao/chapters_dao.dart';
import 'package:star_codex/data/dao/series_dao.dart';
import 'package:star_codex/data/sources/source_api.dart';
import 'package:star_codex/ui/detail/detail_screen.dart';

import 'fake_source.dart';
import 'helpers.dart';

/// Detail ⋯ menu → รีเฟรช (user request 2026-12-11): the page keeps a
/// link cached for 12 h, so a chapter that just landed on the feed was
/// missing here with no way to re-fetch it.
Future<void> main() async {
  TestWidgetsFlutterBinding.ensureInitialized();
  GoogleFonts.config.allowRuntimeFetching = false;
  await I18nService.load();

  final db = await openTestDb();
  final tmp = await io.Directory.systemTemp.createTemp('starcodex_drm_wt');
  await _seed(db); // series id 1, chapters 1–2

  final fake = FakeSource(
    // Must be a SEEDED source id — series_sources.source_id FKs the
    // seeded `sources` table (test-only constraint; real ids always are).
    'slow-manga',
    details: {
      'https://www.slow-manga.net/nano/': const SourceSeriesDetail(
        title: 'นาโน แมชชีน',
        chapters: [
          SourceChapter(
              url: 'https://www.slow-manga.net/nano/1',
              title: 'ตอนที่ 1',
              number: 1),
          SourceChapter(
              url: 'https://www.slow-manga.net/nano/2',
              title: 'ตอนที่ 2',
              number: 2),
          SourceChapter(
              url: 'https://www.slow-manga.net/nano/3',
              title: 'ตอนที่ 3',
              number: 3),
        ],
      ),
    },
  );

  // One widget test per file (shared font/asset caches hang a second one).
  testWidgets('detail ⋯ → รีเฟรช force-fetches a fresh link', (tester) async {
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(ProviderScope(
      overrides: [
        dbProvider.overrideWithValue(db),
        initialSettingsProvider.overrideWithValue(const {}),
        libraryDirProvider.overrideWithValue(tmp),
        sourcesProvider.overrideWith((ref) => SourcesController([fake])),
      ],
      child: const MaterialApp(home: DetailScreen(seriesId: 1)),
    ));
    // load() reads through the ffi DB isolate (REAL async) — drain, then
    // pump the VM in.
    for (var i = 0; i < 4; i++) {
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 200)));
      await tester.pump();
    }

    // The link is fresh, so load() did NOT fetch; chapter 3 is missing.
    expect(fake.detailCalls, 0);
    expect(find.textContaining('ตอนที่ 1'), findsWidgets);
    expect(find.textContaining('ตอนที่ 3'), findsNothing);

    // Open the ⋯ menu and tap รีเฟรช.
    await tester.tap(find.byIcon(Icons.more_vert));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('รีเฟรช'), findsOneWidget);
    await tester.tap(find.text('รีเฟรช'));
    // The refresh fetches + writes through the ffi DB isolate (REAL async)
    // and only then re-emits the VM and shows the snackbar.
    for (var i = 0; i < 6; i++) {
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 200)));
      await tester.pump();
    }

    expect(fake.detailCalls, 1, reason: 'refresh bypasses the 12 h TTL');
    expect(find.textContaining('ตอนที่ 3'), findsWidgets);
    expect(find.text('อัปเดตข้อมูลแล้ว'), findsOneWidget);
  }, timeout: const Timeout(Duration(minutes: 1)));
}

Future<void> _seed(Database db) async {
  final now = DateTime.now().millisecondsSinceEpoch;
  final seriesId = await SeriesDao(db).upsertByTitleNorm(Series(
    title: 'นาโน แมชชีน',
    originalTitle: 'Nano Machine',
    titleNorm: normalizeTitle('Nano Machine'),
    type: 'manhwa',
    origin: 'korea',
    status: 'ongoing',
    description: 'desc',
    createdAt: now,
    updatedAt: now,
  ));
  await SeriesDao(db).upsertSource(SeriesSource(
    seriesId: seriesId,
    sourceId: 'slow-manga',
    sourceUrl: 'https://www.slow-manga.net/nano/',
    lastChapterNumber: 2,
    fetchedAt: now, // FRESH: the 12 h detail cache must not refetch it
  ));
  await ChaptersDao(db).upsertAll([
    for (final n in <double>[1, 2])
      Chapter(
        seriesId: seriesId,
        sourceId: 'slow-manga',
        number: n,
        title: 'ตอนที่ $n',
        url: 'https://www.slow-manga.net/nano/$n',
        uploadedAt: now - 86400000,
        fetchedAt: now,
      ),
  ]);
}
