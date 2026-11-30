import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/i18n/i18n.dart';
import '../../core/providers.dart';
import '../../core/utils/thai.dart';
import '../../data/dao/chapters_dao.dart';
import '../../data/repo/series_repo.dart';
import '../browse/source_palette.dart';

/// One picker row's height. Fixed so the list can OPEN scrolled to the
/// current chapter (the offset is rows × extent); dense ListTiles are 48.
const double _pickerRowExtent = 52;

/// Search field plus sheet padding above the list — subtracted from the
/// sheet height to estimate the list viewport when centering a row.
const double _pickerHeaderExtent = 60;

/// Chapter selector bottom sheet (doc 10 §6): merged number list with the
/// current chapter highlighted and the doc 09 source dots; search filters
/// by number. Opens scrolled to the CURRENT chapter — a 900-chapter series
/// used to open on chapter 1, hundreds of rows away (review 2026-11-30).
/// Picking pushes the reader route via [onPick].
Future<void> showChapterPicker(
  BuildContext context,
  WidgetRef ref, {
  required SeriesDetailVm vm,
  required Chapter current,
  required void Function(Chapter chapter, String sourceId) onPick,
}) {
  // Registry-order source colors (consistent with browse + detail).
  final sources = ref.read(sourcesProvider);
  int registryIndex(String id) {
    for (var i = 0; i < sources.length; i++) {
      if (sources[i].id == id) return i;
    }
    return 0;
  }

  return showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (sheetContext) => _ChapterPickerSheet(
      vm: vm,
      current: current,
      onPick: onPick,
      colorFor: (sourceId) => sourceDotColor(registryIndex(sourceId)),
      viewportHeight:
          MediaQuery.of(sheetContext).size.height * 0.75 - _pickerHeaderExtent,
    ),
  );
}

/// Initial list offset that centers the current chapter's row, clamped to
/// the scrollable range. 0 when the chapter has no row (or sits near the
/// top, where centering would scroll past the start).
double _pickerStartOffset(
  SeriesDetailVm vm,
  Chapter current,
  double viewportHeight,
) {
  final numbers = vm.chaptersByNumber.keys.toList()..sort();
  var index = -1;
  for (var i = 0; i < numbers.length; i++) {
    // Tolerance, not ==: chapter numbers are REALs that may differ by a
    // rounding ulp between listings.
    if ((numbers[i] - current.number).abs() < 1e-6) {
      index = i;
      break;
    }
  }
  if (index < 0) return 0;
  final centered =
      index * _pickerRowExtent - (viewportHeight - _pickerRowExtent) / 2;
  final maxScroll =
      math.max(0.0, numbers.length * _pickerRowExtent - viewportHeight);
  return centered.clamp(0.0, maxScroll);
}

/// Owns the query text and the list's ScrollController (created once with
/// the current-chapter offset, disposed with the sheet — a controller made
/// inside `build` would reset the offset on every keystroke).
class _ChapterPickerSheet extends StatefulWidget {
  const _ChapterPickerSheet({
    required this.vm,
    required this.current,
    required this.onPick,
    required this.colorFor,
    required this.viewportHeight,
  });

  final SeriesDetailVm vm;
  final Chapter current;
  final void Function(Chapter chapter, String sourceId) onPick;
  final Color Function(String sourceId) colorFor;
  final double viewportHeight;

  @override
  State<_ChapterPickerSheet> createState() => _ChapterPickerSheetState();
}

class _ChapterPickerSheetState extends State<_ChapterPickerSheet> {
  late final _scroll = ScrollController(
    initialScrollOffset:
        _pickerStartOffset(widget.vm, widget.current, widget.viewportHeight),
  );
  var _query = '';

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final vm = widget.vm;
    final current = widget.current;
    final numbers = vm.chaptersByNumber.keys.toList()..sort();
    final q = _query.trim();
    final filtered = q.isEmpty
        ? numbers
        : numbers
            .where(
              (n) =>
                  formatChapterNumber(n).contains(q) ||
                  (vm.chaptersByNumber[n]!.first.title ?? '')
                      .toLowerCase()
                      .contains(q.toLowerCase()),
            )
            .toList(growable: false);
    return SizedBox(
      height: MediaQuery.of(context).size.height * 0.75,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: TextField(
              autofocus: false,
              onChanged: (v) => setState(() => _query = v),
              decoration: InputDecoration(
                isDense: true,
                prefixIcon: const Icon(Icons.search, size: 20),
                hintText: t(context, 'detail.search_chapters'),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(20),
                ),
              ),
            ),
          ),
          Expanded(
            child: ListView.builder(
              controller: _scroll,
              itemExtent: _pickerRowExtent,
              itemCount: filtered.length,
              itemBuilder: (context, i) {
                final number = filtered[i];
                final copies = vm.chaptersByNumber[number]!;
                final isCurrent = copies.any(
                  (c) =>
                      c.sourceId == current.sourceId && (c.id == current.id),
                );
                return ListTile(
                  dense: true,
                  selected: isCurrent,
                  leading: isCurrent
                      ? Icon(
                          Icons.play_arrow,
                          size: 18,
                          color: Theme.of(context).colorScheme.primary,
                        )
                      : null,
                  title: Text(
                    tFmt(context, 'detail.chapter_number', {
                      'n': formatChapterNumber(number),
                    }),
                  ),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      for (final link in vm.links)
                        if (copies.any((c) => c.sourceId == link.sourceId))
                          Padding(
                            padding: const EdgeInsets.only(left: 3),
                            child: SourceDot(
                              color: widget.colorFor(link.sourceId),
                            ),
                          ),
                    ],
                  ),
                  onTap: () {
                    // Prefer the current source's copy, else any.
                    Chapter pick = copies.first;
                    for (final c in copies) {
                      if (c.sourceId == current.sourceId) pick = c;
                    }
                    Navigator.pop(context);
                    widget.onPick(pick, pick.sourceId);
                  },
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
