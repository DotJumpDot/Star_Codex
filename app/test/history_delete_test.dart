import 'dart:io' as io;

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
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
import 'package:star_codex/ui/library/history_screen.dart';

import 'helpers.dart';

/// History row delete (fix 2026-11-30): the tile deleted the DB row but the
/// screen never reloaded, so the deleted entry stayed painted until the next
/// tab re-entry. `_HistoryTile.onChanged` now pings `_reload`. One widget
/// test per file (shared font cache hangs a second one).
Future<void> main() async {
  TestWidgetsFlutterBinding.ensureInitialized();
  GoogleFonts.config.allowRuntimeFetching = false;
  await I18nService.load();

  final db = await openTestDb();
  final tmp = await io.Directory.systemTemp.createTemp('starcodex_hist_wt');
  await _seed(db);

  testWidgets('history: confirmed row delete removes the tile',
      (tester) async {
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(ProviderScope(
      overrides: [
        dbProvider.overrideWithValue(db),
        initialSettingsProvider.overrideWithValue(const {}),
        libraryDirProvider.overrideWithValue(tmp),
        sourcesProvider.overrideWith((ref) => SourcesController(const [])),
      ],
      // Mirror app.dart's localization setup: intl's 'th' date symbols are
      // initialized by the GlobalMaterialLocalizations delegate. Without
      // it the tiles' DateFormat throws LocaleDataException.
      child: MaterialApp(
        locale: const Locale('th'),
        supportedLocales: const [Locale('th'), Locale('en')],
        localizationsDelegates: const [
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        home: const HistoryScreen(),
      ),
    ));
    // _reload runs through the ffi DB isolate (REAL async): drain.
    for (var i = 0; i < 4; i++) {
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 150)));
      await tester.pump();
    }
    expect(find.text('ทดสอบประวัติ'), findsOneWidget);

    // Cancel keeps the row.
    await tester.longPress(find.text('ทดสอบประวัติ'));
    await tester.pumpAndSettle();
    expect(find.text('ลบจากประวัติ'), findsOneWidget);
    await tester.tap(find.widgetWithText(TextButton, 'ยกเลิก'));
    await tester.pumpAndSettle();
    expect(find.text('ทดสอบประวัติ'), findsOneWidget);

    // Confirm deletes the DB row AND reloads the list.
    await tester.longPress(find.text('ทดสอบประวัติ'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'ลบ'));
    await tester.pumpAndSettle();
    for (var i = 0; i < 4; i++) {
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 150)));
      await tester.pump();
    }
    expect(find.text('ทดสอบประวัติ'), findsNothing);
  }, timeout: const Timeout(Duration(minutes: 1)));
}

Future<void> _seed(Database db) async {
  final now = DateTime.now().millisecondsSinceEpoch;
  final seriesId = await SeriesDao(db).insert(Series(
    title: 'ทดสอบประวัติ',
    titleNorm: normalizeTitle('ทดสอบประวัติ'),
    type: 'manga',
    createdAt: now,
    updatedAt: now,
  ));
  final chapters = ChaptersDao(db);
  final chapterId = await chapters.upsert(Chapter(
    seriesId: seriesId,
    sourceId: 'slow-manga',
    number: 1,
    title: 'ตอนที่ 1',
    url: 'https://www.slow-manga.net/h/1',
    uploadedAt: now - 1000,
    fetchedAt: now,
  ));
  await HistoryDao(db).recordCompletion(chapterId, seriesId, now);
}
