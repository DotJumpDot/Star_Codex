import 'package:flutter/material.dart';

/// Static skeleton building blocks shared by the tab screens while their
/// first DB read is in flight (library, history, offline). Same convention
/// as the browse and detail skeletons: flat surfaceContainerHighest blocks,
/// deliberately NOT animated — a looping shimmer never settles under
/// FakeAsync and hangs `pumpAndSettle` (AGENTS.md testing gotchas).
class SkeletonBlock extends StatelessWidget {
  const SkeletonBlock({
    super.key,
    this.width,
    this.height = 14,
    this.radius = 4,
  });

  final double? width;
  final double height;
  final double radius;

  @override
  Widget build(BuildContext context) => Container(
        width: width,
        height: height,
        decoration: BoxDecoration(
          color: Theme.of(context).colorScheme.surfaceContainerHighest,
          borderRadius: BorderRadius.circular(radius),
        ),
      );
}

/// Poster columns for a grid of cells at least [minCellWidth] wide — the
/// library grid and its skeleton must agree on the count.
int gridColumnsFor(
  double maxWidth, {
  double minCellWidth = 170,
  int min = 2,
  int max = 3,
}) =>
    (maxWidth ~/ minCellWidth).clamp(min, max);

/// Cover + two text lines per row — the shape of a history / offline /
/// updates tile. Non-scrolling: it stands where the real list will.
class SkeletonList extends StatelessWidget {
  const SkeletonList({
    super.key,
    this.items = 8,
    this.coverWidth = 48,
    this.coverHeight = 68,
    this.padding,
  });

  final int items;
  final double coverWidth;
  final double coverHeight;
  final EdgeInsetsGeometry? padding;

  @override
  Widget build(BuildContext context) {
    return ListView.builder(
      physics: const NeverScrollableScrollPhysics(),
      padding: padding,
      itemCount: items,
      itemBuilder: (context, i) => Padding(
        // Odd rows get shorter text bars so the column doesn't read as
        // one striped block.
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        child: Row(
          children: [
            SkeletonBlock(width: coverWidth, height: coverHeight, radius: 6),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  FractionallySizedBox(
                    widthFactor: i.isEven ? 0.7 : 0.5,
                    child: const SkeletonBlock(height: 14),
                  ),
                  const SizedBox(height: 8),
                  FractionallySizedBox(
                    widthFactor: i.isEven ? 0.45 : 0.3,
                    child: const SkeletonBlock(height: 11),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Poster grid placeholder (library grid view): poster + one caption line.
class SkeletonGrid extends StatelessWidget {
  const SkeletonGrid({
    super.key,
    this.columns = 3,
    this.items = 12,
    this.aspectRatio = 0.58,
    this.padding = const EdgeInsets.all(4),
  });

  final int columns;
  final int items;
  final double aspectRatio;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    return GridView.builder(
      physics: const NeverScrollableScrollPhysics(),
      padding: padding,
      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: columns,
        childAspectRatio: aspectRatio,
      ),
      itemCount: items,
      itemBuilder: (context, i) => Padding(
        padding: const EdgeInsets.all(6),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: const SkeletonBlock(width: double.infinity, radius: 8),
            ),
            const SizedBox(height: 6),
            FractionallySizedBox(
              widthFactor: i.isEven ? 0.8 : 0.55,
              child: const SkeletonBlock(height: 12),
            ),
          ],
        ),
      ),
    );
  }
}
