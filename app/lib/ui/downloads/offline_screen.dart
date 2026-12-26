import 'dart:math' show max;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/i18n/i18n.dart';
import '../../core/providers.dart';
import '../../core/settings_provider.dart';
import '../../data/repo/downloads_repo.dart';
import 'downloads_controller.dart';
import 'offline_series_tile.dart';
import 'queue_section.dart';
import '../shell/star_app_bar.dart';
import '../widgets/empty_state.dart';
import '../widgets/static_skeleton.dart';

/// Offline tab (doc 13 §A), reworked 2026-12-27: the TRUTHFUL ready-offline
/// list (files on disk only) + the live download queue. A downloaded series
/// is a card that OPENS ITS TITLE (it used to be a dead-end expander), the
/// per-series delete actions sit in its ⋯ menu, and a long waiting queue
/// no longer buries the ready list (only the first few queued rows show;
/// the rest sit behind "show N more"). "ล้างแคช" never touches this list —
/// downloads are pinned by definition.
class OfflineScreen extends ConsumerStatefulWidget {
  const OfflineScreen({super.key});

  @override
  ConsumerState<OfflineScreen> createState() => _OfflineScreenState();
}

class _OfflineScreenState extends ConsumerState<OfflineScreen> {
  List<OfflineSeries>? _ready;

  /// Queued rows past [_queuedPreview] stay hidden until asked for: with
  /// the parallel setting a batch can queue dozens of waiting rows, and
  /// they pushed the ready list off the screen.
  bool _showAllQueued = false;
  static const _queuedPreview = 3;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  Future<void> _reload() async {
    final ready = await ref.read(downloadsRepoProvider).readyOffline();
    if (!mounted) return;
    setState(() => _ready = ready);
  }

  /// Queue rows in the engine's order, with waiting rows cut down to the
  /// preview (running / paused / failed always show).
  ({List<QueueRow> visible, int hiddenQueued}) _visibleQueue(
      List<QueueRow> rows) {
    var queuedSeen = 0;
    final visible = <QueueRow>[];
    for (final row in rows) {
      if (row.state != 'queued') {
        visible.add(row);
        continue;
      }
      queuedSeen++;
      if (_showAllQueued || queuedSeen <= _queuedPreview) visible.add(row);
    }
    return (
      visible: visible,
      hiddenQueued: _showAllQueued ? 0 : max(0, queuedSeen - _queuedPreview),
    );
  }

  @override
  Widget build(BuildContext context) {
    final snapshot = ref.watch(downloadsControllerProvider);
    // Queue finished something → the ready list may have grown.
    ref.listen(downloadsControllerProvider, (prev, next) {
      if (prev?.rows != next.rows) _reload();
    });
    // Tab re-entry (IndexedStack keeps state) → refresh too. Named tab
    // constants only — this listener compared against the bare `3`
    // (= Library) and missed the Offline tab entirely (fix 2026-11-30).
    ref.listen(tabIndexProvider, (prev, next) {
      if (next == kTabOffline) _reload();
    });

    final quota = ref
        .watch(settingsProvider)
        .getInt('total_quota_bytes', 21474836480);

    final ready = _ready;
    final theme = Theme.of(context);
    final queue = _visibleQueue(snapshot.rows);
    final noteTile = ListTile(
        dense: true,
        title: Text(t(context, 'offline.foreground_note'),
            style: theme.textTheme.labelSmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant)));
    return Scaffold(
      appBar: starAppBar(
        context,
        ref: ref,
        title: Text(t(context, 'tab.offline')),
        actions: [
          // Pause-all flips into resume-all once everything is paused
          // (user request 2026-12-24).
          IconButton(
            tooltip: t(
              context,
              snapshot.hasActive ? 'offline.pause_all' : 'offline.resume_all',
            ),
            icon: Icon(
              snapshot.hasActive
                  ? Icons.pause_circle_outline
                  : Icons.play_circle_outline,
            ),
            onPressed: snapshot.hasActive
                ? () async {
                    await ref
                        .read(downloadsControllerProvider.notifier)
                        .pauseAll();
                  }
                : snapshot.rows.any((r) => r.state == 'paused')
                    ? () async {
                        await ref
                            .read(downloadsControllerProvider.notifier)
                            .resumeAll();
                      }
                    : null,
          ),
        ],
      ),
      body: ready == null
          ? const SkeletonList()
          : RefreshIndicator(
              onRefresh: _reload,
              child: CustomScrollView(
                physics: const AlwaysScrollableScrollPhysics(),
                slivers: [
                  // The fixed rows stay eager like the old ListView
                  // children; only the ready-series cards are lazy.
                  SliverToBoxAdapter(
                    child: _StorageHeader(
                      pinnedBytes: snapshot.pinnedBytes,
                      quotaBytes: quota,
                      seriesCount: ready.length,
                      chapterCount:
                          ready.fold(0, (sum, s) => sum + s.chapterCount),
                    ),
                  ),
                  if (snapshot.wifiPaused)
                    SliverToBoxAdapter(child: _WifiPausedBanner()),
                  if (snapshot.rows.isNotEmpty) ...[
                    SliverToBoxAdapter(
                      child: _SectionHeader(
                        title: t(context, 'offline.queue_section'),
                        trailing: tFmt(context, 'offline.chapter_count', {
                          'n': '${snapshot.rows.length}',
                        }),
                      ),
                    ),
                    SliverToBoxAdapter(child: QueueSection(rows: queue.visible)),
                    if (queue.hiddenQueued > 0 || _showAllQueued)
                      SliverToBoxAdapter(
                        child: Center(
                          child: TextButton.icon(
                            icon: Icon(
                              _showAllQueued
                                  ? Icons.expand_less
                                  : Icons.expand_more,
                              size: 18,
                            ),
                            label: Text(
                              _showAllQueued
                                  ? t(context, 'offline.hide_queued')
                                  : tFmt(context, 'offline.show_queued', {
                                      'n': '${queue.hiddenQueued}',
                                    }),
                            ),
                            onPressed: () => setState(
                                () => _showAllQueued = !_showAllQueued),
                          ),
                        ),
                      ),
                  ],
                  SliverToBoxAdapter(
                    child: _SectionHeader(
                      title: t(context, 'offline.ready_section'),
                      trailing: tFmt(context, 'offline.series_count', {
                        'n': '${ready.length}',
                      }),
                    ),
                  ),
                  if (ready.isEmpty) ...[
                    const SliverToBoxAdapter(child: SizedBox(height: 24)),
                    SliverToBoxAdapter(
                      child: EmptyState(
                        icon: Icons.cloud_download_outlined,
                        message: t(context, 'offline.empty'),
                      ),
                    ),
                    const SliverToBoxAdapter(child: SizedBox(height: 8)),
                    SliverToBoxAdapter(child: noteTile),
                  ] else ...[
                    const SliverToBoxAdapter(child: SizedBox(height: 4)),
                    SliverList.builder(
                      itemCount: ready.length,
                      itemBuilder: (context, index) => OfflineSeriesTile(
                          series: ready[index], onChanged: _reload),
                    ),
                    const SliverToBoxAdapter(child: SizedBox(height: 4)),
                    SliverToBoxAdapter(child: noteTile),
                  ],
                ],
              ),
            ),
    );
  }
}

/// Section title with a muted count on the right ("Ready offline · 12 series").
class _SectionHeader extends StatelessWidget {
  const _SectionHeader({required this.title, this.trailing});

  final String title;
  final String? trailing;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 6),
      child: Row(
        children: [
          Expanded(
            child: Text(
              title,
              style: theme.textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          if (trailing != null)
            Text(
              trailing!,
              style: theme.textTheme.labelMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
        ],
      ),
    );
  }
}

/// "ใช้ไป 42.1 GB / 100 GB" + the bar + how much is ready to read.
class _StorageHeader extends StatelessWidget {
  const _StorageHeader({
    required this.pinnedBytes,
    required this.quotaBytes,
    required this.seriesCount,
    required this.chapterCount,
  });

  final int pinnedBytes;
  final int quotaBytes;
  final int seriesCount;
  final int chapterCount;

  String _gb(int bytes) => (bytes / 1073741824).toStringAsFixed(1);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 0),
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: scheme.surfaceContainerHigh,
          borderRadius: BorderRadius.circular(14),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.sd_card_outlined,
                    size: 20, color: scheme.primary),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    tFmt(context, 'offline.storage', {
                      'used': _gb(pinnedBytes),
                      'total': _gb(quotaBytes),
                    }),
                    style: theme.textTheme.titleSmall,
                  ),
                ),
                Text(
                  '${tFmt(context, 'offline.series_count', {'n': '$seriesCount'})}'
                  ' · '
                  '${tFmt(context, 'offline.chapter_count', {'n': '$chapterCount'})}',
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: LinearProgressIndicator(
                value: quotaBytes == 0
                    ? 0
                    : (pinnedBytes / quotaBytes).clamp(0.0, 1.0),
                minHeight: 8,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Tinted banner while the Wi-Fi-only switch holds the queue.
class _WifiPausedBanner extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Container(
      margin: const EdgeInsets.fromLTRB(12, 8, 12, 0),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: scheme.errorContainer,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          Icon(Icons.wifi_off, size: 18, color: scheme.onErrorContainer),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              t(context, 'offline.wifi_paused'),
              style: theme.textTheme.bodySmall?.copyWith(
                color: scheme.onErrorContainer,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
