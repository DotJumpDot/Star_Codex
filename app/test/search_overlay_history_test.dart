import 'dart:io' as io;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';

import 'package:star_codex/app.dart';
import 'package:star_codex/core/i18n/i18n.dart';
import 'package:star_codex/core/providers.dart';
import 'package:star_codex/data/dao/search_history_dao.dart';

import 'helpers.dart';

/// The global search overlay lists recent searches under the empty field:
/// each row has a ✕ that removes that one query, and the header's
/// delete-sweep clears them all. Both re-read the list once the write
/// lands.
Future<void> main() async {
  TestWidgetsFlutterBinding.ensureInitialized();
  GoogleFonts.config.allowRuntimeFetching = false;
  await I18nService.load();

  final db = await openTestDb();
  final tmp = await io.Directory.systemTemp.createTemp('starcodex_search');
  final dao = SearchHistoryDao(db);
  await dao.record('nano machine', atMs: 1);
  await dao.record('solo leveling', atMs: 2);

  // One widget test per file (shared font/asset caches hang a second one).
  testWidgets('search overlay: remove one recent query, then clear all',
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
      child: const StarCodexApp(),
    ));

    // Real async (the feed's first load, every history read/write) rides
    // the ffi isolate — FakeAsync needs runAsync drains, never
    // pumpAndSettle.
    Future<void> drain() async {
      for (var i = 0; i < 3; i++) {
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 150)));
        await tester.pump();
      }
    }

    await tester.pump(); // post-frame ensureLoaded
    await drain();

    // Closed overlay: nothing is spent on the history list yet.
    expect(find.text('nano machine'), findsNothing);

    await tester.tap(find.byIcon(Icons.search).first);
    await tester.pump(const Duration(milliseconds: 300)); // slide-in
    await drain();
    expect(find.text('nano machine'), findsOneWidget);
    expect(find.text('solo leveling'), findsOneWidget);

    // Rows are newest-first: the LAST remove-button belongs to the oldest
    // query. Removing it leaves the other row untouched.
    final remove = find.byTooltip(I18nService.translate('browse.history_remove'));
    expect(remove, findsNWidgets(2));
    await tester.tap(remove.last);
    await drain();
    expect(find.text('nano machine'), findsNothing);
    expect(find.text('solo leveling'), findsOneWidget);

    // Clear-all wipes the list and the header with it.
    await tester.tap(find.byIcon(Icons.delete_sweep_outlined));
    await drain();
    expect(find.text('solo leveling'), findsNothing);
    expect(find.text(I18nService.translate('browse.history')), findsNothing);
    expect(await tester.runAsync(dao.recent), isEmpty);
  }, timeout: const Timeout(Duration(minutes: 1)));
}
