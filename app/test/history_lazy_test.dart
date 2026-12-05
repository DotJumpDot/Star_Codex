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
import 'package:star_codex/ui/library/history_list.dart';
import 'package:star_codex/ui/library/history_screen.dart';

import 'helpers.dart';

/// The History tab used to build every row eagerly (a non-builder
/// `ListView` over `recent()`, up to 500 rows, each starting a cover
/// lookup, rebuilt on each filter keystroke). It is now one
/// `CustomScrollView` + `SliverList.builder`; this pins that only a
/// window of tiles is built for 500 rows and that filtering still works.
/// One widget test per file (shared font cache hangs a second one).
Future<void> main() async {
  TestWidgetsFlutterBinding.ensureInitialized();
  GoogleFonts.config.allowRuntimeFetching = false;
  await I18nService.load();

  final db = await openTestDb();
  final tmp = await io.Directory.systemTemp.createTemp('starcodex_hist_lazy');
  await _seed(db);

  testWidgets('history: 500 rows build only a lazy window; filter matches',
      (tester) async {
    tester.view.physicalSize = const Size(1080, 2340);
    // 360×780 logical = a normal phone: ~10 tiles fit, so a 30-tile
    // ceiling cannot be met by a non-lazy list of 500.
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(ProviderScope(
      overrides: [
        dbProvider.overrideWithValue(db),
        initialSettingsProvider.overrideWithValue(const {}),
        libraryDirProvider.overrideWithValue(tmp),
        sourcesProvider.overrideWith((ref) => SourcesController(const [])),
      ],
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
    await _drain(tester);

    // Newest seed rows are series 0's 20 chapters — they must be on screen.
    expect(find.text('perf-hist-00'), findsWidgets);
    // The screen really loaded all 500 rows; only the painting is lazy.
    expect(tester.widget<HistoryList>(find.byType(HistoryList)).rows.length,
        500);

    final built = find.byType(ListTile, skipOffstage: false).evaluate().length;
    debugPrint('history lazy: ListTiles built for 500 rows = $built');
    expect(built, lessThanOrEqualTo(30),
        reason: 'SliverList must build only the visible window, not 500');
    expect(built, greaterThanOrEqualTo(1));

    // A filter keystroke still narrows to the matching series (20 rows).
    await tester.enterText(find.byType(TextField), 'perf-hist-24');
    await tester.pump();
    expect(find.text('perf-hist-24'), findsWidgets);
    expect(find.text('perf-hist-00'), findsNothing);
    expect(tester.widget<HistoryList>(find.byType(HistoryList)).rows.length,
        20);

    final filtered =
        find.byType(ListTile, skipOffstage: false).evaluate().length;
    debugPrint('history lazy: ListTiles built after filter = $filtered');
    expect(filtered, lessThanOrEqualTo(30));
  }, timeout: const Timeout(Duration(minutes: 1)));
}

/// Real async (the ffi DB isolate) only advances inside `runAsync`; pump
/// afterwards so the loaded rows reach the tree.
Future<void> _drain(WidgetTester tester, {int rounds = 8}) async {
  for (var i = 0; i < rounds; i++) {
    await tester
        .runAsync(() => Future<void>.delayed(const Duration(milliseconds: 120)));
    await tester.pump();
  }
}

/// 25 series × 20 completed chapters = 500 history rows, newest first.
Future<void> _seed(Database db) async {
  final now = DateTime.now().millisecondsSinceEpoch;
  final seriesDao = SeriesDao(db);
  final chapters = ChaptersDao(db);
  final history = HistoryDao(db);
  for (var s = 0; s < 25; s++) {
    final title = 'perf-hist-${s.toString().padLeft(2, '0')}';
    final seriesId = await seriesDao.insert(Series(
      title: title,
      titleNorm: normalizeTitle(title),
      type: 'manga',
      createdAt: now,
      updatedAt: now,
    ));
    for (var c = 1; c <= 20; c++) {
      final chapterId = await chapters.upsert(Chapter(
        seriesId: seriesId,
        sourceId: 'slow-manga',
        number: c.toDouble(),
        title: 'ตอนที่ $c',
        url: 'https://www.example.com/h/$s/$c',
        uploadedAt: now,
        fetchedAt: now,
      ));
      final ageMs = (s * 20 + (c - 1)) * 5 * 60 * 60 * 1000;
      await history.recordCompletion(chapterId, seriesId, now - ageMs);
    }
  }
}
