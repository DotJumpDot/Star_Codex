import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/providers.dart' show browseRepoProvider;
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

BrowseController _scoped(
  Ref ref,
  Set<String> sourceIds, {
  bool Function()? hideYaoi,
}) {
  return BrowseController(
    ref.watch(browseRepoProvider),
    scopeSourceIds: sourceIds,
    initialFeedPopular:
        ref.read(settingsProvider).getBool('browse_feed_popular', false),
    hideYaoiResolver: hideYaoi,
    onFeedPopularChanged: (popular) => unawaited(
      ref
          .read(settingsProvider.notifier)
          .set('browse_feed_popular', popular ? '1' : '0'),
    ),
  );
}
