import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite/sqflite.dart' show Database;

import 'package:star_codex/core/utils/title_match.dart';
import 'package:star_codex/data/dao/chapters_dao.dart';
import 'package:star_codex/data/dao/library_dao.dart';
import 'package:star_codex/data/dao/search_history_dao.dart';
import 'package:star_codex/data/dao/series_dao.dart';
import 'package:star_codex/data/dao/settings_dao.dart';
import 'package:star_codex/data/dao/tags_dao.dart';
import 'package:star_codex/data/repo/browse_repo.dart';
import 'package:star_codex/data/repo/series_repo.dart';
import 'package:star_codex/data/sources/source_api.dart';

import 'fake_source.dart';
import 'helpers.dart';

BrowseCandidate cand(
  String source,
  String title, {
  int? hint,
  String? type,
  String? urlPrefix = 'x',
  String? cover,
  int? updated,
  bool adult = false,
  bool ai = false,
  bool countsPaid = false,
}) => BrowseCandidate(
  sourceId: source,
  referer: 'https://r/',
  url: 'https://s/$urlPrefix/${title.hashCode}/',
  title: title,
  chapterCountHint: hint,
  type: type,
  coverUrl: cover,
  lastUpdatedMs: updated,
  isAdult: adult,
  isAi: ai,
  listingCountsPaid: countsPaid,
);

void main() {
  group('mergeIntoGroups (Plan/07 §3)', () {
    test('same title on two sources merges into one group', () {
      final groups = mergeIntoGroups(const [], [
        cand('a', 'Nano Machine', hint: 920),
        cand('b', 'nano machine (แปลไทย)', hint: 900),
      ]);
      expect(groups, hasLength(1));
      expect(groups.first.members, hasLength(2));
      expect(groups.first.chapterCount, 920);
      expect(groups.first.primary.sourceId, 'a'); // most chapters
    });

    test('different titles stay separate', () {
      final groups = mergeIntoGroups(const [], [
        cand('a', 'Solo Leveling', hint: 100),
        cand('b', 'Solo Max-Level Newbie', hint: 200),
      ]);
      expect(groups, hasLength(2));
    });

    test('duplicate (source,url) across pages is dropped', () {
      final first = mergeIntoGroups(const [], [
        cand('a', 'Nano Machine', hint: 10),
      ]);
      final second = mergeIntoGroups(first, [
        cand('a', 'Nano Machine', hint: 10),
        cand('a', 'Nano Machine ch.2 page', hint: 11, urlPrefix: 'y'),
      ]);
      expect(second, hasLength(2)); // dupe dropped, page-2 hit is new url
    });

    test('similar band pairs annotated, not merged', () {
      final groups = mergeIntoGroups(const [], [
        cand('a', 'Overgeared', hint: 100),
        cand('b', 'ovegeared', hint: 90), // typo'd mirror title
      ]);
      expect(groups, hasLength(2));
      final i = groups.indexWhere((g) => g.displayTitle == 'Overgeared');
      final j = 1 - i;
      expect(groups[i].similarTo, contains(j));
      expect(groups[j].similarTo, contains(i));
      expect(merges(TitleMatchKind.similar), isFalse);
    });

    test('displayTitle prefers Thai script (L5)', () {
      // One merged group carrying both scripts; primary is the Latin one.
      final g = SearchGroup([
        cand('a', 'Solo Max-Level Newbie', hint: 900),
        cand('b', 'โซโล่ เลเวลลิ่ง', hint: 100),
      ]);
      expect(g.primary.sourceId, 'a'); // most chapters
      expect(g.displayTitle, 'โซโล่ เลเวลลิ่ง');
    });

    test('card date = freshest of DB + listing stamps (2026-10-22)', () {
      // The DB stamp used to win unconditionally, shadowing a fresh
      // nekopost listing stamp with a stale persisted date.
      final g = SearchGroup([
        cand('a', 'Stale DB', hint: 10, updated: 1729000000000),
      ]);
      g.dbLastUpdatedMs = 1700000000000; // older
      expect(g.lastUpdatedMs, 1729000000000);
      final h = SearchGroup([
        cand('b', 'Older Stamp', hint: 10, updated: 1690000000000),
      ]);
      h.dbLastUpdatedMs = 1729000000000; // DB fresher
      expect(h.lastUpdatedMs, 1729000000000);
    });

    test('coin-shop card shows the FREE count once stored (2026-12-03)', () {
      // pengi's listing said 16 total chapters; only 4 were free. The
      // card must show the free amount, not the site's paid-inclusive
      // total (user report).
      final g = mergeIntoGroups(const [], [
        cand('pengi', 'Coin Shop Title', hint: 16, countsPaid: true),
      ]).single;
      expect(g.chapterCount, 16, reason: 'detail not fetched yet');
      g.dbChapterCount = 4; // chapters table holds free rows only
      expect(g.chapterCount, 4);
    });

    test('a normal source keeps its listing count over a cached DB count',
        () {
      // An older detail fetch may have fewer chapters than the site now
      // lists; non-coin sources must keep the fresh listing hint.
      final g = mergeIntoGroups(const [], [
        cand('madoo-manga', 'Nano Machine', hint: 920),
      ]).single;
      g.dbChapterCount = 900;
      expect(g.chapterCount, 920);
    });
  });

  group('ChaptersDao.countsBySeries (coin-shop card counts)', () {
    late Database db;
    late ChaptersDao chapters;

    setUp(() async {
      db = await openTestDb();
      chapters = ChaptersDao(db);
    });

    tearDown(() => db.close());

    test('counts rows per series in one query', () async {
      final seriesDao = SeriesDao(db);
      final now = DateTime.now().millisecondsSinceEpoch;
      final ids = <int>[];
      for (var i = 0; i < 2; i++) {
        ids.add(await seriesDao.insert(Series(
          title: 'Series $i',
          titleNorm: 'series $i',
          type: 'manhwa',
          origin: 'th',
          status: 'ongoing',
          createdAt: now,
          updatedAt: now,
        )));
      }
      for (var n = 1; n <= 3; n++) {
        await chapters.upsert(Chapter(
          seriesId: ids[0],
          sourceId: 'pengi',
          number: n.toDouble(),
          title: 'ตอนที่ $n',
          url: 'https://pengi.co/read/a/$n',
          fetchedAt: 0,
        ));
      }
      for (var n = 1; n <= 2; n++) {
        await chapters.upsert(Chapter(
          seriesId: ids[1],
          sourceId: 'pengi',
          number: n.toDouble(),
          title: 'ตอนที่ $n',
          url: 'https://pengi.co/read/b/$n',
          fetchedAt: 0,
        ));
      }
      final counts = await chapters.countsBySeries({ids[0], ids[1], 999});
      expect(counts[ids[0]]?['pengi'], 3);
      expect(counts[ids[1]]?['pengi'], 2);
      expect(counts.containsKey(999), isFalse);
      expect(await chapters.countForSeriesSource(ids[0], 'pengi'), 3);
      expect(await chapters.countForSeriesSource(ids[0], 'kairew'), 0);
      expect(await chapters.countForSeriesSource(999, 'pengi'), 0);
    });
  });

  group('needsMaterialization (background date/cover backfill)', () {
    test('madara-style card (cover, no date) needs it', () {
      final g = SearchGroup([
        cand('a', 'Baek XX', hint: 199, cover: 'https://s/c.jpg'),
      ]);
      expect(
        g.needsMaterialization,
        isTrue,
        reason: 'listing tile has no date — detail fetch must backfill',
      );
    });

    test('nekopost-style card (date + cover) is complete', () {
      final g = SearchGroup([
        BrowseCandidate(
          sourceId: 'nekopost',
          referer: 'https://r/',
          url: 'https://s/1',
          title: 'Nano',
          coverUrl: 'https://s/c.jpg',
          lastUpdatedMs: 1729000000000,
        ),
      ]);
      expect(g.needsMaterialization, isFalse);
    });

    test('card with cover but DB date is complete', () {
      final g = SearchGroup([
        cand('a', 'Regressor', hint: 156, cover: 'https://s/c.jpg'),
      ]);
      g.dbLastUpdatedMs = 1729000000000;
      expect(g.needsMaterialization, isFalse);
    });

    test(
      'coverless card (AVIF-skipped / dead tile) needs it even with a date',
      () {
        final g = SearchGroup([cand('a', 'Poison Master', hint: 109)]);
        g.dbLastUpdatedMs = 1729000000000;
        expect(
          g.needsMaterialization,
          isTrue,
          reason: 'cross-probe may find a sibling site cover',
        );
      },
    );
  });

  group('filterGroups (Plan/08 §3, defaults OFF per L1)', () {
    final groups = mergeIntoGroups(const [], [
      cand('a', 'Long Series', hint: 50, type: 'manhwa'),
      cand('a', 'Short Series', hint: 5, type: 'manga'),
      cand('a', 'Oneshot', hint: 1, type: 'manga'),
    ]);

    test('default filters keep everything', () {
      expect(filterGroups(groups, const BrowseFilters()), hasLength(3));
    });

    test('min chapters = 10 hides short series', () {
      final kept = filterGroups(groups, const BrowseFilters(minChapters: 10));
      expect(kept.map((g) => g.displayTitle), ['Long Series']);
    });

    test('hide oneshot removes 1-chapter entries', () {
      final kept = filterGroups(groups, const BrowseFilters(hideOneshot: true));
      expect(kept, hasLength(2));
    });

    test('type filter keeps matching type only', () {
      final kept = filterGroups(groups, const BrowseFilters(types: {'manhwa'}));
      expect(kept.map((g) => g.displayTitle), ['Long Series']);
    });

    // User request 2026-12-03: Type is multi-select, 18+/AI titles can be
    // hidden, and a card counts as adult/AI only on a real signal.
    test('type filter is multi-select; an empty set filters nothing', () {
      final kept = filterGroups(
        groups,
        const BrowseFilters(types: {'manhwa', 'manga'}),
      );
      expect(kept.map((g) => g.displayTitle),
          ['Long Series', 'Short Series', 'Oneshot']);
      expect(filterGroups(groups, const BrowseFilters(types: {})), hasLength(3));
    });

    test('unknown type fails an active type filter (honesty rule)', () {
      final withUnknown = mergeIntoGroups(const [], [
        cand('a', 'Untyped'),
        cand('a', 'Typed', type: 'novel'),
      ]);
      final kept =
          filterGroups(withUnknown, const BrowseFilters(types: {'novel'}));
      expect(kept.map((g) => g.displayTitle), ['Typed']);
    });

    test('hide 18+: listing flag or a stored adult tag; default stays off',
        () {
      final mixed = mergeIntoGroups(const [], [
        cand('a', 'Listing Adult', adult: true),
        cand('a', 'Tagged Mature'),
        cand('a', 'Plain'),
      ]);
      mixed[1].dbTags = ['Mature', 'Fantasy'];
      expect(mixed.map((g) => g.isAdult), [true, true, false]);
      final kept = filterGroups(mixed, const BrowseFilters(hideAdult: true));
      expect(kept.map((g) => g.displayTitle), ['Plain']);
      expect(
        filterGroups(mixed, const BrowseFilters()),
        hasLength(3),
        reason: 'adult titles simply show "18+" on their chip by default',
      );
    });

    test('only 18+ / only AI keep known matches and drop unknown', () {
      // User request 2026-12-04: the opposite of the hide checkboxes.
      final mixed = mergeIntoGroups(const [], [
        cand('a', 'Adult Title', adult: true),
        cand('a', 'AI Title', ai: true),
        cand('a', 'Plain Title'),
      ]);
      expect(
        filterGroups(mixed, const BrowseFilters(onlyAdult: true))
            .map((g) => g.displayTitle),
        ['Adult Title'],
      );
      expect(
        filterGroups(mixed, const BrowseFilters(onlyAi: true))
            .map((g) => g.displayTitle),
        ['AI Title'],
      );
      // Unknown is not a match — the filter never guesses.
      expect(filterGroups(mixed, const BrowseFilters(onlyAdult: true)),
          hasLength(1));
      expect(
        filterGroups(mixed, const BrowseFilters()).map((g) => g.displayTitle),
        ['Adult Title', 'AI Title', 'Plain Title'],
      );
    });

    test('adult tag markers are narrow — ordinary tags never match', () {
      for (final tag in [
        '18+',
        'นิยาย 18+',
        'Adult',
        'เฉพาะผู้ใหญ่',
        'Mature Themes',
        'Smut',
        'R18',
        'NSFW',
      ]) {
        expect(isAdultTag(tag), isTrue, reason: tag);
      }
      for (final tag in [
        'Ecchi',
        'Romance',
        'School Life',
        'Action',
        'ประถม',
        'Aion',
      ]) {
        expect(isAdultTag(tag), isFalse, reason: tag);
      }
    });

    test('hide AI: AI-section listing or the stored AI tag', () {
      final mixed = mergeIntoGroups(const [], [
        cand('a', 'From Ai Feed', ai: true),
        cand('a', 'Tagged Ai'),
        cand('a', 'Human'),
      ]);
      mixed[1].dbTags = ['AI', 'Fantasy'];
      expect(isAiTag('ai'), isTrue);
      expect(isAiTag('Aion'), isFalse, reason: 'exact match only');
      expect(mixed.map((g) => g.isAi), [true, true, false]);
      final kept = filterGroups(mixed, const BrowseFilters(hideAi: true));
      expect(kept.map((g) => g.displayTitle), ['Human']);
    });

    test('copyWith: clearTypes empties a multi-select; hide flags default off',
        () {
      const filters = BrowseFilters(
        types: {'manga'},
        hideAdult: true,
        hideAi: true,
      );
      expect(filters.isDefault, isFalse);
      expect(filters.copyWith(clearTypes: true).types, isEmpty);
      expect(filters.copyWith(types: {'novel'}).types, {'novel'});
      const fresh = BrowseFilters();
      expect(fresh.hideAdult, isFalse);
      expect(fresh.hideAi, isFalse);
      expect(fresh.isDefault, isTrue);
    });
  });

  group('sortGroups (user request 2026-10-20)', () {
    // Alpha(db 1000), Bravo(listing 3000), Charlie(no date), Delta(db 2000),
    // Echo(no date).
    List<SearchGroup> datedGroups() {
      final groups = mergeIntoGroups(const [], [
        cand('a', 'Alpha'),
        cand('a', 'Bravo', updated: 3000),
        cand('a', 'Charlie'),
        cand('a', 'Delta'),
        cand('a', 'Echo'),
      ]);
      groups[0].dbLastUpdatedMs = 1000;
      groups[3].dbLastUpdatedMs = 2000;
      return groups;
    }

    test('latest update (default): dated desc, unknown dates last, stable', () {
      final sorted = sortGroups(datedGroups(), BrowseSortOrder.latestUpdate);
      expect(sorted.map((g) => g.displayTitle), [
        'Bravo',
        'Delta',
        'Alpha',
        'Charlie',
        'Echo',
      ]);
    });

    test('oldest update: dated asc, unknown dates STILL last', () {
      final sorted = sortGroups(datedGroups(), BrowseSortOrder.oldestUpdate);
      expect(sorted.map((g) => g.displayTitle), [
        'Alpha',
        'Delta',
        'Bravo',
        'Charlie',
        'Echo',
      ]);
    });

    test('chapter sorts: desc/asc with null hints last in both directions', () {
      final groups = mergeIntoGroups(const [], [
        cand('a', 'Mid', hint: 10),
        cand('a', 'Big', hint: 50),
        cand('a', 'NoHint'),
        cand('a', 'Tiny', hint: 1),
      ]);
      expect(
        sortGroups(
          groups,
          BrowseSortOrder.chaptersDesc,
        ).map((g) => g.displayTitle),
        ['Big', 'Mid', 'Tiny', 'NoHint'],
      );
      expect(
        sortGroups(
          groups,
          BrowseSortOrder.chaptersAsc,
        ).map((g) => g.displayTitle),
        ['Tiny', 'Mid', 'Big', 'NoHint'],
      );
    });

    test('stable: equal keys keep listing order in every direction', () {
      final groups = mergeIntoGroups(const [], [
        cand('a', 'First', updated: 1000, hint: 7),
        cand('a', 'Second', updated: 1000, hint: 7),
        cand('a', 'Third', updated: 1000, hint: 7),
      ]);
      for (final order in BrowseSortOrder.values) {
        expect(sortGroups(groups, order).map((g) => g.displayTitle), [
          'First',
          'Second',
          'Third',
        ], reason: '$order must not shuffle ties');
      }
    });

    test('popular keeps the server order (merged sort section 2026-10-21)', () {
      final groups = mergeIntoGroups(const [], [
        cand('a', 'Tall', hint: 10, updated: 1000),
        cand('a', 'Short', hint: 1, updated: 9000),
      ]);
      final out = sortGroups(groups, BrowseSortOrder.popular);
      expect(out.map((g) => g.displayTitle), [
        'Tall',
        'Short',
      ], reason: 'a client re-sort would erase the popularity order');
      expect(
        const BrowseFilters(sort: BrowseSortOrder.popular).isDefault,
        isFalse,
        reason: 'ยอดนิยม is a non-default choice — badge shows',
      );
    });

    test(
      'BrowseFilters: default sort latestUpdate; non-default flips badge',
      () {
        const filters = BrowseFilters();
        expect(filters.sort, BrowseSortOrder.latestUpdate);
        expect(filters.isDefault, isTrue);
        final changed = filters.copyWith(sort: BrowseSortOrder.chaptersDesc);
        expect(changed.isDefault, isFalse);
        expect(changed.copyWith().sort, BrowseSortOrder.chaptersDesc);
        expect(
          filters.copyWith(sort: BrowseSortOrder.oldestUpdate).isDefault,
          isFalse,
        );
      },
    );
  });

  group('BrowseRepo', () {
    late Database db;
    late SeriesDao seriesDao;
    late ChaptersDao chaptersDao;
    late LibraryDao libraryDao;
    late TagsDao tagsDao;
    late SearchHistoryDao historyDao;

    setUp(() async {
      db = await openTestDb();
      seriesDao = SeriesDao(db);
      chaptersDao = ChaptersDao(db);
      libraryDao = LibraryDao(db);
      tagsDao = TagsDao(db);
      historyDao = SearchHistoryDao(db);
    });

    BrowseRepo repoWith(List<FakeSource> sources) => BrowseRepo(
      sources: sources,
      seriesDao: seriesDao,
      chaptersDao: chaptersDao,
      libraryDao: libraryDao,
      tagsDao: tagsDao,
      historyDao: historyDao,
      seriesRepo: SeriesRepo(
        sources: sources,
        seriesDao: seriesDao,
        chaptersDao: chaptersDao,
        tagsDao: tagsDao,
        libraryDao: libraryDao,
        downloadsDao: DownloadsDao(db),
        settingsDao: SettingsDao(db),
      ),
    );

    test('search groups across sources and records history', () async {
      final a = FakeSource(
        'a',
        searchResults: {
          'nano': [
            const SourceSeries(
              url: 'https://a/nano-machine/',
              title: 'Nano Machine',
              chapterCountHint: 920,
              type: 'manhwa',
            ),
          ],
        },
      );
      final b = FakeSource(
        'b',
        searchResults: {
          'nano': [
            const SourceSeries(
              url: 'https://b/nano-machine/',
              title: 'nano machine (แปลไทย)',
              chapterCountHint: 900,
            ),
          ],
        },
      );
      final page = await repoWith([a, b]).search(' nano ');
      expect(page.groups, hasLength(1));
      expect(page.groups.first.members, hasLength(2));
      expect(page.failures, isEmpty);
      expect(await historyDao.recent(), ['nano']); // trimmed, recorded once
    });

    test('hideYaoi drops yaoi-chipped cards only (Mix tab, 2026-10-28)',
        () async {
      final a = FakeSource(
        'mangary',
        latestResults: const [
          SourceSeries(
            url: 'https://mangary.com/content/jinx',
            title: 'Jinx',
            genres: ['Drama - ดราม่า', 'Yaoi - มังงะวาย'],
          ),
          SourceSeries(
            url: 'https://mangary.com/content/solo',
            title: 'Solo Hunter',
            genres: ['Action - แอ็กชั่น'],
          ),
        ],
      );
      final repo = repoWith([a]);
      final filtered = await repo.latest(hideYaoi: true);
      expect(filtered.groups, hasLength(1));
      expect(filtered.groups.first.members.first.title, 'Solo Hunter');
      final unfiltered = await repo.latest();
      expect(unfiltered.groups, hasLength(2));
    });

    test('search: hideYaoi drops yaoi results (Mix tab, 2026-11-01)',
        () async {
      final a = FakeSource(
        'mangary',
        searchResults: {
          'divorce': const [
            SourceSeries(
              url: 'https://mangary.com/content/night-after',
              title: 'The Night After the Divorce',
              genres: ['Yaoi - มังงะวาย'],
            ),
            SourceSeries(
              url: 'https://mangary.com/content/solo',
              title: 'Solo Hunter',
              genres: ['Romance - โรแมนติก'],
            ),
          ],
        },
      );
      final repo = repoWith([a]);
      final filtered = await repo.search('divorce', hideYaoi: true);
      expect(filtered.groups, hasLength(1));
      expect(filtered.groups.first.members.first.title, 'Solo Hunter');
      final unfiltered = await repo.search('divorce');
      expect(unfiltered.groups, hasLength(2));
    });

    test('progressive onPartial emits before the slow source lands',
        () async {
      final fast = FakeSource(
        'fast',
        latestResults: const [
          SourceSeries(url: 'https://f/1', title: 'Fast One'),
        ],
      );
      final slow = FakeSource('slow', latestResults: const []);
      slow.latestDelay = const Duration(milliseconds: 120);
      final partials = <int>[];
      final page = await repoWith([fast, slow]).latest(
        onPartial: (p) async => partials.add(p.groups.length),
      );
      expect(page.groups, hasLength(1));
      expect(partials.first, 1); // the fast source painted immediately
    });

    test('one failing source never blanks results (Plan/08)', () async {
      final a = FakeSource('a', error: SourceException.cloudflare('a'));
      final b = FakeSource(
        'b',
        searchResults: {
          'nano': [
            const SourceSeries(url: 'https://b/n/', title: 'Nano Machine'),
          ],
        },
      );
      final page = await repoWith([a, b]).search('nano');
      expect(page.groups, hasLength(1));
      expect(page.failures, hasLength(1));
      expect(page.failures.first.sourceId, 'a');
    });

    test('blocked-search sources report cloudflare failures', () async {
      final blocked = FakeSource('up', error: SourceException.cloudflare('up'));
      final page = await repoWith([blocked]).search('x');
      expect(page.groups, isEmpty);
      expect(page.failures.first.error, isA<SourceException>());
    });

    test('Bookstore feed: an undated site sorts inside its own round',
        () async {
      // kairew's listing carries no stamps (site order only); the other
      // coin shops date their cards.
      final kairew = FakeSource('kairew', latestResults: const [
        SourceSeries(url: 'https://k/1', title: 'K1'),
        SourceSeries(url: 'https://k/2', title: 'K2'),
      ]);
      final readtoon = FakeSource('readtoon', latestResults: const [
        SourceSeries(url: 'https://r/1', title: 'R1', lastUpdatedMs: 9000),
        SourceSeries(url: 'https://r/2', title: 'R2', lastUpdatedMs: 3000),
      ]);
      final chaply = FakeSource('chaply', latestResults: const [
        SourceSeries(url: 'https://c/1', title: 'C1', lastUpdatedMs: 8000),
        SourceSeries(url: 'https://c/2', title: 'C2', lastUpdatedMs: 1000),
      ]);
      final repo = repoWith([kairew, readtoon, chaply]);
      String title(SearchGroup g) => g.members.first.title;
      List<String> ordered(BrowsePage page, {bool neighbours = false}) =>
          [
            for (final g in sortGroups(
              page.groups,
              BrowseSortOrder.latestUpdate,
              undatedFollowNeighbours: neighbours,
            ))
              title(g),
          ];

      // Main-tab rules: undated cards sink under every dated one.
      expect(ordered(await repo.latest()), ['R1', 'C1', 'R2', 'C2', 'K1', 'K2']);

      // Bookstore rules: round-robin + neighbour borrowing keeps kairew
      // visible between the dated sites, newest round first.
      final fed = await repo.latest(interleave: true);
      expect(
        ordered(fed, neighbours: true),
        ['K1', 'R1', 'C1', 'K2', 'R2', 'C2'],
      );
      // The card itself still carries no date (ordering only).
      expect(
        fed.groups.firstWhere((g) => title(g) == 'K1').lastUpdatedMs,
        isNull,
      );
    });

    test('empty query returns nothing and records nothing', () async {
      final page = await repoWith([]).search('   ');
      expect(page.groups, isEmpty);
      expect(await historyDao.recent(), isEmpty);
    });

    test('history dedupes, newest first, capped at 10 by dao', () async {
      final repo = repoWith([]);
      for (var i = 1; i <= 12; i++) {
        await repo.search('q$i');
      }
      await repo.search('q3'); // bump to newest
      final recent = await historyDao.recent(limit: 10);
      expect(recent.first, 'q3');
      expect(recent, hasLength(10));
      expect(recent.contains('q1'), isFalse); // oldest fell off
    });

    test(
      'materializeIncompleteGroups backfills dates on EVERY undated card',
      () async {
        // User report 2026-10-20: most search cards showed no last-update
        // while their detail pages had every chapter stamp — the pass used
        // to stop after a budget of 12. Here 16 cover-bearing but dateless
        // cards must ALL get their newest-chapter stamp even with the
        // cross-probe budget at 0 (dates must not depend on the probe).
        // Detail titles deliberately DIFFER from the tile titles (each
        // site's Thai subtitle differs — the live Overgeared case), so a
        // date landing here can only come from the materialize pass
        // writing the row it already knows onto the card, never from a
        // title-norm lookup.
        // Real seeded source id — series_sources FKs to `sources`.
        const names = [
          'Alpha',
          'Bravo',
          'Charlie',
          'Delta',
          'Echo',
          'Foxtrot',
          'Golf',
          'Hotel',
          'India',
          'Juliet',
          'Kilo',
          'Lima',
          'Mike',
          'November',
          'Oscar',
          'Papa',
        ];
        final src = FakeSource(
          'slow-manga',
          searchResults: {
            'q': [
              for (var i = 0; i < names.length; i++)
                SourceSeries(
                  url: 'https://s/$i/',
                  title: names[i],
                  coverUrl: 'https://s/c$i.jpg', // cover fine → date is the gap
                ),
            ],
          },
          details: {
            for (var i = 0; i < names.length; i++)
              'https://s/$i/': SourceSeriesDetail(
                title: '${names[i]} จ้าวแห่งบททดสอบ',
                chapters: [
                  SourceChapter(
                    url: 'https://s/$i/c1/',
                    title: 'ตอนที่ 1',
                    number: 1,
                    uploadedAt: 1700000000000 + i,
                  ),
                ],
              ),
          },
        );
        final repo = repoWith([src]);
        final page = await repo.search('q');
        expect(page.groups, hasLength(names.length));
        // No onCardDone enrichment — the direct row→card write is the only
        // path under test.
        await repo.materializeIncompleteGroups(page.groups, budget: 0);
        expect(
          src.detailCalls,
          names.length,
          reason: 'every undated card needs its detail fetch',
        );
        for (final g in page.groups) {
          expect(
            g.dbLastUpdatedMs,
            isNotNull,
            reason: '${g.displayTitle} stayed dateless',
          );
        }
        // Persisted + session-memoized: a re-presented page fetches nothing.
        final again = await repo.search('q');
        await repo.materializeIncompleteGroups(again.groups, budget: 0);
        expect(src.detailCalls, names.length);
      },
    );

    test(
      'stale dated cards get a background re-check; fresh ones do not',
      () async {
        // User report 2026-10-22: site tiles said "16 ชั่วโมงที่แล้ว" while
        // app cards showed 3–6 days — the persisted date froze at the first
        // materialization and nothing ever re-checked the site. ts/madara
        // listing tiles carry no timestamps, so the detail chapters are the
        // only fresh date signal: a dated card older than the 6 h window
        // must re-fetch; a card the listing itself stamps fresh must not.
        final nowMs = DateTime.now().millisecondsSinceEpoch;
        const staleUrl = 'https://s/stale/';
        const freshUrl = 'https://s/fresh/';
        final src = FakeSource(
          'slow-manga',
          details: {
            staleUrl: SourceSeriesDetail(
              title: 'Stale Card',
              chapters: [
                SourceChapter(
                  url: 'https://s/stale/c9/',
                  title: 'ตอนที่ 9',
                  number: 9,
                  uploadedAt: 1700000000000,
                ),
              ],
            ),
            freshUrl: SourceSeriesDetail(
              title: 'Fresh Card',
              chapters: [
                SourceChapter(
                  url: 'https://s/fresh/c2/',
                  title: 'ตอนที่ 2',
                  number: 2,
                  uploadedAt: 1700000000001,
                ),
              ],
            ),
          },
        );
        final repo = repoWith([src]);
        SearchGroup card(String url, String title, int stamp) => SearchGroup([
          BrowseCandidate(
            sourceId: 'slow-manga',
            referer: 'https://r/',
            url: url,
            title: title,
            coverUrl: 'https://s/c.jpg',
            lastUpdatedMs: stamp,
          ),
        ]);
        final stale = card(
          staleUrl,
          'Stale Card',
          nowMs - const Duration(days: 7).inMilliseconds,
        );
        final fresh = card(
          freshUrl,
          'Fresh Card',
          nowMs - const Duration(hours: 1).inMilliseconds,
        );
        // Class 3 (2026-10-24) now detail-fetches fresh UNDESCRIBED cards;
        // this test is about the DATE re-check window, so the fresh card
        // must be COMPLETE (dated + described) to stay skipped.
        fresh.dbDescription = 'intro already here';

        await repo.materializeIncompleteGroups([stale, fresh], budget: 0);
        expect(
          src.detailCalls,
          1,
          reason: 'only the 7-day-old card is older than the 6 h window',
        );
        expect(
          stale.dbLastUpdatedMs,
          1700000000000,
          reason: 're-check re-applies the row: chapter stamp lands on card',
        );
        expect(fresh.dbLastUpdatedMs, isNull);

        // Within the window a re-presented card never re-attempts…
        await repo.materializeIncompleteGroups([stale, fresh], budget: 0);
        expect(src.detailCalls, 1);
        // …but staleAfter: Duration.zero unlocks an immediate re-attempt
        // (both cards re-fetch — fresh card included, every attempt older
        // than zero is stale).
        await repo.materializeIncompleteGroups(
          [stale, fresh],
          budget: 0,
          staleAfter: Duration.zero,
        );
        expect(src.detailCalls, 3);
      },
    );

    test('stale re-check prefers the homepage-grid stamp (precise)', () async {
      // User reports 2026-10-22: chapterdate rows are date-only in a
      // lagging site timezone (go-manga read 16 h for a 6 h chapter,
      // dark-manga สักครู่ for a 2-minute one) — the grids carry the real
      // relative labels, so a grid hit must replace the detail re-fetch
      // AND write the precise stamp into the link row.
      final nowMs = DateTime.now().millisecondsSinceEpoch;
      const gridStampMs = 1700000009999; // fixed point for exact compare
      final src = FakeSource(
        'slow-manga',
        details: {
          'https://s/myst/': SourceSeriesDetail(
            title: 'Myst Might Mayhem',
            chapters: [
              SourceChapter(
                url: 'https://s/myst/c1/',
                title: 'ตอนที่ 1',
                number: 1,
                uploadedAt: 1700000000000,
              ),
            ],
          ),
          'https://s/nogrid/': SourceSeriesDetail(
            title: 'No Grid Hit',
            chapters: [
              SourceChapter(
                url: 'https://s/nogrid/c1/',
                title: 'ตอนที่ 1',
                number: 1,
                uploadedAt: 1700000000001,
              ),
            ],
          ),
        },
      );
      src.recentStampsResult = [
        SourceRecentStamp('Myst Might Mayhem', 'https://s/myst/', gridStampMs),
      ];
      final repo = repoWith([src]);
      SearchGroup card(String url, String title) => SearchGroup([
        BrowseCandidate(
          sourceId: 'slow-manga',
          referer: 'https://r/',
          url: url,
          title: title,
          coverUrl: 'https://s/c.jpg',
          lastUpdatedMs: nowMs - const Duration(days: 7).inMilliseconds,
        ),
      ]);
      final myst = card('https://s/myst/', 'Myst Might Mayhem');
      final nogrid = card('https://s/nogrid/', 'No Grid Hit');
      await repo.materializeIncompleteGroups([myst, nogrid], budget: 0);
      expect(src.detailCalls, 2); // first pass materializes both rows
      await repo.materializeIncompleteGroups(
        [myst, nogrid],
        budget: 0,
        staleAfter: Duration.zero,
      );
      expect(
        src.detailCalls,
        3,
        reason: 'only the no-grid-hit card re-fetches the detail',
      );
      expect(
        myst.dbLastUpdatedMs,
        gridStampMs,
        reason: 'grid stamp lands on the card via the row',
      );
      expect(nogrid.dbLastUpdatedMs, 1700000000001);
      final seriesId = await seriesDao.findSeriesIdBySourceLink(
        'slow-manga',
        'https://s/myst/',
      );
      final link = await seriesDao.sourceLinkByUrl(
        seriesId!,
        'slow-manga',
        'https://s/myst/',
      );
      expect(link, isNotNull);
      expect(
        link!.lastUpdatedAt,
        gridStampMs,
        reason: 'grid stamp persists into series_sources',
      );
    });

    test(
      'merges carry db enrichment to the rebuilt groups (2026-10-20)',
      () async {
        final first = mergeIntoGroups(const [], [
          cand('a', 'Long Series', hint: 50),
        ]);
        first.single.dbLastUpdatedMs = 1700000000000;
        first.single.dbType = 'manhwa';
        first.single.dbSeriesId = 42; // cover → detail flight tag (2026-12-03)
        // A second page merges → every existing group is REBUILT; the
        // enriched fields must ride along or page-1 cards lose their dates.
        final merged = mergeGroupLists(first, [
          SearchGroup([cand('a', 'Other Series', hint: 3)]),
        ]);
        expect(merged.first.dbLastUpdatedMs, 1700000000000);
        expect(merged.first.dbType, 'manhwa');
        expect(merged.first.dbSeriesId, 42);
      },
    );

    // Regression (user report 2026-12-04, scroll lag): the similar-band
    // pass used to rerun over the WHOLE merged list on every page —
    // O(n²), 6.5 s per page at 3,000 cards on the UI isolate. It now
    // touches only the pairs a page can change; this pins the result to
    // what the full pass would produce.
    test(
      'a page merge annotates only what changed — same result as a full pass',
      () {
        // Titles chosen against the real matcher: "overgeared" ↔
        // "ovegeare" is a similar-band pair; "overgeared r" MERGES into
        // "overgeared" but is no neighbour of "ovegeare".
        final existing = mergeIntoGroups(const [], [
          cand('a', 'overgeared', hint: 100, urlPrefix: 'a'),
          cand('b', 'ovegeare', hint: 90, urlPrefix: 'b'), // similar band
          cand('a', 'Nano Machine', hint: 50, urlPrefix: 'c'),
          cand('a', 'Solo Leveling', hint: 30, urlPrefix: 'd'),
        ]);
        final iOver = existing.indexWhere(
          (g) => g.displayTitle == 'overgeared',
        );
        final iTypo = existing.indexWhere(
          (g) => g.displayTitle == 'ovegeare',
        );
        expect(existing[iOver].similarTo, contains(iTypo)); // page-1 pass

        final incoming = [
          // Merges into "overgeared" with MORE chapters → becomes its
          // primary, the compared title: a DIRTY card whose old relation
          // to "ovegeare" no longer holds.
          SearchGroup([cand('b', 'overgeared r', hint: 500, urlPrefix: 'e')]),
          // New cards (one lands in the similar band of an old one).
          SearchGroup([
            cand('b', 'Nano Machine Season 2', hint: 10, urlPrefix: 'f'),
          ]),
          SearchGroup([cand('b', 'Unrelated Title', hint: 1, urlPrefix: 'h')]),
        ];
        final merged = mergeGroupLists(existing, incoming);
        expect(merged, hasLength(existing.length + 2));
        expect(merged[iOver].primary.title, 'overgeared r');
        expect(
          merged[iOver].similarTo,
          isNot(contains(iTypo)),
          reason: 'the new primary is no neighbour of "ovegeare"',
        );

        // Reference: the full O(n²) pass over exactly the same cards.
        final reference = [for (final g in merged) SearchGroup(g.members)];
        annotateSimilar(reference);
        for (var i = 0; i < merged.length; i++) {
          expect(
            merged[i].similarTo.toSet(),
            reference[i].similarTo.toSet(),
            reason: 'card $i (${merged[i].displayTitle}) must carry exactly '
                'the relations of the full pass',
          );
        }
        // An untouched pair keeps its page-1 annotation untouched.
        final iNano = existing.indexWhere(
          (g) => g.displayTitle == 'Nano Machine',
        );
        expect(merged[iNano].similarTo, isNotEmpty);
        expect(reference[iNano].similarTo, isNotEmpty);
      },
    );

    // Filter judge pass (user report 2026-12-04): which cards a DETAIL
    // fetch may still rescue for the active filter.
    test('needsDetailFor: only cards a detail page can still rescue', () {
      SearchGroup one(BrowseCandidate c) => SearchGroup([c]);
      const tags = BrowseFilters(tags: {'18+'});
      const onlyAdult = BrowseFilters(onlyAdult: true);
      const novel = BrowseFilters(types: {'novel'});

      // No row yet under a tag / only-18+ filter → unknown, judge it.
      expect(needsDetailFor(one(cand('a', 'Some Title')), tags), isTrue);
      expect(needsDetailFor(one(cand('a', 'Some Title')), onlyAdult), isTrue);
      // Already passing → nothing to learn.
      expect(
        needsDetailFor(one(cand('a', 'Some Title', adult: true)), onlyAdult),
        isFalse,
      );
      // A stored row is a known answer (even "no tags") → never re-fetched.
      final known = one(cand('a', 'Some Title'))..dbSeriesId = 7;
      expect(needsDetailFor(known, tags), isFalse);
      expect(needsDetailFor(known, onlyAdult), isFalse);
      // The listing itself rules the card out → no fetch can flip it.
      const novelAndAdult = BrowseFilters(types: {'novel'}, onlyAdult: true);
      expect(
        needsDetailFor(
          one(cand('a', 'Manga Title', type: 'manga')),
          novelAndAdult,
        ),
        isFalse,
      );
      expect(
        needsDetailFor(
          one(cand('a', 'Novel Title', type: 'novel')),
          novelAndAdult,
        ),
        isTrue,
      );
      // A type filter on a card with no type badge → the detail knows.
      expect(needsDetailFor(one(cand('a', 'No Badge')), novel), isTrue);
      expect(
        needsDetailFor(one(cand('a', 'No Badge', type: 'manga')), novel),
        isFalse,
      );
      // Filters a listing answers alone never need a detail page.
      const hideAdult = BrowseFilters(hideAdult: true);
      expect(needsDetailFor(one(cand('a', 'Some Title')), hideAdult), isFalse);
      expect(hideAdult.needsDetail, isFalse);
      expect(tags.needsDetail, isTrue);
      expect(onlyAdult.needsDetail, isTrue);
      expect(novel.needsDetail, isTrue);
      expect(const BrowseFilters().needsDetail, isFalse);
      // The empty-state copy keys off "can hide a card" (not the sort).
      expect(
        const BrowseFilters(sort: BrowseSortOrder.oldestUpdate).hasConstraints,
        isFalse,
      );
      expect(tags.hasConstraints, isTrue);
    });

    test(
      'addToLibrary creates merged rows + cross-probes other sources',
      () async {
        // Real seeded source ids — series_sources has a FK to `sources`.
        final a = FakeSource(
          'slow-manga',
          searchResults: {
            'nano': [
              const SourceSeries(
                url: 'https://a/nano-machine/',
                title: 'Nano Machine',
                chapterCountHint: 920,
                type: 'manhwa',
              ),
            ],
          },
          details: {
            'https://a/nano-machine/': const SourceSeriesDetail(
              title: 'Nano Machine',
              altTitles: [],
              description: 'desc',
              tags: ['Action', 'Sci-Fi'],
              type: 'manhwa',
              status: 'ongoing',
              chapters: [
                SourceChapter(
                  url: 'https://a/nano-1/',
                  title: 'ตอนที่ 1',
                  number: 1,
                ),
              ],
            ),
          },
        );
        // Cross-probe hit on the other source (alt spellings count).
        final b = FakeSource(
          'go-manga',
          searchResults: {
            'Nano Machine': [
              const SourceSeries(
                url: 'https://b/nano/',
                title: 'nano machine (แปลไทย)',
                chapterCountHint: 880,
              ),
            ],
          },
        );
        final repo = repoWith([a, b]);

        final page = await repo.search('nano');
        final seriesId = await repo.addToLibrary(page.groups.first);

        final series = (await seriesDao.byId(seriesId))!;
        expect(series.type, 'manhwa');
        expect(series.origin, 'korea'); // L6
        expect(series.status, 'ongoing');
        expect(series.description, 'desc');

        final links = await seriesDao.sourcesOf(seriesId);
        expect(
          links.map((l) => l.sourceId),
          containsAll(['slow-manga', 'go-manga']),
        ); // §3.2

        final chapters = await chaptersDao.listForSeries(seriesId);
        expect(chapters, hasLength(1));
        expect(chapters.first.number, 1);

        // Per-chapter source visibility (doc 09 addendum).
        expect(await chaptersDao.sourcesForNumber(seriesId, 1), ['slow-manga']);

        expect(await libraryDao.contains(seriesId), isTrue);
        expect(
          await tagsDao.tagsOf(seriesId),
          containsAll(['Action', 'Sci-Fi']),
        ); // L7 union path

        // URL-dedup: re-adding the SAME source page under a drifted title
        // reuses the series row — no second series (review-pass regression).
        final again = await repo.addToLibrary(
          SearchGroup([
            BrowseCandidate(
              sourceId: 'slow-manga',
              referer: 'https://r/',
              url: 'https://a/nano-machine/',
              title: 'นาโน แมชชีน', // drifted Thai title, no alt bridge
              chapterCountHint: 920,
            ),
          ]),
        );
        expect(again, seriesId); // same row — (source,url) identity wins
        expect(await seriesDao.findByTitleNorm('nano machine'), isNotNull);
      },
    );

    test('cross-probe never re-links a URL owned by another series', () async {
      // Source b's URL is already linked to an existing series.
      final existing = await seriesDao.upsertByTitleNorm(
        Series(
          title: 'Unrelated',
          titleNorm: 'unrelated',
          createdAt: 1,
          updatedAt: 1,
        ),
      );
      await seriesDao.upsertSource(
        SeriesSource(
          seriesId: existing,
          sourceId: 'go-manga',
          sourceUrl: 'https://b/nano/',
          fetchedAt: 1,
        ),
      );

      final a = FakeSource(
        'slow-manga',
        searchResults: {
          'nano': [
            const SourceSeries(url: 'https://a/nano/', title: 'Nano Machine'),
          ],
        },
        details: {
          'https://a/nano/': const SourceSeriesDetail(
            title: 'Nano Machine',
            chapters: [],
          ),
        },
      );
      final b = FakeSource(
        'go-manga',
        searchResults: {
          'Nano Machine': [
            const SourceSeries(
              url: 'https://b/nano/',
              title: 'nano machine (แปลไทย)',
            ),
          ],
        },
      );
      final repo = repoWith([a, b]);
      final page = await repo.search('nano');
      final seriesId = await repo.addToLibrary(page.groups.first);

      // b's link stays on the series that owns it.
      final owner = await seriesDao.findSeriesIdBySourceLink(
        'go-manga',
        'https://b/nano/',
      );
      expect(owner, existing);
      final links = await seriesDao.sourcesOf(seriesId);
      expect(links.map((l) => l.sourceId), ['slow-manga']);
    });

    test('pure-noise title never collides on empty title_norm', () async {
      // Both pages titled ONLY 'มังงะ' (a pure noise word → norm '').
      final a = FakeSource(
        'slow-manga',
        details: {
          'https://a/one/': const SourceSeriesDetail(
            title: 'มังงะ',
            chapters: [],
          ),
          'https://a/two/': const SourceSeriesDetail(
            title: 'มังงะ',
            chapters: [],
          ),
        },
      );
      final repo = repoWith([a]);
      final one = await repo.addToLibrary(
        SearchGroup([
          BrowseCandidate(
            sourceId: 'slow-manga',
            referer: 'https://r/',
            url: 'https://a/one/',
            title: 'มังงะ',
          ),
        ]),
      );
      final two = await repo.addToLibrary(
        SearchGroup([
          BrowseCandidate(
            sourceId: 'slow-manga',
            referer: 'https://r/',
            url: 'https://a/two/',
            title: 'มังงะ',
          ),
        ]),
      );
      // Two different pages must NOT fuse onto one ''-normed row.
      expect(one, isNot(two));
      expect(await seriesDao.findByTitleNorm(''), isNull); // never ''
    });
    test(
        'class 3: a dated, covered, UNDESCRIBED card gets the intro text',
        () async {
          // User report 2026-10-24: fresh search cards showed no intro
          // while their detail pages had one — the pass only touched
          // undated or stale cards. A recent-dated card with a cover and
          // no description must now be materialized too.
          final now = DateTime.now().millisecondsSinceEpoch;
          final src = FakeSource(
            'slow-manga',
            searchResults: {
              'q': [
                SourceSeries(
                  url: 'https://a/hero/',
                  title: 'Desc Hero',
                  coverUrl: 'https://a/c.jpg',
                  lastUpdatedMs: now - 3600000, // 1 h old — NOT stale
                ),
              ],
            },
            details: {
              'https://a/hero/': SourceSeriesDetail(
                title: 'Desc Hero',
                description: 'The intro text.',
                chapters: [
                  const SourceChapter(
                    url: 'https://a/hero/c1/',
                    title: 'ตอนที่ 1',
                    number: 1,
                  ),
                ],
              ),
            },
          );
          final repo = repoWith([src]);
          final page = await repo.search('q');
          expect(page.groups.single.lastUpdatedMs, isNotNull,
              reason: 'precondition: the card is dated (old rule skipped it)');
          expect(page.groups.single.dbDescription, isNull);
          await repo.materializeIncompleteGroups(page.groups, budget: 0);
          expect(src.detailCalls, 1);
          expect(page.groups.single.dbDescription, 'The intro text.');
        });

    test(
        'class 3 fallback: empty primary synopsis borrows a sibling',
        () async {
          // User's exact ask: go-manga writes no synopsis while bully/up
          // do — the card must show whoever HAS one. Primary = most
          // chapters (slow-manga, 100 > 90); its detail carries NO
          // description; the go-manga sibling's does.
          final now = DateTime.now().millisecondsSinceEpoch;
          final a = FakeSource(
            'slow-manga',
            searchResults: {
              'q': [
                SourceSeries(
                  url: 'https://a/hero/',
                  title: 'Hero',
                  chapterCountHint: 100,
                  coverUrl: 'https://a/c.jpg',
                  lastUpdatedMs: now - 3600000,
                ),
              ],
            },
            details: {
              'https://a/hero/': SourceSeriesDetail(
                title: 'Hero',
                chapters: [
                  const SourceChapter(
                    url: 'https://a/hero/c100/',
                    title: 'ตอนที่ 100',
                    number: 100,
                  ),
                ],
              ),
            },
          );
          final b = FakeSource(
            'go-manga',
            searchResults: {
              'q': [
                SourceSeries(
                  url: 'https://b/hero/',
                  title: 'hero (แปลไทย)',
                  chapterCountHint: 90,
                  coverUrl: 'https://b/c.jpg',
                  lastUpdatedMs: now - 3600000,
                ),
              ],
            },
            details: {
              'https://b/hero/': SourceSeriesDetail(
                title: 'hero (แปลไทย)',
                description: 'Sibling synopsis.',
                chapters: [
                  const SourceChapter(
                    url: 'https://b/hero/c90/',
                    title: 'ตอนที่ 90',
                    number: 90,
                  ),
                ],
              ),
            },
          );
          final repo = repoWith([a, b]);
          final page = await repo.search('q');
          expect(page.groups, hasLength(1),
              reason: 'the two tiles merge into one group');
          await repo.materializeIncompleteGroups(page.groups, budget: 0);
          expect(a.detailCalls, 1, reason: 'primary detail fetched');
          expect(b.detailCalls, 1,
              reason: 'exactly one sibling description fetch');
          expect(page.groups.single.dbDescription, 'Sibling synopsis.');
        });

    test(
        'class 3 cap: the drain rounds finish the whole batch in ONE '
        'call (2026-11-01: cap-skipped cards used to wait for a next '
        'pass that never saw them again)', () async {
          final now = DateTime.now().millisecondsSinceEpoch;
          const total = BrowseRepo.maxDescriptionBackfill + 5;
          // Deliberately DISSIMILAR titles — jaro-winkler fuses "Cap Card
          // 0/1/2…" into ONE group and the cap would have nothing to
          // bound (the 16-name trick from the date-backfill test, grown).
          const names = [
            'Alpha', 'Bravo', 'Charlie', 'Delta', 'Echo', 'Foxtrot',
            'Golf', 'Hotel', 'India', 'Juliet', 'Kilo', 'Lima', 'Mike',
            'November', 'Oscar', 'Papa', 'Quebec', 'Romeo', 'Sierra',
            'Tango', 'Uniform', 'Victor', 'Whiskey', 'Xray', 'Yankee',
            'Zulu',
          ];
          final src = FakeSource(
            'slow-manga',
            searchResults: {
              'q': [
                for (var i = 0; i < total; i++)
                  SourceSeries(
                    url: 'https://a/$i/',
                    title: names[i],
                    coverUrl: 'https://a/c$i.jpg',
                    lastUpdatedMs: now - 3600000,
                  ),
              ],
            },
            details: {
              for (var i = 0; i < total; i++)
                'https://a/$i/': SourceSeriesDetail(
                  title: names[i],
                  description: 'intro $i',
                  chapters: [
                    SourceChapter(
                      url: 'https://a/$i/c1/',
                      title: 'ตอนที่ 1',
                      number: 1,
                    ),
                  ],
                ),
            },
          );
          final repo = repoWith([src]);
          final page = await repo.search('q');
          expect(page.groups, hasLength(total));
          await repo.materializeIncompleteGroups(page.groups, budget: 0);
          expect(src.detailCalls, total,
              reason: 'round 1 stops at the per-round cap, round 2 drains '
                  'the remainder — no card left intro-less');
          // A re-presented batch is fully complete + memoized: no churn.
          await repo.materializeIncompleteGroups(page.groups, budget: 0);
          expect(src.detailCalls, total);
        });
  });
}
