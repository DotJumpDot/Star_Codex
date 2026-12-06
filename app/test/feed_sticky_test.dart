import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite/sqflite.dart' show Database;

import 'package:star_codex/data/dao/chapters_dao.dart';
import 'package:star_codex/data/dao/feed_anchor_dao.dart';
import 'package:star_codex/data/dao/library_dao.dart';
import 'package:star_codex/data/dao/search_history_dao.dart';
import 'package:star_codex/data/dao/series_dao.dart';
import 'package:star_codex/data/dao/settings_dao.dart';
import 'package:star_codex/data/dao/tags_dao.dart';
import 'package:star_codex/data/repo/browse_repo.dart';
import 'package:star_codex/data/repo/feed_sticky.dart';
import 'package:star_codex/data/repo/series_repo.dart';
import 'package:star_codex/data/sources/source_api.dart';

import 'fake_source.dart';
import 'helpers.dart';

/// A site that labels today's chapters "today" (bully-manga): every fetch
/// can only anchor the tile at ITS OWN clock.
class _DayLabelSource extends FakeSource {
  _DayLabelSource(super.id);

  int clockMs = 0;
  int hint = 27;

  List<SourceSeries> tiles() => [
        SourceSeries(
          url: 'https://bully-manga.com/the-childe',
          title: 'The Childe',
          chapterCountHint: hint,
          lastUpdatedMs: clockMs,
        ),
      ];

  @override
  Future<List<SourceSeries>> latest({
    int page = 1,
    bool popular = false,
  }) async =>
      page == 1 ? tiles() : const [];

  @override
  Future<List<SourceSeries>> search(String query, {int page = 1}) async =>
      tiles();

  @override
  Future<List<SourceSeries>> browseGenre(String term, {int page = 1}) async =>
      tiles();

  @override
  Future<List<SourceRecentStamp>> recentStamps() async => [
        for (final t in tiles())
          SourceRecentStamp(
            t.title,
            t.url,
            t.lastUpdatedMs!,
            chapterCountHint: t.chapterCountHint,
          ),
      ];
}

/// User report 2026-12-06: bully cards read "under a min" again after every
/// refresh and every app start. A card's date is the FRESHEST of the
/// listing stamp and the stored series date, so every path that turns a
/// fetch-moment label into either one must keep the first sighting.
void main() {
  const t0 = 1760000000000; // fixed epoch ms
  const hour = 3600 * 1000;
  const url = 'https://bully-manga.com/the-childe';

  group('stickyStamps / stickifyItems', () {
    late FeedAnchorDao anchors;

    setUp(() async {
      anchors = FeedAnchorDao(await openTestDb());
    });

    List<SourceSeries> tiles(int stamp, {int? hint = 27}) => [
          SourceSeries(
            url: url,
            title: 'The Childe',
            chapterCountHint: hint,
            lastUpdatedMs: stamp,
          ),
        ];

    test('first sighting is stored; a later refetch keeps it', () async {
      final first = await stickifyItems(anchors, 'bully-manga', tiles(t0));
      expect(first.single.lastUpdatedMs, t0);

      final again = await stickifyItems(
        anchors,
        'bully-manga',
        tiles(t0 + 3 * hour),
      );
      expect(
        again.single.lastUpdatedMs,
        t0,
        reason: 'the same chapter is not "just updated" again',
      );
      // …and the anchor itself was not pushed forward.
      expect((await anchors.get('bully-manga', url))!.stampMs, t0);
    });

    test('a changed chapter hint re-anchors (the real update arrived)',
        () async {
      await stickifyItems(anchors, 'bully-manga', tiles(t0));
      final next = await stickifyItems(
        anchors,
        'bully-manga',
        tiles(t0 + 5 * hour, hint: 28),
      );
      expect(next.single.lastUpdatedMs, t0 + 5 * hour);
    });

    test('a tile that lost its pill keeps the stored identity', () async {
      await stickifyItems(anchors, 'bully-manga', tiles(t0));
      await stickifyItems(anchors, 'bully-manga', tiles(t0 + hour, hint: null));
      // This round cannot claim stickiness (no identity on the tile) …
      // but it must not wipe what is stored for the rounds after it.
      expect((await anchors.get('bully-manga', url))!.chapterHint, 27);
    });

    test('an earlier stamp tightens; nothing changed returns the same list',
        () async {
      final list = tiles(t0 + hour);
      final same = await stickifyItems(anchors, 'bully-manga', list);
      expect(identical(same, list), isTrue);
      final tighter = await stickifyItems(anchors, 'bully-manga', tiles(t0));
      expect(tighter.single.lastUpdatedMs, t0);
    });

    test('without an anchor store the raw stamps pass through', () async {
      final list = tiles(t0);
      expect(identical(await stickifyItems(null, 'x', list), list), isTrue);
      final raw = await stickyStamps(null, 'x', [
        (url: url, hint: 27, stamp: t0),
      ]);
      expect(raw, {url: t0});
    });
  });

  group('FeedAnchorDao batch', () {
    late FeedAnchorDao dao;

    setUp(() async {
      dao = FeedAnchorDao(await openTestDb());
    });

    test('getAll returns this source\'s rows keyed by URL', () async {
      await dao.upsertAll('bully-manga', [
        (url: url, chapterHint: 27, stampMs: t0),
        (url: '$url/2', chapterHint: 3, stampMs: t0 + 1),
      ], atMs: 5);
      await dao.upsert('other-site', url, chapterHint: 1, stampMs: 9, atMs: 5);

      final rows = await dao.getAll(
        'bully-manga',
        [url, '$url/2', '$url/2', '$url/missing'],
      );
      expect(rows.keys, [url, '$url/2']);
      expect(rows[url]!.stampMs, t0);
      expect(rows[url]!.chapterHint, 27);
      expect(rows[url]!.updatedAtMs, 5);
      expect(await dao.get('bully-manga', url), isNotNull,
          reason: 'the batched write is visible to the per-tile read');
    });

    test('upsertAll replaces, prunes like upsert, and skips empty input',
        () async {
      await dao.upsert(
        'bully-manga',
        '$url/old',
        chapterHint: 1,
        stampMs: 1,
        atMs: t0 - FeedAnchorDao.pruneAfterMs - 1,
      );
      await dao.upsertAll('bully-manga', [
        (url: url, chapterHint: 27, stampMs: t0),
      ], atMs: t0);
      await dao.upsertAll('bully-manga', [
        (url: url, chapterHint: 28, stampMs: t0 + hour),
      ], atMs: t0);
      await dao.upsertAll('bully-manga', const [], atMs: t0);

      final row = (await dao.get('bully-manga', url))!;
      expect(row.chapterHint, 28);
      expect(row.stampMs, t0 + hour);
      expect(await dao.get('bully-manga', '$url/old'), isNull,
          reason: 'rows older than the prune window vanish on write');
    });
  });

  group('BrowseRepo listings carry sticky stamps', () {
    late Database db;
    late FeedAnchorDao anchors;
    late SeriesDao seriesDao;
    late _DayLabelSource src;
    late BrowseRepo repo;

    setUp(() async {
      db = await openTestDb();
      anchors = FeedAnchorDao(db);
      seriesDao = SeriesDao(db);
      final chaptersDao = ChaptersDao(db);
      final tagsDao = TagsDao(db);
      final libraryDao = LibraryDao(db);
      src = _DayLabelSource('bully-manga');
      repo = BrowseRepo(
        sources: [src],
        seriesDao: seriesDao,
        chaptersDao: chaptersDao,
        libraryDao: libraryDao,
        tagsDao: tagsDao,
        historyDao: SearchHistoryDao(db),
        seriesRepo: SeriesRepo(
          sources: [src],
          seriesDao: seriesDao,
          chaptersDao: chaptersDao,
          tagsDao: tagsDao,
          libraryDao: libraryDao,
          downloadsDao: DownloadsDao(db),
          settingsDao: SettingsDao(db),
        ),
        feedAnchors: anchors,
      );
      src.clockMs = t0;
      await repo.latest(); // first sighting → anchor stored
    });

    test('partials: a refresh no longer paints the re-anchored "now"', () async {
      src.clockMs = t0 + 3 * hour;
      final partials = <BrowsePage>[];
      final page = await repo.latest(
        onPartial: (partial) async => partials.add(partial),
      );
      expect(partials, hasLength(1));
      expect(
        partials.single.groups.single.lastUpdatedMs,
        t0,
        reason: 'the FIRST paint of a refresh already shows the real age',
      );
      expect(page.groups.single.lastUpdatedMs, t0);
    });

    test('search and genre listings are sticky too', () async {
      src.clockMs = t0 + 3 * hour;
      final search = await repo.search('childe');
      expect(search.groups.single.lastUpdatedMs, t0);
      final genre = await repo.genre(src, 'action');
      expect(genre.groups.single.lastUpdatedMs, t0);
    });

    test('the grid re-check keeps the stored series date', () async {
      // The stored series date from the first sighting …
      final seriesId = await seriesDao.upsertByTitleNorm(Series(
        title: 'The Childe',
        titleNorm: 'the childe',
        createdAt: 0,
        updatedAt: 0,
      ));
      await seriesDao.upsertSource(SeriesSource(
        seriesId: seriesId,
        sourceId: 'bully-manga',
        sourceUrl: url,
        lastChapterNumber: 27,
        lastUpdatedAt: t0,
        fetchedAt: t0,
      ));
      // … and a card whose date is due a re-check.
      final card = SearchGroup([
        BrowseCandidate(
          sourceId: 'bully-manga',
          referer: 'https://r/',
          url: url,
          title: 'The Childe',
          coverUrl: 'https://bully-manga.com/c.jpg',
          chapterCountHint: 27,
          lastUpdatedMs: t0 - 7 * 24 * hour,
        ),
      ]);

      // Twenty hours later the grid still says "today" — anchored at ITS
      // own clock. Before the fix that was newer than the stored date and
      // overwrote it at the first re-check of every app start.
      src.clockMs = t0 + 20 * hour;
      await repo.materializeIncompleteGroups(
        [card],
        budget: 0,
        staleAfter: Duration.zero,
      );

      expect(card.dbLastUpdatedMs, t0);
      expect(
        (await seriesDao.sourceLinkByUrl(seriesId, 'bully-manga', url))!
            .lastUpdatedAt,
        t0,
      );
      expect(src.detailCalls, 0, reason: 'the grid answered — no detail');
    });

    test('a NEW chapter moves the stored date forward', () async {
      final seriesId = await seriesDao.upsertByTitleNorm(Series(
        title: 'The Childe',
        titleNorm: 'the childe',
        createdAt: 0,
        updatedAt: 0,
      ));
      await seriesDao.upsertSource(SeriesSource(
        seriesId: seriesId,
        sourceId: 'bully-manga',
        sourceUrl: url,
        lastChapterNumber: 27,
        lastUpdatedAt: t0,
        fetchedAt: t0,
      ));
      final card = SearchGroup([
        BrowseCandidate(
          sourceId: 'bully-manga',
          referer: 'https://r/',
          url: url,
          title: 'The Childe',
          coverUrl: 'https://bully-manga.com/c.jpg',
          chapterCountHint: 27,
          lastUpdatedMs: t0 - 7 * 24 * hour,
        ),
      ]);

      src.clockMs = t0 + 20 * hour;
      src.hint = 28; // the site published chapter 28
      await repo.materializeIncompleteGroups(
        [card],
        budget: 0,
        staleAfter: Duration.zero,
      );

      expect(card.dbLastUpdatedMs, t0 + 20 * hour);
    });
  });
}
