# HANDOFF — read this first in a new conversation

> Last updated 2026-12-27 (v1.9.9 RELEASED — the Offline tab rework: a
> downloaded series opens its title; neutral ⋯ menu look; on top of
> v1.9.8's parallel downloads setting 1–10, queue delete, resume-all).
> Written originally
> 2026-10-17 when
> the folder was renamed `C:\Code\Manga_Reader` → `C:\Code\StarCodex`.

## Where things stand

- **v1.9.9 (2026-12-27, versionCode 42, 675 tests, analyze clean) —
  RELEASED.** The Offline tab rework + ⋯ menu look (commits `a1ffafa`,
  `d3bdd58`). A downloaded series OPENS ITS TITLE:
  `OfflineSeriesTile` (`offline_series_tile.dart`) is a card — rounded
  cover inside the detail `Hero`, title, original title, "N ตอน · X MB",
  ⋯ menu (open / pick chapters to delete / delete all) — and tapping it
  pushes `DetailScreen(seriesId:)`. Queue rows open their title too
  (`QueueSection.onTap`). Only the first 3 `queued` rows render; the rest
  sit behind "แสดงอีก N ตอนที่รอคิว". Header = storage card (used/quota
  + "N เรื่อง · M ตอน"), section headers carry counts, tinted
  Wi-Fi-paused banner. The popup look is shared
  (`widgets/popup_menu_style.dart`) and was reworked the same day after
  the user called it off-style: neutral `surfaceContainerHighest`, no
  outline, 196–260 px, faint inset `styledMenuDivider` (checked by
  temporary goldens on OLED Green / Stardust / Light — not committed).
  No emulator test (user: never).
  Tests: `offline_open_title_test` + `offline_lazy_test` (⋯ menu path).
  Release-signed `StarCodex-1.9.9.apk`, SHA-256
  `00a25b804a4815d6ac1476e6826c55bfe8033e0302867510449842124568a8a4`.
- **v1.9.8 (2026-12-24, versionCode 41, 674 tests, analyze clean) —
  RELEASED.** `downloads_parallel` setting (1–10, default 3; slider in
  Downloads & storage); `DownloadsRepo.tick` reads it and runs that many
  chapters per pass; `ReaderRepo.fetchPageForDownload` bypasses the
  reader's 2-slot `TaskQueue` (per-host image gate still caps traffic;
  page loop awaits `ForegroundGuard.waitForBackground()` so reading parks
  the queue). Queue rows: delete (✕) button on running/queued/paused,
  `hasRow` stops a deleted running chapter after the current page; paused
  rows' bars stop animating and read `offline.paused` when no page list
  yet; `resumeAll` + the app-bar pause-all ↔ resume-all button. Release
  commit `fcde9c8`, signed `StarCodex-1.9.8.apk`.
- **v1.9.7 (2026-12-24, versionCode 40, 674 tests, analyze clean) —
  RELEASED.** `091bf2d`: `DownloadsRepo.tick` runs up to
  `maxConcurrentChapters = 2` chapters per pass (shared 2-slot page
  pool + per-host image gate unchanged; reading still outranks
  downloads), so a batch download from the detail sheet finishes ~2×
  faster and the Offline tab shows two chapters progressing. The queue
  row: title = series title only; second line = page progress (or
  queued/loading/failed) on the left and "ตอนที่ N" on the right, bar
  under it; queued rows say "รอคิว" instead of "0/0 หน้า". Test:
  `downloads_repo_test` concurrency test. Release-signed
  `StarCodex-1.9.7.apk` (SHA-256 in the release notes).
- **v1.9.6 (2026-12-11, versionCode 39, 673 tests, analyze clean) —
  RELEASED.** The series detail page's ⋯ menu has **Refresh**
  (`4129d28`): `SeriesRepo.refresh` force-fetches every linked source,
  bypassing `load()`'s 12 h link cache, so a chapter the feed already
  shows appears on the detail page immediately — previously there was
  no way to reload the page at all. The painted VM stays on screen
  during the fetch; a failure keeps it (snackbar: updated / couldn't
  refresh). The ⋯ panel is tinted + outlined against the page, 250–320
  px wide, with dividers between actions. Tests: `series_repo_test`
  refresh group + `detail_refresh_menu_test`. Release-signed
  `StarCodex-1.9.6.apk`, SHA-256
  `d3606956c2dd8b2cecad1aaa90ae0a16243adc621712cfa1759d544a18e1085e`.
- **v1.9.5 (2026-12-07, versionCode 38, 670 tests, analyze clean) —
  RELEASED.** Ships the follow-up batch (plan
  `Docs/BATCH_PLAN_2026-12-06-2.md`). `15d281e`
  feed dates only tighten: bully cards stop resetting to "under a min"
  after a refresh or an app start (anchors apply before a tile's first
  paint, the stale re-check no longer re-anchors stored dates, the bully
  header's exact time is used). `7395914` background work yields while a
  reader is open — the feed backfill, the cross-site probe, the library
  update sweep and the two startup jobs (30 s cache integrity scan, 45 s
  update check) park until the reader closes, and the feed paints
  nothing under it (the reported 1–5 min reading lag). `d172657`
  day-level (bully) cards get and show the chapter's exact time in the
  same session. Emulator (worker-run): bully cards read 2–23 h in both
  launches, never "เมื่อสักครู่"; the DB holds the exact link times and
  17/20 anchors tightened in-session (the 3 cached-feed-lag cases are
  covered by the newer-chapter rule — simulated 20/20 on the pulled DB);
  reader parks/release and no Flutter exceptions. Release-signed
  `StarCodex-1.9.5.apk`, SHA-256
  `f977c8e4f74f33d4f2d504563f60417f41eb9151919745952497aabf5d15df4c`.
- **v1.9.4 (2026-12-06, versionCode 37, 622 tests, analyze clean) —
  RELEASED.** bully-manga reads again after its site rebuild: new adapter
  (`ac3b8b1`, docs `59e8bae`) — feed `/genres/all` + page paths, search,
  series pages (chapter list filled to the site's own total), reader
  pages from the site's payload; old chapter links still work.
  Release-signed `StarCodex-1.9.4.apk`.
- **v1.9.3 (2026-12-06, versionCode 36, 613 tests, analyze clean) —
  RELEASED.** Ships the 2026-12-06 batch (below); release-signed
  `StarCodex-1.9.3.apk`, SHA-256
  `7f0d6c44e6f62425449fe61d9a8fe2c6888279fcc266bfd6d145ea23da37a192`.
- **2026-12-06 batch (db v17).** Three user-reported bugs + four
  approved perf items, one commit each: `bff5e87` search no longer shows
  the feed (nano-manga 301s a no-match search to its homepage;
  results-only classic parser + final-URL guard), `0653f63` the detail
  intro is capped so 30+ tags cannot crowd the chapter list out,
  `e2a8d8e` oremanga adapter rewritten for the rebuilt Next.js site (the
  reported series' chapters 8–20 read again), `cc5cca9` image requests
  get their own per-host queue, `ac7abe8` WAL + two indexes (db v17) +
  cheaper chapter/page writes, `9451beb` download snapshot in one query,
  `367fdde` lazy History / Offline lists, `f3b5c18` feed polish. Plan +
  numbers: `Docs/BATCH_PLAN_2026-12-06.md`; invariants: `PLAN_NOTES.md`
  2026-12-06; parallel-worker tooling: `scripts/flutter-locked.sh`.
  Emulator pass 2026-12-06 (main Browse, History, Offline only): feed
  loads; `manga_reader.db-wal` present; "one piece" returns only
  matching titles and "zzqqxy" the empty state; the reported oremanga
  series lists 39 chapters (2–9 synthesized, dateless) and chapter 10
  renders; a 26-chip intro leaves the chapter list visible;
  History/Offline render; **no Flutter exceptions in logcat**. Watch:
  the emulator driver could not scroll the detail chapter list back UP
  after reaching the bottom (likely a driving artifact — feel-check on
  the phone). **bully-manga's adapter was rewritten for its rebuilt
  Next.js site** (`ac3b8b1`, shipped in v1.9.4 — feed `/genres/all` +
  paging, search, series pages, reader pages from the site payload).
  Open question: a
  short search result list still asks every site for search page 2.

- **v1.9.2 (2026-12-04, 570 tests, analyze clean) — RELEASED.** Ships the
  two batches below (Browse paging + filter judge, six-item perf batch).
  Commits: `076c460` (paging/judge), `76d8268`/`5d035ae`/`58c6ac0`/
  `87abd7a`/`d5ade76` (perf), release commit on top.
- **Perf batch (shipped in v1.9.2; commits `76d8268`, `5d035ae`,
  `58c6ac0`, `87abd7a`, `d5ade76`).** Six user-approved latency items —
  the download worker sleeps while the queue is empty (1 s poll → 30 s
  probe, wake on enqueue); Library load is library-scoped (110 ms → 5 ms
  at a 62k-row chapter table); the novel reader caches its chapter body +
  splits once (scrolling no longer re-lays-out every paragraph); the
  browse page merge runs on a background isolate (inline in tests,
  equality-tested); the six Thai-capable picker fonts ship bundled
  (+1.5 MB APK, no runtime fetch / font-swap); browse cards cache their
  intro-line measurement. Invariants in `PLAN_NOTES.md` 2026-12-04 (3);
  design + numbers in `Docs/PERF_PLAN.md`.
- **Browse paging + filter-judge fix (shipped in v1.9.2; `076c460`).**
  User report: on the normal Browse feed, tags / "show only 18+" + novel
  showed 5–6 titles and scrolling never added more ("takes a min but
  still nothing coming"), with scroll lag. Fixes (details in
  `PLAN_NOTES.md` 2026-12-04 (2)): load-more is screen-driven with a
  bounded auto-fill burst (never item-builder-driven), the similar-band
  pass is incremental (7.4 s → 1.2 s per page at 3,000 cards in the test
  VM), hydration covers every loaded card, and a tag / only-18+ / status
  filter detail-JUDGES its un-rowed cards (`browse_filter_judge.dart`,
  newest first, one shared attempt ledger) so matches appear while
  scrolling. App-bar activity strip + "loading more" footer + "nothing
  matches these filters yet" empty state.
- **v1.0.0 → v1.9.2 are live on GitHub Releases** (release-signed
  `StarCodex-<version>.apk`). v1.9.1 (2026-12-04) shipped the post-1.9.0
  fix batch: novels always open the text reader (per-series image modes
  no longer brick a text chapter; a text-less chapter with page images
  hands to the image reader), the reader Stack no longer collapses to
  the top bar, pengi/duckki readers parse the WebView's RENDERED DOM
  (their raw HTML is an empty Nuxt shell), Bookstore cards show the
  per-source FREE chapter count, and the per-request debug network
  logging (the 1.9.0 debug-build lag) is gone. Also in v1.9.1: the
  novel-only appearance panel (font picker, text/background colors with
  an HSV custom picker), the filter sheet back to one scroll with a
  collapsible tag section, and "show only 18+/AI" filters. 556 tests,
  analyze clean.
- **2026-12-03 batch (released as v1.9.0, db v16, 551 tests, analyze
  clean).**
  User asked for: two new drawer tabs, a filter rework, a text backup
  file, a cover transition, and Nekopost novel/AI coverage. All landed:
  (1) **WEBTOON tab** — webtoons.com/th, free Originals + Canvas, own
  feed/search/genre scope; (2) **Bookstore tab** — kairew, readtoon,
  pengi, duckki, readrealm, chaply in one feed, FREE chapters only
  (decision D — locked episodes are dropped and never requested), 18+
  titles marked, yaoi filter shared with Mix; readaivel is deliberately
  out (Turnstile-gated reader). Supporting infra: `SessionCookies`
  (per-site anonymous cookie store in SafeHttp — kairew's episode images
  need the session pair, readtoon's 18+ catalog the guest age cookie),
  cronet lane now encodes JSON POST bodies, Bookstore feed interleaves
  sources round-robin and sorts undated cards (kairew) inside their own
  round; (3) **Browse filter sheet** — lazy tag cloud + tag search (the
  open lag), multi-select Type, "ซ่อน 18+" / "ซ่อน AI" checkboxes, and
  "Manhwa 18+ / Novel 18+ / … AI" type chips on cards; (4) **Nekopost**
  feed now includes `/novel` (type n) and `/ai_project` (AI novels +
  comics); (5) **backup file** — Settings → export/import ONE JSON text
  file (library, favorites, categories, history + progress, settings; no
  images), import merges and never deletes; (6) **cover→detail Hero**
  transition (Library first, Browse for series already in the DB).
  Research for every new site: `Docs/Reseach/` (per-site spec + captures
  + `STATE.md` continuation note). Open: on-phone checks of the new tabs'
  feel, kairew page images through the real session, pengi/duckki through
  the WAF ladder (see `Docs/Reseach/STATE.md`).
- **v1.8.0 (2026-11-30, tag v1.8.0): cold-start perf + UX polish.**
  Lazy tabs (a tab mounts on first visit and stays alive — at cold start
  only the main feed fires; before, all three Browse pages requested ~20
  sites at once), pure-black Android launch screen + Android 12 splash,
  parallel `main()` startup, theme caching, thumbnail decode caps,
  deferred janitor/updates work, title-merge caching, **reader
  page-fetch PRIORITY** (the page on screen jumps the shared fetch queue
  — a fast scroll from page 1 to 40 no longer loads pages 1-39 first;
  PLAN_NOTES 2026-11-30 (3)), pull-to-refresh on Library/History/Offline
  (Browse keeps its header refresh button; its pull was removed on user
  request), static skeletons, icon empty states, haptics, search-history
  remove/clear, chapter picker opens on the current chapter, reading
  position saved on picker jumps, paged-reader Retry fix, Offline
  tab-index fix + delete-all confirm, "Start reading" label, drawer
  logo. 391 tests green, analyze clean. Invariants + the reader features
  the user REJECTED: PLAN_NOTES 2026-11-30 (2). **Emulator pass done**
  (API 36, OLED Green theme, debug build; screenshots collected by a
  worker, reviewed against the pixels): no white launch frame, drawer
  logo, first-visit load of every tab, Browse scroll state kept across
  tab switches, pull-to-refresh spinner (Browse at the time + History),
  icon empty states, recent-search remove + clear, "เริ่มอ่าน ต.1",
  chapter picker opens on the current chapter, prefetch slider minimum
  3. It caught one thing: the navy launch color stepped to black on OLED
  themes → launch color is now pure black. Still hands-on (feel, not
  screenshot-able): haptic strength, tab-fade feel, pull gesture;
  untested on device: Offline "delete all" confirm (no downloads on the
  emulator), Mix/18+ lazy tabs (never opened there — unit test only).
  Open perf items (audited, not done): runtime-fetched Sarabun font,
  `LibraryRepo.load` double chapter scan, downloads tick polling, novel
  reader non-builder paragraph Column.
- **v1.8.1 (2026-12-01, tag v1.8.1 on 49ead6f): post-v1.8.0 user bug
  fixes.** Three reports from the phone build, all fixed and unit-tested
  (394 tests, analyze clean; PLAN_NOTES 2026-12-01):
  (1) **18+ tab covers** — Manghaha lazy tiles put the grey "HIT-MANGA"
  dummy poster in `src` and the real cover in `data-src`; the adapter now
  prefers `data-src` for feed/search tiles AND the detail thumb.
  (2) **History covers** — the timeline was cache-only, so an
  LRU-evicted cover (or one whose download failed at series creation,
  which never retried) stayed a placeholder; `SeriesRepo.coverForSeries`
  now repairs it from `series_sources.cover_url` and heals
  `series.cover_hash`. Shared `coverCandidates` lives in
  `data/storage/cover_urls.dart` (re-exported by cover_thumb.dart).
  (3) **Reader drawer slider couldn't jump far** — the webtoon strip's
  ListView extrapolated maxScrollExtent from the built children (~10
  pages); `SlotListDelegate` now reports the exact full-strip extent, and
  drawer seeks `jumpTo`/`jumpToPage` instead of animating (the animation
  promoted every intermediate page to the fetch queue). Released as
  **v1.8.1** (versionCode 32) the same day — this is the build on the
  user's phone now; the on-device feel checks are theirs to do.
- **v1.7.3 (c872967, rel 764ac17)**: fullscreen cover viewer — tap the
  detail hero's title picture → black fullscreen sheet (pinch 4×,
  double-tap 2.5× at the tap point, tap/✕ closes). Opens instantly from
  the series' cached blob (offline included), then a background walk
  upgrades to the sharpest bytes: the un-suffixed WP full-size original
  first, then the thumbnail, then sibling sites' covers (new shared
  `coverCandidates()` in cover_thumb.dart — grid thumbs keep their
  thumbnail-first order, the viewer passes `fullSizeFirst: true`).
  381 tests green, analyze clean. Widget-test gotchas recorded in
  AGENTS.md (real file IO must live in setUp; buttons nested inside an
  onDoubleTap GestureDetector lose their tap in the gesture arena).
- **ALL 11 sources are live and enabled by default** (db v9): main feed
  = go-manga, slow-manga, up-manga, dark-manga, fin-manga (Madara/ts),
  bully-manga (custom engine), nekopost (API + novels); Doujin 18+ page
  = ntr-manga, hentaithai, doujin-lc, miku-doujin. The last two were
  unreachable from v1 to v1.3.1 (Cloudflare) — the **WAF ladder**
  (2026-10-23, bc469e5) unlocks them: per-host direct (Dio) → cronet
  (embedded Chromium TLS) → webview (headless challenge solver + the
  settings lock-icon manual tier). SQLite is at schema v14. 381 tests
  green, analyze clean. Invariants: PLAN_NOTES 2026-10-23 (four
  sections: WAF ladder, hentaithai /page-N, tooling note, grid-label
  generation-time anchor).
- **v1.7.2 (33b47f5, rel a45622c)**: DoH fallback in the network door
  — True ISP's resolver NXDOMAINs slow-manga.net (site fine via public
  DNS); SafeHttp escalates system-resolver failures to DoH
  (cloudflare-dns.com → dns.google, public-IPv4 only, cached,
  single-flight) and a dio connectionFactory connects DoH hosts by IP
  with `SecureSocket.secure(host:)` so SNI + certs stay hostname-pinned.
  Proven live on the blocked network. Direct lane only (cronet/webview
  still ride system DNS). See PLAN_NOTES 2026-11-07.
- **v1.7.1 (05a8dc3, rel c69dc18)**: Inu-Manga serves TWO reader
  layouts — pre-migration uploads ship plain `<img>` tags in the
  original `#readerarea` div with NO ts_reader payload, so `pages()`
  threw and the reader silently served a sibling source's copy (user
  saw "จาก niceoppai" with Inu selected). `pages()` fallback chain is
  now ts_reader → `.reading-content` → `#readerarea`. Triage rule
  recorded: a whole-chapter fallback is silent by design — suspect an
  own-source parse failure FIRST (device DB pull: `run-as … cat
  files/manga_reader.db`, NOT databases/). 369 tests green.
- **Post-v1.6.0 (451c033 + 010542b + 8c71f16) — RELEASED in v1.7.0
  (rel b84aefe, StarCodex-1.7.0.apk, versionCode 27)**: 1668manga old
  chapters read
  again — its page CDN (img.168toon.com) 403s (CF 1011) any
  Referer-bearing request on the legacy `/Manga/` paths; page images now
  fetch referer-less via `Source.imageReferer` (+ `MadaraSiteConfig
  .noImageReferer`; empty referer strings never reach the wire).
  Searchless Doujin sources (hentaithai, miku-doujin) return empty
  search results instead of throwing — no red dot. Niceoppai search
  rides POST all the way to a real WebView form post (`WebviewGate
  .postForm`) — Cloudflare challenges POSTs from every non-browser
  client there. **inu-manga.net joins Search Mix (db v14, 20 sources)**
  — plain Madara-ts config. Miku-Doujin search implemented via the
  theme's ajax POST (/controller/search/general/). 368 tests green.
  See PLAN_NOTES 2026-11-04 (two sections).
- **v1.6.0 (8b41195, rel 651ebeb)**: five new sources across the three
  universes (manghaha → Search 18+, niceoppai → Search Mix, oremanga +
  madoo-manga + 1668manga → normal Search; db v13, 19 sources total) +
  the Library header scope cycle gained a Search Mix step
  (all → normal → mix → 18+). New plumbing: `SafeHttp.postForm` with a
  POST-capable cronet lane (niceoppai's POST-only search behind CF),
  Madara ts detail accepts Thai imptdt labels, `pages()` decodes base64
  data-URI scripts (1668), `parseSiteDate` accepts bare 3-letter
  English months, and the db migration chain got its missing
  v11→v12 `continue` fixed. 356 tests green. Released as v1.6.0
  (StarCodex-1.6.0.apk, versionCode 26). See PLAN_NOTES 2026-11-03.
- **v1.5.2 (7b8fe77, rel c182979)**: scoped-tab search fix — overlay
  hardcoded pre-Mix tab order (adultTab = 1): Mix searches landed on the
  hidden 18+ controller, 18+ searches bounced to main; browseScopeForTab
  extracted + unit-tested.
- **v1.5.1 (39ae923, rel 8b54f3f)**: nekopost signed-CDN pageUrlsExpire
  revalidation, nano ajax chapters + d/m/Y dates, toonary search + type=manhwa
  correction, symmetric reader auto-detect, scroll-feed fixes (partial-clobber,
  copy enrichment, pre-paint bulk hydration), db v12, nano accent + type pills.
- **v1.5.0 (efcb4be, rel 14bbb0c)**: Search Mix drawer tab (mangary +
  whytoon, Toonary adapter, yaoi hidden by default via `mix_hide_yaoi`),
  nano-manga into the main feed (classic Madara), db v11 (14 sources +
  library.favorite super-pin), progressive first feed (partials per
  source), detail read-state route-observer refresh, history one-row-per-
  chapter default + toggle, library New chip above-highest-read rule,
  bilingual title merge/display, reader auto-shape paged swap, library
  scope cycle button. toondee.com NOT added (client-only data);
  webtoons.com/th tab deferred (user). 302 tests green.
- **v1.4.5 (34104e8, rel e63853c)**: two site-rebuild fixes + intro UX —
  nekopost cinfo moved to `/api/handler/cinfo` (SvelteKit rebuild; old
  path 404s — every chapter open failed while listings worked) with
  `pageName` now possibly a full URL (preferred over bare `fileName`);
  miku-doujin pagination `?paged=` → `?page=` (old param re-serves page
  1 — feed looked stuck after the first screen) and genres moved
  `/category/` → `/genre/` (plus a latent double-decode crash on Thai
  genre terms fixed); the expanded introduction collapses when tapped
  anywhere. On-device verified (miku via TEXT-only UI dumps — user
  rule: never read 18+ screenshots). 292 tests green, analyze clean.
- **v1.4.4 (6a4549a..78f71d7, rel 5c76ddc)**: chapter-list polish —
  dateless rows show "ไม่ระบุวันที่" at full two-line height, and dates
  are AGE-CODED on a hue ladder derived from the theme accent: <1 day
  raw accent, then even hue steps week/month/yellow(<3 mo)/orange(3-6
  mo)/deep orange(to 1 y), red variants for 1 y / 2-3 y / 3-4 y, grey
  past 4 y (user iterated 4 rounds: equal heights first, centering
  reverted for a visible label, grey-outline rejected as indistinct on
  OLED, hue ladder remapped twice). MIUI bars fix CONFIRMED on-phone.
- **v1.4.3 (e02914c/a549622/20fbd53/bbda11d/d9119b6)**: the five-fix
  round from the user's phone + emulator QA. (1) MIUI bars re-show
  after reader→reader switches: readers re-assert the bars state when
  the entrance animation settles + once more ~900 ms later
  (`_reassertTimer`), the dispose wakelock disable is
  handover-guarded, successors apply their own keep-awake explicitly —
  and the post-batch review pass caught the resulting novel-reader
  wakelock leak (novel dispose now disables unconditionally). CONFIRMED on-phone
  2026-10-24 (user: "no system tab bug now"). (2) Sticky feed time anchors (db v10
  `feed_anchors` + `stickyStamp`): an unchanged chapter hint keeps the
  OLDER stamp so fin/dark stale WP-cache copies ("2 นาที" for 10+ h)
  can no longer re-freeze the label; changed/first-seen re-anchors.
  (3) Cover blob-future hash guard on history/offline/updates/detail
  (recycled rows showed another series' art). (4) up-manga +
  dark-manga search re-enabled (the WAF ladder carries the challenged
  `?s=`). (5) Reader chrome subtitle = "ตอนที่ N <name> · จาก
  <source>" (loose Flexible, source never truncates) + browse search
  ✕. Plus bbda11d: search cards show intro text (materialize class 3,
  cap 20/pass unmemoized + sibling description fallback ≤2 tries).
  Emulator black screen root-caused to a restored-snapshot GL
  corruption — boot-emu.bat always cold-boots now. 290 tests.
- **v1.4.2 (657dd74/ac98007/3ee819d/a00ef55)**: reader pull polish —
  the dot-trail indicator now sits in the space the page slide opens
  (the side the next/prev chapter enters from, LTR and RTL; it used to
  draw over the artwork on the opposite edge), and the arm threshold
  is tuned down against the shipped build: 160 px in the paged
  (side-slide) reader, 200 px in webtoon and novel (was 400/420/300 —
  friction-damped overscroll made the old values need far too much
  finger travel, and with the slide + visible trail a shallow arm is
  safe). The webtoon/novel lowering (ac98007) and the paged 160 tune
  (3ee819d) arrived in same-session follow-ups and the v1.4.2 asset
  was REPLACED in place each time (same tag/versionCode —
  uninstall-once caveat in the notes). Review pass skipped by user
  request for all batches ("u change just little if test pass that
  ok").
- **v1.4.1 (a780836/d0f4282)**: browse/search card dates froze at the
  site's cache-generation labels ("4 วินาที" for days on fin/up) — the
  ts homepages ride WP Fastest Cache behind the Cloudflare edge
  (186-day TTL, probed) and our parser re-anchored the cached labels at
  fetch time, which also dodged the 6 h stale re-check. Fix:
  `SafeHttp.getHtmlPage` returns response headers;
  `pageGenerationMs` (Last-Modified, else Date−Age) anchors the grid
  labels at the page's true generation moment. Emulator-verified: ages
  tick in real time, newest chapter holds the top slot, search filter
  accurate. Invariants: PLAN_NOTES 2026-10-23 (anchor section).
- **v1.3.1 → v1.4.0 batches**: the chapter read-state indicator +
  reader chrome carry-over (v1.3.1); the Webtoon-style pull-to-switch
  rework (slide + dot trail, bidirectional, smooth fall-back —
  c1abab3); fin-manga WPFC covers; the WAF ladder + db v9; hentaithai
  /page-N feed paging (860ceeb); the pre-release review pass
  (86f6a80: WebView boot single-flight/cleanup, error contracts,
  stale-page double-check, hentaithai genre-browse union parse).
- **Open technical item: bully-manga's feed order** still differs from
  its site — its engine is custom markup, so the grid-head treatment
  needs its own port there (the ts sites are all done).
- **The fat release APK is 109 MB** (cronet-embedded ≈ 8 MB/ABI × 4) —
  split-ABI APKs are worth doing next release (runbook change +
  README download wording).
- **Remaining work = whatever the user asks for in chat.** There is no
  open phase. The user drives batches; land them with the checklist
  commit + push discipline (AGENTS.md → Git discipline), one CHANGELOG
  line per batch, and a big-model review pass after each batch.
- The original build plan (Docs/Plan/, 16 documents) is now historical
  reference; [`Plan/00-DECISIONS.md`](./Plan/00-DECISIONS.md) still wins
  as the contract, and [`Docs/PLAN_NOTES.md`](./PLAN_NOTES.md) carries
  everything learned after the plan (source quirks, migrations, cover
  fallbacks, probe matching, the Cloudflare fingerprint blocks) — read
  its newest sections first.

## Project in 3 lines

**Star Codex** = Flutter Android app (Thai-first UI) reading from 27 live
Thai sites in five tabs: 11 in the main feed (6× WordPress-Madara/ts +
madoo + 1668 + bully-manga custom + oremanga custom + nekopost API incl.
novels), the Search Mix tab (4), a separate Doujin 18+ page (5), the
Webtoon tab (webtoons.com/th) and the Bookstore tab (6 coin shops' free
tiers) — all enabled. Reading is streaming like a website; viewed
pages silently cache as WebP q80, content-hash deduplicated. Navigation:
left drawer — Browse / Mix / Doujin 18+ / Webtoon / Bookstore / Library /
History / Offline / Settings. Personal local use only — no server, no
cloud, no login.

## What to tell the new conversation

Use a prompt like this (GLM 5.3 Flash or any model):

```
Read C:\Code\StarCodex\AGENTS.md, then Docs\HANDOFF.md and
Docs\PLAN_NOTES.md. Check git log + CHANGELOG.md for where things stand,
then do what I ask in chat. Land every batch with the checklist commit +
push, and keep the full test suite green.
```

## Release recipe (short)

Full runbook: [`Docs/RELEASING.md`](./RELEASING.md).

1. Version: `app/pubspec.yaml` (`x.y.z+N`) AND the About string in
   `settings_storage_sources.dart` (`AboutSection.appVersion`), CHANGELOG
   line.
2. `flutter build apk --release` → verify with `build-tools/*/apksigner.bat
   verify --print-certs` (expect CN=Star Codex, O=DotJumpDot).
3. Copy to `StarCodex-<version>.apk`, SHA-256 it, write English notes to
   a TEMP file via the Write tool (heredocs mangle; the mimosa hook
   blocks shell-written files).
4. Commit + push (the release commit is what the tag points at).
5. `GH_TOKEN=$(printf "protocol=https\nhost=github.com\n\n" |
   git credential fill | grep ^password= | cut -d= -f2)` →
   `gh release create v<version> <apk> --title … --notes-file …` —
   this CREATES the tag on the current HEAD, so no manual `git tag`,
   then DELETE the staged APK copy at the repo root (never commit it).

Debug installs must be uninstalled before a release build installs
(signature mismatch) — the release notes carry that warning.
