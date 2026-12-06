# Performance + fixes batch — plan (2026-12-06)

A working plan (not a historical `Docs/Plan/` phase doc). Scope = what the
user picked from the 2026-12-06 audit (items **2 images, 4 database, 5 lazy
lists, 6 feed polish**) plus **three bugs** reported in the same message.
The user asked to continue straight from this plan, so implementation
follows it item by item; every deviation is recorded in the revision log.

Format follows `Docs/PERF_PLAN.md` (the v1.9.2 batch). Line numbers refer to
commit `c6eb38f`. Claims are tagged **verified** (read in the code or
observed live this session), **inferred** (follows from the code, not
measured), or **to verify**.

| # | Item | Kind | Root cause / evidence | Commit |
|---|---|---|---|---|
| B1 | Search shows the normal feed | bug | nano-manga 301s a no-match search to its homepage; the classic parser accepts homepage rows | `bff5e87` |
| B2 | Detail page cannot reach the chapters with 30+ tags | bug | fixed header `Column`; uncapped tag `Wrap` starves `Expanded(ChapterList)` | `0653f63` |
| B3 | oremanga chapters unreadable | bug | site rebuilt on Next.js; the adapter finds 0 pages / 0 tiles | `e2a8d8e` |
| P1 | Images throttled like web pages | perf | limiter keys the host only; the image class is a static list with dead registration | `cc5cca9` |
| P2 | Database | perf | no WAL, 2 missing indexes, per-chapter lookup in the chapter save, per-page snapshot N+1, 4 commits per first-time page | `ac7abe8` `9451beb` |
| P3 | Eager lists | perf | History / Offline / chapter picker build every row | `367fdde` |
| P4 | Feed polish | perf | the judge pass emits twice per page; feed rows have no keys | `f3b5c18` |
| B4 | bully-manga adapter dead | finding | site rebuilt; **not in this batch** — needs the user's call | — |

**Status: all eight items shipped on `main` (unreleased).** 613 tests,
analyze clean; live probes for search and oremanga pass. Results and
deviations are in the revision log at the bottom.

## Ground rules

- One item = one commit (`Fix: …` / `Perf: …`) with a `- [x]` checklist
  body; push after each.
- Gates per item: `flutter analyze` clean, full `flutter test` green
  (570 baseline), no new dependency, files under ~400 lines, UI text through
  `t()`.
- Every perf item starts from a repeatable measurement; numbers go in the
  commit body. "It feels faster" is not a DoD.
- Behavior changes only where the item says so.
- Subagents: the Deepseek worker only, on disjoint file sets; design, data
  queries and anything with a lifecycle/gesture invariant stay here.
- The phone stays the final judge for feel.

## Bug investigation (2026-12-06)

### Live search probe (desktop, dio lane, real adapters)

A temporary `app/tool/search_probe_test.dart` ran each main-feed source's
real `latest()` and `search()` against the live sites.

| Source | feed | search, a title the site has | search, a nonsense query |
|---|---|---|---|
| slow-manga | 30 | 5 hits | 0 |
| go-manga | 20 | 1 hit | 0 |
| fin-manga | 20 | 1 hit | 0 |
| up-manga | 21 | HTTP 403 on the desktop lane (WAF ladder on device) | — |
| dark-manga | 21 | HTTP 403 on the desktop lane | — |
| nano-manga | 12 | 1 hit | **20 hits, 12 identical to its feed** |
| madoo-manga | 20 | 10 hits | 0 (pages 2+ repeat page 1) |
| 1668manga | 403 | 403 | — |
| oremanga | **0** | 0 | 0 |
| bully-manga | **0** | 0 | 0 |
| nekopost | 66 | 1 hit | 0 |

- **nano-manga redirect (verified with curl):** `?s=zzqqxy+no+such+title`
  → one redirect → final URL `https://nano-manga.com/`; the body's MD5
  equals the homepage's. A real search stays on the search page.
- **oremanga (verified):** the site is a Next.js App Router app now. Old
  selectors (`.reader-area-main`, `.series-chapterlist`, `.flexbox2-item`,
  `.flexbox4-item`) count 0 on every page. Old chapter URLs 404.
- **bully-manga (verified):** Next.js markup with `card__…` classes; every
  `.mc-*` selector the adapter uses counts 0 on the homepage and on search.

---

## B1 — Search must not show the feed  [READY]

### Problem (verified)

1. nano-manga answers a search with no match with a 301 to its homepage.
   `SafeHttp` follows redirects, and for the classic layout
   `MadaraSource.search()` → `_parseTiles` → `parseClassicRows(body)`
   (`madara_source.dart:146–154`, `:197–201`) accepts `.page-item-detail`
   rows — the homepage's latest grid — as search hits.
2. Those cards are the feed's own series, so hydration gives them dates.
   The screen sorts by latest update and undated cards sink
   (`browse_merge.dart:596–598`) → the injected feed cards float above the
   real hits, which carry no date. That is "it still shows the normal
   feed".
3. (to verify on device) up-manga / dark-manga / 1668manga search only
   through the WAF ladder. Their modern theme uses the same `.listupd .bsx`
   grid for search and home, so a redirect there would be invisible to a
   selector-only fix.

### Change

- `madara_source.dart`
  - New `parseClassicSearchRows(body)` (results-only:
    `.c-tabs-item__content`); `search()` uses it for `classicLayout`.
    `parseClassicRows` keeps serving `latest()`/archive.
  - `_parseTiles` is split into fetch + `_parseTilesBody(body)` so
    `search()` can inspect the page before parsing.
  - **Redirect guard:** `search()` fetches with `_fetchPage` and returns
    `[]` when the final URL no longer carries the `s` parameter (the site
    sent the search elsewhere).
- `safe_http.dart`
  - `_loopFull` also returns the final `Uri`; `SafeHtmlPage.uri` carries
    it (webview pseudo-header first, else the last hop).
- `webview_gate.dart`
  - `_readDocument` also reads `location.href` and returns it as the
    `x-final-url` header (the lane follows redirects inside the WebView).

Rejected: a content heuristic ("title contains the query") — themes that
do not echo the query would return nothing for every search, which is a
worse bug than the one being fixed.

### Tests

- Classic search rows fixture (`lc_search_rows.html`): the results-only
  parser returns exactly the `.c-tabs-item__content` subset.
- A nano homepage/archive fixture: `parseClassicSearchRows` → `[]`,
  `parseClassicRows` → non-empty (the reported bug, pinned).
- `SafeHttp`: a 302 chain → `SafeHtmlPage.uri` is the final URL
  (`www.example.com`, real DNS preflight rule).
- Live probe after the fix: nano nonsense → 0, nano real → hits,
  slow/go/fin unchanged. The probe is kept as `app/tool/search_probe_test.dart`
  (dev tool, never in the suite).

### DoD

- Analyze + tests green; the live probe shows no feed URLs in any search.
- Emulator (main Browse tab only): search a title → only matching cards;
  search nonsense → the empty state, never the feed.

### Risk

Low. The guard only fires when the site redirected the search off its
`?s=` URL.

---

## B2 — Detail page: keep the chapters reachable with many tags  [READY]

### Problem (verified)

`_DetailBody.build` is a fixed, non-scrolling `Column`
(`detail_screen.dart:243`): hero row, action row, the intro panel inside
`AnimatedSize` (`:321–333`), the chapter search row, then
`Expanded(ChapterList)` (`:383`). `IntroductionExpansion` lays out every
tag in an uncapped `Wrap` (`detail_hero.dart:556–567`). With 20–30+ tags
the header outgrows the viewport and the chapter list is left with zero
height — nothing to scroll.

### Change

- `detail_screen.dart`: the expanded panel is wrapped in
  `ConstrainedBox(maxHeight: 42% of the screen height)` +
  `SingleChildScrollView`. The chapter list always keeps the majority of
  the screen; the panel scrolls internally only when it is taller than the
  cap. Collapsed look, chips, tap-to-collapse: unchanged.

Rejected for now: rebuilding the page as slivers so everything scrolls —
touches the hero flight and scroll-position behaviour for a bug the cap
fixes.

### Tests

- New widget test (one widget test per file): 40 tags + a description →
  expand → `ChapterList` height ≥ 120 px and the last chapter is reachable
  by dragging the list. A short intro still renders uncapped.

### DoD

- Analyze + tests green; emulator: the reported title's chapters are
  reachable with the intro open.

### Risk

Low.

---

## B3 — oremanga: adapter for the rebuilt site  [READY — investigation first]

### Problem (verified)

oremanga.net was replaced by a Next.js App Router site:

- Series live at `/manga/<slug>` (old `/series/<Slug>/` → 301), chapters at
  `/manga/<slug>/chapter-<n>` (old `/<slug>/<n>-<slug>/` → 404).
- A chapter page renders only page 1 as `<img data-pg="0:0" src>`; every
  other page is an empty `<div data-pg>` placeholder. The full list is in
  the RSC flight payload: `"pages":[{"index","src","saver","puzzle",…}]`,
  `"access":"free"`.
- `pages()` reads `.reader-area-main img[src]` (`oremanga_source.dart:64–80`)
  → 0 images → every not-yet-cached chapter fails. Chapters that still
  read are the ones whose page rows were stored before the rewrite
  (`reader_repo.dart:231–250`: cached rows are reused when
  `pageUrlsExpire` is false).
- `latest()`/`search()`/`detail()` are equally dead (0 tiles).
- Images on `img.oremanga.net` answer 200 with or without Referer.
- The series page server-renders only 31 of 39 chapter links (1 and 10–39);
  "ดูทั้งหมด 39 ตอน" is a client-side `<button type="button">`. Chapters
  2–9 appear nowhere in the HTML or the payload.

### Investigation (first step of the item; bounds the design)

1. Homepage: tile markup of the "อัปเดตล่าสุด" section (title, url, cover,
   latest chapter, `<time dateTime>`), and whether any updates listing
   paginates.
2. Search: result tile markup, pagination.
3. Series page: title / original title / cover / description / genres /
   status / type / chapter rows.
4. Chapter page: flight-payload chunk layout (`self.__next_f.push([1,"…"])`
   joins, escaping), `puzzle` / `access` fields.

### Change

- Split the adapter: `oremanga_source.dart` (Source implementation) +
  `oremanga_parse.dart` (pure parsers), both under ~400 lines.
- `pages()`: legacy-URL shim (old chapter shape → `/manga/<slug>/chapter-<n>`),
  then page URLs from the flight payload in `index` order, then the
  server-rendered `<img data-pg>` as fallback. Only pages with
  `access == "free"` and `puzzle == null` are used — paid or obfuscated
  pages are never requested or decoded.
- `detail()`: the new markup; chapters absent from the server HTML are
  synthesized from the "ดูทั้งหมด N ตอน" total by URL pattern and flagged
  as such in the DoD (a missing chapter fails alone, in the reader).
- `latest()` / `search()`: the new tiles; `recentStamps()` from `<time>`.
- New fixtures `oremanga_v2_*.html` (trimmed from the live pages); the old
  `oremanga_source_test.dart` is rewritten against them.
- Docs: `Docs/SOURCES.md` oremanga section + a PLAN_NOTES entry.

### Tests

- Fixture tests: tiles (feed, search), detail (title, tags, chapters,
  synthesized chapters), pages (payload split across chunks, escaping,
  legacy URL shim, `puzzle != null` skipped).
- Live probe: feed ≥ 10 tiles; the reported series lists 39 chapters;
  chapters 5, 10, 15, 20, 35 each report 52–82 page URLs; one image
  fetch returns image magic bytes.

### DoD

- Analyze + tests green; the live probe numbers above; emulator: that
  series opens, chapter 10 renders pages.

### Risk

Medium: the payload shape and the hidden-chapter rule are site decisions
that can change again. Escaped quotes and chunk boundaries are the known
traps (same pattern as `readtoon_flight.dart`).

---

## P1 — Images stop sharing the page throttle  [READY]

### Problem (verified)

- `RateLimiter.acquire(host)` keys the gate by host and picks the rule
  from a static suffix list (`rate_limiter.dart:18–60`): strict = 2
  concurrent / 700 ms gap (+0–300 ms jitter), image = 4 / 200 ms.
- `SafeHttp._run` passes only `uri.host` (`safe_http.dart:257`).
- `registerImageHost` has no callers. `img.oremanga.net`,
  `img.168toon.com`, `img.inu-manga.net`, `image7.niceoppai.net`,
  `gd.whytoon.com`, `cdn.1668manga.com` are not on the list → reader pages
  and covers there start at page pace.
- Covers served from the site's own host (oremanga, inu-manga, slow-manga,
  nano-manga, madoo, doujin-lc — checked in the fixtures) queue behind the
  backfill's detail fetches in the same FIFO.
- The only `getBytes` caller is `ImagePipeline` (`image_pipeline.dart:146`):
  every binary GET in the app is an image.

### Change

- `RateLimiter.acquire(host, {bool image = false})`: an image request gets
  its own gate per host (`img:<host>`) with the image rule; page requests
  keep today's behaviour. `registerImageHost` (dead) is removed and the
  two comments that promise runtime registration are corrected
  (`rate_limiter.dart:11–12`, `providers.dart:74–75`).
- `SafeHttp.getBytes(..., image: true)` threads the flag to `_run`.
- `ImagePipeline` passes `image: true`.
- Reader page fetches still go through the 2-slot `TaskQueue`
  (`reader_repo.dart:173`) — unchanged.

Effect (inferred): page starts on unlisted hosts go from one per
0.7–1.0 s to one per 0.2–0.5 s; covers load 4 at a time per site and never
wait behind detail pages.

### Tests

- New `rate_limiter_test.dart` (seeded jitter, `fakeAsync`): an image
  request on an unlisted host is paced by the image rule; a page request
  on the same host keeps the strict rule; an image request is not blocked
  by queued page requests; image-class hosts behave as before.
- `safe_http`: `getBytes(image: true)` reaches the limiter with the flag.

### DoD

- Analyze + tests green; measurement in the commit body: starts per second
  for one unlisted host, page rule vs image rule.

### Risk

Low–medium: `img.168toon.com` and dark-manga sit behind Cloudflare. The
image rule is still far below a browser's six connections per host, and a
challenge on an image climbs the same ladder as today. On-device check of
1668 reading is part of the emulator pass.

---

## P2 — Database  [READY]

### Problem (verified)

- **Journal mode.** No WAL: `sqflite_android` 2.4.4+1 defaults
  `WAL_ENABLED_BY_DEFAULT = false` and the manifest has no
  `com.tekartik.sqflite.wal_enabled` meta-data. Every commit locks the
  file and syncs twice; reads wait behind writes.
- **Missing indexes.** `series_sources` has only its
  `(series_id, source_id)` primary key; `findSeriesIdBySourceLink`
  (`series_dao.dart:357–369`) filters `source_id = ? AND source_url = ?` —
  a full scan per card tap, per merged member and per materialize
  re-check. `downloads` has no index on `state`; `byState`
  (`library_dao.dart:311–315`) scans + sorts.
- **Chapter upsert.** `upsertAll` (`chapters_dao.dart:128–146`) runs one
  `ABS(number - ?) < 1e-6` query per chapter; the expression defeats the
  `(series_id, number)` index, so each chapter scans the rows above it:
  N(N+1)/2 row visits per detail fetch (≈ 405k for 900 chapters).
- **Download snapshot.** `_runChapter` calls `refreshSnapshot()` after
  EVERY page (`downloads_repo.dart:377`); it runs 4 `byState` scans, then
  3 queries per queue row (`:428–434`, one of which loads every page row
  of that chapter) plus a `SUM` over `blobs` (`:454`).
- **First-time page.** `fetchPage` (`reader_repo.dart:357–371`) commits the
  blob row, then `setPageHash`, `setPageBytes`, `setPageDims` — four
  commits. `cachedFile` (`:337–345`) reads the same blob row twice plus a
  stat per cached page.

### Change

- **a. WAL** — `<meta-data android:name="com.tekartik.sqflite.wal_enabled"
  android:value="true"/>` in `AndroidManifest.xml` (`<application>`).
  `synchronous` stays at its default.
- **b. Indexes, db v17** (`db.dart`: `dbVersion = 17`, a `case 16:` in
  `onUpgrade`):
  `idx_series_sources_link (source_id, source_url)` and
  `idx_downloads_state (state, priority DESC, created_at ASC)`.
- **c. Upsert fast path** — `upsertAll` first seeks `number = ?` through
  the index and falls back to the epsilon query only on a miss (same
  result, one seek per chapter).
- **d. Snapshot** — one joined query replaces the scans + per-row loop;
  during the page loop the rebuild is coalesced to at most one per 400 ms
  with a final rebuild when the chapter ends. The stream, `_sameSnapshot`
  suppression and `QueueRow` fields are unchanged.
- **e. Page writes** — `ChaptersDao.setPageStored(...)` writes hash, bytes
  and dims in one statement (4 commits → 2); `cachedFile` reuses the row
  it already read (3 reads → 1 + stat). The cache file keeps
  `flush: true` (the blob row must never point at data that is not on
  disk).

### Tests

- `db_test`: v16→v17 creates both indexes (`sqlite_master`).
- `chapters_dao`: upsert of an existing series stays identical (ids,
  rows); a value inside the epsilon still matches.
- `downloads_repo_test`: snapshot contents identical; a 3-page chapter
  triggers at most one mid-chapter rebuild and one final rebuild.
- `reader_repo_test`: one page row write per fetched page.
- Measurements (temporary benches, numbers in the commit bodies):
  `upsertAll` 900 chapters ×2 passes; `findSeriesIdBySourceLink` on 20k
  links; `refreshSnapshot` with 100 queued chapters — before/after.

### DoD

- Analyze + tests green; identical query results on the existing fixtures.
- Emulator: `PRAGMA journal_mode` reports `wal` (temporary probe).

### Risk

Medium for d (a query rewrite can change semantics silently — reviewed
here, not delegated). Low for the rest. WAL adds `-wal`/`-shm` files next
to the DB; the JSON backup is unaffected.

---

## P3 — Lazy lists: History, Offline, chapter picker  [READY]

### Problem (verified)

- History builds every row eagerly in a non-builder `ListView`
  (`history_screen.dart:182–213`, up to the 500-row `recent()` limit) and
  again on each filter keystroke (`:169`), each row starting a cover
  lookup (`:485`).
- Offline tab: `ListView(children: […])` over every ready series
  (`offline_screen.dart:83–117`).
- Offline chapter picker: every chapter as a `CheckboxListTile`, rebuilt
  on each toggle (`offline_screen.dart:304–318`).

### Change

- History: `CustomScrollView` + `SliverList.builder` over a flattened
  (header, row…) list; `RefreshIndicator` + always-scrollable physics
  kept; keys kept.
- Offline: header rows as `SliverToBoxAdapter`s, the series groups as a
  `SliverList.builder`.
- Picker: `ListView.builder`.
- No visual or behavioural change.

### Tests

- History with 500 rows: at most ~25 tiles are built; a filter keystroke
  still shows the matches.
- Existing `history_delete_test`, `history_group_test`, the offline tests
  stay green.

### DoD

- Analyze + tests green; measurement: tiles built for 500 rows before/after.

### Risk

Low.

---

## P4 — Feed polish  [READY]

### Problem (verified)

- `_enrichInBackground` calls `_judgeLoadedNow()` after every page
  (`browse_controller.dart:657`); it sets `filling: true`, the judge
  returns at once when no filter needs detail (`:504`), then `filling:
  false` (`:517–527`) → two full-list emissions and a flash of the 2 px
  progress strip per page.
- Feed rows are index-keyed (`browse_screen.dart:318–355`, no key). When a
  backfilled date re-sorts the list, a row shows another series and its
  `CoverThumb` reloads from a placeholder (`cover_thumb.dart:96–100`).

### Change

- `_judgeLoadedNow` returns before touching state when
  `!state.filters.needsDetail`.
- Rows get `ValueKey('<sourceId>|<url>')` from the group's primary member
  and the list passes `findChildIndexCallback`, so a moved row keeps its
  element and cover state.

### Tests

- Controller: with default filters a page load emits no `filling: true`
  state (counter), and the strip stays hidden.
- Widget: re-order the list with the same identities → the `CoverThumb`
  states are the same instances and no placeholder appears.

### DoD

- Analyze + tests green.

### Risk

Low. A group whose primary member changes (a merge brings a bigger mirror)
gets a new key once — a single reload, same as today.

---

## B4 — bully-manga (not in this batch)

The site was rebuilt too; the adapter returns 0 tiles and 0 search hits.
It was not reported and a rewrite is its own item (fixtures, parsers,
reader rules). **Left for the user's decision** — the plan and probes above
are the starting point.

## Execution order & commits

1. **B1** `Fix: search no longer shows the feed when a site redirects`
2. **B2** `Fix: detail page keeps the chapters reachable with many tags`
3. **P1** `Perf: images stop sharing the page throttle`
4. **P2 a–c** `Perf: WAL + two indexes (db v17) + chapter upsert seek`
5. **P2 d–e** `Perf: download snapshot and page writes`
6. **P3** `Perf: History / Offline lists are lazy`
7. **P4** `Perf: feed polish — judge emissions + stable row keys`
8. **B3** `Fix: oremanga adapter for the rebuilt site`
9. Docs sync (CHANGELOG, PLAN_NOTES, SOURCES.md, HANDOFF, AGENTS, README
   test count + db version), then one
   `Fix: post-<batch> review pass (big model)`.

Bugs go first. B3 is the largest and least predictable, so it runs after
the mechanical items — a surprise on the site cannot block the rest.

## Verification after the batch

- `flutter analyze` clean, full suite green.
- Live probes (`flutter test tool/…`, never in the suite): search probe,
  oremanga probe.
- Emulator pass (main Browse tab and the reported series only — never the
  Mix / 18+ / Bookstore tabs, text dumps only): search flow, oremanga
  chapter 10, `PRAGMA journal_mode`, 1668 reading after P1.
- Feel items (scroll smoothness, cover pop-in) go to the user.
- **Done 2026-12-06** — analyze clean; 613 tests; live probes (search +
  oremanga) pass; emulator (main Browse / History / Offline only):
  `manga_reader.db-wal` present, "one piece" returns only matching
  titles and "zzqqxy" the empty state, the reported oremanga series
  lists 39 chapters and chapter 10 renders, a 26-chip intro still leaves
  the chapter list visible, History/Offline render, no Flutter exceptions
  in logcat. NOT checked on device: 1668 reading after P1 (feel item)
  and the Offline progress readout (no queue rows in the emulator DB).
  Watch: the driver could not scroll the detail chapter list back UP
  after the bottom — likely a driving artifact; feel-check on the phone.

## Open questions for the user

1. **B4 bully-manga** — rewrite the adapter in a follow-up?
2. **Search paging** — after a short result list lands, the feed's
   "fill the screen" burst asks every site for search page 2 (and up to
   six more rounds when nothing matched). Not changed here; say the word
   to limit search to page 1 unless you scroll.

## Revision log

- **v1 (2026-12-06)** — investigation round complete; no code written.
  B1/B2/B3 root causes verified live and in code; P1–P4 designs fixed;
  B4 recorded as a finding. User pre-approved continuing from this plan.
- **v2 (2026-12-06)** — B1 and B2 shipped (table above). Deviations:
  - B1: moving search onto its own parser briefly dropped the classic
    branch from the shared feed parser — nano's feed came back empty in
    the live probe. Restored, and `latest()` for the classic layout is
    now pinned by a test.
  - B1: the redirect guard reads the final URL from a lane header; a
    first version used `Uri.tryParse('')`, which is an EMPTY `Uri`, not
    null — every search looked redirected. Fixed and pinned.
  - B2: cap set to 35% of the screen height (the plan said 42%): on a
    851 px phone that leaves the chapter list ≈190 px instead of ≈130.
  - B2: the plan's "label Flexible" idea for the reading button was
    tried and reverted — `FilledButton.icon` wraps its label, so
    `Flexible` is not a direct child of a Row (ParentDataWidget error);
    the 15 px overflow it targeted was a test-font artifact.
  - Execution: the user asked for the rest to be delegated — P1+P4,
    P2 a–c+e, P2 d, P3 and B3 run as five Deepseek workers on disjoint
    file sets (Flutter runs serialized through a temp lock wrapper);
    diffs are reviewed and committed here item by item.
- **v3 (2026-12-06)** — all eight items shipped (table above); 613
  tests, analyze clean. Deviations from the plan as written:
  - P2c: the plan's "exact seek first" upsert was measured and dropped —
    `EXPLAIN QUERY PLAN` showed the old query already used the
    `(series_id, source_id)` index prefix, and the miss-then-fallback
    made first-time saves slower. Shipped instead: ONE read of the
    series' stored numbers per (series, source). 900-chapter update pass
    295 → 130 ms; a first-time save is unchanged.
  - P2d: the cooldown is 1 s (the plan said 400 ms) — a page takes
    0.3–1 s, so 400 ms coalesced nothing. One rebuild: 40.6 → 1.0 ms.
  - P1: measured in fake time — 8 starts per 3 s under the image rule
    vs 4 under the page rule. `RateLimiter` gained a test-only `clockMs`
    seam (FakeAsync does not advance `DateTime.now()`), and `net_test.dart`
    had to change: it was the only caller of the removed
    `registerImageHost`.
  - B3: the feed is `/latest` + `/latest/page/N` (the homepage shows only
    the first 12 of the same listing) and search is the site's public
    JSON endpoint `/api/v1/search`; hidden chapters are synthesized from
    1 up to the largest listed number, capped at the site's total; the
    parsers are split over two files.
  - P3: off-screen rows are disposed, so an expanded offline group
    collapses once it scrolls far out of the window (accepted).
  - Review pass over the integrated tree: no further code defects.
    Invariants are recorded in `Docs/PLAN_NOTES.md` (2026-12-06).
