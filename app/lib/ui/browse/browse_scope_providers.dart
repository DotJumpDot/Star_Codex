import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/providers.dart'
    show browseRepoProvider, foregroundGuardProvider;
import '../../core/settings_provider.dart';
import '../../data/sources/source_registry.dart';
import 'browse_controller.dart';

/// Controllers of the single-tab feed universes added 2026-12-03 (they
/// live here so `browse_controller.dart` stays at its size limit). Each
/// owns its own feed/search state; the shared `browse_feed_popular`
/// toggle and the settings wiring mirror the three older scopes.

/// WEBTOON tab (webtoons.com/th) — one source, free Originals + Canvas.
final webtoonBrowseControllerProvider =
    StateNotifierProvider<BrowseController, BrowseState>(
  (ref) => _scoped(ref, webtoonSourceIds),
);

/// Bookstore tab — the coin shops' free tiers. Yaoi titles are dropped
/// while the Mix setting allows (default on — the user asked for the
/// same filter here, 2026-12-03).
final bookstoreBrowseControllerProvider =
    StateNotifierProvider<BrowseController, BrowseState>(
  (ref) => _scoped(
    ref,
    bookstoreSourceIds,
    hideYaoi: () =>
        ref.read(settingsProvider).getBool('mix_hide_yaoi', true),
    fairUndated: true,
  ),
);

BrowseController _scoped(
  Ref ref,
  Set<String> sourceIds, {
  bool Function()? hideYaoi,
  bool fairUndated = false,
}) {
  return BrowseController(
    ref.watch(browseRepoProvider),
    scopeSourceIds: sourceIds,
    initialFeedPopular:
        ref.read(settingsProvider).getBool('browse_feed_popular', false),
    hideYaoiResolver: hideYaoi,
    fairUndated: fairUndated,
    guard: ref.watch(foregroundGuardProvider),
    onFeedPopularChanged: (popular) => unawaited(
      ref
          .read(settingsProvider.notifier)
          .set('browse_feed_popular', popular ? '1' : '0'),
    ),
  );
}
