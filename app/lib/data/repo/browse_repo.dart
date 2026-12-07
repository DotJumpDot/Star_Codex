import 'dart:async';

import '../../core/utils/title_match.dart';
import '../../core/utils/title_norm.dart';
import '../../core/foreground_guard.dart';
import '../dao/chapters_dao.dart';
import '../dao/feed_anchor_dao.dart';
import '../dao/library_dao.dart';
import '../dao/search_history_dao.dart';
import '../dao/series_dao.dart';
import '../dao/tags_dao.dart';
import '../sources/source_api.dart';
import '../sources/source_registry.dart' show bookstoreSourceIds;
import '../storage/image_pipeline.dart';
import 'browse_day_level.dart';
import 'browse_merge.dart';
import 'feed_sticky.dart';
import 'series_repo.dart';

export 'browse_merge.dart';

class _SourceResult {
  const _SourceResult(this.source, this.items, this.error);

  final Source source;
  final List<SourceSeries> items;
  final Object? error;
}

/// Orchestrates source adapters → normalize → group (Plan/07 §3) for the
/// Browse screen. Adapters stay dumb; this is the only merge point.
/// Series-row creation/merge lives in [SeriesRepo] (shared with the detail
/// screen) — this class owns listing/search/group only.
class BrowseRepo {
  BrowseRepo({
    required this.sources,
    required this.seriesDao,
    required this.chaptersDao,
    required this.libraryDao,
    required this.tagsDao,
    required this.historyDao,
    required this.seriesRepo,
    this.pipeline,
    this.feedAnchors,
    this.guard,
  });

  final List<Source> sources;
  final SeriesDao seriesDao;
  final ChaptersDao chaptersDao;
  final LibraryDao libraryDao;
  final TagsDao tagsDao;
  final SearchHistoryDao historyDao;
  final SeriesRepo seriesRepo;

  /// Null in unit tests that don't exercise cover downloads.
  final ImagePipeline? pipeline;

  /// Null in unit tests that don't exercise sticky feed time anchors
  /// (db v10) — [latest] then keeps the raw adapter stamps.
  final FeedAnchorDao? feedAnchors;

  /// Background passes park between cards while a reader is on screen
  /// (2026-12-06 — see [ForegroundGuard]). Null in unit tests.
  final ForegroundGuard? guard;

  Source? sourceById(String id) {
    for (final s in sources) {
      if (s.id == id) return s;
    }
    return null;
  }

  List<Source> _active(Set<String> onlySourceIds) {
    if (onlySourceIds.isEmpty) return sources;
    return sources.where((s) => onlySourceIds.contains(s.id)).toList();
  }

  Future<BrowsePage> search(
    String query, {
    Set<String> onlySourceIds = const {},
    int page = 1,
    bool hideYaoi = false,
  }) async {
    final q = query.trim();
    if (q.isEmpty) return const BrowsePage(groups: []);
    var results = await _gather(
      _active(onlySourceIds),
      (s) => s.search(q, page: page),
    );
    // Sticky anchors BEFORE the cards exist: a search results page used to
    // paint a relative "today" as "now" with no correction at all.
    results = await _stickifyAll(results);
    // Mix-tab parity (user request 2026-11-01): the yaoi filter that
    // guards the feed also guards search results.
    if (hideYaoi) _dropYaoi(results);
    // Fire-and-forget: history must never delay results (and a DB write
    // can't complete inside a widget-test FakeAsync zone anyway).
    unawaited(
      historyDao
          .record(q, atMs: DateTime.now().millisecondsSinceEpoch)
          .catchError((Object _) {}),
    );
    final groups = mergeIntoGroups(const [], _candidates(results));
    // Search results: biggest series first (nulls last).
    groups.sort(
      (a, b) => (b.chapterCount ?? -1).compareTo(a.chapterCount ?? -1),
    );
    return BrowsePage(groups: groups, failures: _failures(results));
  }

  Future<BrowsePage> latest({
    Set<String> onlySourceIds = const {},
    int page = 1,
    bool popular = false,
    bool hideYaoi = false,
    Future<void> Function(BrowsePage partial)? onPartial,
    bool interleave = false,
  }) async {
    final active = _active(onlySourceIds);
    // Progressive first paint (user report 2026-10-28: first feed took
    // 10+ s at startup — Future.wait waited for the SLOWEST source, and
    // a Cloudflare-challenged host climbs the WAF ladder for 10-40 s).
    // With [onPartial] the merged feed is emitted after EVERY source
    // lands; the final await still returns the complete page.
    if (onPartial != null) {
      final results = <_SourceResult>[];
      Future<void> run(Source src) async {
        _SourceResult r;
        try {
          r = _SourceResult(
            src,
            await src.latest(page: page, popular: popular),
            null,
          );
        } catch (e) {
          r = _SourceResult(src, const [], e);
        }
        // Sticky anchors BEFORE this source's first paint: a partial used
        // to go out with the raw re-anchored "now" and only the final
        // page corrected it (user report 2026-12-06 — every refresh
        // flashed bully cards as "under a min").
        r = await _stickify(r);
        // Single-threaded Dart: from here to the emit there is no await
        // so this append+snapshot pair cannot interleave with another
        // source's completion.
        results.add(r);
        final snapshot = List.of(results);
        if (hideYaoi) _dropYaoi(snapshot);
        // AWAITED (2026-11-01): the controller hydrates the partial from
        // the DB before painting, so fast sources' cards show their
        // cached intro/date immediately instead of waiting for the
        // slowest site's final emission (user report: "fast sites show
        // no intro until the slow one fully loads"). enrichGroups is
        // bulk (4 queries) — the await is milliseconds.
        await onPartial(
          BrowsePage(
            groups: mergeIntoGroups(
              const [],
              _candidates(snapshot, interleave: interleave),
            ),
            failures: _failures(snapshot),
          ),
        );
      }

      await Future.wait(active.map(run));
      if (hideYaoi) _dropYaoi(results);
      return BrowsePage(
        groups: mergeIntoGroups(
          const [],
          _candidates(results, interleave: interleave),
        ),
        failures: _failures(results),
      );
    }
    final results = await _stickifyAll(
      await _gather(
        active,
        (s) => s.latest(page: page, popular: popular),
      ),
    );
    if (hideYaoi) _dropYaoi(results);
    // Latest feed keeps append order: each site's listing is already
    // newest-first (or popularity-ordered when [popular] — server-side,
    // probed 2026-10-20); sources are interleaved (Plan/05 drift
    // addendum — listings carry no timestamps to sort by).
    return BrowsePage(
      groups: mergeIntoGroups(
        const [],
        _candidates(results, interleave: interleave),
      ),
      failures: _failures(results),
    );
  }

  /// Mix-tab yaoi filter (user request 2026-10-28 — the mix catalogs
  /// carry a heavy yaoi share; yuri stays). Two signals: the listing
  /// card's own genre chips (mangary) and the series' stored tags from
  /// any earlier detail fetch. Best-effort — never a feed failure.
  /// Rebuilds each result (the adapter's list may be unmodifiable).
  void _dropYaoi(List<_SourceResult> results) {
    final markers = RegExp(
      r'yaoi|shounen ai|boys love|มังงะวาย|วาย',
      caseSensitive: false,
    );
    for (var i = 0; i < results.length; i++) {
      final r = results[i];
      if (r.error != null) continue;
      final kept = [
        for (final item in r.items)
          if (!item.genres.any(markers.hasMatch)) item,
      ];
      if (kept.length != r.items.length) {
        results[i] = _SourceResult(r.source, kept, null);
      }
    }
  }

  /// Sticky time anchors (user report 2026-10-24 — see [stickyStamp] /
  /// FeedAnchorDao): fin/dark serve WP-cache copies whose relative labels
  /// stay "2 นาที" for 10+ hours; without this every refetch re-anchored
  /// the stamp at fetch-now and the feed froze on a wrong "just updated"
  /// age. Applied per source BEFORE the tiles reach the UI (partials,
  /// search, genre) and to the recent-grid lookup below; chapter-level
  /// dates follow the same rule one level down (`tightenStamp`). Runs
  /// concurrently with the other sources' fetches — two DB round-trips
  /// per listing (see `feed_sticky.dart`); null anchors (unit tests)
  /// keep the raw adapter stamps.
  Future<_SourceResult> _stickify(_SourceResult r) async {
    if (r.error != null || feedAnchors == null) return r;
    final items = await stickifyItems(
      feedAnchors,
      r.source.id,
      r.items,
      // One indexed read: a day-level tile takes the date already stored
      // for the same chapter over a later first sighting (stickyStamps).
      storedLinks: (urls) => seriesDao.linkDatesForUrls(r.source.id, urls),
    );
    return identical(items, r.items)
        ? r
        : _SourceResult(r.source, items, null);
  }

  Future<List<_SourceResult>> _stickifyAll(List<_SourceResult> results) =>
      Future.wait([for (final r in results) _stickify(r)]);

  /// Offline catalog (user request 2026-10-21): the series rows the user
  /// has visited/materialized, as browse cards — when the network can't
  /// answer (airplane mode, every source failing), the feed goes STALE
  /// instead of blank. DB-only; covers/dates/types are the stored ones.
  Future<List<SearchGroup>> cachedCatalog({int limit = 60}) async {
    final out = <SearchGroup>[];
    for (final row in await seriesDao.recentSeries(limit: limit)) {
      final links = await seriesDao.sourcesOf(row.id!);
      if (links.isEmpty) continue;
      final members = <BrowseCandidate>[
        for (final l in links)
          BrowseCandidate(
            sourceId: l.sourceId,
            referer: sourceById(l.sourceId)?.referer ?? '',
            url: l.sourceUrl,
            title: l.sourceTitle ?? row.title,
            coverUrl: l.coverUrl,
            chapterCountHint: l.lastChapterNumber?.toInt(),
            lastUpdatedMs: l.lastUpdatedAt,
            listingCountsPaid: bookstoreSourceIds.contains(l.sourceId),
          ),
      ];
      final g = SearchGroup(members);
      g.dbStatus = row.status;
      g.dbSeriesId = row.id;
      g.dbType = row.type;
      g.dbLastUpdatedMs = await seriesDao.lastUpdatedAt(row.id!);
      g.dbChapterCount =
          await chaptersDao.countForSeriesSource(row.id!, g.primary.sourceId);
      g.dbTags = await tagsDao.tagsOf(row.id!);
      g.dbDescription = row.description;
      for (final l in links) {
        if ((l.coverUrl ?? '').isNotEmpty) {
          g.dbCoverUrl = l.coverUrl;
          g.dbCoverReferer = sourceById(l.sourceId)?.referer;
          break;
        }
      }
      out.add(g);
    }
    return out;
  }

  Future<BrowsePage> genre(Source source, String term, {int page = 1}) async {
    final results = await _stickifyAll(
      await _gather([source], (s) => s.browseGenre(term, page: page)),
    );
    return BrowsePage(
      groups: mergeIntoGroups(const [], _candidates(results)),
      failures: _failures(results),
    );
  }

  /// Hydration window of [enrichGroups] — see
  /// `BrowseController._hydrateAll` for lists wider than it.
  static const hydrateWindow = 120;

  /// Fill each group's [SearchGroup.dbStatus]/[dbType]/[dbTags]/
  /// [dbLastUpdatedMs] (+ db cover) from a materialized series row
  /// (matched by the primary member's normalized title). Listing payloads
  /// carry none of these — without the join, the filter sheet's
  /// status/tag controls and the card's update stamp would never fire.
  /// Callers run this fire-and-forget so the DB round-trips never delay
  /// the listing.
  Future<void> enrichGroups(List<SearchGroup> groups) async {
    // 120 (raised from 60, 2026-10-20): DB-only reads, and cards past the
    // window showed no date even when the series row already had one —
    // with unbudgeted date backfill the window must cover deep lists.
    final targets = groups.take(hydrateWindow).toList();
    if (targets.isEmpty) return;
    // BULK hydration (2026-11-01): the per-card await chain (~5 queries
    // × 120 cards) cost 1-3 s inside the pre-paint hydrate — the user
    // felt it as "intros need a full wait". Four round-trips total:
    // rows by norm, stamps, tags, first covers — then in-memory apply.
    final normGroups = <String, List<SearchGroup>>{};
    final latinGroups = <String, List<SearchGroup>>{};
    for (final g in targets) {
      final norm = normalizeTitle(g.primary.title);
      normGroups.putIfAbsent(norm, () => []).add(g);
      // Latin-only variant — a solo bully card ("English + Thai
      // subtitle") materializes under the Latin norm (2026-10-20).
      final latin = latinOnlyNorm(g.primary.title);
      if (latin != null && latin != norm) {
        latinGroups.putIfAbsent(latin, () => []).add(g);
      }
    }
    final rows = await seriesDao.findByTitleNorms({
      ...normGroups.keys,
      ...latinGroups.keys,
    });
    if (rows.isEmpty) return;
    final ids = <int>{
      for (final r in rows.values)
        if (r.id != null) r.id!,
    };
    final stamps = await seriesDao.lastUpdatedAtMany(ids);
    final tags = await tagsDao.tagsOfMany(ids);
    final covers = await seriesDao.firstCoveredBySeries(ids);
    final counts = await chaptersDao.countsBySeries(ids);
    for (final g in targets) {
      final norm = normalizeTitle(g.primary.title);
      final row = rows[norm] ?? rows[latinOnlyNorm(g.primary.title) ?? ''];
      final id = row?.id;
      if (row == null || id == null) continue;
      g.dbStatus = row.status;
      g.dbSeriesId = id;
      g.dbType = row.type;
      g.dbLastUpdatedMs = stamps[id];
      g.dbChapterCount = counts[id]?[g.primary.sourceId];
      g.dbTags = tags[id] ?? const [];
      g.dbDescription = row.description;
      final link = covers[id];
      if (link != null && (link.coverUrl ?? '').isNotEmpty) {
        g.dbCoverUrl = link.coverUrl;
        g.dbCoverReferer = sourceById(link.sourceId)?.referer;
      }
    }
  }

  /// Copy a series row's data onto a browse card. Norm lookup can miss
  /// when a site's tile title differs from the row's (each site's Thai
  /// subtitle differs, "(Remake)" stripped from the row norm — the
  /// Overgeared search report 2026-10-20), so the detail passes call this
  /// with the row id they ALREADY know instead of re-guessing. Public for
  /// the filter judge pass (`browse_filter_judge.dart`), internal use.
  Future<void> applyRowToGroup(SearchGroup g, Series row) async {
    g.dbStatus = row.status;
    g.dbSeriesId = row.id;
    g.dbType = row.type;
    g.dbLastUpdatedMs = await seriesDao.lastUpdatedAt(row.id!);
    g.dbChapterCount =
        await chaptersDao.countForSeriesSource(row.id!, g.primary.sourceId);
    g.dbTags = await tagsDao.tagsOf(row.id!);
    // Description: the card's leftover space under the chip row shows it
    // (user request 2026-10-22) — only materialized rows carry one.
    g.dbDescription = row.description;
    // DB cover: first link that carries one, paired with ITS source's
    // referer (a first link without a cover must not donate its
    // referer to a later link's cover — same rule as library cards).
    for (final link in await seriesDao.sourcesOf(row.id!)) {
      if ((link.coverUrl ?? '').isNotEmpty) {
        g.dbCoverUrl = link.coverUrl;
        g.dbCoverReferer = sourceById(link.sourceId)?.referer;
        break;
      }
    }
  }

  /// Background pass over three classes of card:
  ///
  /// 1. INCOMPLETE — missing a date or cover ([SearchGroup
  ///    .needsMaterialization]): run the same path as opening the card —
  ///    primary detail → series row (chapters carry the dates) →
  ///    cross-probe other sources (a sibling site's cover can render where
  ///    the primary's tile is dead/AVIF) — without adding anything to the
  ///    library.
  /// 2. STALE — dated, but the date is older than [dateStaleAfter]: one
  ///    detail re-check refreshes the persisted stamp. The date used to
  ///    freeze at the first materialization FOREVER, so a chapter that
  ///    dropped 16 hours ago still showed "3 days ago" on the card while
  ///    the site's own tile said "16 ชั่วโมงที่แล้ว" (user report
  ///    2026-10-22: ts/madara listing tiles carry no timestamps, so the
  ///    detail chapters are the only fresh date signal).
  /// 3. UNDESCRIBED — dated and covered, but no intro text (the common
  ///    fresh-search card; user report 2026-10-24): the detail fetch the
  ///    other classes run is the only place a description exists —
  ///    without this class such cards NEVER showed the intro the user
  ///    sees on the detail page. Bounded by [maxDescriptionBackfill].
  ///
  /// [onCardDone] receives each finished group so the caller can
  /// re-enrich JUST it (progressive re-render). A card is attempted at
  /// most once per [dateStaleAfter] (memoized per primary URL with the
  /// attempt time — pagination and filter toggles re-present the same
  /// cards constantly). Cross-probe stays an incomplete-card-only extra,
  /// capped by [budget]; the DETAIL fetch itself is unbudgeted — capping
  /// it left most search results permanently dateless (user report
  /// 2026-10-20: Overgeared on up/go-manga) — safe_http's per-host
  /// limiter is the real politeness gate. Workers run CONCURRENTLY (a
  /// strictly sequential pass dated ~1 card/second, 2026-10-20 report).
  ///
  /// Class 3 (user report 2026-10-24): a DATED, COVERED card whose
  /// description is empty used to be skipped forever — the intro text the
  /// user sees on the detail page never reached the card. Such cards are
  /// now candidates too, capped at [maxDescriptionBackfill] per pass
  /// (they are the common case on fresh search results, so the pass must
  /// stay bounded; persistence means a later pass only sees the rest).
  /// When the PRIMARY member's site writes no synopsis, ONE sibling
  /// member's detail is fetched description-only (≤2 tries) — go-manga's
  /// empty intro must not hide bully/up's (user's exact ask).
  ///
  /// Class 4 (user report 2026-12-03): a coin-shop listing counts LOCKED
  /// chapters; the card shows the stored free count, so a dated+described
  /// coin-shop card with no chapter rows yet is materialized too (bounded
  /// by [maxFreeCountBackfill]).
  ///
  /// Class 5 (2026-12-07): a DAY-level tile ("today" — bully-manga's cards
  /// carry no clock time) whose chapter has no dated chapter row yet gets
  /// ONE detail fetch, which pins the chapter's exact time. The card
  /// counts as complete for this once that row exists (only a series-page
  /// fetch writes chapter rows — the grid re-check writes the link alone),
  /// so the cost is one fetch per new chapter. Without it a dated bully
  /// card was "complete" and its exact time was only ever learned if the
  /// user opened the series (see `browse_day_level.dart`).
  Future<void> materializeIncompleteGroups(
    List<SearchGroup> groups, {
    int budget = 12,
    Duration staleAfter = dateStaleAfter,
    Future<void> Function(SearchGroup done)? onCardDone,
  }) async {
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    final staleMs = staleAfter.inMilliseconds;
    // Drain in ROUNDS (user report 2026-11-01): a scroll batch can top
    // the per-round description cap, and cap-skipped cards used to wait
    // for a "later pass" that only ever saw the NEXT batch — so their
    // intros never landed in-session. Rounds re-sweep the same list
    // (done cards skip via the dated+described check and the attempt
    // memo); the cap still bounds each round's burst, and the round
    // count bounds the call.
    var capSkipped = 1; // enter the first round
    for (var round = 0; round < 6 && capSkipped > 0; round++) {
      final pending = <
          ({
            SearchGroup group,
            bool crossProbe,
            bool forceDetail,
            bool exactTime,
          })>[];
      var descriptionBackfill = 0;
      var freeCountBackfill = 0;
      // Per round: what the class-5 check already read for one source.
      final dayLevelDates = <String, Future<Map<String, Set<double>>>>{};
      capSkipped = 0;
      for (final g in groups) {
        final crossProbe = g.needsMaterialization;
        var descriptionOnly = false;
        var freeCount = false;
        var exactTime = false;
        if (!crossProbe) {
          final date = g.lastUpdatedMs;
          final dated = date != null && nowMs - date < staleMs;
          final described = (g.dbDescription ?? '').trim().isNotEmpty;
          // A coin-shop listing's count covers chapters this app hides
          // (locked/coin); the card shows the stored FREE count, so such
          // a card stays incomplete until a detail saved the rows
          // (user report 2026-12-03).
          freeCount = bookstoreSourceIds.contains(g.primary.sourceId) &&
              g.dbChapterCount == null;
          // Class 5 (2026-12-07): a DAY-level tile ("today" — bully) whose
          // chapter has no dated chapter row yet gets ONE detail fetch,
          // which pins the chapter's exact time. Complete once that
          // chapter's row exists — a link date alone is not proof (the
          // grid re-check writes the link without fetching the page).
          exactTime =
              !freeCount && await needsExactTime(g, groups, dayLevelDates);
          if (!exactTime && dated && described && !freeCount) {
            continue; // complete — nothing to fetch
          }
          if (freeCount && freeCountBackfill >= maxFreeCountBackfill) {
            // Over the cap — left UNMEMOIZED for the next round.
            capSkipped++;
            continue;
          }
          descriptionOnly = !exactTime && dated && !described; // class 3
          if (descriptionOnly &&
              descriptionBackfill >= maxDescriptionBackfill) {
            // Over the cap — left UNMEMOIZED so the next round picks it
            // up.
            capSkipped++;
            continue;
          }
        }
        final url = g.primary.url;
        final at = materializeAttempts[url];
        if (at != null && nowMs - at < staleMs) continue;
        materializeAttempts[url] = nowMs;
        if (descriptionOnly) descriptionBackfill++;
        if (freeCount) freeCountBackfill++;
        pending.add((
          group: g,
          crossProbe: crossProbe,
          forceDetail: freeCount,
          exactTime: exactTime,
        ));
      }
      if (pending.isEmpty) return;
      var next = 0;
      Future<void> worker() async {
        while (true) {
          // A reader on screen parks this pass between cards: every card
          // is a page fetch + a UI-isolate parse (ForegroundGuard,
          // 2026-12-06). Checked BEFORE a card is taken, and the take is
          // synchronous with the check, so two workers never split one.
          await guard?.waitForBackground();
          if (next >= pending.length) return;
          final rec = pending[next++];
          final g = rec.group;
          try {
            final primary = g.primary;
            final source = sourceById(primary.sourceId);
            if (source == null) continue;
            final int seriesId;
            if (rec.crossProbe) {
              seriesId = await seriesRepo.ensureSeries(g);
            } else if (rec.forceDetail) {
              // Straight to the detail: the free-count backfill needs the
              // chapter rows, not a grid stamp shortcut.
              seriesId = await seriesRepo.refreshDetail(g);
            } else if (rec.exactTime) {
              seriesId = await fetchExactTime(g);
            } else {
              seriesId = await _refreshStale(g, source);
            }
            final row = await seriesDao.byId(seriesId);
            if (row != null) {
              // EXACT row → card (no title-norm guessing): this is what puts
              // the newest-chapter date on a tile that carries none.
              var fresh = row;
              if (!rec.crossProbe && (row.description ?? '').trim().isEmpty) {
                // Primary site writes no synopsis — try a sibling member's
                // (user ask 2026-10-24: go-manga empty, bully/up have one).
                await _backfillSiblingDescription(g, seriesId);
                fresh = await seriesDao.byId(seriesId) ?? row;
              }
                  await applyRowToGroup(g, fresh);
              if (rec.crossProbe && budget > 0) {
                budget--;
                await seriesRepo.probeOtherSources(
                  seriesId,
                  candidate: TitleCandidate(
                    norm: row.titleNorm,
                    altNorms: [
                      for (final m in g.members) normalizeTitle(m.title),
                    ],
                  ),
                  // One query per unlinked source — the interactive open path
                  // can afford retries with alternates, the background pass
                  // must stay polite (probeOtherSources tries queries.take(3)
                  // per source).
                  queries: <String>[g.displayTitle],
                );
              }
            }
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

  /// How old a card's date may get before the background pass re-checks
  /// the site for a newer chapter (class 2 above). 6 h: site updates land
  /// in bursts; a refresh after this window corrects every lagging stamp.
  static const dateStaleAfter = Duration(hours: 6);

  /// Class-3 cap (see [materializeIncompleteGroups]): description-less
  /// dated cards processed per pass. Bounded so a fresh 40-card search
  /// can't fire 40 detail fetches at once — persistence plus later
  /// passes (pagination, revisits) pick up the remainder.
  static const maxDescriptionBackfill = 20;

  /// Coin-shop free-count backfill per pass (class 4): the detail fetch
  /// that reveals the free chapter list is bounded like the description
  /// backfill so a fresh Bookstore page can't fire every card's detail
  /// at once. Persistence means later passes only see the rest.
  static const maxFreeCountBackfill = 10;

  /// Description-only sibling fallback: the primary member's site wrote
  /// no synopsis, so try up to 2 OTHER members' detail pages and persist
  /// the first real one onto the row. No linking, no chapters — the
  /// interactive open path owns full cross-source materialization.
  Future<void> _backfillSiblingDescription(SearchGroup g, int seriesId) async {
    final primarySid = g.primary.sourceId;
    var tried = 0;
    for (final m in g.members) {
      if (m.sourceId == primarySid) continue;
      if (tried >= 2) return;
      tried++;
      final source = sourceById(m.sourceId);
      if (source == null) continue;
      try {
        final d = await source.detail(m.url);
        final desc = d.description?.trim() ?? '';
        if (desc.isNotEmpty) {
          await seriesDao.setDescription(seriesId, desc);
          return;
        }
      } catch (_) {
        // best-effort — a dead sibling just leaves the card as-is
      }
    }
  }

  /// Primary URL → last detail attempt (ms epoch) this session. Filter
  /// toggles and pagination re-present the same cards constantly; the
  /// timestamp (not a set) lets a card re-attempt after
  /// [dateStaleAfter]. Shared by BOTH detail passes (this one and the
  /// filter judge in `browse_filter_judge.dart`): each records a card
  /// the moment it queues it, so the two never fetch the same card twice
  /// even when they run concurrently. Public for that pass, internal use.
  final materializeAttempts = <String, int>{};

  /// STALE re-check for one card: prefer the source's homepage-grid stamp
  /// (precise to the minute — chapterdate rows are date-only in a lagging
  /// site timezone, user reports 2026-10-22: slow-manga read exact at a
  /// 20:00 anchor while go-manga read 16 h for a 6 h chapter and
  /// dark-manga "สักครู่" for a 2-minute one). No grid hit (or no existing
  /// row to stamp) → the detail re-fetch as before. Returns the series id.
  Future<int> _refreshStale(SearchGroup g, Source source) async {
    final primary = g.primary;
    final stamps = await _recentStamps(source);
    final hit =
        stamps[normalizeTitle(primary.title)] ??
        stamps[normalizeTitle(g.displayTitle)];
    if (hit != null) {
      final seriesId = await seriesDao.findSeriesIdBySourceLink(
        source.id,
        primary.url,
      );
      if (seriesId != null) {
        final link = await seriesDao.sourceLinkByUrl(
          seriesId,
          source.id,
          primary.url,
        );
        // Never regress a link to an older stamp than it already holds.
        if (link != null &&
            (link.lastUpdatedAt == null || hit > link.lastUpdatedAt!)) {
          await seriesDao.upsertSource(
            SeriesSource(
              seriesId: seriesId,
              sourceId: link.sourceId,
              sourceUrl: link.sourceUrl,
              sourceTitle: link.sourceTitle,
              altTitles: link.altTitles,
              coverUrl: link.coverUrl,
              lastChapterNumber: link.lastChapterNumber,
              lastUpdatedAt: hit,
              fetchedAt: DateTime.now().millisecondsSinceEpoch,
            ),
          );
        }
        return seriesId;
      }
    }
    return seriesRepo.refreshDetail(g);
  }

  /// Homepage-grid stamps per source, keyed by title norm. One fetch per
  /// source per [dateStaleAfter] window; best-effort (an unreachable grid
  /// just leaves the map empty and the detail re-fetch takes over).
  final _stamps = <String, Map<String, int>>{};
  final _stampsAt = <String, int>{};

  Future<Map<String, int>> _recentStamps(Source source) async {
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    final at = _stampsAt[source.id];
    if (at != null && nowMs - at < dateStaleAfter.inMilliseconds) {
      return _stamps[source.id] ?? const {};
    }
    final map = <String, int>{};
    try {
      final stamps = await source.recentStamps();
      // STICKY (2026-12-06): the grid's relative labels are anchored at
      // the fetch moment like any listing. The caller writes a hit into
      // the link's `last_updated_at` whenever it is newer — with the raw
      // "today → now" that moved every stored date forward on the first
      // re-check of each app start (the bully "under a min" report). The
      // same anchor rows the tiles use keep it at first-seen. Entries
      // the grid does not link to a series URL cannot be keyed — raw.
      final linked = [
        for (final e in stamps)
          if (e.url.isNotEmpty)
            (url: e.url, hint: e.chapterCountHint, stamp: e.stampMs, dayLevel: e.dayLevel),
      ];
      final adjusted = await stickyStamps(
        feedAnchors,
        source.id,
        linked,
        storedLinks: (urls) => seriesDao.linkDatesForUrls(source.id, urls),
      );
      for (final e in stamps) {
        final norm = normalizeTitle(e.title);
        final stamp = e.url.isEmpty ? e.stampMs : adjusted[e.url];
        if (norm.isNotEmpty && stamp != null) map[norm] = stamp;
      }
    } catch (_) {}
    _stamps[source.id] = map;
    _stampsAt[source.id] = nowMs;
    return map;
  }

  Future<List<SourceGenre>> genres(Source source) => source.genres();

  Future<List<_SourceResult>> _gather(
    List<Source> active,
    Future<List<SourceSeries>> Function(Source) call,
  ) {
    return Future.wait(
      active.map((s) async {
        try {
          return _SourceResult(s, await call(s), null);
        } catch (e) {
          return _SourceResult(s, const [], e);
        }
      }),
    );
  }

  /// Feed order of the merged page. Concatenated per source by default
  /// (the stamp sort re-orders it anyway). [interleave] = round-robin
  /// (source 1's first card, source 2's first card, …, then the second
  /// round) — the Bookstore feed (2026-12-03), where kairew's cards carry
  /// no stamps and must sort inside their own round (see `sortGroups`).
  List<BrowseCandidate> _candidates(
    List<_SourceResult> results, {
    bool interleave = false,
  }) {
    final ordered = <(_SourceResult, SourceSeries)>[
      if (!interleave)
        for (final r in results)
          for (final item in r.items) (r, item)
      else
        for (var i = 0; _hasRound(results, i); i++)
          for (final r in results)
            if (i < r.items.length) (r, r.items[i]),
    ];
    return [
      for (final (r, item) in ordered)
          BrowseCandidate(
            sourceId: r.source.id,
            referer: r.source.referer,
            url: item.url,
            title: item.title,
            coverUrl: item.coverUrl,
            chapterCountHint: item.chapterCountHint,
            type: item.type,
            lastUpdatedMs: item.lastUpdatedMs,
            dayLevel: item.lastUpdatedIsDayLevel,
            isAdult: item.isAdult,
            isAi: item.isAi,
            // Coin-shop listings count LOCKED chapters (decision D hides
            // them): the card prefers the stored free count.
            listingCountsPaid: bookstoreSourceIds.contains(r.source.id),
          ),
    ];
  }

  static bool _hasRound(List<_SourceResult> results, int i) =>
      results.any((r) => i < r.items.length);

  List<SourceFailure> _failures(List<_SourceResult> results) => [
    for (final r in results)
      if (r.error != null) SourceFailure(r.source.id, r.error!),
  ];

  /// Long-press quick action (Plan/08): fetch the primary source's detail,
  /// create/merge the series row (Plan/07 §4 — shared [SeriesRepo] logic),
  /// then best-effort cross-probe other sources (§3.2) and insert the
  /// library row. Returns the series id. Idempotent.
  Future<int> addToLibrary(SearchGroup group) async {
    final primary = group.primary;
    final source = sourceById(primary.sourceId);
    if (source == null) {
      throw StateError('unknown source: ${primary.sourceId}');
    }
    final detail = await source.detail(primary.url);
    final seriesId = await seriesRepo.upsertFromDetail(
      source: source,
      sourceUrl: primary.url,
      fallbackTitle: group.displayTitle,
      fallbackCoverUrl: primary.coverUrl,
      fallbackType: group.type,
      detail: detail,
    );
    final seriesRow = (await seriesDao.byId(seriesId))!;
    await seriesRepo.probeOtherSources(
      seriesId,
      candidate: TitleCandidate(
        norm: seriesRow.titleNorm,
        altNorms: [
          for (final a in detail.altTitles) normalizeTitle(a),
          for (final m in group.members) normalizeTitle(m.title),
        ],
      ),
      queries: <String>{
        group.displayTitle,
        group.primary.title,
        for (final m in group.members) m.title,
      }.toList(),
    );
    await libraryDao.add(seriesId, DateTime.now().millisecondsSinceEpoch);
    return seriesId;
  }

  /// Browse card tap (Plan/09): resolve/materialize the series id, then
  /// open the detail screen on it.
  Future<int> ensureSeries(SearchGroup group) => seriesRepo.ensureSeries(group);
}
