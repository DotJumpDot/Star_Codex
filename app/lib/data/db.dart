import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart';

/// Single SQLite database (Plan/02). All timestamps are milliseconds since
/// epoch (int). Migrations append only: bump [dbVersion], add a `case` in
/// [onUpgrade] — never edit v1 statements after shipping.
const dbVersion = 17;
const dbFileName = 'manga_reader.db';

class DbException implements Exception {
  const DbException(this.message);
  final String message;
  @override
  String toString() => 'DbException: $message';
}

Future<String> defaultDbPath() async {
  final dir = await getApplicationSupportDirectory();
  return p.join(dir.path, dbFileName);
}

/// [path] and [factory] are injectable for tests (in-memory / temp file via
/// sqflite_common_ffi). Tests must pass [singleInstance] false so each
/// `:memory:` open creates an independent database.
Future<Database> openDb({
  String? path,
  DatabaseFactory? factory,
  bool singleInstance = true,
}) async {
  final dbPath = path ?? await defaultDbPath();
  return (factory ?? databaseFactory).openDatabase(
    dbPath,
    options: OpenDatabaseOptions(
      version: dbVersion,
      singleInstance: singleInstance,
      onConfigure: (db) async {
        await db.execute('PRAGMA foreign_keys = ON');
      },
      onCreate: (db, version) async {
        await _createSchema(db);
        await _seed(db);
      },
      onUpgrade: (db, fromVersion, toVersion) async {
        switch (fromVersion) {
          // v2 (2026-10-18, UX overhaul): download quota default 100→20 GB
          // (only installs still on the old default move; an explicit user
          // value survives). Theme values migrate at runtime via
          // themeById(), no row rewrite needed.
          case 1:
            await db.execute(
              "UPDATE settings SET value = '21474836480' "
              "WHERE key = 'total_quota_bytes' AND value = '107374182400'",
            );
            continue next; // Dart cases don't fall through — chain to v3
          // v3 (2026-10-18, new sources): fin-manga + bully-manga rows for
          // installs seeded before they existed. INSERT OR IGNORE keeps it
          // idempotent (fresh installs already seed them).
          next:
          case 2:
            for (var i = 0; i < _seededSources.length; i++) {
              final s = _seededSources[i];
              await db.insert('sources', {
                'id': s.$1,
                'name': s.$2,
                'base_url': s.$3,
                'adapter': s.$4,
                'enabled': 1,
                'sort': i,
              }, conflictAlgorithm: ConflictAlgorithm.ignore);
            }
            continue next2; // Dart cases don't fall through — chain to v4
          // v4 (2026-10-18, library New chip): per-series last-visit stamp.
          // New = chapters with uploaded_at > max(last_read_at,
          // last_seen_at) — visiting the detail page clears the chip, a
          // later upload re-arms it. 0 = never seen (kept "new" behavior
          // comes from last_read_at, which stays NULL until first read).
          next2:
          case 3:
            await db.execute(
              'ALTER TABLE library ADD COLUMN last_seen_at INTEGER '
              'NOT NULL DEFAULT 0',
            );
            continue next3; // Dart cases don't fall through — chain to v5
          // v5 (2026-10-19, adult doujin sites): the four 18+ source rows
          // for installs seeded before they existed. INSERT OR IGNORE is
          // idempotent (fresh installs already seed them).
          next3:
          case 4:
            for (var i = 0; i < _seededSources.length; i++) {
              final s = _seededSources[i];
              if (i < 7) continue; // rows 0-6 predate v5 and already exist
              await db.insert('sources', {
                'id': s.$1,
                'name': s.$2,
                'base_url': s.$3,
                'adapter': s.$4,
                'enabled': 1,
                'sort': i,
              }, conflictAlgorithm: ConflictAlgorithm.ignore);
            }
            continue next4; // chain to v6
          // v6 (2026-10-19): doujin-lc + miku-doujin sit behind a
          // Cloudflare WAF that fingerprint-blocks Dart's TLS stack
          // ("Attention Required!" 403 for every app request while
          // browsers pass) — seed them OFF; users can still re-enable in
          // Settings. The adapters stay correct for if the sites lift it.
          // (REVERSED by v9 below, 2026-10-23: the WAF ladder unlocks
          // both and every source now seeds ON.)
          next4:
          case 5:
            await db.execute(
              "UPDATE sources SET enabled = 0 "
              "WHERE id IN ('doujin-lc', 'miku-doujin') AND enabled = 1",
            );
            continue next5; // chain to v7
          // v7 (2026-10-20, cover disk cache): URL → blob-hash index so
          // covers load from disk on warm starts. fetchAndStore always
          // re-downloads before its content-hash dedup can hit — fine for
          // reader pages (they keep their own URL tables), wrong for
          // covers, which re-fetched EVERY cover on every app start
          // (user report 2026-10-20). No FK to blobs on purpose: an
          // LRU-evicted blob makes the lookup miss and the next fetch
          // self-heals the row.
          next5:
          case 6:
            await db.execute('''
              CREATE TABLE blob_urls(
                url        TEXT PRIMARY KEY,
                hash       TEXT NOT NULL,
                width      INTEGER,
                height     INTEGER,
                fetched_at INTEGER NOT NULL
              )''');
            continue next6; // chain to v8
          // v8 (2026-10-21, oversized webtoon strips): GPU-safe band
          // slices of pages taller than the texture limit (slow-manga
          // serves 800x25049 strips that rendered as a black void —
          // "A Villain's Will to Survive" ch.67/68 report).
          next6:
          case 7:
            await db.execute('''
              CREATE TABLE page_bands(
                parent_hash TEXT NOT NULL,
                idx         INTEGER NOT NULL,
                hash        TEXT NOT NULL,
                width       INTEGER,
                height      INTEGER,
                PRIMARY KEY (parent_hash, idx)
              )''');
            continue next7; // chain to v9
          // v9 (2026-10-23, WAF ladder): the cronet/webview tiers make
          // doujin-lc + miku-doujin reachable again (on-device verified),
          // and the user wants every source open by default — undo v6's
          // seed-off and re-enable both, including on existing installs
          // that never toggled them manually. Users can still disable in
          // Settings (an explicit 0 written AFTER this migration stays).
          next7:
          case 8:
            await db.execute(
              "UPDATE sources SET enabled = 1 "
              "WHERE id IN ('doujin-lc', 'miku-doujin')",
            );
            continue next8; // chain to v10
          // v10 (2026-10-24, sticky feed time anchors): per (source,
          // series) the latest-chapter hint + update stamp the feed last
          // saw. fin/dark serve WP-cache copies whose relative labels
          // stay "2 นาที" for 10+ hours — without this table every
          // refetch re-anchored the stamp at fetch-now and the feed froze
          // on a wrong "just updated" age (user report). No FKs: feed
          // tiles need not be materialized series.
          next8:
          case 9:
            await db.execute('''
              CREATE TABLE feed_anchors(
                source_id    TEXT NOT NULL,
                series_url   TEXT NOT NULL,
                chapter_hint INTEGER,
                stamp_ms     INTEGER NOT NULL,
                updated_at   INTEGER NOT NULL,
                PRIMARY KEY (source_id, series_url)
              )''');
            continue next9; // chain to v11
          // v11 (2026-10-28): three new sources — nano-manga joins the
          // main feed (classic Madara), mangary + whytoon are MIX-scope
          // Toonary sites with their own tab (source_registry
          // mixSourceIds). Also the library "super favorite" pin (0/1/2
          // favorite ladder: 0 none, 1 favorite, 2 super) — super pins to
          // the top of the library regardless of sort.
          next9:
          case 10:
            for (var i = 0; i < _seededSources.length; i++) {
              final s = _seededSources[i];
              if (i < 11) continue; // rows 0-10 predate v11
              await db.insert('sources', {
                'id': s.$1,
                'name': s.$2,
                'base_url': s.$3,
                'adapter': s.$4,
                'enabled': 1,
                'sort': i,
              }, conflictAlgorithm: ConflictAlgorithm.ignore);
            }
            await db.execute(
              'ALTER TABLE library ADD COLUMN favorite INTEGER NOT NULL '
              'DEFAULT 0',
            );
            // Existing rows ARE favorites (library membership = the old
            // single-step favorite) — ladder: 1 favorite, 2 super.
            await db.execute('UPDATE library SET favorite = 1');
            continue next10; // chain to v12
          // v12 (2026-11-01): nano-manga chapter rows ingested before the
          // d/m/Y + release-date parsers existed carry no uploadedAt
          // (every chapter read "ไม่ระบุวันที่"). Their links go stale so
          // the next detail open re-fetches the chapter list WITH dates.
          next10:
          case 11:
            await db.execute(
              "UPDATE series_sources SET fetched_at = 0 "
              "WHERE source_id = 'nano-manga'",
            );
            continue next11; // chain to v13
          // v13 (2026-11-03): five new sources — manghaha joins the
          // Doujin (18+) page (adultSourceIds), niceoppai is MIX-scope
          // (own tab), oremanga + madoo-manga + 1668manga join the main
          // feed (madoo/1668 are Madara ts configs). All seed ENABLED —
          // every probe of all five passed plain GETs with no WAF.
          next11:
          case 12:
            for (var i = 0; i < _seededSources.length; i++) {
              final s = _seededSources[i];
              if (i < 14) continue; // rows 0-13 predate v13
              await db.insert('sources', {
                'id': s.$1,
                'name': s.$2,
                'base_url': s.$3,
                'adapter': s.$4,
                'enabled': 1,
                'sort': i,
              }, conflictAlgorithm: ConflictAlgorithm.ignore);
            }
            continue next12; // chain to v14
          // v14 (2026-11-04): inu-manga joins Search Mix (madara ts,
          // MIX scope). Seeds ENABLED — the live probe passed plain GETs.
          next12:
          case 13:
            for (var i = 0; i < _seededSources.length; i++) {
              final s = _seededSources[i];
              if (i < 19) continue; // rows 0-18 predate v14
              await db.insert('sources', {
                'id': s.$1,
                'name': s.$2,
                'base_url': s.$3,
                'adapter': s.$4,
                'enabled': 1,
                'sort': i,
              }, conflictAlgorithm: ConflictAlgorithm.ignore);
            }
            continue next13; // chain to v15
          // v15 (2026-12-03): webtoons.com/th joins with its own tab
          // (WEBTOON scope). Seeds ENABLED — plain GETs, no coin shop, no
          // WAF; the image CDN only needs a Referer.
          next13:
          case 14:
            for (var i = 0; i < _seededSources.length; i++) {
              final s = _seededSources[i];
              if (i < 20) continue; // rows 0-19 predate v15
              await db.insert('sources', {
                'id': s.$1,
                'name': s.$2,
                'base_url': s.$3,
                'adapter': s.$4,
                'enabled': 1,
                'sort': i,
              }, conflictAlgorithm: ConflictAlgorithm.ignore);
            }
            continue next14; // chain to v16
          // v16 (2026-12-03): the Bookstore tab — six coin-shop platforms
          // (BOOKSTORE scope, free chapters only). Seeds ENABLED; the
          // Cloudflare-fronted ones ride the WAF ladder like every other
          // source.
          next14:
          case 15:
            for (var i = 0; i < _seededSources.length; i++) {
              final s = _seededSources[i];
              if (i < 21) continue; // rows 0-20 predate v16
              await db.insert('sources', {
                'id': s.$1,
                'name': s.$2,
                'base_url': s.$3,
                'adapter': s.$4,
                'enabled': 1,
                'sort': i,
              }, conflictAlgorithm: ConflictAlgorithm.ignore);
            }
            continue next15; // chain to v17
          // v17 (2026-12-06, perf batch): two hot-path indexes —
          // findSeriesIdBySourceLink filters (source_id, source_url) with
          // only the (series_id, source_id) PK to lean on (a full scan per
          // card tap, per merged member and per materialize re-check), and
          // downloads.byState scans + sorts every queue row. IF NOT EXISTS
          // keeps the migration idempotent (fresh installs create them in
          // _schemaSql).
          next15:
          case 16:
            await db.execute(
              'CREATE INDEX IF NOT EXISTS idx_series_sources_link '
              'ON series_sources(source_id, source_url)',
            );
            await db.execute(
              'CREATE INDEX IF NOT EXISTS idx_downloads_state '
              'ON downloads(state, priority DESC, created_at ASC)',
            );
          // Future migrations append cases here: `case 1: ...; continue next;`
          default:
            break;
        }
      },
    ),
  );
}

const _schemaSql = [
  '''
  CREATE TABLE sources(
    id        TEXT PRIMARY KEY,
    name      TEXT NOT NULL,
    base_url  TEXT NOT NULL,
    adapter   TEXT NOT NULL,
    enabled   INTEGER NOT NULL DEFAULT 1,
    sort      INTEGER NOT NULL DEFAULT 0
  )''',
  '''
  CREATE TABLE series(
    id          INTEGER PRIMARY KEY AUTOINCREMENT,
    title       TEXT NOT NULL,
    original_title TEXT,
    title_norm  TEXT NOT NULL,
    cover_hash  TEXT,
    type        TEXT,
    origin      TEXT,
    status      TEXT,
    description TEXT,
    created_at  INTEGER NOT NULL,
    updated_at  INTEGER NOT NULL
  )''',
  'CREATE UNIQUE INDEX idx_series_norm ON series(title_norm)',
  '''
  CREATE TABLE series_sources(
    series_id           INTEGER NOT NULL REFERENCES series(id) ON DELETE CASCADE,
    source_id           TEXT    NOT NULL REFERENCES sources(id),
    source_url          TEXT    NOT NULL,
    source_title        TEXT,
    alt_titles          TEXT,
    cover_url           TEXT,
    last_chapter_number REAL,
    last_updated_at     INTEGER,
    fetched_at          INTEGER NOT NULL,
    PRIMARY KEY (series_id, source_id)
  )''',
  // v17 (2026-12-06): (source_id, source_url) is the identity lookup every
  // card tap / merged member / materialize re-check runs; the table's PK
  // (series_id, source_id) cannot serve it.
  'CREATE INDEX IF NOT EXISTS idx_series_sources_link '
      'ON series_sources(source_id, source_url)',
  '''
  CREATE TABLE tags(
    id   INTEGER PRIMARY KEY AUTOINCREMENT,
    name TEXT NOT NULL UNIQUE
  )''',
  '''
  CREATE TABLE series_tags(
    series_id INTEGER NOT NULL REFERENCES series(id) ON DELETE CASCADE,
    tag_id    INTEGER NOT NULL REFERENCES tags(id) ON DELETE CASCADE,
    PRIMARY KEY (series_id, tag_id)
  )''',
  '''
  CREATE TABLE chapters(
    id          INTEGER PRIMARY KEY AUTOINCREMENT,
    series_id   INTEGER NOT NULL REFERENCES series(id) ON DELETE CASCADE,
    source_id   TEXT    NOT NULL,
    number      REAL    NOT NULL,
    title       TEXT,
    url         TEXT    NOT NULL,
    page_count  INTEGER,
    uploaded_at INTEGER,
    fetched_at  INTEGER NOT NULL,
    UNIQUE (series_id, source_id, number)
  )''',
  'CREATE INDEX idx_chapters_series ON chapters(series_id, number DESC)',
  '''
  CREATE TABLE chapter_pages(
    chapter_id   INTEGER NOT NULL REFERENCES chapters(id) ON DELETE CASCADE,
    idx          INTEGER NOT NULL,
    url          TEXT    NOT NULL,
    content_hash TEXT,
    width        INTEGER, height INTEGER, bytes INTEGER,
    PRIMARY KEY (chapter_id, idx)
  )''',
  'CREATE INDEX idx_pages_hash ON chapter_pages(content_hash)',
  '''
  CREATE TABLE chapter_text(
    chapter_id INTEGER PRIMARY KEY REFERENCES chapters(id) ON DELETE CASCADE,
    text       TEXT NOT NULL
  )''',
  '''
  CREATE TABLE blobs(
    hash        TEXT PRIMARY KEY,
    path        TEXT NOT NULL,
    bytes       INTEGER NOT NULL,
    is_pinned   INTEGER NOT NULL DEFAULT 0,
    last_access INTEGER NOT NULL
  )''',
  '''
  CREATE TABLE blob_urls(
    url        TEXT PRIMARY KEY,
    hash       TEXT NOT NULL,
    width      INTEGER,
    height     INTEGER,
    fetched_at INTEGER NOT NULL
  )''',
  '''
  CREATE TABLE page_bands(
    parent_hash TEXT NOT NULL,
    idx         INTEGER NOT NULL,
    hash        TEXT NOT NULL,
    width       INTEGER,
    height      INTEGER,
    PRIMARY KEY (parent_hash, idx)
  )''',
  '''
  CREATE TABLE read_progress(
    chapter_id INTEGER PRIMARY KEY REFERENCES chapters(id) ON DELETE CASCADE,
    page_index INTEGER NOT NULL DEFAULT 0,
    completed  INTEGER NOT NULL DEFAULT 0,
    read_at    INTEGER
  )''',
  '''
  CREATE TABLE reading_history(
    chapter_id INTEGER PRIMARY KEY REFERENCES chapters(id) ON DELETE CASCADE,
    series_id  INTEGER NOT NULL REFERENCES series(id) ON DELETE CASCADE,
    read_at    INTEGER NOT NULL,
    times_read INTEGER NOT NULL DEFAULT 1
  )''',
  'CREATE INDEX idx_history_time ON reading_history(read_at DESC)',
  '''
  CREATE TABLE library(
    series_id           INTEGER PRIMARY KEY REFERENCES series(id) ON DELETE CASCADE,
    added_at            INTEGER NOT NULL,
    last_read_at        INTEGER,
    last_read_chapter_id INTEGER REFERENCES chapters(id) ON DELETE SET NULL,
    last_seen_at        INTEGER NOT NULL DEFAULT 0,
    favorite            INTEGER NOT NULL DEFAULT 0
  )''',
  '''
  CREATE TABLE categories(
    id   INTEGER PRIMARY KEY AUTOINCREMENT,
    name TEXT NOT NULL UNIQUE,
    sort INTEGER NOT NULL DEFAULT 0
  )''',
  '''
  CREATE TABLE category_members(
    series_id    INTEGER NOT NULL REFERENCES series(id) ON DELETE CASCADE,
    category_id  INTEGER NOT NULL REFERENCES categories(id) ON DELETE CASCADE,
    PRIMARY KEY (series_id, category_id)
  )''',
  '''
  CREATE TABLE downloads(
    chapter_id INTEGER PRIMARY KEY REFERENCES chapters(id) ON DELETE CASCADE,
    state      TEXT NOT NULL DEFAULT 'queued',
    priority   INTEGER NOT NULL DEFAULT 0,
    error      TEXT,
    created_at INTEGER NOT NULL
  )''',
  // v17 (2026-12-06): the download queue's byState query filters on state
  // then orders by (priority DESC, created_at ASC) — pre-sorted here so it
  // never scans/sorts the table.
  'CREATE INDEX IF NOT EXISTS idx_downloads_state '
      'ON downloads(state, priority DESC, created_at ASC)',
  'CREATE TABLE settings(key TEXT PRIMARY KEY, value TEXT)',
  '''
  CREATE TABLE search_history(
    query TEXT PRIMARY KEY,
    at    INTEGER NOT NULL
  )''',
  '''
  CREATE TABLE feed_anchors(
    source_id    TEXT NOT NULL,
    series_url   TEXT NOT NULL,
    chapter_hint INTEGER,
    stamp_ms     INTEGER NOT NULL,
    updated_at   INTEGER NOT NULL,
    PRIMARY KEY (source_id, series_url)
  )''',
];

Future<void> _createSchema(Database db) async {
  for (final sql in _schemaSql) {
    await db.execute(sql);
  }
}

const _seededSources = [
  // id, name, base_url, adapter  (Plan/02 seed table)
  ('slow-manga', 'Slow Manga', 'https://www.slow-manga.net', 'madara'),
  ('go-manga', 'Go-Manga', 'https://www.go-manga.com', 'madara'),
  ('up-manga', 'Up-Manga', 'https://www.up-manga.com', 'madara'),
  ('dark-manga', 'Dark Manga', 'https://www.dark-manga.com', 'madara'),
  ('nekopost', 'Nekopost', 'https://www.nekopost.net', 'nekopost'),
  // v1.1 (2026-10-18): user-added sites. fin-manga runs the same ts
  // theme (madara adapter); bully-manga is a static custom site (bully
  // adapter — see data/sources/bully/).
  ('fin-manga', 'Fin-Manga', 'https://www.fin-manga.com', 'madara'),
  ('bully-manga', 'Bully Manga', 'https://bully-manga.com', 'bully'),
  // v5 (2026-10-19): adult doujin sites — scoped to the Doujin (18+)
  // page, never the main feed (source_registry adultSourceIds).
  ('ntr-manga', 'NTR-Manga', 'https://www.ntr-manga.net', 'madara'),
  ('doujin-lc', 'Doujin-LC', 'https://doujin-lc.net', 'madara'),
  ('hentaithai', 'HentaiThai', 'https://hentaithai.net', 'hentaithai'),
  ('miku-doujin', 'Miku-Doujin', 'https://miku-doujin.com', 'miku'),
  // v11 (2026-10-28): nano-manga joins the main feed (classic Madara);
  // mangary + whytoon are MIX-scope Toonary sites (own tab).
  ('nano-manga', 'Nano-Manga', 'https://nano-manga.com', 'madara'),
  ('mangary', 'Mangary', 'https://mangary.com', 'toonary'),
  ('whytoon', 'WhyToon', 'https://whytoon.com', 'toonary'),
  // v13 (2026-11-03): five new sources across the three feed universes
  // (manghaha 18+ / niceoppai mix / oremanga + madoo + 1668 main).
  ('manghaha', 'Manghaha', 'https://manghaha.com', 'manghaha'),
  ('niceoppai', 'Niceoppai', 'https://www.niceoppai.net', 'niceoppai'),
  ('oremanga', 'Oremanga', 'https://www.oremanga.net', 'oremanga'),
  ('madoo-manga', 'Madoo-Manga', 'https://www.madoo-manga.com', 'madara'),
  ('1668manga', '1668Manga', 'https://1668manga.com', 'madara'),
  // v14 (2026-11-04): inu-manga joins Search Mix (MIX scope — ts family,
  // normal + 18+ mixed catalog with a manhwa/manga/manhua share).
  ('inu-manga', 'Inu-Manga', 'https://www.inu-manga.net', 'madara'),
  // v15 (2026-12-03): webtoons.com/th — own tab (WEBTOON scope), free
  // Originals + Canvas only.
  ('webtoon', 'WEBTOON', 'https://www.webtoons.com', 'webtoon'),
  // v16 (2026-12-03): Bookstore tab — coin-shop platforms, FREE chapters
  // only (bookstoreSourceIds). pengi + duckki share the nuxtshop adapter.
  ('kairew', 'Kairew', 'https://kairew.com', 'kairew'),
  ('readtoon', 'ReadToon', 'https://readtoon.com', 'readtoon'),
  ('pengi', 'Pengi', 'https://pengi.co', 'nuxtshop'),
  ('duckki', 'Duckki', 'https://duckki.net', 'nuxtshop'),
  ('readrealm', 'ReadRealm', 'https://readrealm.co', 'readrealm'),
  ('chaply', 'Chaply', 'https://www.chaply.net', 'chaply'),
];

const _defaultSettings = {
  'language': 'th',
  'theme': 'stardust',
  'cache_limit_bytes': '5368709120', // 5 GB reading cache
  'total_quota_bytes': '21474836480', // 20 GB downloads
  'filter_min_chapters': '0',
  'filter_hide_oneshot': '0',
  'reader_mode_default': 'auto',
  'reader_prefetch_ahead': '6',
  'downloads_wifi_only': '1',
  'downloads_parallel': '3',
  'updates_last_seen': '0',
  'updates_last_run': '0',
  'novel_font_size': '18',
  'novel_line_height': '1.7',
  'novel_bg_opacity': '1.0',
  // Mix tab (2026-10-28): yaoi titles hidden by default — the three mix
  // sites carry a heavy yaoi share; the user likes yuri (unaffected).
  // Applies to the Mix tab and (2026-12-03) the Bookstore tab, never to
  // the main Search or Search 18+.
  'mix_hide_yaoi': '1',
  'history_grouped': '0',
};

/// (Removed 2026-10-23: `_seededDisabled` = {doujin-lc, miku-doujin}.
/// db v9 re-enables them everywhere — the WAF ladder unlocked both.)

Future<void> _seed(Database db) async {
  final batch = db.batch();
  // Every source seeds ENABLED since db v9 (2026-10-23): the WAF ladder
  // made the last two Cloudflare-blocked ones reachable.
  for (var i = 0; i < _seededSources.length; i++) {
    final s = _seededSources[i];
    batch.insert('sources', {
      'id': s.$1,
      'name': s.$2,
      'base_url': s.$3,
      'adapter': s.$4,
      'enabled': 1,
      'sort': i,
    });
  }
  _defaultSettings.forEach((key, value) {
    batch.insert('settings', {'key': key, 'value': value});
  });
  await batch.commit(noResult: true);
}
