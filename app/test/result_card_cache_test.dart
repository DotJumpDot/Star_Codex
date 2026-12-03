import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';

import 'package:star_codex/core/i18n/i18n.dart';
import 'package:star_codex/data/repo/browse_repo.dart';
import 'package:star_codex/ui/browse/result_card.dart';

import 'fake_source.dart';

/// The card's intro-line measurement is CACHED per group instance + inputs
/// (2026-12-04 perf batch): every list emission rebuilds all mounted
/// cards, and the measurement lays out text.
Future<void> main() async {
  TestWidgetsFlutterBinding.ensureInitialized();
  GoogleFonts.config.allowRuntimeFetching = false;
  await I18nService.load();

  testWidgets('intro lines: cached across rebuilds, recomputed when the card changes', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    SearchGroup makeGroup() {
      final g = SearchGroup([
        BrowseCandidate(
          sourceId: 'slow-manga',
          referer: 'https://r/',
          url: 'https://s/nano/',
          title: 'Nano Machine',
          chapterCountHint: 920,
          // A listing TYPE makes the chip label measurable — an 18+ tag
          // later widens it ("มังงะ" → "มังงะ 18+").
          type: 'manga',
        ),
      ]);
      g.dbDescription =
          'A lone mechanic rebuilds machines and quietly outgrows the '
          'academy that discarded him for it.';
      return g;
    }

    final ticker = ValueNotifier<int>(0);
    Widget harness(SearchGroup group) => MaterialApp(
      home: Scaffold(
        body: ValueListenableBuilder<int>(
          valueListenable: ticker,
          builder: (context, v, _) => Column(
            children: [
              ResultCard(
                group: group,
                allGroups: [group],
                sources: [FakeSource('slow-manga')],
                onTap: () {},
                onLongPress: () {},
              ),
              Text('tick $v'),
            ],
          ),
        ),
      ),
    );

    final group = makeGroup();
    ResultCard.debugIntroLinesComputed = 0;
    await tester.pumpWidget(harness(group));
    await tester.pump();
    final first = ResultCard.debugIntroLinesComputed;
    expect(first, greaterThan(0), reason: 'the first build measures');
    expect(find.textContaining('A lone mechanic'), findsOneWidget);

    // Emissions with the same group instance: no re-measuring.
    for (var i = 1; i <= 6; i++) {
      ticker.value = i;
      await tester.pump();
    }
    expect(
      ResultCard.debugIntroLinesComputed,
      first,
      reason: 'unchanged group + width must hit the cache',
    );

    // A page merge re-wraps the group → one fresh measurement, no more.
    final rewrapped = SearchGroup(group.members);
    rewrapped.dbDescription = group.dbDescription;
    await tester.pumpWidget(harness(rewrapped));
    await tester.pump();
    final afterRewrap = ResultCard.debugIntroLinesComputed;
    expect(afterRewrap, first + 1);
    ticker.value++;
    await tester.pump();
    expect(ResultCard.debugIntroLinesComputed, afterRewrap);

    // In-place enrichment (the rendered instance gains an 18+ marker)
    // changes a measured input → exactly one recompute.
    rewrapped.dbTags = const ['18+'];
    ticker.value++;
    await tester.pump();
    expect(ResultCard.debugIntroLinesComputed, afterRewrap + 1);

    // A width change re-measures too (a rotated window, a tablet).
    tester.view.physicalSize = const Size(700, 1400);
    await tester.pumpWidget(harness(rewrapped));
    await tester.pump();
    await tester.pump();
    expect(ResultCard.debugIntroLinesComputed, afterRewrap + 2);
  });
}
