/// Per-site configs for the "Nuxtshop" platform family (pengi.co,
/// duckki.net — same Nuxt 3 + Pinia engine, probed 2026-12-03; see
/// nuxtshop_source.dart for the wire layout).
///
/// Both sites expose the same public JSON API under
/// `/api/frontend/project/…`; they differ in:
/// - catalog sets (pengi also has *_original works),
/// - pengi's `audience` request field ("adult" returns general + nsfw
///   mixed; duckki has no audience field at all),
/// - detail fetching (pengi SSRs the project into `__NUXT_DATA__`,
///   duckki answers `info-by-slug`).
enum NuxtshopDetailMode { nuxtPage, infoBySlug }

class NuxtshopCatalog {
  const NuxtshopCatalog(this.type, {this.isNovel = false});

  /// API `type` value: comic | novel | comic_original | novel_original.
  final String type;

  /// Novel catalogs open the text reader; comic catalogs the image reader.
  final bool isNovel;
}

class NuxtshopConfig {
  const NuxtshopConfig({
    required this.id,
    required this.name,
    required this.baseUrl,
    required this.catalogs,
    required this.genres,
    this.feedAudience,
    this.episodeAudience,
    this.detailMode = NuxtshopDetailMode.nuxtPage,
  });

  final String id;
  final String name;
  final String baseUrl;

  /// Catalogs merged into ONE browse/search feed (newest first).
  final List<NuxtshopCatalog> catalogs;

  /// Genre slugs observed in the sites' own card payloads. Neither site
  /// has a genre-list endpoint — the picker labels are rendered
  /// client-side and the slug mapping does not ship in the SSR HTML, so
  /// only the verified slug vocabulary is exposed (the research docs'
  /// §5 cards; two chips verified by their request bodies: pengi
  /// ยูริ → yuri, duckki กำลังภายใน / ยุทธภพ → murim).
  final List<String> genres;

  /// pengi: "adult" (general + nsfw mixed — NSFW stays visible, marked).
  /// duckki: null (the API has no audience field; nsfw:null = everything).
  final String? feedAudience;

  /// pengi's `episode/list` body carries `audience:"general"` (guest
  /// read); null omits the key (duckki).
  final String? episodeAudience;

  final NuxtshopDetailMode detailMode;

  static const pageSize = 15;

  Uri get searchUri => Uri.parse('$baseUrl/api/frontend/project/search');
  Uri get episodeListUri =>
      Uri.parse('$baseUrl/api/frontend/project/episode/list');
  Uri get infoBySlugUri =>
      Uri.parse('$baseUrl/api/frontend/project/info-by-slug');

  /// The catalogue/search body exactly as the sites send it (captured
  /// 2026-12-03). Feed requests (search == null) carry `nsfw:null` and
  /// `genre:null`; text search carries `genre:[]`; pengi carries
  /// `audience` in both.
  Map<String, Object?> searchBody({
    required String type,
    String? search,
    List<String>? genre,
    required int page,
  }) {
    final isFeed = search == null;
    return {
      if (feedAudience != null && isFeed) 'audience': feedAudience,
      'search': search,
      'sort': 'updated',
      if (feedAudience != null && !isFeed) 'audience': feedAudience,
      if (isFeed) 'nsfw': null,
      'status': null,
      'genre': genre ?? (isFeed ? null : const <String>[]),
      'type': type,
      'limit': pageSize,
      'page': page,
    };
  }

  /// `{"project_id": …, "audience":"general", "type":"info",
  /// "token":null}` (pengi) / the same without `audience` (duckki).
  Map<String, Object?> episodeBody(String projectId) => {
        'project_id': projectId,
        if (episodeAudience != null) 'audience': episodeAudience,
        'type': 'info',
        'token': null,
      };

  Map<String, Object?> infoBody(String username, String slug) => {
        'username': username,
        'slug': slug,
        'token': null,
      };
}

const nuxtshopConfigs = [
  NuxtshopConfig(
    id: 'pengi',
    name: 'Pengi',
    baseUrl: 'https://pengi.co',
    catalogs: [
      NuxtshopCatalog('comic'),
      NuxtshopCatalog('novel', isNovel: true),
      NuxtshopCatalog('comic_original'),
      NuxtshopCatalog('novel_original', isNovel: true),
    ],
    genres: [
      'shounen', 'shojo', 'seinen', 'josei', 'action', 'adventure', 'comedy',
      'drama', 'fantasy', 'romance', 'school', 'sports', 'supernatural',
      'psychological', 'historical', 'martial-arts', 'isekai', 'harem',
      'yuri', 'yaoi', 'mature', 'adult-fantasy', 'adult-harem',
      'adult-comedy', 'adult-romance', 'hardcore', 'uncensored', 'ahegao',
      'loli', 'gyaru', 'tan-girl', 'monster-girl', 'maid-cafe',
      'small-breasts', 'large-breasts', 'full-color',
      'demon-angel-vampire', 'family', 'sister', 'student',
      'older-younger-sister',
    ],
    feedAudience: 'adult',
    episodeAudience: 'general',
    detailMode: NuxtshopDetailMode.nuxtPage,
  ),
  NuxtshopConfig(
    id: 'duckki',
    name: 'Duckki',
    baseUrl: 'https://duckki.net',
    catalogs: [
      NuxtshopCatalog('comic'),
      NuxtshopCatalog('novel', isNovel: true),
    ],
    genres: [
      'shounen', 'shojo', 'seinen', 'josei', 'action', 'adventure', 'comedy',
      'drama', 'fantasy', 'romance', 'school', 'sports', 'supernatural',
      'psychological', 'historical', 'martial arts', 'murim', 'isekai',
      'regression', 'reincarnation', 'system', 'dungeon', 'hunter',
      'necromancer', 'revenge', 'villainess', 'harem', 'yuri', 'yaoi',
      'mature', 'hardcore', 'erotic', 'large-breasts', 'medium-breasts',
    ],
    detailMode: NuxtshopDetailMode.infoBySlug,
  ),
];
