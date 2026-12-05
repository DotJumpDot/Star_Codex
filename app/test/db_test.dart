import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:star_codex/data/db.dart';

import 'helpers.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Database db;

  setUp(() async {
    db = await openTestDb();
  });

  test('opens and creates every v1 table', () async {
    final tables = await db.query(
      'sqlite_master',
      columns: ['name'],
      where: "type = 'table' AND name NOT LIKE 'sqlite_%' AND name NOT LIKE 'android_%'",
    );
    final names = tables.map((t) => t['name'] as String).toSet();
    const expected = {
      'sources',
      'series',
      'series_sources',
      'tags',
      'series_tags',
      'chapters',
      'chapter_pages',
      'chapter_text',
      'blobs',
      'blob_urls',
      'page_bands',
      'read_progress',
      'reading_history',
      'library',
      'categories',
      'category_members',
      'downloads',
      'settings',
      'search_history',
      'feed_anchors',
    };
    expect(
      names.difference(expected),
      isEmpty,
      reason: 'unexpected extra tables',
    );
    expect(expected.difference(names), isEmpty, reason: 'missing tables');
  });

  test('seeds all twenty-seven sources', () async {
    final rows = await db.query('sources', orderBy: 'sort');
    expect(rows.length, 27);
    final byId = {for (final r in rows) r['id'] as String: r};
    expect(byId['slow-manga']!['base_url'], 'https://www.slow-manga.net');
    expect(byId['go-manga']!['adapter'], 'madara');
    expect(byId['up-manga']!['adapter'], 'madara');
    expect(byId['dark-manga']!['adapter'], 'madara');
    expect(byId['nekopost']!['adapter'], 'nekopost');
    expect(byId['nekopost']!['base_url'], 'https://www.nekopost.net');
    expect(byId['fin-manga']!['adapter'], 'madara');
    expect(byId['bully-manga']!['adapter'], 'bully');
    expect(byId['ntr-manga']!['adapter'], 'madara');
    expect(byId['doujin-lc']!['adapter'], 'madara');
    expect(byId['hentaithai']!['adapter'], 'hentaithai');
    expect(byId['miku-doujin']!['adapter'], 'miku');
    // db v11 (2026-10-28): nano-manga joins the main feed; mangary +
    // whytoon are MIX-scope Toonary sites.
    expect(byId['nano-manga']!['adapter'], 'madara');
    expect(byId['mangary']!['adapter'], 'toonary');
    expect(byId['whytoon']!['adapter'], 'toonary');
    // db v13 (2026-11-03): five new sources across the three universes.
    expect(byId['manghaha']!['adapter'], 'manghaha');
    expect(byId['niceoppai']!['adapter'], 'niceoppai');
    expect(byId['oremanga']!['adapter'], 'oremanga');
    expect(byId['madoo-manga']!['adapter'], 'madara');
    expect(byId['1668manga']!['adapter'], 'madara');
    // db v14 (2026-11-04): inu-manga joins Search Mix (madara ts).
    expect(byId['inu-manga']!['adapter'], 'madara');
    expect(byId['inu-manga']!['base_url'], 'https://www.inu-manga.net');
    expect(byId['inu-manga']!['enabled'], 1);
    // db v15 (2026-12-03): webtoons.com/th — own tab.
    expect(byId['webtoon']!['adapter'], 'webtoon');
    expect(byId['webtoon']!['base_url'], 'https://www.webtoons.com');
    expect(byId['webtoon']!['enabled'], 1);
    // db v16 (2026-12-03): the Bookstore tab — six coin shops, pengi +
    // duckki share the nuxtshop adapter.
    expect(byId['kairew']!['adapter'], 'kairew');
    expect(byId['readtoon']!['adapter'], 'readtoon');
    expect(byId['pengi']!['adapter'], 'nuxtshop');
    expect(byId['duckki']!['adapter'], 'nuxtshop');
    expect(byId['readrealm']!['adapter'], 'readrealm');
    expect(byId['chaply']!['adapter'], 'chaply');
    expect(byId['chaply']!['enabled'], 1);
    // The v15/v16 migrations seed by LIST INDEX (rows ≥ 20 / ≥ 21), so
    // the tail of the seed list must keep its order.
    expect(
      [for (final r in rows.skip(20)) r['id'] as String],
      ['webtoon', 'kairew', 'readtoon', 'pengi', 'duckki', 'readrealm',
        'chaply'],
    );
    expect(byId['manghaha']!['enabled'], 1);
    expect(byId['niceoppai']!['enabled'], 1);
    // db v9 (2026-10-23): every source seeds ON — the WAF ladder made
    // the last two Cloudflare-blocked ones reachable.
    expect(
      byId['doujin-lc']!['enabled'],
      1,
      reason: 'v9 re-enabled the WAF-unlocked sources',
    );
    expect(
      byId['miku-doujin']!['enabled'],
      1,
      reason: 'v9 re-enabled the WAF-unlocked sources',
    );
    expect(byId['ntr-manga']!['enabled'], 1);
    expect(byId['hentaithai']!['enabled'], 1);
  });

  test(
    'v11→v12: nano-manga links go stale so chapter dates re-fetch',
    () async {
      await openTestDb(); // init sqflite ffi for direct file opens
      final dbPath = p.join(
        Directory.systemTemp.createTempSync('sc_mig12').path,
        'mig.db',
      );
      final v11 = await openDb(
        path: dbPath,
        factory: databaseFactoryFfi,
        singleInstance: false,
      );
      final now = DateTime.now().millisecondsSinceEpoch;
      await v11.execute(
        "INSERT INTO series(title, title_norm, created_at, updated_at) "
        "VALUES('T','t',$now,$now)",
      );
      await v11.execute(
        "INSERT INTO series_sources(series_id, source_id, source_url, "
        "fetched_at) VALUES(1,'nano-manga','https://nano-manga.com/m/x/',$now)",
      );
      await v11.execute(
        "INSERT INTO series_sources(series_id, source_id, source_url, "
        "fetched_at) VALUES(1,'slow-manga','https://s.net/manga/y/',$now)",
      );
      await v11.setVersion(11);
      await v11.close();

      final db = await openDb(
        path: dbPath,
        factory: databaseFactoryFfi,
        singleInstance: false,
      );
      final bySrc = {
        for (final r in await db.query('series_sources'))
          r['source_id'] as String: r['fetched_at'] as int,
      };
      expect(bySrc['nano-manga'],
        0,
        reason:
            'pre-v12 nano rows predate the date parsers — next detail '
            'open must re-fetch the chapter list',
      );
      expect(bySrc['slow-manga'], now, reason: 'other sources stay fresh');
    },
  );

  test(
    'v12→v13: the five v13 sources appear on old installs (and chain '
    'from v11 seeds them too)',
    () async {
      await openTestDb(); // init sqflite ffi for direct file opens
      for (final fromVersion in [11, 12]) {
        final dbPath = p.join(
          Directory.systemTemp.createTempSync('sc_mig13').path,
          'mig.db',
        );
        final old = await openDb(
          path: dbPath,
          factory: databaseFactoryFfi,
          singleInstance: false,
        );
        await old.setVersion(fromVersion);
        await old.close();

        final db = await openDb(
          path: dbPath,
          factory: databaseFactoryFfi,
          singleInstance: false,
        );
        final ids = {
          for (final r in await db.query('sources')) r['id'] as String,
        };
        expect(ids, containsAll(['manghaha', 'niceoppai', 'oremanga',
            'madoo-manga', '1668manga']),
            reason: 'v$fromVersion install must gain the v13 sources');
        // v13 rows seed ENABLED like everything since v9.
        final manghaha = (await db.query('sources',
            where: "id = 'manghaha'")).single;
        expect(manghaha['enabled'], 1);
        await db.close();
      }
    },
  );

  test(
    'v13→v14: inu-manga appears on old installs (and chains from v12)',
    () async {
      await openTestDb(); // init sqflite ffi for direct file opens
      for (final fromVersion in [12, 13]) {
        final dbPath = p.join(
          Directory.systemTemp.createTempSync('sc_mig14').path,
          'mig.db',
        );
        final old = await openDb(
          path: dbPath,
          factory: databaseFactoryFfi,
          singleInstance: false,
        );
        await old.setVersion(fromVersion);
        await old.close();

        final db = await openDb(
          path: dbPath,
          factory: databaseFactoryFfi,
          singleInstance: false,
        );
        final rows = await db.query('sources');
        final ids = {for (final r in rows) r['id'] as String};
        expect(ids, contains('inu-manga'),
            reason: 'v$fromVersion install must gain the v14 source');
        // Chained migrations must not drop the older seeds.
        expect(ids, contains('1668manga'),
            reason: 'v13 sources survive the v14 chain');
        expect(ids, contains('webtoon'),
            reason: 'the chain runs on to the current version');
        await db.close();
      }
    },
  );

  test('v14→v15: webtoon appears on old installs, enabled, once', () async {
    await openTestDb(); // init sqflite ffi for direct file opens
    final dbPath = p.join(
      Directory.systemTemp.createTempSync('sc_mig15').path,
      'mig.db',
    );
    final old = await openDb(
      path: dbPath,
      factory: databaseFactoryFfi,
      singleInstance: false,
    );
    await old.setVersion(14);
    await old.close();

    final db = await openDb(
      path: dbPath,
      factory: databaseFactoryFfi,
      singleInstance: false,
    );
    final rows = await db.query('sources', where: "id = 'webtoon'");
    expect(rows, hasLength(1), reason: 'idempotent: seeds use IGNORE');
    expect(rows.single['enabled'], 1);
    expect(
      {for (final r in await db.query('sources')) r['id'] as String},
      hasLength(27),
      reason: 'a v14 install ends with all 27 seeds',
    );
    await db.close();
  });

  test('v15→v16: the six Bookstore sources appear on old installs',
      () async {
    await openTestDb(); // init sqflite ffi for direct file opens
    final dbPath = p.join(
      Directory.systemTemp.createTempSync('sc_mig16').path,
      'mig.db',
    );
    final old = await openDb(
      path: dbPath,
      factory: databaseFactoryFfi,
      singleInstance: false,
    );
    await old.setVersion(15);
    await old.close();

    final db = await openDb(
      path: dbPath,
      factory: databaseFactoryFfi,
      singleInstance: false,
    );
    final rows = await db.query('sources', orderBy: 'sort');
    final ids = [for (final r in rows) r['id'] as String];
    expect(
      ids.skip(20),
      ['webtoon', 'kairew', 'readtoon', 'pengi', 'duckki', 'readrealm',
        'chaply'],
      reason: 'the bookstore seeds keep the list order (v15 row first)',
    );
    expect(rows.skip(21).every((r) => r['enabled'] == 1), isTrue);
    await db.close();
  });

  test('v16→v17: the two hot-path indexes appear on old installs', () async {
    await openTestDb(); // init sqflite ffi for direct file opens
    final dbPath = p.join(
      Directory.systemTemp.createTempSync('sc_mig17').path,
      'mig.db',
    );
    final old = await openDb(
      path: dbPath,
      factory: databaseFactoryFfi,
      singleInstance: false,
    );
    // Pretend-v16 install: a freshly created database already carries the
    // v17 indexes, so drop them — the upgrade chain must re-create them
    // (the same metadata rollback trick as the v15→v16 test).
    await old.execute('DROP INDEX IF EXISTS idx_series_sources_link');
    await old.execute('DROP INDEX IF EXISTS idx_downloads_state');
    await old.setVersion(16);
    await old.close();

    final db = await openDb(
      path: dbPath,
      factory: databaseFactoryFfi,
      singleInstance: false,
    );
    final indexes = await db.query(
      'sqlite_master',
      columns: ['name'],
      where: "type = 'index' AND name IN "
          "('idx_series_sources_link', 'idx_downloads_state')",
    );
    expect({for (final r in indexes) r['name'] as String}, {
      'idx_series_sources_link',
      'idx_downloads_state',
    });
    // Column ORDER matters: each index must lead with the equality column
    // its query filters on, or SQLite cannot use it.
    final link =
        await db.rawQuery("PRAGMA index_info('idx_series_sources_link')");
    expect([for (final r in link) r['name']], ['source_id', 'source_url']);
    final state =
        await db.rawQuery("PRAGMA index_info('idx_downloads_state')");
    expect(
        [for (final r in state) r['name']], ['state', 'priority', 'created_at']);
    await db.close();
  });

  test('a fresh install creates the two v17 indexes', () async {
    final indexes = await db.query(
      'sqlite_master',
      columns: ['name'],
      where: "type = 'index' AND name LIKE 'idx_%'",
    );
    expect(
      {for (final r in indexes) r['name'] as String},
      containsAll(['idx_series_sources_link', 'idx_downloads_state']),
    );
  });

  test('v1→v5 migration adds the new sources + quota + last_seen_at', () async {
    await openTestDb(); // init sqflite ffi for direct file opens
    final dbPath = p.join(
      Directory.systemTemp.createTempSync('sc_mig').path,
      'mig.db',
    );
    // Build a pretend-v1 install: fresh current-version DB rolled back to
    // version 1, with the v1-era rows (5 sources, 100 GB quota default)
    // and the v1-era library table (no last_seen_at — the v4 ALTER must
    // be the one adding it, and SQLite refuses a duplicate column).
    final v1 = await openDb(
      path: dbPath,
      factory: databaseFactoryFfi,
      singleInstance: false,
    );
    await v1.delete(
      'sources',
      where:
          "id IN ('fin-manga','bully-manga',"
          "'ntr-manga','doujin-lc','hentaithai','miku-doujin')",
    );
    await v1.execute(
      "UPDATE settings SET value = '107374182400' "
      "WHERE key = 'total_quota_bytes'",
    );
    await v1.execute('DROP TABLE library');
    await v1.execute('''
      CREATE TABLE library(
        series_id           INTEGER PRIMARY KEY REFERENCES series(id) ON DELETE CASCADE,
        added_at            INTEGER NOT NULL,
        last_read_at        INTEGER,
        last_read_chapter_id INTEGER REFERENCES chapters(id) ON DELETE SET NULL
      )''');
    // Dropped so the chained v7/v8 CREATEs (blob_urls, page_bands) are the
    // ones adding them — the fabricated DB is built from the CURRENT
    // schema (see the v4 note above about duplicate columns).
    await v1.execute('DROP TABLE blob_urls');
    await v1.execute('DROP TABLE page_bands');
    await v1.execute('DROP TABLE feed_anchors');
    await v1.setVersion(1);
    await v1.close();

    // Reopen at the current version → onUpgrade chains case 1 → 2 → 3.
    final db = await openDb(
      path: dbPath,
      factory: databaseFactoryFfi,
      singleInstance: false,
    );
    final rows = await db.query('sources');
    // The chain must end exactly where a FRESH install's seeds are (the
    // expected count is read from a fresh database instead of being a
    // literal that every new source would stale).
    final freshDb = await openTestDb();
    final freshCount = (await freshDb.query('sources')).length;
    await freshDb.close();
    expect(
      rows.length,
      freshCount,
      reason: 'migration must (re)insert every post-v1 source row',
    );
    expect(freshCount, greaterThan(20));
    // The v1→v9 chain inserts the adult rows (v5), v6 disables the two
    // Cloudflare-blocked ones, and v9 re-enables them (WAF ladder,
    // 2026-10-23) — end state matches fresh seeds.
    final byId = {for (final r in rows) r['id'] as String: r};
    expect(
      byId['doujin-lc']!['enabled'],
      1,
      reason: 'v9 must re-enable the sources v6 disabled',
    );
    expect(byId['miku-doujin']!['enabled'], 1);
    expect(byId['ntr-manga']!['enabled'], 1);
    final quota = await db.query(
      'settings',
      where: "key = 'total_quota_bytes'",
    );
    expect(quota.first['value'], '21474836480');
    final libCols = await db.rawQuery('PRAGMA table_info(library)');
    expect(
      libCols.where((c) => c['name'] == 'last_seen_at'),
      isNotEmpty,
      reason: 'v4 adds the last_seen_at visit stamp for the New chip',
    );
    // v7 creates the cover URL→blob index (fetchAndStoreIndexed).
    await db.insert('blob_urls', {
      'url': 'https://x/c.jpg',
      'hash': 'ab',
      'fetched_at': 1,
    });
    expect(await db.query('blob_urls'), hasLength(1));
    // v10 creates the sticky feed time anchors.
    await db.insert('feed_anchors', {
      'source_id': 'fin-manga',
      'series_url': 'https://www.fin-manga.com/x/',
      'chapter_hint': 69,
      'stamp_ms': 1000,
      'updated_at': 2000,
    });
    expect(await db.query('feed_anchors'), hasLength(1));
    await db.close();
  });

  test('seeds the default settings rows', () async {
    final rows = await db.query('settings');
    final map = {
      for (final r in rows) r['key'] as String: r['value'] as String,
    };
    expect(map['language'], 'th');
    expect(map['theme'], 'stardust');
    expect(map['cache_limit_bytes'], '5368709120'); // 5 GiB
    expect(map['total_quota_bytes'], '21474836480'); // 20 GiB
    expect(map['filter_min_chapters'], '0'); // OFF — decision L1
    expect(map['filter_hide_oneshot'], '0');
    expect(map['reader_mode_default'], 'auto');
    expect(map['reader_prefetch_ahead'], '6');
    expect(map['updates_last_run'], '0');
    expect(map['novel_font_size'], '18');
    expect(map['novel_line_height'], '1.7');
    expect(map['novel_bg_opacity'], '1.0');
  });

  test('series unique index rejects duplicate title_norm', () async {
    final now = DateTime.now().millisecondsSinceEpoch;
    await db.insert('series', {
      'title': 'Test',
      'title_norm': 'test norm',
      'created_at': now,
      'updated_at': now,
    });
    expect(
      () => db.insert('series', {
        'title': 'Test II',
        'title_norm': 'test norm',
        'created_at': now,
        'updated_at': now,
      }),
      throwsA(anything),
    );
  });

  test('foreign keys are enforced (PRAGMA on)', () async {
    final r = await db.rawQuery('PRAGMA foreign_keys');
    expect((r.first.values.first as int), 1);
  });
}
