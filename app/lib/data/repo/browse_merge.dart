import '../../core/utils/title_match.dart';
import '../../core/utils/title_norm.dart';

/// Pure grouping/filter logic for browse (Plan/07 §2–§3, Plan/08 §3) —
/// no I/O, fully unit-testable. Orchestration lives in `browse_repo.dart`
/// (which re-exports this file).

/// One listing tile from one source — a wire item plus the source context
/// (referer for image fetches) the UI layer needs downstream.
class BrowseCandidate {
  const BrowseCandidate({
    required this.sourceId,
    required this.referer,
    required this.url,
    required this.title,
    this.coverUrl,
    this.chapterCountHint,
    this.type,
    this.lastUpdatedMs,
    this.dayLevel = false,
    this.isAdult = false,
    this.isAi = false,
    this.listingCountsPaid = false,
  });

  final String sourceId;
  final String referer;
  final String url;
  final String title;
  final String? coverUrl;
  final int? chapterCountHint;
  final String? type;
  final int? lastUpdatedMs;

  /// The listing stamp is only DAY-precise
  /// ([SourceSeries.lastUpdatedIsDayLevel]): a first-sighting estimate
  /// that a stored date for the same chapter may tighten
  /// (`browse_day_level.dart`).
  final bool dayLevel;

  /// The listing marked this title 18+ (see `SourceSeries.isAdult`).
  final bool isAdult;

  /// The listing came from the site's AI section (`SourceSeries.isAi`).
  final bool isAi;

  /// The site's listing count includes coin-locked chapters this app never
  /// lists (see `Source.listingChapterCountsPaid`).
  final bool listingCountsPaid;

  /// The same tile with another stamp (the stored-date pass).
  BrowseCandidate copyWith({int? lastUpdatedMs}) => BrowseCandidate(
        sourceId: sourceId,
        referer: referer,
        url: url,
        title: title,
        coverUrl: coverUrl,
        chapterCountHint: chapterCountHint,
        type: type,
        lastUpdatedMs: lastUpdatedMs ?? this.lastUpdatedMs,
        dayLevel: dayLevel,
        isAdult: isAdult,
        isAi: isAi,
        listingCountsPaid: listingCountsPaid,
      );

  /// Prepared lazily through the title cache — see [_candidateCache].
  TitleCandidate get candidate => _candidateCache(title);
}

/// The stored tag an AI project carries (nekopost detail sets it from
/// `aiLevel`, 2026-12-03). Exact, case-insensitive — "AI" is too short to
/// match as a substring inside ordinary words.
bool isAiTag(String tag) => tag.trim().toUpperCase() == 'AI';

/// Stored tags that mark a series adult (user request 2026-12-03: the
/// "hide 18+" filter and the "… 18+" type chip). Deliberately narrow —
/// a false "18+" on a normal title is worse than a missing one — and
/// matched case-insensitively against whole words/phrases. Thai sites
/// spell the marker "18+", "เฉพาะผู้ใหญ่" or "นิยาย 18+".
final RegExp adultMarkers = RegExp(
  r'(^|[^0-9])18\s*\+|adult|mature|smut|hentai|nsfw|r18|เฉพาะผู้ใหญ่',
  caseSensitive: false,
);

/// True when [tag] is an adult marker (see [adultMarkers]).
bool isAdultTag(String tag) => adultMarkers.hasMatch(tag);

/// Normalized-title cache for listing tiles. Grouping re-runs on every
/// feed emission: each incoming tile is compared with every existing
/// member and `annotateSimilar` with every pair, and the getter used to
/// build a fresh `TitleCandidate` (a three-regex normalization) on each
/// access — tens of thousands of re-normalizations of the same handful of
/// titles per pass (review 2026-11-30). Listings carry no alt titles, so
/// the raw title is the whole key. Bounded: cleared wholesale at the cap.
const _titleCandidateCap = 8192;
final _titleCandidates = <String, TitleCandidate>{};

TitleCandidate _candidateCache(String title) {
  if (_titleCandidates.length >= _titleCandidateCap) _titleCandidates.clear();
  return _titleCandidates[title] ??= TitleCandidate.fromRaw(title);
}

/// One merged result card (Plan/08): one real series, N source members.
class SearchGroup {
  SearchGroup(Iterable<BrowseCandidate> initial) : members = [...initial];

  final List<BrowseCandidate> members;

  /// Indices (into the page's group list) of groups in the "similar"
  /// 0.88–0.95 band — UI hint only, never merged (Plan/07 §2). Recomputed
  /// by [annotateSimilar] after every grouping pass.
  final List<int> similarTo = [];

  /// Enriched from a materialized series row (BrowseRepo._enrich) so the
  /// filter sheet can actually filter by status/type/tag and the card can
  /// show a last-update stamp. Nullable — listing-only series carry none.
  String? dbStatus;
  String? dbType;
  int? dbLastUpdatedMs;
  List<String> dbTags = const [];

  /// Series description from the materialized row — the browse card shows
  /// it in the leftover space under the chip row, as much as fits
  /// (user request 2026-10-22: short-title cards had a dead gap there).
  String? dbDescription;

  /// Row id of the materialized series this card enriched to (nullable —
  /// listing-only series have none). The browse card's cover joins the
  /// cover → detail flight only when this is known (`CoverHero`).
  int? dbSeriesId;

  /// Free chapter rows stored for the materialized series (detail fetch).
  /// Coin-shop listings count LOCKED chapters too, so the card prefers
  /// this count once known (user report 2026-12-03: pengi cards read
  /// "16 ตอน" while the readable list had 4).
  int? dbChapterCount;

  /// Cover from the materialized series' links (BrowseRepo.enrichGroups).
  /// Listing tiles can point at dead/AVIF files while a sibling site's
  /// cover works — after cross-probe links one, the card renders it from
  /// here even though the listing itself never had it.
  String? dbCoverUrl;
  String? dbCoverReferer;

  /// Max chapter hint across members; null when no source reports one.
  int? get chapterCount {
    final hints = members
        .map((m) => m.chapterCountHint)
        .whereType<int>()
        .toList(growable: false);
    final hint = hints.isEmpty ? null : hints.reduce(_max);
    // A coin-shop listing's count covers locked chapters we never show;
    // the stored chapter rows are free-only by construction (decision D),
    // so they win once a detail fetch has saved them.
    if (dbChapterCount != null && primary.listingCountsPaid) {
      return dbChapterCount;
    }
    return hint;
  }

  /// Card update stamp: the FRESHEST of the DB-enriched value and the
  /// listing-carried stamps. The DB used to win unconditionally, which
  /// shadowed a fresh nekopost listing stamp with a stale persisted date
  /// (user report 2026-10-22: site tiles said "16 ชั่วโมงที่แล้ว" while
  /// the card said 3–6 days). Madara/bully tiles carry no stamp at all,
  /// so for them this is still just the DB date.
  int? get lastUpdatedMs {
    int? best = dbLastUpdatedMs;
    for (final m in members) {
      final v = m.lastUpdatedMs;
      if (v != null && (best == null || v > best)) best = v;
    }
    return best;
  }

  /// True when the card is missing a usable date or cover from what the
  /// listing alone provided — such cards are candidates for background
  /// materialization (detail fetch + cross-probe, BrowseRepo).
  bool get needsMaterialization =>
      lastUpdatedMs == null ||
      !members.any((m) => (m.coverUrl ?? '').isNotEmpty);

  /// First non-null type in member (source sort) order.
  String? get type {
    for (final m in members) {
      if (m.type != null) return m.type;
    }
    return null;
  }

  /// Known-adult card (user request 2026-12-03): any member's listing flag,
  /// or a stored tag that matches [adultMarkers]. Unknown stays false —
  /// the chip is never guessed.
  bool get isAdult =>
      members.any((m) => m.isAdult) || dbTags.any(isAdultTag);

  /// Known-AI card (user request 2026-12-03): a member from the site's AI
  /// section, or the stored "AI" tag.
  bool get isAi => members.any((m) => m.isAi) || dbTags.any(isAiTag);

  /// Primary Source = most chapters, tie → member order (source sort order;
  /// listings carry no timestamps — see Plan/05 drift addendum).
  BrowseCandidate get primary {
    var best = members.first;
    for (final m in members.skip(1)) {
      if ((m.chapterCountHint ?? -1) > (best.chapterCountHint ?? -1)) {
        best = m;
      }
    }
    return best;
  }

  /// Display title: primary source's pick, but prefer a Thai-script title
  /// when both scripts exist (decision L5).
  String get displayTitle {
    var best = primary;
    for (final m in members) {
      if (hasThaiScript(m.title) && !hasThaiScript(best.title)) best = m;
    }
    return best.title;
  }
}

int _max(int a, int b) => a > b ? a : b;

/// One source failing inside a parallel fetch — browse NEVER blanks on a
/// single source error (Plan/08 §Behavior); the UI marks the chip instead.
class SourceFailure {
  const SourceFailure(this.sourceId, this.error);

  final String sourceId;
  final Object error;
}

class BrowsePage {
  const BrowsePage({required this.groups, this.failures = const []});

  final List<SearchGroup> groups;
  final List<SourceFailure> failures;
}

/// DB-enrichment fields survive group rebuilds: merges recreate every
/// existing group as a fresh object, and without this carry the enriched
/// date/type/tags/cover would VANISH from all earlier pages the moment
/// infinite-scroll merges the next page (2026-10-20).
void _carryEnrichment(SearchGroup dst, SearchGroup src) {
  dst.dbStatus = src.dbStatus;
  dst.dbType = src.dbType;
  dst.dbLastUpdatedMs = src.dbLastUpdatedMs;
  dst.dbTags = src.dbTags;
  dst.dbCoverUrl = src.dbCoverUrl;
  dst.dbCoverReferer = src.dbCoverReferer;
  dst.dbDescription = src.dbDescription;
  dst.dbSeriesId = src.dbSeriesId;
}

/// Merge [incoming] candidates into [existing] groups (Plan/07 §2):
/// duplicate (source,url) dropped; match by exact/alt/fuzzy against every
/// member; else a new group. Used both within one page and across latest-
/// feed pages. Similar-band pairs are annotated afterwards.
List<SearchGroup> mergeIntoGroups(
  List<SearchGroup> existing,
  Iterable<BrowseCandidate> incoming,
) {
  final groups = [for (final g in existing) SearchGroup(g.members)];
  for (var i = 0; i < existing.length; i++) {
    _carryEnrichment(groups[i], existing[i]);
  }
  for (final c in incoming) {
    if (groups.any(
      (g) => g.members.any((m) => m.sourceId == c.sourceId && m.url == c.url),
    )) {
      continue;
    }
    SearchGroup? target;
    for (final g in groups) {
      if (g.members.any((m) => mergeMatches(m.candidate, c.candidate))) {
        target = g;
        break;
      }
    }
    if (target == null) {
      groups.add(SearchGroup([c]));
    } else {
      target.members.add(c);
    }
  }
  annotateSimilar(groups);
  return groups;
}

/// Length pre-filter shared by the similar-band passes: with m ≤ |short|
/// matches, Jaro ≤ (2 + |short|/|long|)/3 and Winkler adds at most
/// 0.4·(1 − Jaro), so |short|/|long| < 0.4 caps the score below the
/// 0.88 band — such a pair can never be "similar".
bool _similarPair(TitleCandidate a, TitleCandidate b) {
  final na = a.norm.length;
  final nb = b.norm.length;
  if (na < nb ? na * 5 < nb * 2 : nb * 5 < na * 2) return false;
  return matchTitles(a, b) == TitleMatchKind.similar;
}

/// Mark group pairs whose primary titles land in the 0.88–0.95 similar
/// band (Plan/08 card: "คล้ายกับเรื่องอื่น?").
void annotateSimilar(List<SearchGroup> groups) {
  for (final g in groups) {
    g.similarTo.clear();
  }
  final primaries = [for (final g in groups) g.primary.candidate];
  for (var i = 0; i < groups.length; i++) {
    for (var j = i + 1; j < groups.length; j++) {
      if (_similarPair(primaries[i], primaries[j])) {
        groups[i].similarTo.add(j);
        groups[j].similarTo.add(i);
      }
    }
  }
}

/// Can two titles be a MERGE (exact / alt / fuzzy, [merges])? The same
/// table as [matchTitles] without the similar band, behind a TIGHTER
/// length bound: Jaro–Winkler ≤ 0.8 + 0.2·(|short|/|long|), so a pair
/// under 75% of the other's length can never reach the 0.95 merge band.
/// Feed merges compare every incoming card with every loaded one — this
/// is what keeps a deep list's page merge off the UI thread's critical
/// time (user report 2026-12-04, scroll lag).
bool mergeMatches(TitleCandidate a, TitleCandidate b) {
  final na = a.norm.length;
  final nb = b.norm.length;
  if (na < nb ? na * 4 < nb * 3 : nb * 4 < na * 3) return false;
  return merges(matchTitles(a, b));
}

/// Similar-band pass after a pagination merge — the relation of
/// [annotateSimilar], computed only for pairs the merge can have
/// changed: each appended group against every other, plus every old
/// group that gained a member (its primary — the compared title — may
/// have changed). Pairs inside the untouched prefix keep the annotation
/// the previous merge left on them. Redoing the whole O(n²) pass on
/// every page made each scroll page slower than the last — 3,000 cards
/// cost 6.5 s per page on the UI isolate in the test VM, four fifths of
/// a page merge's time (user report 2026-12-04).
void _annotateAppended(
  List<SearchGroup> groups,
  int reused,
  Set<int> dirty,
) {
  // Stale relations of the groups whose primary may have changed.
  for (final d in dirty) {
    groups[d].similarTo.clear();
    for (var i = 0; i < reused; i++) {
      groups[i].similarTo.remove(d);
    }
  }
  final primaries = [for (final g in groups) g.primary.candidate];
  for (var i = 0; i < groups.length; i++) {
    // First partner NOT already annotated against i by an earlier row.
    final from = i < reused ? (dirty.contains(i) ? 0 : reused) : i + 1;
    for (var j = from; j < groups.length; j++) {
      if (j == i) continue;
      if (_similarPair(primaries[i], primaries[j])) {
        groups[i].similarTo.add(j);
        groups[j].similarTo.add(i);
      }
    }
  }
}

/// Merge whole group lists (latest-feed pagination: page N+1's groups can
/// be the same series as page N's from another source).
List<SearchGroup> mergeGroupLists(
  List<SearchGroup> existing,
  List<SearchGroup> incoming,
) {
  final groups = [for (final g in existing) SearchGroup(g.members)];
  for (var i = 0; i < existing.length; i++) {
    _carryEnrichment(groups[i], existing[i]);
    // The untouched prefix keeps its index and (unless it gains a member
    // below) its members, so its similar-band relations stay valid.
    groups[i].similarTo.addAll(existing[i].similarTo);
  }
  final reused = groups.length;
  final dirty = <int>{};
  bool anyMatch(SearchGroup a, SearchGroup b) => a.members.any(
    (m) => b.members.any((n) => mergeMatches(m.candidate, n.candidate)),
  );
  for (final ig in incoming) {
    var target = -1;
    for (var gi = 0; gi < groups.length; gi++) {
      if (anyMatch(groups[gi], ig)) {
        target = gi;
        break;
      }
    }
    if (target < 0) {
      groups.add(SearchGroup(ig.members));
      continue;
    }
    for (final m in ig.members) {
      if (!groups[target].members.any(
        (x) => x.sourceId == m.sourceId && x.url == m.url,
      )) {
        groups[target].members.add(m);
      }
    }
    if (target < reused) dirty.add(target);
  }
  _annotateAppended(groups, reused, dirty);
  return groups;
}

/// View sort order for the browse/search list (user request 2026-10-20;
/// merged with the feed ordering 2026-10-21). Pure client-side ordering
/// of what already loaded — the listing itself keeps paging in source
/// order. [popular] is the exception: it requests the servers' own
/// popularity ordering (feed fetch param) and then does NOT re-sort
/// client-side, so that order shows through. "Popular" is only
/// honored by the ts archive; search ignores ordering params there.
enum BrowseSortOrder {
  latestUpdate,
  oldestUpdate,
  chaptersDesc,
  chaptersAsc,
  popular,
}

/// Session-only browse filters (Plan/08 §3) — NEVER written to settings;
/// defaults OFF per decision L1 (restart ⇒ defaults). Sort is the one
/// exception with a non-off default (L1 addendum, user request
/// 2026-10-20): the list opens on latest-update ordering.
class BrowseFilters {
  const BrowseFilters({
    this.types = const {},
    this.status,
    this.hideAdult = false,
    this.hideAi = false,
    this.onlyAdult = false,
    this.onlyAi = false,
    this.minChapters = 0,
    this.hideOneshot = false,
    this.tags = const {},
    this.sort = BrowseSortOrder.latestUpdate,
  });

  /// Allowed types; EMPTY = no type filter. A set since 2026-12-03 (user
  /// request: pick two or three of manga / manhwa / manhua / novel at
  /// once — it used to be a single choice).
  final Set<String> types;
  final String? status; // 'ongoing'|'completed'

  /// Drop cards known to be 18+ ([SearchGroup.isAdult]). Default OFF —
  /// adult titles simply show "… 18+" on their type chip.
  final bool hideAdult;

  /// Drop cards known to be AI ([SearchGroup.isAi]). Default OFF — they
  /// show "… AI" on the type chip.
  final bool hideAi;

  /// Keep ONLY cards known to be 18+ (user request 2026-12-04 — the
  /// opposite of [hideAdult]; the UI keeps the pair exclusive). Unknown
  /// cards are dropped: the filter is honest, never guessed.
  final bool onlyAdult;

  /// Keep ONLY cards known to be AI (opposite of [hideAi]).
  final bool onlyAi;
  final int minChapters; // 0 = off
  final bool hideOneshot;
  final Set<String> tags;
  final BrowseSortOrder sort;

  /// Any filter that can HIDE a card (everything but the sort order). An
  /// empty list under one of these reads "nothing matches", not "no
  /// results" — and it is what makes the screen auto-fill (2026-12-04).
  bool get hasConstraints =>
      types.isNotEmpty ||
      status != null ||
      hideAdult ||
      hideAi ||
      onlyAdult ||
      onlyAi ||
      minChapters > 0 ||
      hideOneshot ||
      tags.isNotEmpty;

  bool get isDefault => !hasConstraints && sort == BrowseSortOrder.latestUpdate;

  /// Judging a card may need its DETAIL page (see [needsDetailFor]): no
  /// main-feed listing carries tags, status or an adult flag, so under
  /// one of these filters a card without a stored row cannot be decided.
  /// A type filter only needs it for cards with no type badge.
  bool get needsDetail =>
      tags.isNotEmpty ||
      status != null ||
      onlyAdult ||
      onlyAi ||
      types.isNotEmpty;

  BrowseFilters copyWith({
    Set<String>? types,
    bool clearTypes = false,
    String? status,
    bool clearStatus = false,
    bool? hideAdult,
    bool? hideAi,
    bool? onlyAdult,
    bool? onlyAi,
    int? minChapters,
    bool? hideOneshot,
    Set<String>? tags,
    BrowseSortOrder? sort,
  }) => BrowseFilters(
    types: clearTypes ? const {} : (types ?? this.types),
    status: clearStatus ? null : (status ?? this.status),
    hideAdult: hideAdult ?? this.hideAdult,
    hideAi: hideAi ?? this.hideAi,
    onlyAdult: onlyAdult ?? this.onlyAdult,
    onlyAi: onlyAi ?? this.onlyAi,
    minChapters: minChapters ?? this.minChapters,
    hideOneshot: hideOneshot ?? this.hideOneshot,
    tags: tags ?? this.tags,
    sort: sort ?? this.sort,
  );
}

/// The part of [filters] a LISTING settles on its own — chapter hints,
/// a type the listing (or a stored row) names, a known-adult / known-AI
/// card. Failing here is final: no detail page can change it.
bool _passesListing(SearchGroup g, BrowseFilters f) {
  final chapters = g.chapterCount ?? 0;
  if (f.hideOneshot && chapters <= 1) return false;
  if (f.minChapters > 0 && chapters < f.minChapters) return false;
  final type = g.type ?? g.dbType;
  if (f.types.isNotEmpty && type != null && !f.types.contains(type)) {
    return false;
  }
  if (f.hideAdult && g.isAdult) return false;
  if (f.hideAi && g.isAi) return false;
  return true;
}

bool _passesFilter(SearchGroup g, BrowseFilters f) {
  if (!_passesListing(g, f)) return false;
  // Unknown type (no listing badge, never materialized) fails a type
  // filter — the same honesty rule as status/tags below.
  final type = g.type ?? g.dbType ?? '';
  if (f.types.isNotEmpty && !f.types.contains(type)) return false;
  // Only-filters (user request 2026-12-04): keep known matches,
  // drop unknown — never guess from titles.
  if (f.onlyAdult && !g.isAdult) return false;
  if (f.onlyAi && !g.isAi) return false;
  if (f.status != null && g.dbStatus != f.status) return false;
  if (f.tags.isNotEmpty && !f.tags.any((tag) => g.dbTags.contains(tag))) {
    return false;
  }
  return true;
}

/// A card the filter rejects that a DETAIL fetch could still make pass
/// (user report 2026-12-04: "show only 18+" + novel showed just the 5–6
/// cards that happened to have a stored row and never grew while
/// scrolling — no main-feed listing carries tags or an adult flag, so
/// every card without a row was rejected as unknown). True when the card
/// fails ONLY on signals that live on its detail page: tags / status /
/// adult / AI before any row exists, or a type filter on a card with no
/// type badge. A card the listing already rules out is never a
/// candidate — no fetch can flip it.
bool needsDetailFor(SearchGroup g, BrowseFilters f) {
  if (_passesFilter(g, f)) return false;
  if (!_passesListing(g, f)) return false;
  final noRow = g.dbSeriesId == null;
  if (noRow &&
      (f.tags.isNotEmpty || f.status != null || f.onlyAdult || f.onlyAi)) {
    return true;
  }
  return f.types.isNotEmpty && g.type == null && g.dbType == null;
}

/// Apply filters to grouped results. Status/tags (and type when a listing
/// carries none) come from the DB enrichment — they filter as soon as the
/// series row exists (visited detail / added to library), and stay honest
/// no-ops otherwise (Plan/08 §3). Under a filter that needs detail pages
/// ([BrowseFilters.needsDetail]) the feed judges its cards as they load
/// (`BrowseRepo.judgeForFilter`) so the row — and a match — can arrive.
List<SearchGroup> filterGroups(List<SearchGroup> groups, BrowseFilters f) =>
    groups.where((g) => _passesFilter(g, f)).toList(growable: false);

/// Sort the filtered view (user request 2026-10-20). STABLE by original
/// position — Dart's List.sort is not, and a re-sort on every enrichment
/// re-emit must not shuffle undated ties. Groups whose key is unknown
/// (no date yet / no chapter hint) sink to the bottom in BOTH directions
/// rather than claiming to be newest/oldest/most/fewest.
///
/// [undatedFollowNeighbours] (Bookstore feed, 2026-12-03) replaces that
/// sinking rule: kairew's listing carries no stamps at all, so every
/// kairew card would land under every dated card. An undated card then
/// takes the key of the nearest DATED card before it in feed order (the
/// first dated card for a leading run) — with the sources interleaved
/// round-robin that is the card of its own "round", so it sorts where it
/// was served. Ordering only: the card still shows no date.
List<SearchGroup> sortGroups(
  List<SearchGroup> groups,
  BrowseSortOrder order, {
  bool undatedFollowNeighbours = false,
}) {
  if (order == BrowseSortOrder.popular) {
    // Server ordering (feed fetch param): show it through untouched —
    // a client re-sort would erase the popularity order.
    return groups;
  }
  final positions = List<int>.generate(groups.length, (i) => i);
  final keys = [
    for (final g in groups) _sortKey(g, order),
  ];
  if (undatedFollowNeighbours) _borrowNeighbourKeys(keys);
  int compare(int a, int b) {
    final ka = keys[a];
    final kb = keys[b];
    if (ka == null && kb == null) return a.compareTo(b);
    if (ka == null) return 1;
    if (kb == null) return -1;
    final descending =
        order == BrowseSortOrder.latestUpdate ||
        order == BrowseSortOrder.chaptersDesc;
    final byValue = descending ? kb.compareTo(ka) : ka.compareTo(kb);
    return byValue != 0 ? byValue : a.compareTo(b);
  }

  positions.sort(compare);
  return [for (final i in positions) groups[i]];
}

/// In place: every null takes the previous non-null (see [sortGroups]).
void _borrowNeighbourKeys(List<int?> keys) {
  var last = keys.firstWhere((k) => k != null, orElse: () => null);
  for (var i = 0; i < keys.length; i++) {
    final k = keys[i];
    if (k != null) {
      last = k;
    } else if (last != null) {
      keys[i] = last;
    }
  }
}

int? _sortKey(SearchGroup g, BrowseSortOrder order) {
  switch (order) {
    case BrowseSortOrder.latestUpdate:
    case BrowseSortOrder.oldestUpdate:
      return g.lastUpdatedMs;
    case BrowseSortOrder.chaptersDesc:
    case BrowseSortOrder.chaptersAsc:
      return g.chapterCount;
    case BrowseSortOrder.popular:
      return null; // unreachable — sortGroups returns early for popular
  }
}

/// Type → origin mapping (decision L6). Novels get origin only from
/// nekopost metadata (Phase 8) — never guessed from titles.
String? originForType(String? type) {
  switch (type) {
    case 'manga':
      return 'japan';
    case 'manhwa':
      return 'korea';
    case 'manhua':
      return 'china';
    default:
      return null;
  }
}
