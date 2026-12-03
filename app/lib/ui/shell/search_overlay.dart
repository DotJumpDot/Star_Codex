import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/i18n/i18n.dart';
import '../../core/providers.dart';
import '../browse/browse_controller.dart';
import '../../data/sources/source_registry.dart';

/// Tab index → browse scope. MUST mirror shell._pages (the kTab* order in
/// core/providers.dart): 0 main, 1 mix, 2 adult, 3 webtoon, 4 bookstore;
/// every other tab (library, history, offline, settings) searches the
/// main feed (the pre-Mix hardcoded `adultTab = 1` shipped a regression —
/// Mix searches landed on the hidden 18+ controller and 18+ searches
/// bounced to the main tab; user reports 2026-11-01).
BrowseScope browseScopeForTab(int tab) => switch (tab) {
      kTabMix => BrowseScope.mix,
      kTabAdult => BrowseScope.adult,
      kTabWebtoon => BrowseScope.webtoon,
      kTabBookstore => BrowseScope.bookstore,
      _ => BrowseScope.main,
    };

/// Global search overlay: slides in over every tab from the top right,
/// replacing the old inline browse search field. Submit (or a history
/// pick) jumps to the Browse tab and runs the merged search. Recent
/// queries list under the field while it is empty.
class SearchOverlay extends ConsumerStatefulWidget {
  const SearchOverlay({super.key});

  @override
  ConsumerState<SearchOverlay> createState() => _SearchOverlayState();
}

class _SearchOverlayState extends ConsumerState<SearchOverlay> {
  final _text = TextEditingController();
  final _focus = FocusNode();
  bool _animatingOut = false;

  /// Recent queries: null until the first open (a cold start must not
  /// spend a DB read on a sheet nobody opened yet), then the last LOADED
  /// list. It stays on screen while a reload is in flight — a Future
  /// swapped in on every open blanked the rows for the read's duration.
  List<String>? _history;

  @override
  void initState() {
    super.initState();
    // Re-read on every open: a submitted search is recorded elsewhere.
    ref.listenManual(searchOpenProvider, (prev, next) {
      if (next) _reloadHistory();
    });
  }

  @override
  void dispose() {
    _text.dispose();
    _focus.dispose();
    super.dispose();
  }

  Future<void> _reloadHistory() async {
    try {
      final rows =
          await ref.read(searchHistoryDaoProvider).recent(limit: 10);
      if (mounted) setState(() => _history = rows);
    } catch (_) {
      // Recent searches are optional chrome — keep what is on screen.
    }
  }

  Future<void> _removeQuery(String query) async {
    await ref.read(searchHistoryDaoProvider).delete(query);
    if (mounted) await _reloadHistory();
  }

  Future<void> _clearHistory() async {
    await ref.read(searchHistoryDaoProvider).clear();
    if (mounted) setState(() => _history = const []);
  }

  /// "Recent searches" header + rows while the field is empty and there is
  /// anything to show (empty list while `_history` is null = never opened).
  List<Widget> _historySection(BuildContext context) {
    final history = _history;
    if (history == null || history.isEmpty) return const [];
    return [
      Divider(height: 1, color: Theme.of(context).dividerColor),
      Padding(
        padding: const EdgeInsets.only(left: 16, right: 4),
        child: Row(
          children: [
            Expanded(
              child: Padding(
                padding: const EdgeInsets.only(top: 8, bottom: 4),
                child: Text(
                  t(context, 'browse.history'),
                  style: Theme.of(context).textTheme.labelSmall,
                ),
              ),
            ),
            // Clear every recent query (no confirm — low-stakes list).
            TextButton.icon(
              style: TextButton.styleFrom(
                visualDensity: VisualDensity.compact,
                padding: const EdgeInsets.symmetric(horizontal: 8),
              ),
              onPressed: _clearHistory,
              icon: const Icon(Icons.delete_sweep_outlined, size: 16),
              label: Text(
                t(context, 'browse.history_clear'),
                style: Theme.of(context).textTheme.labelSmall,
              ),
            ),
          ],
        ),
      ),
      for (final q in history)
        InkWell(
          onTap: () => _submit(q),
          child: Padding(
            padding: const EdgeInsets.only(left: 16),
            child: Row(
              children: [
                Icon(
                  Icons.history,
                  size: 16,
                  color: Theme.of(context).colorScheme.outline,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(q, maxLines: 1, overflow: TextOverflow.ellipsis),
                ),
                // Remove this one query. The row's InkWell is a plain tap
                // (no onDoubleTap ancestor), so the button keeps its tap.
                IconButton(
                  tooltip: t(context, 'browse.history_remove'),
                  visualDensity: VisualDensity.compact,
                  icon: const Icon(Icons.close, size: 18),
                  onPressed: () => _removeQuery(q),
                ),
                const SizedBox(width: 4),
              ],
            ),
          ),
        ),
      const SizedBox(height: 6),
    ];
  }

  void _close() {
    _focus.unfocus();
    setState(() => _animatingOut = true);
    // Let the slide-out finish before removing the subtree.
    Future.delayed(const Duration(milliseconds: 220), () {
      if (mounted) setState(() => _animatingOut = false);
    });
    ref.read(searchOpenProvider.notifier).state = false;
  }

  void _submit(String raw) {
    final q = raw.trim();
    if (q.isEmpty) return;
    _focus.unfocus();
    ref.read(searchOpenProvider.notifier).state = false;
    // Scope follows the tab the overlay was opened from: the search runs
    // on THAT tab's controller. Tab order = shell._pages (0 main, 1 mix,
    // 2 adult, 3 webtoon, 4 bookstore). The pre-Mix hardcoded `adultTab
    // = 1` sent Mix searches into the hidden 18+ controller (nothing
    // visibly happened) and bounced 18+ searches to the main tab (user
    // reports 2026-11-01).
    final scope = browseScopeForTab(ref.read(tabIndexProvider));
    if (scope == BrowseScope.main) {
      // A non-browse tab (library, history, …) shows the main results.
      ref.read(tabIndexProvider.notifier).state = kTabBrowse;
    }
    ref.read(browseControllerProviderFor(scope).notifier).submitSearch(q);
  }

  @override
  Widget build(BuildContext context) {
    final open = ref.watch(searchOpenProvider);
    if (!open && !_animatingOut) return const SizedBox.shrink();
    final slideIn = open && !_animatingOut;

    return Positioned.fill(
      child: GestureDetector(
        onTap: _close,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          curve: Curves.easeOut,
          color: slideIn ? Colors.black54 : Colors.transparent,
          child: Align(
            alignment: Alignment.topRight,
            child: AnimatedSlide(
              duration: const Duration(milliseconds: 220),
              curve: Curves.easeOutCubic,
              offset: slideIn ? Offset.zero : const Offset(1, 0),
              child: Material(
                elevation: 6,
                color: Theme.of(context).colorScheme.surfaceContainerLow,
                child: SizedBox(
                  width: MediaQuery.of(context).size.width,
                  child: SafeArea(
                    bottom: false,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            const SizedBox(width: 8),
                            const Icon(Icons.search, size: 22),
                            const SizedBox(width: 8),
                            Expanded(
                              child: TextField(
                                controller: _text,
                                focusNode: _focus,
                                autofocus: slideIn,
                                textInputAction: TextInputAction.search,
                                onSubmitted: _submit,
                                onChanged: (_) => setState(() {}),
                                style: Theme.of(context).textTheme.bodyLarge,
                                decoration: InputDecoration(
                                  border: InputBorder.none,
                                  hintText: t(context, 'browse.search_hint'),
                                ),
                              ),
                            ),
                            IconButton(
                              icon: Icon(
                                _text.text.isEmpty ? Icons.close : Icons.clear,
                                size: 22,
                              ),
                              onPressed: () {
                                if (_text.text.isEmpty) {
                                  _close();
                                } else {
                                  _text.clear();
                                  setState(() {});
                                }
                              },
                            ),
                          ],
                        ),
                        if (_text.text.isEmpty)
                          ..._historySection(context),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
