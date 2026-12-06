import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite/sqflite.dart' show Database;

import 'package:star_codex/core/foreground_guard.dart';
import 'package:star_codex/data/dao/chapters_dao.dart';
import 'package:star_codex/data/dao/library_dao.dart';
import 'package:star_codex/data/dao/search_history_dao.dart';
import 'package:star_codex/data/dao/series_dao.dart';
import 'package:star_codex/data/dao/settings_dao.dart';
import 'package:star_codex/data/dao/tags_dao.dart';
import 'package:star_codex/data/repo/browse_repo.dart';
import 'package:star_codex/data/repo/series_repo.dart';
import 'package:star_codex/data/sources/source_api.dart';
import 'package:star_codex/ui/browse/browse_controller.dart';

import 'fake_source.dart';
import 'helpers.dart';

/// A source that answers a little late — so page 1 streams a partial
/// before the complete page.
class _DelayedSource extends FakeSource {
  _DelayedSource(super.id, {super.latestResults}) {
    latestDelay = const Duration(milliseconds: 150);
  }
}

/// While a reader covers the screen the feed paints nothing: each partial
/// rebuilds every card off-stage and starts its cover loads
/// (ForegroundGuard, 2026-12-06). The complete page lands when the reader
/// closes.
void main() {
  late Database db;

  setUp(() async {
    db = await openTestDb();
  });

  BrowseRepo repoWith(List<FakeSource> sources) => BrowseRepo(
        sources: sources,
        seriesDao: SeriesDao(db),
        chaptersDao: ChaptersDao(db),
        libraryDao: LibraryDao(db),
        tagsDao: TagsDao(db),
        historyDao: SearchHistoryDao(db),
        seriesRepo: SeriesRepo(
          sources: sources,
          seriesDao: SeriesDao(db),
          chaptersDao: ChaptersDao(db),
          tagsDao: TagsDao(db),
          libraryDao: LibraryDao(db),
          downloadsDao: DownloadsDao(db),
          settingsDao: SettingsDao(db),
        ),
      );

  test('a reader is open: partials are dropped and the page is held',
      () async {
    final repo = repoWith([
      FakeSource('slow-manga', latestResults: const [
        SourceSeries(url: 'https://a/one/', title: 'Alpha'),
      ]),
      _DelayedSource('go-manga', latestResults: const [
        SourceSeries(url: 'https://b/two/', title: 'Beta'),
      ]),
    ]);
    final guard = ForegroundGuard(settle: Duration.zero);
    final controller = BrowseController(repo, guard: guard);

    guard.enter();
    var landed = false;
    final loaded = controller.ensureLoaded().then((_) => landed = true);
    // Both sources have answered by now — the fast one's partial used to
    // paint here, and the complete page right after.
    await Future<void>.delayed(const Duration(milliseconds: 500));
    expect(landed, isFalse, reason: 'the complete page is held');
    expect(controller.state.loading, isTrue,
        reason: 'a partial would have flipped loading off');
    expect(controller.state.groups, isEmpty);

    guard.exit();
    await loaded;
    expect(controller.state.loading, isFalse);
    expect(controller.state.groups.map((g) => g.displayTitle), ['Alpha', 'Beta']);
    controller.dispose();
  });

  test('a held page that was superseded meanwhile is still discarded',
      () async {
    final repo = repoWith([
      FakeSource(
        'slow-manga',
        latestResults: const [
          SourceSeries(url: 'https://a/one/', title: 'Alpha'),
        ],
        searchResults: const {
          'alpha': [SourceSeries(url: 'https://a/one/', title: 'Alpha')],
        },
      ),
    ]);
    final guard = ForegroundGuard(settle: Duration.zero);
    final controller = BrowseController(repo, guard: guard);

    guard.enter();
    final feed = controller.ensureLoaded(); // fetch #1 — held
    await Future<void>.delayed(const Duration(milliseconds: 300));
    final search = controller.submitSearch('alpha'); // fetch #2 — held too
    await Future<void>.delayed(const Duration(milliseconds: 300));

    guard.exit();
    await Future.wait([feed, search]);
    expect(controller.state.mode, BrowseMode.search,
        reason: 'the newer fetch owns the feed after the hold');
    expect(controller.state.query, 'alpha');
    expect(controller.state.groups, hasLength(1));
    controller.dispose();
  });
}
