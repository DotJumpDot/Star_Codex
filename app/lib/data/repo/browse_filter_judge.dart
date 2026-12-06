import 'browse_repo.dart';

/// Filter judge pass of the browse feed (user report 2026-12-04). An
/// extension so `browse_repo.dart` — already twice the line budget —
/// does not grow again; it reaches the repo through its two public
/// detail-pass members ([BrowseRepo.applyRowToGroup],
/// [BrowseRepo.materializeAttempts]).
extension BrowseRepoFilterJudge on BrowseRepo {
  /// "show only 18+" (or a tag / status filter) showed just the cards
  /// that happened to have a stored row and never grew while scrolling:
  /// no main-feed listing carries tags, status or an adult flag, so
  /// every card without a row was rejected as unknown forever. Each card
  /// [needsDetailFor] calls for gets ONE detail fetch here — the same
  /// request as opening it — which persists its row (type, status, tags,
  /// chapters); the row is applied to the card exactly (no title-norm
  /// guessing) and [onCardDone] fires, so a card that passes the filter
  /// now appears without a reload.
  ///
  /// Newest loaded card first, six workers taking the sites round-robin
  /// (six fetches spread over the hosts instead of hammering the first
  /// one; safe_http's per-host limiter stays the hard gate). Memoized per
  /// primary URL through the ledger the background pass shares, recorded
  /// the moment a card is queued — the two passes never fetch the same
  /// card twice even while running concurrently. Best-effort: a failing
  /// site leaves its cards as they are.
  Future<void> judgeForFilter(
    List<SearchGroup> groups,
    BrowseFilters filters, {
    Duration staleAfter = BrowseRepo.dateStaleAfter,
    Future<void> Function(SearchGroup done)? onCardDone,
  }) async {
    if (!filters.needsDetail) return;
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    final staleMs = staleAfter.inMilliseconds;
    // Per primary site. NEWEST cards first (the list is page 1 → N, so a
    // reversed walk starts at the last loaded page): turning the filter
    // on answers from the top of the feed within seconds, and an older
    // backlog of never-opened cards is judged after it.
    final queues = <String, List<SearchGroup>>{};
    for (final g in groups.reversed) {
      if (!needsDetailFor(g, filters)) continue;
      final url = g.primary.url;
      final at = materializeAttempts[url];
      if (at != null && nowMs - at < staleMs) continue;
      materializeAttempts[url] = nowMs;
      queues.putIfAbsent(g.primary.sourceId, () => []).add(g);
    }
    if (queues.isEmpty) return;
    final hosts = queues.keys.toList(growable: false);
    var cursor = 0;
    SearchGroup? take() {
      for (var n = 0; n < hosts.length; n++) {
        final at = (cursor + n) % hosts.length;
        final queue = queues[hosts[at]]!;
        if (queue.isEmpty) continue;
        cursor = (at + 1) % hosts.length;
        return queue.removeAt(0);
      }
      return null;
    }

    Future<void> worker() async {
      while (true) {
        // A reader on screen parks the pass between cards (ForegroundGuard,
        // 2026-12-06) — same placement rule as the backfill's workers.
        await guard?.waitForBackground();
        final g = take();
        if (g == null) return;
        try {
          if (sourceById(g.primary.sourceId) == null) continue;
          final row = await seriesDao.byId(await seriesRepo.refreshDetail(g));
          if (row != null) await applyRowToGroup(g, row);
        } catch (_) {
          // best-effort — an unreachable source never breaks the feed
        }
        if (onCardDone != null) {
          try {
            await onCardDone(g);
          } catch (_) {}
        }
      }
    }

    await Future.wait([for (var i = 0; i < 6; i++) worker()]);
  }
}
