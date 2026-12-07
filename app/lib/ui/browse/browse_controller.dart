import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show debugPrint, kDebugMode;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/foreground_guard.dart';
import '../../core/providers.dart';
import '../../core/settings_provider.dart';
import '../../data/repo/browse_day_level.dart';
import '../../data/repo/browse_filter_judge.dart';
import '../../data/repo/browse_merge_isolate.dart';
import '../../data/repo/browse_repo.dart';
import '../../data/sources/source_registry.dart';
import 'browse_scope_providers.dart'
    show bookstoreBrowseControllerProvider, webtoonBrowseControllerProvider;

enum BrowseMode { latest, search, genre }

/// Keep-semantics marker for [BrowseState.copyWith] nullable fields.
const _keep = Object();

class BrowseState {
  const BrowseState({
    this.initialized = false,
    this.mode = BrowseMode.latest,
    this.query = '',
    this.genreSourceId,
    this.genreTerm,
    this.offline = false,
    this.activeSourceIds = const {},
    this.filters = const BrowseFilters(),
    this.groups = const [],
    this.failedSources = const {},
    this.loading = false,
    this.loadingMore = false,
    this.endReached = false,
    this.filling = false,
    this.morePaused = false,
    this.page = 0,
  });

  final bool initialized;
  final BrowseMode mode;
  final String query; // '' in latest/genre mode
  final String? genreSourceId;
  final String? genreTerm;

  /// True when the current view shows the servers' popularity ordering
  /// (feed fetch param — see BrowseSortOrder.popular; merged UI
  /// 2026-10-21).
  bool get feedPopular => filters.sort == BrowseSortOrder.popular;

  /// True when the last fetch could not reach ANY source and the list
  /// shows the offline catalog instead (2026-10-21) — the UI banners it.
  final bool offline;

  /// Per-site filter (Plan/08 §2): empty set = all sources on.
  final Set<String> activeSourceIds;
  final BrowseFilters filters;

  final List<SearchGroup> groups;

  /// Sources that errored in the last fetch — chips show a red dot and the
  /// other sources' results still display (Plan/08 §Behavior).
  final Set<String> failedSources;

  final bool loading;
  final bool loadingMore;
  final bool endReached;

  /// An auto-fill burst is running (user report 2026-12-04): the filtered
  /// view was empty or shorter than the screen, so pages are pulled until
  /// something the filter shows arrives. The footer / empty view keep
  /// their "loading more" indicator up across the pages of one burst
  /// instead of blinking between them.
  final bool filling;

  /// The burst gave up — [BrowseController.maxEmptyFillPages] pages in a
  /// row added nothing the filter shows (or a page added nothing at all).
  /// The UI offers an explicit "load more" button; scrolling or tapping it
  /// starts a fresh burst.
  final bool morePaused;

  final int page;

  BrowseState copyWith({
    bool? initialized,
    BrowseMode? mode,
    String? query,
    Object? genreSourceId = _keep,
    Object? genreTerm = _keep,
    bool? offline,
    Set<String>? activeSourceIds,
    BrowseFilters? filters,
    List<SearchGroup>? groups,
    Set<String>? failedSources,
    bool? loading,
    bool? loadingMore,
    bool? endReached,
    bool? filling,
    bool? morePaused,
    int? page,
  }) => BrowseState(
    initialized: initialized ?? this.initialized,
    mode: mode ?? this.mode,
    query: query ?? this.query,
    genreSourceId: genreSourceId == _keep
        ? this.genreSourceId
        : genreSourceId as String?,
    genreTerm: genreTerm == _keep ? this.genreTerm : genreTerm as String?,
    offline: offline ?? this.offline,
    activeSourceIds: activeSourceIds ?? this.activeSourceIds,
    filters: filters ?? this.filters,
    groups: groups ?? this.groups,
    failedSources: failedSources ?? this.failedSources,
    loading: loading ?? this.loading,
    loadingMore: loadingMore ?? this.loadingMore,
    endReached: endReached ?? this.endReached,
    filling: filling ?? this.filling,
    morePaused: morePaused ?? this.morePaused,
    page: page ?? this.page,
  );
}

/// Browse tab state machine (Plan/08): latest feed ⇄ merged search ⇄
/// single-source genre view, with session-only filters and per-site chips.
class BrowseController extends StateNotifier<BrowseState> {
  BrowseController(
    this._repo, {
    this.scopeSourceIds,
    this.initialFeedPopular = false,
    this.onFeedPopularChanged,
    bool Function()? hideYaoiResolver,
    this.fairUndated = false,
    this.guard,
  }) : _hideYaoiResolver = hideYaoiResolver ?? _neverHide,
       super(
         BrowseState(
           filters: initialFeedPopular
               ? const BrowseFilters(sort: BrowseSortOrder.popular)
               : const BrowseFilters(),
         ),
       );

  final BrowseRepo _repo;

  /// Bookstore feed (2026-12-03): sources are interleaved round-robin
  /// and a card without an update stamp sorts inside its own round
  /// instead of sinking under every dated card (`sortGroups`).
  final bool fairUndated;

  /// Optional universe for scoped controllers (the adult page): the feed
  /// and the site sheet only ever see these sources. Null = all.
  final Set<String>? scopeSourceIds;

  /// Mix tab (2026-10-28): drop yaoi-tagged titles from the feed — the
  /// mix catalogs carry a heavy yaoi share (user preference; yuri stays;
  /// live-toggled via the `mix_hide_yaoi` setting, checked per fetch).
  final bool Function() _hideYaoiResolver;

  static bool _neverHide() => false;

  /// Popular-ordering seed + persistence hook (wired by the providers to
  /// the `browse_feed_popular` setting; the choice lives in the sort
  /// section since 2026-10-21).
  final bool initialFeedPopular;
  final void Function(bool popular)? onFeedPopularChanged;

  /// A reader on screen: the feed neither paints partials nor lands its
  /// complete page (ForegroundGuard, 2026-12-06). Null in unit tests.
  final ForegroundGuard? guard;

  /// Monotonic fetch sequence — every `_fetch` invalidates all earlier
  /// in-flight ones. Without this, quickly toggling site filters let an
  /// OLDER fetch finish last and overwrite the feed with results for a
  /// filter the user had already changed away from (on-device bug report
  /// 2026-10-19: "select bully, tap Done, feed flips back to slow-manga").
  int _fetchSeq = 0;

  /// The page-1 replace still in flight (its fetch sequence). The
  /// progressive feed paints after the FIRST source and flips `loading`
  /// off long before the slowest one lands, so `loading` alone cannot say
  /// "page 1 is still streaming". While this is set load-more refuses: a
  /// page-2 fetch bumps the sequence, which would make every remaining
  /// page-1 partial and the final emission look superseded — the feed
  /// would keep only the fast sites' cards (user report 2026-12-04).
  int? _replaceInFlight;

  /// Pages in a row that added nothing the current filter shows.
  int _emptyFillPages = 0;

  /// Silent pages one auto-fill burst may pull before it pauses and leaves
  /// the rest to an explicit "load more" (user report 2026-12-04). Each
  /// page is a full fan-out over every source in scope, so a filter that
  /// matches nothing must never page forever — the old trigger refetched
  /// nonstop as long as the short filtered list kept its last card built,
  /// and the merge/enrichment churn of that loop was the scroll lag.
  static const maxEmptyFillPages = 6;

  /// The same budget under a filter that needs detail pages
  /// ([BrowseFilters.needsDetail]): every un-rowed card of a page costs a
  /// detail fetch before the page can count as silent, so the burst gives
  /// up after fewer of them.
  static const maxEmptyDetailPages = 3;

  /// A load-more page is in flight — fetch, hydration or the filter's
  /// judge pass. [_canPage] is false while set, so the screen's post-frame
  /// settle step can never stack a second page on a running one.
  bool _paging = false;

  /// True while [loadMore] / [fillIfShort] / the filter judge pass runs.
  bool get paging => _paging || state.loadingMore;

  /// Cards the current filter shows (what the screen lists).
  int get visibleCount => filterGroups(state.groups, state.filters).length;

  bool get _canPage =>
      !state.loading &&
      !state.loadingMore &&
      !_paging &&
      !state.endReached &&
      _replaceInFlight == null;

  /// Sources this controller may query: its allowed universe intersected
  /// with the active per-site selection (empty selection = all allowed).
  /// An out-of-scope-only selection must never fall back to "all" (the
  /// repo treats an empty set as no filter) — the sentinel queries nothing.
  Set<String> get _effectiveSourceIds {
    final allowed = scopeSourceIds;
    if (allowed == null) return state.activeSourceIds;
    if (state.activeSourceIds.isEmpty) return allowed;
    final scoped = state.activeSourceIds.where(allowed.contains).toSet();
    return scoped.isEmpty ? const {'__no_source__'} : scoped;
  }

  /// First tab shown — load the latest feed once.
  Future<void> ensureLoaded() async {
    if (state.initialized || state.loading) return;
    state = state.copyWith(initialized: true, loading: true);
    await _replace(page: 1);
  }

  /// Search on submit ONLY — no debounce-as-you-type (Plan/08 §1: hitting
  /// five sites per keystroke is rude).
  Future<void> submitSearch(String raw) async {
    final q = raw.trim();
    if (q.isEmpty) return;
    state = state.copyWith(
      mode: BrowseMode.search,
      query: q,
      genreSourceId: null,
      genreTerm: null,
      groups: const [],
      failedSources: const {},
      loading: true,
      endReached: false,
      page: 0,
    );
    await _replace(page: 1);
  }

  /// Back to the latest feed.
  Future<void> clearSearch() async {
    state = state.copyWith(
      mode: BrowseMode.latest,
      query: '',
      genreSourceId: null,
      genreTerm: null,
      groups: const [],
      failedSources: const {},
      loading: true,
      endReached: false,
      page: 0,
    );
    await _replace(page: 1);
  }

  /// Toggling a chip re-runs the current search/latest limited to that site
  /// (Plan/08 §2 — this IS the per-site tab). In genre mode a chip tap
  /// leaves the single-source genre view and filters the latest feed —
  /// genre results are bound to their own source and can't be re-scoped.
  Future<void> toggleSource(String id) async {
    final active = {...state.activeSourceIds};
    if (!active.remove(id)) active.add(id);
    final leavingGenre = state.mode == BrowseMode.genre;
    state = state.copyWith(
      mode: leavingGenre ? BrowseMode.latest : null,
      genreSourceId: leavingGenre ? null : _keep,
      genreTerm: leavingGenre ? null : _keep,
      activeSourceIds: active,
      groups: const [],
      failedSources: const {},
      loading: true,
      endReached: false,
      page: 0,
    );
    await _replace(page: 1);
  }

  /// "ทั้งหมด" chip — clear the per-site filter and re-run.
  Future<void> clearSourceFilter() async {
    if (state.activeSourceIds.isEmpty && state.mode != BrowseMode.genre) {
      return;
    }
    final leavingGenre = state.mode == BrowseMode.genre;
    state = state.copyWith(
      mode: leavingGenre ? BrowseMode.latest : null,
      genreSourceId: leavingGenre ? null : _keep,
      genreTerm: leavingGenre ? null : _keep,
      activeSourceIds: const {},
      groups: const [],
      failedSources: const {},
      loading: true,
      endReached: false,
      page: 0,
    );
    await _replace(page: 1);
  }

  /// Empty-state retry: re-run the current mode from page 1 (Plan/08 —
  /// never leave a blank page after a total failure).
  Future<void> retry() async {
    state = state.copyWith(
      groups: const [],
      failedSources: const {},
      loading: true,
      endReached: false,
      page: 0,
    );
    await _replace(page: 1);
  }

  /// Long-press chip → genre picker → results in the same merged list.
  Future<void> showGenre(String sourceId, String term) async {
    state = state.copyWith(
      mode: BrowseMode.genre,
      genreSourceId: sourceId,
      genreTerm: term,
      query: '',
      groups: const [],
      failedSources: const {},
      loading: true,
      endReached: false,
      page: 0,
    );
    await _replace(page: 1);
  }

  Future<void> leaveGenre() => clearSearch();

  /// Filters are view-level: re-filter cached groups, never re-fetch —
  /// with TWO exceptions. Popular is a SERVER fetch parameter (the ts
  /// archive's own ordering), so crossing into/out of it re-fetches the
  /// feed (2026-10-21, merged sort section). And a filter that needs
  /// detail pages ([BrowseFilters.needsDetail]) judges the cards already
  /// loaded right away (2026-12-04) — later pages are judged as they
  /// land. A new filter also gets a fresh fill burst: the screen
  /// re-measures the (now shorter) list after each emission and pages on
  /// while it has room (see [fillIfShort]).
  void setFilters(BrowseFilters filters) {
    final wasPopular = state.feedPopular;
    _emptyFillPages = 0;
    state = state.copyWith(
      filters: filters,
      filling: false,
      morePaused: false,
    );
    final isPopular = filters.sort == BrowseSortOrder.popular;
    if (isPopular != wasPopular) {
      onFeedPopularChanged?.call(isPopular);
      state = state.copyWith(
        groups: const [],
        failedSources: const {},
        loading: true,
        endReached: false,
        page: 0,
      );
      _replace(page: 1);
    } else if (filters.needsDetail) {
      unawaited(_judgeLoadedNow());
    }
  }

  /// Tag chip on the detail screen (Plan/09 §4): pre-filter browse,
  /// session-only — through [setFilters], so the feed judges its loaded
  /// cards for the tag instead of showing only the ones already stored.
  void applyTagFilter(String tag) =>
      setFilters(state.filters.copyWith(tags: {tag}));

  /// Explicit load-more — a scroll near the end of the list or the
  /// "load more" button. Always starts a fresh burst (clears
  /// [BrowseState.morePaused]). One page per source per batch (Plan/08).
  Future<void> loadMore() async {
    if (!_canPage) return;
    _emptyFillPages = 0;
    await _loadPage(resume: true);
  }

  /// Auto-fill entry (user report 2026-12-04: "with a tag or a novel-only
  /// filter it never scrolls to load more"). Load-more used to hang off
  /// the LAST VISIBLE card's builder — under a filter that hides most
  /// cards the list was either empty (no card ever built, so nothing ever
  /// loaded) or short (the last card was always on screen, so it
  /// refetched nonstop). The screen calls this after each frame in which
  /// the view is empty, cannot scroll, or sits at its bottom; it pages on
  /// until the filter shows something new, the feed ends, or
  /// [maxEmptyFillPages] silent pages pause it ([BrowseState.morePaused]).
  Future<void> fillIfShort() async {
    if (!_canPage || state.morePaused) return;
    await _loadPage(resume: false, filling: true);
  }

  /// The screen reports the list fills the viewport and is not at its
  /// bottom — ends the burst; scrolling takes over from there.
  void stopFill() {
    if (state.filling) state = state.copyWith(filling: false);
  }

  Future<void> _loadPage({required bool resume, bool filling = false}) async {
    final seq = ++_fetchSeq;
    _paging = true;
    final next = state.page + 1;
    final previous = state.groups;
    final visibleBefore = visibleCount;
    final footprintBefore = _footprint(previous);
    state = state.copyWith(
      loadingMore: true,
      filling: filling || state.filling,
      morePaused: resume ? false : state.morePaused,
    );
    try {
      final batch = await _fetch(next);
      if (seq != _fetchSeq) {
        // A filter/mode change superseded this page — it owns the feed.
        state = state.copyWith(loadingMore: false);
        return;
      }
      // The merge is the largest per-page UI-isolate cost at depth — run
      // it off-thread (inline inside tests; see browse_merge_isolate.dart).
      final groups = await mergeGroupListsOffThread(previous, batch.groups);
      final failed = {...state.failedSources};
      failed.addAll(batch.failures.map((f) => f.sourceId));
      // The cards this page appended carry their stored type / tags /
      // intro BEFORE they paint: the merge hands back fresh objects, and
      // a card can only match a type/tag/status filter once its row is
      // on it (user report 2026-12-04 — scrolled-in cards past the
      // hydration window never matched a tag filter).
      await _hydrateAll(groups.sublist(previous.length));
      if (seq != _fetchSeq) {
        state = state.copyWith(loadingMore: false);
        return;
      }
      final end = batch.groups.isEmpty;
      // Paint what the stored rows already decide, THEN let the filter's
      // judge pass detail-fetch the cards no listing can answer (tags /
      // 18+ / status live only on the detail page). A card that passes
      // once its row lands pops in through the coalesced emission while
      // the footer keeps its indicator (`loadingMore` stays up).
      state = state.copyWith(
        groups: groups,
        failedSources: failed,
        page: next,
        endReached: end,
      );
      await _judgeLoaded();
      if (seq != _fetchSeq) return;
      // A non-empty batch that added no group and no member at all is a
      // STALL: some engines repeat their last page instead of ending, and
      // paging that forever is the same fetch storm under another name.
      final stalled = !end && _footprint(groups) == footprintBefore;
      if (visibleCount > visibleBefore) {
        _emptyFillPages = 0; // a hit restarts the burst
      } else {
        _emptyFillPages++;
      }
      final cap = state.filters.needsDetail
          ? maxEmptyDetailPages
          : maxEmptyFillPages;
      final burstDone = end || stalled || _emptyFillPages >= cap;
      final wasFilling = state.filling;
      state = state.copyWith(
        loadingMore: false,
        endReached: end,
        filling: wasFilling && !burstDone,
        morePaused: !end && (stalled || (wasFilling && burstDone)),
      );
      // Enrich the MERGED list, not the batch: mergeGroupLists returns
      // COPIES (existing groups re-wrapped with carried enrichment, new
      // groups re-built from ig.members) — mutating the batch's objects
      // updated nothing the list actually shows, so scrolled-in cards
      // never displayed their fetched intro/date (user report
      // 2026-11-01). Complete copies skip the sweep cheaply.
      _enrichInBackground(groups);
    } catch (_) {
      state = state.copyWith(
        loadingMore: false,
        filling: false,
        endReached: true,
      );
    } finally {
      _paging = false;
    }
  }

  /// The active filter's judge pass over the loaded cards — see
  /// `BrowseRepo.judgeForFilter`; a no-op for filters every listing can
  /// answer. Each judged card re-renders through the coalesced emission,
  /// so matches appear while the pass runs.
  Future<void> _judgeLoaded() async {
    if (!state.filters.needsDetail) return;
    await _repo.judgeForFilter(
      state.groups,
      state.filters,
      onCardDone: (done) async {
        await _repo.tightenDayLevelTile(done);
        _emitCardDoneSoon();
      },
    );
  }

  /// A filter that needs detail pages was just switched on: judge the
  /// cards already loaded right away instead of waiting for a scroll
  /// (later pages are judged as they land in [_loadPage]). `filling` keeps
  /// the indicator up and, with [_paging], blocks a parallel page; the
  /// screen's post-frame settle step resumes paging once this is done.
  Future<void> _judgeLoadedNow() async {
    // Nothing to judge: this runs after EVERY page (see
    // [_enrichInBackground]) and would otherwise raise `filling`, return
    // at once inside [_judgeLoaded], and lower it again — two full-list
    // emissions and a flash of the 2 px strip per page.
    if (!state.filters.needsDetail) return;
    if (_paging || _replaceInFlight != null || !mounted) return;
    _paging = true;
    state = state.copyWith(filling: true);
    try {
      await _judgeLoaded();
    } finally {
      _paging = false;
      if (mounted) state = state.copyWith(filling: false);
    }
  }

  /// Groups + members — "did this page add anything at all" (the stall
  /// rule in [_loadPage]).
  static int _footprint(List<SearchGroup> groups) {
    var n = 0;
    for (final g in groups) {
      n += g.members.length;
    }
    return n;
  }

  /// [BrowseRepo.enrichGroups] reads its first [BrowseRepo.hydrateWindow]
  /// groups only — one feed page is two to three windows wide, and cards
  /// past it never received their stored type/tags/intro, so a filter
  /// could not match them (user report 2026-12-04). Hydrates a whole list
  /// in window-sized chunks (five DB round-trips each, milliseconds).
  Future<void> _hydrateAll(List<SearchGroup> groups) async {
    final window = BrowseRepo.hydrateWindow;
    for (var i = 0; i < groups.length; i += window) {
      await _repo.enrichGroups(
        groups.sublist(i, math.min(i + window, groups.length)),
      );
    }
  }

  Future<void> _replace({required int page}) async {
    final seq = ++_fetchSeq;
    _replaceInFlight = seq;
    _emptyFillPages = 0;
    try {
      final result = await _fetch(page);
      if (seq != _fetchSeq) return; // superseded — a newer fetch owns state
      // A reader covers the Browse tab: hold the complete page until it
      // closes. Painting it off-stage rebuilds every card and starts
      // their cover loads in the middle of a chapter (ForegroundGuard,
      // 2026-12-06). Partials were dropped for the same reason (see
      // [_onPartial]); this emission is the one that must still land.
      await guard?.waitForBackground();
      if (seq != _fetchSeq) return;
      if (result.groups.isEmpty &&
          result.failures.isNotEmpty &&
          await _offlineFallback(seq)) {
        return;
      }
      // The fallback attempt may itself have been superseded (the double
      // ensureLoaded on mount) — its false return must NOT fall through
      // to a stale emission that clobbers the newer fetch's offline
      // state (observed on-device 2026-10-21).
      if (seq != _fetchSeq) return;
      // Hydrate the DB cache BEFORE first paint (user report 2026-11-01:
      // on filter toggles/refreshes known titles showed covers but no
      // intro until the background pass landed — the intro only exists
      // in the DB, unlike the cover which rides the listing). One local
      // read per card against a multi-second network fetch: invisible.
      // First paint of a COLD start still stays instant (partials emit
      // un-enriched; this final emission is the complete page).
      await _hydrateAll(result.groups);
      if (seq != _fetchSeq) return;
      state = state.copyWith(
        groups: result.groups,
        failedSources: {for (final f in result.failures) f.sourceId},
        loading: false,
        loadingMore: false,
        page: page,
        endReached: result.groups.isEmpty,
        offline: false,
        filling: false,
        morePaused: false,
      );
      _enrichInBackground(result.groups);
    } catch (_) {
      // Per-source errors never reach here (guarded in the repo); a total
      // failure (no sources at all) shows the empty state — or the
      // offline catalog when the DB has anything (2026-10-21).
      if (seq != _fetchSeq) return;
      if (!await _offlineFallback(seq)) {
        state = state.copyWith(
          loading: false,
          endReached: true,
          offline: false,
          filling: false,
          morePaused: false,
        );
      }
    } finally {
      // A newer replace owns the flag from its own start (it set the new
      // sequence); this one must not clear it on the way out.
      if (_replaceInFlight == seq) _replaceInFlight = null;
    }
  }

  /// Feed fallback for airplane mode / total network failure: show the
  /// visited series from the DB instead of a blank page. LATEST-mode
  /// only (search/genre are server-bound by nature).
  Future<bool> _offlineFallback(int seq) async {
    if (state.mode != BrowseMode.latest) return false;
    try {
      final cached = await _repo.cachedCatalog();
      if (kDebugMode) {
        debugPrint(
          'OFFLINE FB mode=latest cached=${cached.length} '
          'seq=$seq fetchSeq=$_fetchSeq',
        );
      }
      if (seq != _fetchSeq || cached.isEmpty) return false;
      state = state.copyWith(
        groups: cached,
        failedSources: const {},
        loading: false,
        loadingMore: false,
        endReached: true, // no pagination offline
        offline: true,
      );
      return true;
    } catch (_) {
      return false;
    }
  }

  /// DB enrichment (status/type/tags/last-update for materialized series)
  /// runs after the page renders and re-emits the SAME group list once it
  /// lands — the DB round-trips must never delay the listing itself.
  void _enrichInBackground(List<SearchGroup> groups) {
    if (groups.isEmpty) return;
    unawaited(() async {
      try {
        await _repo.enrichGroups(groups);
        if (mounted) state = state.copyWith();
        // The filter's judge pass runs BEFORE the generic backfill
        // (2026-12-04): under a tag / only-18+ / status filter the cards
        // no listing can answer are detail-fetched first, so matches
        // surface as early as possible. Both passes record a card the
        // moment they queue it (one shared ledger), so whatever this
        // queues the backfill below never fetches again. A page pipeline
        // in flight runs its own judge (indicator + burst accounting) —
        // this chain must never start a second one beside it.
        if (!_paging) await _judgeLoadedNow();
        // Cards the listing alone left incomplete (madara/bully tiles
        // carry no dates; some covers are dead/AVIF): backfill EVERY
        // undated card in the background (one detail fetch, persisted —
        // the newest chapter's stamp becomes the card date; the
        // cross-source probe stays budgeted). Each finished card is
        // re-enriched right away; the EMISSION is coalesced (see
        // [_emitCardDoneSoon]) so the finished card's date/cover pops in
        // without rebuilding the whole list once per card.
        await _repo.materializeIncompleteGroups(
          groups,
          onCardDone: (done) async {
            // A day-level tile first takes the time this fetch stored
            // for its chapter — a card's date is the FRESHEST of tile
            // and stored values (2026-12-07).
            await _repo.tightenDayLevelTile(done);
            await _repo.enrichGroups([done]);
            _emitCardDoneSoon();
          },
        );
        // The final pass covers whatever the window had not flushed yet.
        _cardEmit?.cancel();
        _cardEmit = null;
        await _repo.enrichGroups(groups);
        if (mounted) state = state.copyWith();
      } catch (_) {
        // enrichment/materialization is best-effort
      }
    }());
  }

  /// The user came back from a series opened off [g] (2026-12-07). The
  /// detail page stored that series' chapter times; a DAY-level tile on
  /// the card takes the one for its chapter now instead of at the next
  /// app start, and the stored row data (status, tags, count) refreshes.
  /// Best-effort; the group may be stale if the list was replaced
  /// meanwhile — then nothing visible changes.
  Future<void> cardVisited(SearchGroup g) async {
    try {
      await _repo.tightenDayLevelTile(g);
      await _repo.enrichGroups([g]);
      if (mounted) state = state.copyWith();
    } catch (_) {
      // best-effort — the next enrichment covers it
    }
  }

  /// How often the background backfill may re-emit the list. Six workers
  /// finish cards back to back, and every emission re-runs filter + sort
  /// over ALL groups plus each mounted card's LayoutBuilder/TextPainter
  /// pass — once per card that was a rebuild storm during the first minute
  /// of every feed (review 2026-11-30). The final pass in
  /// [_enrichInBackground] always emits, so nothing is left unpainted.
  static const _cardEmitWindow = Duration(milliseconds: 400);
  Timer? _cardEmit;

  void _emitCardDoneSoon() {
    _cardEmit ??= Timer(_cardEmitWindow, () {
      _cardEmit = null;
      if (mounted) state = state.copyWith();
    });
  }

  @override
  void dispose() {
    _cardEmit?.cancel();
    super.dispose();
  }

  /// Progressive first paint (2026-10-28): the repo emits the merged
  /// feed after EACH source lands; page-1 fetches show partial results
  /// immediately instead of waiting 10+ s for the slowest (WAF-ladder)
  /// host. Page-1 REPLACES only — a partial callback during loadMore
  /// replaced the WHOLE feed state with the new page's partial batch,
  /// deleting every previously loaded page (user report 2026-11-01:
  /// scroll on a single-site feed removed the previous titles).
  Future<void> Function(BrowsePage)? get _onPartial {
    final seq = _fetchSeq;
    return (partial) async {
      if (seq != _fetchSeq || !mounted) return;
      if (partial.groups.isEmpty) return;
      // A reader covers the screen: nothing to paint here, and each
      // partial rebuilds every card off-stage and starts its cover load
      // (ForegroundGuard, 2026-12-06). The complete page lands when the
      // reader closes (see [_replace]).
      if (guard?.active ?? false) return;
      // Hydrate BEFORE painting the partial (repo awaits this): fast
      // sources' cards then render with their cached intro/date instead
      // of popping it in later — or waiting for the slowest source's
      // final emission (user report 2026-11-01). Bulk enrich = ~4 DB
      // round-trips, milliseconds.
      await _hydrateAll(partial.groups);
      if (seq != _fetchSeq || !mounted) return;
      state = state.copyWith(
        groups: partial.groups,
        failedSources: {for (final f in partial.failures) f.sourceId},
        loading: false,
        offline: false,
      );
    };
  }

  Future<BrowsePage> _fetch(int page) {
    final only = _effectiveSourceIds;
    switch (state.mode) {
      case BrowseMode.search:
        return _repo.search(
          state.query,
          onlySourceIds: only,
          page: page,
          hideYaoi: _hideYaoiResolver(),
        );
      case BrowseMode.genre:
        final source = state.genreSourceId == null
            ? null
            : _repo.sourceById(state.genreSourceId!);
        final term = state.genreTerm;
        if (source == null || term == null) {
          return Future.value(const BrowsePage(groups: []));
        }
        return _repo.genre(source, term, page: page);
      case BrowseMode.latest:
        return _repo.latest(
          onlySourceIds: only,
          page: page,
          popular: state.feedPopular,
          hideYaoi: _hideYaoiResolver(),
          interleave: fairUndated,
          // Page-1 replaces only (see [_onPartial]) — scroll loads
          // append whole batches and must never emit partials.
          onPartial: page == 1 ? _onPartial : null,
        );
    }
  }
}

final browseControllerProvider =
    StateNotifierProvider<BrowseController, BrowseState>((ref) {
      final repo = ref.watch(browseRepoProvider);
      final settings = ref.read(settingsProvider);
  return BrowseController(
    repo,
    scopeSourceIds: {
      // The main feed/search never touch the 18+, mix or single-tab
      // sources — they live on their own tabs' controllers (user
      // requests 2026-10-19 + 2026-10-28 + 2026-12-03).
      for (final s in repo.sources)
        if (isNormalSource(s.id)) s.id,
    },
        initialFeedPopular: settings.getBool('browse_feed_popular', false),
        onFeedPopularChanged: (popular) => unawaited(
          ref
              .read(settingsProvider.notifier)
              .set('browse_feed_popular', popular ? '1' : '0'),
        ),
        guard: ref.watch(foregroundGuardProvider),
      );
    });

/// Doujin (18+) page — same repo, universe = the adult sources only.
final adultBrowseControllerProvider =
    StateNotifierProvider<BrowseController, BrowseState>(
      (ref) => BrowseController(
        ref.watch(browseRepoProvider),
        scopeSourceIds: adultSourceIds,
        initialFeedPopular: ref
            .read(settingsProvider)
            .getBool('browse_feed_popular', false),
        onFeedPopularChanged: (popular) => unawaited(
          ref
              .read(settingsProvider.notifier)
              .set('browse_feed_popular', popular ? '1' : '0'),
        ),
        guard: ref.watch(foregroundGuardProvider),
      ),
    );

/// Search Mix page (2026-10-28) — universe = the mix sources only
/// (mangary/whytoon: normal + 18+ mixed catalogs). Yaoi titles are
/// dropped while the setting allows (default on).
final mixBrowseControllerProvider =
    StateNotifierProvider<BrowseController, BrowseState>(
      (ref) => BrowseController(
        ref.watch(browseRepoProvider),
        scopeSourceIds: mixSourceIds,
        initialFeedPopular: ref
            .read(settingsProvider)
            .getBool('browse_feed_popular', false),
        hideYaoiResolver: () =>
            ref.read(settingsProvider).getBool('mix_hide_yaoi', true),
        onFeedPopularChanged: (popular) => unawaited(
          ref
              .read(settingsProvider.notifier)
              .set('browse_feed_popular', popular ? '1' : '0'),
        ),
        guard: ref.watch(foregroundGuardProvider),
      ),
    );

/// Scope → controller provider (BrowseScreen picks its provider by tab).
StateNotifierProvider<BrowseController, BrowseState>
browseControllerProviderFor(BrowseScope scope) {
  switch (scope) {
    case BrowseScope.main:
      return browseControllerProvider;
    case BrowseScope.mix:
      return mixBrowseControllerProvider;
    case BrowseScope.adult:
      return adultBrowseControllerProvider;
    case BrowseScope.webtoon:
      return webtoonBrowseControllerProvider;
    case BrowseScope.bookstore:
      return bookstoreBrowseControllerProvider;
  }
}
