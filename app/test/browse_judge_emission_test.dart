import 'package:flutter_test/flutter_test.dart';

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

Future<void> _drain([int rounds = 60]) async {
  for (var i = 0; i < rounds; i++) {
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
}

void main() {
  late BrowseRepo repo;

  setUp(() async {
    final db = await openTestDb();
    final now = DateTime.now().millisecondsSinceEpoch;
    final sources = [
      FakeSource(
        'slow-manga',
        latestResults: [
          for (final (i, title) in [
            (1, 'Alpha Tale'),
            (2, 'Bravo Story'),
            (3, 'Charlie Saga'),
          ])
            SourceSeries(
              url: 'https://a/$i/',
              title: title,
              coverUrl: 'https://www.example.com/$i.jpg',
              chapterCountHint: i,
              lastUpdatedMs: now,
            ),
        ],
      ),
    ];
    repo = BrowseRepo(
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
  });

  // Regression (2026-12-06): _judgeLoadedNow runs after every page; it used
  // to raise `filling`, return at once for a filter that needs no detail
  // pages, then lower it again — two full-list emissions and a flash of the
  // progress strip per page.
  test('default filters: a page load never emits filling: true', () async {
    final c = BrowseController(repo);
    var fillingEmissions = 0;
    var emissions = 0;
    c.addListener((_) {
      emissions++;
      if (c.state.filling) fillingEmissions++;
    });

    await c.ensureLoaded();
    // The enrich chain (_enrichInBackground → judge → materialize → final
    // enrich) is unawaited; give it room to finish.
    await _drain();

    expect(c.state.groups, hasLength(3));
    // The chain ran (its final enrichment emits a fresh state)...
    expect(emissions, greaterThan(1));
    // ...and none of its emissions raised the fill indicator.
    expect(fillingEmissions, 0);
    expect(c.state.filling, isFalse);
  });

  test('a filter that needs detail pages still runs the judge pass',
      () async {
    final c = BrowseController(repo);
    await c.ensureLoaded();
    await _drain();

    var fillingEmissions = 0;
    c.addListener((_) {
      if (c.state.filling) fillingEmissions++;
    });

    c.setFilters(const BrowseFilters(tags: {'action'}));
    // The judge pass raises `filling` synchronously (setFilters →
    // _judgeLoadedNow), i.e. the early return above must not cover it.
    expect(c.state.filters.tags, {'action'});
    expect(fillingEmissions, greaterThan(0));

    for (var i = 0; i < 200 && c.paging; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    expect(c.paging, isFalse, reason: 'the judge pass finished');
    expect(c.state.filling, isFalse);
    expect(c.state.filters.tags, {'action'},
        reason: 'setFilters kept its filter through the pass');
  });
}
