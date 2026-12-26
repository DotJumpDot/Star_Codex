import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/i18n/i18n.dart';
import '../../core/providers.dart';
import '../../core/utils/thai.dart';
import '../../data/dao/blobs_dao.dart';
import '../../data/repo/downloads_repo.dart';
import '../browse/cover_thumb.dart' show thumbDecodeWidth;
import '../cover_hero.dart';
import '../detail/detail_screen.dart';
import '../widgets/popup_menu_style.dart';

/// One ready-offline series (doc 13 §A). Tapping the row opens the title's
/// detail page (user request 2026-12-27 — the row used to only expand into
/// two delete buttons, so a downloaded series was a dead end); the ⋯ menu
/// carries open / pick chapters to delete / delete all.
class OfflineSeriesTile extends ConsumerWidget {
  const OfflineSeriesTile({
    super.key,
    required this.series,
    required this.onChanged,
  });

  final OfflineSeries series;

  /// Re-run the Offline tab's ready-offline query after a delete.
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
      child: Material(
        color: scheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(14),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => _openTitle(context),
          child: Padding(
            padding: const EdgeInsets.all(10),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _OfflineCover(hash: series.coverHash, seriesId: series.seriesId),
                const SizedBox(width: 12),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          series.title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        if (series.originalTitle != null) ...[
                          const SizedBox(height: 2),
                          Text(
                            series.originalTitle!,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            Icon(Icons.download_done,
                                size: 14, color: scheme.primary),
                            const SizedBox(width: 6),
                            Flexible(
                              child: Text(
                                tFmt(context, 'offline.ready_summary', {
                                  'n': '${series.chapterCount}',
                                  'mb': (series.bytes / 1048576)
                                      .round()
                                      .toString(),
                                }),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.labelMedium?.copyWith(
                                  color: scheme.onSurfaceVariant,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
                _SeriesMenu(series: series, onChanged: onChanged),
              ],
            ),
          ),
        ),
      ),
    );
  }

  void _openTitle(BuildContext context) {
    Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => DetailScreen(seriesId: series.seriesId),
    ));
  }
}

/// ⋯ menu of one ready series: open the title / delete some chapters /
/// delete all. The menu uses the app's shared popup look.
class _SeriesMenu extends ConsumerWidget {
  const _SeriesMenu({required this.series, required this.onChanged});

  final OfflineSeries series;
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final look = styledPopupMenu(context);
    return PopupMenuButton<String>(
      key: ValueKey('offline-menu-${series.seriesId}'),
      tooltip: t(context, 'common.more'),
      position: PopupMenuPosition.under,
      color: look.color,
      shape: look.shape,
      constraints: styledPopupMenuConstraints,
      onSelected: (action) async {
        switch (action) {
          case 'open':
            Navigator.of(context).push(MaterialPageRoute<void>(
              builder: (_) => DetailScreen(seriesId: series.seriesId),
            ));
          case 'pick':
            await _pickChaptersToDelete(context, ref);
          case 'delete':
            await _deleteAll(context, ref);
        }
      },
      itemBuilder: (context) => [
        PopupMenuItem(
          value: 'open',
          child: Text(t(context, 'offline.open_title')),
        ),
        const PopupMenuDivider(height: 9),
        PopupMenuItem(
          value: 'pick',
          child: Text(t(context, 'offline.pick_delete')),
        ),
        const PopupMenuDivider(height: 9),
        PopupMenuItem(
          value: 'delete',
          child: Text(
            t(context, 'offline.delete_all'),
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
        ),
      ],
    );
  }

  Future<void> _deleteAll(BuildContext context, WidgetRef ref) async {
    // Destructive and irreversible (the files leave the device) — confirm
    // first, same shape as the history clear-all dialog.
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(t(context, 'offline.delete_all_title')),
        content: Text('${series.title}\n'
            '${t(context, 'offline.delete_all_body')}'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(t(context, 'common.cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(t(context, 'offline.delete_all')),
          ),
        ],
      ),
    );
    if (ok != true) return;
    await ref
        .read(libraryRepoProvider)
        .removeSeriesDownloads(series.seriesId);
    onChanged();
  }

  Future<void> _pickChaptersToDelete(BuildContext context, WidgetRef ref) async {
    final picked = await showModalBottomSheet<Set<int>>(
      context: context,
      showDragHandle: true,
      builder: (context) => _ChapterDeleteSheet(series: series),
    );
    if (picked == null || picked.isEmpty) return;
    final dao = ref.read(downloadsDaoProvider);
    final janitor = ref.read(cacheJanitorProvider);
    for (final id in picked) {
      await dao.delete(id);
    }
    await janitor.recomputePins();
    onChanged();
  }
}

/// Per-chapter delete picker (เลือกลบบางตอน).
class _ChapterDeleteSheet extends ConsumerStatefulWidget {
  const _ChapterDeleteSheet({required this.series});

  final OfflineSeries series;

  @override
  ConsumerState<_ChapterDeleteSheet> createState() =>
      _ChapterDeleteSheetState();
}

class _ChapterDeleteSheetState extends ConsumerState<_ChapterDeleteSheet> {
  final _picked = <int>{};

  /// Resolved ONCE per sheet: a future created inside `build` restarted
  /// the DB read on every checkbox toggle (list flashed/reordered).
  late final Future<List<(int, double)>> _chapters;

  @override
  void initState() {
    super.initState();
    _chapters = ref.read(chaptersDaoProvider).byIds(widget.series.chapterIds);
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: SizedBox(
        height: MediaQuery.of(context).size.height * 0.7,
        child: FutureBuilder(
          future: _chapters,
          builder: (context, snap) {
            final chapters = snap.data ?? const <(int, double)>[];
            return Column(
              children: [
                Expanded(
                  // Only the visible checkboxes are built.
                  child: ListView.builder(
                    itemCount: chapters.length,
                    itemBuilder: (context, index) {
                      final (id, number) = chapters[index];
                      return CheckboxListTile(
                        dense: true,
                        value: _picked.contains(id),
                        title: Text(formatChapterNumber(number)),
                        onChanged: (v) => setState(() {
                          if (v == true) {
                            _picked.add(id);
                          } else {
                            _picked.remove(id);
                          }
                        }),
                      );
                    },
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: FilledButton.icon(
                    icon: const Icon(Icons.delete_outline, size: 18),
                    label: Text(tFmt(context,
                        'offline.delete_go', {'n': '${_picked.length}'})),
                    onPressed: _picked.isEmpty
                        ? null
                        : () => Navigator.of(context).pop(_picked),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

/// Cover of a ready series: the stored blob, rounded, inside the detail
/// flight `Hero` (CoverHero) — the same transition the library cards use.
class _OfflineCover extends ConsumerStatefulWidget {
  const _OfflineCover({required this.hash, required this.seriesId});

  final String? hash;
  final int seriesId;

  @override
  ConsumerState<_OfflineCover> createState() => _OfflineCoverState();
}

class _OfflineCoverState extends ConsumerState<_OfflineCover> {
  Future<BlobRow?>? _future;
  String? _futureHash;

  @override
  Widget build(BuildContext context) {
    final hash = widget.hash;
    if (hash == null) return _placeholder(context);
    // Recycled list elements must re-resolve for the new row (stale
    // future = previous series' cover under this row's title).
    if (_future == null || _futureHash != hash) {
      _futureHash = hash;
      _future = ref.read(blobStoreProvider).blobRow(hash);
    }
    final dir = ref.watch(libraryDirProvider);
    return FutureBuilder<BlobRow?>(
      future: _future,
      builder: (context, snap) {
        final path = snap.data?.path;
        if (path == null) return _placeholder(context);
        final file = File('${dir.path}/$path');
        CoverHero.rememberPath(widget.seriesId, file.path);
        return CoverHero.wrap(
          context,
          seriesId: widget.seriesId,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: Image.file(
              file,
              width: 52,
              height: 74,
              fit: BoxFit.cover,
              cacheWidth: thumbDecodeWidth(context, 52),
              errorBuilder: (_, _, _) => _placeholder(context),
            ),
          ),
        );
      },
    );
  }

  Widget _placeholder(BuildContext context) => Container(
        width: 52,
        height: 74,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(8),
          color: Theme.of(context).colorScheme.surfaceContainerHighest,
        ),
        child: Icon(Icons.image_outlined,
            size: 20, color: Theme.of(context).colorScheme.outline),
      );
}
