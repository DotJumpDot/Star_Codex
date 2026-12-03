import 'package:flutter/material.dart';

/// Shared-element cover flight between a list/grid card and the detail
/// page (user request 2026-12-03): tapping a cover makes it fly into the
/// detail hero instead of the page merely sliding in.
///
/// Why the path memory exists: a flight only starts when BOTH routes carry
/// a `Hero` with the same tag in the frame the route is pushed — but the
/// detail page's first frame is a skeleton (the series row loads from the
/// DB right after the push). So every cover that renders from a known
/// blob file "remembers" that path here, and the skeleton paints the
/// remembered file inside the Hero until the real cover takes over at the
/// same spot.
///
/// Invariants:
/// - A tag must exist at most ONCE per route subtree. The shell keeps
///   every visited tab alive, so it wraps each tab in a `HeroMode` that is
///   enabled only for the visible one, and the Browse list hands a tag to
///   the first card of each series only.
/// - The system "remove animations" setting disables the flight (same
///   rule as the shell's tab fade).
abstract final class CoverHero {
  static final Map<int, String> _paths = <int, String>{};

  static String tag(int seriesId) => 'series-cover-$seriesId';

  /// Called whenever a series cover is rendered from a blob file.
  static void rememberPath(int seriesId, String path) {
    _paths[seriesId] = path;
  }

  /// The blob file the cover was last rendered from, if any.
  static String? pathFor(int seriesId) => _paths[seriesId];

  @visibleForTesting
  static void forgetPaths() => _paths.clear();

  /// [child] wrapped in the flight `Hero` — or returned untouched when
  /// animations are disabled.
  static Widget wrap(
    BuildContext context, {
    required int seriesId,
    required Widget child,
  }) {
    if (MediaQuery.disableAnimationsOf(context)) return child;
    return Hero(tag: tag(seriesId), child: child);
  }
}
