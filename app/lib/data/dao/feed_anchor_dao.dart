import 'package:sqflite/sqflite.dart';

/// `feed_anchors` (db v10, 2026-10-24) — sticky time anchors for the
/// browse feed. fin-manga/dark-manga sit behind a WP-cache + Cloudflare
/// edge that serves the SAME stale copy for 10+ hours (its relative
/// labels still say "2 นาที"); every refetch re-anchored those labels at
/// fetch-now, freezing the feed on a wrong "just updated" age (user
/// report 2026-10-24, mirrored their wording: remember the first-seen
/// time, keep aging it, and only re-anchor when the site actually
/// corrects).
///
/// The rule is pure and unit-tested: when a tile's latest-chapter hint is
/// UNCHANGED since the stored anchor, the chapter hasn't changed — keep
/// the OLDER of the two stamps. A genuinely fresh page's label converges
/// to the same absolute moment (min is a no-op), while a stale copy's
/// re-anchored "2 นาที" (always suspiciously newer) is discarded. A
/// changed or first-seen hint re-anchors at the new stamp.
int stickyStamp({
  required int? storedHint,
  required int? storedStampMs,
  required int? newHint,
  required int newStampMs,
}) {
  if (storedStampMs == null ||
      storedHint == null ||
      newHint == null ||
      storedHint != newHint) {
    return newStampMs;
  }
  return newStampMs < storedStampMs ? newStampMs : storedStampMs;
}

class FeedAnchorRow {
  const FeedAnchorRow({
    required this.chapterHint,
    required this.stampMs,
    required this.updatedAtMs,
  });

  final int? chapterHint;
  final int stampMs;
  final int updatedAtMs;
}

/// One row for [FeedAnchorDao.upsertAll].
typedef FeedAnchorWrite = ({String url, int? chapterHint, int stampMs});

/// Tiny KV-ish store keyed (source_id, series_url). Rows prune on write —
/// the table only serves the visible feed window, so entries older than
/// [pruneAfterMs] are dead weight.
class FeedAnchorDao {
  FeedAnchorDao(this.db);

  final Database db;

  /// ~90 days of staleness before a row stops being worth keeping.
  static const pruneAfterMs = 90 * 24 * 3600 * 1000;

  /// SQLite caps bound parameters per statement (999 on older builds).
  static const _paramChunk = 500;

  Future<FeedAnchorRow?> get(String sourceId, String seriesUrl) async {
    final rows = await db.query(
      'feed_anchors',
      where: 'source_id = ? AND series_url = ?',
      whereArgs: [sourceId, seriesUrl],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    final r = rows.single;
    return FeedAnchorRow(
      chapterHint: r['chapter_hint'] as int?,
      stampMs: r['stamp_ms'] as int,
      updatedAtMs: r['updated_at'] as int,
    );
  }

  /// [get] for a whole listing in ONE round-trip, keyed by series URL.
  /// Missing URLs are absent.
  Future<Map<String, FeedAnchorRow>> getAll(
    String sourceId,
    Iterable<String> urls,
  ) async {
    final all = urls.toSet().toList(growable: false);
    final out = <String, FeedAnchorRow>{};
    for (var i = 0; i < all.length; i += _paramChunk) {
      final chunk = all.sublist(
        i,
        i + _paramChunk < all.length ? i + _paramChunk : all.length,
      );
      final rows = await db.query(
        'feed_anchors',
        where: 'source_id = ? AND series_url IN '
            '(${List.filled(chunk.length, '?').join(',')})',
        whereArgs: [sourceId, ...chunk],
      );
      for (final r in rows) {
        out[r['series_url'] as String] = FeedAnchorRow(
          chapterHint: r['chapter_hint'] as int?,
          stampMs: r['stamp_ms'] as int,
          updatedAtMs: r['updated_at'] as int,
        );
      }
    }
    return out;
  }

  Future<void> upsert(
    String sourceId,
    String seriesUrl, {
    required int? chapterHint,
    required int stampMs,
    required int atMs,
  }) async {
    await db.insert(
      'feed_anchors',
      {
        'source_id': sourceId,
        'series_url': seriesUrl,
        'chapter_hint': chapterHint,
        'stamp_ms': stampMs,
        'updated_at': atMs,
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
    // Piggyback the prune — one indexed DELETE per write window is cheap.
    await db.delete(
      'feed_anchors',
      where: 'updated_at < ?',
      whereArgs: [atMs - pruneAfterMs],
    );
  }

  /// Many [upsert]s in ONE transaction. The per-tile form costs three
  /// autocommit statements (insert + prune, each its own commit); a
  /// listing of 25–40 stamped tiles paid that per tile before every feed
  /// emission (2026-12-06). Same prune as [upsert], run once.
  Future<void> upsertAll(
    String sourceId,
    List<FeedAnchorWrite> rows, {
    required int atMs,
  }) async {
    if (rows.isEmpty) return;
    await db.transaction((txn) async {
      final batch = txn.batch();
      for (final w in rows) {
        batch.insert(
          'feed_anchors',
          {
            'source_id': sourceId,
            'series_url': w.url,
            'chapter_hint': w.chapterHint,
            'stamp_ms': w.stampMs,
            'updated_at': atMs,
          },
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
      }
      batch.delete(
        'feed_anchors',
        where: 'updated_at < ?',
        whereArgs: [atMs - pruneAfterMs],
      );
      await batch.commit(noResult: true);
    });
  }
}
