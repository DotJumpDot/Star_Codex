import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/providers.dart';
import '../../core/settings_provider.dart';
import '../../data/sources/source_registry.dart' show BrowseScope;
import '../browse/browse_screen.dart';
import '../downloads/offline_screen.dart';
import '../library/history_screen.dart';
import '../library/library_screen.dart';
import '../settings/settings_screen.dart';
import 'app_drawer.dart';
import 'search_overlay.dart';

/// Navigation shell: navigation is the LEFT drawer (hamburger on every tab
/// header, edge-swipe opt-in via `nav_edge_swipe`) and the global search
/// overlay slides in top-right. Tab 1 is the Search Mix page
/// (mangary/whytoon — normal + 18+ mixed catalogs, own universe), tab 2
/// the Doujin (18+) page, tab 3 WEBTOON (webtoons.com/th), tab 4 the
/// Bookstore (coin shops, free chapters only) — all scoped BrowseScreens
/// (user requests 2026-10-19 + 2026-10-28 + 2026-12-03; Settings stays
/// last).
///
/// The tabs live in a LAZY IndexedStack: a tab is mounted the first
/// time it is selected and stays mounted afterwards (its state and scroll
/// position survive every later switch); until then its slot holds an
/// empty box. Before 2026-11-30 all seven were built on the first frame,
/// so all three Browse pages requested ~20 sites at once at cold start
/// while only the main tab was visible — the front-door feed competed
/// with Mix/18+ traffic for the network gate, the CPU and the image cache.
class NavigationShell extends ConsumerStatefulWidget {
  const NavigationShell({super.key});

  /// Page order — MUST match the `kTab*` indices in core/providers.dart.
  static const _pages = <Widget>[
    BrowseScreen(),
    BrowseScreen(scope: BrowseScope.mix),
    BrowseScreen(scope: BrowseScope.adult),
    BrowseScreen(scope: BrowseScope.webtoon),
    BrowseScreen(scope: BrowseScope.bookstore),
    LibraryScreen(),
    HistoryScreen(),
    OfflineScreen(),
    SettingsScreen(),
  ];

  @override
  ConsumerState<NavigationShell> createState() => _NavigationShellState();
}

class _NavigationShellState extends ConsumerState<NavigationShell> {
  /// Tabs mounted so far. Slot 0 (Browse) is the front door.
  final _visited = <int>{kTabBrowse};

  @override
  Widget build(BuildContext context) {
    final index = ref.watch(tabIndexProvider);
    final edgeSwipe =
        ref.watch(settingsProvider).getBool('nav_edge_swipe', false);
    // No setState: a new index always arrives through the watch above, so
    // this build is already the rebuild that has to mount the tab.
    _visited.add(index);
    return Scaffold(
      key: ref.watch(shellScaffoldKeyProvider),
      drawerEnableOpenDragGesture: edgeSwipe,
      drawer: AppNavDrawer(current: index),
      body: Stack(
        children: [
          _TabFade(
            index: index,
            child: IndexedStack(
              index: index,
              children: [
                for (var i = 0; i < NavigationShell._pages.length; i++)
                  // Only the VISIBLE tab's cover heroes may fly: every
                  // visited tab stays mounted, and a tag must exist once
                  // per route (the same series can sit in Library AND in
                  // Browse) — the hero collector skips disabled HeroModes
                  // but NOT offstage widgets (CoverHero).
                  HeroMode(
                    enabled: i == index,
                    child: _visited.contains(i)
                        ? NavigationShell._pages[i]
                        : const SizedBox.shrink(),
                  ),
              ],
            ),
          ),
          const SearchOverlay(),
        ],
      ),
    );
  }
}

/// Short fade-in of the incoming tab on every switch — the incoming half
/// of Material's fade-through (the outgoing tab is swapped out instantly
/// because the IndexedStack keeps every tab's state alive). At rest the
/// opacity is exactly 1, which paints the child directly with no layer.
/// Honors the system "remove animations" setting.
class _TabFade extends StatefulWidget {
  const _TabFade({required this.index, required this.child});

  final int index;

  /// Identity of the visible tab — only a CHANGE restarts the fade, so
  /// unrelated shell rebuilds (a settings write) never flicker.
  final Widget child;

  @override
  State<_TabFade> createState() => _TabFadeState();
}

class _TabFadeState extends State<_TabFade>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 180),
    value: 1,
  );
  late final CurvedAnimation _opacity =
      CurvedAnimation(parent: _controller, curve: Curves.easeOut);

  @override
  void didUpdateWidget(_TabFade oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.index != widget.index) _controller.forward(from: 0);
  }

  @override
  void dispose() {
    _opacity.dispose();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      FadeTransition(opacity: _opacity, child: widget.child);
}
