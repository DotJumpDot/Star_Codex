import 'dart:convert';
import 'dart:io' as io;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';

import 'package:star_codex/app.dart';
import 'package:star_codex/core/i18n/i18n.dart';
import 'package:star_codex/core/providers.dart';
import 'package:star_codex/data/repo/browse_repo.dart';
import 'package:star_codex/data/sources/source_api.dart';
import 'package:star_codex/data/storage/image_pipeline.dart';
import 'package:star_codex/ui/browse/browse_controller.dart';
import 'package:star_codex/ui/browse/browse_screen.dart';
import 'package:star_codex/ui/browse/cover_thumb.dart';

import 'fake_source.dart';
import 'helpers.dart';

const _coverResult = PageResult(
  hash: 'cover',
  path: 'covers/one.png',
  storedBytes: 68,
  fromCache: false,
);

/// Answers every cover from one real PNG on disk, after a fake-time delay
/// so a RE-CREATED row visibly shows its placeholder for a frame while a
/// preserved row keeps its already-resolved future.
class _CoverCache extends CoverCache {
  @override
  Future<PageResult?> get(String url, String referer, ImagePipeline pipeline) =>
      Future<PageResult?>.delayed(
        const Duration(milliseconds: 100),
        () => _coverResult,
      );
}

/// The background description backfill fetches the series cover through
/// the real pipeline; this test is offline, so it answers from the same
/// PNG instead of queueing a network request.
class _OfflinePipeline extends ImagePipeline {
  _OfflinePipeline({required super.http, required super.blobs});

  @override
  Future<PageResult> fetchAndStore(String url, {String? referer}) async =>
      _coverResult;

  @override
  Future<PageResult> fetchAndStoreIndexed(String url,
          {String? referer}) async =>
      _coverResult;
}

void main() async {
  TestWidgetsFlutterBinding.ensureInitialized();

  // FakeAsync can't complete real font fetches (see test/widget_test.dart).
  GoogleFonts.config.allowRuntimeFetching = false;
  await I18nService.load();

  final db = await openTestDb();
  final tmp = await io.Directory.systemTemp.createTemp('starcodex_browse_keys');
  // A real 1x1 PNG — a missing/invalid file would make Image.file fall
  // back to the placeholder and make the assertion below meaningless.
  final cover = io.File('${tmp.path}/covers/one.png');
  await cover.create(recursive: true);
  await cover.writeAsBytes(base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8'
    'z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==',
  ));

  // Feed order = newest date first (C, B, A). Chapters run the other way,
  // so chaptersAsc reverses the visible list.
  final now = DateTime.now().millisecondsSinceEpoch;
  final source = FakeSource(
    'slow-manga',
    latestResults: [
      SourceSeries(
        url: 'https://example.com/c/',
        title: 'Charlie Saga',
        coverUrl: 'https://www.example.com/c.jpg',
        chapterCountHint: 3,
        lastUpdatedMs: now,
      ),
      SourceSeries(
        url: 'https://example.com/b/',
        title: 'Bravo Story',
        coverUrl: 'https://www.example.com/b.jpg',
        chapterCountHint: 2,
        lastUpdatedMs: now - 1000,
      ),
      SourceSeries(
        url: 'https://example.com/a/',
        title: 'Alpha Tale',
        coverUrl: 'https://www.example.com/a.jpg',
        chapterCountHint: 1,
        lastUpdatedMs: now - 2000,
      ),
    ],
  );

  // One widget test per file (shared font/asset caches hang a second one).
  //
  // Regression (2026-12-06): feed rows had no key, so a re-sort rebuilt
  // each row for its new index — a row showed another series and its
  // CoverThumb reloaded from the placeholder.
  testWidgets('browse: a re-sort moves rows with their cover state',
      (tester) async {
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(ProviderScope(
      overrides: [
        dbProvider.overrideWithValue(db),
        initialSettingsProvider.overrideWithValue(const {}),
        libraryDirProvider.overrideWithValue(tmp),
        sourcesProvider.overrideWith((ref) => SourcesController([source])),
        coverCacheProvider.overrideWithValue(_CoverCache()),
        imagePipelineProvider.overrideWith(
          (ref) => _OfflinePipeline(
            http: ref.watch(safeHttpProvider),
            blobs: ref.watch(blobStoreProvider),
          ),
        ),
      ],
      child: const StarCodexApp(),
    ));
    await tester.pump(); // post-frame ensureLoaded
    for (var i = 0; i < 10; i++) {
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump(const Duration(milliseconds: 150));
    }
    expect(find.text('Charlie Saga'), findsOneWidget);
    expect(find.byType(CoverThumb), findsNWidgets(3));
    expect(find.byIcon(Icons.image_outlined), findsNothing,
        reason: 'the fake cache resolved every cover');

    List<State> coverStates() => [
          for (var i = 0; i < 3; i++)
            tester.state(find.byType(CoverThumb).at(i)),
        ];

    final before = coverStates();

    final container = ProviderScope.containerOf(
      tester.element(find.byType(BrowseScreen).first),
    );
    final controller = container.read(browseControllerProvider.notifier);
    final filters = container.read(browseControllerProvider).filters;

    // Fewest chapters first → the visible order reverses (A, B, C).
    controller.setFilters(
        filters.copyWith(sort: BrowseSortOrder.chaptersAsc));
    await tester.pump();
    expect(find.byIcon(Icons.image_outlined), findsNothing,
        reason: 'no row was re-created with a fresh, pending cover future');
    final ascending = coverStates();
    for (var i = 0; i < 3; i++) {
      expect(ascending[i], same(before[2 - i]),
          reason: 'the row moved with its CoverThumb state');
    }
    expect(find.text('Alpha Tale'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 150));

    // And back: most chapters first → the original order returns.
    controller.setFilters(
        filters.copyWith(sort: BrowseSortOrder.chaptersDesc));
    await tester.pump();
    expect(find.byIcon(Icons.image_outlined), findsNothing);
    final descending = coverStates();
    for (var i = 0; i < 3; i++) {
      expect(descending[i], same(before[i]));
    }
  }, timeout: const Timeout(Duration(minutes: 1)));
}
