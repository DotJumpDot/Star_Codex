import 'dart:async';
import 'dart:math';

import '../../core/foreground_guard.dart';
import '../../core/settings_provider.dart';
import '../dao/chapters_dao.dart';
import '../dao/library_dao.dart' show DownloadsDao;
import '../dao/series_dao.dart';
import '../dao/settings_dao.dart';
import '../storage/cache_janitor.dart';
import 'reader_repo.dart';

/// One Offline-tab queue row (doc 13 §A): chapter identity + live page
/// progress + state.
class QueueRow {
  const QueueRow({
    required this.chapterId,
    required this.seriesId,
    required this.seriesTitle,
    required this.coverHash,
    required this.number,
    required this.sourceId,
    required this.state,
    this.error,
    this.pagesDone = 0,
    this.pagesTotal = 0,
    required this.isNovel,
  });

  final int chapterId;
  final int seriesId;
  final String seriesTitle;
  final String? coverHash;
  final double number;
  final String sourceId;
  final String state; // queued | running | paused | error
  final String? error;
  final int pagesDone;
  final int pagesTotal;
  final bool isNovel;
}

/// Immutable snapshot of the downloads queue — the Offline tab's second
/// section + progress bars (doc 13 §A).
class QueueSnapshot {
  const QueueSnapshot({
    this.rows = const [],
    this.wifiPaused = false,
    this.pinnedBytes = 0,
  });

  final List<QueueRow> rows;
  final bool wifiPaused;
  final int pinnedBytes;

  bool get hasActive =>
      rows.any((r) => r.state == 'running' || r.state == 'queued');
}

/// The pinned-downloads queue engine (doc 13 §A). ONE foreground worker,
/// awake only while work exists: queued/running rows → a 1 s poll, an
/// empty queue → a slow 30 s probe (the queue can also be filled by a
/// backup import). Tests drive [tick] directly and never need [start];
/// [activeInterval]/[idleInterval] are injectable so the lifecycle itself
/// is testable without fake clocks.
///
/// Page fetches reuse the READER's pipeline + persistence through
/// [ReaderRepo.fetchPageForDownload] (NOT the reader's 2-slot queue — see
/// that method), so downloads dedup and persist hashes the same way.
class DownloadsRepo {
  DownloadsRepo({
    required this.readerRepo,
    required this.seriesDao,
    required this.chaptersDao,
    required this.downloadsDao,
    required this.settingsDao,
    required this.janitor,
    this.isUnmetered,
    this.guard,
    this.activeInterval = const Duration(seconds: 1),
    this.idleInterval = const Duration(seconds: 30),
    this.snapshotCooldown = const Duration(seconds: 1),
  });

  final ReaderRepo readerRepo;
  final SeriesDao seriesDao;
  final ChaptersDao chaptersDao;
  final DownloadsDao downloadsDao;
  final SettingsDao settingsDao;
  final CacheJanitor janitor;

  /// Poll spacing while the queue has work / while it is empty.
  final Duration activeInterval;
  final Duration idleInterval;

  /// Minimum REAL time between two page-loop snapshot rebuilds (2026-12-06:
  /// the worker used to rebuild the entire queue snapshot after every
  /// page, and every distinct snapshot makes a mounted Offline tab re-run
  /// its ready-offline query). A page takes 0.3–1 s, so one second keeps
  /// the "12/23 หน้า" progress live while cutting most mid-chapter
  /// emissions. Injectable so a test can pin the coalescing without racing
  /// the real host pacing.
  final Duration snapshotCooldown;

  /// Broadcast after every state change — the Offline tab + bell UI
  /// listen instead of polling.
  final _snapshots = StreamController<QueueSnapshot>.broadcast();
  Stream<QueueSnapshot> get snapshots => _snapshots.stream;

  /// Injectable network check (connectivity_plus in main(), faked in
  /// tests). False = metered connection right now.
  final Future<bool> Function()? isUnmetered;

  /// Parks the page loop while a reader is open (ForegroundGuard) —
  /// parallel downloads must never slow down reading. Null in unit tests.
  final ForegroundGuard? guard;

  Timer? _timer;

  /// True between [start] and [stop] — only then does the worker reschedule
  /// itself (tests call [tick] directly and must not leave timers behind).
  bool _loop = false;
  bool _ticking = false;
  bool _wifiPausedAnnounced = false;

  /// Test hooks: how many ticks ran, the delay the next one is due in
  /// (null = no timer armed), whether a tick is mid-flight, and how many
  /// times [refreshSnapshot] actually ran its queue query.
  int debugTicks = 0;
  Duration? debugNextDelay;
  bool get debugTicking => _ticking;
  int debugSnapshotBuilds = 0;

  /// 3 retries with doubling backoff, then state=error (doc 13 §Engine).
  /// In-memory only — the v1 worker dies with the app anyway.
  final _failures = <int, int>{};
  final _notBefore = <int, int>{};

  static const _maxRetries = 3;
  static const _estimateBytesPerChapter = 8 * 1024 * 1024;
  static const _estimateBytesPerNovel = 64 * 1024;

  /// Chapters the worker runs AT THE SAME TIME (user request 2026-12-11,
  /// raised + made a setting 2026-12-24): `downloads_parallel`, 1–10,
  /// default 3. The per-host image gate (4 concurrent / 200 ms) and the
  /// ForegroundGuard park still bound wire traffic and reading.
  static const defaultParallel = 3;
  static const maxParallelLimit = 10;

  /// Monotonic real time for the page-loop cooldown — a wall-clock jump must
  /// not stall or burst the progress updates. [refreshSnapshot] stamps it.
  final _clock = Stopwatch()..start();
  int _lastSnapshotBuildAtMs = -1000000;

  /// Section 1 of the Offline tab (doc 13 §A): done downloads whose files
  /// STILL EXIST on disk, grouped per series. The JOIN through `blobs` is
  /// the truthfulness rule — a done row whose pages lost their blobs never
  /// appears (the janitor demotes the row itself at startup; this query is
  /// the belt-and-braces that the list equals disk between runs).
  Future<List<OfflineSeries>> readyOffline() async {
    final db = seriesDao.db;
    final rows = await db.rawQuery('''
      SELECT s.id AS sid, s.title, s.original_title, s.cover_hash,
             COUNT(DISTINCT c.id) AS n, SUM(b.bytes) AS bytes,
             GROUP_CONCAT(c.id) AS chapter_ids
      FROM downloads d
      JOIN chapters c ON c.id = d.chapter_id
      JOIN series s ON s.id = c.series_id
      JOIN chapter_pages cp ON cp.chapter_id = c.id
        AND cp.content_hash IS NOT NULL
      JOIN blobs b ON b.hash = cp.content_hash
      WHERE d.state = 'done'
      GROUP BY s.id
    ''');
    final novelRows = await db.rawQuery('''
      SELECT s.id AS sid, s.title, s.original_title, s.cover_hash,
             COUNT(DISTINCT c.id) AS n, 0 AS bytes,
             GROUP_CONCAT(c.id) AS chapter_ids
      FROM downloads d
      JOIN chapters c ON c.id = d.chapter_id
      JOIN series s ON s.id = c.series_id
      JOIN chapter_text ct ON ct.chapter_id = c.id
      WHERE d.state = 'done'
        AND s.id NOT IN (
          SELECT c2.series_id FROM downloads d2
          JOIN chapters c2 ON c2.id = d2.chapter_id
          JOIN chapter_pages cp2 ON cp2.chapter_id = c2.id
            AND cp2.content_hash IS NOT NULL
          JOIN blobs b2 ON b2.hash = cp2.content_hash
          WHERE d2.state = 'done')
      GROUP BY s.id
    ''');
    return [
      for (final r in [...rows, ...novelRows])
        OfflineSeries(
          seriesId: r['sid'] as int,
          title: r['title'] as String,
          originalTitle: r['original_title'] as String?,
          coverHash: r['cover_hash'] as String?,
          chapterCount: r['n'] as int,
          bytes: (r['bytes'] as num?)?.toInt() ?? 0,
          chapterIds:
              (r['chapter_ids'] as String).split(',').map(int.parse).toList(),
        ),
    ];
  }

  void start() {
    _loop = true;
    // First check after one active beat: a restored queue starts promptly,
    // an empty one settles into the slow probe from then on.
    _schedule(activeInterval);
  }

  void stop() {
    _loop = false;
    _timer?.cancel();
    _timer = null;
    debugNextDelay = null;
  }

  /// New work was queued/resumed — tick immediately instead of waiting for
  /// the idle probe.
  void wake() {
    if (_loop) _schedule(Duration.zero);
  }

  void _schedule(Duration delay) {
    _timer?.cancel();
    debugNextDelay = delay;
    _timer = Timer(delay, () {
      _timer = null;
      if (_loop) unawaited(tick());
    });
  }

  /// Any chapter queued right now. 'running' is never persisted between
  /// ticks (the worker sets it and finishes inside one tick), so only
  /// 'queued' keeps the worker awake.
  Future<bool> _hasWork() async {
    try {
      return (await downloadsDao.byState('queued')).isNotEmpty;
    } catch (_) {
      return true; // DB hiccup → stay awake rather than miss work
    }
  }

  /// Download size estimate for the sheet (doc 13: unfetched chapters ×
  /// 8 MB default, fetched ones × their real size). Novels are text —
  /// the 8 MB page default would over-refuse the quota by ~100×.
  Future<int> estimateBytes(List<int> chapterIds) async {
    if (chapterIds.isEmpty) return 0;
    final rows = await seriesDao.db.rawQuery('''
      SELECT s.type AS type,
             (SELECT COALESCE(SUM(bytes), 0) FROM chapter_pages
              WHERE chapter_id = c.id) AS known
      FROM chapters c JOIN series s ON s.id = c.series_id
      WHERE c.id IN (${chapterIds.join(',')})
    ''');
    var total = 0;
    for (final r in rows) {
      final known = (r['known'] as num).toInt();
      if (known > 0) {
        total += known;
      } else if (r['type'] == 'novel') {
        total += _estimateBytesPerNovel;
      } else {
        total += _estimateBytesPerChapter;
      }
    }
    return total;
  }

  Future<void> pause(int chapterId) async {
    await downloadsDao.updateState(chapterId, 'paused');
    _failures.remove(chapterId);
    _notBefore.remove(chapterId);
    await refreshSnapshot();
  }

  Future<void> resume(int chapterId) async {
    // Retrying an ERROR row is a user decision → fresh attempt budget.
    // Resuming a queued/paused row mid-retry keeps the failure count (the
    // backoff skip must not reset the strikes).
    final errors = await downloadsDao.byState('error');
    if (errors.any((r) => r['chapter_id'] as int == chapterId)) {
      _failures.remove(chapterId);
    }
    _notBefore.remove(chapterId);
    await downloadsDao.updateState(chapterId, 'queued');
    wake(); // the worker sleeps while the queue is empty
    await refreshSnapshot();
  }

  Future<void> pauseAll() async {
    for (final state in const ['queued', 'running']) {
      for (final row in await downloadsDao.byState(state)) {
        await downloadsDao.updateState(row['chapter_id'] as int, 'paused');
      }
    }
    await refreshSnapshot();
  }

  /// Resume every PAUSED row (the Offline tab's pause-all button flips
  /// into this when nothing is active any more, user request 2026-12-24).
  Future<void> resumeAll() async {
    final paused = await downloadsDao.byState('paused');
    if (paused.isEmpty) return;
    for (final row in paused) {
      final id = row['chapter_id'] as int;
      _notBefore.remove(id);
      await downloadsDao.updateState(id, 'queued');
    }
    wake();
    await refreshSnapshot();
  }

  Future<void> delete(int chapterId) async {
    _failures.remove(chapterId);
    _notBefore.remove(chapterId);
    await downloadsDao.delete(chapterId);
    await janitor.recomputePins();
    await refreshSnapshot();
  }

  /// One worker step. Serialized: a slow batch never overlaps the next
  /// tick. Up to `downloads_parallel` (1–10, default 3) queued chapters
  /// run together — each chapter's own pages still fetch one after
  /// another, and reading parks the page loop (ForegroundGuard).
  Future<void> tick() async {
    if (_ticking) return;
    _ticking = true;
    debugTicks++;
    try {
      final settings = AppSettings(await settingsDao.getAll());
      final wifiOnly = settings.getBool('downloads_wifi_only', true);
      final parallel = settings
          .getInt('downloads_parallel', defaultParallel)
          .clamp(1, maxParallelLimit);
      final check = isUnmetered; // promote once; await drops field promotion
      if (wifiOnly && check != null && !await check()) {
        if (!_wifiPausedAnnounced) {
          _wifiPausedAnnounced = true;
          await refreshSnapshot(wifiPaused: true);
        }
        return;
      }
      final hadWifiChip = _wifiPausedAnnounced;
      _wifiPausedAnnounced = false;

      var ran = false;
      final now = DateTime.now().millisecondsSinceEpoch;
      final batch = <int>[];
      for (final row in await downloadsDao.byState('queued')) {
        final id = row['chapter_id'] as int;
        if ((_notBefore[id] ?? 0) > now) continue;
        batch.add(id);
        if (batch.length >= parallel) break;
      }
      if (batch.isNotEmpty) {
        ran = true;
        // Mark the whole batch running BEFORE any fetch starts so the
        // queue UI shows every active chapter (and its pause button).
        for (final id in batch) {
          await downloadsDao.updateState(id, 'running');
        }
        await refreshSnapshot();
        await Future.wait([for (final id in batch) _runChapter(id)]);
      }
      // An idle worker doesn't re-emit snapshots every second — refresh
      // only when a chapter ran, or once to clear the Wi-Fi-paused chip.
      if (ran || hadWifiChip) await refreshSnapshot();
    } finally {
      _ticking = false;
      if (_loop) {
        // Sleep while the queue is empty (2026-12-04 report: the worker
        // used to hammer two DB queries + a connectivity check every
        // second forever). A `wake()` — enqueue/resume — cuts the wait.
        final awake = await _hasWork();
        _schedule(awake ? activeInterval : idleInterval);
      }
    }
  }

  /// Queue one chapter and wake the worker (the detail screen's bulk
  /// download path) — without this the worker would only find the row on
  /// its next slow probe.
  Future<void> enqueue(
    int chapterId, {
    required int priority,
    required int createdAt,
  }) async {
    await downloadsDao.enqueue(
      chapterId,
      priority: priority,
      createdAt: createdAt,
    );
    wake();
  }

  Future<void> _runChapter(int chapterId) async {
    final chapter = await chaptersDao.byId(chapterId);
    if (chapter == null) {
      await downloadsDao.delete(chapterId); // ghost queue row
      return;
    }
    // The batch was marked running by [tick] before the fetches started.
    try {
      final series = await seriesDao.byId(chapter.seriesId);
      if (series?.type == 'novel') {
        // Novels: download = fetch + store chapter_text (doc 13 §A) —
        // instant, no page loop. loadNovelText persists on success.
        final text = await readerRepo.loadNovelText(chapter);
        if (text.isEmpty) throw const DownloadException('empty novel text');
      } else {
        final source = readerRepo.sourceById(chapter.sourceId);
        if (source == null) {
          throw DownloadException('source missing: ${chapter.sourceId}');
        }
        // Page list is DB-first (same rule as the reader) — except for
        // signed-URL sources (nekopost, 2026-11-01), where a cached list
        // is re-validated so the queue never rides expiring links. A
        // chapter that was NEVER opened has no chapter_pages rows yet —
        // persist them BEFORE fetching: setPageHash targets those rows,
        // so without this every hash write is a silent no-op, the blobs
        // land unlinked, and the "done" download demotes at the next
        // integrity pass.
        final pages = await readerRepo.pageRowsForDownload(chapter, source);
        for (final page in pages) {
          // Deleted from the queue mid-run (the row's delete button) →
          // stop fetching this chapter's remaining pages.
          if (!await downloadsDao.hasRow(chapterId)) return;
          // Reading comes first (ForegroundGuard): between pages, park
          // until no reader is open.
          await guard?.waitForBackground();
          await readerRepo.fetchPageForDownload(
            chapterId,
            ReaderPageRef(idx: page.idx, url: page.url),
            source.imageReferer ?? '',
          );
          // Live "12/23 หน้า" progress, coalesced to one rebuild per
          // second of real time — per page it re-scanned the whole queue.
          await _refreshSnapshotThrottled();
        }
      }
      await downloadsDao.updateState(chapterId, 'done');
      _failures.remove(chapterId);
      _notBefore.remove(chapterId);
      await janitor.recomputePins();
    } catch (e) {
      final fails = (_failures[chapterId] ?? 0) + 1;
      _failures[chapterId] = fails;
      if (fails >= _maxRetries) {
        await downloadsDao.updateState(chapterId, 'error',
            error: e.toString());
      } else {
        // Back to the queue; the backoff gate keeps the next attempt from
        // stampeding a just-failed host.
        await downloadsDao
            .updateState(chapterId, 'queued', error: e.toString());
        _notBefore[chapterId] = DateTime.now().millisecondsSinceEpoch +
            Duration(seconds: pow(2, fails).toInt()).inMilliseconds;
      }
    }
  }

  QueueSnapshot? _lastSnapshot;

  /// Page-loop rebuild: at most one per [snapshotCooldown] of real time,
  /// otherwise it returns at once (no timer, nothing pending). [tick] still
  /// rebuilds unconditionally after a chapter finishes, so the final state
  /// is never stale.
  Future<void> _refreshSnapshotThrottled() async {
    final now = _clock.elapsedMilliseconds;
    if (now - _lastSnapshotBuildAtMs < snapshotCooldown.inMilliseconds) {
      return;
    }
    await refreshSnapshot();
  }

  /// Rows compare by identity-relevant fields only — the Offline tab
  /// re-runs its ready-offline query on every distinct snapshot.
  static bool _sameSnapshot(QueueSnapshot a, QueueSnapshot b) {
    if (a.wifiPaused != b.wifiPaused || a.pinnedBytes != b.pinnedBytes) {
      return false;
    }
    if (a.rows.length != b.rows.length) return false;
    for (var i = 0; i < a.rows.length; i++) {
      final x = a.rows[i];
      final y = b.rows[i];
      if (x.chapterId != y.chapterId ||
          x.state != y.state ||
          x.pagesDone != y.pagesDone ||
          x.pagesTotal != y.pagesTotal ||
          x.error != y.error) {
        return false;
      }
    }
    return true;
  }

  /// Rebuild the snapshot: queue rows (one joined query, 2026-12-06) +
  /// pinned size. Identical snapshots are suppressed (idle no-op).
  Future<void> refreshSnapshot({bool wifiPaused = false}) async {
    debugSnapshotBuilds++;
    _lastSnapshotBuildAtMs = _clock.elapsedMilliseconds;
    final rows = [
      for (final r in await downloadsDao.queueRowsWithDetails()) _queueRow(r),
    ];
    final snap = QueueSnapshot(
      rows: rows,
      wifiPaused: wifiPaused,
      pinnedBytes: await readerRepo.blobs.totalBytes(pinned: true),
    );
    final last = _lastSnapshot;
    if (last != null && _sameSnapshot(last, snap)) return;
    _lastSnapshot = snap;
    _snapshots.add(snap);
  }

  /// One joined DAO row → [QueueRow]. A missing series (LEFT JOIN) keeps
  /// the old `seriesDao.byId` fallbacks: '?' title, no cover, not a novel.
  static QueueRow _queueRow(Map<String, Object?> r) => QueueRow(
        chapterId: r['chapter_id'] as int,
        seriesId: r['series_id'] as int,
        seriesTitle: (r['series_title'] as String?) ?? '?',
        coverHash: r['cover_hash'] as String?,
        number: (r['number'] as num).toDouble(),
        sourceId: r['source_id'] as String,
        state: r['state'] as String,
        error: r['error'] as String?,
        pagesDone: (r['pages_done'] as num).toInt(),
        pagesTotal: (r['pages_total'] as num).toInt(),
        isNovel: r['series_type'] == 'novel',
      );
}

/// One ready-offline group (doc 13 §A section 1).
class OfflineSeries {
  const OfflineSeries({
    required this.seriesId,
    required this.title,
    this.originalTitle,
    this.coverHash,
    required this.chapterCount,
    required this.bytes,
    required this.chapterIds,
  });

  final int seriesId;
  final String title;
  final String? originalTitle;
  final String? coverHash;
  final int chapterCount;
  final int bytes;
  final List<int> chapterIds;
}

class DownloadException implements Exception {
  const DownloadException(this.message);
  final String message;
  @override
  String toString() => message;
}
