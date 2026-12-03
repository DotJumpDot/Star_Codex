import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';

import 'package:star_codex/core/i18n/i18n.dart';
import 'package:star_codex/core/providers.dart';
import 'package:star_codex/data/dao/chapters_dao.dart';
import 'package:star_codex/data/dao/library_dao.dart';
import 'package:star_codex/data/dao/search_history_dao.dart';
import 'package:star_codex/data/dao/series_dao.dart';
import 'package:star_codex/data/dao/settings_dao.dart';
import 'package:star_codex/data/dao/tags_dao.dart';
import 'package:star_codex/data/repo/browse_repo.dart';
import 'package:star_codex/data/repo/series_repo.dart';
import 'package:star_codex/ui/browse/browse_controller.dart';
import 'package:star_codex/ui/browse/filter_sheet.dart';
import 'package:star_codex/ui/browse/tag_cloud.dart';

import 'helpers.dart';

/// Browse filter sheet (user reports 2026-12-03): with many stored tags the
/// sheet splits into a scrolling header and a fixed tag pane whose cloud
/// is built lazily; Type is multi-select; "hide 18+" / "hide AI" are
/// checkboxes that default off; the tag search narrows the cloud. One
/// widget test per file (shared font/asset caches hang a second one).
Future<void> main() async {
  TestWidgetsFlutterBinding.ensureInitialized();

  // FakeAsync can't complete real font fetches (see test/widget_test.dart).
  GoogleFonts.config.allowRuntimeFetching = false;
  await I18nService.load();

  // Real async (DB open + tag rows) completes BEFORE the widget test —
  // under FakeAsync the sqflite ffi isolate never completes.
  final db = await openTestDb();
  final tagsDao = TagsDao(db);
  for (var i = 0; i < 120; i++) {
    await tagsDao.getOrCreate('Tag ${i.toString().padLeft(3, '0')}');
  }
  final seriesDao = SeriesDao(db);
  final chaptersDao = ChaptersDao(db);
  final libraryDao = LibraryDao(db);
  final repo = BrowseRepo(
    sources: const [],
    seriesDao: seriesDao,
    chaptersDao: chaptersDao,
    libraryDao: libraryDao,
    tagsDao: tagsDao,
    historyDao: SearchHistoryDao(db),
    seriesRepo: SeriesRepo(
      sources: const [],
      seriesDao: seriesDao,
      chaptersDao: chaptersDao,
      tagsDao: tagsDao,
      libraryDao: libraryDao,
      downloadsDao: DownloadsDao(db),
      settingsDao: SettingsDao(db),
    ),
  );

  testWidgets(
      'filter sheet: lazy tag cloud, multi-select Type, hide 18+/AI, search',
      (tester) async {
    // Phone-like logical size: the sheet caps itself at 70 % of it.
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          dbProvider.overrideWithValue(db),
          initialSettingsProvider.overrideWithValue(const {}),
          browseRepoProvider.overrideWithValue(repo),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => Center(
                child: TextButton(
                  onPressed: () =>
                      showBrowseFilterSheet(context, browseControllerProvider),
                  child: const Text('open'),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    final container = ProviderScope.containerOf(tester.element(find.text('open')));

    await tester.tap(find.text('open'));
    await tester.pump(); // sheet route pushed
    await tester.pump(const Duration(milliseconds: 300)); // entrance
    // allNames() rides the sqflite ffi isolate — drain it, then repaint.
    await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 200)));
    await tester.pump();

    // Two panes: the header scrolls on top (its Scrollable is the first
    // one in the tree), the tag search + cloud are fixed below it.
    final scrollable = find.byType(Scrollable).first;
    expect(find.byType(TextField), findsOneWidget, reason: 'tag search field');
    expect(find.byType(FilterChip), findsNWidgets(4), reason: 'the four Type chips');

    // LAZY: 120 tags are stored, only the rows inside the cloud pane (+
    // cache extent) are built — before 2026-12-03 all 120 FilterChips were
    // constructed at once, which is what felt laggy.
    final built = find.byType(TagChip).evaluate().length;
    expect(built, greaterThan(0));
    expect(built, lessThan(120), reason: 'the tag cloud must build lazily');
    expect(tester.takeException(), isNull, reason: 'no layout overflow');

    // Scroll a header target into view the way a user would.
    Future<void> reveal(Finder target) async {
      for (var i = 0; i < 40 && target.evaluate().isEmpty; i++) {
        await tester.drag(scrollable, const Offset(0, -300));
        await tester.pump();
      }
      expect(target, findsWidgets, reason: 'never appeared while scrolling');
      await tester.ensureVisible(target.first);
      await tester.pump();
    }

    // Type is MULTI-select.
    await reveal(find.text('มังงะเกาหลี'));
    await tester.tap(find.text('มังงะเกาหลี'));
    await tester.pump();
    await tester.tap(find.text('นิยาย'));
    await tester.pump();
    expect(
      container.read(browseControllerProvider).filters.types,
      {'manhwa', 'novel'},
    );

    // "Hide 18+" / "hide AI": checkboxes above Status, default off.
    final filters = container.read(browseControllerProvider).filters;
    expect(filters.hideAdult, isFalse);
    expect(filters.hideAi, isFalse);
    await reveal(find.byType(CheckboxListTile));
    expect(find.byType(CheckboxListTile), findsNWidgets(2));
    await tester.tap(find.text('ซ่อนเรื่อง 18+'));
    await tester.pump();
    expect(
      container.read(browseControllerProvider).filters.hideAdult,
      isTrue,
    );
    await tester.tap(find.text('ซ่อนเรื่อง AI'));
    await tester.pump();
    expect(container.read(browseControllerProvider).filters.hideAi, isTrue);

    // The tag search lives outside every scroll view: focusing it never
    // moves the results. No match → an honest "nothing matches" line.
    final field = find.byType(TextField);
    await tester.enterText(field, 'zzz');
    await tester.pump();
    expect(find.text('ไม่มีแท็กที่ตรงกับคำค้น'), findsOneWidget);
    expect(find.byType(TagChip, skipOffstage: false), findsNothing);

    // It narrows the cloud to the matching names only.
    await tester.enterText(field, 'Tag 01');
    await tester.pump();
    expect(find.byType(TagChip), findsNWidgets(10)); // Tag 010 … Tag 019
    await tester.tap(find.text('Tag 015'));
    await tester.pump();
    expect(
      container.read(browseControllerProvider).filters.tags,
      {'Tag 015'},
    );
    // A selected tag stays visible even when the search moves on.
    await tester.enterText(field, 'Tag 00');
    await tester.pump();
    expect(find.text('Tag 015'), findsOneWidget);
    expect(
      find.byType(TagChip, skipOffstage: false),
      findsNWidgets(11),
    ); // 10 matches + the pinned one
    expect(tester.takeException(), isNull);
  });
}
