import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:star_codex/core/net/rate_limiter.dart';
import 'package:star_codex/core/net/safe_http.dart';

/// `SafeHtmlPage.uri` — where a GET ENDED (2026-12-06). nano-manga answers
/// a search with no match with a 301 to its homepage; adapters compare the
/// final URL with the one they asked for, so a redirected search can never
/// pass for results.
void main() {
  SafeHttp httpFor(SafeHttpFetcher fetcher) => SafeHttp(
        rateLimiter: RateLimiter(seed: 1),
        fetcher: fetcher,
        delay: (_) async {},
      );

  Response<List<int>> ok(Uri uri, String body,
          {Map<String, List<String>> headers = const {}}) =>
      Response(
        requestOptions: RequestOptions(path: uri.toString()),
        statusCode: 200,
        data: Uint8List.fromList(utf8.encode(body)),
        headers: Headers.fromMap(headers),
      );

  test('a followed redirect reports the final URL', () async {
    final http = httpFor((uri, options) async {
      if (uri.queryParameters.containsKey('s')) {
        return Response(
          requestOptions: RequestOptions(path: uri.toString()),
          statusCode: 301,
          headers: Headers.fromMap({'location': ['/']}),
        );
      }
      return ok(uri, '<html>home</html>');
    });
    final page = await http.getHtmlPage(
      Uri.parse('https://www.example.com/?s=nothing&post_type=wp-manga'),
    );
    expect(page.uri, Uri.parse('https://www.example.com/'));
    expect(page.body, '<html>home</html>');
  });

  test('without a redirect the requested URL is the final one', () async {
    final asked = Uri.parse('https://www.example.com/?s=one');
    final http = httpFor((uri, options) async => ok(uri, '<html/>'));
    final page = await http.getHtmlPage(asked);
    expect(page.uri, asked);
  });

  test('a lane that follows redirects itself reports where it landed',
      () async {
    // The WebView lane navigates and hands back the document; its
    // `x-final-url` header knows the end of the chain, the hop it was
    // given does not.
    final http = httpFor((uri, options) async => ok(uri, '<html/>',
            headers: {
              'x-final-url': ['https://www.example.com/elsewhere'],
            }));
    final page = await http.getHtmlPage(
      Uri.parse('https://www.example.com/?s=one'),
    );
    expect(page.uri, Uri.parse('https://www.example.com/elsewhere'));
  });
}
