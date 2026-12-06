// fake_async ships inside flutter_test's own dependency tree but is not a
// declared dev_dependency of the app; importing it directly is what makes
// the settle-window tests below deterministic instead of sleep-based.
// ignore: depend_on_referenced_packages
import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:star_codex/core/foreground_guard.dart';

/// Background jobs yield while a reader is on screen (2026-12-06, user
/// report: reading right after opening the app lagged for 1–5 minutes).
void main() {
  const settle = Duration(seconds: 3);

  test('no reader: completes at once and is not counted as a pause', () async {
    final g = ForegroundGuard();
    expect(g.active, isFalse);
    var done = false;
    g.waitForBackground().then((_) => done = true);
    expect(done, isFalse, reason: 'still a future — one microtask, no timer');
    await Future<void>.delayed(Duration.zero);
    expect(done, isTrue);
    expect(g.debugPauses, 0);
  });

  test('a reader parks jobs; they resume after the settle', () {
    fakeAsync((async) {
      final g = ForegroundGuard(settle: settle);
      g.enter();
      expect(g.active, isTrue);
      var resumed = false;
      g.waitForBackground().then((_) => resumed = true);

      async.elapse(const Duration(minutes: 45));
      expect(resumed, isFalse,
          reason: 'a long read must not be interrupted by the backlog');
      expect(g.debugPauses, 1);

      g.exit();
      expect(g.active, isFalse);
      async.elapse(settle - const Duration(milliseconds: 1));
      expect(resumed, isFalse,
          reason: 'the back navigation is not hit by the whole backlog');
      async.elapse(const Duration(milliseconds: 1));
      expect(resumed, isTrue);
      // Released: the next job does not wait any more.
      expect(g.debugPauses, 1);
      g.waitForBackground();
      expect(g.debugPauses, 1);
    });
  });

  test('reader → reader handover never releases in between', () {
    fakeAsync((async) {
      final g = ForegroundGuard(settle: Duration.zero);
      g.enter();
      var resumed = false;
      g.waitForBackground().then((_) => resumed = true);

      // A chapter switch: the successor's initState runs BEFORE the
      // predecessor's dispose (the system-bars handover window).
      g.enter();
      g.exit();
      async.elapse(const Duration(seconds: 10));
      expect(g.active, isTrue);
      expect(resumed, isFalse, reason: 'the backlog must not slip through');

      g.exit();
      async.elapse(Duration.zero);
      expect(resumed, isTrue);
    });
  });

  test('re-opened inside the settle window: the backlog keeps waiting', () {
    fakeAsync((async) {
      final g = ForegroundGuard(settle: settle);
      g.enter();
      var resumed = false;
      g.waitForBackground().then((_) => resumed = true);

      g.exit();
      async.elapse(const Duration(seconds: 1));
      g.enter(); // straight back into another chapter
      async.elapse(const Duration(minutes: 5));
      expect(resumed, isFalse);

      g.exit();
      async.elapse(settle);
      expect(resumed, isTrue);
    });
  });

  test('a job arriving during the settle still waits', () {
    fakeAsync((async) {
      final g = ForegroundGuard(settle: settle);
      g.enter();
      g.waitForBackground();
      g.exit();
      async.elapse(const Duration(seconds: 1));

      var late = false;
      g.waitForBackground().then((_) => late = true);
      async.elapse(const Duration(seconds: 1));
      expect(late, isFalse);
      async.elapse(const Duration(seconds: 1));
      expect(late, isTrue);
    });
  });

  test('a reader nobody waits on leaves no timer; a stale exit is a no-op',
      () {
    fakeAsync((async) {
      final g = ForegroundGuard(settle: settle);
      g.exit(); // stale — never negative
      expect(g.active, isFalse);
      g.enter();
      g.exit();
      expect(g.active, isFalse);
      async.elapse(const Duration(minutes: 1));
      // fakeAsync fails the test if a timer were still pending here.
    });
  });
}
