import 'package:sqflite/sqflite.dart';

/// `library` + `categories` + `category_members` (Plan/02; screens in Plan/12).
class LibraryEntry {
  const LibraryEntry({
    required this.seriesId,
    required this.addedAt,
    this.lastReadAt,
    this.lastReadChapterId,
    this.favorite = 0,
  });

  final int seriesId;
  final int addedAt;
  final int? lastReadAt;
  final int? lastReadChapterId;

  /// Favorite ladder (db v11): 0 none, 1 favorite, 2 super favorite.
  final int favorite;

  static LibraryEntry fromRow(Map<String, Object?> r) => LibraryEntry(
        seriesId: r['series_id'] as int,
        addedAt: r['added_at'] as int,
        lastReadAt: r['last_read_at'] as int?,
        lastReadChapterId: r['last_read_chapter_id'] as int?,
        favorite: (r['favorite'] as int?) ?? 0,
      );
}

class Category {
  const Category({required this.id, required this.name, required this.sort});

  final int id;
  final String name;
  final int sort;

  static Category fromRow(Map<String, Object?> r) => Category(
        id: r['id'] as int,
        name: r['name'] as String,
        sort: r['sort'] as int,
      );
}

class LibraryDao {
  LibraryDao(this.db);

  final Database db;

  Future<void> add(int seriesId, int atMs) =>
      db.insert('library', {'series_id': seriesId, 'added_at': atMs},
          conflictAlgorithm: ConflictAlgorithm.ignore);

  Future<void> remove(int seriesId) =>
      db.delete('library', where: 'series_id = ?', whereArgs: [seriesId]);

  /// Favorite ladder (2026-10-28): 0 none (row removed), 1 favorite,
  /// 2 super favorite (pins to the top of the library).
  Future<void> setFavorite(int seriesId, int level, int atMs) async {
    if (level <= 0) {
      await remove(seriesId);
      return;
    }
    await add(seriesId, atMs);
    await db.update('library', {'favorite': level},
        where: 'series_id = ?', whereArgs: [seriesId]);
  }

  Future<bool> contains(int seriesId) async {
    final rows = await db.query('library',
        columns: ['series_id'],
        where: 'series_id = ?',
        whereArgs: [seriesId],
        limit: 1);
    return rows.isNotEmpty;
  }

  Future<List<LibraryEntry>> all() async =>
      (await db.query('library', orderBy: 'added_at DESC'))
          .map(LibraryEntry.fromRow)
          .toList(growable: false);

  Future<LibraryEntry?> entry(int seriesId) async {
    final rows = await db.query('library',
        where: 'series_id = ?', whereArgs: [seriesId], limit: 1);
    return rows.isEmpty ? null : LibraryEntry.fromRow(rows.first);
  }

  Future<void> markRead(int seriesId, int chapterId, int atMs) =>
      db.update(
        'library',
        {'last_read_at': atMs, 'last_read_chapter_id': chapterId},
        where: 'series_id = ?',
        whereArgs: [seriesId],
      );

  /// Library "New" chip (db v4): stamp the detail-page visit so the chip
  /// clears; chapters uploaded AFTER this re-arm it. No-op when the series
  /// isn't in the library.
  Future<void> stampSeen(int seriesId, int atMs) => db.update(
        'library',
        {'last_seen_at': atMs},
        where: 'series_id = ?',
        whereArgs: [seriesId],
      );

  // --- categories ---

  Future<int> addCategory(String name, {int sort = 0}) async {
    final id = await db.insert('categories', {'name': name, 'sort': sort},
        conflictAlgorithm: ConflictAlgorithm.ignore);
    if (id != 0) return id;
    final rows = await db.query('categories',
        columns: ['id'], where: 'name = ?', whereArgs: [name], limit: 1);
    return rows.first['id'] as int;
  }

  Future<void> renameCategory(int id, String name) =>
      db.update('categories', {'name': name}, where: 'id = ?', whereArgs: [id]);

  /// ล้างหมวด (category chip long-press, Plan/12 §1): removes memberships
  /// only — the category row and the series stay.
  Future<void> clearCategoryMembers(int categoryId) =>
      db.delete('category_members', where: 'category_id = ?', whereArgs: [categoryId]);

  /// All members of one user category — the category-tab filter.
  Future<Set<int>> membersOf(int categoryId) async {
    final rows = await db.query('category_members',
        columns: ['series_id'], where: 'category_id = ?', whereArgs: [categoryId]);
    return {for (final r in rows) r['series_id'] as int};
  }

  Future<List<Category>> categories() async =>
      (await db.query('categories', orderBy: 'sort, name'))
          .map(Category.fromRow)
          .toList(growable: false);

  Future<void> deleteCategory(int id) async {
    await db.delete('category_members',
        where: 'category_id = ?', whereArgs: [id]);
    await db.delete('categories', where: 'id = ?', whereArgs: [id]);
  }

  Future<void> addToCategory(int seriesId, int categoryId) =>
      db.insert('category_members',
          {'series_id': seriesId, 'category_id': categoryId},
          conflictAlgorithm: ConflictAlgorithm.ignore);

  Future<void> removeFromCategory(int seriesId, int categoryId) =>
      db.delete('category_members',
          where: 'series_id = ? AND category_id = ?',
          whereArgs: [seriesId, categoryId]);

  Future<List<Category>> categoriesOf(int seriesId) async {
    final rows = await db.rawQuery('''
      SELECT c.* FROM categories c
      JOIN category_members m ON m.category_id = c.id
      WHERE m.series_id = ?
      ORDER BY c.sort, c.name
    ''', [seriesId]);
    return rows.map(Category.fromRow).toList(growable: false);
  }
}

/// `reading_history` — History tab data; upsert on chapter completion
/// (read_at = now, times_read + 1). Grouped timeline screen is Plan/12 §5.
class HistoryDao {
  HistoryDao(this.db);

  final Database db;

  Future<void> recordCompletion(int chapterId, int seriesId, int atMs) async {
    await db.transaction((txn) async {
      // Same-session guard: the readers persist completed=1 every 500 ms
      // while the user sits at the chapter end — that refreshes read_at
      // WITHOUT inflating times_read. A completion counts as a new read
      // only when there is no history row yet, or the previous one is
      // older than a minute (a genuine re-read). The discriminator is the
      // PREVIOUS HISTORY row — not read_progress, which the reader stamps
      // milliseconds before this call (comparing against that would eat
      // the FIRST completion too).
      final rows = await txn.query('reading_history',
          columns: ['times_read', 'read_at'],
          where: 'chapter_id = ?',
          whereArgs: [chapterId],
          limit: 1);
      final times = rows.isEmpty ? 0 : rows.first['times_read'] as int;
      final lastRecordedAt =
          rows.isEmpty ? null : rows.first['read_at'] as int;
      final sameSession =
          lastRecordedAt != null && atMs - lastRecordedAt < 60 * 1000;

      await txn.insert(
          'reading_history',
          {
            'chapter_id': chapterId,
            'series_id': seriesId,
            'read_at': atMs,
            'times_read': sameSession ? times : times + 1,
          },
          conflictAlgorithm: ConflictAlgorithm.replace);
    });
  }

  Future<int> deleteForChapter(int chapterId) =>
      db.delete('reading_history', where: 'chapter_id = ?', whereArgs: [chapterId]);

  /// Grouped-history mode: wipe a whole series' timeline rows at once.
  Future<int> deleteForSeries(int seriesId) => db.delete(
      'reading_history', where: 'series_id = ?', whereArgs: [seriesId]);

  Future<int> clear() => db.delete('reading_history');

  /// Newest first, joined to chapters + series so the timeline row has
  /// everything it renders (Plan/12 §5): dual titles, cover, chapter
  /// number, and the series type (novel vs pages icon). Ghost-proof: a
  /// deleted chapter cascades its history row away.
  Future<List<HistoryRow>> recent({int limit = 500}) async {
    final rows = await db.rawQuery('''
      SELECT rh.chapter_id, rh.series_id, rh.read_at, rh.times_read,
             c.number AS number,
             s.title AS title, s.original_title AS original_title,
             s.cover_hash AS cover_hash, s.type AS type
      FROM reading_history rh
      JOIN chapters c ON c.id = rh.chapter_id
      JOIN series s   ON s.id = rh.series_id
      ORDER BY rh.read_at DESC
      LIMIT ?
    ''', [limit]);
    return rows.map(HistoryRow.fromRow).toList(growable: false);
  }
}

/// One History-tab row (Plan/12 §5).
class HistoryRow {
  const HistoryRow({
    required this.chapterId,
    required this.seriesId,
    required this.readAt,
    required this.timesRead,
    required this.number,
    required this.title,
    this.originalTitle,
    this.coverHash,
    this.type,
  });

  final int chapterId;
  final int seriesId;
  final int readAt;
  final int timesRead;
  final double number;
  final String title;
  final String? originalTitle;
  final String? coverHash;
  final String? type;

  static HistoryRow fromRow(Map<String, Object?> r) => HistoryRow(
        chapterId: r['chapter_id'] as int,
        seriesId: r['series_id'] as int,
        readAt: r['read_at'] as int,
        timesRead: r['times_read'] as int,
        number: (r['number'] as num).toDouble(),
        title: r['title'] as String,
        originalTitle: r['original_title'] as String?,
        coverHash: r['cover_hash'] as String?,
        type: r['type'] as String?,
      );
}

/// `downloads` — pinned downloads / queue rows (Plan/02; manager in Plan/13).
class DownloadsDao {
  DownloadsDao(this.db);

  final Database db;

  Future<void> enqueue(int chapterId,
          {int priority = 0, required int createdAt}) =>
      db.insert(
          'downloads',
          {
            'chapter_id': chapterId,
            'state': 'queued',
            'priority': priority,
            'created_at': createdAt,
          },
          conflictAlgorithm: ConflictAlgorithm.ignore);

  Future<void> updateState(int chapterId, String state, {String? error}) =>
      db.update('downloads', {'state': state, 'error': error},
          where: 'chapter_id = ?', whereArgs: [chapterId]);

  Future<bool> isDownloaded(int chapterId) async {
    final rows = await db.query('downloads',
        columns: ['state'],
        where: 'chapter_id = ? AND state = ?',
        whereArgs: [chapterId, 'done'],
        limit: 1);
    return rows.isNotEmpty;
  }

  /// Whether a downloads row (any state) exists — the worker checks this
  /// between pages so a row deleted mid-run stops downloading (2026-12-24).
  Future<bool> hasRow(int chapterId) async {
    final rows = await db.query('downloads',
        columns: ['chapter_id'],
        where: 'chapter_id = ?',
        whereArgs: [chapterId],
        limit: 1);
    return rows.isNotEmpty;
  }

  /// Chapter ids in `done` state for one series (detail-screen ⬇ marks).
  Future<Set<int>> downloadedForSeries(int seriesId) async {
    final rows = await db.rawQuery('''
      SELECT d.chapter_id FROM downloads d
      JOIN chapters c ON c.id = d.chapter_id
      WHERE c.series_id = ? AND d.state = ?
    ''', [seriesId, 'done']);
    return {for (final r in rows) r['chapter_id'] as int};
  }

  Future<List<Map<String, Object?>>> byState(String state) => db.query(
      'downloads',
      where: 'state = ?',
      whereArgs: [state],
      orderBy: 'priority DESC, created_at ASC');

  /// Every live queue row with the chapter + series fields the Offline tab
  /// renders, in ONE statement (2026-12-06). Replaces the old per-row loop
  /// — four `byState` scans, then `chaptersDao.byId`, `seriesDao.byId` and
  /// `chaptersDao.pages` (every page row of the chapter) per queue row,
  /// i.e. 300+ queries per downloaded page at 100 queued chapters.
  ///
  /// Semantics kept identical to that loop: a downloads row whose chapter
  /// is gone is dropped (the INNER JOIN), a missing series reads as NULL
  /// (the repo maps it to '?'/no cover/not a novel), and the order is the
  /// old four-scan order — state rank, then each state's
  /// `priority DESC, created_at ASC`.
  Future<List<Map<String, Object?>>> queueRowsWithDetails() => db.rawQuery('''
    SELECT d.chapter_id, d.state, d.error,
           c.series_id, c.number, c.source_id,
           s.title AS series_title, s.cover_hash, s.type AS series_type,
           (SELECT COUNT(*) FROM chapter_pages p
             WHERE p.chapter_id = c.id) AS pages_total,
           (SELECT COUNT(*) FROM chapter_pages p
             WHERE p.chapter_id = c.id AND p.content_hash IS NOT NULL)
             AS pages_done
    FROM downloads d
    JOIN chapters c ON c.id = d.chapter_id
    LEFT JOIN series s ON s.id = c.series_id
    WHERE d.state IN ('running', 'queued', 'paused', 'error')
    ORDER BY CASE d.state
               WHEN 'running' THEN 0
               WHEN 'queued' THEN 1
               WHEN 'paused' THEN 2
               ELSE 3
             END,
             d.priority DESC, d.created_at ASC
  ''');

  Future<int> delete(int chapterId) =>
      db.delete('downloads', where: 'chapter_id = ?', whereArgs: [chapterId]);
}
