# Changelog

One line per completed build phase (Plan/15). Format: `YYYY-MM-DD — Phase N: what`.

- 2026-12-27 — Release: v1.9.9 — version 1.9.9+42. The Offline tab
  rework: a downloaded series now opens its title (tap a ready series or
  a queue row → detail page, cover flying into the hero), per-series
  delete actions moved into a ⋯ menu, a storage card + section counts,
  the Wi-Fi-paused banner, and a long waiting queue folded behind
  "show N more". The ⋯ menus (title page + Offline series) wear a
  neutral elevated look with faint inset separators. 675 tests green,
  analyze clean.

- 2026-12-27 — Offline tab rework (unreleased on `main`). A downloaded
  series now OPENS ITS TITLE — tap a ready series (or a queue row) to
  jump to its detail page, with the cover flying into the hero; the
  per-series "delete some chapters / delete all" actions moved into a ⋯
  menu. A storage card shows used space and how much is ready to read,
  section headers carry counts, the Wi-Fi-paused note is a banner, and a
  long waiting queue no longer buries the ready list (first 3 queued
  rows + "show N more"). The ⋯ menus (title page + Offline series) were
  restyled to match the app: a neutral elevated tone with faint inset
  separators — no accent tint, no outline, narrower. 675 tests, analyze
  clean.

- 2026-12-24 — Release: v1.9.8 — version 1.9.8+41. Parallel downloads
  are now a setting: Downloads & storage → "Parallel downloads" (1–10
  chapters at once, default 3). Downloads no longer go through the
  reader's 2-slot fetch queue, so the setting really is the concurrency
  (the per-host image gate still paces each site, and the queue parks
  while a reader is open). The Offline queue rows have a delete button
  while queued / downloading / paused (deleting a running chapter stops
  it after the current page); a paused row's progress bar stops animating
  (a paused row without a page list reads "Paused"); the top-right
  pause-all button becomes resume-all once everything is paused. 674
  tests green, analyze clean.

- 2026-12-24 — Release: v1.9.7 — version 1.9.7+40. The download queue
  runs two chapters at the same time instead of finishing one whole
  chapter before starting the next, so a batch download (unread / next
  10 / all / picked chapters in the detail page's download sheet)
  finishes about twice as fast and the Offline tab shows two chapters
  progressing together. The queue row was re-laid out: the series title
  gets the first line to itself and the chapter ("ตอนที่ N") sits on the
  right of the page-progress line below, so a long title no longer
  ellipsizes the chapter away; queued rows read "รอคิว" instead of
  "0/0 หน้า". 674 tests green, analyze clean.

- 2026-12-11 — Release: v1.9.6 — version 1.9.6+39. The series detail
  page has a **รีเฟรช** action in its ⋯ menu: it force re-fetches every
  linked site, so a chapter the feed already shows (2–3 minutes old)
  appears on the detail page immediately instead of waiting out the
  12 h link cache — and there was previously no way to reload the page
  at all. A failed refresh keeps the painted page (no blank screen), a
  successful one shows "อัปเดตข้อมูลแล้ว". The ⋯ menu itself is easier
  to see: tinted and outlined against the page, wider, with a divider
  between actions. 673 tests green, analyze clean.

- 2026-12-07 — Release: v1.9.5 — version 1.9.5+38. Fix + performance
  release on top of v1.9.4. FIX: Bully Manga cards no longer reset to
  "just updated" after a refresh or an app start — the site labels its
  chapters by day only ("today"), and a stored date now only ever moves
  earlier (feed anchors apply before a card's first paint; the background
  re-check no longer re-anchors stored dates; the series page's exact
  update time is used). FIX: feed cards from day-labelled sites now show
  the chapter's real time in the same session — the series page is
  fetched once per new chapter and its exact time reaches the card
  immediately (also right after opening a series and coming back), and a
  cached feed page lagging behind the series page is handled. PERF:
  background work (the feed's backfill, cross-site probes, the library
  update check and the two startup jobs — a cache scan at 30 s and the
  update check at 45 s) pauses while a chapter is open and resumes a few
  seconds after it closes, and the feed does not repaint under a reader —
  this was the 1–5 minutes of laggy page turns right after opening the
  app. 670 tests green, analyze clean.

- 2026-12-07 — Fix + perf: feed dates, startup reading lag, day-level
  exact times (unreleased on `main`). `15d281e` a stored date now only
  ever moves EARLIER: bully-manga labels its cards by day only ("today"),
  and every refresh and app start used to re-stamp those cards as "just
  updated" (feed anchors are applied before a tile's first paint, the
  stale re-check no longer writes its re-anchored "now" into the stored
  series date, and the bully series header's exact update time is used).
  `7395914` background work yields while a reader is open: the feed
  backfill, the cross-site probe, the library update sweep and the two
  startup jobs (30 s cache integrity scan, 45 s update check) park until
  the reader closes, and the feed paints nothing under it — the reported
  1–5 minutes of laggy reading right after opening the app.
  `d172657` day-level cards fetch their series page once per new chapter
  and show the chapter's real time in the same session (also right after
  opening the series and coming back; a cached feed page lagging behind
  the series page is handled too). 670 tests, analyze clean. Emulator
  pass (worker-run): bully cards read 2–23 hours, no bully card said
  "just now".

- 2026-12-06 — Release: v1.9.4 — version 1.9.4+37. bully-manga read
  again on top of v1.9.3: the site had been rebuilt on Next.js and the
  old adapter found nothing (no feed cards, no search hits). The adapter
  is rewritten for the new site — feed at `/genres/all` with page paths,
  search, series pages (the chapter list filled to the site's own
  total), and reader pages taken from the site's page payload. Old
  chapter links still work, so nothing stored needs rewriting. 622
  tests green, analyze clean.

- 2026-12-06 — Fix: bully-manga read again (v1.9.4).
  The site had been rebuilt on Next.js and the old adapter found nothing
  — no feed cards and no search hits. Rewritten for the new site: feed at
  `/genres/all` with page paths, search, series pages (the chapter list is
  filled to the site's own total) and reader pages taken from the site's
  page payload; old chapter links still work. 622 tests green, analyze
  clean.

- 2026-12-06 — Release: v1.9.3 — version 1.9.3+36. Fix + performance
  release on top of v1.9.2 (db v17). FIX: search on the main feed
  "still showed the normal feed" (nano-manga redirects a no-match search
  to its homepage; search reads result rows only and a redirected search
  is empty); the detail page keeps its chapter list reachable with 30+
  category chips (the open intro panel is capped at 35% of the screen and
  scrolls itself); oremanga chapters are readable again — the site was
  rebuilt on Next.js and the adapter was rewritten for it (feed paging,
  JSON search, page lists from the site payload, free chapters only, old
  chapter links rewritten; chapters the site hides behind "ดูทั้งหมด"
  restored). PERF: images get their own request queue per site (pages on
  the previously throttled hosts start ~2x sooner; covers never wait
  behind detail fetches); SQLite WAL + two indexes (series-link lookup
  0.95 → 0.08 ms per call); chapter lists save with one read instead of
  900 lookups (update pass 295 → 130 ms); one write per page; download
  progress is one query rebuilt at most once a second (40.6 → 1.0 ms);
  History/Offline lists build only what is on screen (500 rows → 11
  built); feed cards keep their cover state across a re-sort. 613 tests
  green, analyze clean. OPEN: bully-manga's adapter is dead (that site
  was rebuilt too) — not yet rewritten.

- 2026-12-06 — Fix + performance batch: search, detail intro, oremanga,
  database, images, lazy lists (v1.9.3; db v17). FIX: a search on
  the main feed "still showed the normal feed" — nano-manga answers a
  search with no match by redirecting to its homepage and the classic
  parser took the homepage grid for results (dated feed cards sorted
  above the real hits); search now reads result rows only and treats a
  redirected search as empty on every theme. FIX: the detail page could
  not scroll to the chapters when a title carried 30+ category chips —
  the open intro panel is capped at 35% of the screen and scrolls on its
  own. FIX: oremanga chapters were unreadable — the site was rebuilt on
  Next.js and the adapter read the retired theme (0 pages per chapter;
  only chapters cached before the rewrite opened); new adapter (feed
  `/latest` + paging, the site's JSON search endpoint, chapter pages from
  the RSC flight payload — free, unobfuscated pages only — and old
  chapter URLs rewritten). PERF: image requests get their OWN queue per
  host with the image rule (pages on unlisted hosts: 4 → 8 starts per
  3 s; covers never wait behind detail fetches); SQLite WAL + two
  indexes (db v17; the series-link lookup 0.95 → 0.08 ms per call on
  20k rows); chapter save reads the stored numbers once (900-chapter
  update pass 295 → 130 ms); one UPDATE per fetched page; the download
  snapshot is one query (40.6 → 1.0 ms) and no longer rebuilt after every
  page; History / Offline lists are lazy (500 rows → 11 built); feed rows
  keep their cover state across a re-sort and the filter judge no longer
  emits twice per page. 613 tests green, analyze clean. OPEN:
  bully-manga's adapter is dead (that site was rebuilt too) and is not
  yet rewritten.
- 2026-12-04 — Release: v1.9.2 — version 1.9.2+35. Fix + performance
  release on top of v1.9.1. FIX: Browse load-more under filters (the
  screen drives paging with a bounded auto-fill burst — an empty filtered
  view no longer dead-ends on "no results" and a short one no longer
  refetches forever; a page-2 fetch is refused while page 1 still
  streams, so slow sites keep their cards; the similar-band pass is
  incremental, 7.4 s → 1.2 s per page at 3,000 cards; hydration covers
  every loaded card), and the **filter judge pass**: tag / "show only
  18+" / status filters now detail-fetch each un-rowed card (newest
  first, one shared attempt ledger) so matches appear while scrolling —
  "18+ novels" finally grows past the handful that had stored rows.
  PERF: the downloads worker sleeps while the queue is empty (1 s poll →
  30 s probe, wake on enqueue); the Library tab reads only library
  series, both chapter scans folded into one (110 ms → 5 ms at a 62k-row
  chapter table, flat as it grows); the novel reader caches its chapter
  body, so scrolling no longer re-splits and re-lays-out every paragraph
  (a font-size change re-flows once); the browse page merge runs on a
  background isolate; browse cards cache their text measurement; and the
  six Thai-capable picker fonts ship bundled (+1.5 MB APK — no runtime
  font download, no font swap at startup). 570 tests green, analyze
  clean.

- 2026-12-04 — Perf: six-item performance batch (app-wide latency, not a
  feature). (1) The downloads worker no longer runs a 1 s timer forever:
  it sleeps on a 30 s probe while the queue is empty and wakes instantly
  on enqueue/resume. (2) The Library tab reads only library series —
  both chapter scans, all source links and all tags used to be
  whole-table reads on every open: 110 ms → 5 ms at a 62k-row chapter
  table, flat as it grows. (3) The novel reader no longer re-splits,
  re-lays-out and re-resolves the font for every paragraph on every
  scroll tick: the chapter body is split once and cached as a widget, so
  scrolling only moves it (a font-size change still re-flows once).
  (4) The browse page merge runs on a background isolate (inline inside
  tests) — deep scrolling no longer hitches while pages merge. (5) The
  six Thai-capable picker fonts ship bundled (24 TTFs, +1.5 MB APK), so
  text never waits for a runtime font download nor re-flows after one.
  (6) Browse cards cache their intro-line measurement (per group + every
  input) instead of re-running text layout on every list emission during
  the background backfill. 570 tests green, analyze clean; all four
  suites' bench numbers are in the commits.

- 2026-12-04 — Fix: Browse paging under filters + tag judging (user
  report: tags/checks for 18+/novel showed 5–6 titles and scrolling
  loaded nothing more — "it takes a min but still nothing coming" — plus
  scroll lag). Load-more used to hang off the LAST VISIBLE card's
  builder: under a filter the list was empty (no card built → nothing
  ever loaded) or short (last card always built → endpoint refetched
  nonstop). It is now screen-driven — a scroll near the end loads a
  page, and while the filtered view is empty or shorter than the screen
  the feed pages on by itself, pausing after a silent-page budget behind
  an explicit "โหลดเพิ่มเติม". A page-2 fetch is refused while page 1 is
  still streaming (a load-more used to drop the slow sites' page-1
  cards). The similar-band pass is incremental (one page merged into
  3,000 cards: 7.4 s → 1.2 s in the test VM) and stored type/tags now
  hydrate EVERY loaded card (the old 120-card window left deep cards
  unable to match a filter). A tag / "show only 18+" / status filter now
  JUDGES its cards: each un-rowed candidate gets one detail fetch
  (newest first, sharing the background pass's attempt ledger), so its
  real tags/type/status are stored and it appears the moment it matches
  — "18+ novels" can finally grow while scrolling. New: app-bar activity
  strip, "loading more" footer, a "nothing matches these filters yet"
  empty state with load more + clear filters, and an updated tag/status
  hint. 564 tests green, analyze clean.

- 2026-12-04 — Release: v1.9.1 — version 1.9.1+34. Fix release on top of
  v1.9.0 for the user's device reports: **novels open in the text
  reader again** (a saved "paged" choice could brick a text chapter, and
  the reader Stack clipped the whole chapter to a black strip; ~1.5
  blank lines above line 1 now), **pengi/duckki chapters work** (their
  readers are client-rendered — the hydrated WebView DOM is parsed),
  **Bookstore cards show the per-source free chapter count**, and the
  **debug-build lag** (v1.9.0's per-request network logging) is gone.
  Also shipped: the novel-only appearance panel (font picker, text and
  background colors with an HSV custom picker), the filter sheet back
  to one scroll with a collapsible tag section, and "show only 18+" /
  "show only AI" filters. 556 tests green, analyze clean.

- 2026-12-04 — Feature: filter sheet + color picker refinements. The
  Browse filter sheet is ONE scroll again with the tag section at the
  end: a compact "แท็ก (n)" header (collapsed by default) expands into
  the tag search + lazily built cloud, instead of a fixed pane eating
  half the sheet. Added the opposite filters — "show only 18+" and
  "show only AI" — kept mutually exclusive with their hide
  counterparts. The novel custom-color dialog is now an HSV picker (2D
  saturation/value square, hue strip, hex field) instead of RGB
  sliders. 556 tests green, analyze clean.

- 2026-12-04 — Feature: RGB custom color in the novel appearance panel.
  Each color row (text / background) now ends with a rainbow swatch that
  opens a live **R/G/B picker** — three channel sliders, a preview and
  the hex value — so any color is selectable, not just the presets. No
  new dependency (plain Material widgets). 555 tests green, analyze
  clean.

- 2026-12-04 — Feature: novel-reader appearance panel. The right-hand
  drawer (novel chapters only) now carries: a **font picker**
  (`novel_font`), **text color** and **background color** swatches
  (`novel_fg_color` / `novel_bg_color`, defaulting from the old
  light/sepia/dark presets), plus font size, line height and background
  opacity. None of it touches the image readers or the app theme. The
  chapter also opens with ~1.5 blank lines between the top bar and the
  first word (down from 2.5 per user feedback). 555 tests green,
  analyze clean.

- 2026-12-04 — Fix: post-v1.9.0 reports. (1) **Novels are readable
  again** — a per-series "paged"/"webtoon" choice (or a global default)
  routed a text chapter into the image reader, whose `pages()` call
  threw ("bad names") into a black error screen — and once the text DID
  load the reader's Stack collapsed to the top bar's height, clipping
  the chapter to a ~100 px black strip (the top bar was its only
  non-positioned child; now pinned) and the chapter opens with ~2.5
  blank lines above the first word. A `novel`-typed series
  now always resolves to the text reader, the novel drawer offers only
  auto/novel, and a text-less chapter that DOES have page images
  (duckki renders some novels as images) hands over to the image
  reader. (2) **pengi/duckki chapters open again** — their reader pages
  are client-rendered Nuxt shells, so the raw HTML the adapters fetched
  carried no images/prose and every chapter failed "no reader content";
  the adapters now fall back to the WebView's rendered DOM (challenge
  cleared, content settled, then `outerHTML`). Verified on-device:
  33 page images + a real WebP per comic, pengi novel text 9.8 KB,
  duckki image-novel pages. (3) **Bookstore cards show the FREE chapter
  amount**, not the site's locked-inclusive total — coin-shop cards
  materialize a detail in the background (bounded, memoized) and the
  card prefers the stored per-source free count. (4) v1.9.0's
  debug-only per-request network logging (every image included) was
  removed — it made the debug build feel laggy. 555 tests green,
  analyze clean.

- 2026-12-04 — Release: v1.9.0 — version 1.9.0+33. Feature release on top
  of v1.8.1: a **Webtoon tab** (webtoons.com/th — free Originals +
  Canvas, own feed/search/genre scope), a **Bookstore tab** (six Thai
  coin-shop platforms — kairew, readtoon, pengi, duckki, readrealm,
  chaply — with locked/coin chapters always dropped and never requested),
  the Browse filter-sheet rework (lazy tag cloud + tag search,
  multi-select Type, hide-18+/hide-AI, "… 18+ / … AI" type chips),
  Nekopost `/novel` + `/ai_project` coverage, a cover→detail Hero
  transition, and a one-file JSON backup/restore for the library +
  reading state. Supporting fixes: `SessionCookies` (kairew episode
  images, readtoon's 18+ catalog), the WAF ladder's JSON-API rules
  (empty-204 challenge detection, same-origin in-page fetch, post-solve
  cronet re-fetch). db v16, 27 sources, 551 tests green, analyze clean.

- 2026-12-03 — Fix: WAF ladder for JSON APIs (found by the on-device
  pass). duckki's Cloudflare answers a challenged JSON POST with an
  **empty 204**, which read as success and surfaced as "non-JSON
  response". An empty 204 on a POST is now challenge-shaped on every
  lane (dio, cronet, webview); on the WebView tier a JSON POST runs as a
  same-origin `fetch()` inside the cleared page (`WebviewGate
  .postJsonInPage` — the site's own client shape, and the only one that
  works once `cf_clearance` is bound to the solving engine), with the
  form-navigation tier kept for form POSTs; after a solve, GET bytes are
  re-fetched through cronet with the fresh clearance so a JSON API's
  WebView "document" never reaches a parser. All seven new sources now
  connect on the emulator; per-source results and the debug-only
  lane/body-shape logs are recorded in `Docs/Reseach/STATE.md`.

- 2026-12-03 — Feature: Bookstore tab. Six Thai coin-shop platforms in one
  drawer tab (`BrowseScope.bookstore`, db v16): kairew, readtoon, pengi,
  duckki, readrealm, chaply — webtoons and novels, normal + 18+ side by
  side. **Free chapters only**: every adapter drops locked (coin) episodes
  from the chapter list and never requests one. Each site's own update
  order feeds the tab; adult titles carry the 18+ marker ("Manhwa 18+" /
  "Novel 18+" chips, hide-18+ filter), and the yaoi filter now covers
  Bookstore as well (same Settings switch). Supporting changes:
  `SessionCookies` — a narrow per-site anonymous cookie store inside
  `SafeHttp` (kairew's episode images require the session pair its reader
  page sets; readtoon's 18+ catalog requires the guest age cookie); the
  cronet lane now encodes a JSON POST body instead of silently dropping
  it; the Bookstore feed interleaves the sources round-robin and lets an
  undated card (kairew lists no timestamps) sort inside its own round
  instead of sinking under every dated card (ordering only — no date is
  shown for it); the six sites' image CDNs are image-class. readaivel is
  not included: its reader is gated by a Cloudflare Turnstile session.

- 2026-12-03 — Feature: Webtoon tab. webtoons.com/th gets its own drawer
  tab (`BrowseScope.webtoon`, db v15 seeds the `webtoon` source). The feed
  is the site's own update order — the day's Originals schedule plus the
  Canvas update list — with the popular toggle switching to the site's
  MANA sort; search covers the Originals and Canvas catalogs, genre
  browsing uses the site's own genre index. Everything is free on the Thai
  section, so nothing is filtered; Canvas titles flagged by the site as
  unsuitable for children carry the 18+ marker (hide-18+ filter + "Manhwa
  18+" chip). The viewer image CDN only serves with a WEBTOON Referer
  (set) and now rides the image-class queue (`.pstatic.net`). Search from
  the Webtoon tab stays on that tab's own controller.

- 2026-12-03 — Feature: site adapters for the Webtoon and Bookstore tabs
  (written and tested, not yet reachable from the UI — the tabs land in
  the next commits). `webtoon` (webtoons.com/th), `kairew`, `readtoon`,
  `pengi` + `duckki` (one Nuxt adapter, two configs), `readrealm`,
  `chaply`. Every coin-shop adapter keeps FREE chapters only and never
  requests a locked one; each marks its adult titles so the hide-18+
  filter and the "… 18+" type chips work there too. 120 adapter tests on
  captured pages/API answers.

- 2026-12-03 — Feature: backup file (export/import). Settings → สำรองและ
  กู้คืนข้อมูล writes ONE small JSON text file with the library, the
  favorite ladder, categories, tags, every chapter that has reading
  progress or history, and all settings — no images, no page lists (covers
  and pages download again from the sites after an import). Import MERGES
  into another phone and never deletes: series by `title_norm`, source
  links and chapters restored as stale rows so the next open refreshes
  them, read progress already on the device always wins, one transaction.
  The Android system document picker is reached through a tiny method
  channel in `MainActivity.kt` — no new dependency, no storage permission.
  Tests: codec round trip and rejections, phone A → file → phone B, merge
  idempotency, unknown sources skipped, the export flow with a mocked
  picker.

- 2026-12-03 — Feature: cover → detail transition. Tapping a cover in the
  Library grid/list — or on a Browse card of a series already in the
  database — now flies the cover into the detail page instead of only
  sliding the page in (`ui/cover_hero.dart`). The flight needs a Hero in
  the detail's first frame, which is its loading skeleton, so every cover
  rendered from a blob file remembers its path and the skeleton paints it
  inside the Hero until the real cover takes over. Invariants pinned by
  tests: the shell wraps every tab in `HeroMode(enabled: visible)` because
  Flutter's hero collector skips disabled HeroModes but not offstage
  widgets (visited tabs stay mounted — one series can be in Library AND
  Browse), and the Browse list hands the tag to the first card per series
  only (one tag per route). Placeholders never fly; "remove animations"
  disables the flight. 404 tests green, analyze clean.

- 2026-12-03 — Docs: site research archive `Docs/Reseach/` + the batch
  plan (PLAN_NOTES "2026-12-03"). Live-probe specs for the Webtoon tab
  (webtoons.com/th) and the seven Bookstore sites (kairew, readtoon,
  readaivel, pengi, readrealm, duckki, chaply) plus a nekopost feed note,
  the research briefs, the probe scripts and the raw captures (packed).
  Every spec records the free-vs-locked marker, the adult marker and the
  reader path; readaivel's reader needs a Turnstile-gated session (open
  question), readtoon's pages are client-side AES-encrypted.

- 2026-12-03 — Fix: nekopost AI/novel feed + Browse filter sheet. (1)
  Nekopost `/novel` and `/ai_project` now reach the feed: `project/latest`
  excludes AI projects entirely (0 of 50 AI novels / 0 of 8 AI comics
  there — they only ever came through search, which is why AI comics
  looked fine), and the type `n` novels were never requested. `latest()`
  merges m + f + n with `project/list/ai` (comics `cm` + novels `fn`,
  `MAJOR_AI`), deduplicated by pid; detail flags `flgMature` / `aiLevel`
  become stored `18+` / `AI` tags. (2) The Browse filter sheet opened
  laggy — it built a `FilterChip` per stored tag inside a non-lazy `Wrap`
  (hundreds at once). With many tags the sheet now splits into a scrolling
  header and a fixed tag pane whose cloud is built lazily row by row, with
  a search field that lives outside the scroll views (focusing a field
  inside one scrolls its results away). (3) Type is multi-select
  (`BrowseFilters.types`), and "hide 18+" / "hide AI" checkboxes (default
  off) sit above Status. (4) A title that the listing or a stored tag
  marks adult/AI shows "… 18+" / "… AI" on its type chip
  (`SourceSeries.isAdult` / `isAi`, `SearchGroup.isAdult` / `isAi`).
  403 tests green, analyze clean.

- 2026-12-01 — Release: v1.8.1 — version 1.8.1+32. Bug-fix release on top
  of v1.8.0: Manghaha (18+ tab) covers now read the lazy `data-src` (no
  more grey "HIT-MANGA" posters), History covers repair themselves from the
  series' stored source links instead of staying blank after an LRU
  eviction, and the reader drawer's page slider can jump to any page (exact
  full-strip extent + instant seeks — no more clamping around page 10 or
  queuing pages 1-39 ahead of a far jump). 394 tests green, analyze clean.

- 2026-12-01 — Fix: three user-reported bugs from v1.8.0. (1) Manghaha
  (18+ tab) lazy tiles carried the theme's grey "HIT-MANGA" dummy poster in
  `src` and the real cover in `data-src`; the parser read only `src`, so
  feed/search covers stayed placeholders — both tile and detail parsing now
  prefer `data-src`. (2) History covers were cache-only: a cover blob
  evicted by the LRU, or whose download failed when the series row was
  created, showed a placeholder forever — the timeline now repairs the
  cover from the series' stored source links and heals `series.cover_hash`
  (shared `coverCandidates` moved to the data layer). (3) The reader
  drawer's page slider could not jump far (page 6 → ~10 max): the webtoon
  strip's `ListView` estimated maxScrollExtent from the built children
  only, so far jumps clamped; a `SlotListDelegate` now reports the exact
  full-strip extent, and drawer seeks JUMP instead of animating (the
  250 ms animation promoted every intermediate page to the fetch queue —
  a page-1 → 40 seek queued 1-39 first; paged reader uses `jumpToPage`).
  394 tests green, analyze clean.

- 2026-11-30 — Release: v1.8.0 — version 1.8.0+31. Polish release on top
  of v1.7.3: lazy tabs (a cold start loads only the visible feed — was
  ~20 sites at once), pure-black launch screen + Android 12 splash,
  thumbnail decode caps, theme caching, deferred background work,
  title-merge caching, reader page-fetch priority (the page you land on
  after a fast scroll loads first), pull-to-refresh on Library/History/
  Offline, static skeletons, icon empty states, haptics, search-history
  remove/clear, chapter picker opens on the current chapter, reading
  position saved on picker jumps, paged-reader retry fix, Offline
  tab-index fix + delete-all confirm, "Start reading" label, drawer
  logo. 391 tests green, analyze clean.

- 2026-11-30 — Fix: Browse pull-to-refresh removed (user request — the
  header refresh button already covers it and the pull fired by accident
  while scrolling). Library/History/Offline keep theirs. 391 tests green,
  analyze clean.

- 2026-11-30 — Fix: reader page-fetch priority (user report). The page
  on screen now jumps to the front of the fetch queue — a fast scroll
  from page 1 to 40 used to load pages 1-39 first and make the landing
  page wait minutes; the queue was strict FIFO. Reading pages also
  outrank the downloads worker, and a chapter reopened at page N seeds
  prefetch around N instead of 0. 391 tests green, analyze clean.

- 2026-11-30 — Emulator pass of the polish batch (API 36): launch, drawer,
  lazy tabs, pull-to-refresh, empty states, search history, "Start
  reading", chapter picker, prefetch slider all confirmed on screen. One
  fix from it: the launch screen is pure black now — #121318 stepped to
  black on OLED themes at the first frame. 387 tests green, analyze
  clean.

- 2026-11-30 — Post-polish review pass (big model): cache janitor
  integrity pass keeps files of blobs written while it runs (snapshot
  miss falls back to the DB lookup); search overlay's recent-search list
  no longer blanks for a frame on every open (state-held list). 387
  tests green, analyze clean.

- 2026-11-30 — Polish: cold-start perf + UX batch (unreleased). Lazy
  tabs (only the visible feed fires at launch instead of all 20 sites),
  dark Android launch screen + Android 12 splash, parallel startup,
  thumbnail decode caps, theme caching, deferred background work,
  title-merge caching, pull-to-refresh on Browse/Library/History/
  Offline, static skeletons, icon empty states, haptics, search-history
  delete/clear, chapter picker opens on the current chapter, reading
  position saved on picker jumps, paged-reader Retry fix, Offline
  delete-all confirm + tab-index fix, "Start reading" label, drawer
  logo. 387 tests green, analyze clean. See PLAN_NOTES 2026-11-30 (2).

- 2026-11-30 — Release: v1.7.3 — version 1.7.3+30. One feature over
  v1.7.2: the fullscreen cover viewer — tap the detail page's title
  picture to open it fullscreen (pinch-zoom, double-tap zoom, tap to
  close), showing the sharpest available art. 381 tests green, analyze
  clean.

- 2026-11-30 — Fullscreen cover viewer on detail (user request: "make the
  title picture clickable, show fullscreen"). Tapping the hero cover opens
  a black fullscreen sheet: the cached blob shows instantly (offline
  included) while a background walk upgrades to the sharpest bytes
  (un-suffixed WP full-size original first, then the thumbnail, then
  sibling sites' covers — new shared `coverCandidates` helper, the grid
  thumbs keep their thumbnail-first order). Pinch-zoom to 4×,
  double-tap toggles 2.5× at the tap point, tap or ✕ closes. 381 tests
  green, analyze clean.

- 2026-11-07 — DoH fallback in the network door (user report: "can't
  connect to slow manga"). The site is up — True Internet's resolver
  answers NXDOMAIN for slow-manga.net while public DNS serves it fine,
  which killed every transport at DNS. SafeHttp now falls back to
  DoH (cloudflare-dns.com → dns.google, public-IPv4 A records only,
  cached, single-flight) when the system resolver fails, and connects
  by the DoH IP with TLS pinned to the real hostname. Verified
  end-to-end on the blocked network: slow-manga loads through the
  app's own stack; normal hosts and truly-dead hosts behave as before.
  379 tests green, analyze clean.

- 2026-11-07 — Release: v1.7.2 — version 1.7.2+29. One feature over
  v1.7.1: the DoH DNS fallback — Thai ISP resolver-level blocks (the
  slow-manga.net NXDOMAIN) no longer kill a source. 379 tests green,
  analyze clean.

- 2026-11-05 — Inu-Manga's pre-migration chapters read from Inu again:
  uploads before the theme's ts_reader migration ship NO script
  payload — plain img tags in the original #readerarea container — so
  pages() threw and the reader silently opened a sibling source's copy
  (user saw "จาก niceoppai" after switching the site to Inu). pages()
  fallback chain is now ts_reader → .reading-content → #readerarea
  (fixture from the live failing chapter pins 17 pages). 369 tests
  green, analyze clean.

- 2026-11-05 — Release: v1.7.1 — version 1.7.1+28. One fix over v1.7.0:
  Inu-Manga's pre-migration chapters (#readerarea layout) read from Inu
  instead of silently falling back to another site's copy. 369 tests
  green, analyze clean.

- 2026-11-04 — Post-v1.6.0 user reports. 1668manga old chapters read
  again: its page CDN (img.168toon.com) 403s any Referer-bearing request
  on the legacy /Manga/ paths, so 1668 page images now fetch
  referer-less (new Source.imageReferer + Madara noImageReferer config;
  empty referer strings never reach the wire). Searchless Doujin sites
  (HentaiThai, Miku-Doujin) return empty results instead of throwing —
  no more red "failed" dot on every Search 18+ query. Niceoppai search
  rides the full POST ladder: when Cloudflare challenges direct + cronet
  POSTs (it now challenges even a real Chrome fetch), the webview tier
  carries the form as a real WebView postUrl navigation
  (WebviewGate.postForm). 364 tests green, analyze clean.

- 2026-11-04 — Inu-Manga joins Search Mix (db v14, 20 sources): a
  standard Madara-ts site (Thai labels, plain inline ts_reader pages) —
  plain config + MIX scope, type pills manhwa/manga/manhua. Miku-Doujin
  search implemented via the theme's ajax POST
  (/controller/search/general/, keysearch=) — same card parser as the
  feed; HentaiThai search confirmed not implementable (Google CSE
  engine indexes nothing even in a real browser; the .com search page
  serves an invalid TLS certificate). 368 tests green, analyze clean.

- 2026-11-04 — Release: v1.7.0 — version 1.7.0+27. 1668manga old
  chapters read again (page CDN bans Referer-bearing requests),
  searchless Doujin sources go quiet instead of erroring, the search
  POST ladder gained a real WebView form-post tier, Inu-Manga joined
  Search Mix (db v14, 20 sources), and Miku-Doujin search works via
  the theme's ajax POST. 368 tests green, analyze clean.

- 2026-11-03 — Five new sources (db v13) + Library Mix scope step.
  manghaha.com joins Search 18+ (manhwa pills), niceoppai.net joins
  Search Mix (POST-only search → new SafeHttp.postForm + POST-capable
  cronet lane), oremanga.net / madoo-manga.com / 1668manga.com join the
  normal Search feed (madoo + 1668 are Madara ts configs; 1668's reader
  payload decodes from base64 CF scripts). Library's rightmost header
  cycle is now All → Normal Search → Search Mix → Search 18+ → All
  (mirrors the three browse universes). 356 tests green, analyze clean.

- 2026-11-03 — Release: v1.6.0 — version 1.6.0+26. Five new sources
  (manghaha → Search 18+, niceoppai → Search Mix, oremanga +
  madoo-manga + 1668manga → normal Search; db v13, 19 sources) and the
  Library scope cycle gained the Search Mix step. 356 tests green,
  analyze clean.

- 2026-11-01 — Post-v1.5.0 fixes: nekopost signed CDN + nano-manga
  chapters + Mix search + reader auto-detect symmetry. (1) Nekopost's
  CDN switched chapter images to short-lived signed `?verify=` URLs
  (2026-11-01) — chapters opened before the rollout "loaded forever"
  on cached dead links; expiring-URL sources now re-fetch the page
  list on every open (`Source.pageUrlsExpire`, downloads too), keeping
  disk-cache hashes by URL path. (2) nano-manga chapters arrive via
  POST `{seriesUrl}ajax/chapters/` (empty holder server-side) — detail
  auto-falls back to it; synopsis read from the Summary
  post-content_item; chapter dates from the `.chapter-release-date`
  title attribute. (3) Mix tab search now works (mangary
  `/latest?q=`, whytoon `/browse?q=`, server-rendered) with the yaoi
  filter applied. (4) Toonary type is always 'manhwa' (platform
  truth); a mix-source refresh CORRECTS a genre-derived 'manga'
  mis-type ("The Night After the Divorce"). (5) Reader auto-shape
  detection is symmetric: manga-typed chapters swap paged→webtoon on
  tall strips (avg h/w ≥ 2.2), manhwa-typed swap webtoon→paged on
  manga-shaped pages; explicit mode choices never overridden. 316
  tests green, analyze clean.

- 2026-11-01 (2) — nano-manga round 2 + one date palette. (1) All nano
  chapters dated: older rows carry "17/10/2026" span text (d/m/Y parser
  added to parseSiteDate); newest rows keep the relative title attr.
  (2) nano feed cards arrive DATED — the /manga/ archive tiles list
  each series' newest chapter + age, parsed straight onto the card (no
  more dateless scroll batches re-sorting after background enrichment).
  (3) Description backfill drains in rounds — scroll-batch cards past
  the per-round cap now get their intro in the same pass instead of
  waiting for a "next pass" that never saw them. (4) Browse/search card
  dates use the SAME user-tuned theme hue ladder as the detail chapter
  list (ui/date_age_color.dart). 318 tests green, analyze clean.

- 2026-11-01 (3) — scroll-load regressions (v1.5.0 progressive feed).
  (1) Scrolling any feed no longer deletes the previous page's titles —
  the progressive-paint callback rode every fetch and scroll loads'
  partial emission replaced the whole list (worst on single-site
  selection). (2) Scrolled-in cards now display their fetched
  introduction — enrichment updated the batch objects, not the merged
  copies the list shows. (3) db v12: nano-manga chapter lists ingested
  before the date parsers re-fetch on next open — every chapter no
  longer reads ไม่ระบุวันที่. 321 tests green, analyze clean.

- 2026-11-01 (4) — instant intros + bulk hydration + nano accent. (1)
  Feed partials are hydrated from the DB BEFORE painting — fast sites'
  cards show their cached intro immediately instead of waiting for the
  slowest site (user report). (2) Card hydration is bulk SQL (4
  round-trips vs ~5-per-card, the 1-3 s pre-paint stall). (3) Nano-Manga
  site color changed pink → taupe-brown (was indistinguishable from
  Slow-Manga's red on cards and Dark-Manga's orange on the detail page).
  321 tests green, analyze clean.

- 2026-11-01 — Release: v1.5.1 — version 1.5.1+24. Nekopost signed-CDN
  fix (expiring page URLs re-fetched per open), nano-manga ajax chapter
  lists + full dates + intros, Search Mix tab search (yaoi-filtered),
  Toonary type=manhwa + correction of mis-typed series, symmetric reader
  auto-detect, scroll-feed fixes (previous pages kept, intros hydrate
  instantly via bulk SQL), nano accent color, site-sheet type pills.
  321 tests green, analyze clean.

- 2026-11-01 — Release: v1.5.2 — version 1.5.2+25. Scoped-tab search
  fix: the search overlay still hardcoded the pre-Mix tab order, so
  searching on Search Mix did nothing visible and Search 18+ bounced to
  the main tab; searches now run on the tab's own controller (mix/adult
  scope mapping extracted + unit-tested). 322 tests green, analyze
  clean.

- 2026-10-28 — Fixes: two site rebuilds + intro UX. (1) Nekopost
  chapter opens failed site-wide — the site rebuilt onto a SvelteKit
  frontend and cinfo moved to /api/handler/cinfo (old path 404s);
  fixed + pageItem's pageName may now be a full URL (preferred, mirrors
  the site's own reader). (2) miku-doujin feed was stuck on the first
  screen — the theme's pagination param changed ?paged= → ?page= (old
  param re-serves page 1); genre paths moved /category/ → /genre/ and
  a latent double-decode crash on Thai genre terms fixed. (3) The
  expanded Introduction panel now collapses when tapped anywhere, not
  just via the toggle. On-device verified (nekopost chapter renders,
  miku feed pages past 1+2 text-only, intro tap-collapse); 292 tests
  green, analyze clean.

- 2026-10-28 — Release: v1.4.5 — version 1.4.5+22. Site-rebuild fixes:
  nekopost chapters open again (cinfo → /api/handler/cinfo + full-URL
  pageName), miku-doujin feed pages past the first screen (?paged= →
  ?page=, /category/ → /genre/), introduction panel tap-to-collapse.
  292 tests green, analyze clean.

- 2026-10-28 (2) — Mix tab + nano-manga + seven UX fixes. (1) nano-manga
  joins the main feed (classic Madara). (2) New Search Mix drawer tab
  between Search and Doujin 18+: mangary + whytoon (same Toonary
  platform, one adapter), normal+18+ mixed catalogs with yaoi hidden by
  default (setting `mix_hide_yaoi`; yuri untouched; toondee excluded —
  client-only data). (3) Startup first feed paints progressively as
  each source lands (was waiting 10+ s for the slowest WAF-ladder host).
  (4) Detail read-state refreshes when the reader closes (route
  observer — drag-to-next sessions no longer leave stale dots).
  (5) History: one row per chapter by default + app-bar grouping toggle.
  (6) Library New chip counts only chapters ABOVE the highest read
  (68-chapter series with ch.66 done = 2 new). (7) Super favorite: 2nd
  heart tap pins to the top of the library (db v11). (8) Bilingual
  title merge + display (English + Thai shown together). (9) Reader
  auto-shape detection swaps to paged for manga-shaped pages. (10)
  Library toolbar source-scope cycle (all → normal → 18+). 302 tests
  green, analyze clean.

- 2026-10-28 — Release: v1.5.0 — version 1.5.0+23. Search Mix tab
  (mangary + whytoon, yaoi hidden by default), nano-manga source, db v11
  (14 sources + super favorite), progressive first feed, read-state
  route-observer refresh, history per-chapter default, library New chip
  above-highest-read, bilingual title merge, reader auto-shape swap,
  library scope cycle. 302 tests green, analyze clean.

- 2026-10-24 — Polish: the reader top bar's "จาก <source>" tail got a
  12 px gap before the book-icon button (user: sat too close), and the
  subtitle now flows as one line — "ตอนที่ 628 · จาก dark-manga" — with
  the source hugging the chapter text instead of pinning to the bar's
  right edge (loose Flexible: short label = adjacent, long label still
  ellipsizes the chapter first). Same day, user-approved.

- 2026-10-24 — Fixes: five-report round from the phone + emulator. (1)
  The system bars coming back after most chapter switches (MIUI only;
  confirmed fixed on-phone 2026-10-24):
  the readers now re-assert immersive when their entrance animation
  settles and once more ~900 ms later, and the outgoing reader's wakelock
  disable is handover-guarded — the window-flag churn at dispose was the
  likely re-show trigger; needs on-phone confirmation (MIUI does not
  reproduce on the emulator). (2) Sticky feed time anchors (db v10):
  fin/dark serve WP-cache copies whose "2 นาที" labels stayed frozen for
  10+ hours; the feed now remembers each series' latest-chapter + stamp,
  keeps aging an unchanged chapter from the first-seen moment, and only
  re-anchors when the chapter actually changes or the site corrects.
  (3) History rows could show manga A's art under manga B's title —
  recycled cover widgets kept the previous row's cached blob future;
  the hash guard now covers history, offline catalog, updates sheet,
  and the detail hero. (4) up-manga / dark-manga search re-enabled —
  the WAF ladder carries the challenged `?s=` endpoint, so search no
  longer shows those two as dead. (5) The reader top bar now leads its
  subtitle with the chapter number + name before "จาก <source>"
  (truncation keeps the source visible), and the browse search results
  got an X button to return to the latest feed. Also: boot-emu.bat now
  always cold-boots — a quick-boot snapshot corrupted guest GL and
  black-screened the app on the emulator. 287 tests green.- 2026-10-24 — Search cards show the intro text (เรื่องย่อ) now: the
  background backfill covers dated+covered cards that never got opened
  (bounded at 20 per pass), and when a series' primary site writes no
  synopsis the card borrows a sibling member's (go-manga-empty /
  bully-or-up-has-it, user ask). Emulator-verified on a fresh search.- 2026-10-24 — Release: v1.4.3 — version 1.4.3+20. The five-fix round
  as a patch release: MIUI bars re-assert after chapter switches,
  sticky feed time anchors (db v10), search-card intro text with
  sibling-synopsis fallback, Up/Dark-Manga search via the ladder, the
  search ✕ button, the "ตอนที่ N · จาก <source>" reader subtitle, and
  the cover-recycling guard — plus the review-pass catch (novel-reader
  wakelock leak) landed in the release commit itself. 290 tests green.- 2026-10-24 — Polish: dateless chapter rows are two-line height now
  and their title + read-dot sit vertically CENTERED in the row (user
  follow-up after the first fix left the title top-anchored). A missing
  date collapsed the ListTile to one line; the row now grows via
  symmetric content padding instead of a placeholder subtitle, so
  ListTile centers everything natively. Verified by exact row bounds
  from the UI dump: every chapter row is 168 px on the emulator, dated
  or not. 290 tests green.- 2026-10-24 — Polish (final form): dateless chapter rows say
  "ไม่ระบุวันที่" (No date) in the theme's outline color instead of
  collapsing to a short one-line row. Supersedes today's earlier
  invisible-placeholder and vertical-centering attempts at the user's
  direction — the visible placeholder keeps every row two-line and
  tells you WHY there is no date. 290 tests green, analyze clean.- 2026-10-24 — Chapter list dates are age-coded (user: "old to new
  need unique color"): under 24 h renders in the theme's primary
  accent, the current week in tertiary, then the default muted text,
  and months-old fades to a clearly DIMMER grey — all theme-defined,
  so it follows whatever OLED family is active. The "ไม่ระบุวันที่"
  placeholder shares the oldest bucket. Follow-up: the first cut used
  `outline` for the old bucket, which on the user's OLED theme is
  nearly identical to the weeks-old grey — the old bucket now dims
  `onSurfaceVariant` to 45 % instead, clearly distinct. Verified on the
  emulator across the four buckets in one list. 290 tests green,
  analyze clean.- 2026-10-24 — Date color ladder refined per user mapping: under a
  day is the raw theme accent (no lightening), then even hue steps —
  week / month / yellow at 3 months / orange at 3-6 months / deep
  orange to a year — and three distinct red variants for 1 year,
  2-3 years, and 3-4 years, greying out past 4 years. 290 tests
  green, analyze clean.- 2026-10-24 — Release: v1.4.4 — version 1.4.4+21. Chapter list
  polish: dateless rows say "ไม่ระบุวันที่" at full two-line height,
  and dates are age-coded on a hue ladder derived from the theme
  accent (under a day raw accent → week → month → yellow → orange →
  red variants through 4 years → grey). MIUI bars fix confirmed
  on-phone. 290 tests green, analyze clean.

- 2026-10-23 — Fix/UX: reader pull rework + two site-side breakages.
  (1) The Android status/navigation bars stayed hidden across chapter
  switches and webtoon↔paged mode flips (the outgoing reader's cleanup
  fired after the new reader's setup and un-hid them — all reader
  replacements now route through one handover path). (2) The
  pull-to-switch gesture is rebuilt to Webtoon style: the page slides
  with the finger past an edge, opening space for a growing-dot trail
  (small→large dots + faux-bold arrow) whose fill sweeps with the
  pull; dragging BACK at the top pulls the previous chapter with the
  same indicator; reversing the finger falls the progress back
  smoothly instead of vanishing; thresholds raised (420/400/300).
  (3) fin-manga covers: the site enabled WP Fastest Cache lazy-loading
  (covers moved to data-wpfc-original-src) — the parser reads it now.
  (4) dark-manga.com is behind the Cloudflare challenge as of today
  (same WAF family as the disabled doujin sources); it stays enabled —
  the feed degrades gracefully and auto-recovers if the site relents.
  254 tests green, analyze clean.

- 2026-10-23 — WAF ladder: blocked sites now load. Cloudflare blocks come
  in two shapes and each gets its tier: (1) TLS-fingerprint blocks
  (doujin-lc, miku-doujin — 403 for dart:io since v1) pass through a new
  **cronet tier** (embedded Chromium network stack — real Chrome TLS
  handshake at native speed; verified on-device: doujin-lc OK 2699 ms,
  miku OK 1166 ms; both stay seed-disabled). (2) Interactive challenges
  (dark-manga, whole site) are executed by a **webview tier**: a
  headless WebView auto-solves the managed challenge (verified: OK
  1008 ms, zero interaction) and byte traffic rides cronet with the
  relayed clearance cookies; if a site ever demands a human tap, a lock
  icon appears on the source row in Settings → visible verification
  dialog. Lanes are learned per host at runtime (direct → cronet →
  webview, fail-fast 10 min after exhaustion); all requests still go
  through SafeHttp's scheme/host validation, POSTs stay on the direct
  lane. Two new dependencies (justified in PLAN_NOTES): cronet_http
  1.10.0 + cronet-embedded 143.7445.0 (~8 MB/ABI), flutter_inappwebview
  6.2.0-beta.3 (pinned — 6.1.5 breaks Flutter 3.47's AGP). Default UA
  bumped Chrome/126 (2024) → Chrome/140. **db v9 re-enables every
  source** (user request: all sites open by default — the ladder made
  the two seed-disabled doujin sites reachable). 265 tests green (11
  new ladder tests), analyze clean.

- 2026-10-23 — Fix: hentaithai feed paging. The homepage is only a
  landing page — the real feed is the /page-<N> chain its "see all"
  button points at (descending page numbers, 24 threads each, probed
  live: /page-1814 = t51966..t51943). latest() now learns N once per
  session and walks down for page 2, 3, … (live-verified: four
  contiguous pages t51966→t51871); feed cards are a different markup
  family (a.col-6.col-md-3 + style-block cover) parsed alongside the
  old landing grid. The user-seen /prev-/next- links are per-thread JS
  navigation, not pagination. 266 tests green.

- 2026-10-23 — Release: v1.4.0 — version 1.4.0+17. Ships everything
  since v1.3.1: the WAF ladder (every Cloudflare-blocked source now
  loads; all 11 sources enabled by default, db v9), the Webtoon-style
  pull-to-switch rework + system-bars carry-over fix, fin-manga lazy
  covers, hentaithai feed paging (+ genre-browse union fix from the
  review pass), and the review-pass hardening of the WebView tier.
  267 tests green.

- 2026-10-23 — Fix: browse card dates frozen at the site's cache time.
  fin/up-manga cards stayed at "24 วินาที" for days (WP Fastest Cache +
  the Cloudflare edge serve the homepage ~a day old, and its relative
  grid labels were re-anchored at fetch time on every refresh, which
  also dodged the 6 h stale re-check and skewed the update-date search
  filter). Grid labels now anchor at the page's real generation time
  (`Last-Modified`, else `Date − Age`) via `SafeHttp.getHtmlPage` —
  true update times, homepage order untouched. Live-verified on
  fin-manga (frozen + freshly-regenerated copies). 276 tests green.

- 2026-10-23 — Release: v1.4.1 — version 1.4.1+18. The frozen-date fix
  as a patch release: browse/search card dates now anchor each site's
  relative grid labels at the page's real cache-generation time instead
  of fetch time, so fin/up-manga cards no longer sit at "4 วินาที" for
  days, the update-date filter is accurate again, and genuinely fresh
  drops (nekopost) rank on top as they should. Emulator-verified: card
  ages tick in real time across two screenshots and the newest chapter
  holds the top slot. 276 tests green.

- 2026-10-23 — UX: paged-reader (หน้าต่อหน้า) pull polish. The dot-trail
  indicator was pinned to the opposite side from where the page slide
  opens space (it drew over the artwork instead of the black gap) — it
  now sits on the side the next/prev chapter comes from, in both LTR
  and RTL. The paged arm threshold was tuned against the shipped build
  (400 → 200 → 160 px): overscroll deltas are friction-damped, so the
  old values needed far too much finger travel, and with the slide +
  visible trail a shallow arm is safe. Same-session follow-up: the
  webtoon (420 → 200) and novel (300 → 200) readers also lowered, and
  the v1.4.2 asset was REPLACED in place (same tag, same versionCode
  19 — users who installed an earlier v1.4.2 build must
  uninstall/reinstall; nobody outside the author had it yet). 276
  tests green.

- 2026-10-23 — Release: v1.4.2 — version 1.4.2+19. The paged-reader
  pull polish as a patch release: the drag-to-switch dot-trail
  indicator now sits in the space the page slide opens (the side the
  next/prev chapter comes from) instead of drawing over the artwork,
  and the arm threshold tuned down against the shipped build — 160 px
  in the paged (side-slide) reader, 200 px in webtoon and novel — so
  a normal-length swipe is enough. Asset replaced in place after the
  follow-ups. 276
  tests green.

- 2026-10-22 — Browse card date freshness (user report: site tiles said
  "16 ชั่วโมงที่แล้ว" while app cards showed 3–6 days, slow-manga feed).
  Two root causes fixed: (1) the card stamp let the DB-enriched date win
  unconditionally, shadowing a fresh nekopost listing stamp — now the
  FRESHEST of DB + listing stamps wins; (2) the persisted date froze at
  the first materialization forever, and nothing ever re-checked the site
  (ensureSeries skips the detail fetch once the (source,url) link
  exists). The background materialize pass now also re-checks cards whose
  date is older than 6 h (attempt memoized per URL with a timestamp, so
  pagination re-presents stay free) via a new SeriesRepo.refreshDetail
  that always fetches and re-stamps chapters/link/metadata through the
  existing identity rules; cross-probe stays an incomplete-card-only
  extra. Also: scripts/boot-emu.bat (windowed emulator starter). 235
  tests green.

- 2026-10-22 — Card date precision (follow-up to the freshness fix; emu
  verified: slow-manga cards now read "16 ชั่วโมงที่แล้ว" exactly where
  the site's grid says 16 hours, order included). ts chapterdates are
  DATE-ONLY ("ตุลาคม 21, 2026" — probed live: all 364 rows carry no clock
  time), and the old parser anchored them at UTC midnight = 07:00 Thai,
  overstating every fresh chapter by ~13 h ("1 วันที่แล้ว" for a 16 h-old
  chapter). parseSiteDate now (a) parses RELATIVE stamps
  ("16 ชั่วโมงที่แล้ว" / "3 days ago" — previously → null stamp) and
  (b) anchors date-only strings at local 20:00 (Thai scanlation drops
  cluster in the evening; the site's own 16 h grid label back-solves to
  ≈19:16 posting). Known bound: morning drops may understate by up to
  ~12 h — they stay in the hours bucket. 236 tests green.

- 2026-10-22 — Feed leads with the homepage recent grid (user reports:
  wrong ORDER on up/dark/fin/bully + wrong dates on go/dark/up —
  order+dates the user cross-checks against the site's own grid). Root
  discovery: ts chapterdates are date-only AND rendered in a lagging site
  timezone, so NO fixed anchor can be right on all sites (go-manga's
  6-hour chapter reads Oct 21, dark-manga's 2-minute chapter reads
  today). But every ts homepage renders the recent-updates grid
  SERVER-SIDE with live relative labels (.chfiv .fivtime pills on
  go/dark/fin/up, .epxdate on slow-manga). New Source.recentStamps()
  harvests them; MadaraSource.latest() page 1 now injects grid entries
  first (the site's own update order), appends the archive tail deduped,
  and chapter-linked grids (slow-manga) borrow the precise stamps onto
  their archive tiles by title. parseRelativeStamp parses bare labels
  ("6 ชั่วโมง", "2 นาที", "38 วินาที ที่แล้ว" — seconds included). The
  stale re-check prefers a grid hit (writes the link stamp, skips the
  detail fetch). Emu verified: go-manga feed = the site's grid order with
  matching hour stamps; dark-manga Reincarnator's Stream reads
  "2 นาทีที่แล้ว" — identical to the site. Bully (custom engine) grid
  support deferred. 241 tests green.

- 2026-10-22 — Browse card intro fills the empty space under the chip row
  (user request: short-title cards showed a dead gap next to the cover).
  The card now renders the series description below the chips, truncated
  to two lines with an ellipsis. New SearchGroup.dbDescription field,
  filled from the materialized series row in the browse enrichment pass
  (and the offline catalog), carried across group rebuilds like the other
  DB-enriched fields. Listing-only series have no description yet — it
  appears once the row is materialized (detail fetch). 242 tests green.

- 2026-10-22 — Browse card polish (user feedback on the intro cards):
  (1) COMPACT site chips — the generic "Manga" word is dropped from the
  chip label ("Slow Manga" → "Slow", "Go-Manga" → "Go", "Bully Manga" →
  "Bully"; brands without it keep their name) and the chip padding
  tightened, so 3 merged sites fit on ONE chip line and 5 on two, instead
  of three chip lines pushing the intro out of the card; the full site
  name still shows in the site sheet and on the detail screen. (2) The
  intro now takes AS MANY LINES AS FIT beside the 128 px cover — the
  budget is measured (title's real line count via TextPainter + the rows
  the chip labels wrap into), never fewer than 2 and never more than 4,
  then truncated with an ellipsis. 243 tests green.

- 2026-10-22 — Release: v1.3.0 — version 1.3.0+15. The browse feed finally
  matches the websites: page 1 is built from each site's own
  recent-updates grid (the site's own order + its live "x minutes ago"
  labels), card dates are re-checked every 6 h instead of freezing at the
  first read (a grid-listed card refreshes without any extra request),
  and the cards fill their leftover space with the series intro (2–4
  measured lines, ellipsized) under compact site chips. Ships the v1.2.10
  reader gestures too (real per-chapter crop lock, website-style pinch
  zoom, paged-slide freeze). 243 tests green.

- 2026-10-22 — Docs: full audit against the code (not just a version bump).
  Fixed the facts the docs got wrong: the main feed has 7 live sources (not
  9 — the other 2 live on the Doujin page), the app requires Android 7.0
  / API 24 (not 6.0 / API 23), ARCHITECTURE no longer says "five manga
  websites" and its DB table now lists blob_urls + page_bands, BUILD.md is
  retitled "Star Codex" and gained the release-signing + two-place version
  bump rules, HOW_TO_RUN gained the emulator boot scripts and fin-manga in
  the smoke test, QA-ON-DEVICE no longer links a non-existent shots folder
  (and is marked as the historical v1.0.0-era log), and 2 broken
  ../CHANGELOG.md links in the Plan folder now resolve. Added two new
  docs: Docs/SOURCES.md (per-site reference — adapter, markup quirks,
  which sites support the grid feed, which are Cloudflare-blocked) and
  Docs/RELEASING.md (the release runbook: bump → build → verify the
  signature → publish → clean up). Live-probed every homepage while
  auditing: the grid has a THIRD family (ntr-manga's own ntr-upd-grid
  markup, which the Madara parser does not read yet — recorded as a
  follow-up). Repaired 3 stray cp1252 bytes that made PLAN_NOTES.md
  invalid UTF-8 (sequence-aware replacement — a blind byte replace
  corrupts the Thai sections). 243 tests green, analyze clean.

- 2026-10-22 — Fix: three user-reported bugs (chapter state, reader chrome,
  hentaithai detail). (1) The chapter-state circle now sits in FRONT of
  "ตอนที่ N" and shows three states — unread (hollow ring), on reading
  (solid dot), read (solid dot + check). Opening a chapter and reading it
  for 2–3 s marks it "on reading"; finishing it (or pulling to the next
  chapter, which also marks the previous one read) marks it "read". Both
  colors are theme-derived, and the "on reading" color is always distinct
  from the "read" color (probed against all 25 themes). The dot is 10 px —
  the size of the websites' own indicator — and the check sits inside it.
  (2) The reader header now STAYS hidden when you pull to the next
  chapter: a chapter switch builds a fresh reader screen, so the hidden
  state is passed along instead of resetting. (3) hentaithai.com serves
  its pages under two CDN layouts (/thai/… and /image/…); the parser
  only accepted the first, so threads served under /image/ failed with
  "can't load the detail page". Both layouts are parsed now, and the
  non-content images are still filtered out. 253 tests green.

- 2026-10-22 — Release: v1.3.1 — version 1.3.1+16. Ships the three bug
  fixes above (chapter read-state indicator, reader chrome carry-over,
  hentaithai /image/ detail pages) plus the smaller indicator size the
  user asked for. 253 tests green.

- 2026-10-21 — Release: v1.2.7 — version 1.2.7+11. Ships everything since
  v1.2.6 for real-phone testing: the paged reader (หน้าต่อหน้า) swipe
  decode cap (min(source, 2× screen) — full-res decodes raced every
  swipe), the back-from-reader "warpy" layout shift fix (system bars
  restore at pop start, not after the transition), the series-detail
  skeleton loading state, and the first-read scroll-freeze fixes (page
  hashing off the UI isolate, band slicing off Android's main thread).
  223 tests green.

- 2026-10-21 — Release: v1.2.10 — version 1.2.10+14. Ships the gesture
  rework: the webtoon crop is a real lock (no drag — sliders/auto-detect
  only), webtoon pinch is a website-style transient view zoom anchored
  to your fingers (no shaking, one-finger pan while zoomed, pinch back
  to reset), and the paged reader never slides while zoomed or during a
  two-finger pinch. 233 tests green.

- 2026-10-21 — Crop lock + website-style pinch zoom (user feedback
  round on v1.2.9): (1) the crop is now a REAL lock — the horizontal
  drag/pan gestures were removed (they let the window wander into the
  black bars during reading); selection = drawer sliders + auto-detect.
  Emulator-verified: a hard 650px horizontal swipe changed ZERO pixels
  of the cropped page. (2) Webtoon pinch zoom is completely reworked —
  the old pinch re-laid-out the whole strip (vertical shaking, anchored
  top-left); it is now a transient website-style VIEW zoom: a paint
  transform over the list, anchored to your fingers (content under the
  pinch start focal stays under it), clamped so the screen is always
  covered, one finger pans while zoomed, pinch back in to reset. No
  persistence — the per-chapter crop keeps its own saved zoom.
  (3) Paged reader (หน้าต่อหน้า): the page no longer slides while the
  image is zoomed (PageView freezes; the zoomed image pans in its
  slot), and a two-finger hold never flips the page. ViewZoom math unit
  tested (focal anchoring, clamping, reset); 233 tests green.

- 2026-10-21 — Release: v1.2.9 — version 1.2.9+13. Fixes v1.2.8's
  broken screen crop (all-black screen whenever the crop applied):
  the crop window's OverflowBox sized itself infinite under the
  scroll list's unbounded constraints and painted nothing — now uses
  OverflowBoxFit.deferToChild. Emulator-verified: crop, pinch zoom,
  drawer zoom, and drag-to-select all render correctly on the
  letterboxed dark-manga ch.96. 228 tests green.

- 2026-10-21 — Release: v1.2.8 — version 1.2.8+12. Ships the webtoon
  per-chapter screen crop: pinch to zoom, drag horizontally (one or two
  fingers) to select where to crop, locked to vertical scrolling while
  reading; auto-detect one-tap for letterboxed chapters; drawer sliders
  for fine control; persisted per chapter (normal chapters unaffected).
  228 tests green.

- 2026-10-21 — Manual crop selection (user feedback: auto-detect alone
  was "weird" — they want to pick the crop themselves): with a crop
  active, a clearly-horizontal ONE-finger drag slides the window left/
  right (the vertical ListView rejects exactly those gestures, so
  scrolling is untouched), and two-finger focal drift pans the window
  alongside the pinch zoom — content follows the fingers. Intent guard:
  the one-finger path only engages past 18px with 1.5× horizontal
  dominance. Drawer hint rewritten to teach the gestures; auto-detect
  stays as a one-tap convenience. Persist still lands once per gesture.
  228 tests green.

- 2026-10-21 — Webtoon screen crop + pinch zoom (user request, the
  letterboxed dark-manga ch.96 case): the webtoon reader now supports a
  per-CHAPTER crop — slots render zoom× wider than the screen and the
  reader shows one fixed horizontal window, so horizontal movement is
  inherently locked (scroll up/down only). Two-finger pinch zooms the
  strip (raw-pointer Listener — never enters the gesture arena, so
  single-finger scrolling is untouched; scrolling freezes for the pinch
  duration). The right drawer gains a "ครอปหน้าจอ (ตอนนี้เท่านั้น)"
  section: zoom + horizontal-position sliders, reset, and AUTO-DETECT —
  a column-luminance profile of the first page finds the artwork window
  between the black bars (measured: bar columns ≤5 luminance, artwork
  ≥138, threshold 40 ignores watermarks) and snaps the crop to it
  (≈1.7× centered for the sashimi-knife pages). Persisted per chapter
  via reader_crop_ch<id> — normal chapters stay full-width. Zoom
  changes rescale slot heights and re-anchor the scroll offset so the
  artwork under you stays put. 228 tests green.

- 2026-10-21 — v1.2.7 real-phone verdict: scrolling is smooth (webtoon
  first-read included) — the reading-smoothness line of work is closed;
  the deferred blur-up/two-stage decode lever stays documented in
  PLAN_NOTES but is not needed.

- 2026-10-21 — Docs refresh after v1.2.7: AGENTS.md (v1.2.7, migrations
  v2–v8 pointer incl. reader/UI-thread rules), HANDOFF.md (status block,
  release recipe now matches practice — gh release create makes the tag),
  README.md (v1.2.7 links/status, band-slicing + skeleton + threading
  features, 223 tests), ARCHITECTURE.md + Docs/README.md (schema v8,
  pipeline threading notes).

- 2026-10-21 — First-read scroll freezes fixed (user report: "first
  time reading a new chapter, scrolling stutters; fully loaded pages
  scroll smooth"): the load pipeline was stealing UI-thread time while
  pages resolved. Two causes, both off the hot threads now — (1) every
  downloaded page was SHA-256-hashed in pure Dart on the main isolate
  (tens of ms per multi-MB strip, several in flight with prefetch);
  buffers ≥256 KB now hash in a background isolate (band slices
  included); (2) the native band slicer ran decode+JPEG-compress of
  giant strips on Android's platform MAIN thread inside the
  MethodChannel handler (hundreds of ms hard freeze); it now runs on a
  worker thread and posts the reply back on the main looper. WebP
  compression was already on the plugin's native 8-thread pool. 223
  tests green.

- 2026-10-21 — Detail skeleton + back-navigation warp fix (user reports):
  the series detail page shows a shape-mirroring skeleton (hero row, action
  row, search row, chapter rows — same surfaceContainerHighest convention
  as the browse skeleton) instead of a bare spinner while loading; and the
  "warpy" pull-and-retract seen when returning from the reader was the
  system bars restoring in dispose() — AFTER the pop transition, so the
  revealed page's top inset shifted its whole layout. Both readers now
  restore at the exit transition's start (AnimationStatus.reverse hook;
  dispose only covers un-popped replacement exits), and the platform call
  is sent exactly once per exit. 222 tests green.

- 2026-10-21 — Release: v1.2.6 — version 1.2.6+10. Ships everything
  since v1.2.5: the merged เรียงลำดับ filter section (ยอดนิยม as a sort
  chip, server order shown through), fling-preserving scroll anchors
  (forcePixels instead of jumpTo), decode width capped at the source
  image width, exact band heights at build time, and per-frame batched
  height fix-ups. Cut for real-phone smoothness testing — the emulator
  shares the host's CPU/GPU and exaggerates jank. 220 tests green.

- 2026-10-21 — Paged reader (หน้าต่อหน้า) swipe lag (user report after
  v1.2.6's webtoon fixes landed: "manga mode on side slide a little
  laggy"): its slots never set cacheWidth, so every page decoded at
  FULL source resolution while PageView keeps ±1 neighbors built —
  three big decodes racing the swipe. Decode is now capped at 2×
  screen width (portrait pages are width-limited under BoxFit.contain
  and typically ≤1080 wide sources anyway; wide double-spreads are
  height-limited and zoomed, hence the 2× headroom) and never above
  the source's own width. Band-slice stacks in the paged reader get
  the same cap. 220 tests green.

- 2026-10-21 — Two more free webtoon-scroll wins (user: "still a bit
  laggy" on the emulator): (1) band slices of oversized pages now
  reserve their EXACT height from the stored dims — each band used to
  size itself only after decoding, so tall-strip chapters relayouted
  the whole stack below per band, repeatedly, mid-scroll; (2) height
  fix-ups are batched into one relayout + one anchor shift per frame —
  a first-read fling resolving several pages in the same frame used to
  trigger back-to-back full ListView relayouts. Decode-ahead via
  precacheImage was evaluated and REJECTED: ExtendedImage routes
  cacheWidth through its own ExtendedResizeImageProvider key class, so
  a framework-provider precache would double-decode instead of sharing
  the entry. 220 tests green.

- 2026-10-21 — Filter-sheet merge + webtoon fling smoothness (user
  round). The separate ลำดับฟีด section is GONE — ยอดนิยม now lives in
  the เรียงลำดับ chips (one ordering section; picking it re-fetches
  with the servers' popularity param and shows that order through with
  no client re-sort; persisted). Reader fling jank on manhwa chapters:
  height-correction anchors used jumpTo, which KILLS the ballistic
  fling — every late correction mid-scroll stopped the scroll dead;
  anchors now shift pixels via forcePixels and the fling continues.
  Also: decode cacheWidth is capped at the SOURCE image width (800px
  strips were being upscaled ~1.7× at decode for zero sharpness).
  220 tests green.

- 2026-10-21 — Release: v1.2.5 — version 1.2.5+9. Ships everything
  since v1.2.4: the black-void chapter fix (oversized webtoon strips
  now slice into GPU-safe bands — "A Villain's Will to Survive"
  ch.67/68), covers loading instantly from disk on every app start
  (blob_urls index, db v7), the ล่าสุด/ยอดนิยม feed ordering in the
  filter sheet, the offline browse fallback with recovery, hentaithai
  card dates, the slider-jump progress fix, and the offline-fallback
  race fix. 219 tests green.

- 2026-10-21 — Offline-fallback race fix (caught during on-device QA):
  the browse screen fires TWO overlapping feed fetches on mount, and the
  superseded one's failed fallback attempt fell through to a stale
  empty-state emission that clobbered the winner's offline catalog. The
  non-fallback emission now re-checks the fetch sequence after the
  fallback attempt.

- 2026-10-21 — Feature batch (user picks) + black-void chapter fix.
  READER BUG (user report: "A Villain's Will to Survive" slow-manga
  ch.67/68 blank dark, ch.69 fine): those pages are 800×25049 strips —
  beyond Android's max GPU texture size, so every decode rendered as a
  black void (ch.69's 14373px squeaked under the limit). New native
  band slicer (BitmapRegionDecoder via a star_codex/image_slice channel
  in MainActivity, no new dependency) cuts oversized pages into
  4096-px-tall JPEG bands; they persist in page_bands (db v8) keyed by
  the parent blob hash — sliced once, re-served from cache — and both
  the webtoon and paged readers render the bands stacked. SLIDER-JUMP:
  every chapter navigation now awaits its progress write first (the
  webtoon reader swapped routes before the completed row landed, so the
  chapter reopened from the top). POPULAR FEED: ล่าสุด/ยอดนิยม toggle on
  the latest feed (server-side order=popular on the madara family,
  persisted setting; the ล่าสุด/ยอดนิยม pair lives in the FILTER SHEET's
  ลำดับฟีด section, not as always-visible chips — user request
  2026-10-21; search ignores it — sites reject ordering there).
  HENTAITHAI DATES: the site exposes no <time> stamps anywhere; the
  upload date is embedded in the CDN image path (/thai/2026/2026-10-10/)
  and now lands on listing cards and the chapter stamp. OFFLINE
  BROWSE: when no source answers (airplane mode), the feed shows the
  visited-series catalog from the DB with an ออฟไลน์ banner instead of
  a blank page; recovery clears it. Per-series reader mode was verified
  ALREADY shipped (drawer writes reader_mode_<seriesId>). Batch
  download UI already shipped (download sheet: unread/next-10/all/
  range); OS-level background downloading (foreground service) is
  deferred pending on-device testing of a new dependency. 219 tests
  green.

- 2026-10-20 — Covers load from disk on warm starts (user report:
  "title pictures reload every time I open the app"). Root cause:
  fetchAndStore downloads a URL BEFORE its content-hash dedup can hit —
  reader pages are unaffected (their URL tables answer first), but
  covers had only a session memo, so every app start re-downloaded
  every cover just to discover the blob already existed. db v7 adds a
  blob_urls index (url → hash, dims, fetched_at); the pipeline's new
  fetchAndStoreIndexed answers from it with zero network, touches LRU,
  and self-heals when a blob was size-evicted (lookup misses →
  re-fetch → row updated). CoverCache and the detail-path series cover
  both use it; reader pages keep the plain path. orphanHashes (dead
  code, but kept consistent) now also preserves blob_urls-referenced
  blobs. 215 tests green.

- 2026-10-20 — Release: v1.2.4 — version 1.2.4+8. Ships everything since
  v1.2.3: webtoon scroll smoothness (500 MiB decoded-page cache, instant
  rebuilds both directions, pre-frame height anchoring, adaptive aspect
  estimates) and the fast parallel search-date backfill (all results
  dated, not just the first 30–40). 213 tests green.

- 2026-10-20 — Post-reader-smoothness review pass (big model): re-read
  the whole batch (reader memory cache, pre-frame anchor, adaptive
  aspect, parallel backfill). One real bug fixed — the observed-aspect
  running average double-counted pages (slot rebuilds re-fire
  onDimensions off the memoized resolve, so a page scrolled past N
  times weighed N×); now deduped per page index. Verified safe: the
  worker pool's next/budget counters are synchronous (no interleaving),
  initialData renders correctly for already-complete futures, jumpTo
  semantics during drags are unchanged from the old post-frame path.
  213 tests green.

- 2026-10-20 — Webtoon scroll smoothness + fast search dates (user
  reports: jerky shake while scrolling down — worst on fin-manga "I
  Will Protect My Tyrant Dad!" ch.1; scrolling UP re-loaded
  already-seen pages with a spinner; only the first 30–40 search
  results ever got dates). Reader: image cache raised 100→300 MiB (the
  default held only ~10 decoded webtoon pages, so scroll-up evicted and
  re-decoded them), the screen memoizes resolved pages per chapter and
  hands them to slots as initialData (a rebuilt slot renders its image
  on the first frame — no spinner), height corrections that shift
  content above the viewport now jump the offset BEFORE the relayout
  frame (no intermediate shifted frame while flinging), and
  unknown-height slots estimate from the chapter's observed average
  aspect instead of the flat 1.9× (fin-manga strips run much taller).
  Search: the date backfill runs 6 concurrent workers instead of one
  fetch per second. On-device: fling down/up render clean on the
  reported chapter; DB audit 210/215 series dated (hentaithai's 5
  stayed undated — its pages expose no parseable chapter stamps; to
  probe). 213 tests green.

- 2026-10-20 — Release: v1.2.3 — version 1.2.3+7. Ships everything since
  v1.2.2: the browse sort orders (latest/oldest update, most/fewest
  chapters — latest update by default) and the search-card date fix
  (newest-chapter stamps now reach every card, including the ts sources
  whose tiles carry no dates). 213 tests green.

- 2026-10-20 — Search cards show the newest-chapter date (user report:
  "Overgeared from up/go-manga shows no last update but every chapter
  has a date"). Three stacked causes: the date-backfill pass was capped
  (12 detail fetches per refresh, first 40 groups only) so most
  ts-source cards never got one; enrichment could attach a date only by
  TITLE-NORM lookup, which misses when the tile's Thai subtitle differs
  from the detail row's ("จ้าวนักสู้กระทันที" vs "จ้าวแห่งยุทธภัณฑ์",
  "(Remake)" stripped from the row norm); and merging the next
  infinite-scroll page rebuilt every group, WIPING whatever was
  attached. The backfill now covers every undated card (one persisted
  detail fetch each, paced by the per-host limiter; the cross-source
  probe keeps its 12 budget) and writes the row it already knows
  straight onto the card; merges carry the enrichment fields.
  On-device: both Overgeared cards now show เมื่อสักครู่ / 3 ปีที่แล้ว.
  213 tests green.

- 2026-10-20 — Release: v1.2.2 — version 1.2.2+6. Ships everything
  since v1.2.1: the site-sheet clipping fix (Bully Manga row visible
  and tappable again), the user-made Star Codex logo as the app icon +
  README header, and the browse sort orders (latest/oldest update,
  most/fewest chapters — latest update by default). 211 tests green.

- 2026-10-20 — Browse sort orders (user request): the filter sheet gains
  a เรียงลำดับ section — อัปเดตล่าสุด (default), อัปเดตเก่าสุด,
  ตอนมากสุด, ตอนน้อยสุด. The sort is stable (Dart's List.sort isn't)
  and groups with an unknown date/chapter count sink to the bottom in
  BOTH directions instead of faking a position; the merged feed re-sorts
  live, so later pages interleave by key rather than appending. Popular
  order was probed and left out honestly: the ts themes ignore ordering
  params on search (identical tile order with/without them) and no
  source exposes view counts. On-device: tapping ตอนมากสุด reorders the
  feed 1254→1196→1000→924→364 ตอน. 211 tests green.

- 2026-10-20 — App icon + README use the user-made Star Codex logo:
  README header shows the banner lockup; the launcher ships a
  rounded-square tile (no circle, no sharp corners) built by radially
  extending the emblem disc's own edge colors into the padding — no
  background-color seam (a flat sampled color had mismatched the logo's
  gradient, user caught it). Adaptive icon (API 26+) with the emblem at
  60% of the canvas — inside every launcher's safe zone, so no mask
  shape ever crops the wordmark (verified on the emulator's circle-mask
  launcher). Picture/ holds the banner, tile and emblem sources.

- 2026-10-20 — Site-sheet bottom clipping fixed (user report + visual
  QA on emulator): my 12 px list padding pushed the sheet's Column past
  the default bottom-sheet height budget — Flutter painted a
  "BOTTOM OVERFLOWED BY 12 PIXELS" band with the last row (Bully Manga)
  inside it, invisible and untappable. The sheet now opens
  isScrollControlled with a 0.75-screen max-height contract (same as the
  filter sheet), so headers + scrollable row list always fit; verified
  on the emulator that Bully renders fully, toggles (globe badge), and
  the filter resets cleanly. 206 tests green.

- 2026-10-19 — Release: v1.2.1 — version 1.2.1+5. Reader polish over
  v1.2.0: harder pull-to-continue with a live percentage that tracks
  sliding back, no black frame on page-by-page turns, and the webtoon
  scroll-up stuck/jump fix (anchored height corrections). Release-signed
  APK (StarCodex-1.2.1.apk) on GitHub Releases with English notes +
  SHA-256.

- 2026-10-19 — Webtoon scroll-up jank fixed (user report): scrolling up
  got stuck/jumpy because never-displayed pages above the viewport still
  held 1.9× height estimates; when scrolling back rebuilt them, their
  real decoded heights (often much taller) shifted all content below —
  worst after resuming mid-chapter. Height corrections are now
  ANCHORED: when a slot above the viewport resizes, the scroll offset
  shifts by the same delta (heightAnchorDelta, unit-tested) so the
  visible pages stay under the finger; decoded webtoon pages also stay
  in the memory cache (no placeholder re-decode flash on scroll-back).
  206 tests green.

- 2026-10-19 — Reader pull + paged flash + sheet padding (user QA
  round 5): drag-to-continue needs noticeably more force (thresholds
  170 px vertical / 160 px horizontal) and the pill now shows a live
  percentage that DROPS when you slide back (all three readers feed
  negative overscroll into the tracker); the paged reader's brief black
  frame on every page turn is gone (neighboring page stays built via
  allowImplicitScrolling + decoded pages stay in the memory cache
  instead of being dropped when their slot disposes); the site sheet's
  last row gets trailing padding so it no longer sits flush against the
  sheet edge. 205 tests green.

- 2026-10-19 — Docs: v1.2.0 refresh — README (doujin page, site
  selector rows, OLED family, 9-live-source tables, correct minSdk
  badge, v1.2.0 status), AGENTS/HANDOFF/Docs-README/ARCHITECTURE
  brought current (sources, drawer order, schema v6, 205 tests,
  release recipe with the About-string step), and the About dialog's
  hardcoded version bumped to 1.2.0 (release APK re-uploaded with it).

- 2026-10-19 — Release: v1.2.0 — version 1.2.0+4. Ships everything since
  v1.1.0: the Doujin (18+) page (NTR-Manga + HentaiThai live; doujin-lc
  and miku-doujin seed disabled behind their Cloudflare WAF), the
  site-filter race fix, the one-row-per-site selector with grounded
  type pills, the OLED theme family (white/red/orange/pink/green),
  instant reading-mode switching in the reader drawer, and paged-reader
  prefetch (no spinner on page turns). Release-signed APK
  (StarCodex-1.2.0.apk) published to GitHub Releases with English
  notes + SHA-256.

- 2026-10-19 — Post-doujin-QA review pass (big model): the live
  mode-switch raced SettingsController.set — the in-memory settings state
  publishes only AFTER its awaited DB write, so re-reading
  reader_mode_<id> right after the drawer tap could still see the old
  value and the swap silently no-ops; the three readers now pass the
  freshly chosen mode directly into the re-route instead of re-reading.
  Also verified: empty-page chapters throw before the paged reader's
  clamp (novel flipped to paged shows the error panel, no crash), db
  v6 migration end-state matches fresh seeds, and the CF marker strings
  can't false-positive on normal pages. 205 tests green.

- 2026-10-19 — Site-sheet + OLED themes (user feedback round 4): the
  "เว็บที่จะค้นหา" site selector is now one full-width row per site —
  selection circle on the left, colored identity dot + name, small
  mostly-carries type pills on the right (grounded in each site's own
  tile badges + the DB's detail types: nekopost มังงะ+นิยาย,
  go/up มังฮวา+มังฮวาจีน, slow มังฮวา+มังงะ, dark/fin/bully-lc-family
  มังฮวา(-จีน), one-shots มังงะ) — toggling only
  flips the circle so rows never resize (the old wrapped chips jumped
  around on select); list scrolls, capped at half the screen; long-press
  → genre browser kept. Theme picker gained an OLED family: Stardust
  Black's true-#000 background with white/red/orange/pink/green accents
  (reader surface stays black too). The type pill moved to a shared
  TypeChip (result cards + sheet rows). 205 tests green.

- 2026-10-19 — Doujin QA fix round (user emulator report): hentaithai
  never rendered because its REAL pages embed Cloudflare's benign
  challenge-platform JS-detect snippet and the challenge sniff
  false-positived on it — the sniff now lives in one shared helper
  (source_api.looksLikeCloudflarePage, all 5 adapters) that only reacts
  to actual challenge/block pages; miku-doujin + doujin-lc are
  confirmed Cloudflare fingerprint-blocked at the TLS layer (403 block
  page for Dart while every browser/curl probe passes — not fixable
  in-app), so they seed disabled via db v6 (migration re-disables,
  users can re-enable in Settings); miku's URL builder no longer emits
  a trailing "?" (empty queryParameters). Reader: flipping the reading
  mode in the drawer now swaps the open reader immediately (progress
  saved first, resumes at the same page) instead of only affecting the
  next chapter; the paged reader memoizes page futures + prefetches
  ahead like webtoon mode, so page turns and going back no longer
  flash a spinner. Doujin 18+ moved to second in the drawer (under
  ค้นหา; settings tab is now index 5). Materialization budget 8→12 so
  NTR's date-less tiles fill faster (their listing carries no dates at
  all — dates only exist on detail pages). 205 tests green.

- 2026-10-19 — Doujin (18+) page + 4 adult sources + site-filter race fix:
  ntr-manga.net (ts Madara config), doujin-lc.net (classic-Madara layout
  support: .page-item-detail / c-tabs-item__content rows, post-title
  detail, /doujin/ archive), miku-doujin.com + hentaithai.net (one-shot
  custom adapters — series page IS the reader); db v5 seeds all four;
  adult sources live ONLY on the new Doujin 18+ drawer destination
  (scoped controller, search from that page stays scoped); main
  browse/search/site-sheet exclude them entirely. Site-filter race: a
  stale in-flight fetch could overwrite a newer filter's results
  (select Bully → Done → feed flips back) — fetches now carry a
  sequence number and stale completions are dropped; the site sheet
  debounces rapid toggles into one refetch and flushes on
  Done/outside-tap. Fixture tests for every new parser (203 green).

- 2026-10-19 — Post-v1.2 review pass (big model): enrichment now also
  looks up the series row by the tile's Latin-only norm (solo bully
  cards with Thai-suffixed titles were missing their DB dates/covers);
  materialization re-enriches just the finished card instead of the whole
  list; history screen drops a dead computation in grouped mode. 193
  tests green.

- 2026-10-19 — Release: v1.1.0 — version 1.1.0+3, About string cleaned,
  release-signed APK (StarCodex-1.1.0.apk) published to GitHub Releases
  with English notes + SHA-256.

- 2026-10-19 — Feed completeness pass (on-device QA round with the user):
  background materialization — browse cards the listing alone left
  incomplete (no date or no renderable cover) get the open-card path run
  budgeted in the background (detail fetch → chapters/dates → cross-probe
  → persist), re-emitting progressively; enrichment now also surfaces a
  DB cover for cards whose every listing tile is dead/AVIF; probe
  matching gained a Latin-only retry so "English title + Thai subtitle"
  listings (bully/go) link to the same series; never-read library series
  now count every dated chapter as new (chip clears on first visit);
  library category dropdown fixed (flex 3:1 vs Spacer — "ทั้งหมด" was
  truncated to "ทั้…"); filter sheet 70% cap moved over the drag handle;
  duplicate site badges on merged cards deduped. Poison Master cover +
  date recovered live via bully/go links; "I'll Resign…" stays a
  placeholder (slow-manga's file is gone and no other source carries the
  title). 193 tests green.

- 2026-10-18 — On-device QA session + review pass: 4 QA fixes (riverpod
  DetailKey scope crash browse→detail, WebP pipeline no-op on 0-sized
  targets, webtoon auto-next unreachable end-window + parked-at-end
  poller, paged per-slot gesture keys), then review-pass fixes — tags FK
  (Android insertIgnore returns −1), nekopost live int pageNo/fileName
  payload casts, paged-reader fail-path error panel (Bug #7) + regression
  test. 167 tests green.

- 2026-10-18 — On-device QA completion: Bug #7 confirmed live (paged
  reader error panel + retry, both directions), library tab staleness
  after detail add/remove found + fixed (onLibraryChanged hook, test
  168), release journey + RAM 109 MB (indicative), low-impact emulator
  boot tooling. All phase 4-11 DoDs verified on emulator; verdicts in
  Docs/QA-ON-DEVICE.md.

- 2026-10-18 — v1.0.0 released: proper release-signing keystore baseline
  (cert CN=Star Codex, stored outside repo) + first GitHub Release APK.

- 2026-10-18 — v1.1.0 UX overhaul (user feedback batch): left navigation
  drawer replaces the bottom bar (hamburger on every tab header, edge-swipe
  opt-in setting, default off); global search overlay slides from the top
  right on every tab; 20 app themes (Monokai / Monokai Night / Monokai Dark
  Soda from CometStream + Nord/Dracula/Tokyo Night/Catppuccin/Gruvbox/Rosé
  Pine/Solarized/Sakura/…), 12 UI fonts (Prompt from Maki Launcher + Thai
  & Latin picks); detail page compacted (smaller hero, tags/status/sites in
  one chip row, collapsible เรื่องย่อ, heart=add-to-library, site switcher
  replaces chapter tabs, newest-first chapter default); download sheet gets
  a site picker + per-chapter upload stamps; browse cards redesigned (big
  cover + overlay chips + last-update stamps, DB-enriched status/tag
  filters); readers: all controls move to a right-hand drawer, 3 s
  auto-next countdown replaced by drag-past-the-end pull-to-continue with
  resistance + progress pill; novel background opacity setting; history now
  records the moment a chapter opens (not only on completion); Madara
  covers prefer data-src over lazy placeholders (fixes blank/mismatched
  covers); browse detail opens link ALL merged listing members; settings
  split Language/Appearance/Navigation/Library + numeric GB quota inputs
  (defaults 5 GB cache / 20 GB downloads, db v2 migration); About: date
  localized, plan note removed, GitHub button added; Library toolbar
  collapsible search + denser cards. 168 tests green, on-device QA pass.

- 2026-10-18 — Sources: fin-manga.com (same ts theme → Madara config,
  search live) + bully-manga.com (custom static engine → new dedicated
  adapter: /genres/all listings, /search?keyword=, JSON-LD detail,
  a.sh-ep chapter rows with relative-Thai stamps, IMAGE_MAP page arrays);
  db v3 seeds/migrates 7 sources. Fixture tests from live pages; 175 green.

- 2026-10-18 — Detail compaction round 2: เรื่องย่อ toggle moved into the
  hero under the genre chips (2-line truncated snippet, expands with a
  slide on tap); ค้นหาตอน + sort arrow now occupy the row it vacated, so
  the chapter list starts one full row higher.

- 2026-10-18 — Cover robustness: slow-manga AVIF uploads ("Poison Master
  of Sacheon Tang Clan") and 404 WP thumbnails ("I'll Resign…") can never
  render — parsers now skip .avif, CoverThumb walks a fallback chain
  (un-suffixed full-size original, then sibling sites' covers for merged
  cards/hero); Thai status string กำลังเข้า → กำลังแปล. 183 tests green.

- 2026-10-18 — v1.2 UX batch (user feedback round 3): site-select sheet
  stays open while toggling (Done button / outside tap closes it); filter
  sheet capped at 70% height + scrollable; browse refresh button; library
  category dropdown replaces the sliding chip row; library "New" chip is
  green, sorts to top, resets on detail-page visit (db v4
  library.last_seen_at); history collapses to one row per series with the
  read-chapter range (setting, default on); result card loses the globe +
  status chips, type chip leads the row with per-type colors; aged
  relative-date colors (green→grey) on cards + download rows (single-line
  "ตอน | อัปเดต"); nekopost latest/search now carry chapter counts and
  update stamps (SourceSeries.lastUpdatedMs); detail hero tag chips moved
  into the intro expansion, which always opens with the full title; font
  label "Prompt (Maki)" → "Prompt". 186 tests green.

- 2026-10-17 — Planning complete: Docs + Docs/Plan (16 documents), live site
  probes (4× Madara + nekopost), WebP compression benchmark (−58% measured).

- 2026-10-17 — Requirements update: app named **Star Codex**, GitHub repo
  linked (DotJumpDot/Star_Codex), History tab + Offline (truthful downloads)
  tab added, dual Thai/original titles, Manhwa/Manga/Manhua/Novel origin
  grouping, Introduction/genre/category merged from all sites, per-site
  browse filters, per-phase checklist commits + push policy.

- 2026-10-17 — Phase 0: toolchain installed — Flutter 3.47.7 stable at
  C:\tools\flutter (user PATH), Android SDK platform 36 + platform-tools,
  licenses accepted, `flutter doctor` fully green. Headless emulator AVD
  `StarCodex` (Pixel 7 / API 36) for automated UI verification.

- 2026-10-17 — Phase 1: scaffold — Flutter project `app/` (applicationId
  com.jamej.starcodex, minSdk 23, INTERNET permission, label "Star Codex"),
  all planned deps (see PLAN_NOTES for version pins), folder tree, Thai-first
  i18n helper + th/en bundles with key-parity test, M3 dark theme (Sarabun),
  5-tab shell (Browse/Library/History/Offline/Settings) with placeholder
  screens. `flutter analyze` clean, `flutter test` green (4 tests), shell
  verified on emulator.

- 2026-10-17 — Phase 2: database + settings — full v1 SQLite schema (17
  tables, FK cascade on, append-only migrations), 5-source seed + 11 default
  settings rows, 6 DAO files, Riverpod settings/language/theme persistence,
  main() opens DB before runApp. `flutter test` green (13 tests: schema,
  seed, unique-index, DAO round-trip, cascade delete), analyze clean,
  on-device launch verified (manga_reader.db created, no crashes).

- 2026-10-17 — Phase 3: network + sources — safe_http (scheme/host
  validation, per-hop redirect re-validation, 50 MB cap, retries w/
  Retry-After), per-host rate limiter (2/700 ms strict, 4/200 ms image
  CDNs), Cloudflare detection, Source interface + ts-theme adapter for all
  4 sites (theme drift discovered & recorded in Plan/05), chapter-number +
  Thai-date parsing, tool/verify_sources.dart — live-verified latest/search/
  detail/chapters/images on all 4 sites. 29 tests green, analyze clean,
  Dio only in safe_http (grep).

- 2026-10-17 — Phase 4: storage engine — BlobStore (content-addressed
  sha256 store, 2-char shards, tmp+rename atomic writes, integrity pass),
  ImagePipeline (magic-byte validation, dedup, WebP q80 via
  flutter_image_compress, GIF passthrough, maxWidth hook per S3),
  CacheJanitor (LRU 5 GiB default, never evicts pinned, pin recompute from
  done downloads, 100 GiB quota guard, 10 s-after-start + every-50-writes
  schedule). 36 tests green (dedup, LRU, pins, quota, integrity), analyze
  clean.

- 2026-10-17 — Phase 5: title merge + Browse UI — title_norm (bracket/noise
  stripping, Thai kept), Jaro-Winkler + Plan/07 matcher (exact/alt/fuzzy
  merge, 0.88–0.95 similar hint), BrowseRepo grouping (search + latest +
  genre, per-source failures never blank results), add-to-library with
  §3.2 cross-source probe, Browse screen (submit-only search + history,
  per-site chips with error dots, long-press genre browser via
  /manga/?genres=, filter sheet defaults OFF per L1, merged cards with
  source badges, covers via the pipeline, infinite scroll). 87 tests
  green, analyze clean. On-device: multi-source merges live (2- and
  3-source cards), filters + genre browsing verified via adb; fixed
  genre-href ArgumentError, unbounded DNS lookup, persisted language not
  applied at startup.

- 2026-10-17 — Phase 6: Series detail (Plan/09 + per-chapter chips
  addendum) — SeriesRepo (stale-tab 12h refresh, incremental L7 metadata
  union, §3.2 re-probe, shared upsertFromDetail now powering add-to-
  library AND browse-card open), detail screen (L5 dual titles, type/
  origin/status chips, source badges, collapsible description with source
  caption, tag chips → browse pre-filter), source tabs (07 §4 primary,
  green "N ตอน" banner on bigger tabs), chapter list (old→new default
  persisted per series, search-in-chapters, relative Thai dates,
  read/unread + downloaded marks), per-chapter colored source dots +
  "อ่านจากเว็บไหน" picker, long-press sheet (mark read/unread instant,
  download queue row), continue button (last read → first unread → ch 1),
  reader router + mode stubs. 105 tests green, analyze clean.

- 2026-10-17 — Phase 7: Webtoon reader (Plan/10) — ReaderRepo (page lists
  from DB, source fetch + persist, whole-chapter 07 §5 fallback chain,
  shared 2-slot TaskQueue), PageSlot (cached→instant, known-dims exact
  height / estimate 1.9×, retry slot), ReaderScreen (immersive + wakelock,
  scroll progress tracking via slot offsets at the 40% line, 500 ms
  throttled read_progress writes, completion at end-viewport, 3 s
  auto-next countdown with cancel, middle-60% chrome toggle, draggable
  progress bar, chapter picker sheet with per-number source dots, reader
  settings sheet: prefetch/keep-awake/auto-next), per-page source fallback
  with "จาก X" toast, adjacent-chapter resolution (same-source preferred).
  wakelock_plus added (rule 5 table). 116 tests green, analyze clean.

- 2026-10-17 — Phase 8 (part 1): Paged + Novel readers (Plan/11) —
  PagedReaderScreen (horizontal PageView, double-tap zoom/pan via
  ExtendedImage gesture with tap-gating on scale, left/right/middle tap
  zones with RTL swap, overscroll→next chapter), NovelReaderScreen
  (Sarabun paragraphs from chapter_text with indent, adjustable font
  14–30 / leading 1.4–2.2 / light-sepia-dark themes, scroll-fraction
  progress at ≥97% completes, end button + 1.5s dwell auto-next), shared
  reader settings sheet (per-series mode override persisted via
  reader_mode_<id>, RTL switch, novel extras), resolveReaderMode
  (override > type default), ReaderRepo.resolvePage shared page fallback
  + loadNovelText (chapter_text → source fetch → persist).

- 2026-10-17 — Phase 8 (part 2): Nekopost adapter (Plan/06) — live-probed
  all endpoints (detail2 serves novels too; chapter payloads are
  AES-256-CBC "Salted__" with passphrase AeyTest via /handler/cinfo),
  pure-Dart decryptor (EVP_BytesToKey + AES, no new deps), adapter with
  opaque project/chapter URLs, manga+novel latest merge, search surfacing
  novels (projectType f/n), HTML→paragraphs novel text with inline-media
  placeholder resolution, safe_http.postJson through the same
  validation/retry door, source registry now dispatches by adapter
  column. Fixture tests run the whole adapter offline; live
  verify_sources --source nekopost ALL OK (26 latest, Thai detail,
  26 decrypted pages, 5.9k-char novel chapter).

- 2026-10-17 — Phase 9: Library tab (category chips + smart tabs, Thai A–Z sort, quick filters, grid/list, multi-select with merge/split/delete) + History tab (day-grouped timeline from reading_history, tap-to-resume, clear-all) with a single reader-completion write path.

- 2026-10-17 — Phase 10: download sheet (unread/next10/all/range + estimates + quota), foreground queue worker (pause/resume/retry/backoff, Wi-Fi-only via connectivity_plus), truthful Offline tab (ready list = files on disk, queue section, storage header), updates checker + Library bell feed with mark-seen badge.

- 2026-10-17 — Phase 11: full Settings screen (language/theme, reader defaults, novel typography, storage with live readout + clear-unpinned, source switches/connection-test/reorder — all hot-applying), launcher icon + label, release APK builds clean. **v1.**
