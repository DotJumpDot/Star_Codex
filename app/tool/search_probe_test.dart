// LIVE probe for the main-feed SEARCH (dev tool, NOT part of the suite:
// `flutter test` only scans test/, so this file is never run implicitly).
//
//   cd app && flutter test tool/search_probe_test.dart
//
// It drives the REAL main-feed adapters over the REAL network (dio lane,
// Windows/Dart) and answers one question per source: does SEARCH return
// search results, or the site's own feed? For each source it fetches the
// feed, then searches a nonsense query and "one piece" on pages 1..4 and
// counts how many hits are the source's own latest-feed URLs.
//
// Expect: every reachable source reports sameAsFeed=0. nano-manga used to
// report 20 hits / 12 from its feed for a nonsense query — it 301s a
// no-match search to its homepage, and the classic parser took the
// homepage grid for results (user report 2026-12-06: "a search still shows
// the normal feed"). Sources behind Cloudflare fail on Windows by design
// (the WAF ladder needs the device lanes).

// ignore_for_file: avoid_print — a probe prints its report by design.

import 'package:flutter_test/flutter_test.dart';
import 'package:star_codex/core/net/safe_http.dart';
import 'package:star_codex/data/sources/madara/configs.dart';
import 'package:star_codex/data/sources/madara/madara_source.dart';
import 'package:star_codex/data/sources/nekopost/nekopost_source.dart';
import 'package:star_codex/data/sources/source_api.dart';
import 'package:star_codex/data/sources/source_registry.dart';

const _queries = ['zzqqxy no such title', 'one piece'];

void main() {
  final http = SafeHttp();
  final sources = <Source>[
    for (final c in madaraConfigs)
      if (isNormalSource(c.id)) MadaraSource(c, http),
    NekopostSource(http),
  ];

  // Plain test() body (no widget binding): real HTTP is allowed.
  test('search never answers with the feed', () async {
    var feedAsSearch = 0;
    for (final s in sources) {
      List<String> feed;
      try {
        final latest = await s.latest().timeout(const Duration(seconds: 60));
        feed = [for (final e in latest) e.url];
      } catch (e) {
        print('${s.id}: feed ERR(${e.toString().split('\n').first})');
        continue;
      }
      for (final q in _queries) {
        final sb = StringBuffer('${s.id}: search("$q") feed=${feed.length}');
        final seen = <String>{};
        for (var page = 1; page <= 4; page++) {
          try {
            final res =
                await s.search(q, page: page).timeout(const Duration(seconds: 60));
            final urls = [for (final e in res) e.url];
            final inFeed = urls.where(feed.contains).length;
            feedAsSearch += inFeed;
            final fresh = urls.where(seen.add).length;
            sb.write('\n    p$page: hits=${urls.length} '
                'sameAsFeed=$inFeed newTitles=$fresh');
          } catch (e) {
            sb.write('\n    p$page: ERR(${e.toString().split('\n').first})');
            break;
          }
        }
        print(sb);
      }
    }
    print(feedAsSearch == 0
        ? 'FEED-AS-SEARCH: none'
        : 'FEED-AS-SEARCH: $feedAsSearch hits were the feed');
  }, timeout: const Timeout(Duration(minutes: 15)));
}
