import 'package:flutter/widgets.dart';

/// [SliverChildBuilderDelegate] that knows the strip's exact total height
/// before layout.
///
/// RenderSliverList otherwise EXTRAPOLATES maxScrollExtent from the
/// children built so far (viewport + cacheExtent only). For a chapter with
/// variable-height pages that meant a 40-page chapter reported a max
/// extent worth ~10 pages: the drawer's position slider clamped there,
/// and any far jump landed around page 10 no matter the target (user
/// report 2026-12-01 — on page 6 the slider could not pass ~page 10).
/// [heights] is the reader's own per-slot reserve (exact once dimensions
/// are known, estimates otherwise), so the true extent is known without
/// laying anything out.
class SlotListDelegate extends SliverChildBuilderDelegate {
  SlotListDelegate({
    required NullableIndexedWidgetBuilder itemBuilder,
    required List<double> heights,
    bool addAutomaticKeepAlives = true,
    bool addRepaintBoundaries = true,
    bool addSemanticIndexes = true,
  }) : _heights = heights,
       super(
         itemBuilder,
         childCount: heights.length,
         addAutomaticKeepAlives: addAutomaticKeepAlives,
         addRepaintBoundaries: addRepaintBoundaries,
         addSemanticIndexes: addSemanticIndexes,
       );

  /// Live reference: dimension fix-ups mutate it in place, so the next
  /// layout estimates against the freshest numbers.
  final List<double> _heights;

  @override
  double? estimateMaxScrollOffset(
    int firstIndex,
    int lastIndex,
    double leadingScrollOffset,
    double trailingScrollOffset,
  ) {
    var total = 0.0;
    for (final h in _heights) {
      total += h;
    }
    return total;
  }
}
