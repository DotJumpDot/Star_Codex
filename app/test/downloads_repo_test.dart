import 'dart:async' show Completer, StreamController;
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
  late SeriesDao seriesDao;
  late SettingsDao settingsDao;
  late DownloadsDao downloadsDao;
  late BlobStore blobs;
  late ReaderRepo readerRepo;
  late CacheJanitor janitor;
  late FakeSource source;
  late StreamController<QueueSnapshot> snapshots;
  final fetchedUrls = <String>[];

  setUp(() async {
    db = await openTestDb();
    tempRoot = await io.Directory.systemTemp.createTemp('starcodex_dl_t');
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
          fetcher: (uri, options) async {
            fetchedUrls.add(uri.toString());
            return Response<List<int>>(
              requestOptions: RequestOptions(path: uri.toString()),
              statusCode: 200,
              data: fakePng(uri.toString().hashCode & 0xFF, 500),
            );
          },
        ),
        blobs: blobs,
        compressor: (bytes, {originalW, originalH, maxWidth}) async =>
            Uint8List.fromList(bytes.reversed.toList()),
      ),
    );
    janitor = CacheJanitor(
        db: db, blobs: blobs, settings: settingsDao);
    snapshots = StreamController<QueueSnapshot>.broadcast();
  });

  tearDown(() async {
    await snapshots.close();
    if (await tempRoot.exists()) await tempRoot.delete(recursive: true);
  });

  DownloadsRepo repo({
    Future<bool> Function()? isUnmetered,
    Duration active = const Duration(seconds: 1),
    Duration idle = const Duration(seconds: 30),
  }) =>
      DownloadsRepo(
        readerRepo: readerRepo,
        seriesDao: seriesDao,
        chaptersDao: chaptersDao,
        downloadsDao: downloadsDao,
        settingsDao: settingsDao,
        janitor: janitor,
        isUnmetered: isUnmetered,
        activeInterval: active,
        idleInterval: idle,
      )..snapshots.listen(snapshots.add);

  /// [prepopulatePages] false simulates a chapter the user NEVER opened in
  /// the reader (no chapter_pages rows) — the normal download case.
  Future<int> seedChapter(
      {List<String> pages = const ['https://www.example.com/p1.jpg'],
      String type = 'manhwa',
      double number = 1,
      bool prepopulatePages = true}) async {
    await db.update('series', {'type': type},
        where: 'title_norm = ?', whereArgs: ['nano machine']);
    final urlNum =
        number == number.roundToDouble() ? number.toInt() : number;
    final c = Chapter(
      seriesId: 1,
      sourceId: 'slow-manga',
      number: number,
      url: 'https://www.slow-manga.net/c$urlNum',
      fetchedAt: 0,
    );
    source.pagesResults[c.url] = pages;
    final id = await chaptersDao.upsert(c);
    if (prepopulatePages) {
      await chaptersDao.replacePages(id, [
        for (var i = 0; i < pages.length; i++)
          ChapterPage(chapterId: id, idx: i, url: pages[i]),
      ]);
    }
    await downloadsDao.enqueue(id, createdAt: 1);
    return id;
  }

  test('tick downloads a chapter: blobs land, state=done, pins recompute',
      () async {
    final id = await seedChapter();
    final got = <QueueSnapshot>[];
    final sub = snapshots.stream.listen(got.add);
    final repo1 = repo();
    await repo1.tick();
    await repo1.tick(); // snapshot pass

    expect(await downloadsDao.isDownloaded(id), isTrue);
    final pages = await chaptersDao.pages(id);
    expect(pages.every((p) => p.contentHash != null), isTrue);
    expect(await blobs.totalBytes(pinned: true), greaterThan(0));
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(got, isNotEmpty);
    expect(got.last.hasActive, isFalse);
    await sub.cancel();
  });

  test('tick runs downloads_parallel chapters at once, then the next pass '
      'takes the rest (2026-12-24)', () async {
    final gate = Completer<void>();
    final started = <String>{};
    final blocking = ReaderRepo(
      sources: [source],
      seriesDao: seriesDao,
      chaptersDao: chaptersDao,
      blobs: blobs,
      pipeline: ImagePipeline(
        http: SafeHttp(
          rateLimiter: RateLimiter(seed: 1),
          fetcher: (uri, options) async {
            started.add(uri.toString());
            if (!gate.isCompleted) await gate.future;
            return Response<List<int>>(
              requestOptions: RequestOptions(path: uri.toString()),
              statusCode: 200,
              data: fakePng(uri.toString().hashCode & 0xFF, 500),
            );
          },
        ),
        blobs: blobs,
        compressor: (bytes, {originalW, originalH, maxWidth}) async =>
            Uint8List.fromList(bytes.reversed.toList()),
      ),
    );
    final repo1 = DownloadsRepo(
      readerRepo: blocking,
      seriesDao: seriesDao,
      chaptersDao: chaptersDao,
      downloadsDao: downloadsDao,
      settingsDao: settingsDao,
      janitor: janitor,
    );
    final ids = [
      for (var n = 1; n <= 4; n++)
        await seedChapter(
            number: n.toDouble(),
            pages: ['https://www.example.com/p$n.jpg']),
    ];
    await settingsDao.upsert('downloads_parallel', '3');

    final running = repo1.tick();
    // Three active chapters' pages are in flight BEFORE any finishes —
    // they bypass the reader's 2-slot queue.
    await _waitFor(() => started.length >= 3);
    expect(started.length, 3);
    expect((await downloadsDao.byState('running')).length, 3);
    expect((await downloadsDao.byState('queued')).length, 1);
    gate.complete();
    await running;
    expect(await downloadsDao.isDownloaded(ids[0]), isTrue);
    expect(await downloadsDao.isDownloaded(ids[1]), isTrue);
    expect(await downloadsDao.isDownloaded(ids[2]), isTrue);
    expect((await downloadsDao.byState('queued')).length, 1);

    await repo1.tick(); // the next pass picks up the fourth chapter
    expect(await downloadsDao.isDownloaded(ids[3]), isTrue);
  });

  test('unfailing retries: 3 strikes → error, backoff gates the 2nd try',
      () async {
    final id = await seedChapter(prepopulatePages: false);
    source.error = StateError('host down');
    final repo1 = repo();
    await repo1.tick(); // fail 1 → queued + backoff
    expect((await downloadsDao.byState('queued')).length, 1);
    await repo1.tick(); // backoff-gated: still queued, no new attempt
    expect((await downloadsDao.byState('queued')).length, 1);

    // Force past the backoff gate by resuming (clears it) twice more.
    await repo1.resume(id);
    await repo1.tick(); // fail 2
    await repo1.resume(id);
    await repo1.tick(); // fail 3 → error
    final rows = await downloadsDao.byState('error');
    expect(rows.single['chapter_id'] as int, id);
    expect(rows.single['error'], isNotNull);
  });

  test('resume retries a failed chapter and finishes it', () async {
    final id = await seedChapter(prepopulatePages: false);
    source.error = StateError('down');
    final repo1 = repo();
    await repo1.tick();
    await repo1.resume(id);
    await repo1.tick();
    source.error = null;
    await repo1.resume(id);
    await repo1.tick();
    expect(await downloadsDao.isDownloaded(id), isTrue);
  });

  test('pause + pauseAll keep rows out of the worker', () async {
    final id = await seedChapter();
    final repo1 = repo();
    await repo1.pause(id);
    await repo1.tick();
    expect(await downloadsDao.isDownloaded(id), isFalse);

    await downloadsDao.updateState(id, 'queued');
    final id2 = await seedChapter(number: 2);
    expect(id2, isNot(id)); // distinct row, not an upsert onto chapter 1
    await repo1.pauseAll();
    await repo1.tick();
    expect(await downloadsDao.isDownloaded(id), isFalse);
    expect(await downloadsDao.isDownloaded(id2), isFalse);

    // resumeAll flips every paused row back to queued (Offline tab's
    // pause-all button turns into resume-all, 2026-12-24).
    await repo1.resumeAll();
    expect((await downloadsDao.byState('queued')).length, 2);
    await repo1.tick();
    expect(await downloadsDao.isDownloaded(id), isTrue);
    expect(await downloadsDao.isDownloaded(id2), isTrue);
  });

  test('wi-fi-only ON + metered check → queue untouched', () async {
    final id = await seedChapter();
    var meteredCalls = 0;
    final repo1 = repo(isUnmetered: () async {
      meteredCalls++;
      return false;
    });
    final got = <QueueSnapshot>[];
    final sub = snapshots.stream.listen(got.add);
    await repo1.tick();
    expect(meteredCalls, 1);
    expect(await downloadsDao.isDownloaded(id), isFalse);
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(got.any((s) => s.wifiPaused), isTrue);
    await sub.cancel();
  });

  test('novel chapter: text stored via loadNovelText, done without pages',
      () async {
    final id = await seedChapter(type: 'novel');
    source.novelTexts['https://www.slow-manga.net/c1'] = 'ตอนที่ 1\n\nจบ';
    final repo1 = repo();
    // Text, not pages — the estimate must not burn the 8 MB page default.
    expect(await repo1.estimateBytes([id]), 64 * 1024);
    await repo1.tick();
    expect(await downloadsDao.isDownloaded(id), isTrue);
    expect(await chaptersDao.text(id), 'ตอนที่ 1\n\nจบ');
  });

  test('readyOffline lists only series with blobs still on disk', () async {
    await seedChapter(pages: const [
      'https://www.example.com/p1.jpg',
      'https://www.example.com/p2.jpg',
    ]);
    final repo1 = repo();
    await repo1.tick();
    await repo1.tick();

    var ready = await repo1.readyOffline();
    expect(ready.single.chapterCount, 1);
    expect(ready.single.bytes, greaterThan(0));

    // Simulate cache loss: delete the blob FILES (integrity pass drops the
    // rows; the downloads row must then demote → tab no longer lists).
    final dir = blobs.blobsDir;
    await for (final f in dir.list(recursive: true)) {
      if (f is io.File) await f.delete();
    }
    await janitor.runNow(withIntegrity: true);
    ready = await repo1.readyOffline();
    expect(ready, isEmpty);
    final done = await downloadsDao.byState('done');
    expect(done, isEmpty); // demoted, not stale-listed
  });

  test('un-opened chapter (no page rows): download persists pages + hashes',
      () async {
    final id = await seedChapter(prepopulatePages: false, pages: const [
      'https://www.example.com/a.jpg',
      'https://www.example.com/b.jpg',
    ]);
    final repo1 = repo();
    await repo1.tick();
    await repo1.tick();

    // Before the fix: setPageHash wrote to nothing, blobs landed unlinked,
    // and the done row demoted at the next integrity pass.
    expect(await downloadsDao.isDownloaded(id), isTrue);
    final pages = await chaptersDao.pages(id);
    expect(pages.length, 2);
    expect(pages.every((p) => p.contentHash != null), isTrue);
    expect((await chaptersDao.byId(id))!.pageCount, 2);
    expect(await repo1.readyOffline(), isNotEmpty);
  });

  test('estimate: unfetched → 8 MB default; fetched pages use real size',
      () async {
    final id = await seedChapter(pages: const [
      'https://www.example.com/p1.jpg',
    ]);
    final repo1 = repo();
    expect(await repo1.estimateBytes([id]), 8 * 1024 * 1024);
    await repo1.tick();
    expect(await repo1.estimateBytes([id]),
        lessThan(8 * 1024 * 1024)); // real ~500-byte page
  });

  // Regression (2026-12-04): the worker used to run a 1 s periodic timer
  // forever — two DB queries + a connectivity check every second even with
  // an empty queue. It now sleeps (slow probe) and wakes on enqueue.
  group('worker lifecycle', () {
    test('idle → slow probe; enqueue wakes it; stop halts it', () async {
      final id = await seedChapter();
      await downloadsDao.delete(id); // the chapter exists, the queue is empty
      final r = repo(
        active: const Duration(milliseconds: 10),
        idle: const Duration(milliseconds: 200),
      );
      r.start();
      // tick() clears debugTicking, then awaits its empty-queue probe and
      // only then arms the next timer — wait for the arm, not just the tick
      // end, or the read below lands inside that async gap.
      await _waitFor(() =>
          r.debugTicks >= 1 &&
          !r.debugTicking &&
          r.debugNextDelay == const Duration(milliseconds: 200));
      expect(
        r.debugNextDelay,
        const Duration(milliseconds: 200),
        reason: 'an empty queue settles into the slow probe',
      );

      final idleFrom = r.debugTicks;
      await Future<void>.delayed(const Duration(milliseconds: 500));
      // 500 ms at a 200 ms probe ≈ 2 ticks; a 10 ms loop would have run 50.
      expect(
        r.debugTicks - idleFrom,
        lessThanOrEqualTo(4),
        reason: 'no active polling while idle',
      );

      // The detail screen's path: repo.enqueue → immediate wake.
      final before = r.debugTicks;
      await r.enqueue(id, priority: 1, createdAt: 2);
      expect(r.debugNextDelay, Duration.zero, reason: 'wake is immediate');
      await _waitFor(() => r.debugTicks > before && !r.debugTicking);
      expect(
        await downloadsDao.isDownloaded(id),
        isTrue,
        reason: 'the woken worker downloaded the chapter',
      );

      r.stop();
      final stopped = r.debugTicks;
      await Future<void>.delayed(const Duration(milliseconds: 300));
      expect(r.debugTicks, stopped, reason: 'stop() halts the loop');
      expect(r.debugNextDelay, isNull);
    });
  });
}

/// Polls [cond] until true (real timers — the worker uses real ones).
Future<void> _waitFor(
  bool Function() cond, {
  Duration timeout = const Duration(seconds: 5),
}) async {
  final sw = Stopwatch()..start();
  while (!cond()) {
    if (sw.elapsed > timeout) fail('timed out waiting for the condition');
    await Future<void>.delayed(const Duration(milliseconds: 5));
  }
}
