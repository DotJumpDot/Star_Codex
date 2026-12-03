import '../../../core/net/safe_http.dart';
import '../../../core/net/session_cookies.dart';
import '../source_api.dart';
import 'kairew_api.dart';
import 'kairew_parse.dart';

/// kairew.com — Thai webtoon + web-novel platform on Laravel + Inertia
/// (probed 2026-12-03, spec `Docs/Reseach/kairew.md`).
///
/// Everything the adapter needs is anonymous JSON or the Inertia
/// `data-page` payload of an HTML shell:
/// - **feed** = `GET /api/search/books/all?entity=book&page=N&per_page=28
///   &eighteen_mode=true&filter_special_list[]=update` — the site's own
///   "พึ่งอัปเดต" order (cartoons AND novels, adult catalog included;
///   the app splits 18+ locally). `popular` uses the same endpoint with
///   the `hit` section. Cards carry no timestamp, so `lastUpdatedMs` is
///   null and the item order is the only recency signal. Paging is
///   offset-based behind an opaque `snapshot` token (page ≥ 2 must echo
///   the token from page 1); an expired token answers HTTP 409
///   `SNAPSHOT_EXPIRED`, and [KairewApi.list] restarts once from page 1.
/// - **search** = the same endpoint with `q=` (substring match).
/// - **genres** = the site's `filters.tag_list` + `category_list`
///   dictionary, browsed with `filter_tag[]=` / `filter_category[]`
///   (both verified server-side 2026-12-03).
/// - **detail** = `GET /{type}/{writer}/{id}-{slug}` (the id resolves the
///   book; slug is decorative). Title/description/cover/tags come from
///   `props.book_data`; `book_status` is ABSENT there, so it is resolved
///   with one `q=<title>` search call that matches the card id (best
///   effort — null when the lookup misses).
/// - **chapters** = `GET /api/books/{id}/search-episode?q=` — one call,
///   the COMPLETE list ascending. (The spec's
///   `/api/books/{id}/episodes?page=N` was re-probed 2026-12-03: the
///   `page` parameter is ignored and every page returns the first 50
///   rows, so it cannot list long books; `search-episode?q=` returns all
///   170 rows of novel 2252.) FREE-vs-locked is `price_type`: only
///   `free` is kept — `follow` and `buy` are paywalled (decision D).
/// - **comic pages** = `GET /{type}/book/{book_id}/read/{episode_id}` →
///   `props.episode.episode_image[].space.path` (absolute
///   `image5.kairew.com` URLs, ordered by `order`). Locked episodes
///   render the `Member/Login` component instead (no `episode` prop).
/// - **novel text** = the same reader page's `props.episode.content`
///   (raw HTML) → plain paragraphs joined by `\n\n`.
/// - **images** — covers on `image5.kairew.com` need only a `Referer`
///   (verified 200), so `imageReferer` covers them. EPISODE images are
///   stricter: the host answers 403 "Forbidden" unless the request
///   carries the session cookie pair AND a grant created by loading the
///   reader page (spec §8; re-probed 2026-12-03 with Referer only →
///   403). The constructor enrolls the site in `SessionCookies`, so
///   `SafeHttp` keeps the pair every page GET sets and sends it to the
///   image host on the image pipeline's fetches too; `pages()` loading
///   the reader page right before them creates the grant.
class KairewSource implements Source {
  KairewSource(this.http) : _api = KairewApi(http) {
    SessionCookies.enable('kairew.com');
  }

  final SafeHttp http;
  final KairewApi _api;

  @override
  String get id => 'kairew';
  @override
  String get name => 'Kairew';
  @override
  String get baseUrl => KairewApi.base;
  @override
  String get referer => '${KairewApi.base}/';
  @override
  String? get imageReferer => referer;
  @override
  bool get supportsNovels => true;

  /// TRUE even though the URLs themselves never change: the reader-page
  /// GET inside `pages()` is what creates the image session grant. With
  /// cached page rows and a fresh process (empty cookie jar) the reader
  /// would otherwise skip `pages()`, send no cookies and get 403 on
  /// every image — so the list is re-resolved on every open, exactly
  /// like a signed-URL source.
  @override
  bool get pageUrlsExpire => true;

  @override
  Future<List<SourceSeries>> latest({
    int page = 1,
    bool popular = false,
  }) async {
    final data = await _api.list(
      page: page,
      filters: {'filter_special_list[]': popular ? 'hit' : 'update'},
    );
    return _seriesList(data);
  }

  @override
  Future<List<SourceSeries>> search(String query, {int page = 1}) async {
    final q = query.trim();
    if (q.isEmpty) return const [];
    return _seriesList(await _api.list(page: page, query: q));
  }

  @override
  Future<SourceSeriesDetail> detail(String sourceUrl) async {
    final urlId = kairewBookIdFromUrl(sourceUrl);
    if (urlId == null) {
      throw SourceException(
        id,
        SourceErrorKind.parse,
        detail: 'bad series url: $sourceUrl',
      );
    }
    final page = kairewInertiaPage(await _api.getBody(Uri.parse(sourceUrl)));
    final bookData = page?.props?['book_data'];
    if (page?.component != 'Member/Book/Index' ||
        bookData is! Map<String, Object?>) {
      throw SourceException(
        id,
        SourceErrorKind.notFound,
        detail: 'no book_data on $sourceUrl',
      );
    }
    final bookId = (bookData['id'] as num?)?.toInt() ?? urlId;
    final rawType = (bookData['type'] as String?)?.trim() ?? 'cartoon';
    final title = (bookData['name'] as String?)?.trim() ?? '';
    if (title.isEmpty) {
      throw SourceException(
        id,
        SourceErrorKind.parse,
        detail: 'empty title on $sourceUrl',
      );
    }

    final tags = <String>[
      for (final t in (bookData['tag_list'] as List? ?? const []))
        if (t is Map)
          if (t['value'] is String && (t['value'] as String).trim().isNotEmpty)
            (t['value'] as String).trim(),
    ];
    final category = bookData['category'];
    final categoryName =
        category is Map ? (category['value'] as String?)?.trim() : null;
    final categoryId = (bookData['category_id'] as num?)?.toInt();

    // The detail payload has no `book_status` (spec §6) — the card does.
    final card = await _cardLookup(bookId, title, rawType, categoryId);
    if (card.adult && !tags.contains('18+')) tags.add('18+');

    final chapters = kairewFreeChapters(
      await _api.episodes(bookId),
      type: rawType,
      bookId: bookId,
      base: KairewApi.base,
    );

    final alt = bookData['original'];
    final altName = alt is Map ? (alt['name'] as String?)?.trim() : null;
    final description = (bookData['description'] as String?)?.trim();
    final excerpt = (bookData['excerpt'] as String?)?.trim();
    final image = bookData['image'];
    final cover = image is Map ? (image['path'] as String?)?.trim() : null;

    return SourceSeriesDetail(
      title: title,
      altTitles: [
        if (altName != null && altName.isNotEmpty && altName != title) altName,
      ],
      description: (description != null && description.isNotEmpty)
          ? description
          : ((excerpt ?? '').isEmpty ? null : excerpt),
      tags: tags,
      type: kairewSeriesType(rawType, tags, category: categoryName),
      status: card.status,
      coverUrl: (cover == null || cover.isEmpty) ? null : cover,
      chapters: chapters,
    );
  }

  /// One `q=<title>` search call to recover the card-level `book_status`
  /// and adult flag the book page omits. Best effort: any failure keeps
  /// the detail page usable with a null status.
  Future<({String? status, bool adult})> _cardLookup(
    int bookId,
    String title,
    String rawType,
    int? categoryId,
  ) async {
    final q = title.split('|').first.trim();
    if (q.isEmpty) return (status: null, adult: false);
    try {
      final data = await _api.list(
        page: 1,
        query: q,
        filters: {
          'filter_book_type[]': rawType,
          if (categoryId != null) 'filter_category[]': '$categoryId',
        },
      );
      final items = data['items'];
      if (items is! List) return (status: null, adult: false);
      for (final raw in items) {
        if (raw is! Map<String, Object?>) continue;
        if ((raw['id'] as num?)?.toInt() != bookId) continue;
        return (
          status: _statusFor(raw['book_status'] as String?),
          adult: raw['is_age_18_plus'] == true,
        );
      }
    } on SourceException {
      // Status is a nicety, never a reason to fail the detail open.
    }
    return (status: null, adult: false);
  }

  @override
  Future<ChapterPages> pages(String chapterUrl) async {
    // Novels have no page images: the reader shows `novelText` instead.
    if (kairewIsNovelChapterUrl(chapterUrl)) {
      return const ChapterPages(imageUrls: []);
    }
    final page = kairewInertiaPage(await _api.getBody(Uri.parse(chapterUrl)));
    final episode = page?.props?['episode'];
    if (page?.component != 'Member/Book/Read' ||
        episode is! Map<String, Object?>) {
      // Locked episodes render the `Member/Login` component (spec §8).
      throw SourceException(
        id,
        SourceErrorKind.notFound,
        detail: 'chapter needs login/locked: $chapterUrl',
      );
    }
    if (episode['price_type'] != 'free') {
      throw SourceException(
        id,
        SourceErrorKind.notFound,
        detail: 'chapter is not free: $chapterUrl',
      );
    }
    final urls = kairewPageUrls(episode, base: KairewApi.base);
    if (urls.isEmpty) {
      throw SourceException(
        id,
        SourceErrorKind.parse,
        detail: 'no episode images on $chapterUrl',
      );
    }
    return ChapterPages(imageUrls: urls);
  }

  @override
  Future<String?> novelText(String chapterUrl) async {
    final page = kairewInertiaPage(await _api.getBody(Uri.parse(chapterUrl)));
    final episode = page?.props?['episode'];
    if (episode is! Map<String, Object?>) {
      throw SourceException(
        id,
        SourceErrorKind.notFound,
        detail: 'chapter needs login/locked: $chapterUrl',
      );
    }
    final html = episode['content'];
    if (html is! String || html.trim().isEmpty) return null;
    return kairewNovelParagraphs(html);
  }

  @override
  Future<List<SourceRecentStamp>> recentStamps() async => const [];

  /// The site's tag + category dictionary. The transport caches it per
  /// instance and refreshes it from every list response.
  @override
  Future<List<SourceGenre>> genres() async {
    final dict = _api.dictionary ?? await _api.loadFilters();
    return [
      for (final e in dict.tagNames.entries)
        SourceGenre(name: e.value, term: 'tag:${e.key}'),
      for (final c in dict.categories)
        SourceGenre(name: c.value, term: 'cat:${c.id}'),
    ];
  }

  /// Terms are `tag:<id>` / `cat:<id>` — the site's own server-side
  /// filters (`filter_tag[]` / `filter_category[]`, verified 2026-12-03).
  /// Unknown terms return empty (no guessed URLs).
  @override
  Future<List<SourceSeries>> browseGenre(String term, {int page = 1}) async {
    final colon = term.indexOf(':');
    if (colon <= 0) return const [];
    final kind = term.substring(0, colon);
    final value = term.substring(colon + 1).trim();
    if (value.isEmpty) return const [];
    final key = switch (kind) {
      'tag' => 'filter_tag[]',
      'cat' => 'filter_category[]',
      _ => null,
    };
    if (key == null) return const [];
    return _seriesList(await _api.list(page: page, filters: {key: value}));
  }

  List<SourceSeries> _seriesList(Map<String, Object?> data) {
    final items = data['items'];
    if (items is! List) {
      throw SourceException(
        id,
        SourceErrorKind.parse,
        detail: 'listing items is not an array',
      );
    }
    final tagNames = _api.dictionary?.tagNames ?? const <int, String>{};
    return [
      for (final raw in items)
        if (raw is Map<String, Object?>)
          ?kairewSeriesFromCard(raw, tagNames: tagNames, base: KairewApi.base),
    ];
  }

  static String? _statusFor(String? raw) => switch (raw?.trim()) {
    'ongoing' => 'ongoing',
    'finish' || 'finished' || 'completed' => 'completed',
    _ => null,
  };
}
