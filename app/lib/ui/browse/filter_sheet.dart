import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/i18n/i18n.dart';
import '../../core/providers.dart';
import '../../data/repo/browse_repo.dart';
import 'browse_controller.dart';
import 'tag_cloud.dart';

/// Filter panel bottom sheet (Plan/08 §3). Values are session-only (never
/// written to settings) — defaults OFF per decision L1, restart ⇒ defaults.
/// [controllerProvider] scopes the sheet to the screen that opened it
/// (main browse vs the 18+ Doujin page).
///
/// Layout (2026-12-03, user report "the filter modal opens laggy"): with a
/// handful of stored tags everything is one content-sized scroll, as
/// before. With many tags the sheet splits in two — the header sections
/// scroll on top, and the tag search + a LAZILY built cloud sit fixed at
/// the bottom. The search field lives outside every scroll view on
/// purpose: focusing a field inside a scroll view makes the framework
/// scroll until its caret rect is fully visible, which moved the results
/// out from under the user the moment they tapped the search.
void showBrowseFilterSheet(
  BuildContext context,
  StateNotifierProvider<BrowseController, BrowseState> provider,
) {
  showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    // Cap the WHOLE sheet (handle + safe areas included) at 70% of the
    // screen — content scrolls inside (user QA 2026-10-18). The keyboard
    // comes out of that budget so the tag search field stays visible.
    builder: (sheetContext) {
      final media = MediaQuery.of(sheetContext);
      final keyboard = media.viewInsets.bottom;
      final maxH = (media.size.height * 0.7 - keyboard)
          .clamp(120.0, double.infinity);
      return Padding(
        padding: EdgeInsets.only(bottom: keyboard),
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: maxH),
          child: _FilterSheetBody(provider: provider),
        ),
      );
    },
  );
}

class _FilterSheetBody extends ConsumerStatefulWidget {
  const _FilterSheetBody({required this.provider});

  final StateNotifierProvider<BrowseController, BrowseState> provider;

  @override
  ConsumerState<_FilterSheetBody> createState() => _FilterSheetBodyState();
}

class _FilterSheetBodyState extends ConsumerState<_FilterSheetBody> {
  late Future<List<String>> _tags;

  /// Tag search text (trims the cloud as you type).
  String _tagQuery = '';

  /// Sort chips (user request 2026-10-20; popular joined from the old
  /// separate feed-ordering section 2026-10-21 — two "ordering" sections
  /// read as duplicated filters). ยอดนิยม = the servers' own popularity
  /// order (feed fetch param; search ignores it).
  static const _sortLabels = {
    BrowseSortOrder.latestUpdate: 'browse.sort.latest',
    BrowseSortOrder.popular: 'browse.feed.popular',
    BrowseSortOrder.oldestUpdate: 'browse.sort.oldest',
    BrowseSortOrder.chaptersDesc: 'browse.sort.chapters_desc',
    BrowseSortOrder.chaptersAsc: 'browse.sort.chapters_asc',
  };

  static const _typeLabels = {
    'manga': 'browse.type.manga',
    'manhwa': 'browse.type.manhwa',
    'manhua': 'browse.type.manhua',
    'novel': 'browse.type.novel',
  };

  /// From this many stored tags on, the sheet switches to the split
  /// layout with a search field; below it a plain chip wrap is quicker.
  static const _tagSearchMinCount = 9;

  @override
  void initState() {
    super.initState();
    _tags = ref.read(tagsDaoProvider).allNames();
  }

  BrowseController get _controller => ref.read(widget.provider.notifier);

  @override
  Widget build(BuildContext context) {
    final filters = ref.watch(widget.provider).filters;
    return SafeArea(
      top: false,
      child: FutureBuilder<List<String>>(
        future: _tags,
        builder: (context, snap) {
          final allTags = snap.data;
          if (allTags == null) return _headerScroll(context, filters);
          if (allTags.length < _tagSearchMinCount) {
            return _headerScroll(context, filters, tail: [
              _sectionLabel(context, 'browse.filter.tags'),
              if (allTags.isEmpty)
                Text(
                  t(context, 'common.empty'),
                  style: Theme.of(context).textTheme.bodySmall,
                )
              else
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final name in allTags)
                      TagChip(
                        label: name,
                        selected: filters.tags.contains(name),
                        onTap: () => _toggleTag(
                          filters,
                          name,
                          !filters.tags.contains(name),
                        ),
                      ),
                  ],
                ),
            ]);
          }
          return _split(context, filters, allTags);
        },
      ),
    );
  }

  /// Header sections (+ optional tail) in one content-sized scroll.
  Widget _headerScroll(
    BuildContext context,
    BrowseFilters filters, {
    List<Widget> tail = const [],
  }) => SingleChildScrollView(
    padding: const EdgeInsets.fromLTRB(
      filterSheetPadding, 0, filterSheetPadding, 16,
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [..._headerSections(context, filters), ...tail],
    ),
  );

  /// Many tags: header scroll on top, search + lazy cloud fixed below.
  Widget _split(
    BuildContext context,
    BrowseFilters filters,
    List<String> allTags,
  ) {
    final selected = [
      for (final name in allTags)
        if (filters.tags.contains(name)) name,
    ];
    final q = _tagQuery.trim().toLowerCase();
    final shown = [
      // Selected tags stay visible whatever the search says.
      ...selected,
      for (final name in allTags)
        if (!filters.tags.contains(name) &&
            (q.isEmpty || name.toLowerCase().contains(q)))
          name,
    ];
    return LayoutBuilder(
      builder: (context, constraints) {
        // The cloud keeps a comfortable share of the sheet; the keyboard
        // (which shrinks the sheet) never squeezes it below two rows.
        final cloudHeight = (constraints.maxHeight * 0.42).clamp(96.0, 240.0);
        return Column(
          children: [
            Expanded(child: _headerScroll(context, filters)),
            const Divider(height: 1),
            Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: filterSheetPadding,
              ),
              child: _sectionLabel(context, 'browse.filter.tags'),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: filterSheetPadding,
              ),
              child: TextField(
                onChanged: (v) => setState(() => _tagQuery = v),
                style: Theme.of(context).textTheme.bodyMedium,
                decoration: InputDecoration(
                  isDense: true,
                  hintText: t(context, 'browse.filter.tags_search'),
                  prefixIcon: const Icon(Icons.search, size: 20),
                  prefixIconConstraints: const BoxConstraints(
                    minWidth: 36,
                    minHeight: 36,
                  ),
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 8,
                  ),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(999),
                  ),
                ),
              ),
            ),
            if (shown.isEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  filterSheetPadding, 12, filterSheetPadding, 16,
                ),
                child: Text(
                  t(context, 'browse.filter.tags_none'),
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              )
            else
              SizedBox(
                height: cloudHeight,
                child: TagCloud(
                  names: shown,
                  selected: filters.tags,
                  onToggle: (name, on) => _toggleTag(filters, name, on),
                ),
              ),
          ],
        );
      },
    );
  }

  void _toggleTag(BrowseFilters filters, String name, bool on) {
    final tags = {...filters.tags};
    if (on) {
      tags.add(name);
    } else {
      tags.remove(name);
    }
    _controller.setFilters(filters.copyWith(tags: tags));
  }

  List<Widget> _headerSections(BuildContext context, BrowseFilters filters) {
    final theme = Theme.of(context);
    final hintStyle = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.outline,
    );
    return [
      Row(
        children: [
          Expanded(
            child: Text(
              t(context, 'browse.filter.title'),
              style: theme.textTheme.titleMedium,
            ),
          ),
          TextButton(
            onPressed: () => _controller.setFilters(const BrowseFilters()),
            child: Text(t(context, 'browse.filter.reset')),
          ),
        ],
      ),
      _sectionLabel(context, 'browse.filter.sort'),
      // Values without a known key (undated / no chapter hint) sink
      // to the bottom instead of faking a position (2026-10-20).
      Padding(
        padding: const EdgeInsets.only(bottom: 6),
        child: Text(t(context, 'browse.sort.hint'), style: hintStyle),
      ),
      Wrap(
        spacing: 6,
        children: [
          for (final entry in _sortLabels.entries)
            ChoiceChip(
              label: Text(t(context, entry.value)),
              selected: filters.sort == entry.key,
              onSelected: (_) => _controller.setFilters(
                filters.copyWith(sort: entry.key),
              ),
            ),
        ],
      ),
      _sectionLabel(context, 'browse.filter.type'),
      // Multi-select since 2026-12-03 (user request: pick two or three
      // types at once). None selected = every type.
      Wrap(
        spacing: 6,
        children: [
          for (final entry in _typeLabels.entries)
            FilterChip(
              label: Text(t(context, entry.value)),
              selected: filters.types.contains(entry.key),
              onSelected: (on) {
                final types = {...filters.types};
                if (on) {
                  types.add(entry.key);
                } else {
                  types.remove(entry.key);
                }
                _controller.setFilters(filters.copyWith(types: types));
              },
            ),
        ],
      ),
      // Known-adult / known-AI titles are tagged on their type chip
      // ("มังฮวา 18+", "นิยาย AI"); these hide them. Default OFF.
      CheckboxListTile(
        contentPadding: EdgeInsets.zero,
        dense: true,
        controlAffinity: ListTileControlAffinity.leading,
        title: Text(t(context, 'browse.filter.hide_adult')),
        value: filters.hideAdult,
        onChanged: (v) =>
            _controller.setFilters(filters.copyWith(hideAdult: v ?? false)),
      ),
      CheckboxListTile(
        contentPadding: EdgeInsets.zero,
        dense: true,
        controlAffinity: ListTileControlAffinity.leading,
        title: Text(t(context, 'browse.filter.hide_ai')),
        value: filters.hideAi,
        onChanged: (v) =>
            _controller.setFilters(filters.copyWith(hideAi: v ?? false)),
      ),
      _sectionLabel(context, 'browse.filter.status'),
      // Honest no-op on browse listings until detail data exists
      // (Plan/08 §3): keep the control, say when it engages.
      Padding(
        padding: const EdgeInsets.only(bottom: 6),
        child: Text(t(context, 'browse.filter.status_hint'), style: hintStyle),
      ),
      Wrap(
        spacing: 6,
        children: [
          for (final entry in <String?, String>{
            null: 'browse.filter.off',
            'ongoing': 'browse.status.ongoing',
            'completed': 'browse.status.completed',
          }.entries)
            ChoiceChip(
              label: Text(t(context, entry.value)),
              selected: filters.status == entry.key,
              onSelected: (_) => _controller.setFilters(
                filters.copyWith(
                  status: entry.key,
                  clearStatus: entry.key == null,
                ),
              ),
            ),
        ],
      ),
      _sectionLabel(context, 'browse.filter.min_chapters'),
      Row(
        children: [
          Expanded(
            child: Slider(
              value: filters.minChapters.toDouble(),
              min: 0,
              max: 50,
              divisions: 50,
              label: '${filters.minChapters}',
              onChanged: (v) => _controller.setFilters(
                filters.copyWith(minChapters: v.round()),
              ),
            ),
          ),
          SizedBox(
            width: 56,
            child: Text(
              '${filters.minChapters}',
              textAlign: TextAlign.center,
              style: theme.textTheme.titleMedium,
            ),
          ),
        ],
      ),
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: Text(t(context, 'browse.filter.hide_oneshot')),
        value: filters.hideOneshot,
        onChanged: (v) =>
            _controller.setFilters(filters.copyWith(hideOneshot: v)),
      ),
    ];
  }

  Widget _sectionLabel(BuildContext context, String key) => Padding(
    padding: const EdgeInsets.only(top: 14, bottom: 6),
    child: Text(t(context, key), style: Theme.of(context).textTheme.labelLarge),
  );
}
