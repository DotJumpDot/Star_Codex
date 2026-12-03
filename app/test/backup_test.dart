import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite/sqflite.dart' show Database;

import 'package:star_codex/core/utils/title_norm.dart';
import 'package:star_codex/data/backup/backup_files.dart';
import 'package:star_codex/data/backup/backup_models.dart';
import 'package:star_codex/data/backup/backup_repo.dart';
import 'package:star_codex/data/dao/chapters_dao.dart';
import 'package:star_codex/data/dao/library_dao.dart';
import 'package:star_codex/data/dao/series_dao.dart';
import 'package:star_codex/data/dao/settings_dao.dart';
import 'package:star_codex/data/dao/tags_dao.dart';

import 'helpers.dart';

/// Text-only backup file (user request 2026-12-03): one JSON file with
/// library / favorites / categories / history + progress / settings, no
/// images; import MERGES into another database ("phone") and never
/// overwrites progress that is already there.
void main() {
  late Database phoneA;
  late Database phoneB;

  setUp(() async {
    phoneA = await openTestDb();
    phoneB = await openTestDb();
  });

  tearDown(() async {
    await phoneA.close();
    await phoneB.close();
  });

  const title = 'Nano Machine นาโนแมชชีน';
  final norm = normalizeTitle(title);

  /// Phone A holds one fully-loaded series (library super-favorite, a
  /// category, tags, two chapters with progress + history) and one series
  /// with no reading state at all (must NOT be exported).
  Future<void> seedPhoneA() async {
    final seriesDao = SeriesDao(phoneA);
    final chapters = ChaptersDao(phoneA);
    final library = LibraryDao(phoneA);
    final sid = await seriesDao.insert(
      Series(
        title: title,
        originalTitle: 'Nano Machine',
        titleNorm: norm,
        type: 'manhwa',
        status: 'ongoing',
        description: 'intro text',
        createdAt: 1000,
        updatedAt: 2000,
      ),
    );
    await seriesDao.upsertSource(
      const SeriesSource(
        seriesId: 0,
        sourceId: 'slow-manga',
        sourceUrl: 'https://www.slow-manga.net/manga/nano-machine/',
        sourceTitle: 'Nano Machine',
        coverUrl: 'https://cdn.example/x.jpg',
        lastChapterNumber: 920,
        lastUpdatedAt: 5000,
        fetchedAt: 9000,
      ).copyWithSeriesId(sid),
    );
    await TagsDao(phoneA).setForSeries(sid, ['Action', 'Sci-Fi']);
    final cat = await library.addCategory('เรื่องโปรด');
    await library.addToCategory(sid, cat);
    final c1 = await chapters.upsert(
      Chapter(
        seriesId: sid,
        sourceId: 'slow-manga',
        number: 1,
        title: 'ตอนที่ 1',
        url: 'https://www.slow-manga.net/manga/nano-machine/1/',
        uploadedAt: 100,
        fetchedAt: 9000,
      ),
    );
    final c2 = await chapters.upsert(
      Chapter(
        seriesId: sid,
        sourceId: 'slow-manga',
        number: 2,
        title: 'ตอนที่ 2',
        url: 'https://www.slow-manga.net/manga/nano-machine/2/',
        uploadedAt: 200,
        fetchedAt: 9000,
      ),
    );
    await chapters.saveProgress(c1, pageIndex: 0, completed: true, readAt: 777);
    await chapters.saveProgress(c2, pageIndex: 5, completed: false);
    await HistoryDao(phoneA).recordCompletion(c1, sid, 777);
    await library.add(sid, 1234);
    await library.setFavorite(sid, 2, 1234);
    await phoneA.rawUpdate(
      'UPDATE library SET last_read_chapter_id = ?, last_seen_at = ? '
      'WHERE series_id = ?',
      [c2, 4321, sid],
    );
    await SettingsDao(phoneA).upsert('theme', 'nord');
    // Reading state without library membership: still part of a backup.
    final other = await seriesDao.insert(
      const Series(
        title: 'History Only',
        titleNorm: 'history only',
        createdAt: 1,
        updatedAt: 1,
      ),
    );
    final oc = await chapters.upsert(
      Chapter(
        seriesId: other,
        sourceId: 'go-manga',
        number: 1,
        url: 'https://www.go-manga.com/history-only/1/',
        fetchedAt: 1,
      ),
    );
    await chapters.markStarted(oc);
    // No state at all → not exported.
    await seriesDao.insert(
      const Series(
        title: 'Lonely Series',
        titleNorm: 'lonely series',
        createdAt: 1,
        updatedAt: 1,
      ),
    );
  }

  test('codec: round trip keeps every field, including a bare "started"',
      () {
    const data = BackupData(
      appVersion: '1.8.1',
      exportedAt: 42,
      settings: {'theme': 'nord'},
      categories: ['เรื่องโปรด'],
      series: [
        BackupSeries(
          title: 'T',
          type: 'manhwa',
          tags: ['Action'],
          inLibrary: true,
          favorite: 2,
          addedAt: 10,
          lastSeenAt: 20,
          categories: ['เรื่องโปรด'],
          links: [
            BackupLink(
              sourceId: 'slow-manga',
              url: 'https://s/x/',
              lastChapterNumber: 920,
            ),
          ],
          chapters: [
            BackupChapter(
              sourceId: 'slow-manga',
              number: 1,
              url: 'https://s/x/1/',
              completed: true,
              readAt: 777,
              timesRead: 2,
              hadProgress: true,
            ),
            BackupChapter(
              sourceId: 'slow-manga',
              number: 2.5,
              url: 'https://s/x/2.5/',
              hadProgress: true, // page 0, not completed → "started"
            ),
          ],
          lastRead: ('slow-manga', 2.5),
        ),
      ],
    );
    final text = data.encode();
    expect(text, contains('"format": "starcodex-backup"'));
    final back = BackupData.decode(text);
    expect(back.appVersion, '1.8.1');
    expect(back.settings, {'theme': 'nord'});
    expect(back.categories, ['เรื่องโปรด']);
    final s = back.series.single;
    expect(s.title, 'T');
    expect(s.favorite, 2);
    expect(s.inLibrary, isTrue);
    expect(s.lastRead, ('slow-manga', 2.5));
    expect(s.links.single.lastChapterNumber, 920);
    expect(s.chapters[0].completed, isTrue);
    expect(s.chapters[0].readAt, 777);
    expect(s.chapters[0].timesRead, 2);
    expect(s.chapters[1].hadProgress, isTrue, reason: 'started marker');
    expect(s.chapters[1].completed, isFalse);
    expect(text, contains('"started": true'));
  });

  test('codec: rejects garbage, foreign files and newer versions', () {
    expect(() => BackupData.decode('not json'), throwsA(isA<BackupFormatException>()));
    expect(() => BackupData.decode('[1,2]'), throwsA(isA<BackupFormatException>()));
    expect(
      () => BackupData.decode('{"format":"other","version":1}'),
      throwsA(isA<BackupFormatException>()),
    );
    expect(
      () => BackupData.decode(
        '{"format":"starcodex-backup","version":99,"series":[]}',
      ),
      throwsA(
        isA<BackupFormatException>().having(
          (e) => e.message,
          'message',
          contains('newer'),
        ),
      ),
    );
  });

  test('file name is sortable and locale-independent', () {
    expect(
      BackupFiles.suggestedName(DateTime(2026, 12, 31, 14, 5)),
      'starcodex-backup-20261231-1405.json',
    );
  });

  test('phone A → file → phone B restores library, history and settings',
      () async {
    await seedPhoneA();
    final data = await BackupRepo(phoneA).export(appVersion: '1.8.1', now: 99);
    // Only series with reading state are in the file.
    expect(
      data.series.map((s) => s.title).toSet(),
      {title, 'History Only'},
    );
    final json = data.encode();
    expect(json.contains('x.jpg'), isTrue, reason: 'cover URL is text');
    expect(json.contains('cover_hash'), isFalse, reason: 'no blob refs');

    final restored = BackupData.decode(json);
    final result = await BackupRepo(phoneB).import(restored, now: 5000);

    expect(result.seriesCreated, 2);
    expect(result.seriesMerged, 0);
    expect(result.chapters, 3);
    expect(result.links, 1);
    expect(result.categories, 1);
    expect(result.settings, greaterThanOrEqualTo(1));

    final seriesDao = SeriesDao(phoneB);
    final row = (await seriesDao.findByTitleNorm(norm))!;
    expect(row.type, 'manhwa');
    expect(row.status, 'ongoing');
    expect(row.description, 'intro text');

    // Link came back STALE (fetched_at = 0) so the next open refreshes it.
    final link = (await seriesDao.sourcesOf(row.id!)).single;
    expect(link.sourceId, 'slow-manga');
    expect(link.coverUrl, 'https://cdn.example/x.jpg');
    expect(link.lastChapterNumber, 920);
    expect(link.fetchedAt, 0);

    expect(
      (await TagsDao(phoneB).tagsOf(row.id!)).toSet(),
      {'Action', 'Sci-Fi'},
    );
    final library = LibraryDao(phoneB);
    expect(
      (await library.categoriesOf(row.id!)).map((c) => c.name),
      ['เรื่องโปรด'],
    );
    final entry = (await library.entry(row.id!))!;
    expect(entry.favorite, 2);
    expect(entry.addedAt, 1234);

    final chapters = ChaptersDao(phoneB);
    final list = await chapters.listForSeries(row.id!);
    expect(list.map((c) => c.number), [2, 1], reason: 'newest first');
    expect(list.every((c) => c.fetchedAt == 0), isTrue);
    final progress = await chapters.progressForSeries(row.id!);
    final c1 = (await chapters.find(row.id!, 'slow-manga', 1))!.id!;
    final c2 = (await chapters.find(row.id!, 'slow-manga', 2))!.id!;
    expect(progress[c1]!.completed, isTrue);
    expect(progress[c1]!.readAt, 777);
    expect(progress[c2]!.pageIndex, 5);
    expect(progress[c2]!.completed, isFalse);
    expect(entry.lastReadChapterId, c2, reason: 'continue-reading pointer');

    final history = await HistoryDao(phoneB).recent();
    expect(history.map((h) => h.chapterId), [c1]);
    expect(history.single.readAt, 777);

    // History-only series: no library row, but its "started" chapter.
    final other = (await seriesDao.findByTitleNorm('history only'))!;
    expect(await library.contains(other.id!), isFalse);
    expect(
      (await chapters.progressForSeries(other.id!)).values.single.completed,
      isFalse,
    );

    expect((await SettingsDao(phoneB).get('theme')), 'nord');
    expect(await seriesDao.findByTitleNorm('lonely series'), isNull);
  });

  test('import is a merge: idempotent, and local progress always wins',
      () async {
    await seedPhoneA();
    final data = await BackupRepo(phoneA).export(appVersion: '1.8.1', now: 99);
    final repo = BackupRepo(phoneB);
    await repo.import(BackupData.decode(data.encode()), now: 5000);

    // The user on phone B read further in the meantime.
    final seriesDao = SeriesDao(phoneB);
    final row = (await seriesDao.findByTitleNorm(norm))!;
    final chapters = ChaptersDao(phoneB);
    final c2 = (await chapters.find(row.id!, 'slow-manga', 2))!;
    await chapters.saveProgress(c2.id!, pageIndex: 9, completed: false);

    final again = await repo.import(BackupData.decode(data.encode()), now: 6000);
    expect(again.seriesCreated, 0);
    expect(again.seriesMerged, 2);
    expect(again.chapters, 0, reason: 'no duplicate chapter rows');
    expect(again.links, 0, reason: 'no duplicate links');
    expect(
      (await chapters.find(row.id!, 'slow-manga', 2))!.id,
      c2.id,
      reason: 'chapter identity is (series, source, number)',
    );
    expect(
      (await chapters.progressForSeries(row.id!))[c2.id!]!.pageIndex,
      9,
      reason: 'the backup must not roll the user back to page 5',
    );
    expect(
      (await HistoryDao(phoneB).recent()).length,
      1,
      reason: 'history is not duplicated either',
    );
  });

  test('import skips links and chapters of sources this build lacks',
      () async {
    const data = BackupData(
      appVersion: '1.8.1',
      exportedAt: 1,
      settings: {},
      categories: [],
      series: [
        BackupSeries(
          title: 'From Another Build',
          links: [
            BackupLink(sourceId: 'gone-source', url: 'https://gone/x/'),
            BackupLink(sourceId: 'nekopost', url: 'nekopost:project:1'),
          ],
          chapters: [
            BackupChapter(
              sourceId: 'gone-source',
              number: 1,
              url: 'https://gone/x/1/',
              completed: true,
              readAt: 5,
              hadProgress: true,
            ),
          ],
        ),
      ],
    );
    final result = await BackupRepo(phoneB).import(data);
    expect(result.seriesCreated, 1);
    final row = (await SeriesDao(phoneB).findByTitleNorm(
      normalizeTitle('From Another Build'),
    ))!;
    final links = await SeriesDao(phoneB).sourcesOf(row.id!);
    expect(links.map((l) => l.sourceId), ['nekopost']);
    expect(await ChaptersDao(phoneB).listForSeries(row.id!), isEmpty);
  });
}

extension on SeriesSource {
  SeriesSource copyWithSeriesId(int id) => SeriesSource(
    seriesId: id,
    sourceId: sourceId,
    sourceUrl: sourceUrl,
    sourceTitle: sourceTitle,
    altTitles: altTitles,
    coverUrl: coverUrl,
    lastChapterNumber: lastChapterNumber,
    lastUpdatedAt: lastUpdatedAt,
    fetchedAt: fetchedAt,
  );
}
