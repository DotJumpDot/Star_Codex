import 'package:flutter_test/flutter_test.dart';

import 'package:star_codex/data/repo/browse_merge.dart';
import 'package:star_codex/data/repo/browse_merge_isolate.dart';

/// The off-thread merge must produce the SAME list as the inline one
/// (2026-12-04 perf batch) — it only moves the work, never changes it.
void main() {
  BrowseCandidate cand(String source, String title, {int? hint}) =>
      BrowseCandidate(
        sourceId: source,
        referer: 'https://r/',
        url: 'https://s/$source/${title.hashCode}/',
        title: title,
        chapterCountHint: hint,
      );

  test('isolate merge equals the inline merge', () async {
    final existing = mergeIntoGroups(const [], [
      cand('a', 'overgeared', hint: 100),
      cand('b', 'ovegeare', hint: 90), // similar band
      cand('a', 'Nano Machine', hint: 50),
      cand('a', 'Solo Leveling', hint: 30),
    ]);
    existing.first.dbSeriesId = 7; // enrichment must ride along
    final incoming = [
      // duplicate of an existing group's series (fuzzy merge, new hint)
      SearchGroup([cand('b', 'overgeared r', hint: 500)]),
      // brand-new cards, one in the similar band of an old one
      SearchGroup([cand('b', 'Nano Machine Season 2', hint: 10)]),
      SearchGroup([cand('b', 'Unrelated Title', hint: 1)]),
    ];

    final inline = mergeGroupLists(existing, incoming);
    final offThread = await mergeGroupListsInIsolate(existing, incoming);

    expect(offThread.length, inline.length);
    for (var i = 0; i < inline.length; i++) {
      final a = inline[i];
      final b = offThread[i];
      expect(b.displayTitle, a.displayTitle, reason: 'group $i title');
      expect(
        b.members.map((m) => '${m.sourceId}|${m.url}').toSet(),
        a.members.map((m) => '${m.sourceId}|${m.url}').toSet(),
        reason: 'group $i members',
      );
      expect(b.primary.url, a.primary.url, reason: 'group $i primary');
      expect(b.chapterCount, a.chapterCount);
      expect(b.similarTo.toSet(), a.similarTo.toSet(), reason: 'group $i similar');
    }
    // Enrichment fields survive the copy for existing groups.
    expect(offThread.first.dbSeriesId, 7);
    // "overgeared" gained a higher-hint member, so its primary title moved
    // — its old similar-band relation is gone in BOTH paths.
    expect(offThread[0].similarTo, isNot(contains(1)));
    expect(inline[0].similarTo, isNot(contains(1)));
  });
}
