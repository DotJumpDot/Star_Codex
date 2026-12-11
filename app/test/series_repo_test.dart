import 'dart:io' as io;
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite/sqflite.dart' show Database;

import 'package:star_codex/core/net/rate_limiter.dart';
import 'package:star_codex/core/net/safe_http.dart';
import 'package:star_codex/core/utils/title_match.dart';
import 'package:star_codex/core/utils/title_norm.dart';
import 'package:star_codex/data/dao/blobs_dao.dart';
import 'package:star_codex/data/dao/chapters_dao.dart';
import 'package:star_codex/data/dao/library_dao.dart';
import 'package:star_codex/data/dao/series_dao.dart';
import 'package:star_codex/data/dao/settings_dao.dart';
import 'package:star_codex/data/dao/tags_dao.dart';
import 'package:star_codex/data/repo/series_repo.dart';
import 'package:star_codex/data/sources/source_api.dart';
import 'package:star_codex/data/storage/blob_store.dart';
import 'package:star_codex/data/storage/image_pipeline.dart';

import 'fake_source.dart';
import 'helpers.dart';

const _detailA = SourceSeriesDetail(
  title: 'Nano Machine',
  altTitles: ['นาโน แมชชีน'],
  description: 'short desc',
  tags: ['Action', 'Sci-fi'],
  type: 'manhwa',
  status: 'ongoing',
  chapters: [
    SourceChapter(url: 'https://slow-manga.net/nano/1', title: 'ตอนที่ 1', number: 1),
    SourceChapter(url: 'https://slow-manga.net/nano/2', title: 'ตอนที่ 2', number: 2),
    SourceChapter(url: 'https://slow-manga.net/nano/3', title: 'ตอนที่ 3', number: 3),
  ],
);

const _detailB = SourceSeriesDetail(
  title: 'nano machine (แปลไทย)',
  description:
      'A much longer description that must win the L7 longest-non-empty merge.',
  tags: ['Action', 'Drama'],
  type: 'manhwa',
  status: 'ongoing',
  chapters: [
    SourceChapter(url: 'https://go-manga.com/nano/1', title: 'ตอนที่ 1', number: 1),
    SourceChapter(url: 'https://go-manga.com/nano/2', title: 'ตอนที่ 2', number: 2),
    SourceChapter(url: 'https://go-manga.com/nano/2.5', title: 'ตอนที่ 2.5', number: 2.5),
  ],
);

void main() {
  late Database db;
  late SeriesDao seriesDao;
  late ChaptersDao chaptersDao;
  late TagsDao tagsDao;
  late LibraryDao libraryDao;
  late DownloadsDao downloadsDao;
  late SettingsDao settingsDao;

  setUp(() async {
    db = await openTestDb();
    seriesDao = SeriesDao(db);
    chaptersDao = ChaptersDao(db);
    tagsDao = TagsDao(db);
    libraryDao = LibraryDao(db);
    downloadsDao = DownloadsDao(db);
    settingsDao = SettingsDao(db);
  });

  SeriesRepo repoWith(List<FakeSource> sources) => SeriesRepo(
        sources: sources,
        seriesDao: seriesDao,
        chaptersDao: chaptersDao,
        tagsDao: tagsDao,
        libraryDao: libraryDao,
        downloadsDao: downloadsDao,
        settingsDao: settingsDao,
      );

  /// Series on `source` with `detail`'s chapters, freshly fetched.
  Future<int> seedSeries(Source source, SourceSeriesDetail detail) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    final seriesId = await seriesDao.upsertByTitleNorm(Series(
      title: 'Nano Machine',
      titleNorm: normalizeTitle('Nano Machine'),
      type: detail.type,
      status: detail.status,
      description: detail.description,
      createdAt: now,
      updatedAt: now,
    ));
    await chaptersDao.upsertAll([
      for (final ch in detail.chapters)
        Chapter(
          seriesId: seriesId,
          sourceId: source.id,
          number: ch.number,
          title: ch.title,
          url: ch.url,
          uploadedAt: ch.uploadedAt,
          fetchedAt: now,
        ),
    ]);
    await seriesDao.upsertSource(SeriesSource(
      seriesId: seriesId,
      sourceId: source.id,
      sourceUrl:
          detail.chapters.first.url.replaceAll(RegExp(r'/[^/]+$'), '/'),
      lastChapterNumber: detail.chapters.last.number,
      fetchedAt: now,
    ));
    await tagsDao.setForSeries(seriesId, detail.tags);
    return seriesId;
  }

  group('stored dates only tighten (2026-12-06)', () {
    const t0 = 1760000000000; // fixed epoch ms
    const hour = 3600 * 1000;
    const url = 'https://bully-manga.com/the-childe';

    SourceSeriesDetail dayLabelled(List<int?> stamps) => SourceSeriesDetail(
          title: 'The Childe',
          chapters: [
            for (var i = 0; i < stamps.length; i++)
              SourceChapter(
                url: '$url-ep${i + 1}',
                title: 'ตอนที่ ${i + 1}',
                number: i + 1,
                uploadedAt: stamps[i],
              ),
          ],
        );

    test('upsertFromDetail: a "today" row refetched later stays put', () async {
      final source = FakeSource('bully-manga');
      final repo = repoWith([source]);
      Future<int> put(SourceSeriesDetail d) => repo.upsertFromDetail(
            source: source,
            sourceUrl: url,
            fallbackTitle: 'The Childe',
            detail: d,
          );

      final id = await put(dayLabelled([t0]));
      // The same chapter, 3 h later: the adapter anchors "today" at ITS
      // own now. Neither the chapter row nor the link may move forward.
      await put(dayLabelled([t0 + 3 * hour]));
      expect(
        (await seriesDao.sourceLinkByUrl(id, 'bully-manga', url))!
            .lastUpdatedAt,
        t0,
      );
      expect((await chaptersDao.find(id, 'bully-manga', 1))!.uploadedAt, t0);

      // The page's exact header time tightens the first-sighting estimate.
      await put(dayLabelled([t0 - 6 * 60000]));
      expect(
        (await seriesDao.sourceLinkByUrl(id, 'bully-manga', url))!
            .lastUpdatedAt,
        t0 - 6 * 60000,
      );

      // A NEW chapter is a first sighting — the link follows it.
      await put(dayLabelled([t0 - 6 * 60000, t0 + 5 * hour]));
      final after = (await seriesDao.sourceLinkByUrl(id, 'bully-manga', url))!;
      expect(after.lastUpdatedAt, t0 + 5 * hour);
      expect(after.lastChapterNumber, 2);
      expect((await chaptersDao.find(id, 'bully-manga', 1))!.uploadedAt,
          t0 - 6 * 60000);
    });

    test('load() (_applyDetail) follows the same rule', () async {
      final source = FakeSource('bully-manga', details: {
        url: dayLabelled([t0 + 4 * hour]),
      });
      final repo = repoWith([source]);
      final id = await repo.upsertFromDetail(
        source: source,
        sourceUrl: url,
        fallbackTitle: 'The Childe',
        detail: dayLabelled([t0]),
      );
      // Age the link so the detail screen's load() refetches it.
      final link = (await seriesDao.sourceLinkByUrl(id, 'bully-manga', url))!;
      await seriesDao.upsertSource(SeriesSource(
        seriesId: id,
        sourceId: link.sourceId,
        sourceUrl: link.sourceUrl,
        lastChapterNumber: link.lastChapterNumber,
        lastUpdatedAt: link.lastUpdatedAt,
        fetchedAt: 0,
      ));

      await repo.load(id);

      expect(source.detailCalls, 1, reason: 'the stale link was refetched');
      expect(
        (await seriesDao.sourceLinkByUrl(id, 'bully-manga', url))!
            .lastUpdatedAt,
        t0,
        reason: 'opening the series must not read "under a min" again',
      );
    });
  });

  group('SeriesRepo.load', () {
    test('fresh links are NOT refetched (07 §3.3)', () async {
      final a = FakeSource('slow-manga');
      final seriesId = await seedSeries(a, _detailA);
      await repoWith([a]).load(seriesId);
      expect(a.detailCalls, 0);
    });

    test('stale link refreshes; fresh one does not; L7 merge applies',
        () async {
      final a = FakeSource('slow-manga');
      final b = FakeSource('go-manga', details: {
        'https://go-manga.com/nano/': _detailB,
      });
      final seriesId = await seedSeries(a, _detailA);
      // Add a lazy cross-probe link on B with NO chapters — never fetched.
      await seriesDao.upsertSource(SeriesSource(
        seriesId: seriesId,
        sourceId: 'go-manga',
        sourceUrl: 'https://go-manga.com/nano/',
        lastChapterNumber: 2.5,
        fetchedAt: DateTime.now().millisecondsSinceEpoch,
      ));

      final vm = await repoWith([a, b]).load(seriesId);
      expect(a.detailCalls, 0); // fresh
      expect(b.detailCalls, 1); // no chapters yet → refresh
      expect(vm.links, hasLength(2));
      expect(vm.chaptersBySource['go-manga'], hasLength(3));
      expect(vm.chaptersByNumber.keys, containsAll([1.0, 2.0, 2.5, 3.0]));
      // Description union: B's is longer (L7) + attribution set.
      expect(vm.descriptionSourceId, 'go-manga');
      expect(vm.series.description, contains('much longer'));
      // Tags union: A's Sci-fi survives B's setForSeries.
      expect(await tagsDao.tagsOf(seriesId),
          containsAll(['Sci-fi', 'Drama', 'Action']));
    });

    test('mix-source detail CORRECTS a genre-derived manga type (2026-11-01)',
        () async {
      // mangary files Korean webtoons under its "Manga" category — a
      // series first ingested from there shipped type=manga (paged
      // reader on tall strips). A Toonary refresh is authoritative.
      const mangaTyped = SourceSeriesDetail(
        title: 'The Night After the Divorce',
        type: 'manga',
        chapters: [
          SourceChapter(
              url: 'https://mangary.com/content/night/1',
              title: 'ตอนที่ 1',
              number: 1),
        ],
      );
      const manhwaDetail = SourceSeriesDetail(
        title: 'The Night After the Divorce',
        type: 'manhwa',
        chapters: [
          SourceChapter(
              url: 'https://whytoon.com/content/night/1',
              title: 'ตอนที่ 1',
              number: 1),
        ],
      );
      final mg = FakeSource('mangary', details: {
        'https://mangary.com/content/night': mangaTyped,
      });
      final wt = FakeSource('whytoon', details: {
        'https://whytoon.com/content/night': manhwaDetail,
      });
      final seriesId = await seedSeries(mg, mangaTyped);
      await seriesDao.upsertSource(SeriesSource(
        seriesId: seriesId,
        sourceId: 'whytoon',
        sourceUrl: 'https://whytoon.com/content/night',
        fetchedAt: 0, // stale → refresh on load
      ));
      final vm = await repoWith([mg, wt]).load(seriesId);
      expect(vm.series.type, 'manhwa');
    });

    test('one failing source never blanks the screen (doc 09)', () async {
      final a = FakeSource('slow-manga');
      final dead = FakeSource('go-manga', error: 'cloudflare');
      final seriesId = await seedSeries(a, _detailA);
      await seriesDao.upsertSource(SeriesSource(
        seriesId: seriesId,
        sourceId: 'go-manga',
        sourceUrl: 'https://go-manga.com/nano/',
        fetchedAt: DateTime.now()
            .subtract(const Duration(hours: 13))
            .millisecondsSinceEpoch,
      ));

      final vm = await repoWith([a, dead]).load(seriesId);
      expect(vm.links, hasLength(2));
      expect(vm.chaptersBySource['slow-manga'], isNotEmpty);
      expect(vm.chaptersBySource['go-manga'], isEmpty);
    });
  });

  group('SeriesRepo.refresh (detail ⋯ menu, 2026-12-11)', () {
    test('re-fetches a FRESH link and picks up the chapter that just landed',
        () async {
      final a = FakeSource('slow-manga');
      final seriesId = await seedSeries(a, _detailA);
      // seedSeries stamps fetchedAt=now, so load() trusts the 12 h cache.
      final before = await repoWith([a]).load(seriesId);
      expect(a.detailCalls, 0);
      expect(before.chaptersByNumber.keys, isNot(contains(4.0)));

      // The site gained chapter 4 minutes after the feed already showed it.
      a.details['https://slow-manga.net/nano/'] = const SourceSeriesDetail(
        title: 'Nano Machine',
        chapters: [
          SourceChapter(
              url: 'https://slow-manga.net/nano/1',
              title: 'ตอนที่ 1',
              number: 1),
          SourceChapter(
              url: 'https://slow-manga.net/nano/2',
              title: 'ตอนที่ 2',
              number: 2),
          SourceChapter(
              url: 'https://slow-manga.net/nano/3',
              title: 'ตอนที่ 3',
              number: 3),
          SourceChapter(
              url: 'https://slow-manga.net/nano/4',
              title: 'ตอนที่ 4',
              number: 4),
        ],
      );

      final after = await repoWith([a]).refresh(seriesId);
      expect(a.detailCalls, 1, reason: 'refresh bypasses the 12 h TTL');
      expect(after.chaptersByNumber.keys, contains(4.0));
      expect(
        (await seriesDao.sourceLinkByUrl(
          seriesId,
          'slow-manga',
          'https://slow-manga.net/nano/',
        ))!
            .lastChapterNumber,
        4,
      );
    });

    test('one failing source keeps the stored chapters (doc 09)', () async {
      final a = FakeSource('slow-manga');
      final seriesId = await seedSeries(a, _detailA);
      a.error = 'cloudflare';
      final vm = await repoWith([a]).refresh(seriesId);
      expect(a.detailCalls, 1);
      expect(vm.chaptersBySource['slow-manga'], hasLength(3));
    });
  });

  group('SeriesRepo.probeOtherSources', () {
    test('merge-hit links the other source; owner-guard skips foreign rows',
        () async {
      final a = FakeSource('slow-manga');
      final b = FakeSource('go-manga', searchResults: {
        'Nano Machine': [
          const SourceSeries(
              url: 'https://go-manga.com/nano/', title: 'Nano Machine'),
        ],
        'นาโน แมชชีน': [
          // Owned by ANOTHER series — must not be re-linked here.
          const SourceSeries(
              url: 'https://go-manga.com/other/', title: 'Nano Machine'),
        ],
      });
      final seriesId = await seedSeries(a, _detailA);
      final otherId = await seriesDao.upsertByTitleNorm(Series(
        title: 'Other',
        titleNorm: 'other',
        createdAt: 0,
        updatedAt: 0,
      ));
      await seriesDao.upsertSource(SeriesSource(
        seriesId: otherId,
        sourceId: 'go-manga',
        sourceUrl: 'https://go-manga.com/other/',
        fetchedAt: 0,
      ));

      final added = await repoWith([a, b]).probeOtherSources(
        seriesId,
        candidate: TitleCandidate(
          norm: normalizeTitle('Nano Machine'),
          altNorms: [normalizeTitle('นาโน แมชชีน')],
        ),
        queries: const ['Nano Machine', 'นาโน แมชชีน'],
      );
      expect(added, isTrue);
      final links = await seriesDao.sourcesOf(seriesId);
      expect(links.map((l) => l.sourceUrl),
          contains('https://go-manga.com/nano/'));
      final owner = await seriesDao.findSeriesIdBySourceLink(
          'go-manga', 'https://go-manga.com/other/');
      expect(owner, otherId);
    });
  });

  group('continueTarget (Plan/09: last read → first unread → chapter 1)', () {
    test('prefers the last-read chapter row', () {
      final vm = _vm(completedIds: const {}, lastReadId: 22);
      final target = continueTarget(vm)!;
      expect(target.chapter.id, 22);
      expect(target.sourceId, 'go-manga');
    });

    test('COMPLETED last-read → Continue picks the next unread ("อ่านต่อ")',
        () {
      // Chapter 1 finished (any source's copy marks the NUMBER read);
      // Continue must NOT replay ch 1's last page — it opens ch 2 from
      // the primary link.
      final vm = _vm(completedIds: const {11}, lastReadId: 11);
      final target = continueTarget(vm)!;
      expect(target.chapter.id, 12);
      expect(target.chapter.number, 2);
      expect(target.sourceId, 'slow-manga');
    });

    test('falls back to the first unread number', () {
      final vm = _vm(completedIds: const {11}, lastReadId: null);
      final target = continueTarget(vm)!;
      expect(target.chapter.number, 2);
    });

    test('no progress → lowest chapter from the primary link', () {
      final vm = _vm(completedIds: const {}, lastReadId: null);
      final target = continueTarget(vm)!;
      expect(target.chapter.number, 1);
      expect(target.sourceId, 'slow-manga');
    });
  });

  group('SeriesRepo.upsertFromDetail enrichment (L7 on re-add)', () {
    test('same title, new URL: no clobber, longest description, tags union',
        () async {
      final now = DateTime.now().millisecondsSinceEpoch;
      final seriesId = await seriesDao.upsertByTitleNorm(Series(
        title: 'Nano Machine',
        titleNorm: normalizeTitle('Nano Machine'),
        type: 'manhwa',
        status: 'ongoing',
        description: 'short desc',
        createdAt: now,
        updatedAt: now,
      ));
      await tagsDao.setForSeries(seriesId, ['Action']);

      const url = 'https://slow-manga.net/nano/';
      const detail = SourceSeriesDetail(
        title: 'Nano Machine',
        // no type/status here — the existing row must keep its values
        description: 'a much longer description from the second source',
        tags: ['Drama'],
        chapters: [
          SourceChapter(
              url: 'https://slow-manga.net/nano/1',
              title: 'ตอนที่ 1',
              number: 1),
        ],
      );
      final source = FakeSource('slow-manga', details: {url: detail});

      final id = await repoWith([source]).upsertFromDetail(
        source: source,
        sourceUrl: url,
        fallbackTitle: 'nano machine',
        detail: detail,
      );

      expect(id, seriesId, reason: 'title-norm match reuses the row');
      final series = (await seriesDao.byId(seriesId))!;
      expect(series.description, contains('much longer'));
      expect(series.type, 'manhwa', reason: 'null from new source must not clobber');
      expect(series.status, 'ongoing');
      expect(await tagsDao.tagsOf(seriesId),
          containsAll(['Action', 'Drama']), reason: 'tags union, not replace');
    });
  });

  group('pure helpers', () {
    test('pickLongestDescription keeps the longest non-empty (L7)', () {
      expect(pickLongestDescription([null, '', 'abc', 'abcd']), 'abcd');
      expect(pickLongestDescription([null, '']), isNull);
    });

    test('pickOriginalTitle: first differing Latin alt, else null (L5)', () {
      // All alts either non-Latin or normalize equal → null.
      expect(
          pickOriginalTitle('nano machine',
              const ['นาโน แมชชีน', 'Nano Machine (แปลไทย)', 'NANO MACHINE']),
          isNull);
      // First Latin alt with a DIFFERENT norm wins.
      expect(
          pickOriginalTitle('nano machine',
              const ['นาโน แมชชีน', 'Nano Machine 2', 'NANO MACHINE 3']),
          'Nano Machine 2');
    });
  });

  group('SeriesRepo.coverForSeries (History cover repair)', () {
    Uint8List fakePng(int size) {
      final b = Uint8List(size);
      for (var i = 0; i < size; i++) {
        b[i] = (i * 7) & 0xFF;
      }
      b[0] = 0x89;
      b[1] = 0x50;
      b[2] = 0x4E;
      b[3] = 0x47;
      return b;
    }

    Response<List<int>> ok(Uri uri, List<int> data) => Response<List<int>>(
          requestOptions: RequestOptions(path: uri.toString()),
          statusCode: 200,
          data: data,
        );

    test('cache miss refetches the link cover and heals the series row',
        () async {
      final a = FakeSource('slow-manga');
      final seriesId = await seedSeries(a, _detailA);
      await db.update(
        'series_sources',
        {'cover_url': 'https://www.example.com/nano-214x300.jpg'},
        where: 'series_id = ?',
        whereArgs: [seriesId],
      );

      final dir = await io.Directory.systemTemp.createTemp('sc_cover_test');
      addTearDown(() => dir.delete(recursive: true));
      final blobs = BlobStore(rootDir: dir, blobsDao: BlobsDao(db));
      await blobs.ensureDir();
      final payload = fakePng(1000);
      var fetches = 0;
      final pipeline = ImagePipeline(
        http: SafeHttp(
          rateLimiter: RateLimiter(seed: 1),
          fetcher: (uri, options) async {
            fetches++;
            return ok(uri, payload);
          },
        ),
        blobs: blobs,
        compressor: (bytes, {originalW, originalH, maxWidth}) async => bytes,
      );
      final repo = SeriesRepo(
        sources: [a],
        seriesDao: seriesDao,
        chaptersDao: chaptersDao,
        tagsDao: tagsDao,
        libraryDao: libraryDao,
        downloadsDao: downloadsDao,
        settingsDao: settingsDao,
        pipeline: pipeline,
      );

      // cover_hash was never written (the create path stores it only when
      // its download succeeds — a failed fetch left a permanent blank).
      final links = await seriesDao.sourcesOf(seriesId);
      expect(links.single.coverUrl,
          'https://www.example.com/nano-214x300.jpg');
      const probeUrl = 'https://www.example.com/nano-214x300.jpg';
      final probe = await pipeline.fetchAndStoreIndexed(
        probeUrl,
        referer: 'https://example.com/slow-manga/',
      );
      expect(probe.hash, isNotEmpty);
      expect(fetches, 1);
      final cover = await repo.coverForSeries(seriesId);
      expect(cover, isNotNull);
      expect(await io.File(blobs.absolutePath(cover!.path)).exists(), isTrue);
      expect((await seriesDao.byId(seriesId))!.coverHash, cover.hash);

      // Warm call answers from the blob store — no second download.
      final again = await repo.coverForSeries(seriesId);
      expect(again!.hash, cover.hash);
      expect(fetches, 1);

      // LRU eviction → the next call repairs from the stored link again.
      await blobs.delete(cover.hash);
      final repaired = await repo.coverForSeries(seriesId);
      expect(repaired!.hash, cover.hash,
          reason: 'same source bytes dedup to the same hash');
      expect(fetches, 2);
    });
  });
}

/// Hand-built VM: one series on two sources; primary = slow-manga (bigger
/// last_chapter_number, 07 §4). Chapter ids 11/12 (slow n1/n2) and
/// 21/22 (go n1/n2).
SeriesDetailVm _vm({
  required Set<int> completedIds,
  required int? lastReadId,
}) {
  final progress = <int, ({int pageIndex, bool completed, int? readAt})>{
    for (final id in completedIds)
      id: (pageIndex: 0, completed: true, readAt: 1),
  };
  Chapter ch(int id, double n, String source) => Chapter(
        id: id,
        seriesId: 1,
        sourceId: source,
        number: n,
        title: 'ตอนที่ ${n.toInt()}',
        url: 'https://$source/$n',
        fetchedAt: 0,
      );
  final bySource = {
    'slow-manga': [ch(11, 1, 'slow-manga'), ch(12, 2, 'slow-manga')],
    'go-manga': [ch(21, 1, 'go-manga'), ch(22, 2, 'go-manga')],
  };
  final byNumber = <double, List<Chapter>>{};
  for (final list in bySource.values) {
    for (final c in list) {
      byNumber.putIfAbsent(c.number, () => []).add(c);
    }
  }
  return SeriesDetailVm(
    series: Series(
      id: 1,
      title: 'Nano Machine',
      titleNorm: 'nano machine',
      type: 'manhwa',
      createdAt: 0,
      updatedAt: 0,
    ),
    links: const [
      SeriesSource(
          seriesId: 1,
          sourceId: 'go-manga',
          sourceUrl: 'https://go-manga.com/nano/',
          lastChapterNumber: 2,
          fetchedAt: 0),
      SeriesSource(
          seriesId: 1,
          sourceId: 'slow-manga',
          sourceUrl: 'https://slow-manga.net/nano/',
          lastChapterNumber: 3,
          fetchedAt: 0),
    ],
    sourceNames: const {
      'slow-manga': 'Slow Manga',
      'go-manga': 'Go-Manga',
    },
    chaptersBySource: bySource,
    chaptersByNumber: byNumber,
    progress: progress,
    downloadedChapterIds: const {},
    inLibrary: false,
    lastReadChapterId: lastReadId,
    altTitles: const [],
    sortOldestFirst: true,
    coverUrl: null,
    coverReferer: null,
    tags: const [],
  );
}
