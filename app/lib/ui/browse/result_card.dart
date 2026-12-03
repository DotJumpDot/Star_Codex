import 'package:flutter/material.dart';

import '../../core/i18n/i18n.dart';
import '../../core/utils/relative_time.dart';
import '../../data/repo/browse_repo.dart';
import '../../data/sources/source_api.dart';
import 'age_colors.dart';
import '../date_age_color.dart';
import 'cover_thumb.dart';
import 'source_palette.dart';

/// Cover height — the right column matches it and the intro takes
/// whatever room is left (see ResultCard._introLines).
const double _kCoverHeight = 128;

/// Per-group intro-line counts (2026-12-04 perf batch). Every list
/// emission rebuilds all mounted cards, and `_introLines` runs text
/// layout — the background backfill re-emits every 400 ms during the
/// first minute of a feed. An Expando keyed by the SearchGroup INSTANCE
/// has exactly the right lifetime: coalesced emissions reuse the same
/// group objects (hit), a page merge re-wraps them (measured once more),
/// and the entry dies with the group. The inner key folds in every input
/// that can change while the instance stays the same — `enrichGroups`
/// MUTATES the group in place (tags/type/date arrive), so the measured
/// inputs are part of the key, not just the instance.
final _introLinesMemo = Expando<Map<int, int>>('resultCardIntroLines');

/// Bounded chip-label width memo (a `TextPainter` per label per build
/// otherwise). The label universe is tiny — site short names + type
/// labels; wholesale clear at the cap, same pattern as the title cache.
const _labelWidthCap = 256;
final _labelWidths = <String, double>{};

/// One merged result card: bigger cover on the left (no overlay chips —
/// the globe site-count and cover-corner type chips read as noise, user QA
/// 2026-10-18), title + meta (chapters · aged-color last update), and on
/// the right a chip row that ALWAYS leads with the colored type chip
/// (มังงะ/มังฮวา/นิยาย each with its own color) followed by the per-site
/// badges. Optional similar-group strip below.
class ResultCard extends StatelessWidget {
  const ResultCard({
    super.key,
    required this.group,
    required this.allGroups,
    required this.sources,
    required this.onTap,
    required this.onLongPress,
    this.heroSeriesId,
  });

  final SearchGroup group;

  /// Full list (unfiltered) — [SearchGroup.similarTo] indexes into it.
  final List<SearchGroup> allGroups;

  /// Source registry in sort order — badge order + dot colors.
  final List<Source> sources;

  final VoidCallback onTap;
  final VoidCallback onLongPress;

  /// Set by the list when this card is the FIRST one of its materialized
  /// series: its loaded cover then joins the cover → detail flight
  /// (`CoverHero`). Null for every other card — a tag may exist once per
  /// route.
  final int? heroSeriesId;

  /// Test hook: how many times `_introLines` actually measured (the cache
  /// should keep this flat across emissions with unchanged cards).
  static int debugIntroLinesComputed = 0;

  String? _typeLabel(BuildContext context, String? type) => switch (type) {
    'manga' => t(context, 'browse.type_short.manga'),
    'manhwa' => t(context, 'browse.type_short.manhwa'),
    'manhua' => t(context, 'browse.type_short.manhua'),
    'novel' => t(context, 'browse.type_short.novel'),
    _ => null,
  };

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final primary = group.primary;
    final type = group.type ?? group.dbType;
    // "มังฮวา 18+" / "นิยาย AI" — only when the listing or a stored tag
    // says so (user request 2026-12-03); unknown stays plain.
    final typeLabel = _typeLabel(context, type);
    final chipLabel = typeLabel == null
        ? null
        : '$typeLabel'
              '${group.isAdult ? ' 18+' : ''}'
              '${group.isAi ? ' AI' : ''}';

    String? updated;
    final lastMs = group.lastUpdatedMs;
    if (lastMs != null) {
      final parts = relativeParts(
        lastMs,
        nowMs: DateTime.now().millisecondsSinceEpoch,
      );
      updated = tFmt(context, parts.key, parts.params);
    }

    // Intro text for the space under the chip row — only materialized
    // series have one (listing tiles carry no description).
    final desc = group.dbDescription?.trim();
    final description = (desc == null || desc.isEmpty) ? null : desc;

    final titleStyle = theme.textTheme.titleMedium?.copyWith(
      fontWeight: FontWeight.w600,
    );
    final introStyle = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
      height: 1.35,
    );
    // One badge per SITE even when a source returned the series at two
    // URLs (a merged card showed "Bully Manga" twice).
    final badges = {
      for (final m in group.members)
        m.sourceId: (
          _sourceName(m.sourceId),
          sourceDotColorFor(m.sourceId, _sourceIndex(m.sourceId)),
        ),
    };

    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        onLongPress: onLongPress,
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _Cover(
                    group: group,
                    primary: primary,
                    heroSeriesId: heroSeriesId,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: LayoutBuilder(
                      builder: (context, box) => Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            group.displayTitle,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: titleStyle,
                          ),
                          if (group.chapterCount != null ||
                              updated != null) ...[
                            const SizedBox(height: 3),
                            Text.rich(
                              TextSpan(
                                children: [
                                  if (group.chapterCount != null)
                                    TextSpan(
                                      text:
                                          '${group.chapterCount} ${t(context, 'browse.chapters_suffix')}',
                                      style: TextStyle(
                                        fontWeight: FontWeight.w600,
                                        color: theme.colorScheme.primary,
                                      ),
                                    ),
                                  if (group.chapterCount != null &&
                                      updated != null)
                                    const TextSpan(text: ' · '),
                                  if (updated != null)
                                    TextSpan(
                                      // Same age ladder as the detail
                                      // chapter list (user request
                                      // 2026-11-01: one palette
                                      // everywhere, theme-derived —
                                      // the old fixed traffic-light
                                      // set clashed with it).
                                      text: updated,
                                      style: TextStyle(
                                        color: dateAgeColor(
                                          theme.colorScheme,
                                          lastMs,
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                              style: theme.textTheme.bodySmall,
                            ),
                          ],
                          const SizedBox(height: 8),
                          Wrap(
                            spacing: 6,
                            runSpacing: 4,
                            children: [
                              // Type chip always leads the row (user QA
                              // 2026-10-18) — per-type color, one glance.
                              if (chipLabel != null)
                                TypeChip(label: chipLabel, type: type),
                              for (final badge in badges.entries)
                                _SourceBadge(
                                  label: badge.value.$1,
                                  color: badge.value.$2,
                                ),
                            ],
                          ),
                          // Series intro fills the space under the chip row
                          // (user request 2026-10-22: short-title cards
                          // left a dead gap next to the cover) — as many
                          // lines as actually fit, then truncated.
                          if (description != null) ...[
                            const SizedBox(height: 6),
                            Text(
                              description,
                              maxLines: _introLinesFor(
                                width: box.maxWidth,
                                title: group.displayTitle,
                                titleStyle: titleStyle,
                                hasMeta:
                                    group.chapterCount != null ||
                                    updated != null,
                                typeLabel: chipLabel,
                                chipLabels: [
                                  for (final b in badges.values) b.$1,
                                ],
                                labelStyle: theme.textTheme.labelSmall,
                                introStyle: introStyle,
                              ),
                              overflow: TextOverflow.ellipsis,
                              style: introStyle,
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ],
              ),
              if (group.similarTo.isNotEmpty)
                _SimilarStrip(group: group, allGroups: allGroups),
            ],
          ),
        ),
      ),
    );
  }

  /// [ResultCard._introLines] behind the per-group memo (see
  /// [_introLinesMemo]). The key is every measured input, because the
  /// group instance is MUTATED in place when enrichment lands — the same
  /// object can gain a type chip or a date between two emissions.
  int _introLinesFor({
    required double width,
    required String title,
    required TextStyle? titleStyle,
    required bool hasMeta,
    required String? typeLabel,
    required List<String> chipLabels,
    required TextStyle? labelStyle,
    required TextStyle? introStyle,
  }) {
    final key = Object.hash(
      width,
      title,
      titleStyle,
      labelStyle,
      introStyle,
      hasMeta,
      typeLabel,
      Object.hashAll(chipLabels),
    );
    final memo = _introLinesMemo[group] ??= <int, int>{};
    final hit = memo[key];
    if (hit != null) return hit;
    debugIntroLinesComputed++;
    final value = _introLines(
      width: width,
      title: title,
      titleStyle: titleStyle,
      hasMeta: hasMeta,
      typeLabel: typeLabel,
      chipLabels: chipLabels,
      labelStyle: labelStyle,
      introStyle: introStyle,
    );
    memo[key] = value;
    return value;
  }

  /// How many intro lines fit beside the cover, under the title, the meta
  /// line and the chip row (user request 2026-10-22: a one-line title
  /// still left a dead gap next to the cover). MEASURED, not guessed: the
  /// title's real line count (TextPainter) plus the rows the chip labels
  /// wrap into. Never fewer than 2 (the intro is worth showing) and never
  /// more than 4.
  static int _introLines({
    required double width,
    required String title,
    required TextStyle? titleStyle,
    required bool hasMeta,
    required String? typeLabel,
    required List<String> chipLabels,
    required TextStyle? labelStyle,
    required TextStyle? introStyle,
  }) {
    if (width <= 0) return 2;
    final titlePainter = TextPainter(
      text: TextSpan(text: title, style: titleStyle),
      maxLines: 2,
      textDirection: TextDirection.ltr,
    )..layout(maxWidth: width);
    final titleLines = titlePainter.computeLineMetrics().length;
    titlePainter.dispose();
    final titleLineHeight =
        (titleStyle?.fontSize ?? 16) * (titleStyle?.height ?? 1.2);
    var used = titleLines * titleLineHeight;
    if (hasMeta) used += 16 + 3; // meta line + its gap
    used += 8; // gap before the chip row
    var chipsWidth = 0.0;
    if (typeLabel != null) {
      chipsWidth += 16 + _textWidth(typeLabel, const TextStyle(fontSize: 11));
    }
    for (final label in chipLabels) {
      chipsWidth += 26 + _textWidth(label, labelStyle); // padding + dot + gap
    }
    final rows = chipsWidth <= 0 ? 0 : ((chipsWidth + 6) / (width + 6)).ceil();
    used += rows * 20; // one chip row's height
    used += 6; // gap before the intro
    final leftover = _kCoverHeight - used;
    final lineHeight =
        (introStyle?.fontSize ?? 12) * (introStyle?.height ?? 1.35);
    return (leftover / lineHeight).floor().clamp(2, 4).toInt();
  }

  static double _textWidth(String text, TextStyle? style) {
    final key = '$text|${style?.fontSize}|${style?.fontWeight?.value}|'
        '${style?.fontFamily}';
    final hit = _labelWidths[key];
    if (hit != null) return hit;
    if (_labelWidths.length >= _labelWidthCap) _labelWidths.clear();
    final painter = TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: TextDirection.ltr,
    )..layout();
    final width = painter.width;
    painter.dispose();
    return _labelWidths[key] = width;
  }

  String _sourceName(String id) {
    final name = sources.where((s) => s.id == id).firstOrNull?.name ?? id;
    // Compact chip label — the full site name lives in the site sheet
    // and on the detail screen's site rows.
    return shortSourceName(name);
  }

  int _sourceIndex(String id) {
    for (var i = 0; i < sources.length; i++) {
      if (sources[i].id == id) return i;
    }
    return 0;
  }
}

/// Cover column: the merged-group image with member fallbacks — no
/// overlay chips (site count + corner type chip removed, user QA
/// 2026-10-18: the type chip moved into the right-side chip row).
class _Cover extends StatelessWidget {
  const _Cover({
    required this.group,
    required this.primary,
    this.heroSeriesId,
  });

  final SearchGroup group;
  final BrowseCandidate primary;
  final int? heroSeriesId;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    // Cover source: primary first, then any member with a cover —
    // slow-manga tiles can point at AVIF uploads or 404 thumbnails that
    // can never render, so a sibling site's JPEG must win over a dead
    // primary (CoverThumb walks the fallback chain). Last resort: the
    // materialized series' DB cover (background cross-probe may have
    // linked a site whose listing never appeared in this feed).
    final coverMembers = <BrowseCandidate>[
      primary,
      ...group.members.where((m) => m != primary),
    ].where((m) => (m.coverUrl ?? '').isNotEmpty).toList();
    final Widget cover;
    if (coverMembers.isNotEmpty) {
      cover = CoverThumb(
        url: coverMembers.first.coverUrl!,
        referer: coverMembers.first.referer,
        fallbacks: [
          for (final m in coverMembers.skip(1)) (m.coverUrl!, m.referer),
        ],
        width: 92,
        height: 128,
        heroSeriesId: heroSeriesId,
      );
    } else if ((group.dbCoverUrl ?? '').isNotEmpty) {
      cover = CoverThumb(
        url: group.dbCoverUrl!,
        referer: group.dbCoverReferer ?? '',
        width: 92,
        height: 128,
        heroSeriesId: heroSeriesId,
      );
    } else {
      cover = Container(
        color: theme.colorScheme.surfaceContainerHighest,
        child: Icon(
          Icons.image_outlined,
          size: 24,
          color: theme.colorScheme.outline,
        ),
      );
    }
    return SizedBox(width: 92, height: _kCoverHeight, child: cover);
  }
}

class _SourceBadge extends StatelessWidget {
  const _SourceBadge({required this.label, required this.color});

  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 8,
            height: 8,
            decoration: BoxDecoration(color: color, shape: BoxShape.circle),
          ),
          const SizedBox(width: 4),
          Text(label, style: theme.textTheme.labelSmall),
        ],
      ),
    );
  }
}

/// "คล้ายกับเรื่องอื่น?" — expands the similar-band groups inline (Plan/08).
/// Never auto-merged (Plan/07 §2).
class _SimilarStrip extends StatefulWidget {
  const _SimilarStrip({required this.group, required this.allGroups});

  final SearchGroup group;
  final List<SearchGroup> allGroups;

  @override
  State<_SimilarStrip> createState() => _SimilarStripState();
}

class _SimilarStripState extends State<_SimilarStrip> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        TextButton.icon(
          onPressed: () => setState(() => _open = !_open),
          icon: Icon(_open ? Icons.expand_less : Icons.expand_more, size: 16),
          label: Text(
            t(context, 'browse.similar'),
            style: theme.textTheme.labelSmall,
          ),
          style: TextButton.styleFrom(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            visualDensity: VisualDensity.compact,
          ),
        ),
        if (_open)
          for (final index in widget.group.similarTo)
            if (index < widget.allGroups.length)
              Padding(
                padding: const EdgeInsets.only(left: 8, bottom: 4),
                child: Text(
                  '· ${widget.allGroups[index].displayTitle} '
                  '(${widget.allGroups[index].members.length})',
                  style: theme.textTheme.bodySmall,
                ),
              ),
      ],
    );
  }
}
