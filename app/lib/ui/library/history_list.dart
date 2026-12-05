import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../core/i18n/i18n.dart';
import '../../core/providers.dart';
import '../../core/settings_provider.dart';
import '../../core/utils/thai.dart';
import '../../data/storage/image_pipeline.dart';
import '../../data/dao/library_dao.dart';
import '../browse/cover_thumb.dart' show thumbDecodeWidth;
import '../reader/reader_router.dart';
import 'history_group.dart';

/// The History timeline body (day headers + rows) as ONE lazy scrollable.
///
/// It used to be a non-builder `ListView` over every row returned by
/// `recent()` (up to 500): every tile was built up front, each starting a
/// cover lookup, and the whole list rebuilt on every filter keystroke
/// (PLAN_NOTES perf batch 2026-12-06). Flattening the day groups into a
/// single item list lets `SliverList.builder` build only what is on
/// screen — same order, same widgets, same keys.
class HistoryList extends StatelessWidget {
  const HistoryList({
    super.key,
    required this.rows,
    required this.grouped,
    required this.labelFor,
    required this.onRefresh,
    required this.onChanged,
  });

  /// Newest-first rows, already filtered by the search field.
  final List<HistoryRow> rows;

  /// `history_group_series`: one row per series instead of one per chapter.
  final bool grouped;

  final String Function(int diffDays, DateTime day) labelFor;
  final Future<void> Function() onRefresh;

  /// Notified after a delete so the screen reloads its rows.
  final VoidCallback onChanged;

  List<_Item> _flatten() {
    if (grouped) {
      final groups =
          groupEntriesByDay(collapseBySeries(rows), labelFor);
      return [
        for (final g in groups.entries) ...[
          _DayItem(g.key),
          for (final e in g.value) _EntryItem(e),
        ],
      ];
    }
    final groups = groupByDay(rows, labelFor);
    return [
      for (final g in groups.entries) ...[
        _DayItem(g.key),
        for (final r in g.value) _RowItem(r),
      ],
    ];
  }

  @override
  Widget build(BuildContext context) {
    final items = _flatten();
    return RefreshIndicator(
      onRefresh: onRefresh,
      child: CustomScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: [
          SliverList.builder(
            itemCount: items.length,
            itemBuilder: (context, index) => switch (items[index]) {
              _DayItem(:final label) =>
                _DayHeader(key: ValueKey('day:$label'), label: label),
              _RowItem(:final row) => _HistoryTile(
                  key: ValueKey(row.chapterId),
                  row: row,
                  onChanged: onChanged,
                ),
              _EntryItem(:final entry) => _GroupedHistoryTile(
                  key: ValueKey(entry.latest.chapterId),
                  entry: entry,
                  onChanged: onChanged,
                ),
            },
          ),
        ],
      ),
    );
  }
}

/// One flattened timeline item — a day header or a row, so the sliver
/// builder can address them by one index.
sealed class _Item {
  const _Item();
}

class _DayItem extends _Item {
  const _DayItem(this.label);
  final String label;
}

class _RowItem extends _Item {
  const _RowItem(this.row);
  final HistoryRow row;
}

class _EntryItem extends _Item {
  const _EntryItem(this.entry);
  final HistorySeriesEntry entry;
}

/// Group newest-first rows under day headers: วันนี้ / เมื่อวาน / a
/// localized date for older ones. [labelFor] gets the whole-day difference
/// from today and the LOCAL calendar day (doc 12 §5).
Map<String, List<HistoryRow>> groupByDay(
  List<HistoryRow> rows,
  String Function(int diffDays, DateTime day) labelFor,
) {
  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);
  final map = <String, List<HistoryRow>>{};
  for (final r in rows) {
    final local = DateTime.fromMillisecondsSinceEpoch(r.readAt);
    final day = DateTime(local.year, local.month, local.day);
    final label = labelFor(today.difference(day).inDays, day);
    (map[label] ??= []).add(r);
  }
  return map;
}

/// Day-bucketing for collapsed entries — same rules as [groupByDay],
/// keyed on each entry's latest read.
Map<String, List<HistorySeriesEntry>> groupEntriesByDay(
  List<HistorySeriesEntry> entries,
  String Function(int diffDays, DateTime day) labelFor,
) {
  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);
  final map = <String, List<HistorySeriesEntry>>{};
  for (final e in entries) {
    final local = DateTime.fromMillisecondsSinceEpoch(e.latest.readAt);
    final day = DateTime(local.year, local.month, local.day);
    final label = labelFor(today.difference(day).inDays, day);
    (map[label] ??= []).add(e);
  }
  return map;
}

class _DayHeader extends StatelessWidget {
  const _DayHeader({super.key, required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 4),
      child: Text(label,
          style: Theme.of(context)
              .textTheme
              .titleSmall
              ?.copyWith(fontWeight: FontWeight.w700)),
    );
  }
}

class _HistoryTile extends ConsumerWidget {
  const _HistoryTile({super.key, required this.row, this.onChanged});

  final HistoryRow row;

  /// Notified after a delete so the screen reloads its rows — the tile
  /// itself cannot remove the row it is painted from.
  final VoidCallback? onChanged;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final local = DateTime.fromMillisecondsSinceEpoch(row.readAt);
    final time = DateFormat('HH:mm', I18nService.lang).format(local);
    final isNovel = row.type == 'novel';
    return ListTile(
      leading: _HistoryCover(row: row),
      title: Text(row.title, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (row.originalTitle != null)
            Text(row.originalTitle!,
                maxLines: 1, overflow: TextOverflow.ellipsis),
          Text(
            '${t(context, 'history.chapter')} ${formatChapterNumber(row.number)} · $time',
            style: Theme.of(context).textTheme.labelSmall,
          ),
        ],
      ),
      trailing: Icon(
          isNovel ? Icons.menu_book_outlined : Icons.image_outlined,
          size: 20,
          color: Theme.of(context).colorScheme.onSurfaceVariant),
      onLongPress: () => _deleteRow(context, ref),
      onTap: () => _reopen(context, ref),
    );
  }

  Future<void> _deleteRow(BuildContext context, WidgetRef ref) async {
    HapticFeedback.selectionClick();
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(t(context, 'history.delete_row')),
        content: Text(row.title),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(t(context, 'common.cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(t(context, 'history.delete_go')),
          ),
        ],
      ),
    );
    if (ok != true) return;
    await ref.read(historyDaoProvider).deleteForChapter(row.chapterId);
    onChanged?.call();
  }

  Future<void> _reopen(BuildContext context, WidgetRef ref) async {
    final chapter = await ref.read(chaptersDaoProvider).byId(row.chapterId);
    if (chapter == null || !context.mounted) return;
    final settings = ref.read(settingsProvider);
    await openReader(context,
        chapter: chapter,
        sourceId: chapter.sourceId,
        seriesDao: ref.read(seriesDaoProvider),
        modeOverride: effectiveModeOverride(
            settings.get('reader_mode_${chapter.seriesId}', 'auto'),
            settings.get('reader_mode_default', 'auto')));
  }
}

/// Collapsed series row: title + chapter range ("ตอน 1-3") + latest-read
/// time. Tap reopens the LAST-read chapter; long-press wipes the series'
/// whole history.
class _GroupedHistoryTile extends ConsumerWidget {
  const _GroupedHistoryTile({super.key, required this.entry, this.onChanged});

  final HistorySeriesEntry entry;
  final VoidCallback? onChanged;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final row = entry.latest;
    final local = DateTime.fromMillisecondsSinceEpoch(row.readAt);
    final time = DateFormat('HH:mm', I18nService.lang).format(local);
    final isNovel = row.type == 'novel';
    final range = entry.singleChapter
        ? formatChapterNumber(entry.maxNumber)
        : '${formatChapterNumber(entry.minNumber)}-'
            '${formatChapterNumber(entry.maxNumber)}';
    return ListTile(
      leading: _HistoryCover(row: row),
      title: Text(row.title, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (row.originalTitle != null)
            Text(row.originalTitle!,
                maxLines: 1, overflow: TextOverflow.ellipsis),
          Text(
            '${t(context, 'history.chapter')} $range · $time',
            style: Theme.of(context).textTheme.labelSmall,
          ),
        ],
      ),
      trailing: Icon(
          isNovel ? Icons.menu_book_outlined : Icons.image_outlined,
          size: 20,
          color: Theme.of(context).colorScheme.onSurfaceVariant),
      onLongPress: () => _deleteSeries(context, ref),
      onTap: () => _reopen(context, ref),
    );
  }

  Future<void> _deleteSeries(BuildContext context, WidgetRef ref) async {
    HapticFeedback.selectionClick();
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(t(context, 'history.delete_series')),
        content: Text(entry.latest.title),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(t(context, 'common.cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(t(context, 'history.delete_go')),
          ),
        ],
      ),
    );
    if (ok != true) return;
    await ref
        .read(historyDaoProvider)
        .deleteForSeries(entry.latest.seriesId);
    onChanged?.call();
  }

  Future<void> _reopen(BuildContext context, WidgetRef ref) async {
    final chapter =
        await ref.read(chaptersDaoProvider).byId(entry.latest.chapterId);
    if (chapter == null || !context.mounted) return;
    final settings = ref.read(settingsProvider);
    await openReader(context,
        chapter: chapter,
        sourceId: chapter.sourceId,
        seriesDao: ref.read(seriesDaoProvider),
        modeOverride: effectiveModeOverride(
            settings.get('reader_mode_${chapter.seriesId}', 'auto'),
            settings.get('reader_mode_default', 'auto')));
  }
}

/// 48×68 cover from the blob store. A miss is REPAIRED from the series'
/// stored source links (see SeriesRepo.coverForSeries) — the timeline
/// used to render cache-only, so an LRU-evicted cover stayed a
/// placeholder forever (user report 2026-12-01).
class _HistoryCover extends ConsumerStatefulWidget {
  const _HistoryCover({required this.row});

  final HistoryRow row;

  @override
  ConsumerState<_HistoryCover> createState() => _HistoryCoverState();
}

class _HistoryCoverState extends ConsumerState<_HistoryCover> {
  Future<PageResult?>? _future;

  /// The series [_future] was resolved for. Without this check, a recycled
  /// list element kept the PREVIOUS row's cover future and the new row
  /// rendered manga A's art under manga B's title (user report
  /// 2026-10-24) — same guard as _CardCoverState in library_card.dart.
  int? _futureSeries;

  @override
  Widget build(BuildContext context) {
    final seriesId = widget.row.seriesId;
    if (_future == null || _futureSeries != seriesId) {
      _futureSeries = seriesId;
      _future = ref.read(seriesRepoProvider).coverForSeries(seriesId);
    }
    final dir = ref.watch(libraryDirProvider);
    return FutureBuilder<PageResult?>(
      future: _future,
      builder: (context, snap) {
        final path = snap.data?.path;
        if (path == null) return _placeholder(context);
        return Image.file(
          File('${dir.path}/$path'),
          width: 48,
          height: 68,
          fit: BoxFit.cover,
          cacheWidth: thumbDecodeWidth(context, 48),
          errorBuilder: (_, _, _) => _placeholder(context),
        );
      },
    );
  }

  Widget _placeholder(BuildContext context) => Container(
        width: 48,
        height: 68,
        color: Theme.of(context).colorScheme.surfaceContainerHighest,
        child: Icon(Icons.image_outlined,
            size: 18, color: Theme.of(context).colorScheme.outline),
      );
}
