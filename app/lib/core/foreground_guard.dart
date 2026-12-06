import 'dart:async';

import 'package:flutter/foundation.dart' show debugPrint, kDebugMode;

/// Background jobs yield to the reader (2026-12-06, user report: opening
/// the app and going straight into a chapter felt laggy for 1–5 minutes).
///
/// A cold start kicks off several sweeps that each fetch and parse page
/// after page — the feed's card backfill from the first emission, the
/// cache integrity scan at 30 s, the library update check at 45 s. Every
/// HTML parse runs on the UI isolate (one real page = 15–150 ms on a
/// phone), so for as long as those sweeps ran, page turns stuttered.
///
/// The readers raise this signal for exactly as long as they are on
/// screen; a background job awaits [waitForBackground] between its units
/// of work. Nothing is cancelled: a parked job resumes where it stopped
/// once the last reader closes — after a short [settle], so the back
/// navigation is not hit by the whole backlog at once.
///
/// A depth counter, not a flag: a reader→reader replacement (chapter
/// switch, mode flip) builds the successor BEFORE the predecessor's
/// dispose runs — the same handover window the system-bars code handles
/// (`readerHandsOverSystemBars`) — and the backlog must not slip through
/// that gap.
class ForegroundGuard {
  ForegroundGuard({this.settle = const Duration(seconds: 3)});

  /// How long after the last reader closes before parked jobs resume.
  final Duration settle;

  int _depth = 0;

  /// Completed when background work may run again. Created lazily —
  /// only when a job actually has to wait — so a reader nobody waits on
  /// never leaves a timer behind (widget tests run under FakeAsync).
  Completer<void>? _resumed;
  Timer? _settleTimer;

  /// Test hook: how many times a job really parked.
  int debugPauses = 0;

  /// A reader is on screen.
  bool get active => _depth > 0;

  /// The reader's `initState`.
  void enter() {
    _depth++;
    // Re-opened inside the settle window: the backlog keeps waiting.
    _settleTimer?.cancel();
    _settleTimer = null;
  }

  /// The reader's `dispose`. A stale call (no matching [enter]) is a
  /// no-op rather than a negative count.
  void exit() {
    if (_depth == 0) return;
    if (--_depth > 0) return;
    if (_resumed == null) return; // nobody parked — nothing to release
    _settleTimer = Timer(settle, _release);
  }

  void _release() {
    _settleTimer = null;
    final c = _resumed;
    _resumed = null;
    if (kDebugMode) debugPrint('FGGUARD release');
    if (c != null && !c.isCompleted) c.complete();
  }

  /// Completes when background work may run. With no reader open this is
  /// an already-completed future; otherwise it completes once the last
  /// reader has been gone for [settle].
  ///
  /// Debug builds log `FGGUARD park` / `FGGUARD release` — on-device
  /// evidence that the startup sweeps really wait for the reader.
  Future<void> waitForBackground() {
    if (_depth == 0 && _settleTimer == null) return Future<void>.value();
    debugPauses++;
    if (kDebugMode) debugPrint('FGGUARD park (#$debugPauses)');
    return (_resumed ??= Completer<void>()).future;
  }
}
