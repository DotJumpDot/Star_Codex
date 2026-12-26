import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/i18n/i18n.dart';
import '../../core/utils/thai.dart';
import '../../data/repo/downloads_repo.dart';
import '../detail/detail_screen.dart';
import 'downloads_controller.dart';

/// Offline tab section 2 (doc 13 §A): queue / running / failed rows with
/// live page progress + per-row pause/resume/delete.
class QueueSection extends ConsumerWidget {
  const QueueSection({super.key, required this.rows});

  final List<QueueRow> rows;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final controller = ref.read(downloadsControllerProvider.notifier);
    final theme = Theme.of(context);
    return Column(
      children: [
        for (final row in rows)
          Builder(
            builder: (context) {
              final failed = row.state == 'error' && row.error != null;
              // Progress / status on the LEFT of the second line, the
              // chapter on the RIGHT: the old title line
              // "Series · ตอนที่ N" ellipsized the chapter away on long
              // titles (user report 2026-12-11).
              final progress = failed
                  ? t(context, 'offline.failed')
                  : row.isNovel
                      ? t(context, 'offline.novel_progress')
                      : row.pagesTotal > 0
                          ? tFmt(context, 'offline.page_progress', {
                              'done': '${row.pagesDone}',
                              'total': '${row.pagesTotal}',
                            })
                          : row.state == 'queued'
                              ? t(context, 'offline.queued')
                              : row.state == 'paused'
                                  ? t(context, 'offline.paused')
                                  : t(context, 'common.loading');
              final showBar = !failed && !row.isNovel;
              return ListTile(
                dense: true,
                leading: const Icon(Icons.download_outlined),
                // Tap the row → the series page (user request 2026-12-27:
                // "jump to that title"); the trailing buttons keep their
                // own taps.
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => DetailScreen(seriesId: row.seriesId),
                  ),
                ),
                title: Text(
                  row.seriesTitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                subtitle: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            progress,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.labelSmall?.copyWith(
                              color: failed ? theme.colorScheme.error : null,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          '${t(context, 'history.chapter')} '
                          '${formatChapterNumber(row.number)}',
                          style: theme.textTheme.labelMedium?.copyWith(
                            color: theme.colorScheme.primary,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                    if (showBar) ...[
                      const SizedBox(height: 4),
                      LinearProgressIndicator(
                        // Animate ONLY while running: a paused/queued row
                        // must look stopped (user request 2026-12-24).
                        value: row.pagesTotal > 0
                            ? (row.pagesDone / row.pagesTotal)
                                .clamp(0.0, 1.0)
                            : row.state == 'running'
                                ? null
                                : 0.0,
                        minHeight: 3,
                      ),
                    ],
                  ],
                ),
                trailing: _trailing(context, ref, controller, row),
              );
            },
          ),
      ],
    );
  }

  Widget? _trailing(BuildContext context, WidgetRef ref,
      DownloadsController controller, QueueRow row) {
    switch (row.state) {
      case 'running':
      case 'queued': // pullable out of the line before it even starts
        return Row(mainAxisSize: MainAxisSize.min, children: [
          IconButton(
            tooltip: t(context, 'offline.pause'),
            icon: const Icon(Icons.pause, size: 20),
            onPressed: () => controller.pause(row.chapterId),
          ),
          IconButton(
            tooltip: t(context, 'offline.delete_one'),
            icon: const Icon(Icons.close, size: 20),
            onPressed: () => controller.delete(row.chapterId),
          ),
        ]);
      case 'paused':
        return Row(mainAxisSize: MainAxisSize.min, children: [
          IconButton(
            tooltip: t(context, 'offline.resume'),
            icon: const Icon(Icons.play_arrow, size: 20),
            onPressed: () => controller.resume(row.chapterId),
          ),
          IconButton(
            tooltip: t(context, 'offline.delete_one'),
            icon: const Icon(Icons.close, size: 20),
            onPressed: () => controller.delete(row.chapterId),
          ),
        ]);
      case 'error':
        return Row(mainAxisSize: MainAxisSize.min, children: [
          IconButton(
            tooltip: t(context, 'offline.retry'),
            icon: const Icon(Icons.refresh, size: 20),
            onPressed: () => controller.resume(row.chapterId),
          ),
          IconButton(
            tooltip: t(context, 'offline.delete_one'),
            icon: const Icon(Icons.close, size: 20),
            onPressed: () => controller.delete(row.chapterId),
          ),
        ]);
      default:
        return null;
    }
  }
}
