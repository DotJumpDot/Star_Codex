import 'package:flutter_test/flutter_test.dart';

import 'package:star_codex/data/dao/chapters_dao.dart';
import 'package:star_codex/data/dao/feed_anchor_dao.dart';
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

const _t0 = 1760000000000; // fixed epoch ms
const _hour = 3600 * 1000;
const _url = 'https://bully-manga.com/the-childe';

/// The user opened a series off its card and came back (2026-12-07). The
/// detail page stored the chapter's exact time; the card must show it NOW
/// — a card's date is the FRESHEST of tile and stored values, and the
/// tile's first sighting was later.
void main() {
  test('cardVisited: back from the detail page the card takes the stored time',
      () async {
    final db = await openTestDb();
    final seriesDao = SeriesDao(db);
    final src = FakeSource(
      'bully-manga',
      latestResults: const [
        SourceSeries(
          url: _url,
          title: 'The Childe',
          coverUrl: 'https://bully-manga.com/c.jpg',
          chapterCountHint: 27,
          lastUpdatedMs: _t0, // "today" → first sighting
          lastUpdatedIsDayLevel: true,
        ),
      ],
    );
    final repo = BrowseRepo(
      sources: [src],
      seriesDao: seriesDao,
      chaptersDao: ChaptersDao(db),
      libraryDao: LibraryDao(db),
      tagsDao: TagsDao(db),
      historyDao: SearchHistoryDao(db),
      seriesRepo: SeriesRepo(
        sources: [src],
        seriesDao: seriesDao,
        chaptersDao: ChaptersDao(db),
        tagsDao: TagsDao(db),
        libraryDao: LibraryDao(db),
        downloadsDao: DownloadsDao(db),
        settingsDao: SettingsDao(db),
      ),
      feedAnchors: FeedAnchorDao(db),
    );
    final controller = BrowseController(repo);
    addTearDown(controller.dispose);

    await controller.ensureLoaded();
    final card = controller.state.groups.single;
    expect(card.lastUpdatedMs, _t0);

    // Opening the series stored its page's exact time for chapter 27.
    final seriesId = await seriesDao.upsertByTitleNorm(Series(
      title: 'The Childe',
      titleNorm: 'the childe',
      description: 'a synopsis',
      createdAt: 0,
      updatedAt: 0,
    ));
    await seriesDao.upsertSource(SeriesSource(
      seriesId: seriesId,
      sourceId: 'bully-manga',
      sourceUrl: _url,
      lastChapterNumber: 27,
      lastUpdatedAt: _t0 - 9 * _hour,
      fetchedAt: _t0,
    ));
    expect(card.lastUpdatedMs, _t0,
        reason: 'nothing tightened by itself while the card was off-screen');

    await controller.cardVisited(card);

    expect(controller.state.groups.single.lastUpdatedMs, _t0 - 9 * _hour);
    expect(controller.state.groups.single.dbDescription, 'a synopsis',
        reason: 'the stored row data refreshed with it');
  });
}
