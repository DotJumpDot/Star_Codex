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
import 'package:star_codex/ui/detail/detail_screen.dart';
import 'package:star_codex/ui/downloads/offline_screen.dart';

import 'helpers.dart';

/// A downloaded series on the Offline tab OPENS ITS TITLE (user request
/// 2026-12-27): the row used to be a dead-end expander that only showed
/// two delete buttons.
/// One widget test per file (shared font cache hangs a second one).
Future<void> main() async {
  TestWidgetsFlutterBinding.ensureInitialized();
  GoogleFonts.config.allowRuntimeFetching = false;
  await I18nService.load();

  final db = await openTestDb();
  final tmp = await io.Directory.systemTemp.createTemp('starcodex_off_open');
  await _seed(db);

  testWidgets('offline: tapping a downloaded series opens its detail page',
      (tester) async {
    tester.view.physicalSize = const Size(800, 1200);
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

    // The ready list shows the downloaded series; no detail page yet.
    expect(find.text('offline-open-series'), findsOneWidget);
    expect(find.byType(DetailScreen), findsNothing);

    await tester.tap(find.text('offline-open-series'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.byType(DetailScreen), findsOneWidget,
        reason: 'a downloaded series must jump to its title');
    // Let the detail load (ffi DB isolate) settle before teardown.
    await _drain(tester);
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

/// One ready-offline series: a chapter with the page + blob + done
/// download the truthfulness query joins on.
Future<void> _seed(Database db) async {
  final now = DateTime.now().millisecondsSinceEpoch;
  final seriesId = await SeriesDao(db).insert(Series(
    title: 'offline-open-series',
    titleNorm: normalizeTitle('offline-open-series'),
    type: 'manga',
    createdAt: now,
    updatedAt: now,
  ));
  // Every real series carries its source link — the detail page reads
  // `links.first` (primary link); without it the fixture would not be a
  // series the app can actually open.
  await SeriesDao(db).upsertSource(SeriesSource(
    seriesId: seriesId,
    sourceId: 'slow-manga',
    sourceUrl: 'https://www.example.com/o/',
    lastChapterNumber: 1,
    fetchedAt: now,
  ));
  final chapterId = await ChaptersDao(db).upsert(Chapter(
    seriesId: seriesId,
    sourceId: 'slow-manga',
    number: 1,
    title: 'ตอนที่ 1',
    url: 'https://www.example.com/o/1',
    uploadedAt: now,
    fetchedAt: now,
  ));
  final batch = db.batch();
  batch.insert('chapter_pages', {
    'chapter_id': chapterId,
    'idx': 0,
    'url': 'https://www.example.com/p/$chapterId',
    'content_hash': 'blob-$chapterId',
  });
  batch.insert('blobs', {
    'hash': 'blob-$chapterId',
    'path': 'blobs/$chapterId',
    'bytes': 1024,
    'is_pinned': 1,
    'last_access': now,
  });
  batch.insert('downloads', {
    'chapter_id': chapterId,
    'state': 'done',
    'priority': 0,
    'created_at': now,
  });
  await batch.commit(noResult: true);
}
