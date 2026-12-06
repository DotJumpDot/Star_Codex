import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite/sqflite.dart' show Database;

import 'package:star_codex/core/foreground_guard.dart';
import 'package:star_codex/core/utils/title_match.dart';
import 'package:star_codex/core/utils/title_norm.dart';
import 'package:star_codex/data/dao/chapters_dao.dart';
import 'package:star_codex/data/dao/library_dao.dart';
import 'package:star_codex/data/dao/search_history_dao.dart';
import 'package:star_codex/data/dao/series_dao.dart';
import 'package:star_codex/data/dao/settings_dao.dart';
import 'package:star_codex/data/dao/tags_dao.dart';
import 'package:star_codex/data/repo/browse_filter_judge.dart';
import 'package:star_codex/data/repo/browse_repo.dart';
import 'package:star_codex/data/repo/series_repo.dart';
import 'package:star_codex/data/repo/updates_repo.dart';
import 'package:star_codex/data/sources/source_api.dart';

import 'fake_source.dart';
import 'helpers.dart';

/// Each background sweep parks while a reader is on screen and finishes
/// after it closes (2026-12-06). A sweep is a chain of page fetches, each
/// parsed on the UI isolate — while they ran, page turns stuttered.
void main() {
  late Database db;
  late SeriesDao seriesDao;
  late ChaptersDao chaptersDao;
  late LibraryDao libraryDao;
  late SettingsDao settingsDao;
  late ForegroundGuard guard;

  /// Long enough for a parked sweep to prove it is not running, and for
  /// a released one to be scheduled — real time, no fake clock.
  const beat = Duration(milliseconds: 200);

  setUp(() async {
    db = await openTestDb();
    seriesDao = SeriesDao(db);
    chaptersDao = ChaptersDao(db);
    libraryDao = LibraryDao(db);
    settingsDao = SettingsDao(db);
    guard = ForegroundGuard(settle: Duration.zero);
  });

  SeriesRepo seriesRepoWith(List<FakeSource> sources) => SeriesRepo(
        sources: sources,
        seriesDao: seriesDao,
        chaptersDao: chaptersDao,
        tagsDao: TagsDao(db),
        libraryDao: libraryDao,
        downloadsDao: DownloadsDao(db),
        settingsDao: settingsDao,
        guard: guard,
      );

  BrowseRepo repoWith(List<FakeSource> sources) => BrowseRepo(
        sources: sources,
        seriesDao: seriesDao,
        chaptersDao: chaptersDao,
        libraryDao: libraryDao,
        tagsDao: TagsDao(db),
        historyDao: SearchHistoryDao(db),
        seriesRepo: seriesRepoWith(sources),
        guard: guard,
      );

  /// A source with two undated, covered cards (the shape every Madara /
  /// bully tile has) and a detail page behind each.
  FakeSource cards() => FakeSource(
        'bully-manga',
        latestResults: const [
          SourceSeries(
            url: 'https://bully-manga.com/the-childe',
            title: 'The Childe',
            coverUrl: 'https://bully-manga.com/c/childe.jpg',
          ),
          SourceSeries(
            url: 'https://bully-manga.com/one-piece',
            title: 'One Piece',
            coverUrl: 'https://bully-manga.com/c/op.jpg',
          ),
        ],
        details: const {
          'https://bully-manga.com/the-childe': SourceSeriesDetail(
            title: 'The Childe',
            chapters: [
              SourceChapter(
                  url: 'https://bully-manga.com/the-childe-ep0001',
                  title: 'ตอนที่ 1',
                  number: 1),
            ],
          ),
          'https://bully-manga.com/one-piece': SourceSeriesDetail(
            title: 'One Piece',
            chapters: [
              SourceChapter(
                  url: 'https://bully-manga.com/one-piece-ep0001',
                  title: 'ตอนที่ 1',
                  number: 1),
            ],
          ),
        },
      );

  test('feed backfill: no detail fetch while the user reads, then all',
      () async {
    final src = cards();
    final repo = repoWith([src]);
    final page = await repo.latest(); // the listing itself is not gated
    expect(page.groups, hasLength(2));

    guard.enter();
    final sweep = repo.materializeIncompleteGroups(page.groups, budget: 0);
    await Future<void>.delayed(beat);
    expect(src.detailCalls, 0,
        reason: 'every card is a page fetch + a UI-isolate parse');

    guard.exit();
    await sweep;
    expect(src.detailCalls, 2, reason: 'nothing was skipped — only delayed');
  });

  test('filter judge: parks between cards the same way', () async {
    final src = cards();
    final repo = repoWith([src]);
    final page = await repo.latest();

    guard.enter();
    final sweep = repo.judgeForFilter(
      page.groups,
      const BrowseFilters(tags: {'Action'}),
    );
    await Future<void>.delayed(beat);
    expect(src.detailCalls, 0);

    guard.exit();
    await sweep;
    expect(src.detailCalls, 2);
  });

  test('cross-site probe: waits between sites', () async {
    final home = FakeSource('slow-manga');
    final others = [
      FakeSource('go-manga', searchResults: const {
        'Nano Machine': [SourceSeries(url: 'https://go-manga.com/nano/', title: 'Nano Machine')],
      }),
      FakeSource('up-manga', searchResults: const {
        'Nano Machine': [SourceSeries(url: 'https://up-manga.com/nano/', title: 'Nano Machine')],
      }),
    ];
    final repo = seriesRepoWith([home, ...others]);
    final seriesId = await seriesDao.upsertByTitleNorm(Series(
      title: 'Nano Machine',
      titleNorm: normalizeTitle('Nano Machine'),
      createdAt: 0,
      updatedAt: 0,
    ));
    await seriesDao.upsertSource(SeriesSource(
      seriesId: seriesId,
      sourceId: 'slow-manga',
      sourceUrl: 'https://slow-manga.net/nano/',
      fetchedAt: 0,
    ));

    guard.enter();
    final probe = repo.probeOtherSources(
      seriesId,
      candidate: TitleCandidate.fromRaw('Nano Machine'),
      queries: const ['Nano Machine'],
    );
    await Future<void>.delayed(beat);
    expect(others.map((s) => s.searchCalls).toList(), [0, 0],
        reason: 'one site is up to three search pages parsed on the UI isolate');

    guard.exit();
    expect(await probe, isTrue);
    expect(others.map((s) => s.searchCalls).toList(), [1, 1]);
    expect(
      await seriesDao.findSeriesIdBySourceLink(
          'up-manga', 'https://up-manga.com/nano/'),
      seriesId,
    );
  });

  test('library update sweep: waits between links', () async {
    final a = FakeSource('slow-manga', details: const {
      'https://slow-manga.net/n/': SourceSeriesDetail(
        title: 'Nano Machine',
        chapters: [
          SourceChapter(
              url: 'https://slow-manga.net/n/1',
              title: 'ตอนที่ 1',
              number: 1,
              uploadedAt: 1000),
        ],
      ),
    });
    final b = FakeSource('go-manga', details: const {
      'https://go-manga.com/s/': SourceSeriesDetail(
        title: 'Solo Leveling',
        chapters: [
          SourceChapter(
              url: 'https://go-manga.com/s/1',
              title: 'ตอนที่ 1',
              number: 1,
              uploadedAt: 1000),
        ],
      ),
    });
    for (final (src, norm, url) in [
      (a, 'nano machine', 'https://slow-manga.net/n/'),
      (b, 'solo leveling', 'https://go-manga.com/s/'),
    ]) {
      final id = await seriesDao.upsertByTitleNorm(Series(
        title: norm,
        titleNorm: norm,
        createdAt: 0,
        updatedAt: 0,
      ));
      await seriesDao.upsertSource(SeriesSource(
        seriesId: id,
        sourceId: src.id,
        sourceUrl: url,
        fetchedAt: 0,
      ));
      await libraryDao.add(id, 0);
    }
    final repo = UpdatesRepo(
      sources: [a, b],
      seriesDao: seriesDao,
      chaptersDao: chaptersDao,
      libraryDao: libraryDao,
      settingsDao: settingsDao,
      guard: guard,
    );

    guard.enter();
    final sweep = repo.checkAll(force: true);
    await Future<void>.delayed(beat);
    expect(a.detailCalls + b.detailCalls, 0,
        reason: 'a library of 40-150 such links was the laggy window');

    guard.exit();
    expect(await sweep, 2, reason: 'both new chapters land after the read');
  });
}
