import 'dart:convert';

import '../../../core/net/net_exception.dart';
import '../../../core/net/safe_http.dart';
import '../source_api.dart';
import 'kairew_parse.dart';

/// Kairew's anonymous JSON/Inertia transport (spec
/// `Docs/Reseach/kairew.md`, probed 2026-12-03). Lives beside the adapter
/// so each file stays small; [KairewSource] owns the Source semantics.
///
/// Listing paging is offset-based behind an opaque `snapshot` token: page
/// 1 returns one, page ≥ 2 must echo it, and an expired token answers
/// HTTP 409 `SNAPSHOT_EXPIRED` — the site's own client restarts
/// pagination, and [list] does the same (one restart from page 1).
class KairewApi {
  KairewApi(this.http);

  final SafeHttp http;

  static const base = 'https://kairew.com';
  static const perPage = 28;
  static const _sourceId = 'kairew';

  String get referer => '$base/';

  /// Session snapshot for page ≥ 2. Short-lived (a token from an earlier
  /// request chain answers 409) — refreshed from every page-1 answer.
  String? _snapshot;

  /// Tag/category dictionary from the last listing response (every
  /// search/feed response carries `data.filters`).
  KairewFilters? dictionary;

  Future<Map<String, Object?>> list({
    required int page,
    String? query,
    Map<String, String> filters = const {},
    int perPage = KairewApi.perPage,
  }) async {
    if (page <= 1) {
      final data = await _requestList(
        page: 1,
        query: query,
        filters: filters,
        perPage: perPage,
      );
      _noteSnapshot(data);
      return data;
    }
    if (_snapshot == null) {
      await _refreshSnapshot(query: query, filters: filters, perPage: perPage);
    }
    try {
      final data = await _requestList(
        page: page,
        query: query,
        filters: filters,
        perPage: perPage,
        snapshot: _snapshot,
      );
      _noteSnapshot(data);
      return data;
    } on _SnapshotExpired {
      await _refreshSnapshot(query: query, filters: filters, perPage: perPage);
      final data = await _requestList(
        page: page,
        query: query,
        filters: filters,
        perPage: perPage,
        snapshot: _snapshot,
      );
      _noteSnapshot(data);
      return data;
    }
  }

  /// One cheap listing request (`per_page=1`) carries the whole
  /// `filters` dictionary.
  Future<KairewFilters> loadFilters() async {
    await list(page: 1, perPage: 1);
    final dict = dictionary;
    if (dict == null) {
      throw SourceException(
        _sourceId,
        SourceErrorKind.parse,
        detail: 'no filters dictionary in listing response',
      );
    }
    return dict;
  }

  /// `GET /api/books/{book}/search-episode?q=` — the COMPLETE episode
  /// list in one call (the documented `/episodes?page=N` ignores its
  /// `page` parameter and repeats the first 50 rows; probed 2026-12-03).
  Future<List<Object?>> episodes(int bookId) async {
    final uri = Uri.https(
      'kairew.com',
      '/api/books/$bookId/search-episode',
      {'q': ''},
    );
    final decoded = _decodeJson(await getBody(uri), uri);
    if (decoded is! List) {
      throw SourceException(
        _sourceId,
        SourceErrorKind.parse,
        detail: 'episode list is not an array',
      );
    }
    return decoded;
  }

  /// Any HTML/JSON shell (detail page, reader page, list API), with the
  /// Cloudflare challenge guard applied.
  Future<String> getBody(Uri uri) async {
    try {
      final body = await http.getHtml(uri, referer: referer);
      if (looksLikeCloudflarePage(body)) {
        throw SourceException.cloudflare(_sourceId);
      }
      return body;
    } on NetException catch (e) {
      throw _netError(e, uri);
    }
  }

  Future<void> _refreshSnapshot({
    String? query,
    Map<String, String> filters = const {},
    int perPage = KairewApi.perPage,
  }) async {
    final first = await _requestList(
      page: 1,
      query: query,
      filters: filters,
      perPage: perPage,
    );
    _noteSnapshot(first);
    if (_snapshot == null) {
      throw SourceException(
        _sourceId,
        SourceErrorKind.parse,
        detail: 'listing page 1 carried no snapshot',
      );
    }
  }

  void _noteSnapshot(Map<String, Object?> data) {
    final snapshot = data['snapshot'];
    if (snapshot is String && snapshot.isNotEmpty) _snapshot = snapshot;
    final dict = KairewFilters.from(data['filters']);
    if (dict != null) dictionary = dict;
  }

  Future<Map<String, Object?>> _requestList({
    required int page,
    String? query,
    Map<String, String> filters = const {},
    int perPage = KairewApi.perPage,
    String? snapshot,
  }) async {
    final uri = Uri.https('kairew.com', '/api/search/books/all', {
      'entity': 'book',
      'page': '$page',
      'per_page': '$perPage',
      'eighteen_mode': 'true',
      if (query != null && query.isNotEmpty) 'q': query,
      ...filters,
      'snapshot': ?snapshot,
    });
    Map<String, Object?> decoded;
    try {
      final raw = _decodeJson(await _getListBody(uri), uri);
      if (raw is! Map<String, Object?>) {
        throw SourceException(
          _sourceId,
          SourceErrorKind.parse,
          detail: 'listing payload is not an object',
        );
      }
      decoded = raw;
    } on _SnapshotExpired {
      // A 409 without a snapshot in flight is a plain server error — only
      // a page ≥ 2 request can be restarted.
      if (snapshot == null) {
        throw SourceException(
          _sourceId,
          SourceErrorKind.network,
          detail: 'HTTP 409 on listing $uri',
        );
      }
      rethrow;
    }
    final data = decoded['data'];
    if (data is! Map<String, Object?>) {
      if (decoded['code'] == 'SNAPSHOT_EXPIRED') {
        if (snapshot == null) {
          throw SourceException(
            _sourceId,
            SourceErrorKind.network,
            detail: 'SNAPSHOT_EXPIRED on page 1',
          );
        }
        throw const _SnapshotExpired();
      }
      throw SourceException(
        _sourceId,
        SourceErrorKind.parse,
        detail: 'listing has no data object',
      );
    }
    return data;
  }

  /// The listing lane converts its own 409 into the restart marker; every
  /// other request path keeps the plain net error.
  Future<String> _getListBody(Uri uri) async {
    try {
      final body = await http.getHtml(uri, referer: referer);
      if (looksLikeCloudflarePage(body)) {
        throw SourceException.cloudflare(_sourceId);
      }
      return body;
    } on NetException catch (e) {
      if (e.statusCode == 409) throw const _SnapshotExpired();
      throw _netError(e, uri);
    }
  }

  Object? _decodeJson(String body, Uri uri) {
    try {
      return jsonDecode(body);
    } on FormatException catch (e) {
      throw SourceException(
        _sourceId,
        SourceErrorKind.parse,
        detail: 'bad JSON from $uri: ${e.message}',
      );
    }
  }

  SourceException _netError(NetException e, Uri uri) {
    final status = e.statusCode;
    if (status == 403 || status == 429 || status == 503) {
      return SourceException.cloudflare(_sourceId);
    }
    if (status == 404) {
      return SourceException(
        _sourceId,
        SourceErrorKind.notFound,
        detail: '$uri',
      );
    }
    return SourceException(
      _sourceId,
      SourceErrorKind.network,
      detail: e.toString(),
    );
  }
}

/// 409 `SNAPSHOT_EXPIRED` marker — consumed by [KairewApi.list]'s restart.
class _SnapshotExpired implements Exception {
  const _SnapshotExpired();
}
