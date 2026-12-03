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
import 'package:star_codex/ui/browse/browse_controller.dart';
import 'package:star_codex/ui/browse/browse_screen.dart';

import 'fake_source.dart';
import 'helpers.dart';

Future<void> main() async {
  TestWidgetsFlutterBinding.ensureInitialized();

  // FakeAsync can't complete real font fetches (see test/widget_test.dart).
  GoogleFonts.config.allowRuntimeFetching = false;
  await I18nService.load();

  final db = await openTestDb();
  final tmp = await io.Directory.systemTemp.createTemp('starcodex_browse_pg');

  // Page 1 fills the screen (no auto-fill before the filter); page 2
  // carries the only novel; page 3 is empty.
  final source = PagedSource('slow-manga', pagesByNo: {
    1: [
      for (var i = 1; i <= 20; i++)
        SourceSeries(
          url: 'https://example.com/m$i/',
          title: 'Manhwa $i',
          type: 'manhwa',
        ),
    ],
    2: const [
      SourceSeries(
        url: 'https://example.com/novel/',
        title: 'Novel Two',
        type: 'novel',
      ),
    ],
  });

  // One widget test per file (shared font/asset caches hang a second one).
  //
  // Regression (user report 2026-12-04): a filter that emptied the feed
  // dead-ended on "no results" — load-more hung off the last VISIBLE
  // card's builder, and with nothing visible nothing was ever built.
  testWidgets(
      'browse: a filter that empties the feed keeps loading until it matches',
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
      ],
      child: const StarCodexApp(),
    ));
    await tester.pump(); // post-frame ensureLoaded
    await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 150)));
    await tester.pump();
    expect(find.text('Manhwa 1'), findsOneWidget);

    final container = ProviderScope.containerOf(
      tester.element(find.byType(BrowseScreen).first),
    );
    final controller = container.read(browseControllerProvider.notifier);
    controller.setFilters(const BrowseFilters(types: {'novel'}));
    await tester.pump();

    // Nothing matches yet: the "loading more" indicator — never the
    // dead-end "nothing matches" state, and no explicit button (pages
    // are still coming by themselves).
    expect(find.text('Manhwa 1'), findsNothing);
    expect(
      find.text(I18nService.translate('browse.filter_empty')),
      findsNothing,
    );
    expect(find.byKey(const ValueKey('browse-load-more')), findsNothing);

    // Drain: post-frame settle → page 2 → hydrate → judge → the match;
    // then the still-short view pulls page 3 (empty) and ends the feed.
    for (var i = 0; i < 80 && find.text('Novel Two').evaluate().isEmpty; i++) {
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 100)));
      await tester.pump();
    }
    expect(find.text('Novel Two'), findsOneWidget);
    expect(find.text('Manhwa 1'), findsNothing);

    for (var i = 0; i < 15; i++) {
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 100)));
      await tester.pump();
    }
    final state = container.read(browseControllerProvider);
    expect(controller.visibleCount, 1);
    expect(state.page, 3, reason: 'page 2 (the novel) + page 3 (empty)');
    expect(state.endReached, isTrue);
    expect(state.filling, isFalse);
    expect(state.loadingMore, isFalse);
    expect(state.morePaused, isFalse);
  }, timeout: const Timeout(Duration(minutes: 1)));
}
