// WAF ladder tests (2026-10-23): signature detection, tier escalation,
// and the SafeHttp direct → cronet → webview handoff, all through fakes
// (a local mock server would violate the loopback rule).

import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:star_codex/core/net/cronet_lane.dart';
import 'package:star_codex/core/net/net_exception.dart';
import 'package:star_codex/core/net/rate_limiter.dart';
import 'package:star_codex/core/net/safe_http.dart';
import 'package:star_codex/core/net/session_cookies.dart';
import 'package:star_codex/core/net/waf_gate.dart';
import 'package:star_codex/core/net/webview_gate.dart';

Response<List<int>> _dioResponse(Uri uri, int status, List<int> body,
        {Map<String, List<String>> headers = const {}}) =>
    Response<List<int>>(
      requestOptions: RequestOptions(path: uri.toString()),
      statusCode: status,
      data: body,
      headers: Headers.fromMap(headers),
    );

DioException _cfBlock(Uri uri, {int status = 403}) => DioException(
      requestOptions: RequestOptions(path: uri.toString()),
      response: _dioResponse(
        uri,
        status,
        utf8.encode('<html><title>Just a moment...</title></html>'),
        headers: {'server': ['cloudflare']},
      ),
      type: DioExceptionType.badResponse,
    );

class FakeCronet extends CronetLane {
  FakeCronet(this.handler);

  final Future<LaneResponse> Function(Uri uri, Map<String, String>? extra)
      handler;
  int calls = 0;
  final methods = <String>[];
  final bodies = <String?>[];

  @override
  bool get available => true;

  @override
  Future<LaneResponse> fetch(Uri uri,
          {Map<String, String>? extraHeaders,
          String method = 'GET',
          String? body}) {
    methods.add(method);
    bodies.add(body);
    return handler(uri, extraHeaders).whenComplete(() => calls++);
  }
}

class FakeWebview extends WebviewGate {
  final fetchCalls = <Uri>[];
  Object? htmlError;
  LaneResponse html = LaneResponse(
      status: 200, body: utf8.encode('<html>via-webview</html>'));

  final postCalls = <Uri>[];
  final postBodies = <String>[];

  /// In-page fetch tier (JSON POSTs after the solve): records the body
  /// and returns [jsonResponse].
  final jsonCalls = <(Uri, String)>[];
  LaneResponse jsonResponse = LaneResponse(
      status: 200, body: utf8.encode('{"inPage":true}'));

  /// Returned once the challenge has been "solved" (a fetch happened) —
  /// mirrors the real gate relaying the fresh cf_clearance cookie.
  Map<String, String> relayAfterSolve = const {};

  @override
  Future<Map<String, String>> relayHeadersFor(Uri uri) async =>
      fetchCalls.isEmpty && postCalls.isEmpty && jsonCalls.isEmpty
          ? const {}
          : relayAfterSolve;

  @override
  Future<LaneResponse> postJsonInPage(
    Uri uri,
    String body, {
    String contentType = 'application/json',
    bool allowManualUnlock = false,
  }) {
    jsonCalls.add((uri, body));
    return Future.value(jsonResponse);
  }

  @override
  Future<LaneResponse> fetchHtml(Uri uri, {bool allowManualUnlock = false}) {
    fetchCalls.add(uri);
    if (htmlError != null) throw htmlError!;
    return Future.value(html);
  }

  @override
  Future<LaneResponse> postForm(Uri uri, String body) {
    postCalls.add(uri);
    postBodies.add(body);
    return Future.value(LaneResponse(
        status: 200, body: utf8.encode('<html>via-webview-post</html>')));
  }
}

void main() {
  group('cloudflareSignature', () {
    test('403 + CF server + challenge body', () {
      expect(
        WafGate.cloudflareSignature(
            403, utf8.encode('Just a moment...'), {'server': 'cloudflare'}),
        isTrue,
      );
    });

    test('403 + CF server + empty body (fingerprint block)', () {
      expect(
        WafGate.cloudflareSignature(403, const [], {'server': 'Cloudflare'}),
        isTrue,
      );
    });

    test('403 + non-CF server + no markers = real 403', () {
      expect(
        WafGate.cloudflareSignature(
            403, utf8.encode('not found here'), {'server': 'nginx'}),
        isFalse,
      );
    });

    test('200 with challenge-platform marker stays healthy (probed live)', () {
      expect(
        WafGate.cloudflareSignature(
            200, utf8.encode('ok cf challenge-platform/x'), {}),
        isFalse,
      );
    });

    test('403 + marker without CF server header still matches', () {
      expect(
        WafGate.cloudflareSignature(
            403, utf8.encode('cf_chl_opt'), {'server': ' ATS'}),
        isTrue,
      );
    });
  });

  group('WafGate ladder', () {
    test('escalates direct → cronet → webview, then exhausts', () {
      final gate = WafGate(cronet: FakeCronet((_, _) => throw StateError('')),
          webview: FakeWebview());
      expect(gate.escalate('a.example.com'), WafLane.cronet);
      expect(gate.laneFor('a.example.com'), WafLane.cronet);
      expect(gate.escalate('a.example.com'), WafLane.webview);
      expect(gate.escalate('a.example.com'), isNull);
      expect(gate.recentlyExhausted('a.example.com'), isTrue);
      gate.noteSuccess('a.example.com');
      expect(gate.recentlyExhausted('a.example.com'), isFalse);
    });

    test('skips cronet when unavailable (test VM: Platform.isAndroid=false)',
        () {
      // Real CronetLane on the VM reports unavailable.
      final gate = WafGate(cronet: CronetLane(), webview: FakeWebview());
      expect(gate.hasCronet, isFalse);
      expect(gate.escalate('b.example.com'), WafLane.webview);
    });
  });

  group('SafeHttp ladder handoff', () {
    final uri = Uri.parse('https://www.example.com/manga');

    SafeHttp httpWith({
      required SafeHttpFetcher fetcher,
      required FakeCronet cronet,
      required FakeWebview webview,
    }) =>
        SafeHttp(
          rateLimiter: RateLimiter(seed: 1),
          fetcher: fetcher,
          delay: (_) async {},
          gate: WafGate(cronet: cronet, webview: webview),
        );

    test('direct 403 (CF) → retried on cronet, host lane learned', () async {
      final webview = FakeWebview();
      final cronet = FakeCronet((u, extra) async => LaneResponse(
          status: 200,
          body: utf8.encode('cronet-bytes'),
          headers: {'server': 'cloudflare'}));
      var directCalls = 0;
      final http = httpWith(
        fetcher: (u, options) async {
          directCalls++;
          throw _cfBlock(u);
        },
        cronet: cronet,
        webview: webview,
      );

      final text = await http.getHtml(uri);
      expect(text, 'cronet-bytes');
      expect(directCalls, 1);
      expect(cronet.calls, 1);
      expect(webview.fetchCalls, isEmpty);
    });

    test('cronet also blocked → webview document fetch', () async {
      final webview = FakeWebview();
      final cronet = FakeCronet((u, extra) async => LaneResponse(
          status: 403,
          body: utf8.encode('Just a moment...'),
          headers: {'server': 'cloudflare'}));
      final http = httpWith(
        fetcher: (u, options) async => throw _cfBlock(u),
        cronet: cronet,
        webview: webview,
      );

      final text = await http.getHtml(uri);
      expect(text, '<html>via-webview</html>');
      // cronet tier → webview tier's relay attempt → post-solve retry
      // (still challenged → the WebView document is the fallback).
      expect(cronet.calls, 3);
      expect(webview.fetchCalls, [uri]);
    });

    test('all tiers blocked → NetException 403 + fail-fast stamp',
        () async {
      final webview = FakeWebview()
        ..htmlError = const NetException('cloudflare challenge not solved',
            statusCode: 403);
      final gate = WafGate(
          cronet: FakeCronet((u, extra) async => LaneResponse(
              status: 403,
              body: utf8.encode('attention required'),
              headers: {'server': 'cloudflare'})),
          webview: webview);
      final http = SafeHttp(
        rateLimiter: RateLimiter(seed: 1),
        fetcher: (u, options) async => throw _cfBlock(u),
        delay: (_) async {},
        gate: gate,
      );

      await expectLater(
        () => http.getHtml(uri),
        throwsA(
          isA<NetException>().having((e) => e.statusCode, 'statusCode', 403),
        ),
      );
      expect(gate.recentlyExhausted(uri.host), isTrue);
    });

    test('non-CF 403 with a gate present stays a real 403', () async {
      final gate = WafGate(
          cronet: FakeCronet((_, _) => throw StateError('unused')),
          webview: FakeWebview());
      final http = SafeHttp(
        rateLimiter: RateLimiter(seed: 1),
        fetcher: (u, options) async => throw DioException(
          requestOptions: RequestOptions(path: u.toString()),
          response: _dioResponse(u, 403, utf8.encode('forbidden')),
          type: DioExceptionType.badResponse,
        ),
        delay: (_) async {},
        gate: gate,
      );

      await expectLater(
        () => http.getHtml(uri),
        throwsA(
          isA<NetException>().having((e) => e.statusCode, 'statusCode', 403),
        ),
      );
      expect(gate.laneFor(uri.host), WafLane.direct);
    });

    test('POST CF-blocked on the direct lane → cronet carries method+body',
        () async {
      final cronet = FakeCronet((u, extra) async => LaneResponse(
          status: 200,
          body: utf8.encode('cronet-post-ok'),
          headers: {'server': 'cloudflare'}));
      final http = httpWith(
        fetcher: (u, options) async => throw _cfBlock(u),
        cronet: cronet,
        webview: FakeWebview(),
      );

      final bytes = await http.postForm(uri, {'q': 'lazy prince'});
      expect(utf8.decode(bytes), 'cronet-post-ok');
      expect(cronet.methods, ['POST']);
      expect(cronet.bodies, ['q=lazy+prince']);
    });

    test('challenged JSON POST keeps its Map body on the cronet lane',
        () async {
      // Bookstore search APIs (pengi/duckki/chaply) are JSON POSTs behind
      // Cloudflare. Before 2026-12-03 the lane dropped a non-String body
      // and re-sent the POST empty.
      SessionCookies.clear();
      final cronet = FakeCronet((u, extra) async => LaneResponse(
          status: 200,
          body: utf8.encode('{"ok":1}'),
          headers: {'server': 'cloudflare'}));
      final http = httpWith(
        fetcher: (u, options) async => throw _cfBlock(u),
        cronet: cronet,
        webview: FakeWebview(),
      );

      await http.postJson(uri, {'page': 1, 'q': 'มังกร'});
      expect(cronet.methods, ['POST']);
      expect(jsonDecode(cronet.bodies.single!), {
        'page': 1,
        'q': 'มังกร',
      });
    });

    test('the cronet lane carries and refreshes a site session', () async {
      SessionCookies.clear();
      SessionCookies.enable('example.com', seed: {'rt_guest_mature': '1'});
      addTearDown(SessionCookies.clear);
      Map<String, String>? sent;
      final cronet = FakeCronet((u, extra) async {
        sent = extra;
        return LaneResponse(
            status: 200,
            body: utf8.encode('ok'),
            headers: {'set-cookie': 'sid=lane; Path=/'});
      });
      final http = httpWith(
        fetcher: (u, options) async => throw _cfBlock(u),
        cronet: cronet,
        webview: FakeWebview(),
      );

      await http.getHtml(uri);
      expect(sent!['cookie'], 'rt_guest_mature=1');
      expect(SessionCookies.of('example.com'),
          {'rt_guest_mature': '1', 'sid': 'lane'});
    });

    test('POST on a webview-learned host skips the doomed dio attempt',
        () async {
      final gate = WafGate(
          cronet: FakeCronet((u, extra) async => LaneResponse(
              status: 200,
              body: utf8.encode('relay-post'),
              headers: {'server': 'cloudflare'})),
          webview: FakeWebview());
      gate.escalate(uri.host); // → cronet
      gate.escalate(uri.host); // → webview
      var directCalls = 0;
      final http = SafeHttp(
        rateLimiter: RateLimiter(seed: 1),
        fetcher: (u, options) async {
          directCalls++;
          throw _cfBlock(u);
        },
        delay: (_) async {},
        gate: gate,
      );

      final bytes = await http.postForm(uri, {'q': 'x'});
      expect(utf8.decode(bytes), 'relay-post');
      expect(directCalls, 0);
    });

    test('challenged relay POST falls back to the real WebView form post',
        () async {
      final webview = FakeWebview();
      final cronet = FakeCronet((u, extra) async => LaneResponse(
          status: 403,
          body: utf8.encode('Just a moment...'),
          headers: {'server': 'cloudflare'}));
      final http = SafeHttp(
        rateLimiter: RateLimiter(seed: 1),
        fetcher: (u, options) async => throw _cfBlock(u),
        delay: (_) async {},
        gate: WafGate(cronet: cronet, webview: webview),
      );

      final bytes = await http.postForm(uri, {'q': 'x'});
      expect(utf8.decode(bytes), '<html>via-webview-post</html>');
      // dio challenged → cronet POST challenged → webview-tier relayed
      // cronet POST challenged → WebView postUrl → (post-solve cronet
      // retry, still challenged) → the WebView document.
      expect(cronet.calls, 3);
      expect(webview.postCalls, [uri]);
      expect(webview.postBodies, ['q=x']);
      expect(webview.fetchCalls, isEmpty);
    });

    test('a JSON API behind the challenge gets cronet bytes, not the DOM',
        () async {
      // duckki, 2026-12-03: the WebView "document" of a JSON endpoint is
      // <html><body><pre>…</pre></body></html> — the adapter then failed
      // with "non-JSON response". After the solve, the real bytes must
      // come from cronet with the freshly relayed clearance.
      final webview = FakeWebview()
        ..html = LaneResponse(
            status: 200,
            body: utf8.encode('<html><body><pre>{"ok":1}</pre></body>'
                '</html>'))
        ..relayAfterSolve = {'cookie': 'cf_clearance=abc'};
      Map<String, String>? lastExtra;
      final cronet = FakeCronet((u, extra) async {
        lastExtra = extra;
        if (webview.fetchCalls.isEmpty) {
          return LaneResponse(
              status: 403,
              body: utf8.encode('Just a moment...'),
              headers: {'server': 'cloudflare'});
        }
        return LaneResponse(
            status: 200,
            body: utf8.encode('{"ok":1,"via":"cronet"}'),
            headers: {'content-type': 'application/json'});
      });
      final http = SafeHttp(
        rateLimiter: RateLimiter(seed: 1),
        fetcher: (u, options) async => throw _cfBlock(u),
        delay: (_) async {},
        gate: WafGate(cronet: cronet, webview: webview),
      );

      final body = await http.getHtml(uri);
      expect(body, '{"ok":1,"via":"cronet"}');
      expect(jsonDecode(body), {'ok': 1, 'via': 'cronet'});
      expect(webview.fetchCalls, [uri], reason: 'the challenge was solved');
      expect(lastExtra!['cookie'], 'cf_clearance=abc',
          reason: 'the retry must carry the clearance the solve produced');
    });

    test('a direct-lane 204 on a JSON POST promotes the host', () async {
      // The CF edge can answer a challenged POST with an empty 204 and
      // dio sees it as a success (duckki, 2026-12-03).
      final cronet = FakeCronet((u, extra) async => LaneResponse(
          status: 200,
          body: utf8.encode('{"from":"cronet"}'),
          headers: {'content-type': 'application/json'}));
      final http = httpWith(
        fetcher: (u, options) async => _dioResponse(u, 204, const []),
        cronet: cronet,
        webview: FakeWebview(),
      );

      final bytes = await http.postJson(uri, {'page': 1});
      expect(jsonDecode(utf8.decode(bytes)), {'from': 'cronet'});
      expect(cronet.methods, ['POST']);
      expect(jsonDecode(cronet.bodies.single!), {'page': 1});
    });

    test('a challenged JSON POST runs inside the WebView after the solve',
        () async {
      // duckki, 2026-12-03: the zone answers a cronet JSON POST with an
      // EMPTY 204. cf_clearance is bound to the engine that solved it,
      // so the retry that works is a same-origin fetch() in the cleared
      // WebView — the site's own client shape.
      final webview = FakeWebview()
        ..jsonResponse = LaneResponse(
            status: 200, body: utf8.encode('{"items":[1]}'));
      final cronet = FakeCronet((u, extra) async =>
          LaneResponse(status: 204, body: const []));
      final http = SafeHttp(
        rateLimiter: RateLimiter(seed: 1),
        fetcher: (u, options) async => throw _cfBlock(u),
        delay: (_) async {},
        gate: WafGate(cronet: cronet, webview: webview),
      );

      final bytes = await http.postJson(uri, {'page': 1, 'q': 'x'});
      expect(jsonDecode(utf8.decode(bytes)), {
        'items': [1],
      });
      expect(webview.jsonCalls.single.$1, uri);
      expect(webview.jsonCalls.single.$2, '{"page":1,"q":"x"}',
          reason: 'the in-page fetch carries the JSON body');
      expect(webview.postCalls, isEmpty,
          reason: 'a JSON POST must never ride a form navigation');
    });

    test('a challenged JSON POST takes cronet bytes when the relay passes',
        () async {
      final webview = FakeWebview()
        ..relayAfterSolve = {'cookie': 'cf_clearance=abc'};
      final cronet = FakeCronet((u, extra) async {
        if (webview.jsonCalls.isEmpty) {
          return LaneResponse(
              status: 403,
              body: utf8.encode('Just a moment...'),
              headers: {'server': 'cloudflare'});
        }
        return LaneResponse(
            status: 200,
            body: utf8.encode('{"items":[2]}'),
            headers: {'content-type': 'application/json'});
      });
      final http = SafeHttp(
        rateLimiter: RateLimiter(seed: 1),
        fetcher: (u, options) async => throw _cfBlock(u),
        delay: (_) async {},
        gate: WafGate(cronet: cronet, webview: webview),
      );

      final bytes = await http.postJson(uri, {'page': 1, 'q': 'x'});
      expect(jsonDecode(utf8.decode(bytes)), {
        'items': [2],
      });
      expect(cronet.methods.last, 'POST');
      expect(jsonDecode(cronet.bodies.last!), {'page': 1, 'q': 'x'},
          reason: 'the post-solve retry keeps the JSON body');
    });
  });
}
