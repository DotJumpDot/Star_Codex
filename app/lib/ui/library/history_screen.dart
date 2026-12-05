import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../core/i18n/i18n.dart';
import '../../core/providers.dart';
import '../../core/settings_provider.dart';
import '../../data/dao/library_dao.dart';
import '../route_observer.dart';
import '../shell/star_app_bar.dart';
import '../widgets/empty_state.dart';
import '../widgets/static_skeleton.dart';
import 'history_list.dart';

/// History tab (Plan/12 §5): `reading_history` grouped วันนี้ / เมื่อวาน /
/// "17 ต.ค.". Tap reopens the chapter at its saved position; long-press
/// deletes the row; the AppBar button clears ALL history (reading_history
/// ONLY — read_progress and library stay).
///
/// Grouped mode (setting `history_group_series`, default OFF since
/// 2026-10-28): one row per series showing the read-chapter range
/// ("ตอน 1-3"); tap reopens the LAST-read chapter; long-press deletes the
/// whole series' history. Default is one row PER CHAPTER — the grouped
/// range went stale when re-reading an older chapter (user report
/// 2026-10-28: read 1-47, revisited 37, still "1-47"); the app-bar
/// toggle (first action) flips grouping on the fly.
class HistoryScreen extends ConsumerStatefulWidget {
  const HistoryScreen({super.key});

  @override
  ConsumerState<HistoryScreen> createState() => _HistoryScreenState();
}

class _HistoryScreenState extends ConsumerState<HistoryScreen> {
  List<HistoryRow>? _rows;
  String _filter = '';
  bool _refreshOnNextEnter = true;
  Route<dynamic>? _route;
  void Function()? _onTopAgain;

  @override
  void initState() {
    super.initState();
    _reload();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      // Reader pops back onto the shell route — refresh here too (the
      // tab listener alone missed "finished reading while history was
      // already the selected tab").
      final route = ModalRoute.of(context);
      if (route != null) {
        _route = route;
        _onTopAgain = _reload;
        starRouteObserver.onTopAgain(route, _reload);
      }
    });
  }

  @override
  void dispose() {
    final route = _route;
    if (route != null && _onTopAgain != null) {
      starRouteObserver.remove(route, _onTopAgain!);
    }
    super.dispose();
  }

  Future<void> _reload() async {
    final rows = await ref.read(historyDaoProvider).recent();
    if (!mounted) return;
    setState(() => _rows = rows);
  }

  @override
  Widget build(BuildContext context) {
    // IndexedStack keeps this tab alive — refresh whenever the shell
    // switches back to it so a just-finished chapter shows up. Use the
    // named tab constants, never literals: the Mix/18+ tabs shifted every
    // index (fix 2026-11-30).
    ref.listen(tabIndexProvider, (prev, next) {
      if (next == kTabHistory && _refreshOnNextEnter) {
        _refreshOnNextEnter = false;
        _reload();
      }
      if (next != kTabHistory) _refreshOnNextEnter = true;
    });

    final rows = _rows;
    return Scaffold(
      appBar: starAppBar(
        context,
        ref: ref,
        title: Text(t(context, 'tab.history')),
        actions: [
          // Group/ungroup toggle (user request 2026-10-28) — line-per-
          // chapter by default, grouping opt-in.
          IconButton(
            tooltip: t(context, 'history.toggle_group'),
            icon: Icon(
              _grouped(context) ? Icons.view_agenda_outlined : Icons.layers,
            ),
            onPressed: () => _toggleGrouped(context),
          ),
          IconButton(
            tooltip: t(context, 'history.clear_all'),
            icon: const Icon(Icons.delete_sweep_outlined),
            onPressed: () => _confirmClearAll(context),
          ),
        ],
      ),
      body: rows == null
          ? const SkeletonList()
          : _body(context, rows),
    );
  }

  bool _grouped(BuildContext context) =>
      ref.read(settingsProvider).getBool('history_group_series', false);

  Future<void> _toggleGrouped(BuildContext context) async {
    final nowGrouped = !_grouped(context);
    // ref.read inside callbacks is fine; setState re-reads in build.
    await ref
        .read(settingsProvider.notifier)
        .set('history_group_series', nowGrouped ? '1' : '0');
    if (mounted) setState(() {});
  }

  Widget _body(BuildContext context, List<HistoryRow> rows) {
    final q = _filter.trim().toLowerCase();
    final visible = q.isEmpty
        ? rows
        : rows
            .where((r) =>
                r.title.toLowerCase().contains(q) ||
                (r.originalTitle?.toLowerCase().contains(q) ?? false))
            .toList();
    final grouped = _grouped(context);
    if (visible.isEmpty) {
      return EmptyState(
        icon: rows.isEmpty ? Icons.history_toggle_off : Icons.search_off,
        message: t(
            context, rows.isEmpty ? 'history.empty' : 'library.no_match'),
      );
    }

    String labelFor(int diffDays, DateTime day) => switch (diffDays) {
          0 => t(context, 'history.today'),
          1 => t(context, 'history.yesterday'),
          _ => DateFormat('d MMM', I18nService.lang).format(day),
        };
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
          child: TextField(
            onChanged: (v) => setState(() => _filter = v),
            decoration: InputDecoration(
              isDense: true,
              prefixIcon: const Icon(Icons.search, size: 20),
              hintText: t(context, 'history.filter_hint'),
              border: const OutlineInputBorder(),
            ),
          ),
        ),
        Expanded(
          child: HistoryList(
            rows: visible,
            grouped: grouped,
            labelFor: labelFor,
            onRefresh: _reload,
            onChanged: _reload,
          ),
        ),
      ],
    );
  }

  Future<void> _confirmClearAll(BuildContext context) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(t(context, 'history.clear_all')),
        content: Text(t(context, 'history.clear_body')),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(t(context, 'common.cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(t(context, 'history.clear_go')),
          ),
        ],
      ),
    );
    if (ok != true) return;
    await ref.read(historyDaoProvider).clear();
    await _reload();
  }
}
