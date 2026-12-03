import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:star_codex/core/net/rate_limiter.dart';
import 'package:star_codex/core/net/safe_http.dart';
import 'package:star_codex/core/net/session_cookies.dart';

/// Anonymous session cookies per enrolled site (Bookstore tab,
/// 2026-12-03): kairew's image host answers 403 without the session
/// pair its page GETs set, and readtoon hides its 18+ catalog behind a
/// guest age cookie. The store is deliberately narrow — hosts that were
/// never enrolled see no Cookie header at all.
void main() {
  setUp(SessionCookies.clear);

  group('SessionCookies', () {
    test('a site\'s cookies go to the site and its subdomains only', () {
      SessionCookies.enable('kairew.com', seed: {'seeded': '1'});
      expect(SessionCookies.headerFor('kairew.com'), 'seeded=1');
      expect(SessionCookies.headerFor('image5.kairew.com'), 'seeded=1',
          reason: 'the image host must see the session pair');
      expect(SessionCookies.headerFor('www.kairew.com'), 'seeded=1');
      expect(SessionCookies.headerFor('notkairew.com'), isNull,
          reason: 'a suffix without a dot boundary is another site');
      expect(SessionCookies.headerFor('kairew.com.evil.net'), isNull);
      expect(SessionCookies.headerFor('webtoons.com'), isNull);
    });

    test('separate Set-Cookie values are stored; attributes are not', () {
      SessionCookies.enable('kairew.com');
      SessionCookies.absorb('kairew.com', [
        'kairew_session=abc123; expires=Sat, 31-Dec-2027 00:00:00 GMT; '
            'Max-Age=7200; path=/; domain=.kairew.com; secure; httponly; '
            'samesite=lax',
        'XSRF-TOKEN=eyJ%3D; expires=Sat, 31-Dec-2027 00:00:00 GMT; '
            'path=/; domain=.kairew.com; secure',
      ]);
      expect(SessionCookies.of('kairew.com'), {
        'kairew_session': 'abc123',
        'XSRF-TOKEN': 'eyJ%3D',
      });
    });

    test('a joined header (cronet lane) splits the same way', () {
      SessionCookies.enable('readtoon.com');
      SessionCookies.absorb('readtoon.com', [
        'rt_session=aaa; Path=/, rt_guest_mature=1; Path=/'
      ]);
      expect(SessionCookies.of('readtoon.com'),
          {'rt_session': 'aaa', 'rt_guest_mature': '1'});
    });

    test('a new value replaces, an emptied cookie is dropped', () {
      SessionCookies.enable('kairew.com', seed: {'sid': 'old', 'gone': 'x'});
      SessionCookies.absorb('kairew.com', ['sid=new; Path=/']);
      expect(SessionCookies.of('kairew.com'), {'sid': 'new', 'gone': 'x'});
      SessionCookies.absorb('image5.kairew.com', ['gone=; Max-Age=0']);
      expect(SessionCookies.of('kairew.com'), {'sid': 'new'},
          reason: 'a subdomain answer updates the site jar');
    });

    test('hosts that take no part ignore Set-Cookie', () {
      SessionCookies.absorb('webtoons.com', ['x=y; Path=/']);
      expect(SessionCookies.headerFor('webtoons.com'), isNull);
    });
  });

  group('SafeHttp carries the session', () {
    // Real, resolvable host — SafeHttp does a real DNS preflight.
    final uri = Uri.parse('https://www.example.com/api/books');

    Response<List<int>> ok(Uri u, {Map<String, List<String>> headers = const {}}) =>
        Response<List<int>>(
          requestOptions: RequestOptions(path: u.toString()),
          statusCode: 200,
          data: utf8.encode('ok'),
          headers: Headers.fromMap(headers),
        );

    test('direct lane: sends what it has, keeps what the server sets',
        () async {
      SessionCookies.enable('example.com');
      final seen = <String?>[];
      final http = SafeHttp(
        rateLimiter: RateLimiter(seed: 1),
        fetcher: (u, options) async {
          seen.add((options.headers ?? const {})['Cookie'] as String?);
          return ok(u, headers: {
            'set-cookie': ['sid=first; Path=/', 'XSRF-TOKEN=t1; Path=/'],
          });
        },
      );
      await http.getHtml(uri);
      await http.getHtml(uri);
      expect(seen, [
        null, // nothing stored yet — the first GET goes out as before
        'sid=first; XSRF-TOKEN=t1',
      ]);
    });

    test('direct lane: hosts that take no part never see a Cookie header',
        () async {
      var sawCookie = false;
      final http = SafeHttp(
        rateLimiter: RateLimiter(seed: 1),
        fetcher: (u, options) async {
          sawCookie |=
              (options.headers ?? const {}).containsKey('Cookie');
          return ok(u,
              headers: {'set-cookie': ['wp_settings_1=editor; Path=/']});
        },
      );
      await http.getHtml(uri);
      expect(sawCookie, isFalse, reason: 'the older sources are untouched');
      expect(SessionCookies.headerFor(uri.host), isNull,
          reason: 'nothing was stored for a site that never enrolled');
    });
  });
}
