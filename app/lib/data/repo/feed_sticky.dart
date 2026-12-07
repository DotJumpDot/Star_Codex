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
/// chapter identity the tile shows, the adapter's raw stamp, and whether
/// that stamp is only day-precise ([SourceSeries.lastUpdatedIsDayLevel]).
typedef StampEntry = ({String url, int? hint, int stamp, bool dayLevel});

/// What the series links of a listing already store, keyed by URL —
/// `SeriesDao.linkDatesForUrls`.
typedef StoredLinks = Map<String, ({double? chapter, int? updatedAt})>;

/// Series URL → the stamp to use for every entry.
///
/// Two stores can tighten a tile's stamp, in this order:
/// 1. the tile's own anchor — the same chapter keeps its first sighting
///   ([stickyStamp]);
/// 2. for a DAY-level tile, the date already stored for that same chapter
///   on the series link (`tightenStamp`, one level up): the series page's
///   exact time is the truth, and a first sighting hours later must not
///   read as newer. A card's date is the FRESHEST of listing and stored
///   values, so without this the card showed "just now" for a chapter the
///   detail page already listed as "11 hours ago" (seen on the emulator,
///   2026-12-06). Minute/hour labels never take this path — a date-only
///   20:00 anchor would be a worse estimate than the label itself.
Future<Map<String, int>> stickyStamps(
  FeedAnchorDao? anchors,
  String sourceId,
  List<StampEntry> entries, {
  Future<StoredLinks> Function(List<String> urls)? storedLinks,
}) async {
  final raw = {for (final e in entries) e.url: e.stamp};
  final dao = anchors;
  if (dao == null || entries.isEmpty) return raw;
  final out = <String, int>{};
  try {
    final urls = [for (final e in entries) e.url];
    final stored = await dao.getAll(sourceId, urls);
    final links = storedLinks == null ? null : await storedLinks(urls);
    final writes = <FeedAnchorWrite>[];
    for (final e in entries) {
      final s = stored[e.url];
      var adjusted = stickyStamp(
        storedHint: s?.chapterHint,
        storedStampMs: s?.stampMs,
        newHint: e.hint,
        newStampMs: e.stamp,
      );
      final link = links?[e.url];
      final storedAt = link?.updatedAt;
      final storedChapter = link?.chapter;
      final hint = e.hint;
      if (e.dayLevel &&
          storedAt != null &&
          storedChapter != null &&
          hint != null &&
          // The stored date is for this chapter OR A NEWER one (the feed
          // page is a cached copy and can lag behind the series page —
          // seen on the emulator: tile 945, stored 949). Either way it is
          // the freshest KNOWN update instant; only a stored date for an
          // OLDER chapter says nothing about the tile's.
          storedChapter + 1e-6 >= hint &&
          storedAt < adjusted) {
        adjusted = storedAt;
      }
      out[e.url] = adjusted;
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
    return out;
  } catch (_) {
    // anchors are an improvement, never a feed failure
    return raw;
  }
}

/// A listing with every stamped tile carrying its sticky stamp: the
/// incoming list object itself when nothing changed. Unstamped tiles are
/// returned untouched and write no anchor row — exactly as the per-tile
/// pass behaved.
Future<List<SourceSeries>> stickifyItems(
  FeedAnchorDao? anchors,
  String sourceId,
  List<SourceSeries> items, {
  Future<StoredLinks> Function(List<String> urls)? storedLinks,
}) async {
  final dao = anchors;
  if (dao == null || items.isEmpty) return items;
  final adjusted = await stickyStamps(
    dao,
    sourceId,
    [
      for (final i in items)
        if (i.lastUpdatedMs != null)
          (
            url: i.url,
            hint: i.chapterCountHint,
            stamp: i.lastUpdatedMs!,
            dayLevel: i.lastUpdatedIsDayLevel,
          ),
    ],
    storedLinks: storedLinks,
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
