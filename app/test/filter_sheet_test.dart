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

/// Browse filter sheet (user reports 2026-12-03 / 2026-12-04): one
/// scrolling layout with a COLLAPSED tag section at the end (expands into
/// a search field + a lazily built cloud); Type is multi-select; "hide
/// 18+/AI" and "show only 18+/AI" are checkboxes that default off; the
/// tag search narrows the cloud. One widget test per file (shared
/// font/asset caches hang a second one).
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
      'filter sheet: collapsed tag section, multi-select Type, hide/only 18+/AI, search',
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

    final scrollable = find.byType(Scrollable).first;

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

    // The tag section is COLLAPSED by default (user report 2026-12-04:
    // the fixed tag pane ate half the sheet) and sits under the other
    // filters in the same scroll.
    expect(find.byType(TextField), findsNothing);
    await reveal(find.text('แท็ก'));

    expect(find.byType(FilterChip), findsNWidgets(4), reason: 'the four Type chips');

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

    // "Hide 18+" / "hide AI" and their opposites ("show only 18+" /
    // "show only AI") — four checkboxes, default off, pairs exclusive.
    final filters = container.read(browseControllerProvider).filters;
    expect(filters.hideAdult, isFalse);
    expect(filters.hideAi, isFalse);
    expect(filters.onlyAdult, isFalse);
    expect(filters.onlyAi, isFalse);
    await reveal(find.byType(CheckboxListTile));
    expect(find.byType(CheckboxListTile), findsNWidgets(4));
    await tester.tap(find.text('ซ่อนเรื่อง 18+'));
    await tester.pump();
    expect(
      container.read(browseControllerProvider).filters.hideAdult,
      isTrue,
    );
    await tester.tap(find.text('ซ่อนเรื่อง AI'));
    await tester.pump();
    expect(container.read(browseControllerProvider).filters.hideAi, isTrue);
    // An "only" choice clears its opposite.
    await reveal(find.text('แสดงเฉพาะเรื่อง 18+'));
    await tester.tap(find.text('แสดงเฉพาะเรื่อง 18+'));
    await tester.pump();
    var now = container.read(browseControllerProvider).filters;
    expect(now.onlyAdult, isTrue);
    expect(now.hideAdult, isFalse);
    await tester.tap(find.text('แสดงเฉพาะเรื่อง AI'));
    await tester.pump();
    now = container.read(browseControllerProvider).filters;
    expect(now.onlyAi, isTrue);
    expect(now.hideAi, isFalse);

    // Tapping the tag header opens the search + the lazy cloud.
    await reveal(find.text('แท็ก'));
    await tester.tap(find.text('แท็ก'));
    await tester.pump();

    // The cloud is built lazily: 120 tags stored, only the rows inside
    // the bounded pane (+ cache extent) are built.
    final built = find.byType(TagChip).evaluate().length;
    expect(built, greaterThan(0));
    expect(built, lessThan(120), reason: 'the tag cloud must build lazily');
    expect(tester.takeException(), isNull, reason: 'no layout overflow');

    // No match → an honest "nothing matches" line.
    final field = find.byType(TextField);
    await tester.enterText(field, 'zzz');
    await tester.pump();
    expect(find.text('ไม่มีแท็กที่ตรงกับคำค้น'), findsOneWidget);
    expect(find.byType(TagChip, skipOffstage: false), findsNothing);

    // It narrows the cloud to the matching names only.
    await tester.enterText(field, 'Tag 01');
    await tester.pump();
    expect(find.byType(TagChip), findsNWidgets(10)); // Tag 010 … Tag 019
    await tester.ensureVisible(find.text('Tag 015'));
    await tester.pump();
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
