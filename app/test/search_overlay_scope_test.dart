import 'package:flutter_test/flutter_test.dart';

import 'package:star_codex/core/providers.dart';
import 'package:star_codex/data/sources/source_registry.dart';
import 'package:star_codex/ui/browse/browse_controller.dart';
import 'package:star_codex/ui/shell/search_overlay.dart';

/// The search overlay routes by the tab it was opened from. The mapping
/// MUST mirror shell._pages — inserting the Mix tab at index 1 (v1.5.0)
/// without updating the old hardcoded `adultTab = 1` sent Mix searches
/// to the hidden 18+ controller and bounced 18+ searches to main
/// (user reports 2026-11-01). Webtoon (2026-12-03) repeats the hazard:
/// every tab after it shifted by one.
void main() {
  test('browseScopeForTab mirrors shell page order', () {
    expect(browseScopeForTab(kTabBrowse), BrowseScope.main);
    expect(browseScopeForTab(kTabMix), BrowseScope.mix);
    expect(browseScopeForTab(kTabAdult), BrowseScope.adult);
    expect(browseScopeForTab(kTabWebtoon), BrowseScope.webtoon);
    expect(browseScopeForTab(kTabBookstore), BrowseScope.bookstore);
    // Non-browse tabs (library/history/offline/settings) never host the
    // overlay's scope — they fall back to the main browse.
    expect(browseScopeForTab(kTabLibrary), BrowseScope.main);
    expect(browseScopeForTab(kTabHistory), BrowseScope.main);
    expect(browseScopeForTab(kTabOffline), BrowseScope.main);
    expect(browseScopeForTab(kTabSettings), BrowseScope.main);
  });

  test('tab order stays unique, starts at Browse and ends at Settings', () {
    final order = [
      kTabBrowse,
      kTabMix,
      kTabAdult,
      kTabWebtoon,
      kTabBookstore,
      kTabLibrary,
      kTabHistory,
      kTabOffline,
      kTabSettings,
    ];
    expect(order.toSet().length, order.length,
        reason: 'two tabs must never share an index');
    expect(order, List.generate(order.length, (i) => i),
        reason: 'the kTab* block is a contiguous run, shell._pages maps 1:1');
  });

  test('source universes are disjoint and the new tabs leave main', () {
    const all = [
      'slow-manga',
      'nekopost',
      'mangary',
      'ntr-manga',
      'webtoon',
      'kairew',
      'pengi',
      'not-seeded-yet',
    ];
    expect(sourceIdsForScope(BrowseScope.webtoon, all), ['webtoon']);
    expect(sourceIdsForScope(BrowseScope.bookstore, all), ['kairew', 'pengi']);
    expect(
      sourceIdsForScope(BrowseScope.main, all),
      ['slow-manga', 'nekopost', 'not-seeded-yet'],
      reason: 'the main feed never requests a single-tab source',
    );
    expect(sourceIdsForScope(BrowseScope.mix, all), ['mangary']);
    expect(sourceIdsForScope(BrowseScope.adult, all), ['ntr-manga']);
    expect(isNormalSource('webtoon'), isFalse);
    expect(isNormalSource('kairew'), isFalse);
    expect(isNormalSource('slow-manga'), isTrue);
  });

  test('each scope resolves to its own controller provider', () {
    final providers = {
      for (final scope in BrowseScope.values)
        scope: browseControllerProviderFor(scope),
    };
    expect(providers.length, BrowseScope.values.length);
    expect(providers.values.toSet().length, BrowseScope.values.length,
        reason: 'two scopes must never share one controller');
  });
}
