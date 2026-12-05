import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:dio/io.dart';

import 'dns_fallback.dart';
import 'net_exception.dart';
import 'rate_limiter.dart';
import 'session_cookies.dart';
import 'waf_gate.dart';

/// Injectable transport for tests (a local mock server would violate the
/// loopback rule, so retries are tested through a fake fetcher instead).
typedef SafeHttpFetcher = Future<Response<List<int>>> Function(
    Uri uri, Options options);

/// Injectable backoff sleep for tests.
typedef SafeHttpDelay = Future<void> Function(Duration d);

/// A fetched page: UTF-8 body plus the response headers (lowercased
/// keys, repeated headers comma-joined). Only [SafeHttp.getHtmlPage]
/// returns it.
class SafeHtmlPage {
  SafeHtmlPage({required this.body, required this.headers, this.uri});

  final String body;
  final Map<String, String> headers;

  /// Where the request ENDED after redirects: a lane that follows them
  /// itself (the WebView) reports it in the `x-final-url` header, every
  /// other lane leaves the last hop to [SafeHttp]. A search that lands
  /// somewhere else was not answered (nano-manga 301s a no-match search
  /// to its homepage, 2026-12-06) — adapters compare this with the URL
  /// they asked for.
  final Uri? uri;
}

/// The ONLY network door in the app (Plan/04 §2 — hard security rule).
///
/// Order of enforcement:
///  1. scheme must be http/https
///  2. host must not resolve to local/private/metadata ranges
///  3. default desktop-Chrome headers
///  4. redirects are followed manually, re-validating every hop
///  5. timeouts 15 s connect / 30 s receive; bodies capped at 50 MB
///
/// Exposes exactly `getHtml`, `getBytes` and `postJson`. Nothing else in
/// the app may construct a Dio/HttpClient (checked in the Phase 3 DoD
/// grep). `postJson` exists for the Nekopost API (Plan/06): same scheme +
/// host validation, rate limiter and retry policy as every GET.
class SafeHttp {
  SafeHttp(
      {RateLimiter? rateLimiter,
      SafeHttpFetcher? fetcher,
      SafeHttpDelay? delay,
      WafGate? gate,
      DnsFallback? dns})
      : _rateLimiter = rateLimiter ?? RateLimiter(),
        // ignore: prefer_initializing_formals — private fields
        _fetcher = fetcher,
        // ignore: prefer_initializing_formals — private field
        _gate = gate,
        // DoH fallback (2026-11-07): Thai ISPs NXDOMAIN-block manga
        // hosts at the resolver — slow-manga.net — so the direct lane
        // connects by DoH-resolved IP, TLS presenting the real hostname.
        _dns = dns ?? DnsFallback(),
        _delay = delay ?? ((d) => Future<void>.delayed(d)) {
    _dio = Dio(BaseOptions(
      connectTimeout: const Duration(seconds: 15),
      receiveTimeout: const Duration(seconds: 30),
      followRedirects: false, // hops validated manually in _run
      maxRedirects: 8,
      headers: {
        'User-Agent': wafBrowserUserAgent,
        'Accept-Language': 'th,en;q=0.8',
      },
      validateStatus: (status) => status != null && status < 400,
    ));
    // The factory replaces dart's own connect for EVERY request (only
    // way to install one) — the no-DoH path replicates the default
    // exactly: TLS connect with the hostname (no badCert/keyLog hooks
    // exist anywhere in the app, so the replica is exact).
    (_dio.httpClientAdapter as IOHttpClientAdapter).createHttpClient =
        () {
      final client = HttpClient();
      client.connectionFactory = (url, proxyHost, proxyPort) =>
          _connectWithDoh(url, proxyHost, proxyPort, _dns);
      return client;
    };
    // Default transport: Dio with `options:` as a NAMED arg (a bare
    // `_dio.getUri` tear-off would misbind it positionally). POST bodies
    // ride in `options.extra['safe_http_body']` (Options has no data
    // field) and go out through dio.post.
    _fetch = _fetcher ??
        (uri, options) async {
          if ((options.method ?? 'GET') == 'POST') {
            return _dio.post<List<int>>(
              uri.toString(),
              data: options.extra?['safe_http_body'],
              options: Options(
                responseType: options.responseType,
                headers: options.headers,
                contentType: options.contentType,
                validateStatus: options.validateStatus,
              ),
            );
          }
          return _dio.getUri<List<int>>(uri, options: options);
        };
  }

  /// Injectable transport for tests (a local mock server would violate the
  /// loopback rule, so retries are tested through a fake fetcher instead).
  late final Dio _dio;
  final RateLimiter _rateLimiter;
  final SafeHttpFetcher? _fetcher;
  final SafeHttpDelay _delay;
  late final SafeHttpFetcher _fetch;

  /// WAF ladder (2026-10-23): null in tests → direct-lane-only behavior.
  final WafGate? _gate;

  /// DoH fallback for resolver-blocked hosts (see [DnsFallback]).
  final DnsFallback _dns;

  static const maxBodyBytes = 50 * 1024 * 1024;

  Future<String> getHtml(Uri uri, {String? referer}) async {
    final page = await getHtmlPage(uri, referer: referer);
    return page.body;
  }

  /// GET a page's RENDERED HTML through the WebView: the challenge is
  /// solved and the SPA hydrates before the document is read. Needed for
  /// client-rendered pages whose raw HTTP body is an empty app shell —
  /// pengi/duckki readers (2026-12-04): their page images/text only exist
  /// in the hydrated DOM, so every chapter read used to fail with "no
  /// reader content". [readySelector] names the content that must have
  /// painted. Host validation matches every other request; a gate
  /// without a WebView (tests/desktop) throws.
  Future<String> getRenderedHtml(
    Uri uri, {
    String? referer,
    required String readySelector,
  }) async {
    await _validate(uri);
    final webview = _gate?.webview;
    if (webview == null) {
      throw NetException('webview unavailable', uri: uri);
    }
    final release = await _rateLimiter.acquire(uri.host);
    try {
      final page = await webview.fetchRenderedHtml(
        uri,
        readySelector: readySelector,
      );
      return utf8.decode(page.body, allowMalformed: true);
    } on NetException {
      rethrow;
    } catch (e) {
      throw NetException('rendered fetch failed: $e', uri: uri);
    } finally {
      release();
    }
  }

  /// GET returning the body PLUS the response headers. The homepage
  /// recent-grids anchor their relative time labels at the page's
  /// cache-generation time, which only the headers carry (PLAN_NOTES
  /// 2026-10-23: WP Fastest Cache + the Cloudflare edge serve fin/up's
  /// homepages ~a day old — a "24 วินาที" in that copy is 24 s before
  /// generation, not before the fetch).
  Future<SafeHtmlPage> getHtmlPage(Uri uri, {String? referer}) async {
    final hop = await _loopFull(uri, referer: referer);
    // A lane that followed the redirects itself says so through this
    // header (`Uri.tryParse('')` is an EMPTY Uri, not null — check first).
    final laneUrl = hop.headers['x-final-url'];
    final finalUri = laneUrl == null || laneUrl.isEmpty
        ? hop.uri
        : (Uri.tryParse(laneUrl) ?? hop.uri);
    // UTF-8 — the sites are UTF-8; Latin-1 here would mojibake all Thai
    // text (titles, tags, chapter labels, dates).
    return SafeHtmlPage(
      body: utf8.decode(hop.bytes, allowMalformed: true),
      headers: hop.headers,
      uri: finalUri,
    );
  }

  /// JSON-body POST (Plan/06 nekopost API). Validated + rate-limited +
  /// retried exactly like GET; read-only endpoints, so retrying a 5xx is
  /// safe.
  Future<Uint8List> postJson(Uri uri, Map<String, Object?> body,
      {String? referer}) async {
    return (await _loopFull(uri,
            referer: referer,
            method: 'POST',
            data: body,
            // Explicit: the lane handoff picks the in-page fetch tier for
            // JSON bodies (SafeHttp's own default only applies in
            // _withRetries).
            contentType: 'application/json'))
        .bytes;
  }

  /// Form-urlencoded POST (niceoppai's `manga_list/search/` endpoint,
  /// 2026-11-03: the theme reads `$_POST` only — every GET variant renders
  /// "Search result of ''"). Same validation / rate limit / retry ladder
  /// as every other request. A Cloudflare-shaped failure escalates the
  /// host and retries the POST on the cronet lane (real Chrome TLS); the
  /// webview tier is GET-only, so a challenge there surfaces the 403.
  Future<Uint8List> postForm(Uri uri, Map<String, String> fields,
      {String? referer}) async {
    final body = Uri(queryParameters: fields).query;
    return (await _loopFull(uri,
            referer: referer,
            method: 'POST',
            data: body,
            contentType: 'application/x-www-form-urlencoded'))
        .bytes;
  }

  /// GET binary data. [image] marks every binary GET in the app — it puts
  /// the request on the host's IMAGE queue (its own gate and the image
  /// pacing rule; see [RateLimiter.acquire]).
  Future<Uint8List> getBytes(
    Uri uri, {
    String? referer,
    bool image = false,
  }) async {
    return (await _loopFull(uri, referer: referer, image: image)).bytes;
  }

  Future<({Uint8List bytes, Map<String, String> headers, Uri uri})> _loopFull(
      Uri uri,
      {String? referer,
      String method = 'GET',
      Object? data,
      String? contentType,
      bool image = false}) async {
    // An EMPTY referer string never reaches the wire as a bare
    // `Referer:` header: 1668manga's page CDN (img.168toon.com) 403s
    // "error code: 1011" on any request whose headers include a Referer,
    // and an empty-valued header still counts as present (2026-11-04).
    if (referer != null && referer.isEmpty) referer = null;
    var current = uri;
    for (var hop = 0; hop <= 8; hop++) {
      final response = await _run(current,
          referer: referer,
          method: method,
          data: data,
          contentType: contentType,
          image: image);
      final status = response.statusCode ?? 0;
      if (status >= 300 && status < 400) {
        final location = response.headers.value(HttpHeaders.locationHeader);
        if (location == null) {
          throw NetException('redirect without Location', uri: current);
        }
        current = current.resolve(location);
        continue;
      }
      final payload = response.data;
      if (payload is! List<int>) {
        throw NetException('unexpected body type', uri: current);
      }
      if (payload.length > maxBodyBytes) {
        throw NetException('body exceeds 50 MB cap', uri: uri);
      }
      return (
        bytes: Uint8List.fromList(payload),
        headers: {
          // Lowercased so readers can look up case-insensitively (the
          // wire case differs per hop); repeated headers comma-join.
          for (final e in response.headers.map.entries)
            if (e.value.isNotEmpty) e.key.toLowerCase(): e.value.join(', '),
        },
        uri: current,
      );
    }
    throw NetException('too many redirects', uri: uri);
  }

  Future<Response<List<int>>> _run(Uri uri,
      {String? referer,
      String method = 'GET',
      Object? data,
      String? contentType,
      bool image = false}) async {
    await _validate(uri);
    final release = await _rateLimiter.acquire(uri.host, image: image);
    try {
      // WAF ladder: gate-less instances (tests) always take the direct
      // Dio lane. GETs on a lane the gate learned for this host go
      // straight there; so do POSTs on a learned CRONET lane (the engine
      // carries method+body) or WEBVIEW lane (relay-carry below — a
      // direct/dio POST against a host that already needed the webview
      // tier is guaranteed to be challenged, niceoppai search
      // 2026-11-04).
      final lane = _gate?.laneFor(uri.host) ?? WafLane.direct;
      if (lane != WafLane.direct) {
        return await _laneFetch(uri,
            referer: referer,
            method: method,
            body: data,
            contentType: contentType);
      }
      try {
        return await _withRetries(uri,
            referer: referer, method: method, data: data, contentType: contentType);
      } on _CloudflareBlock catch (e) {
        final next = _gate?.laneFor(uri.host) ?? WafLane.direct;
        // A POST challenged on the direct lane retries on cronet (Chrome
        // TLS passes fingerprint checks curl/Dart fail) and, if cronet is
        // challenged too, as a real WebView form post — Cloudflare now
        // challenges POSTs from every non-browser client on niceoppai
        // (2026-11-04).
        if (next == WafLane.direct) {
          throw NetException('HTTP ${e.statusCode}',
              uri: uri, statusCode: e.statusCode);
        }
        return await _laneFetch(uri,
            referer: referer,
            method: method,
            body: data,
            contentType: contentType);
      }
    } finally {
      release();
    }
  }

  /// Fetch through a learned WAF lane (cronet or webview). 3xx responses
  /// are returned unwrapped so `_loop` follows + re-validates every hop
  /// exactly as on the direct lane. A Cloudflare-shaped failure promotes
  /// the host one tier; exhausting the ladder throws. POSTs ride cronet
  /// on the cronet tier; on the webview tier they ride the relayed cronet
  /// fetch and, when that is challenged, a real WebView form post (the
  /// only client shape some zones trust for POSTs — niceoppai search,
  /// 2026-11-04).
  Future<Response<List<int>>> _laneFetch(Uri uri,
      {String? referer,
      String method = 'GET',
      Object? body,
      String? contentType}) async {
    final gate = _gate!;
    var lane = gate.laneFor(uri.host);
    while (true) {
      if (lane == WafLane.cronet && gate.cronet == null) {
        // The engine failed its lazy init after the lane was learned.
        final next = gate.escalate(uri.host);
        if (next == null) {
          throw NetException('cronet engine unavailable',
              uri: uri, statusCode: 403);
        }
        lane = next;
        continue;
      }
      final extra = <String, String>{
        'referer': ?referer,
        'content-type': ?contentType,
      };
      // The cronet/webview lanes carry String bodies only. dio encodes a
      // JSON POST's Map itself; here it is encoded the same way — before
      // 2026-12-03 a challenged JSON POST (pengi/duckki/chaply search)
      // would have been re-sent WITHOUT its body.
      final text = switch (body) {
        String() => body,
        Map<String, Object?>() || List<Object?>() => jsonEncode(body),
        _ => null,
      };
      // Enrolled sites (SessionCookies): the anonymous session pair goes
      // out on this lane too, next to a relayed clearance cookie.
      final session = SessionCookies.headerFor(uri.host);
      LaneResponse r;
      if (lane == WafLane.cronet) {
        r = await gate.cronet!.fetch(uri,
            extraHeaders: {...extra, 'cookie': ?session},
            method: method,
            body: text);
      } else {
        // WebView tier: byte traffic rides cronet at native speed with
        // the relayed clearance cookie + WebView UA; a Cloudflare-shaped
        // answer falls back to fetching the document inside the WebView
        // (which also re-solves an expired challenge). POSTs fall back to
        // a real WebView form post the same way.
        final relay = await gate.webview!.relayHeadersFor(uri);
        final cookie = [
          ?relay['cookie'],
          ?session,
        ].join('; ');
        final cronet = gate.cronet;
        if (cronet != null) {
          r = await cronet.fetch(uri,
              extraHeaders: {
                ...relay,
                ...extra,
                // An empty-valued header still counts as present.
                if (cookie.isNotEmpty) 'cookie': cookie,
              },
              method: method,
              body: text);
        } else if (method != 'GET') {
          r = await gate.webview!.postForm(uri, text ?? '');
        } else {
          r = await gate.webview!.fetchHtml(uri);
        }
        if (_challengeShaped(r, method)) {
          try {
            final LaneResponse solved;
            if (method == 'GET') {
              solved = await gate.webview!.fetchHtml(uri);
            } else if ((contentType ?? '').contains('json')) {
              // A JSON POST must run INSIDE the cleared page: cf_clearance
              // is bound to the engine/UA/IP that solved it, so a cronet
              // replay can stay challenged (Methods/100 §5.4), and the
              // site's own page is a same-origin fetch() (duckki, 2026-12-03).
              solved = await gate.webview!.postJsonInPage(uri, text ?? '');
            } else {
              solved = await gate.webview!.postForm(uri, text ?? '');
            }
            // The challenge is cleared. The WebView hands back
            // `document.outerHTML` — right for an HTML page, but a JSON
            // API arrives wrapped in <pre> (duckki's search answered
            // "<html>…<pre>{…}</pre>" → non-JSON, 2026-12-03). Re-read
            // the relayed clearance and take the REAL bytes from cronet;
            // keep the solved document only when cronet is unavailable
            // or still challenged.
            r = solved;
            final fresh = await gate.webview!.relayHeadersFor(uri);
            final freshCookie = [?fresh['cookie'], ?session]
                .where((c) => c.isNotEmpty)
                .join('; ');
            final retryLane = gate.cronet;
            if (retryLane != null) {
              final retried = await retryLane.fetch(uri,
                  extraHeaders: {
                    ...fresh,
                    ...extra,
                    if (freshCookie.isNotEmpty) 'cookie': freshCookie,
                  },
                  method: method,
                  body: text);
              if (!_challengeShaped(retried, method)) {
                r = retried;
              }
            }
          } on NetException {
            // Top tier failed (challenge unsolved): stamp the host so
            // the next refresh fails fast instead of waiting 15 s again.
            gate.escalate(uri.host);
            rethrow;
          }
        }
      }
      if (r.status >= 200 && r.status < 400 && !_challengeShaped(r, method)) {
        gate.noteSuccess(uri.host);
        SessionCookies.absorb(uri.host, [?r.headers['set-cookie']]);
        return Response<List<int>>(
          requestOptions:
              RequestOptions(path: uri.toString(), method: 'GET'),
          statusCode: r.status,
          data: r.body is Uint8List ? r.body : Uint8List.fromList(r.body),
          headers: Headers.fromMap({
            for (final e in r.headers.entries) e.key: [e.value],
          }),
        );
      }
      if (_challengeShaped(r, method)) {
        final next = gate.escalate(uri.host);
        if (next == null || next == lane) {
          throw NetException('HTTP ${r.status}',
              uri: uri, statusCode: r.status);
        }
        lane = next;
        continue;
      }
      throw NetException('HTTP ${r.status}', uri: uri, statusCode: r.status);
    }
  }

  /// A response that means "the WAF said no", not "here is your answer".
  /// The classic shape is a Cloudflare 403/429/503; duckki's zone answers
  /// a challenged JSON POST with an EMPTY 204 + `server: cloudflare`
  /// instead (2026-12-03), which would otherwise pass as success and
  /// surface as "non-JSON response" in the adapter.
  static bool _challengeShaped(LaneResponse r, String method) =>
      WafGate.cloudflareSignature(r.status, r.body, r.headers) ||
      (method != 'GET' && r.status == 204 && r.body.isEmpty);

  Future<Response<List<int>>> _withRetries(Uri uri,
      {String? referer, String method = 'GET', Object? data, String? contentType}) async {
    var backoff = const Duration(seconds: 1);
    for (var attempt = 1; attempt <= 3; attempt++) {
      try {
        final response = await _fetch(
            uri,
            Options(
              responseType: ResponseType.bytes,
              method: method,
              contentType: contentType ??
                  (method == 'POST' ? 'application/json' : null),
              headers: {
                'Referer': ?referer,
                // Enrolled sites only (SessionCookies) — null for the rest.
                'Cookie': ?SessionCookies.headerFor(uri.host),
              },
              extra: data == null ? null : {'safe_http_body': data},
            ));
        SessionCookies.absorb(
            uri.host, response.headers['set-cookie'] ?? const <String>[]);
        // A challenged POST can come back as an EMPTY 204 from the
        // Cloudflare edge (duckki, 2026-12-03) — dio treats it as a
        // success. Promote the host a tier instead of handing the empty
        // body to a JSON parser.
        if (method != 'GET' &&
            response.statusCode == 204 &&
            (response.data?.isEmpty ?? true) &&
            _gate != null) {
          _gate.escalate(uri.host);
          throw const _CloudflareBlock(204);
        }
        return response;
      } on DioException catch (e) {
        final status = e.response?.statusCode;
        final retryable = e.type != DioExceptionType.badResponse ||
            status == null ||
            status >= 500 ||
            status == 429;
        if (!retryable || attempt == 3) {
          if (e.type == DioExceptionType.badResponse) {
            // WAF ladder hook: a Cloudflare-shaped 403/429/503 promotes
            // the host to the next lane before surfacing. GETs retry on
            // any lane; POSTs (niceoppai search) only have cronet —
            // `_run` decides whether the new lane can carry the method.
            if (_gate != null && status != null) {
              final body = e.response?.data;
              final headers = <String, String>{
                for (final entry
                    in e.response?.headers.map.entries ?? const <MapEntry<
                        String, List<String>>>[])
                  entry.key.toLowerCase():
                      entry.value.isNotEmpty ? entry.value.first : '',
              };
              if (WafGate.cloudflareSignature(
                  status, body is List<int> ? body : null, headers)) {
                _gate.escalate(uri.host);
                throw _CloudflareBlock(status);
              }
            }
            throw NetException('HTTP $status', uri: uri, statusCode: status);
          }
          throw NetException('network: ${e.message}', uri: uri);
        }
        final retryAfterHeader = e.response?.headers.value('retry-after');
        var wait = backoff;
        if (retryAfterHeader != null) {
          final secs = int.tryParse(retryAfterHeader);
          if (secs != null) wait = Duration(seconds: secs);
        }
        await _delay(wait);
        backoff *= 3;
      }
    }
    throw NetException('unreachable', uri: uri); // not reached
  }

  /// Steps 1–2 of the security rule: scheme check, localhost/literal-IP
  /// checks, then DNS resolution of hostnames with every resolved address
  /// validated (a public-looking name resolving into private/loopback space
  /// is rejected before connecting). Throws [NetException] on violation.
  ///
  /// A resolver-level block (ISP DNS answering NXDOMAIN for a live
  /// host — Thai ISPs do this to manga sites, slow-manga.net
  /// 2026-11-07) falls back to [DnsFallback] before failing: the DoH
  /// answers go through the SAME public-address validation, and the
  /// connection factory then connects by IP with hostname TLS.
  Future<void> _validate(Uri uri) async {
    if (!uri.isScheme('http') && !uri.isScheme('https')) {
      throw NetException('scheme ${uri.scheme} not allowed', uri: uri);
    }
    final host = uri.host.toLowerCase();
    if (host == 'localhost' || host.endsWith('.localhost')) {
      throw NetException('localhost not allowed', uri: uri);
    }
    if (host.isEmpty) {
      throw NetException('empty host', uri: uri);
    }
    try {
      final addr = InternetAddress(host); // numeric literal?
      _validateAddress(addr, uri);
      return;
    } on ArgumentError {
      // not a literal — resolve below
    }
    List<InternetAddress> resolved;
    try {
      // Bounded lookup: an unresponsive resolver must not hang the whole
      // feed (observed on a just-booted emulator). 10 s then "DNS failed".
      resolved = await InternetAddress.lookup(host).timeout(
            const Duration(seconds: 10),
            onTimeout: () => throw const SocketException('DNS timed out'),
          );
    } on SocketException catch (e) {
      // Resolver-level ISP block: ask DoH before surfacing the failure.
      final ips = await _dns.resolve(host);
      if (ips.isEmpty) {
        throw NetException('DNS lookup failed: ${e.message}', uri: uri);
      }
      for (final ip in ips) {
        _validateAddress(InternetAddress(ip), uri);
      }
      return;
    }
    if (resolved.isEmpty) {
      throw NetException('host did not resolve: $host', uri: uri);
    }
    for (final addr in resolved) {
      _validateAddress(addr, uri);
    }
  }

  static void _validateAddress(InternetAddress addr, Uri uri) {
    final raw = addr.address;
    if (addr.type == InternetAddressType.IPv4) {
      final p = raw.split('.').map(int.parse).toList();
      final loopback = p[0] == 127; // 127.0.0.0/8
      final unspecified = p[0] == 0 && p[1] == 0 && p[2] == 0 && p[3] == 0;
      // private: 10/8, 172.16/12, 192.168/16; link-local: 169.254/16
      // (covers cloud metadata 169.254.169.254)
      final private = p[0] == 10 ||
          (p[0] == 172 && p[1] >= 16 && p[1] <= 31) ||
          (p[0] == 192 && p[1] == 168) ||
          (p[0] == 169 && p[1] == 254);
      if (loopback || unspecified || private) {
        throw NetException('non-public address $raw not allowed', uri: uri);
      }
    } else {
      final h = raw.toLowerCase();
      final loopbackOrUnspecified = h == '::1' || h == '::';
      // link-local fe80::/10, unique-local fc00::/7
      final local = h.startsWith('fe8') || h.startsWith('fe9') ||
          h.startsWith('fea') || h.startsWith('feb') ||
          h.startsWith('fc') || h.startsWith('fd');
      if (loopbackOrUnspecified || local) {
        throw NetException('non-public address $raw not allowed', uri: uri);
      }
    }
  }

  /// Connection factory body (2026-11-07). Hosts with a live DoH answer
  /// — only ever produced after the SYSTEM resolver failed (ISP
  /// NXDOMAIN block) — connect to the DoH IPv4 and upgrade to TLS with
  /// the ORIGINAL hostname (`SecureSocket.secure(host:)` pins both SNI
  /// and certificate validation to it). Everything else replicates
  /// dart's default connect exactly.
  static Future<ConnectionTask<Socket>> _connectWithDoh(
    Uri url,
    String? proxyHost,
    int? proxyPort,
    DnsFallback dns,
  ) {
    assert(proxyHost == null, 'no proxy support beside the DoH factory');
    final ip = dns.ipFor(url.host);
    if (ip == null) {
      return url.scheme == 'https'
          ? SecureSocket.startConnect(url.host, url.port)
          : Socket.startConnect(url.host, url.port);
    }
    // Socket.startConnect itself yields a Future<ConnectionTask<…>>;
    // re-wrap its socket with the hostname-pinned TLS upgrade.
    return Socket.startConnect(InternetAddress(ip), url.port).then(
      (task) => ConnectionTask.fromSocket(
        task.socket.then((s) => SecureSocket.secure(s, host: url.host)),
        task.cancel,
      ),
    );
  }
}

/// Internal: the direct lane saw a Cloudflare-shaped block and the gate
/// already promoted the host. `_run` re-dispatches onto the new lane.
class _CloudflareBlock implements Exception {
  const _CloudflareBlock(this.statusCode);
  final int statusCode;
}
