import 'dart:io' as io;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:star_codex/core/foreground_guard.dart';
import 'package:star_codex/core/i18n/i18n.dart';
import 'package:star_codex/core/providers.dart';
import 'package:star_codex/core/utils/title_norm.dart';
import 'package:star_codex/data/dao/chapters_dao.dart';
import 'package:star_codex/data/dao/series_dao.dart';
import 'package:star_codex/ui/reader/paged_reader_screen.dart';

import 'helpers.dart';

/// A reader on screen raises the background-work guard and lowers it when
/// its route is gone; a parked job resumes after the settle
/// (ForegroundGuard, 2026-12-06 — reading right after opening the app
/// used to stutter while the startup sweeps ran).
Future<void> main() async {
  TestWidgetsFlutterBinding.ensureInitialized();
  await I18nService.load();

  final db = await openTestDb();
  final tmp = await io.Directory.systemTemp.createTemp('starcodex_fg_wt');

  final now = DateTime.now().millisecondsSinceEpoch;
  final seriesId = await SeriesDao(db).insert(Series(
    title: 'Guard QA',
    titleNorm: normalizeTitle('Guard QA'),
    type: 'manga',
    createdAt: now,
    updatedAt: now,
  ));
  await db.insert('series_sources', {
    'series_id': seriesId,
    'source_id': 'slow-manga',
    'source_url': 'https://www.slow-manga.net/qa/guard/',
    'fetched_at': now,
  });
  await ChaptersDao(db).upsert(Chapter(
    seriesId: seriesId,
    sourceId: 'slow-manga',
    number: 1,
    url: 'https://www.slow-manga.net/qa/guard/1',
    fetchedAt: now,
  ));
  final chapter = (await ChaptersDao(db).listForSeries(seriesId)).single;

  testWidgets('reader: guard up while on screen, down after the pop',
      (tester) async {
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform, (call) async => null);
    addTearDown(() => tester.binding.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, null));

    final guard = ForegroundGuard();
    await tester.pumpWidget(ProviderScope(
      overrides: [
        dbProvider.overrideWithValue(db),
        initialSettingsProvider.overrideWithValue(const {}),
        libraryDirProvider.overrideWithValue(tmp),
        sourcesProvider.overrideWith((ref) => SourcesController(const [])),
        foregroundGuardProvider.overrideWithValue(guard),
      ],
      child: MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => Navigator.of(context).push(MaterialPageRoute(
                builder: (_) => PagedReaderScreen(chapter: chapter),
              )),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    ));
    expect(guard.active, isFalse);

    await tester.tap(find.text('open'));
    await tester.pump(); // push starts — the reader's initState ran
    expect(guard.active, isTrue);

    // A startup sweep arriving now must park.
    var resumed = false;
    guard.waitForBackground().then((_) => resumed = true);
    expect(resumed, isFalse);

    tester.state<NavigatorState>(find.byType(Navigator)).pop();
    await tester.pump(); // exit transition starts
    await tester.pump(const Duration(milliseconds: 350)); // route disposed
    expect(guard.active, isFalse);
    expect(resumed, isFalse, reason: 'the backlog waits out the settle');

    await tester.pump(const Duration(seconds: 3));
    expect(resumed, isTrue);
    // (The test framework fails on a timer left pending at the end.)
  }, timeout: const Timeout(Duration(minutes: 1)));
}
