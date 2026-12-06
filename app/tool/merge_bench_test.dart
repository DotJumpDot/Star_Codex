// Cost of the page-1 feed merges — a tool, never part of the default
// suite (tool/). The feed emits a partial after EVERY source lands and
// merges that partial INLINE on the UI isolate (pagination merges run
// off-thread), so the last partial pays a full merge + similar-band pass.
//
//   flutter test tool/merge_bench_test.dart
import 'package:flutter_test/flutter_test.dart';
import 'package:star_codex/data/repo/browse_merge.dart';
import 'package:star_codex/data/sources/source_api.dart';

const _words = [
  'the', 'hero', 'returns', 'another', 'world', 'survival', 'academy',
  'sword', 'king', 'dragon', 'reincarnated', 'slime', 'level', 'max',
  'secret', 'empire', 'guild', 'revenge', 'dungeon', 'master', 'lord',
  'magic', 'emperor', 'trait', 'golden', 'infinite', 'necromancer',
];

String _title(int i) {
  final a = _words[i % _words.length];
  final b = _words[(i * 7) % _words.length];
  final c = _words[(i * 13) % _words.length];
  // One card in three carries the Thai subtitle most sites append.
  final thai = i % 3 == 0 ? ' ผู้กลับมา${i % 9}' : '';
  return '$i $a $b $c$thai';
}

List<SourceSeries> _source(String id, int n, int salt) => [
      for (var i = 0; i < n; i++)
        SourceSeries(
          url: 'https://$id.example.com/manga/series-$salt-$i/',
          title: _title((i + salt * 3) ~/ 4), // overlapping titles across sources
          coverUrl: 'https://cdn.$id.example.com/c/$i.jpg',
          chapterCountHint: 20 + i,
          type: 'manga',
        ),
    ];

void main() {
  test('page-1 merge cost per partial emission', () {
    const sources = 11;
    const perSource = 25;
    final all = <BrowseCandidate>[];
    final rows = <String>[];
    for (var s = 0; s < sources; s++) {
      final src = _source('s$s', perSource, s);
      all.addAll([
        for (final i in src)
          BrowseCandidate(
            sourceId: 's$s',
            referer: '',
            url: i.url,
            title: i.title,
            coverUrl: i.coverUrl,
            chapterCountHint: i.chapterCountHint,
            type: i.type,
          ),
      ]);
      // Warm-up then measure this partial's full merge.
      mergeIntoGroups(const [], all);
      final times = <int>[];
      var groups = 0;
      for (var r = 0; r < 5; r++) {
        final sw = Stopwatch()..start();
        final out = mergeIntoGroups(const [], all);
        times.add(sw.elapsedMicroseconds);
        groups = out.length;
      }
      times.sort();
      rows.add(
        'partial ${s + 1}/$sources  cards=${all.length.toString().padLeft(4)}  '
        'groups=$groups  median=${(times[2] / 1000).toStringAsFixed(1)} ms  '
        'max=${(times.last / 1000).toStringAsFixed(1)} ms',
      );
    }
    final text = rows.join('\n');
    // ignore: avoid_print
    print('\n$text');
  });
}
