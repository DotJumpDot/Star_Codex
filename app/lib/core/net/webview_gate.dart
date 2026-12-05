// WebView lane of the WAF ladder (2026-10-23): a real WebView executes
// Cloudflare's "Just a moment..." JS challenge — the Android equivalent
// of the desktop puppeteer/Playwright solvers. Research (2026-10-23): a
// cf_clearance cookie is bound to the TLS fingerprint + UA + IP that
// solved the challenge, so HTML fetches STAY inside the WebView instead
// of relaying the cookie back to Dart's stack. After the challenge is
// solved once, the cookie + the WebView's real User-Agent ARE relayed to
// the (Chrome-fingerprinted) cronet lane for byte traffic at native
// speed.
//
// Headless first: managed challenges auto-solve in a clean WebView
// within a few seconds, invisible to the user. If the challenge needs a
// human, [manualUnlock] (wired to the visible challenge dialog by the
// app shell) takes over — once per site until the cookie expires.

import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';

import 'net_exception.dart';
import 'waf_gate.dart';

/// Title/body markers of an uncleared Cloudflare challenge. Shared with
/// the visible challenge dialog.
const challengeMarkers = [
  'just a moment',
  'attention required',
  'checking your browser',
  'cf-chl',
];

bool looksChallenged(String? title, [String? html]) {
  final t = (title ?? '').toLowerCase();
  if (challengeMarkers.any(t.contains)) return true;
  if (html != null) {
    final h = html.toLowerCase();
    if (h.contains('cf-chl') && h.contains('challenge-platform')) return true;
  }
  return false;
}

class WebviewGate {
  WebviewGate();

  HeadlessInAppWebView? _headless;
  InAppWebViewController? _controller;
  Completer<void>? _navDone;
  String? _userAgent;
  Future<void> _tail = Future.value();

  /// Hosts whose challenge the headless WebView could NOT clear and
  /// which therefore wait for a manual unlock (settings → source row →
  /// lock icon). Reactive so the settings UI can show/hide the action.
  final ValueNotifier<List<String>> needsUnlock = ValueNotifier([]);

  /// Set by the app shell: shows the visible challenge dialog for [uri],
  /// resolves true when the challenge was cleared by the user.
  Future<bool> Function(Uri uri)? manualUnlock;

  bool get _ready => _controller != null;

  void _markNeedsUnlock(String host) {
    if (!needsUnlock.value.contains(host)) {
      needsUnlock.value = [...needsUnlock.value, host];
    }
  }

  void clearNeedsUnlock(String host) {
    if (needsUnlock.value.contains(host)) {
      needsUnlock.value =
          needsUnlock.value.where((h) => h != host).toList();
    }
  }

  /// Serializes WebView use — one page at a time through the single
  /// headless instance.
  Future<T> _serial<T>(Future<T> Function() task) {
    final prev = _tail;
    final done = Completer<void>();
    _tail = done.future;
    return prev.then((_) => task()).whenComplete(done.complete);
  }

  /// Single-flight boot: concurrent first fetches share one headless
  /// instance, and a FAILED boot clears itself so the next fetch
  /// retries instead of re-throwing a cached error (or leaking the
  /// half-built instance) for the rest of the session.
  Future<void>? _booting;

  Future<void> _boot() {
    if (_ready) return Future<void>.value();
    return _booting ??= _bootOnce().whenComplete(() {
      if (!_ready) _booting = null;
    });
  }

  Future<void> _bootOnce() async {
    final created = Completer<void>();
    _headless = HeadlessInAppWebView(
      initialUrlRequest:
          URLRequest(url: WebUri('about:blank')),
      initialSettings: InAppWebViewSettings(
        javaScriptEnabled: true,
        domStorageEnabled: true,
        // Cloudflare's own mobile docs: challenges fail when WebView
        // storage is restrictive or cleared between sessions.
        incognito: false,
        cacheEnabled: true,
        thirdPartyCookiesEnabled: true,
        // The DEFAULT WebView user agent stays: the clearance cookie is
        // bound to whatever UA solved the challenge, and overriding it
        // is a known way to break challenge solving.
      ),
      onWebViewCreated: (controller) {
        _controller = controller;
        created.complete();
      },
      onLoadStop: (controller, url) {
        final nav = _navDone;
        if (nav != null && !nav.isCompleted) nav.complete();
      },
    );
    try {
      await _headless!.run();
      await created.future.timeout(const Duration(seconds: 10));
    } catch (e) {
      _controller = null;
      _headless?.dispose();
      _headless = null;
      rethrow;
    }
  }

  /// Cookies (+ the WebView's real UA) for the cronet lane to reuse on
  /// challenge-cleared hosts. Empty until the challenge was solved once.
  Future<Map<String, String>> relayHeadersFor(Uri uri) async {
    if (!_ready) return const {};
    try {
      final cookies = await CookieManager.instance().getCookies(
        url: WebUri(uri.toString()),
      );
      if (cookies.isEmpty) return const {};
      final cookieHeader = cookies.map((c) => '${c.name}=${c.value}').join('; ');
      return {
        'cookie': cookieHeader,
        'user-agent': ?_userAgent,
      };
    } catch (_) {
      return const {};
    }
  }

  /// Fetch a page's HTML through the WebView, solving the challenge
  /// first when one is up. Throws [NetException] (403) when it cannot —
  /// platform errors are wrapped so SafeHttp callers only ever see the
  /// app's own exception type.
  Future<LaneResponse> fetchHtml(Uri uri,
      {bool allowManualUnlock = false}) async {
    try {
      await _boot();
    } catch (e) {
      throw NetException('webview boot failed: $e', uri: uri);
    }
    return _serial(() async {
      final cleared =
          await _loadUntilCleared(uri, allowManualUnlock: allowManualUnlock);
      if (!cleared) {
        throw NetException('cloudflare challenge not solved',
            uri: uri, statusCode: 403);
      }
      return _readDocument(uri);
    });
  }

  /// Fetch a page's RENDERED HTML: navigate, solve any challenge, wait
  /// until [readySelector] matches (the SPA has painted), then read
  /// `document.documentElement.outerHTML`.
  ///
  /// pengi/duckki reader pages are CLIENT-rendered (2026-12-04): the raw
  /// HTTP body is an empty Nuxt shell — the page images/text only exist
  /// after hydration, so a plain fetch parses to nothing and every
  /// chapter opened as a black error screen. [readySelector] names the
  /// content that must appear; the wait also lets the node count settle
  /// so a progressively rendered chapter is captured whole.
  Future<LaneResponse> fetchRenderedHtml(
    Uri uri, {
    required String readySelector,
    bool allowManualUnlock = false,
    Duration readyTimeout = const Duration(seconds: 12),
  }) async {
    try {
      await _boot();
    } catch (e) {
      throw NetException('webview boot failed: $e', uri: uri);
    }
    return _serial(() async {
      final cleared =
          await _loadUntilCleared(uri, allowManualUnlock: allowManualUnlock);
      if (!cleared) {
        throw NetException('cloudflare challenge not solved',
            uri: uri, statusCode: 403);
      }
      await _waitForContent(readySelector, readyTimeout);
      return _readDocument(uri);
    });
  }

  /// POST a form body through the WebView as a real document navigation
  /// (`postUrl`), solving the challenge first when one is up. Some zones
  /// challenge POSTs from EVERY non-browser client — curl, Dart and even
  /// a real Chrome fetch() get "Just a moment..." on niceoppai's search
  /// (probed 2026-11-04) — so a WebView navigation is the last client
  /// shape that carries a form. Throws [NetException] like [fetchHtml].
  Future<LaneResponse> postForm(Uri uri, String body) async {
    try {
      await _boot();
    } catch (e) {
      throw NetException('webview boot failed: $e', uri: uri);
    }
    return _serial(() async {
      final controller = _controller!;
      _userAgent ??= await _readUserAgent(controller);
      _navDone = Completer<void>();
      try {
        await controller.postUrl(
          url: WebUri(uri.toString()),
          postData: Uint8List.fromList(utf8.encode(body)),
        );
      } catch (e) {
        // postUrl itself failing (dead webview) must not leave the queue
        // awaiting a stop that will never come.
        _navDone = null;
        throw NetException('webview post failed: $e', uri: uri);
      }
      try {
        await _navDone!.future.timeout(const Duration(seconds: 20));
      } on TimeoutException {
        // fall through to polling — same race as GET navigations
      }
      final cleared = await _waitCleared(const Duration(seconds: 15));
      if (!cleared) {
        _markNeedsUnlock(uri.host);
        throw NetException('cloudflare challenge not solved',
            uri: uri, statusCode: 403);
      }
      clearNeedsUnlock(uri.host);
      return _readDocument(uri);
    });
  }

  /// POST a JSON body from INSIDE the cleared page: a same-origin
  /// `fetch()` with the page's own cookies. This is the client shape the
  /// site itself uses, and the only one that carries a JSON API through a
  /// zone that challenges non-document POSTs — duckki answers a cronet
  /// JSON POST with an empty 204 and a WebView form navigation cannot
  /// send JSON at all (2026-12-03, Docs/Reseach/duckki.md). The origin
  /// root is navigated first so the challenge is solved in a document
  /// context; [uri] must be same-origin.
  Future<LaneResponse> postJsonInPage(
    Uri uri,
    String body, {
    String contentType = 'application/json',
    bool allowManualUnlock = false,
  }) async {
    final origin = Uri.parse(uri.origin);
    try {
      await _boot();
    } catch (e) {
      throw NetException('webview boot failed: $e', uri: uri);
    }
    return _serial(() async {
      final cleared = await _loadUntilCleared(origin,
          allowManualUnlock: allowManualUnlock);
      if (!cleared) {
        throw NetException('cloudflare challenge not solved',
            uri: uri, statusCode: 403);
      }
      // Every injected value is a JSON-encoded string — none of them can
      // break out of the script.
      final script = '''
(async () => {
  try {
    const r = await fetch(${jsonEncode(uri.toString())}, {
      method: 'POST',
      credentials: 'include',
      headers: {
        'Content-Type': ${jsonEncode(contentType)},
        'Accept': 'application/json',
      },
      body: ${jsonEncode(body)},
    });
    const t = await r.text();
    window.__scPost = JSON.stringify({status: r.status, body: t});
  } catch (e) {
    window.__scPost = JSON.stringify({status: 0, body: String(e)});
  }
})();
''';
      try {
        await _controller!.evaluateJavascript(source: script);
      } catch (e) {
        throw NetException('webview fetch script failed: $e', uri: uri);
      }
      final deadline = DateTime.now().add(const Duration(seconds: 30));
      while (DateTime.now().isBefore(deadline)) {
        await Future<void>.delayed(const Duration(milliseconds: 250));
        Object? raw;
        try {
          raw = await _controller!
              .evaluateJavascript(source: 'window.__scPost || ""');
        } catch (_) {
          continue; // page busy — keep polling
        }
        if (raw is! String || raw.isEmpty) continue;
        await _controller!
            .evaluateJavascript(source: 'window.__scPost = ""');
        final decoded = jsonDecode(raw);
        if (decoded is! Map || decoded['status'] is! int) {
          throw NetException('webview fetch returned junk', uri: uri);
        }
        final status = decoded['status'] as int;
        if (status == 0) {
          throw NetException(
              'webview fetch failed: ${decoded['body']}', uri: uri);
        }
        return LaneResponse(
          status: status,
          body: utf8.encode('${decoded['body'] ?? ''}'),
          headers: {'content-type': 'application/json'},
        );
      }
      throw NetException('webview fetch timed out', uri: uri);
    });
  }

  /// The settled page's HTML as a 200 [LaneResponse]. Callers own the
  /// cleared-wait; this only reads the document.
  Future<LaneResponse> _readDocument(Uri uri) async {
    final html = await _controller!.evaluateJavascript(
        source: 'document.documentElement.outerHTML');
    if (html is! String || html.isEmpty) {
      throw NetException('webview returned no document', uri: uri);
    }
    // The WebView follows redirects itself — report where it landed so a
    // caller can tell an answered request from one the site sent
    // elsewhere (`SafeHtmlPage.uri`; nano-manga 301s a no-match search to
    // its homepage, 2026-12-06). Best-effort: without it the hop URL the
    // lane was given stays the answer.
    String? finalUrl;
    try {
      final url =
          await _controller!.evaluateJavascript(source: 'location.href');
      if (url is String && url.isNotEmpty) finalUrl = url;
    } catch (_) {
      // location is unreadable on about:blank-style documents — fine.
    }
    return LaneResponse(
      status: 200,
      body: utf8.encode(html),
      headers: {
        'content-type': 'text/html; charset=utf-8',
        'x-final-url': ?finalUrl,
      },
    );
  }

  /// Polls [selector] until it matches AND its node count stops growing
  /// for a few samples (the SPA render settled), or [timeout] elapses.
  /// Best-effort: on timeout the document is read anyway and the caller's
  /// parser decides whether it is usable.
  Future<void> _waitForContent(String selector, Duration timeout) async {
    if (selector.isEmpty) return;
    final deadline = DateTime.now().add(timeout);
    final source =
        'document.querySelectorAll(${jsonEncode(selector)}).length';
    var last = -1;
    var stable = 0;
    while (DateTime.now().isBefore(deadline)) {
      var count = 0;
      try {
        final value = await _controller!.evaluateJavascript(source: source);
        if (value is int) {
          count = value;
        } else if (value is String) {
          count = int.tryParse(value) ?? 0;
        }
      } catch (_) {
        count = 0;
      }
      if (count > 0) {
        if (count == last) {
          stable++;
          if (stable >= 3) return; // ~750 ms unchanged
        } else {
          stable = 0;
        }
        last = count;
      }
      await Future<void>.delayed(const Duration(milliseconds: 250));
    }
  }

  Future<bool> _loadUntilCleared(Uri uri,
      {required bool allowManualUnlock}) async {
    final controller = _controller!;
    _userAgent ??= await _readUserAgent(controller);

    await _navigate(controller, uri);
    var cleared = await _waitCleared(const Duration(seconds: 15));
    if (cleared) {
      clearNeedsUnlock(uri.host);
      return true;
    }

    // The challenge wants a human (interactive Turnstile). Offer the
    // visible dialog once, then retry through the warm headless WebView.
    if (allowManualUnlock && manualUnlock != null) {
      final solved = await manualUnlock!(uri);
      if (solved) {
        // The visible dialog shares this app's CookieManager store, so
        // the clearance cookie is already in place.
        await _navigate(controller, uri);
        cleared = await _waitCleared(const Duration(seconds: 10));
        if (cleared) {
          clearNeedsUnlock(uri.host);
          return true;
        }
      }
    }
    _markNeedsUnlock(uri.host);
    return false;
  }

  Future<void> _navigate(InAppWebViewController controller, Uri uri) async {
    _navDone = Completer<void>();
    try {
      await controller
          .loadUrl(urlRequest: URLRequest(url: WebUri(uri.toString())));
    } catch (e) {
      // loadUrl itself failing (dead webview) must not leave the queue
      // awaiting a stop that will never come.
      _navDone = null;
      throw NetException('webview navigation failed: $e', uri: uri);
    }
    // The first onLoadStop = the challenge page (or content, if the
    // cookie is still warm). Polling titles BEFORE it would read the
    // PREVIOUS page — that stale-title false positive is why this wait
    // exists.
    try {
      await _navDone!.future.timeout(const Duration(seconds: 20));
    } on TimeoutException {
      // fall through to polling — some challenge reloads race the stop
    }
  }

  Future<bool> _waitCleared(Duration limit) async {
    final deadline = DateTime.now().add(limit);
    while (DateTime.now().isBefore(deadline)) {
      await Future<void>.delayed(const Duration(milliseconds: 600));
      try {
        final title =
            await _controller!.evaluateJavascript(source: 'document.title');
        if (!looksChallenged(title is String ? title : null)) {
          // A late onLoadStop from the PREVIOUS page can make the first
          // read hit stale content — confirm once more (title AND
          // document markers) before declaring the page served.
          await Future<void>.delayed(const Duration(milliseconds: 500));
          final title2 = await _controller!
              .evaluateJavascript(source: 'document.title');
          if (looksChallenged(title2 is String ? title2 : null)) continue;
          final html = await _controller!.evaluateJavascript(
              source: 'document.documentElement.outerHTML');
          if (looksChallenged(
              title2 is String ? title2 : null, html is String ? html : null)) {
            continue;
          }
          return true;
        }
      } catch (_) {
        // page mid-navigation — keep polling
      }
    }
    return false;
  }

  Future<String?> _readUserAgent(InAppWebViewController controller) async {
    try {
      final ua = await controller
          .evaluateJavascript(source: 'navigator.userAgent');
      if (ua is String && ua.isNotEmpty) _userAgent = ua;
    } catch (_) {
      // relay headers stay empty — cronet then uses its engine UA
    }
    return _userAgent;
  }

  @visibleForTesting
  void debugReset() {
    _headless?.dispose();
    _headless = null;
    _controller = null;
    _userAgent = null;
  }
}
