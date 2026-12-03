import 'package:sqflite/sqflite.dart';

import '../../core/utils/title_norm.dart';
import '../dao/settings_dao.dart';
import 'backup_models.dart';

/// What an import did (for the result message).
class BackupImportResult {
  const BackupImportResult({
    required this.seriesCreated,
    required this.seriesMerged,
    required this.chapters,
    required this.links,
    required this.categories,
    required this.settings,
  });

  final int seriesCreated;
  final int seriesMerged;
  final int chapters;
  final int links;
  final int categories;
  final int settings;
}

/// Reads the library into a [BackupData] and merges a [BackupData] back
/// into the database (user request 2026-12-03). DB only — the JSON codec
/// is `backup_models.dart`, the file picker `backup_files.dart`.
///
/// Export covers every series that is in the library OR has any reading
/// state (progress / history). Nothing image-related is read.
///
/// Import MERGES and never deletes:
/// - series matched by `title_norm` (the app's cross-site identity), else
///   created;
/// - source links upserted with `fetched_at = 0`, so the next detail open
///   refreshes them from the site;
/// - chapter rows inserted only when missing — chapter identity is
///   (series, source, number), so a later chapter-list refresh updates the
///   restored row and its read state survives;
/// - read progress / history inserted with `IGNORE` — progress already on
///   this device always wins;
/// - library rows unioned, favorite = max; category rows unioned;
/// - every setting key written.
/// Runs in ONE transaction: a half-imported library cannot happen.
class BackupRepo {
  BackupRepo(this.db);

  final Database db;

  Future<BackupData> export({
    required String appVersion,
    int? now,
  }) async {
    final ids = <int>{};
    ids.addAll(
      (await db.query('library', columns: ['series_id']))
          .map((r) => r['series_id'] as int),
    );
    for (final table in const ['reading_history', 'read_progress']) {
      ids.addAll(
        (await db.rawQuery(
          'SELECT DISTINCT c.series_id AS sid FROM $table t '
          'JOIN chapters c ON c.id = t.chapter_id',
        )).map((r) => r['sid'] as int),
      );
    }

    final series = <BackupSeries>[];
    final sorted = ids.toList()..sort();
    for (final id in sorted) {
      final rows = await db.query('series', where: 'id = ?', whereArgs: [id], limit: 1);
      if (rows.isEmpty) continue;
      final row = rows.first;
      final links = [
        for (final r in await db.query(
          'series_sources',
          where: 'series_id = ?',
          whereArgs: [id],
        ))
          BackupLink(
            sourceId: r['source_id'] as String,
            url: r['source_url'] as String,
            sourceTitle: r['source_title'] as String?,
            coverUrl: r['cover_url'] as String?,
            lastChapterNumber: (r['last_chapter_number'] as num?)?.toDouble(),
            lastUpdatedAt: r['last_updated_at'] as int?,
          ),
      ];
      final tags = [
        for (final r in await db.rawQuery(
          'SELECT t.name FROM tags t '
          'JOIN series_tags st ON st.tag_id = t.id WHERE st.series_id = ?',
          [id],
        ))
          r['name'] as String,
      ];
      final categories = [
        for (final r in await db.rawQuery(
          'SELECT c.name FROM categories c '
          'JOIN category_members m ON m.category_id = c.id '
          'WHERE m.series_id = ?',
          [id],
        ))
          r['name'] as String,
      ];
      final chapters = [
        for (final r in await db.rawQuery(
          '''
          SELECT c.source_id, c.number, c.title, c.url, c.uploaded_at,
                 rp.page_index, rp.completed, rp.read_at,
                 rh.read_at AS history_at, rh.times_read
          FROM chapters c
          LEFT JOIN read_progress rp ON rp.chapter_id = c.id
          LEFT JOIN reading_history rh ON rh.chapter_id = c.id
          WHERE c.series_id = ?
            AND (rp.chapter_id IS NOT NULL OR rh.chapter_id IS NOT NULL)
          ORDER BY c.number
          ''',
          [id],
        ))
          BackupChapter(
            sourceId: r['source_id'] as String,
            number: (r['number'] as num).toDouble(),
            title: r['title'] as String?,
            url: r['url'] as String,
            uploadedAt: r['uploaded_at'] as int?,
            pageIndex: (r['page_index'] as int?) ?? 0,
            completed: r['completed'] == 1,
            readAt: r['read_at'] as int?,
            timesRead: r['times_read'] as int?,
            hadProgress: r['page_index'] != null,
          ),
      ];

      var inLibrary = false;
      var favorite = 0;
      int? addedAt;
      var lastSeenAt = 0;
      (String, double)? lastRead;
      final lib = await db.query(
        'library',
        where: 'series_id = ?',
        whereArgs: [id],
        limit: 1,
      );
      if (lib.isNotEmpty) {
        final l = lib.first;
        inLibrary = true;
        favorite = (l['favorite'] as int?) ?? 0;
        addedAt = l['added_at'] as int?;
        lastSeenAt = (l['last_seen_at'] as int?) ?? 0;
        final lastId = l['last_read_chapter_id'] as int?;
        if (lastId != null) {
          final c = await db.query(
            'chapters',
            columns: ['source_id', 'number'],
            where: 'id = ?',
            whereArgs: [lastId],
            limit: 1,
          );
          if (c.isNotEmpty) {
            lastRead = (
              c.first['source_id'] as String,
              (c.first['number'] as num).toDouble(),
            );
          }
        }
      }

      series.add(
        BackupSeries(
          title: row['title'] as String,
          originalTitle: row['original_title'] as String?,
          type: row['type'] as String?,
          status: row['status'] as String?,
          description: row['description'] as String?,
          tags: tags,
          inLibrary: inLibrary,
          favorite: favorite,
          addedAt: addedAt,
          lastSeenAt: lastSeenAt,
          categories: categories,
          links: links,
          chapters: chapters,
          lastRead: lastRead,
        ),
      );
    }

    return BackupData(
      appVersion: appVersion,
      exportedAt: now ?? DateTime.now().millisecondsSinceEpoch,
      settings: await SettingsDao(db).getAll(),
      categories: [
        for (final r in await db.query('categories', orderBy: 'sort, name'))
          r['name'] as String,
      ],
      series: series,
    );
  }

  Future<BackupImportResult> import(BackupData data, {int? now}) async {
    final nowMs = now ?? DateTime.now().millisecondsSinceEpoch;
    return db.transaction((txn) async {
      final knownSources = {
        for (final r in await txn.query('sources', columns: ['id']))
          r['id'] as String,
      };
      var created = 0, merged = 0, chapters = 0, links = 0, categories = 0;

      for (final e in data.settings.entries) {
        await txn.insert(
          'settings',
          {'key': e.key, 'value': e.value},
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
      }

      final categoryIds = {
        for (final r in await txn.query('categories'))
          r['name'] as String: r['id'] as int,
      };
      for (final name in data.categories) {
        if (categoryIds.containsKey(name)) continue;
        categoryIds[name] = await txn.insert('categories', {'name': name});
        categories++;
      }

      for (final s in data.series) {
        final norm = normalizeTitle(s.title);
        final existing = await txn.query(
          'series',
          columns: ['id', 'description'],
          where: 'title_norm = ?',
          whereArgs: [norm],
          limit: 1,
        );
        int id;
        if (existing.isEmpty) {
          id = await txn.insert('series', {
            'title': s.title,
            'original_title': s.originalTitle,
            'title_norm': norm,
            'type': s.type,
            'status': s.status,
            'description': s.description,
            'created_at': nowMs,
            'updated_at': nowMs,
          });
          created++;
        } else {
          id = existing.first['id'] as int;
          merged++;
          // Fill a description this device never had; never overwrite one.
          if (existing.first['description'] == null &&
              (s.description ?? '').isNotEmpty) {
            await txn.update(
              'series',
              {'description': s.description},
              where: 'id = ?',
              whereArgs: [id],
            );
          }
        }

        for (final l in s.links) {
          if (!knownSources.contains(l.sourceId)) continue;
          final n = await txn.insert(
            'series_sources',
            {
              'series_id': id,
              'source_id': l.sourceId,
              'source_url': l.url,
              'source_title': l.sourceTitle,
              'cover_url': l.coverUrl,
              'last_chapter_number': l.lastChapterNumber,
              'last_updated_at': l.lastUpdatedAt,
              // 0 = stale → the next detail open refreshes the link.
              'fetched_at': 0,
            },
            conflictAlgorithm: ConflictAlgorithm.ignore,
          );
          // Android answers -1 for an ignored insert, the test shim 0.
          if (n > 0) links++;
        }

        for (final name in s.tags) {
          var tagId = await txn.insert(
            'tags',
            {'name': name},
            conflictAlgorithm: ConflictAlgorithm.ignore,
          );
          if (tagId <= 0) {
            final rows = await txn.query(
              'tags',
              columns: ['id'],
              where: 'name = ?',
              whereArgs: [name],
              limit: 1,
            );
            if (rows.isEmpty) continue;
            tagId = rows.first['id'] as int;
          }
          await txn.insert(
            'series_tags',
            {'series_id': id, 'tag_id': tagId},
            conflictAlgorithm: ConflictAlgorithm.ignore,
          );
        }

        if (s.inLibrary) {
          await txn.insert(
            'library',
            {
              'series_id': id,
              'added_at': s.addedAt ?? nowMs,
              'last_seen_at': s.lastSeenAt,
              'favorite': s.favorite,
            },
            conflictAlgorithm: ConflictAlgorithm.ignore,
          );
          if (s.favorite > 0) {
            await txn.rawUpdate(
              'UPDATE library SET favorite = MAX(favorite, ?) WHERE series_id = ?',
              [s.favorite, id],
            );
          }
        }

        for (final name in s.categories) {
          final cid = categoryIds[name];
          if (cid == null) continue;
          await txn.insert(
            'category_members',
            {'series_id': id, 'category_id': cid},
            conflictAlgorithm: ConflictAlgorithm.ignore,
          );
        }

        int? lastReadId;
        for (final c in s.chapters) {
          if (!knownSources.contains(c.sourceId)) continue;
          final found = await txn.query(
            'chapters',
            columns: ['id'],
            where: 'series_id = ? AND source_id = ? AND ABS(number - ?) < 1e-6',
            whereArgs: [id, c.sourceId, c.number],
            limit: 1,
          );
          int chapterId;
          if (found.isEmpty) {
            chapterId = await txn.insert('chapters', {
              'series_id': id,
              'source_id': c.sourceId,
              'number': c.number,
              'title': c.title,
              'url': c.url,
              'uploaded_at': c.uploadedAt,
              // 0 = stale → the next detail open refreshes the chapter list.
              'fetched_at': 0,
            });
            chapters++;
          } else {
            chapterId = found.first['id'] as int;
          }
          // Progress already here always wins (IGNORE on conflict).
          if (c.hadProgress) {
            await txn.insert(
              'read_progress',
              {
                'chapter_id': chapterId,
                'page_index': c.pageIndex,
                'completed': c.completed ? 1 : 0,
                'read_at': c.readAt,
              },
              conflictAlgorithm: ConflictAlgorithm.ignore,
            );
          }
          if (c.timesRead != null || (c.completed && c.readAt != null)) {
            await txn.insert(
              'reading_history',
              {
                'chapter_id': chapterId,
                'series_id': id,
                'read_at': c.readAt ?? nowMs,
                'times_read': c.timesRead ?? 1,
              },
              conflictAlgorithm: ConflictAlgorithm.ignore,
            );
          }
          final lr = s.lastRead;
          if (lr != null &&
              lr.$1 == c.sourceId &&
              (lr.$2 - c.number).abs() < 1e-6) {
            lastReadId = chapterId;
          }
        }
        if (lastReadId != null) {
          await txn.rawUpdate(
            'UPDATE library SET last_read_chapter_id = ? '
            'WHERE series_id = ? AND last_read_chapter_id IS NULL',
            [lastReadId, id],
          );
        }
      }

      return BackupImportResult(
        seriesCreated: created,
        seriesMerged: merged,
        chapters: chapters,
        links: links,
        categories: categories,
        settings: data.settings.length,
      );
    });
  }
}
