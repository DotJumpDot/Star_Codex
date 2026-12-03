import 'dart:async';

import 'package:flutter_test/flutter_test.dart';

import 'package:star_codex/core/utils/title_norm.dart';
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

/// Delays only its FIRST latest() call — lets tests force a stale (older)
/// fetch to complete after a newer one (browse race regression).
class SlowFirstSource extends FakeSource {
  SlowFirstSource(super.id, {super.latestResults});
  var _calls = 0;

  @override
  Future<List<SourceSeries>> latest({
    int page = 1,
    bool popular = false,
  }) async {
    if (_calls++ == 0) {
      await Future<void>.delayed(const Duration(milliseconds: 250));
    }
    return super.latest(page: page, popular: popular);
  }
}

void main() {
  late BrowseRepo repo;
  late SeriesDao seriesDao;

  setUp(() async {
    final db = await openTestDb();
    seriesDao = SeriesDao(db);
    final sources = [
      FakeSource(
        'slow-manga',
        latestResults: const [
          SourceSeries(url: 'https://a/one/', title: 'Alpha'),
        ],
        searchResults: const {
          'alpha': [SourceSeries(url: 'https://a/one/', title: 'Alpha')],
        },
        genreResults: const {
          'action': [SourceSeries(url: 'https://a/one/', title: 'Alpha')],
        },
      ),
      FakeSource(
        'go-manga',
        latestResults: const [
          SourceSeries(url: 'https://b/one/', title: 'Beta'),
        ],
        error: null,
      ),
    ];
    repo = BrowseRepo(
      sources: sources,
      seriesDao: seriesDao,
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

  test('ensureLoaded shows latest feed', () async {
    final c = BrowseController(repo);
    await c.ensureLoaded();
    expect(c.state.mode, BrowseMode.latest);
    expect(c.state.groups, hasLength(2)); // Alpha + Beta (different titles)
    expect(normalizeTitle('Alpha'), 'alpha'); // sanity
  });

  test('popular as a sort chip refetches with the popular ordering '
      '(merged sort section 2026-10-21)', () async {
    final src = repo.sources.whereType<FakeSource>().first;
    final c = BrowseController(repo);
    await c.ensureLoaded();
    expect(src.latestPopular, isFalse);

    // Pick ยอดนิยม in the sort section → server param + no re-sort.
    c.setFilters(const BrowseFilters(sort: BrowseSortOrder.popular));
    await Future<void>.delayed(Duration.zero);
    await Future<void>.delayed(Duration.zero);
    expect(c.state.feedPopular, isTrue);
    expect(
      src.latestPopular,
      isTrue,
      reason: 'the ordering must reach the sources',
    );

    // Back to the default sort → refetch without popular.
    c.setFilters(const BrowseFilters());
    await Future<void>.delayed(Duration.zero);
    await Future<void>.delayed(Duration.zero);
    expect(c.state.feedPopular, isFalse);
    expect(src.latestPopular, isFalse);
  });

  test(
    'total feed failure falls back to the offline catalog (2026-10-21)',
    () async {
      // Seed one visited series + link so the DB has something to show.
      final now = DateTime.now().millisecondsSinceEpoch;
      final sid = await seriesDao.insert(
        Series(
          title: 'Cached Series',
          titleNorm: 'cached series',
          createdAt: now,
          updatedAt: now,
        ),
      );
      await seriesDao.upsertSource(
        SeriesSource(
          seriesId: sid,
          sourceId: 'slow-manga',
          sourceUrl: 'https://a/cached/',
          sourceTitle: 'Cached Series',
          coverUrl: 'https://a/c.jpg',
          lastChapterNumber: 12,
          lastUpdatedAt: now,
          fetchedAt: now,
        ),
      );

      // Every source offline.
      for (final s in repo.sources.whereType<FakeSource>()) {
        s.error = StateError('offline');
      }
      final c = BrowseController(repo);
      await c.ensureLoaded();
      expect(c.state.offline, isTrue, reason: 'banner shows');
      expect(c.state.groups, hasLength(1));
      expect(c.state.groups.first.displayTitle, 'Cached Series');
      expect(
        c.state.groups.first.dbLastUpdatedMs,
        now,
        reason: 'card date from the stored link',
      );
      expect(c.state.endReached, isTrue, reason: 'no pagination offline');

      // Recovery: sources back → next refresh clears the offline state.
      for (final s in repo.sources.whereType<FakeSource>()) {
        s.error = null;
      }
      await c.retry();
      expect(c.state.offline, isFalse);
      expect(c.state.groups, isNotEmpty);
    },
  );

  test('chip toggle while in genre mode returns to latest, filtered', () async {
    final c = BrowseController(repo);
    await c.ensureLoaded();
    await c.showGenre('slow-manga', 'action');
    expect(c.state.mode, BrowseMode.genre);
    expect(c.state.groups, hasLength(1)); // genre = Alpha only

    await c.toggleSource('go-manga');
    expect(c.state.mode, BrowseMode.latest); // left genre mode
    expect(c.state.genreSourceId, isNull);
    expect(c.state.activeSourceIds, {'go-manga'});
    expect(c.state.groups, hasLength(1));
    expect(c.state.groups.first.primary.sourceId, 'go-manga');
  });

  test('clearSourceFilter from genre mode also returns to latest', () async {
    final c = BrowseController(repo);
    await c.ensureLoaded();
    await c.showGenre('slow-manga', 'action');
    await c.clearSourceFilter();
    expect(c.state.mode, BrowseMode.latest);
    expect(c.state.activeSourceIds, isEmpty);
    expect(c.state.groups, hasLength(2));
  });

  test('retry re-runs the current mode and clears failure state', () async {
    final c = BrowseController(repo);
    await c.ensureLoaded();
    await c.submitSearch('alpha');
    expect(c.state.mode, BrowseMode.search);
    await c.retry();
    expect(c.state.loading, isFalse);
    expect(c.state.groups, isNotEmpty);
    expect(c.state.failedSources, isEmpty);
  });

  test('loadMore merges the next batch and stops at empty', () async {
    final c = BrowseController(repo);
    await c.ensureLoaded();
    // FakeSource returns [] for page > 1 → endReached after first loadMore.
    await c.loadMore();
    expect(c.state.endReached, isTrue);
    expect(c.state.groups, hasLength(2)); // nothing duplicated
  });

  // Regression (user report 2026-11-01): the progressive-paint callback
  // was passed on EVERY page, so a scroll load's partial emission
  // REPLACED the whole feed with the new page's batch — the previous
  // page's titles vanished (most visible with one site selected).
  test('loadMore KEEPS the previous pages (no partial on scroll)', () async {
    final src = PagedSource(
      'slow-manga',
      pagesByNo: const {
        1: [SourceSeries(url: 'https://a/p1/', title: 'Page One Series')],
        2: [SourceSeries(url: 'https://a/p2/', title: 'Page Two Series')],
      },
    );
    final other = FakeSource('go-manga', latestResults: const []);
    final db = await openTestDb();
    final scoped = BrowseRepo(
      sources: [src, other],
      seriesDao: SeriesDao(db),
      chaptersDao: ChaptersDao(db),
      libraryDao: LibraryDao(db),
      tagsDao: TagsDao(db),
      historyDao: SearchHistoryDao(db),
      seriesRepo: SeriesRepo(
        sources: [src, other],
        seriesDao: SeriesDao(db),
        chaptersDao: ChaptersDao(db),
        tagsDao: TagsDao(db),
        libraryDao: LibraryDao(db),
        downloadsDao: DownloadsDao(db),
        settingsDao: SettingsDao(db),
      ),
    );
    final c = BrowseController(scoped);
    await c.ensureLoaded();
    expect(
      c.state.groups.map((g) => g.displayTitle),
      contains('Page One Series'),
    );
    await c.loadMore();
    final titles = c.state.groups.map((g) => g.displayTitle).toSet();
    expect(titles, containsAll(['Page One Series', 'Page Two Series']));
  });

  // Regression (user report 2026-11-01): enrichment ran on the BATCH's
  // group objects while the merged list holds COPIES — scrolled-in cards
  // never displayed the intro the background fetch had just persisted.
  test('scrolled-in cards display their intro (enrichment hits the '
      'merged copies)', () async {
    final src = PagedSource(
      'slow-manga',
      pagesByNo: const {
        1: [SourceSeries(url: 'https://a/p1/', title: 'Page One Series')],
        2: [
          SourceSeries(
            url: 'https://a/p2/',
            title: 'Page Two Series',
            coverUrl: 'https://a/c2.jpg',
          ),
        ],
      },
      details: const {
        'https://a/p2/': SourceSeriesDetail(
          title: 'Page Two Series',
          description: 'intro p2',
          chapters: [
            SourceChapter(
              url: 'https://a/p2/c1/',
              title: 'ตอนที่ 1',
              number: 1,
            ),
          ],
        ),
      },
    );
    final other = FakeSource('go-manga', latestResults: const []);
    final db = await openTestDb();
    final scoped = BrowseRepo(
      sources: [src, other],
      seriesDao: SeriesDao(db),
      chaptersDao: ChaptersDao(db),
      libraryDao: LibraryDao(db),
      tagsDao: TagsDao(db),
      historyDao: SearchHistoryDao(db),
      seriesRepo: SeriesRepo(
        sources: [src, other],
        seriesDao: SeriesDao(db),
        chaptersDao: ChaptersDao(db),
        tagsDao: TagsDao(db),
        libraryDao: LibraryDao(db),
        downloadsDao: DownloadsDao(db),
        settingsDao: SettingsDao(db),
      ),
    );
    final c = BrowseController(scoped);
    await c.ensureLoaded();
    await c.loadMore();
    // Enrichment is fire-and-forget background — pump until it lands.
    var landed = false;
    for (var i = 0; i < 200 && !landed; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
      for (final g in c.state.groups) {
        if (g.displayTitle == 'Page Two Series' &&
            (g.dbDescription ?? '').isNotEmpty) {
          landed = true;
        }
      }
    }
    expect(
      landed,
      isTrue,
      reason: 'the merged (visible) copy must carry the intro',
    );
  });

  // Regression (on-device 2026-10-19): toggling site filters back-to-back
  // let an OLDER in-flight fetch finish last and overwrite the feed with
  // results for a filter the user had already changed away from.
  test('a stale fetch never overwrites a newer filter result', () async {
    final slow = SlowFirstSource(
      'slow-manga',
      latestResults: const [
        SourceSeries(url: 'https://a/stale/', title: 'Stale Slow Series'),
      ],
    );
    final fast = FakeSource(
      'go-manga',
      latestResults: const [
        SourceSeries(url: 'https://b/fresh/', title: 'Fresh Fast Series'),
      ],
    );
    final db = await openTestDb();
    final scopedRepo = BrowseRepo(
      sources: [slow, fast],
      seriesDao: SeriesDao(db),
      chaptersDao: ChaptersDao(db),
      libraryDao: LibraryDao(db),
      tagsDao: TagsDao(db),
      historyDao: SearchHistoryDao(db),
      seriesRepo: SeriesRepo(
        sources: [slow, fast],
        seriesDao: SeriesDao(db),
        chaptersDao: ChaptersDao(db),
        tagsDao: TagsDao(db),
        libraryDao: LibraryDao(db),
        downloadsDao: DownloadsDao(db),
        settingsDao: SettingsDao(db),
      ),
    );

    final c = BrowseController(scopedRepo);
    // Filter to slow-manga only (stale fetch #1, delayed), then clear the
    // filter (fetch #2 completes instantly). Fetch #1 finishes LAST.
    unawaited(c.toggleSource('slow-manga'));
    await Future<void>.delayed(const Duration(milliseconds: 20));
    unawaited(c.toggleSource('slow-manga'));
    await Future<void>.delayed(const Duration(milliseconds: 400));

    expect(c.state.activeSourceIds, isEmpty);
    expect(c.state.loading, isFalse);
    // The stale slow-only result must NOT have won: the all-sources feed
    // contains BOTH series.
    final titles = c.state.groups.map((g) => g.primary.title).toSet();
    expect(titles, containsAll(['Stale Slow Series', 'Fresh Fast Series']));
  });

  test(
    'scoped controller never queries sources outside its universe',
    () async {
      final c = BrowseController(repo, scopeSourceIds: {'go-manga'});
      await c.ensureLoaded();
      expect(c.state.groups, hasLength(1));
      expect(c.state.groups.first.primary.sourceId, 'go-manga');
      // Selecting only an out-of-scope source yields nothing (never "all").
      await c.toggleSource('slow-manga');
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(c.state.groups, isEmpty);
    },
  );

  // ---- Paging under a filter (user report 2026-12-04: "with a tag or a
  // novel-only filter it never scrolls to load more"; "show only 18+" +
  // novel showed the same 5–6 cards forever). ----

  test('an empty filtered view keeps paging until the filter matches',
      () async {
    final (r, _, _) = await pagedRepo([
      PagedSource('slow-manga', pagesByNo: const {
        1: [
          SourceSeries(url: 'https://a/p1/', title: 'Manhwa One', type: 'manhwa'),
        ],
        2: [
          SourceSeries(url: 'https://a/p2/', title: 'Manhwa Two', type: 'manhwa'),
        ],
        3: [
          SourceSeries(url: 'https://a/p3/', title: 'Novel Three', type: 'novel'),
        ],
      }),
    ]);
    final c = BrowseController(r);
    await c.ensureLoaded();
    c.setFilters(const BrowseFilters(types: {'novel'}));
    await settleBackground();
    expect(c.visibleCount, 0);

    await c.fillIfShort();
    expect(c.state.page, 2);
    expect(c.visibleCount, 0, reason: 'page 2 has no novel — the burst goes on');
    expect(c.state.filling, isTrue);
    expect(c.state.morePaused, isFalse);

    await c.fillIfShort();
    expect(c.state.page, 3);
    expect(c.visibleCount, 1, reason: 'the novel on page 3 now shows');
    expect(
      c.state.filling,
      isTrue,
      reason: 'the SCREEN ends the burst once the view is full',
    );
    c.stopFill();
    expect(c.state.filling, isFalse);
  });

  test('a burst pauses after too many silent pages; load more resumes it',
      () async {
    final (r, _, _) = await pagedRepo([
      PagedSource('slow-manga', pagesByNo: {
        for (var p = 1; p <= 12; p++)
          p: [
            SourceSeries(url: 'https://a/p$p/', title: 'Manhwa Page $p'),
          ],
      }),
    ]);
    final c = BrowseController(r);
    await c.ensureLoaded();
    c.setFilters(const BrowseFilters(types: {'novel'}));
    await settleBackground();

    var pulled = 0;
    while (!c.state.morePaused && pulled < 10) {
      await c.fillIfShort();
      pulled++;
    }
    // A type filter may need detail pages → the shorter burst budget.
    expect(pulled, BrowseController.maxEmptyDetailPages);
    expect(c.state.page, 1 + BrowseController.maxEmptyDetailPages);
    expect(c.state.filling, isFalse);
    expect(c.visibleCount, 0);

    // Paused: the automatic path stops here — never an endless fetch.
    final page = c.state.page;
    await c.fillIfShort();
    expect(c.state.page, page);

    // The explicit "load more" starts a fresh burst.
    await c.loadMore();
    expect(c.state.morePaused, isFalse);
    expect(c.state.page, page + 1);
  });

  // Regression (2026-12-04): the progressive feed paints after the FIRST
  // source and flips `loading` off while the slow sites still stream. A
  // load-more fired in that window bumped the fetch sequence, so every
  // remaining page-1 partial and the final emission looked superseded —
  // the feed kept only the fast sites' cards.
  test('no page 2 while page 1 is still streaming', () async {
    final slow = FakeSource(
      'slow-manga',
      latestResults: const [
        SourceSeries(url: 'https://a/slow/', title: 'Slow Series'),
      ],
    )..latestDelay = const Duration(milliseconds: 250);
    final fast = FakeSource(
      'go-manga',
      latestResults: const [
        SourceSeries(url: 'https://b/fast/', title: 'Fast Series'),
      ],
    );
    final (r, _, _) = await pagedRepo([slow, fast]);
    final c = BrowseController(r);
    unawaited(c.ensureLoaded());
    // The fast site's partial paints early (loading off, 1 card).
    for (var i = 0; i < 200 && (c.state.loading || c.state.groups.isEmpty); i++) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    expect(c.state.loading, isFalse);
    expect(c.state.groups, hasLength(1));

    await c.loadMore(); // must be refused while page 1 streams
    expect(c.state.page, 0);

    await Future<void>.delayed(const Duration(milliseconds: 500));
    expect(c.state.page, 1);
    expect(c.state.groups, hasLength(2), reason: 'the slow site kept its cards');
    expect(c.state.endReached, isFalse);
  });

  // Regression (2026-12-04): BrowseRepo.enrichGroups reads its first 120
  // groups only — a feed page is wider, and the cards past the window
  // never received their stored row, so a filter could not match them.
  test('cards past the hydration window get their stored row', () async {
    final now = DateTime.now().millisecondsSinceEpoch;
    final (r, seriesDao, tagsDao) = await pagedRepo([
      PagedSource('slow-manga', pagesByNo: {
        1: [
          SourceSeries(url: 'https://a/p1/', title: 'First Page Series'),
        ],
        // 130 titles too DIFFERENT to merge with each other (the fuzzy
        // merge would fold "Deep 1", "Deep 2"… into one card).
        2: [
          for (var i = 0; i < 130; i++)
            SourceSeries(url: 'https://a/deep/$i/', title: deepTitle(i)),
        ],
      }),
    ]);
    // Visited once before: the LAST card of page 2 has a stored adult tag.
    final sid = await seriesDao.insert(
      Series(
        title: deepTitle(129),
        titleNorm: normalizeTitle(deepTitle(129)),
        createdAt: now,
        updatedAt: now,
      ),
    );
    await tagsDao.setForSeries(sid, ['18+']);
    final c = BrowseController(r);
    await c.ensureLoaded();
    c.setFilters(const BrowseFilters(hideAdult: true));
    await c.loadMore();
    // 1 (page 1) + 129 (page 2 minus the stored-adult card) = 130.
    expect(
      c.visibleCount,
      130,
      reason: 'the card at index 130 hides like any stored-adult card',
    );
  });

  // Regression (user report 2026-12-04): "show only 18+" + novel showed
  // only the cards that happened to have a stored row. No main-feed
  // listing carries tags or an adult flag, so every other card was
  // rejected as unknown forever — the feed now detail-judges them.
  test('a filter that needs detail pages judges loaded cards — matches appear',
      () async {
    final now = DateTime.now().millisecondsSinceEpoch;
    final src = PagedSource(
      'slow-manga',
      pagesByNo: {
        1: [
          SourceSeries(
            url: 'https://a/x/',
            title: 'Novel X',
            type: 'novel',
            coverUrl: 'https://a/x.jpg',
            lastUpdatedMs: now,
          ),
          SourceSeries(
            url: 'https://a/y/',
            title: 'Manga Y',
            type: 'manga',
            coverUrl: 'https://a/y.jpg',
            lastUpdatedMs: now,
          ),
        ],
      },
      details: const {
        'https://a/x/': SourceSeriesDetail(
          title: 'Novel X',
          description: 'intro x',
          tags: ['18+', 'โรแมนติก'],
          type: 'novel',
          status: 'ongoing',
          chapters: [],
        ),
      },
    );
    final (r, seriesDao, _) = await pagedRepo([src]);
    // Y already owns a complete stored row (dated by its listing) — the
    // generic backfill has nothing to fetch for it either.
    await seriesDao.insert(
      Series(
        title: 'Manga Y',
        titleNorm: normalizeTitle('Manga Y'),
        type: 'manga',
        description: 'intro y',
        createdAt: now,
        updatedAt: now,
      ),
    );
    final c = BrowseController(r);
    await c.ensureLoaded();
    c.setFilters(const BrowseFilters(types: {'novel'}, onlyAdult: true));
    expect(
      c.visibleCount,
      0,
      reason: 'the 18+ tag only exists on the detail page',
    );
    // Judged in the background — pump until the match lands.
    var landed = false;
    for (var i = 0; i < 400 && !landed; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
      landed = c.visibleCount == 1 && !c.state.filling;
    }
    expect(landed, isTrue, reason: 'the stored 18+ tag makes the novel show');
    // Let the generic backfill run its course before counting fetches.
    await Future<void>.delayed(const Duration(milliseconds: 300));
    expect(
      src.detailCalls,
      1,
      reason: 'only the novel was judged — the manga card is ruled out by '
          'its listing type, and the backfill never repeats the fetch',
    );
  });
}

/// 130 pairwise-distinct titles (8 pseudo-random letters, no shared
/// prefix — a common word inflates Jaro–Winkler past the 0.95 merge band
/// even for unrelated titles). Two random strings share too few letters
/// for the fuzzy merge to fold them into one card.
String deepTitle(int i) {
  var n = (i * 2654435761 + 1013904223) % 208827064576; // 26^8
  final letters = StringBuffer();
  for (var k = 0; k < 8; k++) {
    letters.writeCharCode(97 + n % 26);
    n ~/= 26;
  }
  return letters.toString();
}

/// Fresh DB + repo over [sources] (each paging test needs its own).
Future<(BrowseRepo, SeriesDao, TagsDao)> pagedRepo(List<Source> sources) async {
  final db = await openTestDb();
  final seriesDao = SeriesDao(db);
  final tagsDao = TagsDao(db);
  return (
    BrowseRepo(
      sources: sources,
      seriesDao: seriesDao,
      chaptersDao: ChaptersDao(db),
      libraryDao: LibraryDao(db),
      tagsDao: tagsDao,
      historyDao: SearchHistoryDao(db),
      seriesRepo: SeriesRepo(
        sources: sources,
        seriesDao: seriesDao,
        chaptersDao: ChaptersDao(db),
        tagsDao: tagsDao,
        libraryDao: LibraryDao(db),
        downloadsDao: DownloadsDao(db),
        settingsDao: SettingsDao(db),
      ),
    ),
    seriesDao,
    tagsDao,
  );
}

/// Lets the post-replace background chain (hydrate → filter judge →
/// backfill) get past its state-flag steps, so a test's own fill calls
/// are never refused by a pipeline the chain started.
Future<void> settleBackground() async {
  await pumpEventQueue();
  await Future<void>.delayed(const Duration(milliseconds: 300));
  await pumpEventQueue();
}
