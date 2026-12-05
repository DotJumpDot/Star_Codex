import 'dart:io' as io;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:dio/dio.dart' show RequestOptions, Response;
import 'package:sqflite/sqflite.dart' show Database;

import 'package:star_codex/core/net/rate_limiter.dart';
import 'package:star_codex/core/net/safe_http.dart';
import 'package:star_codex/data/dao/blobs_dao.dart';
import 'package:star_codex/data/dao/chapters_dao.dart';
import 'package:star_codex/data/dao/library_dao.dart';
import 'package:star_codex/data/dao/series_dao.dart';
import 'package:star_codex/data/dao/settings_dao.dart';
import 'package:star_codex/data/repo/downloads_repo.dart';
import 'package:star_codex/data/repo/reader_repo.dart';
import 'package:star_codex/data/storage/blob_store.dart';
import 'package:star_codex/data/storage/cache_janitor.dart';
import 'package:star_codex/data/storage/image_pipeline.dart';

import 'fake_source.dart';
import 'helpers.dart';

Uint8List _fakePng(int seed, int size) {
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
  late SeriesDao seriesDao;
  late SettingsDao settingsDao;
  late DownloadsDao downloadsDao;
  late BlobStore blobs;
  late ReaderRepo readerRepo;
  late CacheJanitor janitor;
  late FakeSource source;

  setUp(() async {
    db = await openTestDb();
    tempRoot = await io.Directory.systemTemp.createTemp('starcodex_snap_t');
    await SeriesDao(db).upsertByTitleNorm(Series(
      title: 'Nano Machine',
      titleNorm: 'nano machine',
      createdAt: 0,
      updatedAt: 0,
    ));
    seriesDao = SeriesDao(db);
    chaptersDao = ChaptersDao(db);
    settingsDao = SettingsDao(db);
    downloadsDao = DownloadsDao(db);
    blobs = BlobStore(rootDir: tempRoot, blobsDao: BlobsDao(db));
    await blobs.ensureDir();
    source = FakeSource('slow-manga');
    readerRepo = ReaderRepo(
      sources: [source],
      seriesDao: seriesDao,
      chaptersDao: chaptersDao,
      blobs: blobs,
      pipeline: ImagePipeline(
        http: SafeHttp(
          rateLimiter: RateLimiter(seed: 1),
          fetcher: (uri, options) async => Response<List<int>>(
            requestOptions: RequestOptions(path: uri.toString()),
            statusCode: 200,
            data: _fakePng(uri.toString().hashCode & 0xFF, 500),
          ),
        ),
        blobs: blobs,
        compressor: (bytes, {originalW, originalH, maxWidth}) async =>
            Uint8List.fromList(bytes.reversed.toList()),
      ),
    );
    janitor = CacheJanitor(db: db, blobs: blobs, settings: settingsDao);
  });

  tearDown(() async {
    if (await tempRoot.exists()) await tempRoot.delete(recursive: true);
  });

  DownloadsRepo repo({
    Duration snapshotCooldown = const Duration(milliseconds: 400),
  }) =>
      DownloadsRepo(
        readerRepo: readerRepo,
        seriesDao: seriesDao,
        chaptersDao: chaptersDao,
        downloadsDao: downloadsDao,
        settingsDao: settingsDao,
        janitor: janitor,
        snapshotCooldown: snapshotCooldown,
      );

  /// One queued chapter of series 1 (Nano Machine). [hashed] leading page
  /// rows carry a content hash — they read as already downloaded.
  Future<int> seedChapter({
    required double number,
    int pageCount = 0,
    int hashed = 0,
    int priority = 0,
    int createdAt = 1,
  }) async {
    final c = Chapter(
      seriesId: 1,
      sourceId: 'slow-manga',
      number: number,
      url: 'https://www.slow-manga.net/c$number',
      fetchedAt: 0,
    );
    final id = await chaptersDao.upsert(c);
    if (pageCount > 0) {
      await chaptersDao.replacePages(id, [
        for (var i = 0; i < pageCount; i++)
          ChapterPage(
            chapterId: id,
            idx: i,
            url: 'https://www.example.com/c$number-$i.jpg',
          ),
      ]);
      for (var i = 0; i < hashed; i++) {
        await chaptersDao.setPageHash(id, i, 'h$number-$i');
      }
    }
    await downloadsDao.enqueue(id, priority: priority, createdAt: createdAt);
    return id;
  }

  test('snapshot rows: titles, numbers, states, page counts, order', () async {
    await db.update('series', {'cover_hash': 'abc123'}, where: 'id = 1');
    // Three queued chapters. Order comes from priority DESC, then
    // created_at ASC — the order the four old byState scans produced.
    final first = await seedChapter(
        number: 1.5, pageCount: 3, hashed: 1, priority: 5, createdAt: 2);
    final second = await seedChapter(
        number: 2, pageCount: 2, hashed: 2, priority: 0, createdAt: 1);
    final third =
        await seedChapter(number: 3, priority: 0, createdAt: 3);

    final repo1 = repo();
    final got = <QueueSnapshot>[];
    final sub = repo1.snapshots.listen(got.add);
    await repo1.refreshSnapshot();
    await Future<void>.delayed(const Duration(milliseconds: 50));

    expect(got, hasLength(1));
    final rows = got.single.rows;
    expect(rows.map((r) => r.chapterId).toList(), [first, second, third]);
    expect(rows.map((r) => r.seriesTitle).toList(),
        ['Nano Machine', 'Nano Machine', 'Nano Machine']);
    expect(rows.map((r) => r.number).toList(), [1.5, 2.0, 3.0]);
    expect(rows.map((r) => r.state).toList(), ['queued', 'queued', 'queued']);
    expect(rows.map((r) => r.pagesDone).toList(), [1, 2, 0]);
    expect(rows.map((r) => r.pagesTotal).toList(), [3, 2, 0]);
    expect(rows.map((r) => r.seriesId).toList(), [1, 1, 1]);
    expect(rows.map((r) => r.sourceId).toList(),
        ['slow-manga', 'slow-manga', 'slow-manga']);
    expect(rows.map((r) => r.coverHash).toList(),
        ['abc123', 'abc123', 'abc123']);
    expect(rows.map((r) => r.isNovel).toList(), [false, false, false]);
    expect(rows.map((r) => r.error).toList(), [null, null, null]);
    expect(repo1.debugSnapshotBuilds, 1);
    await sub.cancel();
  });

  test('a 3-page chapter rebuilds the snapshot at most twice, not per page',
      () async {
    // A cooldown longer than the chapter pins the coalescing: real page
    // fetches are host-paced at 700 ms+, so a 400 ms window would depend on
    // wall-clock luck. The production default is exercised implicitly.
    final id = await seedChapter(number: 1, pageCount: 3);
    final repo1 = repo(snapshotCooldown: const Duration(minutes: 1));
    await repo1.tick();

    expect(await downloadsDao.isDownloaded(id), isTrue);
    // One rebuild for the running state + one final rebuild from tick().
    // A per-page loop would have produced five.
    expect(repo1.debugSnapshotBuilds, 2,
        reason: 'snapshot rebuilds during one 3-page chapter');

    // Control: with the gate open, every page plus the final state rebuilds
    // — the counter counts query runs, not stream emissions.
    final id2 = await seedChapter(number: 2, pageCount: 3);
    final repo2 = repo(snapshotCooldown: Duration.zero);
    await repo2.tick();
    expect(await downloadsDao.isDownloaded(id2), isTrue);
    expect(repo2.debugSnapshotBuilds, 5);
  });

  test('state rank order: running, queued, paused, error', () async {
    final a = await seedChapter(number: 1, createdAt: 1);
    final b = await seedChapter(number: 2, createdAt: 2);
    final c = await seedChapter(number: 3, createdAt: 3);
    final d = await seedChapter(number: 4, createdAt: 4);
    await downloadsDao.updateState(a, 'error', error: 'boom');
    await downloadsDao.updateState(b, 'paused');
    await downloadsDao.updateState(c, 'running');
    // d stays queued.

    final repo1 = repo();
    final got = <QueueSnapshot>[];
    final sub = repo1.snapshots.listen(got.add);
    await repo1.refreshSnapshot();
    await Future<void>.delayed(const Duration(milliseconds: 50));

    expect(got.single.rows.map((r) => r.chapterId).toList(), [c, d, b, a]);
    expect(got.single.rows.map((r) => r.state).toList(),
        ['running', 'queued', 'paused', 'error']);
    expect(got.single.rows.last.error, 'boom');
    await sub.cancel();
  });

  test('an unchanged queue does not emit a second snapshot', () async {
    await seedChapter(number: 1, pageCount: 2, hashed: 1);
    final repo1 = repo();
    final got = <QueueSnapshot>[];
    final sub = repo1.snapshots.listen(got.add);

    await repo1.refreshSnapshot();
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(got, hasLength(1));

    await repo1.refreshSnapshot();
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(got, hasLength(1), reason: 'identical rows are suppressed');
    expect(repo1.debugSnapshotBuilds, 2,
        reason: 'the query ran twice, the stream emitted once');
    await sub.cancel();
  });
}
