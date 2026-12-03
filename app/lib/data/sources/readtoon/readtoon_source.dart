import 'dart:convert';

import '../../../core/net/net_exception.dart';
import '../../../core/net/safe_http.dart';
import '../../../core/net/session_cookies.dart';
import '../source_api.dart';
import 'readtoon_flight.dart';
import 'readtoon_reader.dart';

/// Adapter for ReadToon (https://readtoon.com, probed 2026-12-03).
///
/// The site is a Next.js App-Router app: catalog pages, series detail and
/// chapter metadata are server-rendered in the RSC flight payload, and
/// the comic reader runs a small public tRPC exchange. Everything below
/// is guest-accessible; a Cloudflare challenge for non-browser clients is
/// surfaced as [SourceErrorKind.cloudflare] so the app's WAF ladder can
/// retry on a higher tier.
///
/// - feed: `/discover/manga?page=N` + `/discover/novel?page=N` (18 rows
///   each, server-sorted `chapterAt desc`), merged and deduped by URL;
///   rows are snake_case, the type comes from the catalog, the update
///   stamp from `chapter_at`.
/// - search: the public `GET /api/trpc/content.list` query
///   (`sort:relevant`), one call per catalog, merged.
/// - genres: the discover page's embedded filter list (slug + Thai/English
///   name); browse = `/discover/<catalog>/genre/<slug>` for both catalogs,
///   same `chapterAt desc` order.
/// - detail: the flight `content` record of `/content/<slug>` (camelCase);
///   cover = `https://w.nobuild.pro` + `thumbnailUrl`.
/// - FREE vs LOCKED: chapters are free exactly when `isPaid == false`
///   (`price:"0"`); locked rows cost coins and are dropped from the
///   chapter list and never requested (decision D, PLAN_NOTES
///   2026-10-23). The listing's chapter hint likewise ignores paid rows.
/// - pages (comic): the chapter URL alone drives the reader exchange
///   (`chapter.getEncryptKey` → CryptoJS AES with the timestamp
///   passphrase → `chapter.decryptChapter` → AES with the per-chapter
///   key). Result: ordered absolute `https://wd.nobuild.pro/…` webp URLs.
/// - novels: the same exchange answers with `result.text` (HTML, one
///   `<p>` per paragraph) instead of an image list — the site renders it
///   into a client-built `div.prose`; `pages` returns empty there.
///
/// The 18+ catalog sits behind the site's guest age confirmation: it
/// answers `0 rows` until the request carries `rt_guest_mature=1` — the
/// cookie the banner sets when a visitor confirms "18+". The Bookstore
/// tab is an adult-inclusive universe by request, so the constructor
/// seeds that one cookie into `SessionCookies`; rows marked
/// `age_rating R` carry `isAdult` for the hide-18+ filter.
class ReadtoonSource implements Source {
  ReadtoonSource(this.http) {
    SessionCookies.enable(
      'readtoon.com',
      seed: const {'rt_guest_mature': '1'},
    );
  }

  final SafeHttp http;

  static const _base = 'https://readtoon.com';
  static const _searchLimit = 24;

  @override
  String get id => 'readtoon';
  @override
  String get name => 'ReadToon';
  @override
  String get baseUrl => _base;
  @override
  String get referer => '$_base/';
  @override
  String? get imageReferer => referer; // w./wd.nobuild.pro 403 without it
  @override
  bool get supportsNovels => true;

  /// Image URLs are permanent UUID paths on `wd.nobuild.pro` — no
  /// signature or expiry parameter (probed 2026-12-03).
  @override
  bool get pageUrlsExpire => false;

  // --- catalog --------------------------------------------------------------

  /// Feed = the two discover catalogs (each 18/page, newest chapter
  /// first). Merged, deduped by series URL, globally newest first. The
  /// discover listing exposes no popularity sort, so [popular] falls back
  /// to the same order.
  @override
  Future<List<SourceSeries>> latest({
    int page = 1,
    bool popular = false,
  }) async {
    final ok = <List<SourceSeries>>[];
    final errors = <SourceException>[];
    for (final catalog in const ['manga', 'novel']) {
      try {
        ok.add(await _listing(_discoverUri(catalog, page), catalog));
      } on SourceException catch (e) {
        errors.add(e);
      }
    }
    if (ok.isEmpty && errors.isNotEmpty) throw errors.first;
    return _mergeNewest(ok);
  }

  /// Search runs the site's public `content.list` query once per catalog
  /// (`limit` ≤ 24, relevance order kept within each catalog).
  @override
  Future<List<SourceSeries>> search(String query, {int page = 1}) async {
    final q = query.trim();
    if (q.isEmpty) return const [];
    final ok = <List<SourceSeries>>[];
    final errors = <SourceException>[];
    for (final catalog in const ['manga', 'novel']) {
      try {
        ok.add(await _search(q, catalog, page));
      } on SourceException catch (e) {
        errors.add(e);
      }
    }
    if (ok.isEmpty && errors.isNotEmpty) throw errors.first;
    final seen = <String>{};
    return [
      for (final list in ok)
        for (final s in list)
          if (seen.add(s.url)) s,
    ];
  }

  /// Genre browse runs both catalogs (novels have their own genre page)
  /// and merges; the site keeps `chapterAt desc` order server-side.
  @override
  Future<List<SourceSeries>> browseGenre(String term, {int page = 1}) async {
    final t = term.trim();
    if (t.isEmpty) return const [];
    final ok = <List<SourceSeries>>[];
    final errors = <SourceException>[];
    for (final catalog in const ['manga', 'novel']) {
      try {
        ok.add(await _listing(_genreUri(catalog, t, page), catalog));
      } on SourceException catch (e) {
        errors.add(e);
      }
    }
    if (ok.isEmpty && errors.isNotEmpty) throw errors.first;
    return _mergeNewest(ok);
  }

  /// The discover page's embedded filter list (both catalogs share it;
  /// display names are bilingual, e.g. "Yaoi มังงะวาย").
  @override
  Future<List<SourceGenre>> genres() async {
    final body = await _fetch(Uri.parse('$_base/discover/manga'));
    final list = parseReadtoonGenres(body);
    if (list.isEmpty) {
      throw SourceException(
        id,
        SourceErrorKind.parse,
        detail: 'no genre filter list in the discover flight',
      );
    }
    return list;
  }

  // --- detail / chapters ----------------------------------------------------

  @override
  Future<SourceSeriesDetail> detail(String sourceUrl) async {
    final body = await _fetch(Uri.parse(sourceUrl));
    final detail = parseReadtoonDetail(body, sourceUrl);
    if (detail == null) {
      throw SourceException(
        id,
        SourceErrorKind.parse,
        detail: 'no content record in the flight of $sourceUrl',
      );
    }
    return detail;
  }

  /// Chapter page images. The reader exchange answers with an image-path
  /// list for comics; a novel chapter returns `result.text` instead
  /// (empty [ChapterPages] here, text via [novelText]).
  @override
  Future<ChapterPages> pages(String chapterUrl) async {
    final ref = _chapterRef(chapterUrl);
    final payload = await decryptChapterPayload(
      http: http,
      referer: referer,
      slug: ref.slug,
      no: ref.no,
    );
    final result = payload['result'];
    if (result is! List) {
      if (result is Map<String, Object?> && result['text'] is String) {
        return const ChapterPages(imageUrls: []);
      }
      throw _parse('unexpected chapter payload for $chapterUrl');
    }
    final urls = readtoonPageUrls(payload);
    if (urls.isEmpty) {
      throw _parse('decrypted page list is empty for $chapterUrl');
    }
    return ChapterPages(imageUrls: urls);
  }

  /// Novel chapter text. The site's novel reader runs the SAME decrypt
  /// exchange and renders the payload's `result.text` (sanitized HTML,
  /// one `<p>` per paragraph) into its `div.prose` — the prose block is
  /// client-built, so parsing the raw chapter page cannot see it
  /// (live-probed 2026-12-03).
  @override
  Future<String?> novelText(String chapterUrl) async {
    final ref = _chapterRef(chapterUrl);
    final payload = await decryptChapterPayload(
      http: http,
      referer: referer,
      slug: ref.slug,
      no: ref.no,
    );
    final result = payload['result'];
    if (result is! Map<String, Object?> || result['text'] is! String) {
      return null;
    }
    return parseReadtoonNovelHtml(result['text'] as String);
  }

  @override
  Future<List<SourceRecentStamp>> recentStamps() async => const [];

  // --- request plumbing -----------------------------------------------------

  Future<String> _fetch(Uri uri) async {
    String body;
    try {
      body = await http.getHtml(uri, referer: referer);
    } on NetException catch (e) {
      throw readtoonHttpError(e, uri);
    }
    if (looksLikeCloudflarePage(body)) throw SourceException.cloudflare(id);
    return body;
  }

  static SourceException _parse(String detail) =>
      SourceException('readtoon', SourceErrorKind.parse, detail: detail);

  Future<List<SourceSeries>> _listing(Uri uri, String catalog) async {
    final body = await _fetch(uri);
    if (readtoonListingProps(body) == null) {
      throw _parse('no listing flight row at $uri');
    }
    return parseReadtoonListing(body, catalog: catalog);
  }

  Future<List<SourceSeries>> _search(
      String query, String catalog, int page) async {
    final input = jsonEncode({
      'json': {
        'q': query,
        'sort': 'relevant',
        'limit': _searchLimit,
        'page': page,
        'order': 'desc',
        'contentType': catalog,
      },
    });
    final uri = Uri.parse('$_base/api/trpc/content.list')
        .replace(queryParameters: {'input': input});
    final body = await _fetch(uri);
    final payload = readtoonTrpcJson(body);
    if (payload is! Map<String, Object?> || payload['content'] is! List) {
      throw _parse('unexpected content.list payload at $uri');
    }
    final rows = <SourceSeries>[];
    final type = catalog == 'novel' ? 'novel' : 'manhwa';
    for (final raw in payload['content'] as List<Object?>) {
      if (raw is! Map<String, Object?>) continue;
      final slug = (raw['slug'] as String?)?.trim() ?? '';
      final title = (raw['title'] as String?)?.trim() ?? '';
      if (slug.isEmpty || title.isEmpty) continue;
      final attrs = readtoonAttributes(raw['attributes']);
      rows.add(SourceSeries(
        url: '$_base/content/$slug',
        title: title,
        coverUrl: readtoonCdnUrl(raw['thumbnail_url']),
        chapterCountHint: readtoonChapterHint(raw['chapters']),
        type: type,
        lastUpdatedMs: readtoonIsoToMs(raw['chapter_at']),
        genres: readtoonGenreNames(raw['genres']),
        isAdult: attrs['age_rating'] == 'R',
      ));
    }
    return rows;
  }

  /// `page 1` is the bare discover URL; page 2+ appends `?page=N`.
  Uri _discoverUri(String catalog, int page) => Uri.parse(
      '$_base/discover/$catalog${page > 1 ? '?page=$page' : ''}');

  Uri _genreUri(String catalog, String term, int page) => Uri.parse(
      '$_base/discover/$catalog/genre/${Uri.encodeComponent(term)}'
      '${page > 1 ? '?page=$page' : ''}');

  static List<SourceSeries> _mergeNewest(List<List<SourceSeries>> lists) {
    final seen = <String>{};
    final merged = <SourceSeries>[
      for (final list in lists)
        for (final s in list)
          if (seen.add(s.url)) s,
    ];
    merged.sort((a, b) {
      final c = (b.lastUpdatedMs ?? 0).compareTo(a.lastUpdatedMs ?? 0);
      return c != 0 ? c : a.url.compareTo(b.url);
    });
    return merged;
  }

  ({String slug, double no}) _chapterRef(String chapterUrl) {
    final segs = Uri.tryParse(chapterUrl)?.pathSegments ?? const <String>[];
    final i = segs.indexOf('content');
    final slug = i >= 0 && i + 1 < segs.length ? segs[i + 1] : '';
    final no = i >= 0 && i + 2 < segs.length
        ? double.tryParse(segs[i + 2])
        : null;
    if (slug.isEmpty || no == null) {
      throw _parse('bad chapter url: $chapterUrl');
    }
    return (slug: slug, no: no);
  }
}
