import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:star_codex/core/net/dns_fallback.dart';
import 'package:star_codex/core/net/net_exception.dart';
import 'package:star_codex/core/net/safe_http.dart';
import 'package:star_codex/core/net/rate_limiter.dart';
import 'package:star_codex/core/utils/image_dimensions.dart';
import 'package:star_codex/core/utils/thai.dart';

void main() {
  group('imageDimensions (header sniffing)', () {
    test('PNG', () {
      final b = Uint8List(24);
      b.setAll(0, [0x89, 0x50, 0x4E, 0x47]);
      // 32-bit BE width=1000 at 16, height=1430 at 20
      b.setAll(16, [0x00, 0x00, 0x03, 0xE8]);
      b.setAll(20, [0x00, 0x00, 0x05, 0x96]);
      final d = imageDimensions(b);
      expect((d!.width, d.height), (1000, 1430));
    });

    test('GIF', () {
      final b = Uint8List(10);
      b.setAll(0, [0x47, 0x49, 0x46, 0x38, 0x39, 0x61]);
      b[6] = 0x64;
      b[7] = 0x00; // 100
      b[8] = 0xC8;
      b[9] = 0x00; // 200
      final d = imageDimensions(b);
      expect((d!.width, d.height), (100, 200));
    });

    test('JPEG SOF0', () {
      final b = Uint8List.fromList([
        0xFF, 0xD8, // SOI
        0xFF, 0xE0, 0x00, 0x04, // APP0, length 4 (2 length bytes + 2 payload)
        0x41, 0x42, // APP0 payload
        0xFF, 0xC0, 0x00, 0x0B, // SOF0, length 11
        0x08, // precision
        0x05, 0x96, // height 1430
        0x03, 0xE8, // width 1000
      ]);
      final d = imageDimensions(b);
      expect((d!.width, d.height), (1000, 1430));
    });

    test('WebP VP8X canvas', () {
      final b = Uint8List(31);
      b.setAll(0, [0x52, 0x49, 0x46, 0x46]); // RIFF
      b.setAll(8, [0x57, 0x45, 0x42, 0x50]); // WEBP
      b.setAll(12, 'VP8X'.codeUnits);
      // canvas width-1 = 999 (0x03E7), height-1 = 1429 (0x0595), 24-bit LE
      b[24] = 0xE7;
      b[25] = 0x03;
      b[26] = 0x00;
      b[27] = 0x95;
      b[28] = 0x05;
      b[29] = 0x00;
      final d = imageDimensions(b);
      expect((d!.width, d.height), (1000, 1430));
    });

    test('garbage → null', () {
      expect(imageDimensions(Uint8List(20)), isNull);
    });
  });

  group('SafeHttp retries (Plan/04 §5)', () {
    // Loopback servers are forbidden by the security rule itself, so retry
    // behavior is tested through an injected fetcher.
    SafeHttp httpWith(SafeHttpFetcher fetcher) => SafeHttp(
      rateLimiter: RateLimiter(seed: 1),
      fetcher: fetcher,
      delay: (_) async {}, // no real backoff sleeps in tests
    );

    final okUri = Uri.parse('https://www.example.com/x');

    test('500, 500, 200 → succeeds on 3rd attempt, 3 calls total', () async {
      var calls = 0;
      final http = httpWith((uri, options) async {
        calls++;
        if (calls < 3) {
          throw DioException(
            requestOptions: RequestOptions(path: uri.toString()),
            response: Response<List<int>>(
              requestOptions: RequestOptions(path: uri.toString()),
              statusCode: 500,
            ),
            type: DioExceptionType.badResponse,
          );
        }
        return Response<List<int>>(
          requestOptions: RequestOptions(path: uri.toString()),
          statusCode: 200,
          data: [104, 105],
        );
      });

      final bytes = await http.getBytes(okUri);
      expect(bytes, [104, 105]);
      expect(calls, 3);
    });

    test('404 is not retried (clean not-found)', () async {
      var calls = 0;
      final http = httpWith((uri, options) async {
        calls++;
        throw DioException(
          requestOptions: RequestOptions(path: uri.toString()),
          response: Response<List<int>>(
            requestOptions: RequestOptions(path: uri.toString()),
            statusCode: 404,
          ),
          type: DioExceptionType.badResponse,
        );
      });

      await expectLater(
        () => http.getBytes(okUri),
        throwsA(
          isA<NetException>().having((e) => e.statusCode, 'statusCode', 404),
        ),
      );
      expect(calls, 1);
    });

    test('three 500s in a row → NetException after 3 attempts', () async {
      var calls = 0;
      final http = httpWith((uri, options) async {
        calls++;
        throw DioException(
          requestOptions: RequestOptions(path: uri.toString()),
          response: Response<List<int>>(
            requestOptions: RequestOptions(path: uri.toString()),
            statusCode: 503,
          ),
          type: DioExceptionType.badResponse,
        );
      });

      await expectLater(
        () => http.getBytes(okUri),
        throwsA(
          isA<NetException>().having((e) => e.statusCode, 'statusCode', 503),
        ),
      );
      expect(calls, 3);
    });

    test('postForm sends an urlencoded body with the form content type',
        () async {
      Options? opts;
      Uri? posted;
      final http = httpWith((uri, options) async {
        posted = uri;
        opts = options;
        return Response<List<int>>(
          requestOptions: RequestOptions(path: uri.toString()),
          statusCode: 200,
          data: const Utf8Encoder().convert('ok'),
        );
      });

      final bytes = await http.postForm(
        Uri.parse('https://www.example.com/search'),
        {'q': 'lazy prince', 'cmd': 'Search'},
      );
      expect(utf8.decode(bytes), 'ok');
      expect(posted.toString(), 'https://www.example.com/search');
      expect(opts!.method, 'POST');
      expect(opts!.contentType, 'application/x-www-form-urlencoded');
      final body = opts!.extra?['safe_http_body'] as String;
      // Dart's Uri.queryParameters form-encodes spaces as '+' (HTML form
      // convention — servers decode both this and %20).
      expect(body, contains('q=lazy+prince'));
      expect(body, contains('cmd=Search'));
    });

    test('empty referer never reaches the wire (1668manga CDN 403s any '
        'request whose headers include a Referer)', () async {
      Options? opts;
      final http = httpWith((uri, options) async {
        opts = options;
        return Response<List<int>>(
          requestOptions: RequestOptions(path: uri.toString()),
          statusCode: 200,
          data: const Utf8Encoder().convert('ok'),
        );
      });
      await http.getBytes(Uri.parse('https://www.example.com/img'),
          referer: '');
      expect(opts!.headers?.containsKey('Referer') ?? false, isFalse);
    });
  });

  group('DoH fallback for resolver-blocked hosts (2026-11-07)', () {
    // `.invalid` always answers NXDOMAIN without depending on which
    // resolver the test machine has — the same shape as the ISP lying
    // about slow-manga.net.
    test('system-resolver failure escalates to DoH and the fetch runs',
        () async {
      Uri? fetched;
      Uri? dohAsked;
      final http = SafeHttp(
        rateLimiter: RateLimiter(seed: 1),
        fetcher: (uri, options) async {
          fetched = uri;
          return Response<List<int>>(
            requestOptions: RequestOptions(path: uri.toString()),
            statusCode: 200,
            data: const Utf8Encoder().convert('via-doh'),
          );
        },
        delay: (_) async {},
        dns: DnsFallback(
          fetchJson: (uri) async {
            dohAsked = uri;
            return jsonEncode({
              'Status': 0,
              'Answer': [
                {'name': 'blocked.invalid.', 'type': 1, 'data': '104.21.64.125'},
              ],
            });
          },
        ),
      );

      final text =
          await http.getHtml(Uri.parse('https://blocked.invalid/'));
      expect(text, 'via-doh');
      expect(fetched.toString(), 'https://blocked.invalid/');
      expect(dohAsked!.host, 'cloudflare-dns.com');
    });

    test('DoH failure surfaces the DNS error (host stays unreachable)',
        () async {
      final http = SafeHttp(
        rateLimiter: RateLimiter(seed: 1),
        fetcher: (uri, options) => throw StateError('must not fetch'),
        delay: (_) async {},
        dns: DnsFallback(fetchJson: (uri) async => null),
      );

      await expectLater(
        () => http.getHtml(Uri.parse('https://blocked.invalid/')),
        throwsA(isA<NetException>()),
      );
    });

    test('a DoH answer pointing at private space is still rejected',
        () async {
      final http = SafeHttp(
        rateLimiter: RateLimiter(seed: 1),
        fetcher: (uri, options) => throw StateError('must not fetch'),
        delay: (_) async {},
        dns: DnsFallback(
          fetchJson: (uri) async => jsonEncode({
            'Status': 0,
            'Answer': [
              {'name': 'blocked.invalid.', 'type': 1, 'data': '192.168.0.10'},
            ],
          }),
        ),
      );

      await expectLater(
        () => http.getHtml(Uri.parse('https://blocked.invalid/')),
        throwsA(isA<NetException>()),
      );
    });
  });

  group('SafeHttp URL validation (Plan/04 §2)', () {
    final http = SafeHttp(rateLimiter: RateLimiter(seed: 1));

    Future<void> expectRejected(String url) async {
      // getBytes validates before any network touch: a rejection proves the
      // guard fired (no listener needed).
      await expectLater(
        () => http.getBytes(Uri.parse(url)),
        throwsA(isA<NetException>()),
      );
    }

    test('rejects file:// and ftp://', () async {
      await expectRejected('file:///C:/Windows/win.ini');
      await expectRejected('ftp://example.com/pub');
    });

    test('rejects localhost and loopback', () async {
      await expectRejected('http://localhost/');
      await expectRejected('http://sub.localhost/');
      await expectRejected('http://127.0.0.1/');
      await expectRejected('http://127.8.9.10/');
      await expectRejected('http://[::1]/');
    });

    test('rejects unspecified and private ranges', () async {
      await expectRejected('http://0.0.0.0/');
      await expectRejected('http://[::]/');
      await expectRejected('http://10.0.0.1/');
      await expectRejected('http://172.16.0.1/');
      await expectRejected('http://172.31.255.255/');
      await expectRejected('http://192.168.1.1/');
      await expectRejected('http://169.254.169.254/'); // cloud metadata
      await expectRejected('http://169.254.1.1/'); // link-local
      await expectRejected('http://[fe80::1]/');
      await expectRejected('http://[fc00::1]/');
      await expectRejected('http://[fd12::1]/');
    });

    test('getHtml decodes UTF-8 (Thai text intact)', () async {
      // Regression: getHtml once decoded as Latin-1, mojibake-ing every
      // Thai string from the sites (titles, tags, ตอนที่ labels, dates).
      const thai = '<title>มังงะ ตอนที่ 155.5 มิถุนายน</title>';
      final utf8Bytes = Uint8List.fromList(const Utf8Encoder().convert(thai));
      final http = SafeHttp(
        rateLimiter: RateLimiter(seed: 1),
        fetcher: (uri, options) async => Response<List<int>>(
          requestOptions: RequestOptions(path: uri.toString()),
          statusCode: 200,
          data: utf8Bytes,
        ),
        delay: (_) async {},
      );
      final html = await http.getHtml(Uri.parse('https://www.example.com/x'));
      expect(html, thai);
    });
  });

  group('RateLimiter (Plan/04 §4)', () {
    test('strict host: 5 rapid acquires never exceed 2 concurrent', () async {
      final limiter = RateLimiter(seed: 7);
      var inFlight = 0;
      var maxInFlight = 0;

      Future<void> task() async {
        final release = await limiter.acquire('www.example.com');
        inFlight++;
        maxInFlight = maxInFlight > inFlight ? maxInFlight : inFlight;
        await Future<void>.delayed(const Duration(milliseconds: 30));
        inFlight--;
        release();
      }

      await Future.wait([task(), task(), task(), task(), task()]);
      expect(maxInFlight, lessThanOrEqualTo(2));
    });

    test('observes the min gap between starts on one host', () async {
      final limiter = RateLimiter(seed: 7);
      final starts = <int>[];

      Future<void> task() async {
        final release = await limiter.acquire('gap.example.com');
        starts.add(DateTime.now().millisecondsSinceEpoch);
        await Future<void>.delayed(const Duration(milliseconds: 5));
        release();
      }

      // 3 sequential-ish tasks: start gaps must be >= ~700ms minus jitter
      // slop (jitter only ever delays, never advances).
      final sw = Stopwatch()..start();
      await Future.wait([task(), task(), task()]);
      final wall = sw.elapsedMilliseconds;
      expect(starts.length, 3);
      expect(
        wall,
        greaterThanOrEqualTo(1300),
        reason: '3 starts on a strict host need >= 2 gaps of 700ms',
      );
    });

    test('image-class hosts get relaxed rules', () async {
      final limiter = RateLimiter(seed: 7);
      // Static list only since 2026-12-06 (registerImageHost is gone; the
      // image flag on acquire() covers every other host).
      expect(limiter.isImageHost('image.cdend.com'), isTrue);
      expect(limiter.isImageHost('deep.image.cdend.com'), isTrue);
      expect(limiter.isImageHost('www.go-manga.com'), isFalse);

      var inFlight = 0;
      var maxInFlight = 0;
      Future<void> task() async {
        final release = await limiter.acquire('image.cdend.com');
        inFlight++;
        maxInFlight = maxInFlight > inFlight ? maxInFlight : inFlight;
        // Hold long enough that even worst-case jitter (+300ms per gap)
        // leaves 3+ tasks overlapping: last start <= 3*(200+300) = 1500ms,
        // first release at 1000ms — tasks 2..4 are all still in flight.
        await Future<void>.delayed(const Duration(milliseconds: 1000));
        inFlight--;
        release();
      }

      await Future.wait([task(), task(), task(), task()]);
      expect(
        maxInFlight,
        greaterThanOrEqualTo(3),
        reason: 'image hosts allow 4 concurrent',
      );
    });

    test('different hosts do not queue behind each other', () async {
      final limiter = RateLimiter(seed: 7);
      final sw = Stopwatch()..start();
      final release1 = await limiter.acquire('a.example.com');
      final release2 = await limiter.acquire('b.example.com');
      expect(sw.elapsedMilliseconds, lessThan(500));
      release1();
      release2();
    });
  });

  group('parseChapterNumber (L4)', () {
    test('Thai forms', () {
      expect(parseChapterNumber('ตอนที่ 922'), 922);
      expect(parseChapterNumber('ตอนที่ 155.5'), 155.5);
      expect(parseChapterNumber('- ตอนที่ 9 [จบ]'), 9);
      expect(parseChapterNumber('ตอน 12'), 12);
    });
    test('English forms', () {
      expect(parseChapterNumber('Chapter 45'), 45);
      expect(parseChapterNumber('chapter 45'), 45);
      expect(parseChapterNumber('Ch. 7'), 7);
      expect(parseChapterNumber('Ch 7'), 7);
    });
    test('bare numbers and fallbacks', () {
      expect(parseChapterNumber('920'), 920);
      expect(parseChapterNumber('Episode 3.2 — finale'), 3.2);
      expect(parseChapterNumber('no number here'), isNull);
    });
  });

  group('parseSiteDate', () {
    test('Thai month names', () {
      // Date-only strings anchor at LOCAL 20:00 (evening drop cluster —
      // see parseSiteDate doc), so round-trip through the local zone.
      final ms = parseSiteDate('มิถุนายน 8, 2026');
      final dt = DateTime.fromMillisecondsSinceEpoch(ms!);
      expect((dt.year, dt.month, dt.day, dt.hour), (2026, 6, 8, 20));
    });
    test('English months and ISO', () {
      final dt = DateTime.fromMillisecondsSinceEpoch(
        parseSiteDate('June 8, 2026')!,
      );
      expect((dt.year, dt.month, dt.day, dt.hour), (2026, 6, 8, 20));
      final iso = DateTime.fromMillisecondsSinceEpoch(
        parseSiteDate('2026-06-08')!,
      );
      expect((iso.year, iso.month, iso.day, iso.hour), (2026, 6, 8, 20));
    });
    test('relative Thai + English stamps (2026-10-22)', () {
      const now = 1700000000000;
      expect(
        parseSiteDate('16 ชั่วโมงที่แล้ว', nowMs: now),
        now - 16 * 3600000,
      );
      expect(parseSiteDate('3 วันที่แล้ว', nowMs: now), now - 3 * 86400000);
      expect(parseSiteDate('45 นาทีที่แล้ว', nowMs: now), now - 45 * 60000);
      expect(parseSiteDate('2 weeks ago', nowMs: now), now - 14 * 86400000);
      // The absolute matchers must not misread a date string as relative.
      expect(parseSiteDate('มิถุนายน 8, 2026', nowMs: now), isNotNull);
    });
    test('garbage → null', () {
      expect(parseSiteDate('3 วันก่อน'), isNull);
      expect(parseSiteDate(''), isNull);
    });
    test('numeric day/month/year (nano-manga classic rows, 2026-11-01)', () {
      final dt = DateTime.fromMillisecondsSinceEpoch(
        parseSiteDate('17/10/2026')!,
      );
      expect((dt.year, dt.month, dt.day, dt.hour), (2026, 10, 17, 20));
      // Partial / invalid ratios never parse.
      expect(parseSiteDate('17/13/2026'), isNull); // month 13
      expect(parseSiteDate('3/10'), isNull); // no year
      expect(parseSiteDate('17/10/26'), isNull); // 2-digit year
    });
  });

  group('parseRelativeStamp (homepage grid labels, 2026-10-22)', () {
    test('bare Thai labels with and without the marker', () {
      const now = 1700000000000;
      expect(parseRelativeStamp('6 ชั่วโมง', nowMs: now), now - 6 * 3600000);
      expect(parseRelativeStamp('2 นาที', nowMs: now), now - 2 * 60000);
      expect(
        parseRelativeStamp('38 วินาที ที่แล้ว', nowMs: now),
        now - 38 * 1000,
      );
      expect(parseRelativeStamp('5 วัน', nowMs: now), now - 5 * 86400000);
      expect(parseRelativeStamp('garbage'), isNull);
    });

    test('parseSiteDate still demands the marker (never misreads dates)', () {
      const now = 1700000000000;
      expect(parseSiteDate('6 ชั่วโมง', nowMs: now), isNull);
    });
  });
}
