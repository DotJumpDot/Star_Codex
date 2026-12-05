import 'dart:async' show Completer;
import 'dart:io' as io;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:dio/dio.dart' show RequestOptions, Response;
import 'package:sqflite/sqflite.dart' show Database;

import 'package:star_codex/core/net/rate_limiter.dart';
import 'package:star_codex/core/net/safe_http.dart';
import 'package:star_codex/data/dao/blobs_dao.dart';
import 'package:star_codex/data/dao/chapters_dao.dart';
import 'package:star_codex/data/dao/series_dao.dart';
import 'package:star_codex/data/repo/reader_repo.dart';
import 'package:star_codex/data/storage/blob_store.dart';
import 'package:star_codex/data/storage/image_pipeline.dart';
import 'package:star_codex/data/sources/source_api.dart';

import 'fake_source.dart';
import 'helpers.dart';

Uint8List fakePng(int seed, int size) {
  final b = Uint8List(size);
  for (var i = 0; i < size; i++) {
    b[i] = (seed + i) & 0xFF;
  }
  b[0] = 0x89;
  b[1] = 0x50;
  b[2] = 0x4E;
  b[3] = 0x47;
  return b;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Database db;
  late io.Directory tempRoot;
  late ChaptersDao chaptersDao;
  late ReaderRepo repo;

  setUp(() async {
    db = await openTestDb();
    tempRoot = await io.Directory.systemTemp.createTemp('starcodex_reader_t');
    // chapters.series_id has an FK to series — seed row id 1.
    await SeriesDao(db).upsertByTitleNorm(Series(
      title: 'Nano Machine',
      titleNorm: 'nano machine',
      createdAt: 0,
      updatedAt: 0,
    ));
    chaptersDao = ChaptersDao(db);
    final blobs = BlobStore(rootDir: tempRoot, blobsDao: BlobsDao(db));
    await blobs.ensureDir();
    repo = ReaderRepo(
      sources: const [],
      seriesDao: SeriesDao(db),
      chaptersDao: chaptersDao,
      blobs: blobs,
      pipeline: ImagePipeline(
        http: SafeHttp(
          rateLimiter: RateLimiter(seed: 1),
          fetcher: (uri, options) async => Response<List<int>>(
            requestOptions: RequestOptions(path: uri.toString()),
            statusCode: 200,
            data: fakePng(uri.toString().hashCode & 0xFF, 500),
          ),
        ),
        blobs: blobs,
        // Deterministic "webp": reversed original bytes.
        compressor: (bytes, {originalW, originalH, maxWidth}) async =>
            Uint8List.fromList(bytes.reversed.toList()),
      ),
    );
  });

  tearDown(() async {
    if (await tempRoot.exists()) await tempRoot.delete(recursive: true);
  });

  Chapter seed(int seriesId, String source, double number, String url) =>
      Chapter(
        seriesId: seriesId,
        sourceId: source,
        number: number,
        title: 'ตอนที่ $number',
        url: url,
        fetchedAt: 0,
      );

  Future<int> seedChapter(Chapter c, {List<String>? pageUrls}) async {
    final id = await chaptersDao.upsert(c);
    if (pageUrls != null) {
      await chaptersDao.replacePages(
          id,
          [
            for (var i = 0; i < pageUrls.length; i++)
              ChapterPage(chapterId: id, idx: i, url: pageUrls[i]),
          ],
      );
      await chaptersDao.setPageCount(id, pageUrls.length);
    }
    return id;
  }

  group('loadChapter', () {
    test('serves the DB page list with NO network (doc 10 §Prefetch)', () async {
      final c = seed(1, 'slow-manga', 5, 'https://a/ch5');
      final id = await seedChapter(
          c, pageUrls: ['https://img/1.jpg', 'https://img/2.jpg']);
      final loaded = await repo.loadChapter(
          (await chaptersDao.byId(id))!);
      expect(loaded.pages, hasLength(2));
      expect(loaded.pages.first.url, 'https://img/1.jpg');
    });

    test('empty list → source fetch → persisted (R2 bookkeeping)',
        () async {
      final source = FakeSource('slow-manga', pagesResults: {
        'https://a/ch5': ['https://img/x1.jpg', 'https://img/x2.jpg'],
      });
      final c = seed(1, 'slow-manga', 5, 'https://a/ch5');
      final id = await seedChapter(c);
      final repoWithSource = ReaderRepo(
        sources: [source],
        seriesDao: SeriesDao(db),
        chaptersDao: chaptersDao,
        blobs: BlobStore(rootDir: tempRoot, blobsDao: BlobsDao(db)),
        pipeline: repo.pipeline,
      );
      final loaded = await repoWithSource.loadChapter(
          (await chaptersDao.byId(id))!);
      expect(loaded.pages, hasLength(2));
      expect(source.pagesCalls, 1);
      // Persisted: a reload hits the DB only.
      await repoWithSource.loadChapter((await chaptersDao.byId(id))!);
      expect(source.pagesCalls, 1);
    });

    test('whole-chapter fallback: own source fails → sibling serves (07 §5)',
        () async {
      final dead = FakeSource('slow-manga'); // no pages → parse error
      final alive = FakeSource('go-manga', pagesResults: {
        'https://b/ch5': ['https://img/y1.jpg'],
      });
      final c1 = seed(1, 'slow-manga', 5, 'https://a/ch5');
      final c2 = seed(1, 'go-manga', 5, 'https://b/ch5');
      await seedChapter(c1);
      await seedChapter(c2);
      final repoWithSources = ReaderRepo(
        sources: [dead, alive],
        seriesDao: SeriesDao(db),
        chaptersDao: chaptersDao,
        blobs: BlobStore(rootDir: tempRoot, blobsDao: BlobsDao(db)),
        pipeline: repo.pipeline,
      );
      final loaded = await repoWithSources.loadChapter(c1);
      expect(loaded.chapter.sourceId, 'go-manga');
      expect(loaded.pages.first.url, 'https://img/y1.jpg');
    });

    test('all sources failing throws', () async {
      final dead1 = FakeSource('slow-manga');
      final dead2 = FakeSource('go-manga');
      final c1 = seed(1, 'slow-manga', 5, 'https://a/ch5');
      await seedChapter(c1);
      final c2 = seed(1, 'go-manga', 5, 'https://b/ch5');
      await seedChapter(c2);
      final repoWithSources = ReaderRepo(
        sources: [dead1, dead2],
        seriesDao: SeriesDao(db),
        chaptersDao: chaptersDao,
        blobs: BlobStore(rootDir: tempRoot, blobsDao: BlobsDao(db)),
        pipeline: repo.pipeline,
      );
      expect(() => repoWithSources.loadChapter(c1), throwsA(isA<SourceException>()));
    });
  });

  group('signed-URL revalidation (nekopost CDN ?verify=, 2026-11-01)', () {
    ReaderRepo repoWith(FakeSource s) => ReaderRepo(
          sources: [s],
          seriesDao: SeriesDao(db),
          chaptersDao: chaptersDao,
          blobs: BlobStore(rootDir: tempRoot, blobsDao: BlobsDao(db)),
          pipeline: repo.pipeline,
        );

    test('expiring source: cached rows re-fetched, hash kept by path',
        () async {
      final source = FakeSource('nekopost', urlsExpire: true, pagesResults: {
        'nekopost:chapter:100:5': [
          'https://cdn/collectManga/100/5/a.jpg?verify=NEW',
          'https://cdn/collectManga/100/5/b.jpg?verify=NEW',
        ],
      });
      final c = seed(1, 'nekopost', 5, 'nekopost:chapter:100:5');
      // Pre-rollout cache: UNSIGNED urls (dead since the CDN change) +
      // one already-downloaded page.
      final id = await seedChapter(c, pageUrls: [
        'https://cdn/collectManga/100/5/a.jpg',
        'https://cdn/collectManga/100/5/b.jpg',
      ]);
      await chaptersDao.setPageHash(id, 0, 'hash-a');

      final loaded =
          await repoWith(source).loadChapter((await chaptersDao.byId(id))!);
      expect(source.pagesCalls, 1);
      expect(loaded.pages.first.url, contains('verify=NEW'));
      // Disk-cache identity carried over by URL PATH -> page 0 stays a
      // cache hit instead of re-downloading.
      expect(loaded.pages.first.hash, 'hash-a');
      // The list expires in minutes -> every open revalidates.
      await repoWith(source).loadChapter((await chaptersDao.byId(id))!);
      expect(source.pagesCalls, 2);
    });

    test('revalidation failure (offline) -> stale rows still serve',
        () async {
      // No pagesResults entry -> pages() throws; the reader must not
      // blank chapters that still have disk-cached pages.
      final source = FakeSource('nekopost', urlsExpire: true);
      final c = seed(1, 'nekopost', 6, 'nekopost:chapter:100:6');
      final id = await seedChapter(c, pageUrls: ['https://cdn/old/1.jpg']);
      final loaded =
          await repoWith(source).loadChapter((await chaptersDao.byId(id))!);
      expect(loaded.pages.first.url, 'https://cdn/old/1.jpg');
    });

    test('non-expiring source keeps the DB-only contract', () async {
      final source = FakeSource('slow-manga',
          pagesResults: {'https://a/ch9': ['https://img/z.jpg']});
      final c = seed(1, 'slow-manga', 9, 'https://a/ch9');
      final id = await seedChapter(c, pageUrls: ['https://img/old.jpg']);
      await repoWith(source).loadChapter((await chaptersDao.byId(id))!);
      expect(source.pagesCalls, 0); // cached rows win, no network
    });
  });

  group('fetchPage + TaskQueue', () {
    test('resolvePage fallback: sibling serves once, hash lands on the '
        'ORIGINAL row, second resolve is disk-only', () async {
      // Primary's page URL never resolves → DNS validation fails fast →
      // resolvePage falls to the sibling whose URL the fetcher serves.
      final c1 = seed(1, 'slow-manga', 5, 'https://a/ch5');
      final id1 =
          await seedChapter(c1, pageUrls: ['https://dead.invalid/p0.jpg']);
      final c2 = seed(1, 'go-manga', 5, 'https://b/ch5');
      final id2 =
          await seedChapter(c2, pageUrls: ['https://www.example.com/p0.jpg']);

      var downloads = 0;
      final blobs = BlobStore(rootDir: tempRoot, blobsDao: BlobsDao(db));
      final repoFallback = ReaderRepo(
        sources: const [],
        seriesDao: SeriesDao(db),
        chaptersDao: chaptersDao,
        blobs: blobs,
        pipeline: ImagePipeline(
          http: SafeHttp(
            rateLimiter: RateLimiter(seed: 1),
            fetcher: (uri, options) async {
              downloads++;
              return Response<List<int>>(
                requestOptions: RequestOptions(path: uri.toString()),
                statusCode: 200,
                data: fakePng(9, 400),
              );
            },
          ),
          blobs: blobs,
          compressor: (bytes, {originalW, originalH, maxWidth}) async =>
              Uint8List.fromList(bytes.reversed.toList()),
        ),
      );

      final loaded =
          await repoFallback.loadChapter((await chaptersDao.byId(id1))!);
      final pf = await repoFallback.resolvePage(loaded, 0);
      expect(pf.hash, isNotNull);
      expect(downloads, 1, reason: 'sibling fetched exactly once');

      // The resolved hash is persisted onto the REQUESTED chapter's row —
      // the next open is a plain cache hit on the original ref.
      final rows = await chaptersDao.pages(id1);
      expect(rows.single.contentHash, pf.hash);

      final pf2 = await repoFallback.resolvePage(loaded, 0);
      expect(pf2.hash, pf.hash);
      expect(downloads, 1, reason: 'second resolve is disk-only');
      expect(await chaptersDao.pages(id2), isNotEmpty);
    });

    test('fetch stores blob, persists hash+dims back on chapter_pages',
        () async {
      final source = FakeSource('slow-manga');
      final repoWithSource = ReaderRepo(
        sources: [source],
        seriesDao: SeriesDao(db),
        chaptersDao: chaptersDao,
        blobs: BlobStore(rootDir: tempRoot, blobsDao: BlobsDao(db)),
        pipeline: repo.pipeline,
      );
      final c = seed(1, 'slow-manga', 1, 'https://a/ch1');
      final id = await seedChapter(c, pageUrls: ['https://www.example.com/p1.jpg']);
      final ref = ReaderPageRef(idx: 0, url: 'https://www.example.com/p1.jpg');

      final pf = await repoWithSource.fetchPage(id, ref, source.referer);
      expect(pf.path, startsWith('blobs/'));

      final rows = await chaptersDao.pages(id);
      expect(rows.single.contentHash, isNotNull);
    });

    test('a fetched page row ends with hash + bytes + dims set', () async {
      final source = FakeSource('slow-manga');
      final repoWithSource = ReaderRepo(
        sources: [source],
        seriesDao: SeriesDao(db),
        chaptersDao: chaptersDao,
        blobs: BlobStore(rootDir: tempRoot, blobsDao: BlobsDao(db)),
        pipeline: repo.pipeline,
      );
      final c = seed(1, 'slow-manga', 2, 'https://a/ch2');
      final id =
          await seedChapter(c, pageUrls: ['https://www.example.com/p2.jpg']);
      final ref = ReaderPageRef(idx: 0, url: 'https://www.example.com/p2.jpg');

      final pf = await repoWithSource.fetchPage(id, ref, source.referer);

      // setPageStored persists the WHOLE fetch result in its one UPDATE —
      // the row must carry hash, stored size and dims, not just the hash.
      final row = (await chaptersDao.pages(id)).single;
      expect(row.contentHash, pf.hash);
      expect(row.bytes, isNotNull);
      expect(row.bytes, greaterThan(0));
      expect(row.width, isNotNull);
      expect(row.height, isNotNull);
    });

    test('queue: max 2 active under load (doc 10 §Prefetch)', () async {
      var active = 0;
      var peak = 0;
      final gate = <Completer<void>>[];
      final q = TaskQueue(maxActive: 2);
      final futures = <Future<int>>[];
      for (var i = 0; i < 6; i++) {
        futures.add(q.run(() async {
          active++;
          peak = peak > active ? peak : active;
          final c = Completer<void>();
          gate.add(c);
          await c.future;
          active--;
          return i;
        }));
      }
      // First two run; the rest wait.
      await Future<void>.delayed(Duration.zero);
      expect(peak, 2);
      // Release the gates in waves — every finished task lets exactly one
      // waiter through, which opens the next gate.
      var released = 0;
      while (released < 6) {
        await Future<void>.delayed(Duration.zero);
        final wave = [...gate];
        gate.clear();
        for (final g in wave) {
          g.complete();
          released++;
        }
      }
      expect(await Future.wait(futures), [0, 1, 2, 3, 4, 5]);
    });

    test('queue: a promoted waiter takes the next free slot before '
        'earlier lower-priority ones', () async {
      final gate = <Completer<void>>[];
      final started = <int>[];
      final q = TaskQueue(maxActive: 1);
      final futures = <Future<int>>[];
      for (var i = 0; i < 3; i++) {
        futures.add(q.run(() async {
          started.add(i);
          final c = Completer<void>();
          gate.add(c);
          await c.future;
          return i;
        }, id: 't$i'));
      }
      await Future<void>.delayed(Duration.zero);
      expect(started, [0]); // the only slot is held by task 0

      // The reader "lands" on task 2 — its pending work jumps the queue.
      expect(q.reprioritize('t2', 1), isTrue);
      gate.removeAt(0).complete();
      await Future<void>.delayed(Duration.zero);
      expect(started, [0, 2], reason: 'promoted waiter ran before task 1');

      // Drain the rest: each completion releases exactly one waiter. The
      // trailing pump matters — a released waiter starts (and adds its
      // gate) in a MICROTASK, so without it the loop would check
      // `gate.isNotEmpty` before the next gate exists and exit early,
      // leaving a future forever pending (hung the first version of
      // this test).
      while (gate.isNotEmpty) {
        await Future<void>.delayed(Duration.zero);
        final wave = [...gate];
        gate.clear();
        for (final g in wave) {
          g.complete();
        }
        await Future<void>.delayed(Duration.zero);
      }
      expect(await Future.wait(futures), [0, 1, 2]);
    });

    test('queue: reprioritize misses unknown/running ids; demoteWhere '
        'lowers the matching ones', () async {
      final q = TaskQueue(maxActive: 1);
      final gate = <Completer<void>>[];
      final started = <String>[];
      final running = q.run(() async {
        started.add('running');
        final c = Completer<void>();
        gate.add(c);
        await c.future;
        return 1;
      }, id: 'a');
      await Future<void>.delayed(Duration.zero);
      expect(q.reprioritize('a', 5), isFalse, reason: 'already running');
      expect(q.reprioritize('missing', 5), isFalse, reason: 'never queued');

      // Two queued waiters, both promoted; demoteWhere drops the first
      // back down — the other one must take the next free slot.
      final w1 = q.run(() async {
        started.add('w1');
        return 1;
      }, id: 'page:1:1');
      final w2 = q.run(() async {
        started.add('w2');
        return 2;
      }, id: 'page:2:2');
      expect(q.reprioritize('page:1:1', 9), isTrue);
      expect(q.reprioritize('page:2:2', 8), isTrue);
      expect(q.demoteWhere((id) => id.startsWith('page:1:'), 1), 1);
      gate.removeAt(0).complete();
      await Future.wait([running, w1, w2]);
      expect(started, ['running', 'w2', 'w1']);
    });

    /// Recording-fetcher repo: [started] collects URLs in fetch START
    /// order, which mirrors the queue's release order. Hosts must really
    /// resolve (SafeHttp validates DNS before the fetcher runs), so the
    /// two fetched pages sit on example.com / www.example.com — separate
    /// rate-limiter gates, each first-request-immediate (no real timers).
    ({ReaderRepo repo, List<String> started}) recordingRepo() {
      final started = <String>[];
      final blobs = BlobStore(rootDir: tempRoot, blobsDao: BlobsDao(db));
      return (
        repo: ReaderRepo(
          sources: const [],
          seriesDao: SeriesDao(db),
          chaptersDao: chaptersDao,
          blobs: blobs,
          pipeline: ImagePipeline(
            http: SafeHttp(
              rateLimiter: RateLimiter(seed: 1),
              fetcher: (uri, options) async {
                started.add(uri.toString());
                return Response<List<int>>(
                  requestOptions: RequestOptions(path: uri.toString()),
                  statusCode: 200,
                  data: fakePng(uri.toString().hashCode & 0xFF, 300),
                );
              },
            ),
            blobs: blobs,
            compressor: (bytes, {originalW, originalH, maxWidth}) async =>
                Uint8List.fromList(bytes.reversed.toList()),
          ),
        ),
        started: started,
      );
    }

    test('prioritizeVisible: the page the reader lands on is fetched '
        'before pages queued ahead of it', () async {
      final g = recordingRepo();
      final urls = [
        for (var i = 0; i < 8; i++) 'https://example.com/p$i.jpg',
      ];
      urls[2] = 'https://example.com/p2.jpg';
      urls[5] = 'https://www.example.com/p5.jpg';
      final c = seed(1, 'slow-manga', 9, 'https://a/ch9');
      final id = await seedChapter(c, pageUrls: urls);
      final loaded = LoadedChapter(
        chapter: (await chaptersDao.byId(id))!,
        pages: [for (var i = 0; i < urls.length; i++) ReaderPageRef(idx: i, url: urls[i])],
        referer: '',
      );

      // Background tasks hold both queue slots (like downloads do).
      final bg = [Completer<void>(), Completer<void>()];
      final bg0 = g.repo.queue.run(() => bg[0].future);
      final bg1 = g.repo.queue.run(() => bg[1].future);
      await Future<void>.delayed(Duration.zero);

      // Pages 2 and 5 queue; the reader flashes past 2 and lands on 5.
      final f2 = g.repo.fetchPage(id, loaded.pages[2], '');
      final f5 = g.repo.fetchPage(id, loaded.pages[5], '');
      await Future<void>.delayed(Duration.zero);
      g.repo.prioritizeVisible(loaded, 2);
      g.repo.prioritizeVisible(loaded, 5); // demotes 2's promotion back
      expect(g.started, isEmpty);

      // Free ONE slot: page 5's fetch takes it — page 2 stays queued.
      bg[0].complete();
      await f5;
      expect(g.started, [urls[5]]);
      bg[1].complete();
      await f2;
      await Future.wait([bg0, bg1]);
      expect(g.started, [urls[5], urls[2]]);
    });

    test('prioritizeVisible: a promotion that arrives before the fetch is '
        'queued is honored when it enqueues (sticky)', () async {
      final g = recordingRepo();
      final urls = [
        for (var i = 0; i < 8; i++) 'https://example.com/p$i.jpg',
      ];
      urls[2] = 'https://example.com/p2.jpg';
      urls[5] = 'https://www.example.com/p5.jpg';
      final c = seed(1, 'slow-manga', 9, 'https://a/ch9');
      final id = await seedChapter(c, pageUrls: urls);
      final loaded = LoadedChapter(
        chapter: (await chaptersDao.byId(id))!,
        pages: [for (var i = 0; i < urls.length; i++) ReaderPageRef(idx: i, url: urls[i])],
        referer: '',
      );

      final bg = [Completer<void>(), Completer<void>()];
      final bg0 = g.repo.queue.run(() => bg[0].future);
      final bg1 = g.repo.queue.run(() => bg[1].future);
      await Future<void>.delayed(Duration.zero);

      // Page 2 queues; the user lands on 5 BEFORE its slot has resolved
      // anything (the disk-cache check is still running) — the promotion
      // must survive until page 5's fetch is enqueued.
      final f2 = g.repo.fetchPage(id, loaded.pages[2], '');
      await Future<void>.delayed(Duration.zero);
      g.repo.prioritizeVisible(loaded, 5);
      final f5 = g.repo.fetchPage(id, loaded.pages[5], '');

      bg[0].complete();
      await f5;
      expect(g.started, [urls[5]]);
      bg[1].complete();
      await f2;
      await Future.wait([bg0, bg1]);
      expect(g.started, [urls[5], urls[2]]);
    });
  });

  group('adjacentChapter', () {
    test('next prefers the same source, nearest number wins', () async {
      await seedChapter(seed(1, 'slow-manga', 9, 'https://a/9'));
      await seedChapter(seed(1, 'go-manga', 9, 'https://b/9'));
      await seedChapter(seed(1, 'go-manga', 9.5, 'https://b/9.5'));
      await seedChapter(seed(1, 'slow-manga', 10, 'https://a/10'));

      final current = seed(1, 'go-manga', 9, 'https://b/9');
      final next = await chaptersDao.adjacent(current, forward: true);
      expect(next!.number, 9.5); // nearest above, same source go-manga
      final prev = await chaptersDao.adjacent(
          seed(1, 'go-manga', 9, 'https://b/9'), forward: false);
      expect(prev, isNull); // nothing below 9
    });
  });
}
