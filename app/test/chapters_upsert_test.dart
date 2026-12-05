import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite/sqflite.dart' show Database;

import 'package:star_codex/data/dao/chapters_dao.dart';
import 'package:star_codex/data/dao/series_dao.dart';

import 'helpers.dart';

/// `ChaptersDao.upsertAll` identity rules (perf batch 2026-12-06: the
/// one-read identity map must behave exactly like the per-chapter epsilon
/// lookup it replaced) and the single-statement page write.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Database db;
  late ChaptersDao chaptersDao;
  late int seriesId;

  setUp(() async {
    db = await openTestDb();
    chaptersDao = ChaptersDao(db);
    // chapters.series_id has an FK to series — seed one row.
    seriesId = await SeriesDao(db).upsertByTitleNorm(Series(
      title: 'Upsert Target',
      titleNorm: 'upsert target',
      createdAt: 0,
      updatedAt: 0,
    ));
  });

  Chapter chapter(double number, {String? title, String? url}) => Chapter(
        seriesId: seriesId,
        sourceId: 'slow-manga',
        number: number,
        title: title ?? 'ch $number',
        url: url ?? 'https://www.slow-manga.net/x/$number',
        fetchedAt: 0,
      );

  test('re-upserting an existing series keeps ids and row count', () async {
    await chaptersDao.upsertAll([
      for (var n = 1; n <= 40; n++) chapter(n.toDouble()),
    ]);
    final before = await chaptersDao.listForSeries(seriesId);
    expect(before, hasLength(40));
    final idsByNumber = {
      for (final c in before) c.number: c.id,
    };

    // Same numbers, new titles — every row must UPDATE in place.
    await chaptersDao.upsertAll([
      for (var n = 1; n <= 40; n++)
        chapter(n.toDouble(), title: 'edited $n'),
    ]);

    final after = await chaptersDao.listForSeries(seriesId);
    expect(after, hasLength(40), reason: 'no duplicate chapter rows');
    expect(
      {for (final c in after) c.number: c.id},
      idsByNumber,
      reason: 'rows update in place — ids stay stable',
    );
    expect(
      after.map((c) => c.title),
      everyElement(startsWith('edited ')),
      reason: 'the update path actually ran',
    );
  });

  test('a stored number inside the epsilon still updates the same row',
      () async {
    // A previous detail fetch stored 1.0000004; the site now numbers the
    // chapter 1. The exact seek misses, the epsilon fallback must match —
    // NOT insert a second row next to it.
    final id = await chaptersDao.upsert(chapter(1.0000004, title: 'old'));

    await chaptersDao.upsertAll([chapter(1.0, title: 'corrected')]);

    final rows = await chaptersDao.listForSeries(seriesId);
    expect(rows, hasLength(1), reason: 'no duplicate within the epsilon');
    expect(rows.single.id, id, reason: 'the same row was updated');
    expect(rows.single.number, 1.0, reason: 'number rewritten to the new one');
    expect(rows.single.title, 'corrected');
  });

  test('a number repeated inside one call updates the row it just made',
      () async {
    // The identity map is read once; a row inserted by an earlier chapter
    // of the SAME call must be found by a later one — never duplicated.
    await chaptersDao.upsertAll([
      chapter(7, title: 'first'),
      chapter(7, title: 'second'),
    ]);
    final rows = await chaptersDao.listForSeries(seriesId);
    expect(rows, hasLength(1));
    expect(rows.single.title, 'second');
  });

  test('the same number on two sources stays two chapters', () async {
    await chaptersDao.upsertAll([
      Chapter(
          seriesId: seriesId,
          sourceId: 'slow-manga',
          number: 1,
          title: 'a',
          url: 'https://www.slow-manga.net/x/1',
          fetchedAt: 0),
      Chapter(
          seriesId: seriesId,
          sourceId: 'go-manga',
          number: 1,
          title: 'b',
          url: 'https://www.go-manga.com/x/1',
          fetchedAt: 0),
    ]);
    final rows = await chaptersDao.listForSeries(seriesId);
    expect(rows.map((c) => c.sourceId).toSet(), {'slow-manga', 'go-manga'});
    expect(rows, hasLength(2));
  });

  test('setPageStored writes hash, bytes and dims in one update', () async {
    final id = await chaptersDao.upsert(chapter(2));
    await chaptersDao.replacePages(id, [
      ChapterPage(chapterId: id, idx: 0, url: 'https://img/0.jpg'),
      ChapterPage(chapterId: id, idx: 1, url: 'https://img/1.jpg'),
    ]);

    await chaptersDao.setPageStored(id, 0,
        hash: 'hash-0', bytes: 1234, width: 800, height: 1200);
    final pages = await chaptersDao.pages(id);
    expect(pages[0].contentHash, 'hash-0');
    expect(pages[0].bytes, 1234);
    expect(pages[0].width, 800);
    expect(pages[0].height, 1200);

    // Unknown dims: the statement still carries hash + bytes, and leaves
    // width/height untouched (NULL here — dims are written as a pair).
    await chaptersDao.setPageStored(id, 1, hash: 'hash-1', bytes: 55);
    final after = await chaptersDao.pages(id);
    expect(after[1].contentHash, 'hash-1');
    expect(after[1].bytes, 55);
    expect(after[1].width, isNull);
    expect(after[1].height, isNull);
  });
}
