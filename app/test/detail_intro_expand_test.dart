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
import 'package:star_codex/data/dao/tags_dao.dart';
import 'package:star_codex/ui/detail/chapter_list.dart';
import 'package:star_codex/ui/detail/detail_screen.dart';

import 'helpers.dart';

/// The intro panel is capped (user report 2026-12-06): with 30+ category
/// chips the expanded panel outgrew the screen inside the fixed header and
/// the chapter list below it was left with no height — no way to reach the
/// chapters. One widget test per file (shared font/asset caches).
Future<void> main() async {
  TestWidgetsFlutterBinding.ensureInitialized();
  GoogleFonts.config.allowRuntimeFetching = false;
  await I18nService.load();

  final db = await openTestDb();
  final tmp = await io.Directory.systemTemp.createTemp('starcodex_detail_intro');
  final seriesId = await _seed(db);

  testWidgets('detail: a 40-tag intro leaves the chapter list usable',
      (tester) async {
    // A phone-height logical screen (480×851). The bug is about height:
    // on the default tall test surface the header never crowds the list
    // out. Width is a little above a real phone because the test font
    // draws every glyph one em wide — action-row labels run twice their
    // real width.
    tester.view.physicalSize = const Size(1320, 2340);
    tester.view.devicePixelRatio = 2.75;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(ProviderScope(
      overrides: [
        dbProvider.overrideWithValue(db),
        initialSettingsProvider.overrideWithValue(const {}),
        libraryDirProvider.overrideWithValue(tmp),
        sourcesProvider.overrideWith((ref) => SourcesController(const [])),
      ],
      child: MaterialApp(home: DetailScreen(seriesId: seriesId)),
    ));
    // controller.load reads through the ffi DB isolate (real async).
    for (var i = 0; i < 3; i++) {
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 150)));
      await tester.pump();
    }

    final collapsed = tester.getSize(find.byType(ChapterList)).height;
    expect(collapsed, greaterThan(400));

    await tester.tap(find.text('เรื่องย่อ'));
    await tester.pumpAndSettle();

    // Open: the panel takes its share and NO more — the list keeps room.
    final open = tester.getSize(find.byType(ChapterList)).height;
    expect(open, lessThan(collapsed));
    expect(open, greaterThanOrEqualTo(160));

    // The last chapter is still reachable by scrolling the list.
    final scrollable = find
        .descendant(
          of: find.byType(ChapterList),
          matching: find.byType(Scrollable),
        )
        .first;
    await tester.scrollUntilVisible(
      find.text('ตอนที่ 40'),
      300,
      scrollable: scrollable,
    );
    expect(find.text('ตอนที่ 40'), findsOneWidget);

    // Drain the fire-and-forget writes (ffi isolate round-trips).
    await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 200)));
  }, timeout: const Timeout(Duration(minutes: 1)));
}

Future<int> _seed(Database db) async {
  final now = DateTime.now().millisecondsSinceEpoch;
  final seriesId = await SeriesDao(db).upsertByTitleNorm(Series(
    title: 'สาวน้อยจอมเวทย์',
    originalTitle: 'Magical Girl with Many Tags',
    titleNorm: normalizeTitle('Magical Girl with Many Tags'),
    type: 'manga',
    origin: 'japan',
    status: 'ongoing',
    description: List.filled(12, 'เรื่องราวของเด็กสาวที่ได้พบกับโลกกว้าง ').join(),
    createdAt: now,
    updatedAt: now,
  ));
  await SeriesDao(db).upsertSource(SeriesSource(
    seriesId: seriesId,
    sourceId: 'slow-manga',
    sourceUrl: 'https://www.slow-manga.net/many-tags/',
    lastChapterNumber: 40,
    fetchedAt: now,
  ));
  await TagsDao(db).setForSeries(seriesId, [
    for (var i = 1; i <= 40; i++) 'Tag $i',
  ]);
  await ChaptersDao(db).upsertAll([
    for (final n in <double>[for (var i = 1; i <= 40; i++) i.toDouble()])
      Chapter(
        seriesId: seriesId,
        sourceId: 'slow-manga',
        number: n,
        title: 'ตอนที่ ${n.toInt()}',
        url: 'https://www.slow-manga.net/many-tags/${n.toInt()}',
        uploadedAt: now - 86400000,
        fetchedAt: now,
      ),
  ]);
  return seriesId;
}
