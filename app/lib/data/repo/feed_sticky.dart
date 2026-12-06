import '../dao/feed_anchor_dao.dart';
import '../sources/source_api.dart';

/// Sticky time anchors (`feed_anchors`, db v10) for a whole listing in two
/// DB round-trips — one read, one transaction (2026-12-06).
///
/// Sites label recent chapters RELATIVELY ("วันนี้", "2 นาที") and an
/// adapter can only anchor such a label at the fetch moment. Remembering
/// the first-seen time and aging from it is the whole point of
/// `feed_anchors`; the rule itself is [stickyStamp]. Before this helper
/// the pass ran tile by tile (three autocommit statements each) and only
/// AFTER the feed had already painted its partials — so every refresh
/// showed "under a min" first — and never for search / genre listings or
/// the grid re-check, which kept writing the re-anchored "now" into the
/// stored series date (user report 2026-12-06: bully cards reset to
/// "under a min" after every app start).
///
/// Every path that turns a listing stamp into something the user sees
/// or the DB stores goes through [stickyStamps]: feed tiles (before their
/// first paint), search, genre, and the recent-grid lookup of the stale
/// re-check (`BrowseRepo._recentStamps`). Best-effort — any DB hiccup
/// returns the raw stamps; anchors are an improvement, never a failure.

/// One stamped listing entry: its series URL (the anchor key), the
/// chapter identity the tile shows, and the adapter's raw stamp.
typedef StampEntry = ({String url, int? hint, int stamp});

/// Series URL → the stamp to use for every entry.
Future<Map<String, int>> stickyStamps(
  FeedAnchorDao? anchors,
  String sourceId,
  List<StampEntry> entries,
) async {
  final raw = {for (final e in entries) e.url: e.stamp};
  final dao = anchors;
  if (dao == null || entries.isEmpty) return raw;
  try {
    final stored = await dao.getAll(sourceId, [for (final e in entries) e.url]);
    final writes = <FeedAnchorWrite>[];
    for (final e in entries) {
      final s = stored[e.url];
      final adjusted = stickyStamp(
        storedHint: s?.chapterHint,
        storedStampMs: s?.stampMs,
        newHint: e.hint,
        newStampMs: e.stamp,
      );
      raw[e.url] = adjusted;
      writes.add((
        url: e.url,
        // A tile that lost its chapter pill this round must not wipe the
        // stored identity — stickiness survives on the old hint.
        chapterHint: e.hint ?? s?.chapterHint,
        stampMs: adjusted,
      ));
    }
    await dao.upsertAll(
      sourceId,
      writes,
      atMs: DateTime.now().millisecondsSinceEpoch,
    );
  } catch (_) {
    // anchors are an improvement, never a feed failure
  }
  return raw;
}

/// A listing with every stamped tile carrying its sticky stamp: the
/// incoming list object itself when nothing changed. Unstamped tiles are
/// returned untouched and write no anchor row — exactly as the per-tile
/// pass behaved.
Future<List<SourceSeries>> stickifyItems(
  FeedAnchorDao? anchors,
  String sourceId,
  List<SourceSeries> items,
) async {
  final dao = anchors;
  if (dao == null || items.isEmpty) return items;
  final adjusted = await stickyStamps(
    dao,
    sourceId,
    [
      for (final i in items)
        if (i.lastUpdatedMs != null)
          (url: i.url, hint: i.chapterCountHint, stamp: i.lastUpdatedMs!),
    ],
  );
  var changed = false;
  final out = <SourceSeries>[];
  for (final i in items) {
    final raw = i.lastUpdatedMs;
    final stamp = raw == null ? null : adjusted[i.url];
    if (stamp == null || stamp == raw) {
      out.add(i);
      continue;
    }
    changed = true;
    out.add(i.copyWith(lastUpdatedMs: stamp));
  }
  return changed ? out : items;
}
