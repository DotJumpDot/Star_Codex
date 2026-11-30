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
import 'package:star_codex/data/dao/library_dao.dart';
import 'package:star_codex/data/dao/series_dao.dart';
import 'package:star_codex/ui/detail/detail_screen.dart';

import 'helpers.dart';

/// Primary-action label (user request 2026-11-30): a series the user has
/// never opened says "เริ่มอ่าน" (start), one already in progress says
/// "อ่านต่อ" (continue). The branch keys off
/// `SeriesDetailVm.lastReadChapterId` — the library row's last-read
/// chapter, null until a chapter is actually opened.

Future<void> main() async {
  TestWidgetsFlutterBinding.ensureInitialized();
  GoogleFonts.config.allowRuntimeFetching = false;
  await I18nService.load();

  final db = await openTestDb();
  final tmp = await io.Directory.systemTemp.createTemp('starcodex_start_wt');

  // Series A: three chapters, never opened (no library row at all).
  final neverReadId = await _seedSeries(db, 'never read');
  // Series B: same chapters, library row with chapter 2 as the last read
  // (and no progress row, so it is not completed → continue lands there).
  final readId = await _seedSeries(db, 'already read');
  final ch2 = (await ChaptersDao(db).listForSeries(readId))
      .firstWhere((c) => c.number == 2);
  await LibraryDao(db).add(readId, DateTime.now().millisecondsSinceEpoch);
  await LibraryDao(db)
      .markRead(readId, ch2.id!, DateTime.now().millisecondsSinceEpoch);

  // One widget test per file (shared font/asset caches hang a second one).
  testWidgets('never-read series starts, in-progress series continues',
      (tester) async {
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    Future<void> pump(int seriesId) async {
      await tester.pumpWidget(ProviderScope(
        overrides: [
          dbProvider.overrideWithValue(db),
          initialSettingsProvider.overrideWithValue(const {}),
          libraryDirProvider.overrideWithValue(tmp),
          sourcesProvider.overrideWith((ref) => SourcesController(const [])),
        ],
        child: MaterialApp(
          // Fresh state per series (initState posts the controller load).
          home: DetailScreen(key: ValueKey(seriesId), seriesId: seriesId),
        ),
      ));
      // controller.load reads through the ffi DB isolate (REAL async —
      // FakeAsync alone never completes it): drain, then pump the VM in.
      for (var i = 0; i < 3; i++) {
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 150)));
        await tester.pump();
      }
    }

    // Never opened → start, targeting the first unread chapter (Thai is
    // the default locale in tests).
    await pump(neverReadId);
    expect(find.text('เริ่มอ่าน ต.1'), findsOneWidget);
    expect(find.textContaining('อ่านต่อ'), findsNothing);

    // lastReadChapterId = chapter 2 (still unread) → continue at ch.2.
    await pump(readId);
    expect(find.text('อ่านต่อ ต.2'), findsOneWidget);
    expect(find.textContaining('เริ่มอ่าน'), findsNothing);
  }, timeout: const Timeout(Duration(minutes: 1)));
}

Future<int> _seedSeries(Database db, String title) async {
  final now = DateTime.now().millisecondsSinceEpoch;
  final seriesId = await SeriesDao(db).upsertByTitleNorm(Series(
    title: title,
    titleNorm: normalizeTitle(title),
    type: 'manga',
    origin: 'japan',
    status: 'ongoing',
    createdAt: now,
    updatedAt: now,
  ));
  await SeriesDao(db).upsertSource(SeriesSource(
    seriesId: seriesId,
    sourceId: 'slow-manga',
    sourceUrl: 'https://www.slow-manga.net/$seriesId/',
    lastChapterNumber: 3,
    fetchedAt: now,
  ));
  await ChaptersDao(db).upsertAll([
    for (final n in <double>[1, 2, 3])
      Chapter(
        seriesId: seriesId,
        sourceId: 'slow-manga',
        number: n,
        title: 'ตอนที่ $n',
        url: 'https://www.slow-manga.net/$seriesId/$n',
        uploadedAt: now - 86400000,
        fetchedAt: now,
      ),
  ]);
  return seriesId;
}
