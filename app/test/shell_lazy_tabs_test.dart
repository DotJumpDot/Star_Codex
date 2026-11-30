import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';

import 'package:star_codex/app.dart';
import 'package:star_codex/core/i18n/i18n.dart';
import 'package:star_codex/core/providers.dart';
import 'package:star_codex/ui/browse/browse_screen.dart';
import 'package:star_codex/ui/downloads/offline_screen.dart';
import 'package:star_codex/ui/library/history_screen.dart';
import 'package:star_codex/ui/library/library_screen.dart';
import 'package:star_codex/ui/settings/settings_screen.dart';
import 'package:star_codex/ui/shell/shell.dart';

import 'helpers.dart';

/// The shell mounts a tab the FIRST time it is selected and keeps it
/// mounted afterwards. Before 2026-11-30 all seven tabs were built on the
/// first frame — all three Browse pages requested ~20 sites at cold start
/// while only the main tab was visible.
Future<void> main() async {
  TestWidgetsFlutterBinding.ensureInitialized();
  GoogleFonts.config.allowRuntimeFetching = false;
  await I18nService.load();

  final overrides = await dbOverrides();

  // Drain real async (ffi DB reads started by a freshly mounted tab) the
  // same way test/widget_test.dart does — pumpAndSettle would hang.
  Future<void> drain(WidgetTester tester) async {
    for (var i = 0; i < 3; i++) {
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 150)));
      await tester.pump();
    }
  }

  Future<void> selectTab(WidgetTester tester, int index) async {
    final container =
        ProviderScope.containerOf(tester.element(find.byType(NavigationShell)));
    container.read(tabIndexProvider.notifier).state = index;
    await tester.pump(); // mount + start the fade
    await tester.pump(const Duration(milliseconds: 250)); // fade finished
    await drain(tester);
  }

  // One widget test per file (shared font/asset caches hang a second one).
  testWidgets('shell mounts tabs lazily and keeps visited tabs alive',
      (tester) async {
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    // Hidden IndexedStack tabs are OFFSTAGE for default finders — count
    // them anyway: "mounted but hidden" is exactly what this test is about.
    Finder inTree(Type type) => find.byType(type, skipOffstage: false);

    await tester.pumpWidget(
      ProviderScope(overrides: overrides, child: const StarCodexApp()),
    );
    await tester.pump();
    await drain(tester);

    // Cold start: ONLY the main Browse page exists — no Mix/18+ feed can
    // fire, and no other tab has started its first DB read.
    expect(inTree(BrowseScreen), findsOneWidget);
    expect(inTree(LibraryScreen), findsNothing);
    expect(inTree(HistoryScreen), findsNothing);
    expect(inTree(OfflineScreen), findsNothing);
    expect(inTree(SettingsScreen), findsNothing);

    await selectTab(tester, kTabLibrary);
    expect(inTree(LibraryScreen), findsOneWidget);
    // Still lazy.
    expect(inTree(HistoryScreen), findsNothing);
    expect(inTree(SettingsScreen), findsNothing);

    await selectTab(tester, kTabOffline);
    expect(inTree(OfflineScreen), findsOneWidget);

    // Back to the front door: visited tabs stay mounted (state + scroll
    // positions survive), and the settings tab is still lazy.
    await selectTab(tester, kTabBrowse);
    expect(inTree(BrowseScreen), findsOneWidget);
    expect(inTree(LibraryScreen), findsOneWidget);
    expect(inTree(OfflineScreen), findsOneWidget);
    expect(inTree(SettingsScreen), findsNothing);
  }, timeout: const Timeout(Duration(minutes: 1)));
}
