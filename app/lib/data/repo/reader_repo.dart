import 'dart:async';
import 'dart:collection';

import 'package:flutter/foundation.dart' show debugPrint, kDebugMode;

import '../dao/chapters_dao.dart';
import '../dao/series_dao.dart';
import '../sources/source_api.dart';
import '../storage/blob_store.dart';
import '../storage/image_pipeline.dart';

/// One slot of the chapter's page list (doc 10 §Widget tree). [hash] non-
/// null means a fetch happened before — but the blob may have been evicted,
/// so `cached` is only a hint; disk truth is checked in the repo.
class ReaderPageRef {
  const ReaderPageRef({
    required this.idx,
    required this.url,
    this.hash,
    this.width,
    this.height,
  });

  final int idx;
  final String url;
  final String? hash;
  final int? width;
  final int? height;

  bool get hasDims => width != null && height != null && width! > 0;
}

/// A resolved page: relative path under the library root (+ dims sniffed
/// from the original bytes, doc 03). [hash] is the content hash — callers
/// use it to persist fallback results back onto the requested chapter.
/// [bands] is non-null when the page is an oversized strip sliced into
/// GPU-safe pieces (see ImagePipeline.bandsFor) — render those instead
/// of the parent file, which exceeds the max texture size.
class PageFile {
  const PageFile({
    required this.path,
    this.hash,
    this.width,
    this.height,
    this.bands,
  });

  final String path;
  final String? hash;
  final int? width;
  final int? height;
  final List<PageBand>? bands;
}

/// The chapter the reader is currently serving — which may be a FALLBACK
/// sibling when the tapped source failed (07 §5).
class LoadedChapter {
  const LoadedChapter({
    required this.chapter,
    required this.pages,
    required this.referer,
  });

  final Chapter chapter;
  final List<ReaderPageRef> pages;
  final String referer;
}

/// Max-N concurrent task pool (doc 10 §Prefetch: "serial worker queue,
/// max 2 active image fetches"). Pure microtask logic — no timers, safe
/// under FakeAsync.
///
/// Waiters carry a PRIORITY: a freed worker serves the highest-priority
/// waiter first (first-queued wins ties), and [reprioritize] /
/// [demoteWhere] reorder tasks that are already queued. Without this the
/// pool is a strict FIFO — a fast scroll that flashes past 39 pages
/// queues 39 fetches ahead of the one page the reader actually lands on
/// (user report 2026-11-30: "jump from page 1 to page 40 takes very long
/// … like it loads page 1-39 first").
class TaskQueue {
  TaskQueue({required this.maxActive});

  final int maxActive;
  final Queue<_Wait> _waiters = Queue();

  /// Queued waiters by id (last one wins — a duplicate id only skews
  /// reprioritize, never scheduling).
  final Map<String, _Wait> _byId = {};
  int _active = 0;

  Future<T> run<T>(Future<T> Function() task,
      {String? id, int priority = 0}) async {
    if (_active >= maxActive) {
      final w = _Wait(id, priority);
      _waiters.addLast(w);
      if (id != null) _byId[id] = w;
      await w.completer.future;
    }
    _active++;
    try {
      return await task();
    } finally {
      _active--;
      _releaseNext();
    }
  }

  /// Raise a queued task's priority. False when it is already running,
  /// finished, or unknown — the caller decides what to do instead (the
  /// reader arms a sticky flag, see [ReaderRepo.prioritizeVisible]).
  bool reprioritize(String id, int priority) {
    final w = _byId[id];
    if (w == null) return false;
    w.priority = priority;
    return true;
  }

  /// Lower every queued waiter whose id passes [test] down to
  /// [priority]. Returns how many moved.
  int demoteWhere(bool Function(String id) test, int priority) {
    var moved = 0;
    for (final w in _waiters) {
      final id = w.id;
      if (id != null && test(id) && w.priority > priority) {
        w.priority = priority;
        moved++;
      }
    }
    return moved;
  }

  void _releaseNext() {
    if (_waiters.isEmpty) return;
    // Highest priority wins; strict > keeps the Queue's insertion order
    // for ties, so equal-priority waiters stay FIFO.
    var best = _waiters.first;
    for (final w in _waiters) {
      if (w.priority > best.priority) best = w;
    }
    _waiters.remove(best);
    if (best.id != null) _byId.remove(best.id);
    best.completer.complete();
  }
}

class _Wait {
  _Wait(this.id, this.priority);

  final String? id;
  int priority;
  final completer = Completer<void>();
}

/// Reader-side orchestration (doc 10 + 07 §5): chapter page lists (with
/// whole-chapter source fallback), single-page fetch through the shared
/// pipeline, and adjacent-chapter resolution for auto-next.
class ReaderRepo {
  ReaderRepo({
    required this.sources,
    required this.seriesDao,
    required this.chaptersDao,
    required this.blobs,
    required this.pipeline,
  });

  final List<Source> sources;
  final SeriesDao seriesDao;
  final ChaptersDao chaptersDao;
  final BlobStore blobs;
  final ImagePipeline pipeline;

  /// Image fetches go through the shared 2-slot pool (doc 10 §Prefetch).
  final TaskQueue queue = TaskQueue(maxActive: 2);

  /// Queue priorities: the page ON SCREEN outranks everything queued;
  /// ordinary reading pages outrank the downloads worker, which shares
  /// this pool — a background chapter download must never make the
  /// visible page wait behind it.
  static const _prioVisible = 1 << 20;
  static const _prioReading = 1;

  /// Promotions that arrived before the page's fetch was queued (its
  /// disk-cache check inside [resolvePage] was still running) — consumed
  /// at enqueue in [fetchPage]. Bounded by pages visited; a stale entry
  /// only makes a later refetch of that page fast.
  final _urgentBeforeQueue = <String>{};

  static String _pageId(int chapterId, int idx) => 'page:$chapterId:$idx';

  Source? sourceById(String id) {
    for (final s in sources) {
      if (s.id == id) return s;
    }
    return null;
  }

  /// Chapter open (doc 10 §Prefetch): serve the DB page list; missing →
  /// fetch from the chapter's own source; that failing → whole-chapter
  /// fallback across the sibling sources that carry the same number (07
  /// §5). Throws when every candidate fails.
  Future<LoadedChapter> loadChapter(Chapter chapter) async {
    if (kDebugMode) debugPrint('LOADCH enter ch=${chapter.id}');
    final candidates = [chapter, ...await siblings(chapter)];
    Object? lastError;
    for (final candidate in candidates) {
      final source = sourceById(candidate.sourceId);
      try {
        final pages = await _pageList(candidate, source);
        if (kDebugMode) {
          debugPrint('LOADCH ok src=${candidate.sourceId} '
              'n=${pages.length}');
        }
        return LoadedChapter(
          chapter: candidate,
          pages: pages,
          referer: source?.imageReferer ?? '',
        );
      } catch (e) {
        if (kDebugMode) {
          debugPrint('LOADCH candidate FAIL src=${candidate.sourceId}: $e');
        }
        lastError = e;
      }
    }
    if (kDebugMode) debugPrint('LOADCH all failed err=$lastError');
    throw SourceException(chapter.sourceId, SourceErrorKind.notFound,
        detail: 'all sources failed for chapter '
            '${chapter.number} ($lastError)');
  }

  Future<List<ReaderPageRef>> _pageList(
    Chapter chapter, Source? source) async {
    var rows = await chaptersDao.pages(chapter.id!);
    if (rows.isNotEmpty && source != null && source.pageUrlsExpire) {
      // Signed-URL sources (nekopost CDN, 2026-11-01): a cached list is
      // dead the moment its `?verify=` tokens lapse — and rows cached
      // before the rollout hold UNSIGNED links that 403 forever (user
      // report: chapters that "keep loading, never done" on titles
      // opened pre-change, while fresh titles worked). Re-fetch the list
      // on every open; disk-cached pages still serve instantly via the
      // by-path hash carry-over in [_fetchPages].
      try {
        rows = await _fetchPages(chapter, source, previous: rows);
      } on Exception {
        // Offline / source down: stale rows still serve disk-cached
        // pages; the per-page fetch path surfaces the failure.
      }
    }
    if (rows.isEmpty) {
      if (source == null) {
        throw SourceException(chapter.sourceId, SourceErrorKind.notFound,
            detail: 'unknown source, no cached pages');
      }
      rows = await _fetchPages(chapter, source);
    }
    return [
      for (final r in rows)
        ReaderPageRef(
          idx: r.idx,
          url: r.url,
          hash: r.contentHash,
          width: r.width,
          height: r.height,
        ),
    ];
  }

  /// Fetch the page list from [source] and persist it. When [previous]
  /// rows exist, hash/dims/bytes carry over by URL PATH (the signature
  /// lives in the query string, so the same image keeps the same path)
  /// — already-downloaded pages stay disk cache hits.
  Future<List<ChapterPage>> _fetchPages(
    Chapter chapter,
    Source source, {
    List<ChapterPage>? previous,
  }) async {
    final fetched = await source.pages(chapter.url);
    if (fetched.imageUrls.isEmpty) {
      throw SourceException(source.id, SourceErrorKind.parse,
          detail: 'empty page list');
    }
    final byPath = <String, ChapterPage>{
      for (final r in previous ?? const <ChapterPage>[])
        if (r.contentHash != null) _urlPath(r.url): r,
    };
    final rows = <ChapterPage>[];
    for (var i = 0; i < fetched.imageUrls.length; i++) {
      final url = fetched.imageUrls[i];
      final old = byPath[_urlPath(url)];
      rows.add(ChapterPage(
        chapterId: chapter.id!,
        idx: i,
        url: url,
        contentHash: old?.contentHash,
        width: old?.width,
        height: old?.height,
        bytes: old?.bytes,
      ));
    }
    await chaptersDao.replacePages(chapter.id!, rows);
    await chaptersDao.setPageCount(chapter.id!, rows.length);
    return rows;
  }

  static String _urlPath(String url) {
    final q = url.indexOf('?');
    return q >= 0 ? url.substring(0, q) : url;
  }

  /// Chapter page rows for the download queue: same revalidation as
  /// [_pageList] — signed-URL sources get a FRESH list, because a
  /// multi-hour queue must never ride links that lapse in minutes.
  Future<List<ChapterPage>> pageRowsForDownload(
    Chapter chapter, Source source) async {
    final rows = await chaptersDao.pages(chapter.id!);
    if (rows.isNotEmpty && source.pageUrlsExpire) {
      try {
        return await _fetchPages(chapter, source, previous: rows);
      } on Exception {
        return rows; // stale rows still describe the chapter's pages
      }
    }
    if (rows.isEmpty) {
      return await _fetchPages(chapter, source);
    }
    return rows;
  }

  /// Other sources' copies of the same chapter number (epsilon match, tab
  /// order) — the per-page AND whole-chapter fallback chain (07 §5).
  Future<List<Chapter>> siblings(Chapter chapter) =>
      chaptersDao.siblings(chapter.seriesId, chapter.number,
          excludeSourceId: chapter.sourceId);

  /// Disk truth for a fetched-before page: hash row + file both present →
  /// local path, no network (R2). Null → the slot must fetch.
  Future<PageFile?> cachedFile(ReaderPageRef ref) async {
    final hash = ref.hash;
    if (hash == null) return null;
    final row = await blobs.blobRow(hash);
    if (row == null) return null;
    // The row already holds the path — re-reading it via blobs.exists()
    // was a second query per cached page (2026-12-06).
    if (!await blobs.fileExists(row.path)) return null;
    return PageFile(
        path: row.path, hash: hash, width: ref.width, height: ref.height);
  }

  /// Resolve one page: fetch through the pipeline inside the shared queue,
  /// persist hash + dims (R2). Throws on failure — the screen handles
  /// per-page fallback.
  Future<PageFile> fetchPage(
      int chapterId, ReaderPageRef ref, String referer) {
    final id = _pageId(chapterId, ref.idx);
    // A promotion that arrived while this page's disk check was still
    // running rides along here; every reading fetch otherwise outranks
    // the downloads worker's (priority 0) page fetches.
    final urgent = _urgentBeforeQueue.remove(id);
    return queue.run(() async {
      final result =
          await pipeline.fetchAndStore(ref.url, referer: referer);
      // One UPDATE carries hash + bytes + dims: the old three writes were
      // four commits per first-time page (2026-12-06).
      await chaptersDao.setPageStored(chapterId, ref.idx,
          hash: result.hash,
          bytes: result.storedBytes,
          width: result.width,
          height: result.height);
      return PageFile(
          path: result.path,
          hash: result.hash,
          width: result.width,
          height: result.height);
    }, id: id, priority: urgent ? _prioVisible : _prioReading);
  }

  /// Resolve one page for the DOWNLOADS worker (2026-12-24): same pipeline
  /// fetch + DB write as [fetchPage], but NOT through the reader's 2-slot
  /// [queue] — the queue capped a parallel download batch at two pages on
  /// the wire whatever the `downloads_parallel` setting said. The
  /// pipeline's per-host image gate (4 concurrent / 200 ms) still paces
  /// every host, and DownloadsRepo parks this loop while a reader is open
  /// (ForegroundGuard), so reading keeps the gate to itself.
  Future<PageFile> fetchPageForDownload(
      int chapterId, ReaderPageRef ref, String referer) async {
    final result = await pipeline.fetchAndStore(ref.url, referer: referer);
    await chaptersDao.setPageStored(chapterId, ref.idx,
        hash: result.hash,
        bytes: result.storedBytes,
        width: result.width,
        height: result.height);
    return PageFile(
        path: result.path,
        hash: result.hash,
        width: result.width,
        height: result.height);
  }

  /// The reader calls this whenever the page it is SHOWING changes: that
  /// page's pending fetch jumps to the front of the shared queue, and the
  /// chapter's other queued pages drop back to ordinary reading
  /// priority — only the page on screen holds the visible slot. A fast
  /// scroll flashes past many pages, each of which queues a fetch; the
  /// page it lands on must not wait behind them (user report 2026-11-30:
  /// "jump from page 1 to page 40 takes very long, like it loads page
  /// 1-39 first"). Disk-cached pages never queue, so this only reorders
  /// NETWORK fetches; an idempotent no-op when the page is resolved.
  void prioritizeVisible(LoadedChapter loaded, int idx) {
    if (idx < 0 || idx >= loaded.pages.length) return;
    final prefix = 'page:${loaded.chapter.id}:';
    queue.demoteWhere((id) => id.startsWith(prefix), _prioReading);
    final id = '$prefix$idx';
    if (!queue.reprioritize(id, _prioVisible)) {
      // Not queued: it resolved from disk / is already running, or its
      // resolve is still inside the disk-cache check. Arm the sticky
      // flag for the last case (harmless for the others).
      _urgentBeforeQueue.add(id);
    }
  }

  /// Next/previous chapter for auto-next and the chrome buttons: the
  /// nearest number beyond the current one that ANY source carries;
  /// prefer the SAME source's copy, else the first in tab order.
  Future<Chapter?> adjacentChapter(Chapter current, {required bool forward}) {
    return chaptersDao.adjacent(current, forward: forward);
  }

  /// Novel chapter body (doc 06/11): `chapter_text` first; missing →
  /// fetch via the source, persist, return. Novels live on nekopost only,
  /// so there is no cross-source fallback here.
  Future<String> loadNovelText(Chapter chapter) async {
    final existing = await chaptersDao.text(chapter.id!);
    if (existing != null) return existing;
    final source = sourceById(chapter.sourceId);
    if (source == null) {
      throw SourceException(chapter.sourceId, SourceErrorKind.notFound,
          detail: 'unknown source');
    }
    final text = await source.novelText(chapter.url);
    if (text == null || text.isEmpty) {
      throw SourceException(chapter.sourceId, SourceErrorKind.parse,
          detail: 'empty novel text');
    }
    await chaptersDao.saveText(chapter.id!, text);
    return text;
  }

  /// Shared page resolver for every reader mode: disk-first → own source
  /// fetch → per-page fallback across sibling sources (07 §5).
  ///
  /// Fallback details that matter for repeat reads:
  /// - a sibling whose copy is already on disk serves WITHOUT a download;
  /// - the resolved hash is written back onto the REQUESTED chapter's page
  ///   row, so the next open is a plain cache hit on the original ref.
  /// [onFallback] fires with the serving source id for the UI badge.
  Future<PageFile> resolvePage(
    LoadedChapter loaded,
    int idx, {
    void Function(String sourceId)? onFallback,
  }) async {
    final cached = await cachedFile(loaded.pages[idx]);
    if (cached != null) return await _withBands(cached);
    try {
      return await _withBands(await fetchPage(
          loaded.chapter.id!, loaded.pages[idx], loaded.referer));
    } catch (_) {
      for (final sib in await siblings(loaded.chapter)) {
        try {
          final sibLoaded = await loadChapter(sib);
          if (idx >= sibLoaded.pages.length) continue;
          final sibRef = sibLoaded.pages[idx];
          PageFile pf;
          final sibCached = await cachedFile(sibRef);
          if (sibCached != null) {
            pf = sibCached;
          } else {
            pf = await fetchPage(sibLoaded.chapter.id!, sibRef,
                sibLoaded.referer);
          }
          if (pf.hash != null) {
            await chaptersDao.setPageHash(
                loaded.chapter.id!, idx, pf.hash!);
          }
          onFallback?.call(sibLoaded.chapter.sourceId);
          return await _withBands(pf);
        } catch (_) {
          continue;
        }
      }
      rethrow;
    }
  }

  /// Oversized strips (taller than the GPU texture limit) render as a
  /// BLACK VOID — attach the persisted GPU-safe band slices instead
  /// (2026-10-21). Best-effort: on any failure the page renders whole.
  Future<PageFile> _withBands(PageFile pf) async {
    if (pf.hash == null ||
        (pf.height ?? 0) <= ImagePipeline.gpuBandThreshold) {
      return pf;
    }
    try {
      final bands = await pipeline.bandsFor(PageResult(
        hash: pf.hash!,
        path: pf.path,
        storedBytes: 0,
        width: pf.width,
        height: pf.height,
        fromCache: true,
      ));
      if (bands.isEmpty) return pf;
      return PageFile(
        path: pf.path,
        hash: pf.hash,
        width: pf.width,
        height: pf.height,
        bands: bands,
      );
    } catch (_) {
      return pf;
    }
  }
}
