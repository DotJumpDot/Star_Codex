import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/i18n/i18n.dart';
import '../../core/providers.dart';
import '../../data/repo/browse_repo.dart';
import '../../data/sources/source_registry.dart';
import '../detail/detail_screen.dart';
import '../shell/star_app_bar.dart';
import '../widgets/empty_state.dart';
import 'browse_controller.dart';
import 'filter_sheet.dart';
import 'result_card.dart';
import 'source_filter.dart';

/// Browse tab (Plan/08) — the front door. Search lives in the shared
/// header (opens the global overlay); the body is results only: filter +
/// site pickers in the app bar, one thin context row for genre mode /
/// failed sources.
///
/// [scope] picks the source universe: `main` (Search tab), `mix` (the
/// Search Mix tab — mangary/whytoon, normal+18+ side by side with the
/// default-on yaoi filter), `adult` (the Doujin 18+ page), `webtoon`
/// (webtoons.com/th), `bookstore` (coin shops, free chapters only, also
/// with the yaoi filter — 2026-12-03). Each scope has its own controller
/// so feeds/search/site sheets never leak across tabs (user request
/// 2026-10-19 + 2026-10-28 + 2026-12-03).
class BrowseScreen extends ConsumerStatefulWidget {
  const BrowseScreen({super.key, this.scope = BrowseScope.main});

  final BrowseScope scope;

  @override
  ConsumerState<BrowseScreen> createState() => _BrowseScreenState();
}

class _BrowseScreenState extends ConsumerState<BrowseScreen> {
  BrowseController get _controller =>
      ref.read(browseControllerProviderFor(widget.scope).notifier);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _controller.ensureLoaded();
    });
  }

  @override
  Widget build(BuildContext context) {
    final provider = browseControllerProviderFor(widget.scope);
    final state = ref.watch(provider);
    final allSources = ref.watch(sourcesProvider);
    final sources = allSources
        .where((s) => sourceIdsForScope(widget.scope, [s.id]).isNotEmpty)
        .toList(growable: false);
    final repo = ref.watch(browseRepoProvider);
    final controller = ref.read(provider.notifier);
    final visible = sortGroups(
      filterGroups(state.groups, state.filters),
      state.filters.sort,
      // Bookstore feed: undated cards sort inside their own round.
      undatedFollowNeighbours: controller.fairUndated,
    );
    // Cover → detail flight (CoverHero): a tag may exist once per route,
    // and two cards can enrich to the same series row — so only the FIRST
    // card of each materialized series carries it.
    final heroFirst = <int, int>{};
    for (var i = 0; i < visible.length; i++) {
      final id = visible[i].dbSeriesId;
      if (id != null) heroFirst.putIfAbsent(id, () => i);
    }

    final genreHeader =
        (state.mode == BrowseMode.genre &&
            state.genreSourceId != null &&
            state.genreTerm != null)
        ? '${repo.sourceById(state.genreSourceId!)?.name ?? state.genreSourceId}'
              ' · ${state.genreTerm}'
        : null;

    return Scaffold(
      appBar: starAppBar(
        context,
        ref: ref,
        title: Text(
          state.mode == BrowseMode.search
              ? state.query
              : t(context, 'browse.title'),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        actions: [
          // Exit search mode (user report 2026-10-24: once a search ran,
          // the tab was stuck on the results — no way back to the feed).
          if (state.mode == BrowseMode.search)
            IconButton(
              icon: const Icon(Icons.close),
              tooltip: t(context, 'browse.search_clear'),
              onPressed: controller.clearSearch,
            ),
          // Left of the site filter (user QA 2026-10-18): re-runs whatever
          // is showing — latest feed, search, or genre view.
          IconButton(
            icon: const Icon(Icons.refresh),
            tooltip: t(context, 'common.refresh'),
            onPressed: () => controller.retry(),
          ),
          SourceFilterButton(
            sources: sources,
            selectedIds: state.activeSourceIds,
            failedIds: state.failedSources,
            onToggle: controller.toggleSource,
            onAll: controller.clearSourceFilter,
            onGenre: (source, term) => controller.showGenre(source.id, term),
          ),
          IconButton(
            icon: Badge(
              isLabelVisible: !state.filters.isDefault,
              child: const Icon(Icons.tune),
            ),
            tooltip: t(context, 'browse.filter.title'),
            onPressed: () => showBrowseFilterSheet(context, provider),
          ),
        ],
      ),
      body: Column(
        children: [
          if (state.offline)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 6, 12, 0),
              child: Row(
                children: [
                  const Icon(Icons.cloud_off,
                      size: 15, color: Colors.orangeAccent),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      t(context, 'browse.offline_cached'),
                      style: Theme.of(context).textTheme.labelSmall
                          ?.copyWith(color: Colors.orangeAccent),
                    ),
                  ),
                ],
              ),
            ),
          if (genreHeader != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      '${t(context, 'browse.genre.label')}: $genreHeader',
                      style: Theme.of(context).textTheme.labelLarge,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    icon: const Icon(Icons.close, size: 18),
                    onPressed: controller.leaveGenre,
                  ),
                ],
              ),
            ),
          if (state.failedSources.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 4, 12, 0),
              child: Row(
                children: [
                  const Icon(
                    Icons.error_outline,
                    size: 15,
                    color: Colors.redAccent,
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      t(context, 'browse.sources_error'),
                      style: Theme.of(context).textTheme.labelSmall
                          ?.copyWith(color: Colors.redAccent),
                    ),
                  ),
                ],
              ),
            ),
          Expanded(
            child: state.loading && visible.isEmpty
                ? const _SkeletonList()
                : visible.isEmpty
                ? EmptyState(
                    icon: Icons.search_off,
                    message: t(context, 'browse.empty'),
                    action: OutlinedButton.icon(
                      icon: const Icon(Icons.refresh, size: 18),
                      label: Text(t(context, 'common.retry')),
                      onPressed: () => controller.retry(),
                    ),
                  )
                // No pull-to-refresh on Browse (user request 2026-11-30):
                // the toolbar refresh button already re-runs whatever is
                // showing, and the pull gesture kept firing by accident
                // while scrolling. Library/History/Offline keep theirs.
                : ListView.builder(
                    itemCount: visible.length,
                    itemBuilder: (context, i) {
                      final isLast = i == visible.length - 1;
                      if (isLast && !state.endReached && !state.loadingMore) {
                        WidgetsBinding.instance.addPostFrameCallback((_) {
                          controller.loadMore();
                        });
                      }
                      return Column(
                        children: [
                          ResultCard(
                            group: visible[i],
                            allGroups: state.groups,
                            sources: sources,
                            heroSeriesId: switch (visible[i].dbSeriesId) {
                              final id? when heroFirst[id] == i => id,
                              _ => null,
                            },
                            onTap: () => Navigator.of(context).push(
                              MaterialPageRoute(
                                // Detail opens from a browse card too
                                // (doc 09): the row materializes on load
                                // via the controller's DetailKey.forGroup
                                // (the previous nested-ProviderScope
                                // override tripped riverpod's dependency
                                // check — see PLAN_NOTES on-device QA).
                                builder: (_) => DetailScreen.fromGroup(
                                  visible[i],
                                  heroSeriesId: visible[i].dbSeriesId,
                                ),
                              ),
                            ),
                            onLongPress: () =>
                                _quickActions(context, visible[i]),
                          ),
                          if (isLast && state.loadingMore)
                            const Padding(
                              padding: EdgeInsets.all(12),
                              child: SizedBox(
                                width: 22,
                                height: 22,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              ),
                            ),
                        ],
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }

  /// Long-press quick actions (Plan/08 §Result card): add to library
  /// (Plan/07 §3.2 merge) + open the source page in the browser.
  void _quickActions(BuildContext context, SearchGroup group) {
    HapticFeedback.mediumImpact();
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.bookmark_add_outlined),
              title: Text(t(sheetContext, 'browse.add_library')),
              onTap: () async {
                final okMsg = t(sheetContext, 'browse.added_ok');
                final failMsg = t(sheetContext, 'browse.added_fail');
                final messenger = ScaffoldMessenger.of(sheetContext);
                Navigator.pop(sheetContext);
                try {
                  await ref.read(browseRepoProvider).addToLibrary(group);
                  if (mounted) {
                    messenger.showSnackBar(SnackBar(content: Text(okMsg)));
                  }
                } catch (_) {
                  if (mounted) {
                    messenger.showSnackBar(SnackBar(content: Text(failMsg)));
                  }
                }
              },
            ),
            ListTile(
              leading: const Icon(Icons.open_in_new),
              title: Text(t(sheetContext, 'browse.open_site')),
              onTap: () {
                Navigator.pop(sheetContext);
                launchUrl(
                  Uri.parse(group.primary.url),
                  mode: LaunchMode.externalApplication,
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}

/// Static skeleton cards while loading (Plan/08: skeleton, not spinners;
/// deliberately not animated so widget tests stay FakeAsync-safe).
class _SkeletonList extends StatelessWidget {
  const _SkeletonList();

  @override
  Widget build(BuildContext context) {
    final shade = Theme.of(context).colorScheme.surfaceContainerHighest;
    return ListView.builder(
      itemCount: 6,
      padding: const EdgeInsets.symmetric(vertical: 8),
      itemBuilder: (context, i) => Card(
        margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: Row(
            children: [
              Container(width: 92, height: 128, color: shade),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(height: 16, width: double.infinity, color: shade),
                    const SizedBox(height: 8),
                    Container(height: 12, width: 140, color: shade),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
