import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite/sqflite.dart' show Database;

import 'package:star_codex/data/dao/chapters_dao.dart';
import 'package:star_codex/data/dao/series_dao.dart';

import 'helpers.dart';

/// A chapter's stored date only ever TIGHTENS (2026-12-06, user report:
/// bully cards reset to "under a min" after every app start). Sites label
/// recent chapters relatively and an adapter can only anchor "today" at
/// the fetch moment — so a refetch must never read the same chapter as
/// newer than the first sighting stored.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const t0 = 1760000000000; // fixed epoch ms — no wall clock in assertions
  const hour = 3600 * 1000;

  group('tightenStamp', () {
    test('no stored date: the incoming one (even null)', () {
      expect(tightenStamp(storedMs: null, incomingMs: t0), t0);
      expect(tightenStamp(storedMs: null, incomingMs: null), isNull);
    });

    test('a later incoming date never replaces the stored one', () {
      expect(tightenStamp(storedMs: t0, incomingMs: t0 + 3 * hour), t0);
    });

    test('an earlier incoming date tightens it', () {
      expect(tightenStamp(storedMs: t0, incomingMs: t0 - 8 * 60000),
          t0 - 8 * 60000);
      expect(tightenStamp(storedMs: t0, incomingMs: t0), t0);
    });

    test('no incoming date keeps what an earlier fetch knew', () {
      expect(tightenStamp(storedMs: t0, incomingMs: null), t0);
    });
  });

  group('ChaptersDao.upsertAll — dates only tighten', () {
    late Database db;
    late ChaptersDao chaptersDao;
    late int seriesId;

    setUp(() async {
      db = await openTestDb();
      chaptersDao = ChaptersDao(db);
      seriesId = await SeriesDao(db).upsertByTitleNorm(Series(
        title: 'Tighten Target',
        titleNorm: 'tighten target',
        createdAt: 0,
        updatedAt: 0,
      ));
    });

    Chapter chapter(double number, {int? uploadedAt, String? title}) =>
        Chapter(
          seriesId: seriesId,
          sourceId: 'bully-manga',
          number: number,
          title: title ?? 'ch $number',
          url: 'https://bully-manga.com/x-ep${number.toInt()}',
          uploadedAt: uploadedAt,
          fetchedAt: 0,
        );

    Future<Chapter?> row(double number) =>
        chaptersDao.find(seriesId, 'bully-manga', number);

    test('a first insert stores its date and reports it back', () async {
      final stamps = await chaptersDao.upsertAll([
        chapter(1, uploadedAt: t0),
        chapter(2), // no date yet
      ]);
      expect(stamps, {1: t0});
      expect((await row(1))!.uploadedAt, t0);
      expect((await row(2))!.uploadedAt, isNull);
    });

    test('"today" refetched 3 h later stays at its first sighting',
        () async {
      await chaptersDao.upsertAll([chapter(1, uploadedAt: t0)]);
      final stamps = await chaptersDao.upsertAll([
        chapter(1, uploadedAt: t0 + 3 * hour),
      ]);
      expect((await row(1))!.uploadedAt, t0,
          reason: 'the same chapter is not "just updated" again');
      expect(stamps, {1: t0});
    });

    test('an exact earlier time replaces the first-sighting estimate',
        () async {
      await chaptersDao.upsertAll([chapter(1, uploadedAt: t0)]);
      await chaptersDao.upsertAll([chapter(1, uploadedAt: t0 - 20 * 60000)]);
      expect((await row(1))!.uploadedAt, t0 - 20 * 60000);
    });

    test('a refetch without a date keeps the stored one', () async {
      await chaptersDao.upsertAll([chapter(1, uploadedAt: t0)]);
      final stamps = await chaptersDao.upsertAll([chapter(1)]);
      expect((await row(1))!.uploadedAt, t0);
      expect(stamps, {1: t0});
    });

    test('the same rule on an epsilon-matched row', () async {
      await chaptersDao.upsert(chapter(5.0000004, uploadedAt: t0));
      await chaptersDao.upsertAll([
        chapter(5, uploadedAt: t0 + hour, title: 'again'),
      ]);
      final rows = await chaptersDao.listForSeries(seriesId);
      expect(rows, hasLength(1));
      expect(rows.single.title, 'again', reason: 'other columns update');
      expect(rows.single.uploadedAt, t0);
    });

    test('a number repeated inside one call keeps the first sighting',
        () async {
      await chaptersDao.upsertAll([
        chapter(7, uploadedAt: t0, title: 'first'),
        chapter(7, uploadedAt: t0 + hour, title: 'second'),
      ]);
      final rows = await chaptersDao.listForSeries(seriesId);
      expect(rows.single.title, 'second');
      expect(rows.single.uploadedAt, t0);
    });

    test('a NEW chapter carries its own date', () async {
      await chaptersDao.upsertAll([chapter(1, uploadedAt: t0)]);
      final stamps = await chaptersDao.upsertAll([
        chapter(1, uploadedAt: t0 + 9 * hour),
        chapter(2, uploadedAt: t0 + 9 * hour),
      ]);
      expect((await row(1))!.uploadedAt, t0);
      expect((await row(2))!.uploadedAt, t0 + 9 * hour);
      expect(stamps[2], t0 + 9 * hour);
    });
  });
}
