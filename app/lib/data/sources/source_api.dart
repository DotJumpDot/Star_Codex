/// Source interface + wire models (Plan/04 §1). Adapters are dumb
/// translators — no caching, no DB. Repos orchestrate adapter →
/// normalize (07) → DB.
abstract class Source {
  String get id;
  String get name;
  String get baseUrl;
  String get referer;

  /// Referer sent with READER-page image requests (reader + downloads).
  /// Null sends no Referer at all. Defaults to [referer]; a source whose
  /// page CDN hotlink-bans the origin overrides it (1668manga:
  /// img.168toon.com 403s "error code: 1011" on legacy-path requests that
  /// carry any Referer — probed 2026-11-04; its cover CDN is unaffected).
  String? get imageReferer => referer;

  bool get supportsNovels; // only nekopost: true

  /// Search this source. Free-text, Thai or English.
  Future<List<SourceSeries>> search(String query, {int page = 1});

  /// Latest-updated series (browse home / updates).
  /// [popular] asks the source for its popular/all-time ordering when it
  /// supports one (madara-family archive `order=popular`). Sources
  /// without server-side popularity ignore it and return `update` order.
  Future<List<SourceSeries>> latest({int page = 1, bool popular = false});

  /// Full detail for a series URL: description, tags, type, status,
  /// alt titles, cover url, chapter list (ascending by number).
  Future<SourceSeriesDetail> detail(String sourceUrl);

  /// Ordered image URLs for one chapter URL. For novels: empty list +
  /// `novelText` instead.
  Future<ChapterPages> pages(String chapterUrl);

  /// True when the source's page image URLs are SIGNED and SHORT-LIVED
  /// (nekopost's CDN, 2026-11-01: `?verify=<unix>-<token>` links that
  /// 403 once lapsed — and the pre-rollout UNSIGNED links 403 outright,
  /// stranding every chapter whose URL list was cached before). The
  /// reader then re-fetches the page list on every open instead of
  /// trusting the cached `chapter_pages` rows.
  bool get pageUrlsExpire => false;

  /// Novel chapter body (nekopost only). Returns null for image sources.
  Future<String?> novelText(String chapterUrl);

  /// Genre list for the browse picker (Plan/08): display names + URL terms.
  /// [browseGenre] consumes the term — it is source-defined, never guessed.
  Future<List<SourceGenre>> genres();

  /// Series in one genre, filtered server-side, parse like listings.
  Future<List<SourceSeries>> browseGenre(String term, {int page = 1});

  /// Stamps from the homepage recent-updates grid, when the theme renders
  /// one server-side: the ONLY precise age signal in the ts family (their
  /// series pages carry date-only chapter rows, the archives none — probed
  /// 2026-10-22). Default: unsupported (empty). Best-effort — callers
  /// treat it as a hint, never a dependency.
  Future<List<SourceRecentStamp>> recentStamps() async => const [];
}

/// One recent-updates-grid entry: series title (+ series URL when the
/// grid links one directly, else '') and the absolute stamp parsed from
/// the grid's own relative label ("2 นาที", "6 ชั่วโมง"). Cover/chapter
/// ride along when the tile shows them so a listing can inject the entry
/// as a full feed item.
class SourceRecentStamp {
  const SourceRecentStamp(
    this.title,
    this.url,
    this.stampMs, {
    this.coverUrl,
    this.chapterCountHint,
    this.dayLevel = false,
  });

  final String title;
  final String url;
  final int stampMs;
  final String? coverUrl;
  final int? chapterCountHint;

  /// [SourceSeries.lastUpdatedIsDayLevel].
  final bool dayLevel;
}

/// One browsable genre of a source (Plan/08 §2 long-press picker).
class SourceGenre {
  const SourceGenre({required this.name, required this.term});

  final String name; // display, e.g. 'Action' or 'มังงะเกาหลี'
  final String term; // opaque term for browseGenre(), e.g. 'action'
}

class SourceSeries {
  const SourceSeries({
    required this.url,
    required this.title,
    this.coverUrl,
    this.chapterCountHint,
    this.type,
    this.lastUpdatedMs,
    this.lastUpdatedIsDayLevel = false,
    this.genres = const [],
    this.isAdult = false,
    this.isAi = false,
  });

  final String url;
  final String title;
  final String? coverUrl;
  final int? chapterCountHint;
  final String? type; // 'manga'|'manhwa'|'manhua'|null (from tile badge)

  /// Epoch ms of the newest known chapter WHEN the listing itself carries
  /// it (nekopost API, the ts/Madara grid labels, bully cards). A
  /// RELATIVE label is anchored at the fetch moment — the browse repo
  /// keeps those sticky (`feed_sticky.dart`), adapters never try to.
  final int? lastUpdatedMs;

  /// The listing shows nothing finer than a DAY for this stamp ("today",
  /// "3 days" — bully-manga): it is a first-sighting upper bound, not a
  /// time. A date already stored for the SAME chapter is then the tighter
  /// estimate and wins (`feed_sticky.dart`). Minute/hour labels are
  /// accurate enough to stand on their own.
  final bool lastUpdatedIsDayLevel;

  /// Genre names carried by the LISTING card itself (Toonary chips —
  /// "Yaoi - มังงะวาย"). Most sources don't put genres on cards; used by
  /// the Mix tab's yaoi filter before any detail fetch happened.
  final List<String> genres;

  /// The LISTING itself marks the title 18+ (kairew `is_age_18_plus`,
  /// readtoon `age_rating`, …) — user request 2026-12-03: the browse type
  /// chip then reads "Manhwa 18+" and the "hide 18+" filter drops it.
  /// Set ONLY when the site says so; never guessed from titles. A detail
  /// page's adult-ness reaches the card through stored tags instead
  /// (`adultMarkers` in browse_merge.dart).
  final bool isAdult;

  /// The LISTING comes from the site's AI section (nekopost's
  /// `project/list/ai`, user request 2026-12-03): the type chip reads
  /// "Novel AI" and the "hide AI" filter drops it. Detail-level AI flags
  /// reach the card through the stored "AI" tag.
  final bool isAi;

  /// The same tile with another stamp (the sticky-anchor pass).
  SourceSeries copyWith({int? lastUpdatedMs}) => SourceSeries(
        url: url,
        title: title,
        coverUrl: coverUrl,
        chapterCountHint: chapterCountHint,
        type: type,
        lastUpdatedMs: lastUpdatedMs ?? this.lastUpdatedMs,
        lastUpdatedIsDayLevel: lastUpdatedIsDayLevel,
        genres: genres,
        isAdult: isAdult,
        isAi: isAi,
      );
}

class SourceSeriesDetail {
  const SourceSeriesDetail({
    required this.title,
    this.altTitles = const [],
    this.description,
    this.tags = const [],
    this.type,
    this.status,
    this.coverUrl,
    required this.chapters,
  });

  final String title;
  final List<String> altTitles;
  final String? description;
  final List<String> tags;
  final String? type;
  final String? status; // normalized lowercase: 'ongoing'|'completed'
  final String? coverUrl;
  final List<SourceChapter> chapters; // ascending by number
}

class SourceChapter {
  const SourceChapter({
    required this.url,
    required this.title,
    required this.number,
    this.uploadedAt,
  });

  final String url;
  final String title;
  final double number;
  final int? uploadedAt;
}

class ChapterPages {
  const ChapterPages({required this.imageUrls});

  final List<String> imageUrls;
}

/// Typed source-layer exception (Plan/04 §6).
enum SourceErrorKind { network, cloudflare, notFound, parse, unknown }

/// True when the body is an actual Cloudflare challenge/block page, not a
/// normal page that merely embeds Cloudflare's benign JS-detect snippet
/// (`challenge-platform/scripts/jsd/main.js` ships inside ordinary pages —
/// hentaithai.net, live probe 2026-10-19 — so a bare marker match
/// false-positived every fetch there). Real challenge pages carry the
/// "Just a moment…" title, block pages the "Attention Required!" title,
/// and managed challenges an inline `_cf_chl_opt` bootstrap.
bool looksLikeCloudflarePage(String body) =>
    body.contains('Just a moment') ||
    body.contains('Attention Required') ||
    body.contains('_cf_chl_opt') ||
    body.contains('cf-browser-verification');

class SourceException implements Exception {
  const SourceException(this.sourceId, this.kind, {this.detail});

  factory SourceException.cloudflare(String sourceId) =>
      SourceException(sourceId, SourceErrorKind.cloudflare);

  final String sourceId;
  final SourceErrorKind kind;
  final String? detail;

  @override
  String toString() =>
      'SourceException($sourceId, $kind'
      '${detail != null ? ': $detail' : ''})';
}
