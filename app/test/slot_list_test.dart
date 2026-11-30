import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:star_codex/ui/reader/slot_list.dart';

/// Regression for the drawer position slider (user report 2026-12-01):
/// ListView's default maxScrollExtent is extrapolated from the children
/// built so far, so far jumps clamped around page 10 of a 40-page strip.
/// [SlotListDelegate] feeds the full sum of slot heights instead.
void main() {
  testWidgets('reports the exact strip extent and allows a far jump',
      (tester) async {
    // Variable heights that INCREASE with the index: extrapolating from
    // the first few built slots would underestimate the total badly.
    final heights = [for (var i = 0; i < 40; i++) 300.0 + i * 100];
    final total = heights.fold<double>(0, (a, b) => a + b);
    final controller = ScrollController();
    addTearDown(controller.dispose);
    late VoidCallback rebuild;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) {
              rebuild = () => setState(() {});
              return SizedBox(
                height: 600,
                child: ListView.custom(
                  controller: controller,
                  childrenDelegate: SlotListDelegate(
                    heights: heights,
                    itemBuilder: (context, i) =>
                        SizedBox(height: heights[i], child: Text('p$i')),
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );

    expect(controller.position.maxScrollExtent, total - 600);

    // The reported failure: jumping to the far end must land there, not
    // clamp near the top.
    controller.jumpTo(total - 600);
    await tester.pump();
    expect(controller.offset, total - 600);

    // A dimension fix-up mutates the live heights list — the next layout
    // (the reader's setState) must use the new total.
    heights[39] += 400;
    rebuild();
    await tester.pump();
    expect(controller.position.maxScrollExtent, total + 400 - 600);
  });
}
