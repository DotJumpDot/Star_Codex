import '../../core/foreground_guard.dart';
import '../dao/chapters_dao.dart';
import '../dao/library_dao.dart';
import '../dao/series_dao.dart';
import '../dao/settings_dao.dart';
import '../sources/source_api.dart';

/// One Updates-feed group (doc 13 §B): a library series + its unseen new
/// chapters across all its sources.
class UpdateGroup {
  const UpdateGroup({
    required this.seriesId,
    required this.title,
    this.originalTitle,
    this.coverHash,
    required this.items,
  });

  final int seriesId;
  final String title;
  final String? originalTitle;
  final String? coverHash;

  /// Newest first.
  final List<UpdateItem> items;
}

class UpdateItem {
  const UpdateItem({
    required this.chapterId,
    required this.number,
    required this.sourceId,
    this.sourceName,
    required this.uploadedAt,
  });

  final int chapterId;
  final double number;
  final String sourceId;
  final String? sourceName;
  final int uploadedAt;
}

/// Chapter-updates checker (doc 13 §B) — "did any of my series get new
/// chapters?" Cheap + polite: per library series × source link, fetch the
/// series page ONLY when that link is older than 6 h, upsert the diff,
/// stamp fetched_at. The series page (not latest()) is the truth — merged
/// series may not appear in a source's latest 500.
class UpdatesRepo {
  UpdatesRepo({
    required this.sources,
    required this.seriesDao,
    required this.chaptersDao,
    required this.libraryDao,
    required this.settingsDao,
    this.guard,
  });

  final List<Source> sources;
  final SeriesDao seriesDao;
  final ChaptersDao chaptersDao;
  final LibraryDao libraryDao;
  final SettingsDao settingsDao;

  /// The sweep waits between links while a reader is on screen
  /// (ForegroundGuard, 2026-12-06): each link is a full page fetch + a
  /// UI-isolate parse, and a library of 40–150 links took 1–5 minutes —
  /// the window the user reported as laggy reading. Null in unit tests.
  final ForegroundGuard? guard;

  static const refreshAfter = Duration(hours: 6);
  static const _lastRunKey = 'updates_last_run';
  static const _lastSeenKey = 'updates_last_seen';

  Source? sourceById(String id) {
    for (final s in sources) {
      if (s.id == id) return s;
    }
    return null;
  }

  /// Run the checker over the whole library. [force] ignores both the
  /// 6 h run-gate and the per-link freshness gate (pull-to-refresh).
  /// Returns the number of NEW chapter rows inserted.
  Future<int> checkAll({bool force = false}) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    final settings = await settingsDao.getAll();
    final lastRun = int.tryParse(settings[_lastRunKey] ?? '') ?? 0;
    if (!force && now - lastRun < refreshAfter.inMilliseconds) {
      return 0;
    }

    var added = 0;
    for (final entry in await libraryDao.all()) {
      added += await _checkSeries(entry.seriesId, force: force);
    }
    await settingsDao.upsert(_lastRunKey, '$now');
    return added;
  }

  Future<int> _checkSeries(int seriesId, {required bool force}) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    var added = 0;
    for (final link in await seriesDao.sourcesOf(seriesId)) {
      final source = sourceById(link.sourceId);
      if (source == null) continue;
      if (!force && now - link.fetchedAt < refreshAfter.inMilliseconds) {
        continue;
      }
      await guard?.waitForBackground();
      try {
        final detail = await source.detail(link.sourceUrl);
        // This source's stored numbers + dates only — the check used to
        // build every Chapter object of the series (all sources).
        final known = await chaptersDao.sourceStamps(seriesId, link.sourceId);
        final fresh = [
          for (final c in detail.chapters)
            if (!_hasNumber(known, c.number)) c,
        ];
        final stamps = fresh.isEmpty
            ? const <double, int>{}
            : await chaptersDao.upsertAll([
                for (final c in fresh)
                  Chapter(
                    seriesId: seriesId,
                    sourceId: link.sourceId,
                    number: c.number,
                    title: c.title,
                    url: c.url,
                    uploadedAt: c.uploadedAt,
                    fetchedAt: now,
                  ),
              ]);
        added += fresh.length;
        final last = detail.chapters.isEmpty ? null : detail.chapters.last;
        // The STORED date of the newest chapter (tightenStamp): a
        // relative "today" re-anchored at this check must not move the
        // link forward — the library's "updated" time and the browse
        // card's date both read it.
        final lastUpdated = last == null
            ? link.lastUpdatedAt
            : stamps[last.number] ??
                  tightenStamp(
                    storedMs: _storedDate(known, last.number),
                    incomingMs: last.uploadedAt,
                  );
        await seriesDao.upsertSource(SeriesSource(
          seriesId: seriesId,
          sourceId: link.sourceId,
          sourceUrl: link.sourceUrl,
          sourceTitle: detail.title.isNotEmpty ? detail.title : link.sourceTitle,
          altTitles: link.altTitles,
          coverUrl: detail.coverUrl ?? link.coverUrl,
          lastChapterNumber: last?.number ?? link.lastChapterNumber,
          lastUpdatedAt: lastUpdated,
          fetchedAt: now,
        ));
      } catch (_) {
        // Unreachable source: skip it — never block the rest of the
        // library (same policy as the detail stale-refresh).
      }
    }
    return added;
  }

  /// Exact hit first; a stored number inside the epsilon (float drift)
  /// is the same chapter.
  static bool _hasNumber(Map<double, int?> known, double number) =>
      known.containsKey(number) ||
      known.keys.any((n) => (n - number).abs() < 1e-6);

  static int? _storedDate(Map<double, int?> known, double number) {
    final exact = known[number];
    if (exact != null || known.containsKey(number)) return exact;
    for (final e in known.entries) {
      if ((e.key - number).abs() < 1e-6) return e.value;
    }
    return null;
  }

  /// The bell feed (doc 13 §B): unseen chapters (uploaded_at after
  /// `updates_last_seen`) of library series, grouped newest first. A
  /// never-opened feed (last_seen = 0) shows nothing — a fresh install
  /// must not light up with every chapter the sites ever published.
  Future<List<UpdateGroup>> feed() async {
    final settings = await settingsDao.getAll();
    final lastSeen = int.tryParse(settings[_lastSeenKey] ?? '') ?? 0;
    if (lastSeen == 0) return const [];
    final entries = await libraryDao.all();
    final inLibrary = entries.map((e) => e.seriesId).toSet();
    if (inLibrary.isEmpty) return const [];

    final groups = <int, UpdateGroup>{};
    for (final sid in inLibrary) {
      final series = await seriesDao.byId(sid);
      if (series == null) continue;
      final items = <UpdateItem>[];
      for (final c in await chaptersDao.listForSeries(sid)) {
        if ((c.uploadedAt ?? 0) <= lastSeen) continue;
        items.add(UpdateItem(
          chapterId: c.id!,
          number: c.number,
          sourceId: c.sourceId,
          sourceName: sourceById(c.sourceId)?.name,
          uploadedAt: c.uploadedAt!,
        ));
      }
      if (items.isEmpty) continue;
      items.sort((a, b) => b.uploadedAt.compareTo(a.uploadedAt));
      groups[sid] = UpdateGroup(
        seriesId: sid,
        title: series.title,
        originalTitle: series.originalTitle,
        coverHash: series.coverHash,
        items: items,
      );
    }
    final list = groups.values.toList()
      ..sort((a, b) => b.items.first.uploadedAt
          .compareTo(a.items.first.uploadedAt));
    return list;
  }

  /// Opening the sheet consumes the feed (mark-seen, doc 13 §B).
  Future<void> markSeen() async {
    await settingsDao.upsert(_lastSeenKey,
        '${DateTime.now().millisecondsSinceEpoch}');
  }

  /// Bell badge: unseen chapters across the library.
  Future<int> unseenCount() async {
    var n = 0;
    for (final g in await feed()) {
      n += g.items.length;
    }
    return n;
  }
}
