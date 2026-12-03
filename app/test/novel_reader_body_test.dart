import 'dart:io' as io;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';

import 'package:star_codex/core/i18n/i18n.dart';
import 'package:star_codex/core/net/rate_limiter.dart';
import 'package:star_codex/core/net/safe_http.dart';
import 'package:star_codex/core/providers.dart';
import 'package:star_codex/core/settings_provider.dart';
import 'package:star_codex/data/dao/blobs_dao.dart';
import 'package:star_codex/data/dao/chapters_dao.dart';
import 'package:star_codex/data/dao/series_dao.dart';
import 'package:star_codex/data/repo/reader_repo.dart';
import 'package:star_codex/data/storage/blob_store.dart';
import 'package:star_codex/data/storage/image_pipeline.dart';
import 'package:star_codex/ui/reader/novel_reader_screen.dart';

import 'fake_source.dart';
import 'helpers.dart';

/// The novel body is CACHED: a scroll percent tick must not rebuild (and
/// therefore not re-lay-out) the paragraph column, while a style change
/// must (2026-12-04 perf batch).
Future<void> main() async {
  TestWidgetsFlutterBinding.ensureInitialized();
  GoogleFonts.config.allowRuntimeFetching = false;
  await I18nService.load();

  final db = await openTestDb();
  final tempDir = await io.Directory.systemTemp.createTemp('starcodex_nb');
  await SeriesDao(db).upsertByTitleNorm(
      Series(title: 'Novel', titleNorm: 'novel', createdAt: 0, updatedAt: 0));
  final chaptersDao = ChaptersDao(db);
  final chapterId = await chaptersDao.upsert(Chapter(
    seriesId: 1,
    sourceId: 'slow-manga',
    number: 1,
    url: 'https://www.example.com/novel/c1',
    fetchedAt: 0,
  ));
  final chapter = (await chaptersDao.byId(chapterId))!;

  final body = [
    for (var i = 0; i < 120; i++)
      'Paragraph $i ${'word ' * 40}',
  ].join('\n\n');
  final source = FakeSource('slow-manga')
    ..novelTexts['https://www.example.com/novel/c1'] = body;
  final blobs = BlobStore(rootDir: tempDir, blobsDao: BlobsDao(db));
  final repo = ReaderRepo(
    sources: [source],
    seriesDao: SeriesDao(db),
    chaptersDao: chaptersDao,
    blobs: blobs,
    pipeline: ImagePipeline(
      http: SafeHttp(rateLimiter: RateLimiter(seed: 1)),
      blobs: blobs,
    ),
  );

  testWidgets('novel body: scrolling keeps the widget, fonts rebuild it', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(ProviderScope(
      overrides: [
        dbProvider.overrideWithValue(db),
        libraryDirProvider.overrideWithValue(tempDir),
        initialSettingsProvider.overrideWithValue(const {}),
        sourcesProvider.overrideWith((ref) => SourcesController([source])),
        readerRepoProvider.overrideWithValue(repo),
      ],
      child: MaterialApp(home: NovelReaderScreen(chapter: chapter)),
    ));

    // _open() loads the text + progress through the DB isolate.
    final key = const ValueKey('novel-body');
    for (var i = 0; i < 60 && find.byKey(key).evaluate().isEmpty; i++) {
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pump();
    }
    expect(find.byKey(key), findsOneWidget);
    final before = tester.widget<Column>(find.byKey(key));
    // 120 paragraphs mount as plain Texts inside the one cached Column.
    expect(find.textContaining('Paragraph 0'), findsOneWidget);

    // Scroll far enough to change the percent several times.
    await tester.drag(
      find.byType(SingleChildScrollView),
      const Offset(0, -600),
    );
    await tester.pump();
    await tester.drag(
      find.byType(SingleChildScrollView),
      const Offset(0, -600),
    );
    await tester.pump();
    final afterScroll = tester.widget<Column>(find.byKey(key));
    expect(
      identical(before, afterScroll),
      isTrue,
      reason: 'a scroll tick must not rebuild the chapter body',
    );

    // A style change invalidates the cache. The settings controller is
    // async; the reader reads it in build, so force a rebuild with a tap
    // (tap = toggle chrome).
    final container = ProviderScope.containerOf(
      tester.element(find.byType(NovelReaderScreen)),
    );
    await tester.runAsync(
      () => container.read(settingsProvider.notifier).set(
            'novel_font_size',
            '24',
          ),
    );
    await tester.tapAt(const Offset(540, 1200));
    await tester.pump();
    final afterFont = tester.widget<Column>(find.byKey(key));
    expect(
      identical(before, afterFont),
      isFalse,
      reason: 'a font-size change must rebuild the body',
    );
    // And scrolling again keeps the NEW instance (cache re-armed).
    await tester.drag(
      find.byType(SingleChildScrollView),
      const Offset(0, -400),
    );
    await tester.pump();
    expect(
      identical(afterFont, tester.widget<Column>(find.byKey(key))),
      isTrue,
    );

    // Dispose the screen (cancels the 2 s "started" marker timer).
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 3));
  }, timeout: const Timeout(Duration(minutes: 1)));
}
