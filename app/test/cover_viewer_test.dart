import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';

import 'package:star_codex/core/i18n/i18n.dart';
import 'package:star_codex/core/net/safe_http.dart';
import 'package:star_codex/core/providers.dart';
import 'package:star_codex/data/dao/series_dao.dart';
import 'package:star_codex/data/repo/series_repo.dart';
import 'package:star_codex/data/storage/blob_store.dart';
import 'package:star_codex/data/storage/image_pipeline.dart';
import 'package:star_codex/ui/browse/cover_thumb.dart';
import 'package:star_codex/ui/detail/cover_viewer.dart';
import 'package:star_codex/ui/detail/detail_hero.dart';

/// Cover viewer (user request 2026-11-30): tapping the detail hero cover
/// opens the fullscreen viewer, whose background walk tries the
/// un-suffixed WP FULL-SIZE original first (the grid thumb walks
/// thumbnail-first); ✕ closes.

/// 1×1 transparent PNG.
const _tinyPngB64 =
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==';

class _StubPipeline implements ImagePipeline {
  _StubPipeline(this._behavior);

  final Future<PageResult> Function(String url) _behavior;
  final requested = <String>[];

  @override
  SafeHttp get http => throw UnimplementedError();

  @override
  BlobStore get blobs => throw UnimplementedError();

  @override
  Future<PageResult> fetchAndStore(String url, {String? referer}) {
    requested.add(url);
    return _behavior(url);
  }

  @override
  Future<PageResult> fetchAndStoreIndexed(String url, {String? referer}) {
    requested.add(url);
    return _behavior(url);
  }

  @override
  Future<List<PageBand>> bandsFor(PageResult parent) async => const [];
}

Future<void> main() async {
  TestWidgetsFlutterBinding.ensureInitialized();
  GoogleFonts.config.allowRuntimeFetching = false;
  await I18nService.load();

  test('coverCandidates: default walks thumbnail first, fullSizeFirst flips',
      () {
    const url = 'https://site.example/a-cover-214x300.jpg';
    const bare = 'https://site.example/a-cover.jpg';
    // Grid-thumb order (unchanged behavior): suffixed thumb, then original.
    expect(
      coverCandidates(url: url, referer: 'r'),
      const [(url, 'r'), (bare, 'r')],
    );
    // Viewer order: full-size original first, then the thumbnail.
    expect(
      coverCandidates(url: url, referer: 'r', fullSizeFirst: true),
      const [(bare, 'r'), (url, 'r')],
    );
  });

  // Real file IO must NOT run inside the testWidgets body (FakeAsync) —
  // same rule as the repo's DB/I18n setup: create + seed in setUp.
  late Directory tmp;
  late String pngRelPath;

  setUp(() async {
    tmp = await Directory.systemTemp.createTemp('cover-viewer-wt');
    final blobsDir = Directory('${tmp.path}${Platform.pathSeparator}blobs');
    await blobsDir.create(recursive: true);
    // A REAL decodable PNG — a missing file would take the viewer's
    // errorBuilder path and the render assertion below would pass
    // vacuously (the Image widget exists even when decoding fails).
    await File('${blobsDir.path}${Platform.pathSeparator}cover.png')
        .writeAsBytes(const Base64Decoder().convert(_tinyPngB64));
    pngRelPath = 'blobs${Platform.pathSeparator}cover.png';
  });

  tearDown(() async {
    if (await tmp.exists()) await tmp.delete(recursive: true);
  });

  testWidgets('hero cover tap opens fullscreen viewer, ✕ closes it',
      (tester) async {
    PageResult ok() => PageResult(
          hash: 'h',
          path: pngRelPath,
          storedBytes: 70,
          width: 1,
          height: 1,
          fromCache: false,
        );

    final now = DateTime.now().millisecondsSinceEpoch;
    final vm = SeriesDetailVm(
      series: Series(
        title: 'นาโน แมชชีน',
        titleNorm: 'nano-machine',
        createdAt: now,
        updatedAt: now,
      ),
      links: const [],
      sourceNames: const {},
      chaptersBySource: const {},
      chaptersByNumber: const {},
      progress: const {},
      downloadedChapterIds: const {},
      inLibrary: false,
      lastReadChapterId: null,
      altTitles: const [],
      sortOldestFirst: true,
      coverUrl: 'https://site.example/a-cover-214x300.jpg',
      coverReferer: 'https://site.example/',
      tags: const [],
    );

    final pipeline = _StubPipeline((url) async => ok());
    await tester.pumpWidget(ProviderScope(
      overrides: [
        libraryDirProvider.overrideWithValue(tmp),
        imagePipelineProvider.overrideWithValue(pipeline),
        sourcesProvider.overrideWith((ref) => SourcesController(const [])),
      ],
      child: MaterialApp(home: Scaffold(body: DetailCover(vm: vm))),
    ));

    // Hero cover hash is null → CoverThumb fallback path, thumbnail-first
    // walk. Drain (stub pipeline completes through real async).
    for (var i = 0; i < 6; i++) {
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 30)));
      await tester.pump();
    }
    expect(pipeline.requested,
        ['https://site.example/a-cover-214x300.jpg']);
    expect(find.byType(CoverViewer), findsNothing);

    // Tap the hero cover → the fullscreen viewer opens.
    await tester.tap(find.byType(DetailCover));
    for (var i = 0; i < 6; i++) {
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 30)));
      await tester.pump();
    }
    expect(find.byType(CoverViewer), findsOneWidget);
    // The viewer's walk went full-size FIRST: its only new fetch is the
    // un-suffixed original (the thumbnail already sits in CoverCache).
    expect(pipeline.requested, [
      'https://site.example/a-cover-214x300.jpg',
      'https://site.example/a-cover.jpg',
    ]);
    // The viewer renders an image (not a spinner/failed state).
    expect(
      find.descendant(
        of: find.byType(CoverViewer),
        matching: find.byType(Image),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byType(CoverViewer),
        matching: find.byIcon(Icons.image_not_supported_outlined),
      ),
      findsNothing,
    );

    // ✕ closes the dialog.
    await tester.tap(find.byIcon(Icons.close));
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pump();
    expect(find.byType(CoverViewer), findsNothing);
  }, timeout: const Timeout(Duration(minutes: 1)));
}
