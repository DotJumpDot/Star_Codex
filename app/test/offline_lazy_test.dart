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
import 'package:star_codex/data/dao/series_dao.dart';
import 'package:star_codex/ui/downloads/offline_screen.dart';
import 'package:star_codex/ui/downloads/offline_series_tile.dart';

import 'helpers.dart';

/// The Offline tab used to build one ready-series row per ready series
/// (a non-builder `ListView`) and the chapter picker built one
/// `CheckboxListTile` per chapter, every time. Both are builder lists now;
/// this pins that only a window is built for 100 ready series and 300
/// chapters, and that a checkbox toggle still updates the delete button.
/// The per-series actions live in the row's ⋯ menu since 2026-12-27.
/// One widget test per file (shared font cache hangs a second one).
Future<void> main() async {
  TestWidgetsFlutterBinding.ensureInitialized();
  GoogleFonts.config.allowRuntimeFetching = false;
  await I18nService.load();

  final db = await openTestDb();
  final tmp = await io.Directory.systemTemp.createTemp('starcodex_off_lazy');
  final bigSeriesId = await _seed(db);

  testWidgets('offline: lazy ready list and chapter picker build a window',
      (tester) async {
    // 800×900: the expanded tile's two Thai action buttons must stay on
    // one line — under the default test font they overflow a 360-wide
    // phone viewport (a layout issue, not a list one). The 25/30-tile
    // ceilings still only pass if both lists build their visible window.
    tester.view.physicalSize = const Size(800, 900);
    tester.view.devicePixelRatio = 1.0;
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
        home: const OfflineScreen(),
      ),
    ));
    await _drain(tester);

    // The screen really sees all 100 groups / 300 chapters; only the
    // painting is lazy.
    final readyCount = await tester.runAsync(() async {
      final rows = await db.rawQuery('''
        SELECT COUNT(DISTINCT c.series_id) AS n
        FROM downloads d
        JOIN chapters c ON c.id = d.chapter_id
        JOIN chapter_pages cp ON cp.chapter_id = c.id
          AND cp.content_hash IS NOT NULL
        JOIN blobs b ON b.hash = cp.content_hash
        WHERE d.state = 'done'
      ''');
      return rows.first['n'] as int;
    });
    expect(readyCount, 100);
    final bigChapters = await tester.runAsync(() async {
      final rows = await db.query('chapters',
          where: 'series_id = ?', whereArgs: [bigSeriesId]);
      return rows.length;
    });
    expect(bigChapters, 300);

    final tiles =
        find.byType(OfflineSeriesTile, skipOffstage: false).evaluate();
    debugPrint(
        'offline lazy: OfflineSeriesTiles built for 100 ready series = ${tiles.length}');
    expect(tiles, isNotEmpty);
    expect(tiles.length, lessThanOrEqualTo(25),
        reason: 'only the visible slice of ready series may be built');

    // The 300-chapter series' ⋯ menu → per-chapter delete picker. (The
    // row itself OPENS THE TITLE now, 2026-12-27 — it no longer expands.)
    await tester.scrollUntilVisible(
      find.text('big-offline-series'),
      300,
      scrollable: find.byType(Scrollable).first,
      maxScrolls: 200,
    );
    final menuButton = find.byKey(ValueKey('offline-menu-$bigSeriesId'));
    await tester.ensureVisible(menuButton);
    await tester.pump();
    await tester.tap(menuButton);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    await tester.tap(find.text('เลือกลบบางตอน'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    await _drain(tester);
    await tester.pump(const Duration(milliseconds: 350));

    final boxes =
        find.byType(CheckboxListTile, skipOffstage: false).evaluate();
    debugPrint(
        'offline lazy: CheckboxListTiles built for 300 chapters = ${boxes.length}');
    expect(boxes, isNotEmpty);
    expect(boxes.length, lessThanOrEqualTo(30),
        reason: 'the picker must build only the visible chapters');

    // Toggling still updates the count on the delete button.
    await tester.tap(find.byType(CheckboxListTile).first);
    await tester.pump();
    expect(find.text('ลบ 1 ตอน'), findsOneWidget);
  }, timeout: const Timeout(Duration(minutes: 1)));
}

/// Real async (the ffi DB isolate) only advances inside `runAsync`; pump
/// afterwards so the loaded data reaches the tree.
Future<void> _drain(WidgetTester tester, {int rounds = 8}) async {
  for (var i = 0; i < rounds; i++) {
    await tester
        .runAsync(() => Future<void>.delayed(const Duration(milliseconds: 120)));
    await tester.pump();
  }
}

/// 100 ready-offline series — one with 300 chapters, 99 with one — each
/// chapter carrying the page + blob + done download the truthfulness
/// query joins on. Returns the 300-chapter series id.
Future<int> _seed(Database db) async {
  final now = DateTime.now().millisecondsSinceEpoch;
  final seriesDao = SeriesDao(db);
  final chapters = ChaptersDao(db);
  final batch = db.batch();

  Future<int> addSeries(String title, int chapterCount) async {
    final seriesId = await seriesDao.insert(Series(
      title: title,
      titleNorm: normalizeTitle(title),
      type: 'manga',
      createdAt: now,
      updatedAt: now,
    ));
    for (var c = 1; c <= chapterCount; c++) {
      final chapterId = await chapters.upsert(Chapter(
        seriesId: seriesId,
        sourceId: 'slow-manga',
        number: c.toDouble(),
        title: 'ตอนที่ $c',
        url: 'https://www.example.com/o/$seriesId/$c',
        uploadedAt: now,
        fetchedAt: now,
      ));
      final hash = 'blob-$chapterId';
      batch.insert('chapter_pages', {
        'chapter_id': chapterId,
        'idx': 0,
        'url': 'https://www.example.com/p/$chapterId',
        'content_hash': hash,
      });
      batch.insert('blobs', {
        'hash': hash,
        'path': 'blobs/$chapterId',
        'bytes': 1024,
        'is_pinned': 0,
        'last_access': now,
      });
      batch.insert('downloads', {
        'chapter_id': chapterId,
        'state': 'done',
        'priority': 0,
        'created_at': now,
      });
    }
    return seriesId;
  }

  final bigSeriesId = await addSeries('big-offline-series', 300);
  for (var i = 0; i < 99; i++) {
    await addSeries('perf-offline-${i.toString().padLeft(2, '0')}', 1);
  }
  await batch.commit(noResult: true);
  return bigSeriesId;
}
