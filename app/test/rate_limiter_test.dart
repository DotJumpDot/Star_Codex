import 'dart:async';
import 'dart:typed_data';

// fake_async ships inside flutter_test's own dependency tree but is not a
// declared dev_dependency of the app; importing it directly is what makes
// the timer tests below deterministic instead of sleep-based.
// ignore: depend_on_referenced_packages
import 'package:fake_async/fake_async.dart';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter_test/flutter_test.dart';

import 'package:star_codex/core/net/rate_limiter.dart';
import 'package:star_codex/core/net/safe_http.dart';

/// Records every acquire() so a test can see which flag [SafeHttp] passed.
class _SpyLimiter extends RateLimiter {
  _SpyLimiter() : super(seed: 1);

  final List<({String host, bool image})> calls = [];

  @override
  Future<Future<void> Function()> acquire(String host, {bool image = false}) async {
    calls.add((host: host, image: image));
    return () async {};
  }
}

/// Clock that follows fake time. `DateTime.now()` does NOT advance with
/// FakeAsync's timers, so without this every gate would recompute the same
/// wait and no queued request would ever start.
int Function() _fakeClock(FakeAsync async) =>
    () => 1000000 + async.elapsed.inMilliseconds;

/// Launches [n] acquires of one host and counts the starts that fit in the
/// next 3 s of fake time (the throughput number in the report).
int _startsIn3s(
  FakeAsync async,
  RateLimiter limiter,
  String host, {
  required bool image,
}) {
  final starts = <Duration>[];
  Future<void> task() async {
    final release = await limiter.acquire(host, image: image);
    starts.add(async.elapsed);
    release();
  }

  for (var i = 0; i < 20; i++) {
    unawaited(task());
  }
  async.elapse(const Duration(seconds: 3));
  return starts.length;
}

void main() {
  group('RateLimiter image queue (2026-12-06)', () {
    test('(a) an image request on an unlisted host uses the image rule', () {
      fakeAsync((async) {
        final limiter = RateLimiter(seed: 1, clockMs: _fakeClock(async));
        var starts = 0;

        Future<void> task() async {
          final release =
              await limiter.acquire('img-unlisted.example.com', image: true);
          starts++;
          release();
        }

        unawaited(task());
        unawaited(task());
        async.flushMicrotasks();
        expect(starts, 1, reason: 'the first image request starts at once');

        async.elapse(const Duration(milliseconds: 199));
        expect(starts, 1, reason: '199 ms is inside the 200 ms image gap');

        async.elapse(const Duration(milliseconds: 301));
        expect(starts, 2, reason: 'the second start lands by 500 ms');

        final countLimiter =
            RateLimiter(seed: 1, clockMs: _fakeClock(async));
        final count = _startsIn3s(
            async, countLimiter, 'count-img.example.com',
            image: true);
        debugPrint('RATE_LIMITER image-rule starts in 3 s: $count');
        async.flushTimers();
      });
    });

    test('(b) page requests on the same unlisted host keep the strict rule',
        () {
      fakeAsync((async) {
        final limiter = RateLimiter(seed: 1, clockMs: _fakeClock(async));
        var starts = 0;

        Future<void> task() async {
          final release = await limiter.acquire('page-unlisted.example.com');
          starts++;
          release();
        }

        unawaited(task());
        unawaited(task());
        async.flushMicrotasks();
        expect(starts, 1);

        async.elapse(const Duration(milliseconds: 699));
        expect(starts, 1, reason: '699 ms is inside the 700 ms strict gap');

        async.elapse(const Duration(milliseconds: 301));
        expect(starts, 2, reason: 'the second start lands by 1000 ms');

        final countLimiter =
            RateLimiter(seed: 1, clockMs: _fakeClock(async));
        final count = _startsIn3s(
            async, countLimiter, 'count-page.example.com',
            image: false);
        debugPrint('RATE_LIMITER strict-rule starts in 3 s: $count');
        async.flushTimers();
      });
    });

    test('(c) an image request never waits behind that host\'s pages', () {
      fakeAsync((async) {
        final limiter = RateLimiter(seed: 1, clockMs: _fakeClock(async));
        final held = <Future<void> Function()>[];
        var pageStarts = 0;

        Future<void> page() async {
          final release = await limiter.acquire('mixed.example.com');
          pageStarts++;
          held.add(release); // held → 2 in flight, the rest waiting
        }

        for (var i = 0; i < 3; i++) {
          unawaited(page());
        }
        async.flushMicrotasks();
        expect(pageStarts, 1);
        // The 2nd strict slot opens only after the 700 ms gap, so let one
        // fake second pass before calling the queue "full".
        async.elapse(const Duration(milliseconds: 1000));
        expect(pageStarts, 2, reason: 'strict = 2 concurrent');

        var imageStarts = 0;
        Future<void> image() async {
          final release =
              await limiter.acquire('mixed.example.com', image: true);
          imageStarts++;
          release();
        }

        final elapsedBefore = async.elapsed;
        unawaited(image());
        async.flushMicrotasks();
        expect(imageStarts, 1, reason: 'own image gate: zero wait');
        expect(async.elapsed, elapsedBefore,
            reason: 'the page backlog did not delay it');

        for (final release in held) {
          release();
        }
        async.elapse(const Duration(milliseconds: 1000));
        expect(pageStarts, 3, reason: 'the queued page still runs');
      });
    });

    test('(d) a listed image host keeps the image rule without the flag', () {
      fakeAsync((async) {
        final limiter = RateLimiter(seed: 1, clockMs: _fakeClock(async));
        expect(limiter.isImageHost('image.cdend.com'), isTrue);

        var starts = 0;
        Future<void> task() async {
          final release = await limiter.acquire('image.cdend.com');
          starts++;
          release();
        }

        unawaited(task());
        unawaited(task());
        async.flushMicrotasks();
        expect(starts, 1);

        async.elapse(const Duration(milliseconds: 199));
        expect(starts, 1, reason: 'still the 200 ms image gap, not 700 ms');
        async.elapse(const Duration(milliseconds: 301));
        expect(starts, 2);
      });
    });

    test('(e) SafeHttp forwards the image flag only from getBytes', () async {
      final limiter = _SpyLimiter();
      final http = SafeHttp(
        rateLimiter: limiter,
        fetcher: (uri, options) async => Response<List<int>>(
          requestOptions: RequestOptions(path: uri.toString()),
          statusCode: 200,
          data: Uint8List.fromList(const [1, 2, 3]),
        ),
        delay: (_) async {},
      );

      // www.example.com: SafeHttp resolves the host for real, so an
      // invented name would fail its DNS preflight before the limiter.
      await http.getBytes(
        Uri.parse('https://www.example.com/cover.jpg'),
        image: true,
      );
      await http.getHtmlPage(Uri.parse('https://www.example.com/page'));

      expect(limiter.calls, hasLength(2));
      expect(limiter.calls[0].host, 'www.example.com');
      expect(limiter.calls[0].image, isTrue,
          reason: 'getBytes(image: true) must reach the limiter');
      expect(limiter.calls[1].image, isFalse,
          reason: 'a page fetch keeps the strict queue');
    });
  });
}
