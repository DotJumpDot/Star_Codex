// LIVE probe of the sticky-date path with the REAL bully adapter (dev tool,
// never part of the suite): what the cards' labels are, what the adapter
// flags as day-level, and whether a stored link date for the same chapter
// tightens a tile through BrowseRepo.latest — the scenario the emulator
// database showed NOT tightening (2026-12-07).
//
//   cd app && flutter test tool/sticky_probe_test.dart
//
// ignore_for_file: avoid_print — a probe prints its report by design.

import 'package:flutter_test/flutter_test.dart';

import 'package:star_codex/core/net/safe_http.dart';
import 'package:star_codex/data/dao/chapters_dao.dart';
import 'package:star_codex/data/dao/feed_anchor_dao.dart';
import 'package:star_codex/data/dao/library_dao.dart';
import 'package:star_codex/data/dao/search_history_dao.dart';
import 'package:star_codex/data/dao/series_dao.dart';
import 'package:star_codex/data/dao/settings_dao.dart';
import 'package:star_codex/data/dao/tags_dao.dart';
import 'package:star_codex/data/repo/browse_repo.dart';
import 'package:star_codex/data/repo/series_repo.dart';
import 'package:star_codex/data/sources/bully/bully_source.dart';

import '../test/helpers.dart';

String t(int? ms) => ms == null
    ? '-'
    : DateTime.fromMillisecondsSinceEpoch(ms).toIso8601String();

void main() {
  test('live bully tiles: day-level flags + stored-date tightening', () async {
    final http = SafeHttp();
    final src = BullyMangaSource(http);

    // 1. The raw card labels (unique, with code points for the odd ones).
    final body =
        await http.getHtml(Uri.parse('https://bully-manga.com/genres/all'), referer: 'https://bully-manga.com/');
    final labels = <String, int>{};
    for (final m in RegExp(r'class="card__go"[^>]*>(?:<b[^>]*>[^<]*</b>)?<span>([^<]*)</span>')
        .allMatches(body)) {
      final raw = m.group(1)!.trim();
      labels[raw] = (labels[raw] ?? 0) + 1;
    }
    print('LIVE card labels:');
    for (final e in labels.entries) {
      final cps = e.key.runes.map((r) => r.toRadixString(16)).join(' ');
      print('  "${e.key}" x${e.value}   [$cps]  dayLevel=${bullyLabelIsDayLevel(e.key)}');
    }

    // 2. What the adapter hands to the repo.
    final tiles = await src.latest();
    final now = DateTime.now().millisecondsSinceEpoch;
    print('LIVE tiles: ${tiles.length}');
    for (final x in tiles.take(6)) {
      print('  dayLevel=${x.lastUpdatedIsDayLevel} hint=${x.chapterCountHint} '
          'ageMin=${x.lastUpdatedMs == null ? '-' : (now - x.lastUpdatedMs!) ~/ 60000} '
          '${x.url}');
    }
    expect(tiles, isNotEmpty);

    // 3. The repo flow with a real anchor table + a stored link date.
    final db = await openTestDb();
    final seriesDao = SeriesDao(db);
    final chaptersDao = ChaptersDao(db);
    final repo = BrowseRepo(
      sources: [src],
      seriesDao: seriesDao,
      chaptersDao: chaptersDao,
      libraryDao: LibraryDao(db),
      tagsDao: TagsDao(db),
      historyDao: SearchHistoryDao(db),
      seriesRepo: SeriesRepo(
        sources: [src],
        seriesDao: seriesDao,
        chaptersDao: chaptersDao,
        tagsDao: TagsDao(db),
        libraryDao: LibraryDao(db),
        downloadsDao: DownloadsDao(db),
        settingsDao: SettingsDao(db),
      ),
      feedAnchors: FeedAnchorDao(db),
    );
    final first = await repo.latest();
    final sighting = first.groups.first.lastUpdatedMs;
    print('first sighting stamp: ${t(sighting)}');

    // The series page was fetched since: the same chapter, 11 h earlier.
    final target = tiles.first;
    final seriesId = await seriesDao.upsertByTitleNorm(Series(
      title: 'Probe Target',
      titleNorm: 'probe target',
      createdAt: 0,
      updatedAt: 0,
    ));
    await seriesDao.upsertSource(SeriesSource(
      seriesId: seriesId,
      sourceId: 'bully-manga',
      sourceUrl: target.url,
      lastChapterNumber: target.chapterCountHint?.toDouble(),
      lastUpdatedAt: sighting! - 11 * 3600 * 1000,
      fetchedAt: 0,
    ));
    final links =
        await seriesDao.linkDatesForUrls('bully-manga', [target.url]);
    print('linkDatesForUrls → $links');

    final second = await repo.latest();
    final group = second.groups.firstWhere(
      (g) => g.members.any((m) => m.url == target.url),
    );
    final member = group.members.firstWhere((m) => m.url == target.url);
    print('after: tile stamp ${t(member.lastUpdatedMs)} '
        '(expected ${t(sighting - 11 * 3600 * 1000)})');
    expect(member.lastUpdatedMs, sighting - 11 * 3600 * 1000);
  }, timeout: const Timeout(Duration(minutes: 3)));
}
