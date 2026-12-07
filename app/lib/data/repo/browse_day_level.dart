import 'browse_repo.dart';
import 'feed_sticky.dart';

/// DAY-level feed tiles (2026-12-07 — found on the emulator the day the
/// "under a min" fix shipped). bully-manga's cards say only "today" /
/// "N days", so a tile's stamp is a first-sighting estimate. The series
/// page carries the chapter's exact time; this extension gets that time
/// onto the card in the SAME session, whichever way it is learned:
///
/// - [needsExactTime] / [fetchExactTime] — the background pass fetches the
///   series page ONCE per new chapter of a day-level card (class 5 in
///   `BrowseRepo.materializeIncompleteGroups`). A card is complete for
///   this once the chapter it shows has a DATED chapter row: only a real
///   series-page fetch writes chapter rows, while the feed's grid re-check
///   writes the link alone with a first-sighting date — so a link date by
///   itself proves nothing.
/// - [tightenDayLevelTile] — after any detail fetch, the card's own tile
///   stamp takes the stored date of the same chapter (the rule
///   `stickyStamps` applies at listing time, applied the moment the
///   stored date appears instead of at the next app start).
///
/// Reachable through the repo's public members only, so `browse_repo.dart`
/// — already twice the line budget — does not grow again.
extension BrowseRepoDayLevel on BrowseRepo {
  /// Whether [g]'s tile is day-level and the chapter it shows has no
  /// dated row yet. One bulk read per source per pass, shared through
  /// [dated].
  Future<bool> needsExactTime(
    SearchGroup g,
    List<SearchGroup> all,
    Map<String, Future<Map<String, Set<double>>>> dated,
  ) async {
    final m = g.primary;
    final hint = m.chapterCountHint;
    if (!m.dayLevel || m.lastUpdatedMs == null || hint == null) return false;
    final sameSource = [
      for (final x in all)
        if (x.primary.sourceId == m.sourceId && x.primary.dayLevel)
          x.primary,
    ];
    final known = await (dated[m.sourceId] ??=
        seriesDao.datedChapterNumbersForUrls(
          m.sourceId,
          [for (final x in sameSource) x.url],
          [
            for (final x in sameSource)
              if (x.chapterCountHint != null) x.chapterCountHint!,
          ],
        ));
    final numbers = known[m.url];
    if (numbers == null) return true;
    // The tile's chapter OR a newer one already dated (the cached feed
    // page can lag the series page): nothing more to learn.
    return !numbers.any((n) => n + 1e-6 >= hint);
  }

  /// The series page behind [g]: a fresh fetch when the series is known
  /// (a stored link without a dated row is exactly the case this pass
  /// exists for), the normal materialization when it is not.
  Future<int> fetchExactTime(SearchGroup g) async {
    final primary = g.primary;
    final known = await seriesDao.findSeriesIdBySourceLink(
      primary.sourceId,
      primary.url,
    );
    return known != null
        ? seriesRepo.refreshDetail(g)
        : seriesRepo.ensureSeries(g);
  }

  /// The card's day-level tiles take the stored date of the SAME chapter
  /// ([stickyStamps] — the anchor row tightens with it). Minute-level
  /// tiles are left alone. Call it after a detail fetch stored a date and
  /// before the card is re-enriched: a card's date is the FRESHEST of the
  /// stored and the tile values, so the tile must not keep the later
  /// first sighting.
  Future<void> tightenDayLevelTile(SearchGroup g) async {
    final anchors = feedAnchors;
    if (anchors == null) return;
    for (var i = 0; i < g.members.length; i++) {
      final m = g.members[i];
      final stamp = m.lastUpdatedMs;
      if (stamp == null || !m.dayLevel) continue;
      final adjusted = await stickyStamps(
        anchors,
        m.sourceId,
        [(url: m.url, hint: m.chapterCountHint, stamp: stamp, dayLevel: true)],
        storedLinks: (urls) => seriesDao.linkDatesForUrls(m.sourceId, urls),
      );
      final tighter = adjusted[m.url];
      if (tighter == null || tighter == stamp) continue;
      g.members[i] = m.copyWith(lastUpdatedMs: tighter);
    }
  }
}
