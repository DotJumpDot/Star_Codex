# Plan Notes — deviations & environment facts

Deviations from Plan/01 tables, per rule 5 of 15-BUILD-ORDER (documented, not silent).

## Dependency versions (Phase 1, 2026-10-17)

Flutter stable resolved to **3.47.7 / Dart 3.13.5**. On this SDK:

| Package | Plan expected | Actual | Reason |
|---|---|---|---|
| google_fonts | 6.x | **8.2.1** | 6.2.1 does not compile on Flutter 3.47 (const `FontWeight` map evaluation error in google_fonts 6.x against new dart:ui). 9.0.0 compiles but pulls `material_ui` fork whose `TextTheme` type clashes with flutter's. 8.2.1 is the newest version that compiles clean. API used (`sarabunTextTheme`, `prompt`) is unchanged. |
| intl | 0.19.x | 0.20.3 | Pinned by flutter_localizations on this SDK; not independently choosable. |
| flutter_riverpod | 2.x | 2.6.1 | Matches plan (pinned down from pub's 3.x resolution). |
| everything else | — | as planned | dio 5.11, sqflite 2.4, path 1.9, path_provider 2.1, crypto 3.0, html 0.15.7, flutter_image_compress 2.5, extended_image 10.1, shared_preferences 2.5. |

## Testing environment notes (Phase 1)

- Widget tests must set `GoogleFonts.config.allowRuntimeFetching = false`
  (FakeAsync zone can't complete real network font fetches; the shared
  google_fonts cache poisons any *second* widget test in the same file →
  10-minute hang). Keep widget tests one-per-file or reset state carefully.
- `flutter.bat` output must be redirected to a file, never piped through
  `tr/grep/tail` in Git Bash — child dart.exe processes hold the pipe open
  and the calling shell hangs even after the tool exits.
- Test suite wall time ≈ 4s warm (execution itself is sub-second).

## Emulator (Phase 0)

- AVD `StarCodex`: Pixel 7, android-36 google_apis x86_64, headless
  (`-no-window -gpu swiftshader_indirect`), driven via adb
  (input/screencap/uiautomator) for per-phase UI verification.
- Phone-in-hand remains the judge for performance DoDs (cold-open timing,
  RAM) — emulator numbers are approximate.

## Source framework notes (Phase 3, 2026-10-17)

- **All 4 sites are MangaStream-family ("ts") themes, NOT Madara.** Full
  drift record + verified selector table lives at the top of
  [`Plan/05-SOURCE-MADARA.md`](Plan/05-SOURCE-MADARA.md). The file is named
  "madara" for history; the adapter (`MadaraSource`) speaks ts-theme markup.
- up-manga & dark-manga: `?s=` search endpoint returns Cloudflare 403;
  `searchSupported: false` in configs, browse still works via `latest()`.
- Chapter rows are `div.eph-num` (sometimes li) → parser matches `.eph-num a`;
  fragment-only template links (`#/chapter-{{number}}`) are filtered by
  same-host + non-empty-path checks (safe_http caught the first attempt).
- Status `<i>` is often empty on these sites → `status` stays null
  (best-effort per spec); type falls back to the listing tile badge at merge
  time (Phase 5).
- CLI console shows mojibake for Thai on Windows (codepage only — data is
  correct UTF-8; the app renders it properly).
- 05 DoD bullet "fetch one image through pipeline 03 → WebP ~40%" is
  exercised in Phase 4 when the BlobStore/ImagePipeline exist.
- Retry tests use an injected fetcher (loopback servers are forbidden by the
  security rule itself); redirect-to-private rejection is enforced by
  re-validating every hop through the same `_validate` covered by unit tests.

## Storage engine notes (Phase 4, 2026-10-17)

- `PageResult.width/height` are null in v1 — decoding dimensions needs the
  dart:ui codec which is not reachable from plain unit tests; the schema
  columns are nullable and the reader can fill them in Phase 7 if needed.
- `fetchAndStore` always performs the network fetch (it must, to hash the
  original bytes). The zero-network dedup path is the repo read path
  (`getPage`: content_hash + file-exists → serve directly).
- Widget tests must not construct `main()`'s 10 s janitor Timer — it lives
  in `main()` (UncontrolledProviderScope), not in any widget, or the
  test binding's pending-timer invariant fails.
- Test gotcha: `sqflite_common_ffi` re-exports `package:file`, whose
  `File.deleteSync()` returns void — use `dart:io as io` in tests that mix
  real filesystem work with the ffi import.
- The Phase 4 DoD "manual on-device check" (blobs ~40% size, airplane
  re-read) needs the reader UI — it is exercised in Phase 7's on-device
  verification and again in the Phase 11 release journey.

## Post-Phase-4 review pass (big model, 2026-10-17)

Bugs found & fixed (commit "Fix: post-Phase-4 review"):

1. **`getHtml` Latin-1 mojibake (serious).** `String.fromCharCodes(bytes)`
   decoded UTF-8 sites as Latin-1 — every Thai string was garbled, which
   silently broke Thai month parsing (uploadedAt always null), the
   `ตอนที่ N` chapter-number regex (silent fallback to positional
   numbering), and status normalization. Now `utf8.decode`. Live-verified:
   Thai tags/labels parse, dates non-null, status=ongoing.
2. **SSRF guard didn't resolve DNS.** Only literal IPs were checked; a
   hostname resolving into private/loopback space passed. `_validate` now
   does `InternetAddress.lookup` and rejects unless every resolved address
   is public (per Plan/04 §2 "resolve the host").
3. **Dio options binding.** The injected-fetcher refactor tore off
   `_dio.getUri` as a positional 2-arg closure — real requests crashed
   (`Closure call with mismatched arguments`) even though fake-fetcher
   tests passed. Reminder: injected-transport tests do NOT cover the
   default transport; run `tool/verify_sources.dart` live after touching
   safe_http.
4. **Detached rate limiter.** `safeHttpProvider` built its own RateLimiter;
   `registerImageHost` would have gone to an unused instance. Now shared.

Improvements:

- Janitor split: integrity pass (full dir walk) at startup only; periodic
  runs are LRU-only (matches Plan/03 and avoids walks every 50 writes).
- Header-only image dimension sniffing (`image_dimensions.dart`): PNG/GIF/
  JPEG/WebP(VP8/VP8L/VP8X) parsed before dedup so PageResult always carries
  width/height for chapter_pages + reader aspect ratios.
- `.gitignore`: `.git-msg-*.txt` scratch files no longer enter commits
  (messages live in git history proper).

## Phase 5 (2026-10-17) — merge + browse findings

- **Live tile-title reality vs Plan/07 §6:** go-manga/up-manga append Thai
  subtitles to English titles on search/listing tiles ("Infinite Mage
  จอมเวทไร้ขีดจำกัด"). Such pairs land at jw ≈ 0.89–0.90 → the 0.88–0.95
  "similar" band → hinted ("คล้ายกับเรื่องอื่น?"), never auto-merged — per
  spec. Auto-merge fires on identical titles; verified live on device with
  2-source (My Exclusive Tower Guide slow+up, Star-Embracing Swordmaster
  slow+dark) and 3-source (Magic Emperor up+dark+go, Disastrous Necromancer
  dark+go+up) merged cards. The Thai↔English bridge comes from alt titles
  at detail level (Plan/07 §2 note; lands with Phase 6 DB merge).
- **`String.normalize` is web-only Dart** (compiles to JS
  `String.prototype.normalize`; absent on the VM). NFC step of Plan/07 §1
  is skipped — WordPress content is NFC in practice; NFKC-compat would
  destroy Thai vowel marks anyway (doc's actual concern). Noted in
  title_norm.dart.
- **Genre browsing drift** (also in Plan/05 drift addendum): `/genres/{term}/`
  archive pages are EMPTY shells on ts themes; the working filter is
  `/manga/?genres={term}` (server-side, paginates, same `.bsx` tiles).
  Genre list scraped from homepage `a[href*="/genres/"]`. Sites emit some
  malformed hrefs → `Uri.resolve` throws ArgumentError ("Illegal percent
  encoding") — `_genreTermFrom` skips unparseable links (was a live bug
  found by the emulator genre-browser check).
- **Listing tiles carry `.epxs`** (latest-chapter label) → chapterCountHint;
  **no timestamps** in listings → latest feed interleaves sources in their
  own newest-first order (Plan/08's "sort by newest chapter time" is
  approximated; recorded in Plan/05).
- **Unbounded DNS lookup hung the whole feed** on a just-booted emulator
  (resolver not ready → `InternetAddress.lookup` blocked for minutes).
  `safe_http._validate` now bounds lookup at 10 s → NetException → source
  marked failed, others still load.
- **Persisted language was never applied at startup** (Phase 1 bug surfaced
  by the EN-flip device check): `LanguageController` constructor now calls
  `I18nService.setLang(state)`. Verified live: settings row language=en
  renders every Phase-5 label in English.
- **Search history write is fire-and-forget** (`unawaited`) — results must
  never wait on a DB round-trip (and a sqflite-ffi call can't complete
  inside a widget-test FakeAsync zone; the test drains it with
  `tester.runAsync`).
- **`search_history.recent`** orders by `at DESC, rowid DESC` — same-
  millisecond re-records otherwise tie arbitrarily.
- **Search on submit only** (Plan/08 §1, no per-keystroke network). Browse
  filters are session-only; restart ⇒ defaults OFF (verified live, L1).
- Status/tag filter controls exist but are honest no-ops on browse listings
  (no status/tags until a detail fetch — they engage with Phase 6 data).
- **New dep:** `url_launcher 6.3.3` (allowed by 15 rule 5; long-press card
  → open source site in browser).
- **New tool:** `tool/genre_probe.dart` — host-side smoke for
  `Source.genres()` (also keeps proving the "live-verify after touching
  safe_http" rule: safe_http must stay free of Flutter imports so
  `dart run` keeps working).
- Shimmer skeletons from Plan/08 are static (non-animated) placeholder
  cards — no animation package, and looping controllers hang
  pumpAndSettle-based widget tests. Profile-mode ≥50 fps scroll check for
  the latest feed is a phone-in-hand task (swiftshader emulator numbers
  are meaningless), consistent with prior performance DoDs.
- adb driving notes: screen coordinate factor 1.2 (screencap renders
  900×2000, device is 1080×2400); `input text` uses `%s` for spaces;
  ChoiceChip has no long-press (wrapped in GestureDetector); EN-flip via
  `run-as com.jamej.starcodex sqlite3 files/manga_reader.db "UPDATE
  settings SET value='en' WHERE key='language';"` + app restart.

## Post-Phase-5 review pass (big model, 2026-10-17)

Findings & fixes (commit "Fix: post-Phase-5 review pass"):

1. **Duplicate-series hole in addToLibrary (serious).** Identity was
   title-norm only: re-adding the same source page under a drifted tile
   title would create a SECOND `series` row. A (source_id, source_url)
   link is a stronger identity than any title match — `addToLibrary` now
   resolves an existing link first and reuses that series
   (`SeriesDao.findSeriesIdBySourceLink`). Cross-probe likewise never
   re-links a URL owned by another series. Verified live on device:
   adding the same card twice → still 1 series, 1 library row.
2. **Empty-norm fusion risk.** A pure-noise title ('มังงะ') normalizes to
   '' — the UNIQUE(title_norm) index would fuse unrelated series onto one
   row. Fallback chain: detail-page title norm → per-page escape key
   `raw:<primary.url>` (URL-unique; same-URL re-adds are caught by the
   link check before norm matters). Unit-tested with two same-noise-title
   pages → two distinct rows, no '' norm ever stored.
3. **Chapter writes not atomic.** 175-chapter detail fetch did 175
   sequential inserts outside a transaction → `ChaptersDao.upsertAll`
   (single transaction). Live-verified: 175 chapters land whole.
4. **Genre-mode + source-chip inconsistency.** Toggling a chip while in
   genre mode silently kept genre results; now it leaves genre view and
   filters the latest feed (genre is bound to one source by definition).
   Controller unit tests added (genre toggle, clear, retry, loadMore).
5. **Empty state had no retry** when ALL sources fail — added retry
   button (Plan/08 "never a blank error page").
6. **Status-filter honesty.** Status chips were selectable no-ops on
   browse listings (no status until a detail fetch); the sheet now says
   when they engage. Tags likewise (populated lazily from details).
7. **browse_repo.dart was 500 lines** (rule: ~400) — pure grouping/
   filter logic split into `data/repo/browse_merge.dart`; browse_repo
   re-exports it so callers keep one import path.
8. `_genreTermFrom` catch narrowed `on Object` → `on Exception`.

Also this pass:
- **Per-chapter source chips (user decision 2026-10-17, extends L2):**
  every chapter row will show which sites carry it + a "read from which
  site" picker. Data primitive shipped now
  (`ChaptersDao.sourcesForNumber`, epsilon match); UI lands in Phase 6 —
  spec recorded as a dated addendum at the top of Plan/09.
- Hard-rule greps re-verified: Dio only in safe_http; no hardcoded user
  strings; deps exactly plan + url_launcher.
- adb gotcha for DB checks: `input tap` coords from a uiautomator dump
  of a PREVIOUS sheet/layout are stale — dump and tap in the same
  session (cost one false-negative live check this pass).

## Phase 6 (2026-10-17) — series detail

- **แชร์ลิงก์ → คัดลอกลิงก์.** Doc 09's ⋯ menu lists "share link"; the
  allowed dependency table has no share plugin (`share_plus` would need a
  rule-5 note for a 2-line feature). Clipboard copy ships instead — revisit
  if a share dep ever gets approved.
- **ผสานเรื่อง (manual merge) deferred to Phase 9** per its own doc (12 §4);
  the menu item is not shown yet.
- **Series-row creation is now shared.** BrowseRepo.addToLibrary and the
  browse-card → detail open both go through `SeriesRepo.upsertFromDetail`
  (identity order: (source,url) link → title-norm → `raw:` escape). Semantics
  unchanged; existing browse_repo tests still pass.
- **Widget-test ffi drains:** any detail action that writes through
  sqflite_common_ffi (mark read, openReader's byId) needs
  `tester.runAsync(() => Future.delayed(...))` before asserting — same rule
  as the Phase 5 history write.
- **Tab index moved to `tabIndexProvider`** so detail tag chips can pop to
  the root and switch to Browse (doc 09 §4). Browse filters remain
  session-only; tag enforcement on listings is still an honest no-op until
  listing data carries tags.

## Phase 7 (2026-10-17) — webtoon reader

- **Widget tests: wrap platform-channel calls.** wakelock_plus has no
  handler in unit tests (invokeMethod returns null → parse error →
  unhandled async exception). WakelockPlus/SystemChrome calls in
  ReaderScreen go through try/catch helpers (`_setAwake`, `_setImmersive`).
- **safe_http DNS validation runs BEFORE the injectable fetcher** — test
  URLs must use resolvable hosts (`www.example.com` works,
  `img.example.com` does not).
- **Scroll math is pure** (`reader_progress.dart`): slot offsets = prefix
  sums of slot heights; current page = first slot bottom past the 40%
  viewport line; heights come from chapter_pages dims when known, else
  the 1.9× estimate (doc 10), corrected in place as images load.
- Chapter switching is `pushReplacement` — the new ReaderScreen reloads
  everything (scroll reset per doc 10 §6).
- reading_history upsert stays in Phase 9 (15-BUILD-ORDER); completion
  currently writes read_progress + library.last_read_*.

## Phase 8 part 1 (2026-10-17) — paged + novel readers

- extended_image 10.1: zoom state is read via `extendedImageGestureKey` →
  `ExtendedImageGestureState.gestureDetails.totalScale` (there is no
  `.scale` on GestureDetails; 0/1 means unzoomed → tap zones active).
- Flutter 3.47: `RadioListTile` groupValue/onChanged deprecated in favor
  of the `RadioGroup<T>` ancestor widget; ListView's `cacheExtent` →
  `scrollCacheExtent: ScrollCacheExtent.pixels(...)` (rendering import).
- Novel novels have no cross-source fallback (single-source by nature);
  loadNovelText rejects empty text as a parse bug per doc 06 §3.

## Phase 8 part 2 (2026-10-17) — Nekopost probing findings

- **Novels are NOT a separate API.** detail2 + cinfo serve them with the
  manga shapes; projectType m/c/d = comics, f/n = novels. The keiyoushi
  extension dropped novels entirely — our novel support is original work
  (doc 06 addendum §4 records it).
- `/handler/cinfo` is OUTSIDE /api (the web bundle calls
  `{www}/api/handler/cinfo` → 404; keiyoushi's `{www}/handler/cinfo`
  works).
- Latest feed: type "m" only returns comics; novels need type "f"
  (translated) / "n" (original) — adapter merges m+f per page.
- detail2 dead ids answer HTTP 200 with the string
  `"sql: no rows in result set"` — always type-check the decoded body.
- dio `Options` has no data field: SafeHttp.postJson carries the body in
  `Options.extra['safe_http_body']` and the default transport switches to
  `dio.post` on method=POST. Fetcher fakes read the extra map.
- Nekopost genres: categories exist but no server-side genre filter —
  browse-by-genre is unsupported for this source (picker shows nothing).
- keiyoushi reference moved to `keiyoushi/extensions-source`
  (`src/th/nekopost/`, not `lib/src/...` as doc 06 guessed).

## Post-Phase-8 review pass (big model, 2026-10-17)

Bugs found + fixed (all regression-tested):

1. **Dead action buttons on browse→detail.** The detail controller is a
   family keyed -1 for browse entry, but the action row / sort toggle /
   chapter sheet read `detailControllerProvider(vm.series.id)` — a
   different, empty controller. Library toggle, sort, mark-read, download
   actions all silently no-op'd on that path. The screen's family key is
   now threaded through every child (`controllerKey`).
2. **Reader never resumed** (doc 10/11 DoD). Webtoon now jump-restores the
   saved page after layout; paged creates its PageController with
   `initialPage` from progress; novel restores scroll by percent AND
   evaluates end-of-chapter state once for chapters that fit one screen
   (no scroll events ever fired there — the end button and completion
   never triggered).
3. **Double download of the first screens.** Seed-prefetch and the slot's
   own build both resolved the same pages, and the pipeline dedups only
   AFTER downloading → 2× network per early page. Per-screen inflight memo
   (successes cached for the chapter, failures evicted so retry works).
4. **Fallback re-downloaded forever.** resolvePage's sibling fallback
   never checked the sibling's cached page and never wrote the hash back
   to the ORIGINAL chapter row — every reopen re-triggered the failing
   fetch + a fresh download. Now: sibling disk-first, resolved hash
   persisted onto the requested chapter (next open = plain cache hit).
5. **upsertFromDetail clobbered existing series metadata.** Same title on
   a new URL went through upsertByTitleNorm's wholesale row UPDATE — a new
   source with null description/status erased the union'd values, and tags
   were REPLACED instead of unioned. Identity chain now: (source,url) link
   → title-norm lookup (no overwrite; merge-only) → insert. Tags union.
6. **continueTarget replayed a finished chapter.** A completed
   last_read_chapter_id reopened its last page; Continue now falls through
   to the first unread number.
7. **Nekopost cold-open violated by the rate limiter.** osemocphoto hosts
   were strict-class (700 ms/page ≈ 18 s per chapter); now image-class
   (4 concurrent / 200 ms), same as the other sites' CDNs.
8. **AES decrypt was ~86M iterations per chapter** (inverse S-box was a
   256-iteration linear search per byte) — replaced with a 256-entry table
   built once.

Improvements: stale-source refresh on detail open now parallel (was
serial ×source-count); alt titles deduped across mirrors; latest-feed
dedupe by URL string (not hashCode); `_Cover` blob-row future cached in
state (was a DB read per setState); webtoon prefetch-ahead is now actually
driven by the `reader_prefetch_ahead` setting (page-change kicks N pages
through the memo) — previously only the fixed 2500 px cacheExtent did any
prefetching and the settings slider did nothing.

## Phase 9 (2026-10-17) — Library + History

- **Doc-12 collation erratum.** The spec's parenthetical "Latin titles sort
  after Thai automatically (higher codepoints)" is inverted: Thai block
  (U+0E00–U+0E7F) codepoints are HIGHER than Latin's, so under the spec's
  own algorithm (strip marks → collapse → lowercase → codepoint compare)
  lowercase Latin sorts BEFORE Thai. The exact spec algorithm is implemented
  as written; only the parenthetical was wrong. Thai A–Z reads correctly
  (tone marks ่ ้ ๊ ๋ and ็ ์ ํ never reorder consonants — covered by
  test/thai_collation_test.dart).
- New-chapter badge follows the doc-13 rule exactly: count of chapters with
  `uploaded_at > library.last_read_at` (regardless of completion).
- Merge/split transactions live in `LibraryRepo` (series_repo.dart was
  already over the 400-line budget). Merge conflict rule: an absorbed
  chapter whose (source, number) already exists on the target is DROPPED —
  its progress/history cascade away, which is the right semantics for a
  duplicate. Split keeps progress/history because they key off chapter ids;
  the standalone row gets an escape `title_norm` when its display title
  equals the parent's (same pattern as upsertFromDetail).
- History write path centralized: `ui/reader/reader_actions.dart
  persistReaderProgress` is the ONE place readers touch read_progress +
  library + reading_history (doc 12 §5: history upserts at the same moment
  completed=1 is set). Detail long-press mark-read uses the same moment.
- History tab refreshes on shell tab re-entry (IndexedStack keeps it alive);
  covers render cache-only (never refetch over network).
- Widget-test gotcha added to the pile: the shell test's pumpAndSettle now
  times out because the real Library/History screens show indeterminate
  progress spinners while their ffi-isolate loads pend under FakeAsync —
  drain-loop + pump instead.

## Phase 10 (2026-10-17) — Downloads + Offline + updates

- **connectivity_plus resolved to 7.3.2**, not the doc-era 6.x: wakelock_plus
  1.8.1 pins dbus ^0.8.0, and connectivity_plus <7.3.2 needs dbus ^0.7.0 —
  pub itself suggested ^7.3.2. API used is unchanged (checkConnectivity).
- The queue engine REUSES the reader's fetch path (ReaderRepo.fetchPage /
  loadNovelText) instead of a second pipeline caller: downloads share the
  2-slot politeness pool, the dedup pipeline, and hash/dims persistence for
  free. `chapter_pages.bytes` is now persisted there too (was write-only
  schema) — the download sheet's size estimate uses real sizes once pages
  exist, 8 MB/chapter default before that.
- Offline-tab truthfulness is enforced twice: `CacheJanitor
  .demoteBrokenDownloads` (startup integrity pass deletes `done` rows with
  neither intact page blobs nor chapter_text) AND `DownloadsRepo
  .readyOffline()` joining through `blobs` so a half-broken row can never
  render between runs.
- Updates feed treats `updates_last_seen = 0` (never opened) as an EMPTY
  feed — otherwise a fresh install lights the bell with every chapter the
  sites ever published. checkAll gates: 6 h run-gate + per-link fetched_at
  gate; force bypasses both (pull-to-refresh).
- Retry bookkeeping (3 strikes + doubling backoff) is in-memory in the
  worker — the v1 worker dies with the app, matching the doc's
  "no background service" note shown in the Offline tab.
- **Test infra:** sqflite_common arms a 10 s transaction-lock watchdog per
  transaction. The shell's newer DB readers (library/offline/updates) can
  leave one queued under FakeAsync at teardown → "A Timer is still
  pending". helpers.openTestDb now sets `sqflite_utils.lockWarningDuration
  = null` (dev-logging only; sqflite_common added to dev_dependencies for
  the import).

## Phase 11 (2026-10-17) — Settings + polish + release

- `sourcesProvider` is now a `StateNotifierProvider` over a
  `SourcesController` so the Settings switches / reorder / connection-test
  re-emit the live registry (doc 14 DoD: a disabled source leaves browse,
  search and the reader fallback chain immediately). Tests override it
  with `overrideWith((ref) => SourcesController(fakes))` — the old
  `overrideWithValue` no longer type-checks by design.
- `loadSources(db, http, {onlyEnabled})` gained a flag so the Settings
  screen can build instances of DISABLED sources for the
  "ทดสอบการเชื่อมต่อ" button.
- The global reader-mode default (`reader_mode_default`, doc 14) now
  actually participates: `effectiveModeOverride(perSeries, globalDefault)`
  resolves per-series override → global default → type default. Previously
  the setting existed but nothing read it.
- `CacheJanitor.clearUnpinned()` for the settings button; the readout adds
  the SQLite file size (`File(db.path).stat()`).
- Launcher icon: hand-rolled star-on-dark PNGs generated into every
  `mipmap-*` (pure-python zlib writer, no new dependency —
  flutter_launcher_icons deliberately NOT added, rule 5). Label was
  already "Star Codex" from the scaffold.
- Release: `flutter build apk --release` green (58.9 MB); icon tree-shaken.
  On-phone DoD items (cold-open, RAM, airplane re-read, quota round-trip
  on device) stay deliberately unchecked until the user's emulator/phone
  session.

## Post-Phase-11 review pass (big model, 2026-10-18)

Bugs found and fixed (Phases 9-11):

1. **Downloads of un-opened chapters were silently useless.** The worker
   fetched `source.pages()` directly and wrote hashes via setPageHash —
   which targets `chapter_pages` rows that DON'T EXIST until a chapter is
   opened in the reader. Blobs landed unlinked; the done row demoted at
   the next integrity pass. (Tests had masked it by pre-seeding page
   rows.) The worker is now DB-first like the reader and persists the
   page list (+ page_count) before fetching.
2. **times_read inflated ~10x.** The readers persist completed=1 every
   500 ms while the user sits at the chapter end; every save bumped
   times_read. Guard: recordCompletion compares against the PREVIOUS
   HISTORY row's read_at (< 60 s = same session, no bump; none yet or
   older = bump). Comparing against read_progress instead eats the FIRST
   completion too — the reader stamps it milliseconds earlier.
3. **Merge could die on the chapters FK.** Step 4 copied the absorbed
   library row's last_read_chapter_id verbatim; when that chapter was a
   dropped duplicate the UPDATE violated the FK and rolled the whole
   merge back. The id is now verified to have survived ON the primary.
4. **Offline tab re-queried ready-offline every second.** Every worker
   tick emitted a fresh snapshot (new list identity) and the tab's
   listener re-ran its grouped query. Idle ticks no longer refresh at
   all, and identical snapshots are suppressed by an equality gate
   (wifiPaused/pinnedBytes/rows by chapterId+state+pagesDone+error).
5. **Library card cover referer could come from the wrong source** (the
   first link donated its referer even when a later link supplied the
   cover URL). Now paired with the supplying link.
6. **"N ตอนใหม่" badge double-counted mirror copies** of the same new
   chapter; now distinct chapter numbers.
7. **Download sheet was empty when the primary link has no chapters
   yet** (lazy probed link) — falls back to the first non-empty source.
8. **Novel downloads estimated at 8 MB/chapter** (quota over-refusal
   ~100x); novels now estimate 64 KB and the estimate is one query.
9. updates reload ran feed() twice; delete-sheet button reused the
   "ดาวน์โหลด N ตอน" label; dead updateAge helper removed.

Improvements: queued download rows are now pauseable; error-row resume
gets a fresh retry budget (queued-row resume keeps the strikes so the
backoff skip can't reset them); Settings source tile restructured
(switch on the row, icons below) to avoid narrow-screen overflow;
readers now stamp read_progress.read_at on completion.

Regression tests added: un-opened-chapter download, times_read spam
guard, merge-with-dropped-last-read, badge dedupe across mirrors, cover
referer pairing, novel estimate. 165 tests green.

## On-device QA (2026-10-18) — running findings

- **Riverpod scope crash, browse  detail (fixed, a3a1c75).** Opening any
  detail screen from a browse card red-screened with "dependencies were
  overridden but the provider is not": the push site overrode
  detailGroupProvider(-1) in a nested ProviderScope while
  detailControllerProvider (family, no dependencies declared) watched it —
  riverpod 2.6 asserts exactly this shape. Fixed by keying the controller
  family on a DetailKey (id / group identity) and dropping the nested
  scope entirely. dependencies: alone did NOT satisfy the assert.
  Test-env corollary: series_sources.source_id FKs the seeded sources
  table — fake sources in tests must use a seeded id (slow-manga etc.).
- **flutter_image_compress rejects 0-sized targets (fixed).** The
  pipeline's "no resize" passed minWidth: 0, minHeight: 0  the plugin
  threw CompressError(unknown): width and height must be > 0 for EVERY
  image  every blob silently stored as ORIGINAL bytes (.jpg), so no WebP
  q80 rewrite ever happened on-device. "No resize" now passes the parsed
  original dimensions; unknown dims skip compression. On-device re-verify
  after fix: fresh fetches land .webp (RIFF/WEBP magic), debug-gated
  IMGCOMP logs instrument the fallback. Per-page shrink remains the
  compress_test measurement (?58%, Docs/README).
- Left as-is: racing a fast programmatic slider jump to the very end can fire auto-next before the ~500ms completed-save tick lands, so the completed chapter restarts at the top on a later manual reopen (read row was page/0). Slow-scroll path saves completed=1 correctly; the DB truth never regressed, only the pill-vs-save ordering.
- **Android insertWithOnConflict(IGNORE) returns -1, the ffi test shim returns 0 (fixed, Bug #5).** TagsDao.getOrCreate / setForSeries treated any non-zero insert result as a rowid; on Android an ignored-conflict insert answers -1, so the first genuinely NEW tag name produced series_tags(tag_id=-1) -> FOREIGN KEY constraint failed -> every novel/manga detail with novel tags died with the generic error panel. Fix: only id > 0 is a rowid, otherwise fall back to the by-name lookup. Tests could not catch this: the sqflite ffi shim answers 0 on ignored conflicts (decision: no brittle -1 mock; on-device QA is the guard).
- **Live nekopost cinfo page items use INT pageNo + fileName key (fixed, Bug #6).** Real decrypted payload shape: {"pageNo":1,"fileName":"84749_..._1.jpg","width":2281,"height":1616} - pageNo is an int (fixture had it as string), pageName does not exist. The old `page['pageNo'] as String?` sort and `pageName ?? fileName` map cast threw TypeError on every image chapter, killing the candidate. Fix: _pageNo via double.tryParse('${page['pageNo']}'), _fileName prefers non-empty fileName then legacy pageName; empty file names keep the parse-throw path. width/height are free extra metadata (future polish).
- **Paged reader had NO fail-path UI (fixed, Bug #7).** manga-type chapters (incl. all nekopost image projects) route to PagedReaderScreen; its _open() catch swallowed errors into an eternal spinner + "1/0" chrome while webtoon/novel readers failed gracefully. Root cause of the "reader fail path never surfaces error panel" hunt: QA had analyzed the webtoon screen, but the mounted screen was the paged one. Fix mirrors the webtoon reader: _failed flag + error title + retry; regression test paged_reader_fail_test.dart (suite 167). Lesson recorded: confirm WHICH screen a route actually mounts before reading its code for a UI bug.

## On-device QA (2026-10-18, completion session) - findings + environment facts

- **Library tab went stale after a detail add/remove (fixed, Bug #8).** The
  bottom shell keeps all tabs mounted, so LibraryScreen.initState's one-shot
  load() never re-ran; DetailController.toggleLibrary wrote the DB but the
  card only appeared after an app restart. Fix: onLibraryChanged hook on
  DetailController, wired from the provider to
  libraryControllerProvider.load() - matching the controller's own
  "write through to the DB and reload" contract. Regression test
  library_refresh_test.dart (suite 168). Live-verified both directions.
- **Browse catalog has no offline fallback.** Under airplane mode the
  home catalog grid shows "no results" even though series rows exist in
  the DB - the grid renders only live-fetched latest lists. Acceptable
  for v1; a cached-catalog mode would be the polish.
- **reading_history rows appear only after a progress tick.** Opening a
  chapter and viewing page 1 without paging writes no history row (the
  completed/progress save path is the single write point). Do not use
  history presence as a "was this chapter opened" probe.
- **img-to-device coordinate rule misses.** The x1.2 rule (900x2000
  screenshots -> 1080x2400 device) is necessary but not sufficient:
  IconButton hit targets are smaller than they look (the search-field X
  swallowed a tap that "looked" centered), and one tap during a
  keyboard-dismiss relayout landed on the pre-relayout geometry. Rule
  that now works: screencap AFTER every layout-changing event, re-derive
  coordinates from the LATEST shot, and verify destructive/one-shot taps
  with an immediate screencap or DB read.
- **uiautomator dump on Flutter: bounds yes, text no.** Dumps list nodes
  with correct bounds but Flutter semantics expose almost no text
  content; use it for geometry only (the PNG-size trick or a screencap
  still judges content).
- **PNG size is a binary signal.** Byte-identical sizes between two
  screencaps = the frame did not change (caught a wedged ANR dialog and
  a not-yet-loaded screen without burning vision reads on every step).
- **Nekopost file host is osemocphoto.** Chapter image URLs serve from
  the osemocphoto host (not www.nekopost.net); the cinfo API host is
  what airplane-mode DNS-failured on in the Bug #7 log chain.
- **Nekopost novels get origin=''** (originForType covers manga kinds
  only) - carried from the known-issues register; tab filters unaffected.
- **adb push target paths under Git Bash need MSYS_NO_PATHCONV=1**, or
  /data/local/tmp/... gets rewritten to C:/Program Files/Git/data/...
  and the push fails with secure_mkdirs.
- **Emulator under a busy host (games running).** scripts/boot-emu-low.bat
  boots headless with a thread-affinity pin + BelowNormal priority and
  2048 MB guest. 2 pinned threads: boots, but SystemUI ANR-loops under
  UI driving (its own dialog becomes untappable). 4 pinned threads +
  BelowNormal: stable working floor; still strictly leftover CPU. The
  qemu process can be killed outright by host memory pressure (it
  happened once) - userdata-qemu.img survives, so just re-run the
  script. While an ANR dialog is wedged, `adb shell am broadcast -a
  android.intent.action.CLOSE_SYSTEM_DIALOGS` dismisses it without
  needing SystemUI's input pipeline.

## Release signing (v1.0.0 baseline, 2026-10-18)

- Release APKs are now signed with a dedicated keystore: certificate
  "CN=Star Codex, OU=Personal, O=DotJumpDot, C=TH", cert SHA-256
  c2e2b7ac4eff2f82f06731654e9af04ad9bd1f2329f3bd548637f9d552a0228b.
  Keystore + password live OUTSIDE the repo at
  %USERPROFILE%\.android\star-codex-release.jks and
  star-codex-key.properties (never committed; build.gradle.kts reads the
  properties via USERPROFILE and falls back to debug signing when the
  file is absent, so clean checkouts still build). .properties files:
  use FORWARD slashes in storeFile - java.util.Properties eats single
  backslashes as escapes (gradle then resolves a mangled relative path).
- BACK UP the keystore + key.properties (password manager + a copy off
  this machine). Losing it = every future release can no longer update
  over installed v1.0.0+ devices.
- Devices that had debug-signed test builds must uninstall first
  (signature mismatch).
- Releases go to GitHub Releases via gh (GH_TOKEN from git credential
  manager). Old releases are never auto-deleted; the "Latest" label just
  moves.
- Release asset naming: attach as StarCodex-<version>.apk (copy/rename
- the build output before gh release upload), not app-release.apk.

## v1.1.0 UX overhaul decisions (2026-10-18, user-requested batch)

- **Theme registry** (`core/theme/app_themes.dart`): 20 `StarThemeSpec`s,
  hand-picked primary/background per theme; component scheme derived via
  `ColorScheme.fromSeed` + explicit surface-container steps (lighter on
  dark, darker on light). Setting `theme` stores the spec id; legacy
  v1 values `dark`/`black`/`light` migrate in `themeById()` at runtime
  (no DB rewrite). `themeMode` is pinned to dark with a complete
  `ThemeData` per spec so the platform brightness can never fight the
  palette. Monokai/Monokai Night/Monokai Dark Soda/Sakura palettes come
  from CometStream `frontend/src/index.css`.
- **Fonts** (`core/theme/app_fonts.dart`): Google Fonts runtime only (no
  new deps, no assets). Setting `ui_font`; latin-only families are labeled
  in the picker (Thai renders with the fallback font per-glyph).
- **Shell**: bottom NavigationBar GONE. Left `NavigationDrawer` + per-tab
  `starAppBar` (hamburger opens the SHELL's Scaffold via
  `shellScaffoldKeyProvider` — inner tab Scaffolds shadow it otherwise).
  Edge-swipe gated by `nav_edge_swipe` (default OFF, user request).
  Search = `searchOpenProvider` overlay sliding from the top right over
  every tab; submit jumps to Browse + runs the merged search.
- **Browse enrichment**: listing payloads carry no status/tags/timestamps,
  so `BrowseRepo.enrichGroups` joins materialized series rows (by
  primary-title norm) AFTER the page renders — fire-and-forget from
  `BrowseController._enrichInBackground`, then a `copyWith()` re-emit
  mutates the same `SearchGroup` instances in place. Never await it in
  the fetch path: widget tests (FakeAsync) hang on the DB round-trips.
  `filterGroups` now enforces status/tags/type off the enriched fields —
  honest for any visited/added series.
- **Detail**: chapter tab bar replaced by a site-switch `PopupMenuButton`
  in the action row (more list height, user request); the selected source
  id lives in `_DetailBodyState`. `SeriesRepo.ensureSeries` now links ALL
  group members up-front (skip links owned by another series) — fixes
  "second site disappears after opening a merged card". Chapter sort
  default flipped to newest-first: `chapter_sort_<id>` now means
  `'asc'` = oldest (legacy rows were only ever `'desc'`, which now reads
  as the new default — no migration needed).
- **Readers**: one `ReaderControlDrawer` (endDrawer, drag-open disabled)
  holds slider/prev/next/picker + the full settings panel
  (`reader_settings_body.dart` replaces the old bottom sheet). The chrome
  menu button MUST open the drawer via a `GlobalKey<ScaffoldState>` —
  `Scaffold.of(context)` from the screen's own build context cannot find
  the Scaffold (it's below that context) and silently dead-ends.
- **Pull-to-continue** (`pull_next.dart`): replaces the 3 s countdown
  everywhere. Overscroll notifications accumulate into `PullNextTracker`
  (sqrt resistance, 130 px threshold webtoon/novel, 100 px paged); commit
  happens on `ScrollEndNotification` when armed. The next chapter is
  resolved lazily ONCE at the end (`_ensureNext`, re-entrancy guarded) so
  the pill knows "no next chapter" vs "keep pulling".
- **History-on-open**: `persistReaderProgress` upserts reading_history on
  EVERY throttled save (500 ms), not only completions;
  HistoryDao's ±60 s same-session guard keeps times_read sane.
- **Madara covers**: `_bestCoverUrl` prefers `data-src`/`data-lazy-src`
  over `src` and skips `data:`/svg placeholders — lazy tiles otherwise
  yield blank or WRONG-site covers (dark-manga/slow-manga QA).
- **DB v2**: one-time UPDATE moving untouched `total_quota_bytes`
  100 GB → 20 GB default (explicit user values survive). Defaults now
  5 GB cache / 20 GB downloads with numeric ±/input GB fields.
- **Merge/split hidden**: setting `hide_merge_split` (default ON) removes
  ผสานเรื่อง/แยกเรื่อง from the detail ⋯ menu (user finds them
  unnecessary but "nice to have").
- Reader pages/streaming behavior (doc 10/11 semantics: prefetch, resume,
  fallback) are untouched — only the chrome moved.

## New sources + detail compaction 2 (2026-10-18, second user batch)

- **bully-manga.com is NOT Madara** — custom static site. Dedicated
  `BullyMangaSource` (data/sources/bully/): listing `/genres/all[/<page>]`
  (`div.mc-card`, cover in `img.mc-img[data-src]`, type from
  `/static/images/<type>.svg`, chapter hint from first `.mc-ep-num`),
  search `/search?keyword=<q>` (filter out `-ep\d+$` chapter slugs the
  site's index also returns), detail via JSON-LD `ComicSeries` +
  `a.sh-genre` tags + `sh-badge-type`/`sh-badge-status` text badges +
  full `a.sh-ep` chapter rows (`data-title` = number; note the CTA
  anchors `sh-btn-read/latest` share ep hrefs but carry NO data-title —
  that's why the parser keys on data-title), pages from the chapter
  page's `IMAGE_MAP = [...]` JS array, relative Thai chapter stamps
  ("N สัปดาห์") parsed to epoch ms. Fixtures under test/fixtures/
  trimmed from the live pages.
- **fin-manga.com IS the ts theme** → plain MadaraSiteConfig
  (seriesUnderMangaPrefix false, search works — verified live; a
  zero-hit query renders CSS-only hits, don't be fooled when probing).
- **db v3**: `case 2:` inserts the two new source rows (INSERT OR
  IGNORE). Dart switch cases do NOT fall through — `case 1:` ends with
  `continue next;` chained into `next: case 2:` so v1→v3 upgrades run
  BOTH migrations (round-trip tested in db_test).
- **Detail compaction 2**: เรื่องย่อ toggle lives in the hero under the
  chips (IntroductionToggle, 2-line truncated snippet so the hero stays
  within cover height); the full text slides open below the action row
  (IntroductionExpansion + AnimatedSize). The chapter search field +
  sort arrow moved onto the vacated row — ChapterList is a bare list
  receiving `query` from the detail body.
- On-device visual QA of the new sources + this layout is DELIBERATELY
  deferred to the next (vision-capable) session per the user.

## v1.1.0 era invariants (2026-10-18/19, UX rounds + release)

- **Covers**: slow-manga serves AVIF uploads (Flutter has no decoder, no
  server negotiation) and 404 WP thumbnails (sized AND full-size gone).
  `_bestCoverUrl` (madara) + `_cleanUrl` (bully) skip `.avif`;
  `CoverThumb(url, referer, fallbacks)` walks sized → un-suffixed
  full-size → sibling sites' covers and never fetches avif/svg/data:.
  `SearchGroup.dbCoverUrl` (from enrichGroups) is the card's last resort
  after cross-probe links a site whose listing wasn't in the feed.
- **Background materialization** (`BrowseRepo.materializeIncompleteGroups`):
  cards with `needsMaterialization` (no date or no renderable cover) get
  the open-card path run budgeted (8/call, session-memoized by primary
  URL), re-enriching just the finished card. Enrichment looks up the
  series row by the tile norm THEN its `latinOnlyNorm` (solo bully cards
  with Thai-suffixed titles materialize under the Latin norm).
- **Probe Latin retry** (`SeriesRepo._probeMatches` +
  `latinOnlyNorm(raw)`, < 12 chars → null): "English title + Thai
  subtitle" listings link to the series after full-title bands fail.
  Linking-only — browse card merging keeps the strict bands (sequels
  like "Solo Leveling Ragnarok" stay in the similar band and refuse).
- **db v4**: `library.last_seen_at` (visit stamp, 0 = pre-v4 "never
  visited" treated as NULL). New chip = chapters with uploaded_at >
  max(last_read_at, last_seen_at); never-read/visited ⇒ ALL dated
  chapters are new; stamped in `_buildVm` AFTER the stale-link refresh.
  New-chipped cards partition to the top of every library sort.
- **Nekopost list rows**: `listChapter` carries `chapterNo` (STRING) +
  `releaseDate`; `listProject` carries `noChapter` + `updateDate.String`
  (sql-null struct) → `SourceSeries.lastUpdatedMs`
  (SearchGroup prefers the DB stamp, falls back to listing stamps).
- **History grouping** (`history_group_series`, default on):
  `collapseBySeries` → one row per series, min–max range, tap resumes
  latest read, long-press deletes the series' whole history.
- **Thai status wording**: UI shows กำลังแปล; the raw site value
  กำลังเข้า remains mapped in bully `_normalizeStatus` (it is a site
  string, not UI text).
- **Release v1.1.0** (tag on 3989c44): 1.1.0+3, release-signed APK
  `StarCodex-1.1.0.apk`, English notes with SHA-256; gh authenticated
  via the PAT from `git credential fill` (no interactive login here).

## Doujin (18+) scope + site-filter race (2026-10-19, third user batch)

- **Adult sources are scoped, not merged**: `adultSourceIds` in
  source_registry = {ntr-manga, doujin-lc, hentaithai, miku-doujin}.
  The MAIN `browseControllerProvider` is constructed with
  `allowedSourceIds` = non-adult ids, and `adultBrowseControllerProvider`
  with the adult set — "all" in either scope means only that scope
  (`_effectiveSourceIds`; an out-of-scope-only selection resolves to the
  `__no_source__` sentinel, NEVER to "all sources" because the repo
  treats an empty set as no filter). BrowseScreen takes `adult: true`,
  filters its site sheet + filter sheet through the scoped provider, and
  the search overlay routes by current tab (tab 5 = adult). Never add an
  adult source to the main feed — the user explicitly wants them on a
  separate page.
- **Site-filter race**: every chip toggle fired an UNGUARDED `_replace`;
  an older fetch finishing last overwrote the newer filter's results
  ("select bully → Done → feed flips back to slow-manga"). Fix:
  `_fetchSeq` monotonic sequence — `_replace`/`loadMore` capture it and
  DROP superseded completions (regression test with a first-call-delayed
  FakeSource). The sheet queues toggles on a 300 ms debounce and flushes
  on Done AND on dispose (outside-tap close must not drop changes).
- **doujin-lc = CLASSIC Madara**, not ts: config `classicLayout: true` +
  `archivePath: 'doujin'`. Archive rows are `.page-item-detail` (a stray
  `.c-tabs-item` wrapper spans the WHOLE listing panel — never select
  it); search rows are `.row.c-tabs-item__content`; union selector +
  URL-dedupe covers both. Detail: `.post-title h1`,
  `.post-content_item` label/value (Status/Type), `.genres-content a`,
  `li.wp-manga-chapter a` (date span often INSIDE the anchor — stripped
  from the label). Pages: `.reading-content img` with data-src (base64
  svg placeholders in src are filtered).
- **miku-doujin / hentaithai are one-shot engines**: series page IS the
  reader → detail() returns exactly ONE chapter whose URL is the series
  URL; pages() scrapes inline imgs (miku `#manga-content img[data-src]`,
  hentaithai `img` filtered to host *.hentaithai.net + path /thai/).
  hentaithai URLs come protocol-relative with mixed case
  (`//HentaiThai.net/t51996`) — normalized through Uri (host
  lowercasing). Neither has native search (miku ignores ?s=;
  hentaithai uses a Google CSE form) — search() throws notFound, browse
  via latest()/genres. hentaithai homepage feed is single-page
  (latest(page>1) = []).

## 2026-10-19 — Doujin QA round: Cloudflare fingerprint block + reader invariants

- **Cloudflare TLS-fingerprint blocking is REAL and unfixable in-app**
  (miku-doujin + doujin-lc): their WAF returns an "Attention Required!"
  403 for Dart's TLS stack while EVERY browser/curl request passes —
  probed UA variants (mobile/desktop/no-header), Accept on/off,
  HTTP/1.1, `www.` and apex hosts, plain `http://` (301s back). Windows
  curl passes because it links Schannel (browser-like fingerprint);
  dart:io cannot shape its ClientHello. If a future session is tempted
  to "fix the 403": it is not headers, not UA, not the URL. Both
  adapters are correct (fixture-tested) and seed DISABLED (db v6,
  `_seededDisabled`); users can re-enable in Settings. hentaithai, by
  contrast, works fine — it merely EMBEDS Cloudflare's benign
  `challenge-platform/scripts/jsd/main.js` snippet on normal pages,
  which the old challenge sniff false-positived on. The sniff now lives
  in `source_api.looksLikeCloudflarePage` (shared by all 5 adapters) and
  only reacts to actual challenge/block bodies (`Just a moment`,
  `Attention Required`, `_cf_chl_opt`, `cf-browser-verification`) — do
  NOT re-add bare `challenge-platform` to it.
- **db v6** (append-only): `UPDATE sources SET enabled = 0 WHERE id IN
  ('doujin-lc','miku-doujin') AND enabled = 1`. Fresh seeds insert them
  with enabled 0. Settings live-registry count is now 9 (was 11).
- **Reader mode flips apply LIVE**: `replaceWithResolvedReader`
  (reader_router.dart) re-resolves `reader_mode_<id>` after a drawer
  change and pushReplaces the route when the resolved screen differs;
  each reader saves progress first (webtoon `_atEnd`/paged last-page/
  novel ≥97% completion preserved) so the swap resumes in place. A
  no-op when the resolution lands on the same screen (e.g. manga +
  'paged' while already paged).
- **Paged reader memoizes page futures** (`_inflight`, webtoon parity):
  PageView disposes off-screen slot State, so without the memo every
  turn — including going BACK — re-resolved and flashed a spinner.
  `_prefetchFrom(page)` queues `reader_prefetch_ahead` pages ahead on
  every page change; failures are evicted so Retry still works.
- **Doujin 18+ is drawer index 1** (under ค้นหา), Settings index 5 —
  `shell._pages`, `app_drawer`, and `search_overlay.adultTab` must move
  together. NTR-manga listing tiles carry NO date markup at all (only
  chapter + rating); card dates come exclusively from background
  materialization (budget raised 8→12), so they fill a few per refresh.

## 2026-10-19 — Site-sheet rows + OLED theme family

- **Site sheet = one row per site** (source_filter.dart): leading
  `_SelectDot` (the ONLY thing that changes on toggle — rows are
  full-width and never resize), `SourceDot` identity color, name, then
  display-only type pills from `sourceContentTypes` (source_palette.dart
  — a hint map, NOT a filter; sources can carry more). Labels use
  `browse.type_short.*` (the compact มังงะ/นิยาย family — `browse.type.*`
  is the long "มังงะญี่ปุ่น" set used by the filter sheet). List capped
  at 50% screen height with its own scroll; long-press → genre browser
  unchanged; debounce/Done/drop-on-dispose unchanged.
- **OLED themes** (`oled_white|red|orange|pink|green` in starThemes):
  accent + true #000 bg AND `surface: #000000` — the StarThemeSpec
  default surface (0xFF26262B) is the READER background and would glow
  grey against an OLED scaffold; always override it for black themes.

## 2026-10-19 — Webtoon scroll-anchor invariant

- **Height corrections above the viewport MUST re-anchor the scroll
  offset.** Lazy slots hold a 1.9× width estimate until decoded; slots
  ABOVE the viewport only decode when you scroll BACK UP into them
  (below-viewport pages load after you pass them, which is why
  scrolling down was always smooth). When such a slot's real height
  replaces the estimate, everything below shifts — mid-drag that reads
  as "stuck then jumps" (worst after resuming mid-chapter: everything
  above the resume point is unmeasured). Fix: `heightAnchorDelta`
  (reader_progress.dart) returns the resize delta only when the slot is
  ENTIRELY above the viewport top; the reader shifts the offset by it
  post-frame (after the extent updates, so the clamp is against the new
  max). Straddling slots take the one-time small shift.
- `PageSlot` no longer clears the memory cache on dispose (same fix as
  the paged reader): scroll-back re-decodes caused placeholder flashes;
  `cacheWidth` keeps entries small and the framework LRU evicts.

## 2026-10-20 — Browse sort orders (filter sheet)

- `BrowseSortOrder` (browse_merge.dart): latestUpdate (DEFAULT — the one
  deliberate exception to L1 "defaults OFF"; the list opens
  newest-update first per user request 2026-10-20), oldestUpdate,
  chaptersDesc, chaptersAsc. Session-only like every other filter.
- `sortGroups` is STABLE by original position (never trust List.sort
  with ties — enrichment re-emits would shuffle undated cards) and puts
  unknown-key groups (no date yet / no chapter hint) LAST in BOTH
  directions — an unknown must never claim newest/oldest/most/fewest.
  It runs on the filtered view in browse_screen, never re-fetches;
  infinite-scroll pages interleave by key, they don't append.
- "Popular" is intentionally absent: probed 2026-10-20 — slow-manga
  search returns identical tile order with `m_orderby=views` and
  `order=popular` (the ts theme ignores ordering params on `/?s=`;
  archive byte-diffs were nonces), and no source (nekopost included)
  exposes view counts. Nothing honest to sort by.

## 2026-10-20 — Search-card dates: direct row→card write; merges carry enrichment

- A ts search tile carries NO date; the only source of a browse card's
  last-update stamp is the materialize pass (detail → chapters'
  uploaded_at → series_sources.last_updated_at). That pass was
  budget-capped (12 fetches/refresh over the first 40 groups): fine for
  scoped feeds, hopeless for big searches (user report: Overgeared
  cards dateless while the detail page showed every chapter stamp).
  The DETAIL fetch is now unbudgeted — one sequential fetch per
  incomplete card, persisted, session-memoized (once ever); `budget`
  (still 12) caps only the cross-source probe.
- NEVER attach enrichment by title-norm lookup when the row id is
  already known: materialize calls `_applyRowToGroup(g, row)` directly.
  Tile norms and row norms legitimately diverge — each site's Thai
  subtitle differs ("จ้าวนักสู้กระทันที" vs "จ้าวแห่งยุทธภัณฑ์"),
  "(Remake)" is stripped from the row norm, and latinOnlyNorm needs
  ≥12 chars so short Latin titles have no fallback. enrichGroups' norm
  path stays only for cards whose rows predate the session.
- mergeIntoGroups/mergeGroupLists rebuild every existing group as a
  fresh SearchGroup; `_carryEnrichment` copies the db* fields across,
  or the next infinite-scroll page erased all earlier cards' dates.

## 2026-10-20 — Reader smoothness invariants + backfill concurrency

- Image cache: `PaintingBinding.instance.imageCache.maximumSizeBytes =
  300 MiB` in main(). Framework default 100 MiB holds only ~8–12
  decoded webtoon pages, so scrolling back up evicted and re-decoded
  pages the user had JUST seen (spinner flash). OS memory-pressure
  still clears the whole cache, so the larger cap is safe.
- The reader screen keeps a per-chapter `_pageFiles` memo and passes
  each slot `initial:` — a slot REBUILT after dispose must render its
  image on frame one. FutureBuilder without initialData flashes the
  placeholder even when the file is already on disk.
- Height fix-ups: when the anchor correction's target offset fits the
  CURRENT extent, jump the offset BEFORE `setState` of the new height —
  the relayout frame then sees height+offset together (zero shifted
  frames). Post-frame jump remains only for the grow-the-extent case.
  Unknown-dim slots estimate from the chapter's OBSERVED average aspect
  after 3 resolved pages (`observedAspect`), not the flat 1.9 constant
  — fin-manga strips run far taller and the constant compounded every
  correction into visible shake (user report, ch.1 first read).
- `materializeIncompleteGroups` runs 6 concurrent workers. The
  pending/memo registration happens UP FRONT (before workers start), so
  overlapping callers can't double-fetch. Sequential dating was ~1
  card/second — big searches only ever filled their first 30–40 cards
  (user report). safe_http's per-host limiter stays the politeness gate.
- hentaithai series stayed undated after a full pass (0/5 links) —
  either its detail fetches fail or its pages expose no parseable
  chapter stamps. Probe before assuming either.

## 2026-10-20 — Cover disk cache: blob_urls index (db v7)

- `ImagePipeline.fetchAndStore` MUST download before its content-hash
  dedup fires (hash is of the original bytes). Reader pages never
  notice — chapter_pages answers by URL first — but covers went through
  the SESSION-only CoverCache, so every app start re-downloaded every
  cover to dedupe against itself (user report 2026-10-20).
- `fetchAndStoreIndexed(url)` (covers only; CoverCache + the
  series.cover_hash detail path): checks blob_urls → disk hit with
  LRU touch; miss (first fetch OR LRU-evicted blob — store.exists
  checks row AND file) → fetchAndStore + upsert the index row. Reader
  pages stay on plain fetchAndStore.
- Staleness tradeoff accepted: a site replacing a cover AT THE SAME URL
  serves the indexed copy forever. WP uploads change filename on
  change, so this is near-zero risk; revisit only if a source is
  observed reusing URLs for new content.
- `orphanHashes` is DEAD CODE (nothing calls it — the janitor's
  integrity pass only drops rows-without-files) but its query now keeps
  blob_urls-referenced blobs; any future orphan sweep must too:
  series.cover_hash pins only the DETAIL cover, listing-tile covers
  live solely in the URL index.

## 2026-10-21 — Oversized-page slicing + popular feed + offline catalog

- **GPU band slicing**: pages taller than `ImagePipeline.gpuBandThreshold`
  (8192) CANNOT render as one image — Android's max texture size is
  commonly 16384 (slow-manga serves 800×25049 strips → black void; the
  14373px ones passed, which is why only some chapters broke). The
  native slicer (`star_codex/image_slice` channel in MainActivity,
  BitmapRegionDecoder) returns ≤4096-px JPEG bands; they persist in
  `page_bands` (db v8) keyed by the PARENT blob hash → sliced once
  forever (unless size-evicted: band-file check per row, re-slice
  self-heals). Both readers render bands stacked; the slot's layout
  height still comes from the PARENT dims, so anchoring math is
  unchanged. Cached pages fetched before dims were stored (null
  height) skip slicing until their next refetch. The WebP compressor
  returning EMPTY for these images is the same size limit — the
  pipeline already falls back to storing the original.
- **Popular feed**: `Source.latest(popular:)` — honored only by the
  madara archive (`order=popular`, probed: genuinely different list);
  every other engine accepts-and-ignores. Persisted setting
  `browse_feed_popular`; search/genre never reorder (probed: the ts
  theme ignores ordering params on `/?s=`).
- **Offline catalog**: `_replace` falls back to `repo.cachedCatalog()`
  (series rows + links → SearchGroups, DB-only) ONLY in latest mode
  when every source failed; banner + `state.offline`, endReached (no
  pagination offline). Recovery on next refresh clears it.
- **Slider-jump**: `_goTo`/`_goPrev` in all three readers AWAIT the
  progress write before the route swap.
- **Deferred**: OS-level background downloading needs a foreground
  service (new dep: workmanager/flutter_foreground_task + POST_
  NOTIFICATIONS runtime permission) — must be verified on-device
  before shipping; batch enqueue itself already existed (download
  sheet: unread / next 10 / all / range).

## 2026-10-21 — On-device QA round (feature batch)

- Offline fallback raced: mount fires TWO overlapping `_replace`s; the
  superseded one's fallback attempt returns false (`seq != _fetchSeq`)
  and FELL THROUGH to its stale empty-state emission, clobbering the
  winner's offline catalog (intermittent — order-dependent). Fix: the
  non-fallback emission re-checks `seq != _fetchSeq` after the fallback
  attempt. Verified stable across 3 offline cold starts + recovery.
- ล่าสุด/ยอดนิยม moved into the filter sheet (ลำดับฟีด section) per
  user request — the feed stays clean; the choice persists via
  `browse_feed_popular`.
- Band slicer verified live: slow-manga 800×25049 ch.67 now renders
  (was a solid black void); content flows continuously across band
  boundaries. hentaithai cards show CDN-path dates on-device.

## 2026-10-21 — Sort-section merge + fling-preserving anchors

- ONE ordering section: BrowseSortOrder.popular joins the sort chips;
  `feedPopular` is now derived (filters.sort == popular). setFilters
  special-cases crossing into/out of popular with a full refetch (it is
  a server fetch param, not a view sort); sortGroups returns popular
  groups UNTOUCHED — any client re-sort would erase the servers'
  popularity order. The old ลำดับฟีด section + setFeedPopular are gone;
  `browse_feed_popular` still seeds/persists the choice.
- **jumpTo during ballistic scrolling KILLS the fling** — anchor
  corrections landing mid-fling (late resolvers above the viewport)
  stopped the scroll dead and read as "laggy scrolling". Use
  `ScrollPosition.forcePixels` (protected; framework uses it for
  pointerScroll/nested scrolling — value pre-clamped, lint ignored at
  the one call site) to shift pixels while the activity continues.
- Decode `cacheWidth` must cap at the SOURCE width: decoding an 800px
  strip up to screen width (~1080px on 2.6-2.8dpr phones) costs ~1.7×
  the pixels for zero sharpness — visible fling jank on manhwa.

## 2026-10-21 — Webtoon scroll: band heights + batched fix-ups

- Band slices MUST reserve height from page_bands dims at BUILD time.
  Without an explicit height each ExtendedImage band sizes itself after
  its decode lands — a 7-band page relayouts the Column (and everything
  below it) up to 7 times, all while the user flings. Exact-height
  reserve kills that entirely.
- Height fix-ups batch per frame (_pendingDims + post-frame flush): ONE
  relayout + ONE anchor shift (summed heightAnchorDelta) instead of N
  setStates when several pages resolve in the same frame. The anchor
  shift keeps the forcePixels semantics (pre-clamped, fling continues).
- precacheImage-based decode-ahead is NOT viable with extended_image:
  cacheWidth routes to ExtendedResizeImageProvider (its own obtainKey),
  so a standard ResizeImage precache would double-decode.

## 2026-10-21 — Paged reader decode cap

- _PageSlotPaged had NO cacheWidth: every page decoded at full source
  resolution while PageView (allowImplicitScrolling) keeps ±1 neighbors
  built — three full-res decodes raced every swipe = the "manga mode
  side slide" lag. Cap = min(sourceWidth, 2× screen px): portrait
  pages are width-limited under BoxFit.contain (≤1080 sources decode
  native), wide double-spreads are height-limited AND zoomed — the 2×
  headroom preserves their zoom detail. GestureConfig.inPageView is
  for the package's OWN ExtendedImageGesturePageView — meaningless
  with a standard PageView (checked, not applicable).

## 2026-10-21 — Reader exit must restore system bars at reverse-start

- Both immersive readers (webtoon + paged) hid the bars in initState and
  restored them ONLY in dispose — dispose runs after the pop transition,
  so the revealed page's top inset changed while fully visible: the whole
  detail page shifted ("warpy" pull-and-retract on back, user report).
  Invariant: restore on AnimationStatus.reverse of the route's primary
  animation (hooked once in didChangeDependencies); dispose restores only
  when _barsHidden is still set (un-popped replacement exits — chapter/
  mode switch — never run reverse). immersiveSticky also self-rehides on
  Android, which is why the replacement-order flash was never visible.
- Detail loading state is a SKELETON (DetailSkeleton), matching the
  browse convention (flat surfaceContainerHighest, no animation —
  FakeAsync-safe). New screens: spinner → error only, never a bare
  CircularProgressIndicator for structured content.

## 2026-10-21 — Pipeline work must stay off the UI threads

- First-read scroll freezes (user report) were load-pipeline work on
  hot threads, not decode/network themselves: (1) `sha256.convert` over
  full page bytes is PURE DART on the main isolate — ImagePipeline
  buffers ≥256 KB hash via `Isolate.run` (`_hashOf`; covers band
  slices); (2) MethodChannel handlers run on Android's platform MAIN
  thread — MainActivity's slicer now does BitmapRegionDecoder work on a
  `kotlin.concurrent.thread` worker and posts the exactly-once reply via
  `Handler(Looper.getMainLooper())`. flutter_image_compress already runs
  on its native 8-thread pool. Rule for any new pipeline step: name the
  thread it runs on; if it's the Dart main isolate or the platform main
  thread and costs >1 ms, move it.
- Blur-up/240p-then-HD (asked 2026-10-21): NOT server-side — the source
  sites serve one size per page URL. Possible local variant (decode a
  low-width pass first, swap the full decode in later) is deliberately
  NOT implemented yet; it's the next lever if real-phone first-read jank
  persists after the threading fixes (splits the raster texture upload).

## 2026-10-21 — Webtoon crop/zoom invariants

- Crop = slot WIDTH, not clipping: ListView children cannot exceed the
  cross-axis extent (constraints clamp them), so the zoomed slot lays
  out inside a per-item OverflowBox (minWidth=maxWidth=slotWidth) and
  the viewport's own clip crops it. Horizontal position is an Alignment
  (2*cropX-1) — X is a RENDER state, never a pan gesture: "can't go
  left/right" is structural, not a locked flag.
- Pinch uses a raw-pointer Listener (no gesture arena entry) — single-
  finger scrolling must keep winning the arena (that's why Interactive-
  Viewer/GestureDetector-onScale were rejected). On 2nd pointer down:
  jumpTo(offset) kills the in-flight drag + physics flips to
  NeverScrollable for the pinch; incremental zoom = current ×
  (dist/lastDist), hidden-left px held CONSTANT so the strip point under
  the start focal stays put.
- Zoom changes rescale _heights by the zoom ratio AND the scroll offset
  post-frame (anchor × ratio, clamped) — heights derive from _slotWidth
  (= screen × zoom), so the estimate/fix-up math needs no other change.
- Auto-detect: column MEAN luminance over the full page height,
  threshold 40 (bars ≤5, artwork ≥138 measured on ch.96) — immune to
  the watermarks baked onto the bars (they lift a bar column's mean to
  ~24 max) and to dark artwork touching the column edges. Windows only
  0.2–0.95 wide count as letterboxed. Decoded at 64px wide via
  instantiateImageCodec(targetWidth:) — one-shot per chapter.
- Crop persists per chapter (reader_crop_ch<id>, empty = off) — NEVER
  global: normal chapters must stay full-width (user requirement).

## 2026-10-21 — OverflowBox in slivers MUST use deferToChild

- The crop window's OverflowBox went all-black on device. Two stacked
  causes: (1) its own height derives from the minHeight override — `0`
  under the ListView's unbounded main axis sized the item to zero
  (fixed by passing the slot's real height into minHeight/maxHeight);
  (2) the DEFAULT `OverflowBoxFit.max` sizes the box to
  `constraints.biggest`, which under that same unbounded main axis is
  INFINITE — a non-finite render-object size paints NOTHING, silently
  (no exception surfaced under Impeller). Fix: `fit:
  OverflowBoxFit.deferToChild` → size = child clamped by parent
  (viewport width × slot height) — exactly the crop window. Verified
  on the emulator (ch.96 letterbox → full-bleed artwork, scroll
  intact). Rule: OverflowBox inside a sliver (unbounded main axis)
  MUST set deferToChild or carry a bounded parent.

## 2026-10-21 — Crop lock + ViewZoom (website-style pinch)

- The per-chapter CROP has NO gestures by design (user: sliding into
  the bars = "not locked"): set it via the drawer sliders / auto-detect;
  after that the window is immutable until changed in the drawer. The
  earlier one-finger horizontal drag + two-finger window pan were
  REMOVED (emulator proof: hard h-swipe → zero pixel diff).
- Webtoon pinch = ViewZoom: a paint-level Transform over the ListView
  (Matrix4 translateByDouble/scaleByDouble — the plain translate/scale
  are deprecated on 3.47). NEVER a layout zoom: the old pinch changed
  ReaderCrop.zoom per move → whole-strip relayout + scroll re-anchor =
  vertical shaking + top-left anchoring. ViewZoom anchors the CONTENT
  point under the pinch-start focal to the moving focal, clamps the
  translate so scaled content always covers the viewport (dx∈[W(1−s),0],
  dy∈[H(1−s),0]), is TRANSIENT (no persistence — exits by pinching to
  ≤1.01), and while active the list physics stay frozen with one-finger
  pan feeding ViewZoom.panBy. Crop zoom (layout) and view zoom (paint)
  compose.
- Paged reader: PageView physics freeze when (a) two pointers are down
  (pinch intent — the pinch's first sideways motion used to lose the
  arena to the page drag and flip the page) or (b) the current image's
  ExtendedImageGestureState.gestureDetails.totalScale > 1 (zoomed pages
  pan inside the slot instead of sliding). Synced from a raw Listener
  on pointer down/up/cancel edges (pointer COUNT tracked; totalScale is
  the public zoom read; initialScale is 1.0 by default).

## 2026-10-22 — Browse card date freshness (staleness re-check)

- The browse card stamp is the FRESHEST of the DB-enriched date and the
  listing-carried stamps (`SearchGroup.lastUpdatedMs` = max). NEVER make
  the DB date win unconditionally again — it shadows a fresh nekopost
  listing stamp with a stale persisted one.
- ts/madara listing tiles carry NO timestamps (their archive pages have
  zero time strings; the site's "16 ชั่วโมงที่แล้ว" lives only on the
  homepage grid we don't parse). Detail chapters are the ONLY fresh date
  signal for these sources — so the materialize pass re-checks any card
  whose date is older than `BrowseRepo.dateStaleAfter` (6 h) via
  `SeriesRepo.refreshDetail` (ALWAYS fetches — `ensureSeries` skips the
  detail fetch once the link exists, which is what froze the dates).
  Attempts are memoized per primary URL with a timestamp
  (`_materializedAt`), so pagination/filter re-presentation stays free
  within the window. Cross-probe stays an incomplete-card-only extra
  (budgeted); the detail fetch itself stays unbudgeted — safe_http's
  per-host limiter is the politeness gate.
- Consequence: the first browse/search refresh after ≥6 h fires one
  detail fetch per stale card (6 concurrent workers, host-paced). That
  is the intended freshness cost for a personal-use app.
- Date PRECISION on the same day (emu-verified, commit ed219ab): ts
  chapterdates are DATE-ONLY ("ตุลาคม 21, 2026" — all 364 slow-manga
  rows probed live carry no clock time; the site's own "16 ชั่วโมงที่
 แล้ว" grid label comes from internal timestamps). parseSiteDate
  anchors date-only strings at LOCAL 20:00 (evening drop cluster — the
  site's 16 h label back-solves to ≈19:16 posting; UTC-midnight's
  07:00 anchor overstated every fresh chapter ~13 h into "1 วันที่
 แล้ว") and parses relative Thai/English stamps ("16 ชั่วโมงที่แล้ว",
  "3 days ago" — the trailing ที่แล้ว/ago marker is REQUIRED so date
  fragments can't match; relative beats absolute in matcher order).
  Bound: morning drops understate ≤~12 h but stay in the hours bucket.
  Emu result: Fated Villain/High Martial Arts/Investors/Solo Max all
  read 16 ชั่วโมงที่แล้ว, identical to the site grid.
- GRID-HEAD FEED (same day, commit b3ac077): the ts sites' chapterdates
  are date-only AND lag (site tz behind ICT), so date-anchoring alone can
  never match every site — the homepage recent grid is the authority
  (server-rendered order + live relative labels: `.chfiv .fivtime` on
  go/dark/fin/up, `.epxdate` on slow-manga). latest() page 1 = grid
  entries (series-linked ones injected whole) + archive tail deduped;
  chapter-linked grids lend stamps to archive tiles BY TITLE NORM
  (normalizeTitle both sides — grid `.tt` text vs tile title). Rules:
  (a) recentStamps() is best-effort — a failed/empty grid MUST degrade to
  archive-only, never fail the feed; (b) popularity sliders share
  `.listupd .bsx` but carry no time label — the stamp check excludes
  them; (c) parseRelativeStamp (bare labels, seconds) never requires the
  ที่แล้ว/ago marker, parseSiteDate still DOES; (d) the stale re-check
  prefers a grid hit and never REGRESSES a link to an older stamp;
  (e) engines `implements Source` need the recentStamps stub explicitly.
  Bully = custom engine, grid-head still open. Nekopost listings already
  carry stamps — no-op there.
- BROWSE CARD INTRO (2026-10-22, commit b9b535c): the card's leftover
  space under the chip row shows the series description (2 lines +
  ellipsis). `SearchGroup.dbDescription` is filled from the MATERIALIZED
  row (browse enrichment + offline catalog) and carried across group
  rebuilds like the other DB-enriched fields — listing-only series have
  no description until their row exists.
- BROWSE CARD LAYOUT (2026-10-22, commit 3b234c3): browse chips use the
  COMPACT site label (shortSourceName: the generic "Manga" word is
  dropped — "Slow Manga" → "Slow"; full names stay in the site sheet
  and detail screen) so 3 merged sites fit on one chip line, 5 on two.
  The card intro takes as many lines as FIT beside the 128 px cover: the
  budget is measured (title line count via TextPainter + the rows the
  chip labels wrap into), clamped to 2..4, then ellipsized. Measurement
  errors only shift the line count — the column height is natural, so
  nothing can overflow.
- GRID FAMILIES (2026-10-22, live probe): the homepage grid has THREE
  shapes, not two. Family A = `.listupd .bsx` + `.fivtime` (go, up, dark,
  fin). Family B = `.epxdate` on a chapter-linked tile (slow-manga).
  Family C = ntr-manga's OWN markup (`div.ntr-upd-grid` with
  `ntr-upd-card` tiles and an `ntr-upd-eptime` stamp like
  "8 minutes ago") -- the Madara parser finds no `.bsx`/`.fivtime` there,
  so ntr-manga's Doujin feed still uses the archive order. Its stamps
  are already in a parseable form, so family C is a small follow-up.
  Live probe counts (2026-10-22): go bsx=19/fivtime=12, slow
  bsx=59/epxdate=60, up bsx=27/fivtime=20, dark bsx=19/fivtime=12,
  fin bsx=19/fivtime=12, bully bsx=0/fivtime=0/epxdate=0.
  The per-site reference now lives in Docs/SOURCES.md.
- DOC AUDIT (2026-10-22): every doc was re-checked against the CODE, not
  just re-versioned. Real errors found and fixed: README said the main
  feed has 9 live sources (it has 7 -- the other 2 are on the Doujin
  page); README said API 23 while the merged manifest says minSdk 24
  (Android 7.0); ARCHITECTURE said "five manga websites", listed the
  deleted compress_test/ folder, and its DB table was missing
  blob_urls/page_bands; BUILD.md was still titled "Manga Reader" and
  had no signing step; HOW_TO_RUN.md had no emulator section and
  omitted fin-manga from the smoke test; QA-ON-DEVICE.md linked a
  non-existent qa/shots/ folder. Lesson: a doc claiming a NUMBER must
  be checked against the code, not against the last release.
- PLAN_NOTES ENCODING (2026-10-22): this file carried 3 stray cp1252
  em-dash bytes (0x97) that made it invalid UTF-8. Repaired by
  replacing only the standalone 0x97 bytes -- 0x97 is also a UTF-8
  continuation byte inside Thai text, so a blind global replace
  CORRUPTS the Thai sections. Replacements must be sequence-aware.
- READER CHROME CARRIES OVER (2026-10-22, v1.3.1): the reader hides its
  header on a tap. A chapter switch (pull-to-next / next-chapter
  button / picker) REPLACES the route with a FRESH reader screen, so
  the new screen must be told the chrome state explicitly --
  `chromeVisible` is a constructor parameter on ReaderScreen,
  PagedReaderScreen and NovelReaderScreen, and
  `replaceWithResolvedReader` forwards it. A new reader defaults to
  visible; anything that swaps chapters must pass the current value.
  Rule: any new reader entry point takes the state, it never reads it
  from a global.
- THREE-STATE CHAPTER DOT (2026-10-22, v1.3.1): the chapter row's
  read-state circle sits in `leading` (in front of "ตอนที่ N"), not in
  `trailing`. Three states, all the SAME size (10 px -- the first pass
  at 14 px read as a blob next to the title; the websites' own
  indicator is smaller): unread = hollow ring, reading = solid dot in
  `colorScheme.tertiary`, read = solid dot in `colorScheme.primary`
  with a check inside it (icon size = dot size - 4, so the check never
  outgrows the ring). BOTH colors are theme-derived (the user asked
  for that explicitly) but reading and read must never be confusable:
  `tertiary` was probed against all 26 themes and is always distinct
  from `primary` (min RGB distance 48, contrast >= 5.59 vs background).
  `secondary` was REJECTED for this (nord distance is only 35).
  The ListTile needs `minLeadingWidth: 0` + a small
  `horizontalTitleGap`, otherwise the default 40 px leading slot
  leaves a wide gap and the dot looks detached.
- PROGRESS ROW STATES (2026-10-22, v1.3.1): `read_progress` rows are
  (a) absent = never opened, (b) present with completed=0 = opened and
  read for a moment ("on reading"), (c) present with completed=1 =
  finished. `ChaptersDao.saveProgress` is STICKY: a finished chapter
  stays finished and keeps its ORIGINAL `read_at` -- re-opening a read
  chapter and scrolling (which saves completed=0) used to silently
  un-read it. `ChaptersDao.markStarted` inserts the "on reading" row
  with ConflictAlgorithm.ignore so it can never regress a finished
  chapter. The "started" marker is armed by a 2 s Timer in each reader
  (`kStartedMarkerDelay`, `armStartedMarker` in reader_actions.dart) --
  a chapter counts as started only if it is still open when the timer
  fires. `DetailController.refreshProgress()` re-reads ONLY the
  progress rows (not a full reload) when the reader closes, so the
  detail page shows the new state immediately.
- HENTAITHAI CDN LAYOUTS (2026-10-22, v1.3.1): hentaithai.com serves
  its page images under TWO path layouts, both live: `/thai/<year>/
  <yyyy-mm-dd>/...` and `/image/<year>/<yyyy-mm-dd>/<slug>-NNN.jpg`.
  The parser used to accept only the first, so a thread served under
  `/image/` produced ZERO content images -> the detail page failed
  with "can't load" (probed: t51989 uses `/image/`, t51996 uses
  `/thai/`). The image filter is now "the path carries a DATE segment
  under /thai/ or /image/", which also excludes the site's non-content
  images (`/image/other/`, `/image/sticker/`, `/image/credit/`).
- READER SYSTEM-BARS HANDOVER (2026-10-23): every reader-to-reader
  replacement (chapter switch, webtoon<->paged mode flip) must go
  through `replaceReaderRoute` in reader_router.dart. It sets
  `readerHandsOverSystemBars` around the swap: the OUTGOING reader's
  dispose fires only AFTER the new route's entrance animation, so its
  "restore the bars" call would land last and un-hide them. A disposing
  reader skips the restore while the flag is set. The novel reader
  shows the system bars ON PURPOSE and says so explicitly in its
  initState (edgeToEdge) so it never inherits a hidden state across a
  mode flip.
- PULL-TO-SWITCH INDICATOR (2026-10-23, user-guided rework): the
  tracker is `PullChapterTracker` (SIGNED extent: + = next chapter,
  - = previous). All three readers support BOTH edges — webtoon/novel
  pull past the bottom = next, past the top = previous; paged =
  overscroll past the last/first page (reverse-aware). The indicator
  is a Webtoon-style trail: dots growing small->large along the drag
  direction, a faux-bold arrow (layered same-color shadows) at the
  end; the fill (theme primary) sweeps through dots then the arrow,
  so at 50% roughly half the trail is colored. The reader also SLIDES
  the page with the finger (Transform.translate = paint-only, 0.55x
  the damped extent) so the trail sits in REVEALED space, not over
  the artwork; it fades in with progress and springs back on release.
  Thresholds (user: "too easy"): webtoon 420, paged 400, novel 300.
  REVERSAL RULE: while past the edge, opposing overscroll deltas
  shrink the pull; once the finger is back IN RANGE the in-range
  scroll delta feeds `shrink()` (never crosses zero) so the progress
  falls back with the finger instead of vanishing — the sampled
  _pullOffset/_pullPixels fields exist only for this.
- FIN-MANGA WPFC LAZY COVERS (2026-10-23): fin turned on WP Fastest
  Cache lazy-loading — grid <img> src is a 1px GIF placeholder and
  the real cover moved to `data-wpfc-original-src`. `_bestCoverUrl`
  prefers data-src, data-wpfc-original-src, data-lazy-src, then src
  (skipping data:/svg/avif). The chapter-image fallback path got the
  same treatment. Covers already materialized in the DB repopulate on
  the next feed refresh (enrichment overwrites coverUrl).
- DARK-MANGA CLOUDFLARED (2026-10-23): dark-manga.com now answers
  every request with the Cloudflare "Just a moment..." challenge
  (403), same TLS-fingerprint WAF family as doujin-lc/miku (see
  2026-10-19). Consistent across retries and direct image URLs; not
  fixable in-app. The source stays ENABLED on purpose: the feed
  degrades gracefully (red-dot banner + other sites' results) and
  auto-recovers on the next refresh if the site drops the challenge.

## 2026-10-23 — WAF ladder: dio → cronet → webview (NEW DEPENDENCIES)

**Dependency justification (AGENTS.md rule):** two additions beyond the
Plan/01 table —

- `cronet_http ^1.10.0` (+ `org.chromium.net:cronet-embedded:143.7445.0`
  in `android/app/build.gradle.kts`, ~8 MB per ABI): Cronet IS Chromium's
  network stack. Requests carry a real Chrome TLS fingerprint, which is
  the ONLY thing doujin-lc/miku-doujin were blocking on (they serve 200
  to curl/Chrome, 403 to dart:io). No pure-Dart package can change the
  TLS handshake fingerprint; this is the smallest dependency that does.
- `flutter_inappwebview 6.2.0-beta.3` (pinned beta — 6.1.5's android
  platform package uses a proguard directive Flutter 3.47's AGP
  rejects): a real WebView executes Cloudflare's interactive JS
  challenge — the on-device equivalent of the desktop
  puppeteer/Playwright solvers. Tier 3 of the ladder; no Dart-only
  alternative exists for a JS challenge.
- `http ^1.2.0` was already in the tree via cronet_http; now referenced
  directly by `cronet_lane.dart` for Request/StreamedResponse types.

**Architecture** (`app/lib/core/net/waf_gate.dart`, `cronet_lane.dart`,
`webview_gate.dart`): every HOST climbs a ladder learned at runtime from
Cloudflare-shaped failures (403/429/503 + `server: cloudflare` + markers
"just a moment"/"cf_chl"/"challenge-platform"/…, or an empty CF-served
body). `challenge-platform` also appears on HEALTHY CF pages, so a
non-CF-server 403 without body markers stays a real 403.

1. **direct** — Dio/dart:io as before (8 of 11 hosts; zero regression).
2. **cronet** — Chromium TLS at native speed; defeats fingerprint-only
   blocks invisibly (doujin-lc OK 2699 ms, miku OK 1166 ms on-device
   2026-10-23). Redirects NOT followed here — the 3xx returns to
   SafeHttp's `_loop` so EVERY hop keeps the scheme/host validation.
3. **webview** — headless InAppWebView loads the site, polls the title
   until the challenge clears (managed challenges usually auto-solve;
   dark-manga OK 1008 ms on-device with NO lock icon = auto-solved),
   then keeps fetching: cronet rides along carrying the WebView's
   clearance cookies + real UA (relay). A CF-shaped answer at this tier
   re-fetches the document inside the WebView. Only if THAT fails does
   the host land in `needsUnlock` (settings → source row → lock icon →
   visible challenge dialog via `showChallengeDialog` + the global
   `appNavigatorKey`). NO cf_clearance cookie is ever relayed to the
   DART stack — research (scrapfly/zenrows 2026): clearance is bound to
   the solving stack's TLS fingerprint + UA + IP, so cookie relay to
   dart:io would bounce.

**Invariants:**
- All network still flows through `SafeHttp` and its `_validate` — the
  cronet/webview lanes are callees of `_run`, never a side door. POST
  (nekopost) always takes the direct lane.
- Lane state is per-host, per-app-session, monotonic upward; a host
  whose ladder is exhausted fail-fasts for 10 min (`WafGate.retryAfter`)
  so a dead site doesn't add seconds to every refresh.
- The WebView is ONE headless instance, uses are serialized (`_serial`),
  its DEFAULT user agent stays (overriding UA is a documented way to
  break challenges), and storage/cookies persist (CF's own mobile docs).
- SafeHttp's default UA bumped Chrome/126 (2024) → `wafBrowserUserAgent`
  Chrome/140 (2026) — a stale UA is itself a bot signal. Dart tests set
  no gate → direct-only behavior unchanged; ladder logic is covered by
  `test/waf_ladder_test.dart` (fakes, no loopback server).
- `tool/waf_probe.dart` answers "which sites block us right now" through
  the app's own stack (on desktop the cronet/webview tiers are
  unavailable — ladder-escalated hosts report FAIL there).

## 2026-10-23 — Hentaithai /page-N feed chain (paging fix)

User report: "hentaithai loads only the home page, can't scroll more."
Root cause: the homepage is a LANDING page (30 `a.number-even/odd`
cards + a "→ คลิ๊ก...เพื่อดูทั้งหมด ←" button); the v1-era note
"(/page/N 404s → single page)" had confused the slash form with the real
scheme. The actual feed is the `/page-<N>` chain the button points at:
`/page-1814` = newest 24 threads (t51943–t51966), `/page-1813` the
next-older 24 — DESCENDING page numbers, discovered live 2026-10-23.

- `latest(page)` learns N once per adapter instance from the homepage
  see-all link, then page k fetches `/page-(N-k+1)`; past the end →
  empty. Live walk verified pages 1–4 (t51966 → t51871, contiguous).
- Feed cards are a SECOND markup family: `a.col-6.col-md-3` (vs the
  landing grid's number-even/odd) — same payload shape (title attr,
  href `//hentaithai.net/t<id>` with mixed host case, cover + upload
  date in the sibling `<style>` background). One `_parseCards(body,
  selector)` serves both parsers.
- The `/prev-<id>`/`/next-<id>` URLs the user saw routed through are
  per-thread JS navigation that 404 on direct GET — NOT pagination.
- `browseGenre` (tag pages) shares the col-6 family but has no
  server-side pagination — stays page-1-only.
- STALENESS: a cached N survives the session; a thread posted
  mid-session shifts page 1 by one — same drift as every other
  source's TTL refresh.
- TOOLING: since the WAF ladder, `core/net` pulls in Flutter
  (`webview_gate`), so bare `dart run tool/*.dart` probes NO LONGER
  COMPILE — run live probes through the Flutter test harness
  (plain `test()` + real awaits) or on-device.

## 2026-10-23 — Grid labels anchor at the page's CACHE-GENERATION time

- BUG (user report): fin-manga/up-manga cards stayed at "24 วินาที" for
  DAYS, and the update-date search filter trusted that eternally-fresh
  stamp. Root cause is SITE-SIDE caching, not our parser: the ts
  homepages ride WP Fastest Cache behind the Cloudflare edge
  (`CF-Cache-Status: HIT`, `max-age=16070400` — a 186-day edge TTL).
  The `.fivtime` labels are relative to when the plugin GENERATED the
  page, and the served copy can be ~a day old. Anchoring them at
  fetch-now re-froze the same label every refresh (eternal "24 วินาที"),
  which also DODGED the 6 h stale re-check (a 24-s-old stamp never
  looks stale).
- FIX: `SafeHttp.getHtmlPage` now returns the response headers alongside
  the body, and `pageGenerationMs` (`core/utils/page_time.dart`) derives
  the page's generation moment: `Last-Modified` first (probed EQUAL to
  the plugin's own "file was created … @ 9:20 am" comment on fin-manga),
  else `Date − Age`, else null → old fetch-now behavior. Guarded: never
  anchors in the future, and a >400-day-old mtime (epoch-ish static
  file) is distrusted. `MadaraSource.recentStamps` passes the anchor as
  `nowMs` to both label parsers (`.fivtime` AND slow-manga `.epxdate`).
- Effect: the date VALUE is now true while the ORDER stays the
  homepage's own (exactly what the user asked — actual update time,
  homepage latest-update order). The 6 h stale re-check works again
  (truthful stamps age past the window → detail re-fetch → real
  chapterdate lands in the DB → search filter accurate). Live-verified
  twice on fin-manga (2026-10-23): the frozen copy anchored its
  "24 วินาที" to 21 h before the fetch, AND the page regenerated
  mid-probe when a new chapter dropped (`Last-Modified: 23:15:54 GMT`,
  "8 วินาที" label) — both back-solve consistently.
- Other sources need nothing: nekopost listings carry real API stamps,
  hentaithai upload dates come from absolute CDN path dates, bully has
  no grid. `parseSiteDate` (detail/archive pages) is untouched — those
  pages carry date-only/absolute strings, no relative labels.

## 2026-10-24 — Five-fix round: immersive re-assert, sticky feed anchors, cover hash-guard, search on up/dark, chrome chapter label

User phone (Redmi Note 11 4G, MIUI/Android 13) + emulator reports, all
repro'd or root-caused from code:

- **System bars came back after MOST chapter switches (phone only,
  never the emulator).** Every reader→reader replacement already goes
  through `replaceReaderRoute` and the dispose restore is handover-guarded
  (2026-10-23), but the bars still returned and STAYED. Remaining
  trigger: the outgoing reader's dispose runs the moment the successor's
  entrance completes, and its teardown — the wakelock platform call
  (`FLAG_KEEP_SCREEN_ON` churn) + route surface disposal — can re-show
  the bars AFTER the successor's initState assert, and nothing re-hid
  them. MIUI is the shell that loses that race. FIX (belt + suspenders):
  the readers now hook the route animation's `completed` status and
  RE-ASSERT the current bars state immediately and again ~900 ms later
  (`_reassertTimer`, cancelled in dispose — covers the first push from
  detail too); the dispose wakelock disable is now also handover-guarded,
  and the successor's initState uses an explicit `_setAwake(_keepAwake)`
  (not enable-only) so a handover from a keep-awake-on reader to an
  off one still lands OFF. The bars bug itself could only be judged on the
  user's phone — CONFIRMED FIXED on-phone 2026-10-24.
- **Sticky feed time anchors (db v10, `feed_anchors`).** fin-manga and
  dark-manga serve WP-cache copies whose relative labels stay "2 นาที"
  for 10+ hours; the 2026-10-23 anchor fix made the VALUE true when the
  edge serves an honestly-stale copy, but these hosts flip between fresh
  and stale copies per request, and every stale refetch re-anchored the
  stamp at fetch-now (feed froze on a wrong "just updated" age). The
  user's own rule, implemented: remember per (source, series) the
  latest-chapter hint + stamp (`.fivchap` chapter number is the identity);
  when the hint is UNCHANGED keep the OLDER of the two stamps — a fresh
  page's label converges to the same absolute moment (min is a no-op)
  while a stale copy's re-anchored "2 นาที" is discarded; a changed hint
  re-anchors. Stored stamps age forward at render time naturally. Missing
  identity on either side falls back to the new stamp; a tile that lost
  its pill must not wipe the stored hint. `BrowseRepo.latest` applies it
  (`_stickifyStamps`, best-effort); search/genre pages are untouched.
  Pure rule in `stickyStamp` (feed_anchor_dao.dart) + DAO tests.
- **Cover/title mismatch on history rows** (manga A under manga B's
  art): `_HistoryCoverState` cached its `blobRow` future with `??=`,
  so a recycled list element kept the PREVIOUS row's blob. The guard
  (`_futureHash != hash`) already existed on library cards — now on
  history covers, offline-catalog covers, updates-sheet covers, and the
  detail hero (identity change re-resolves).
- **up-manga / dark-manga search re-enabled.** `?s=` 403'd pre-ladder
  (configs had `searchSupported: false` since 2026-10-17) and search
  showed both sources as dead. The WAF ladder escalates the HOST on any
  CF-signed 403, so search rides cronet/webview like every other page —
  both flags true (2026-10-24), SOURCES.md updated. Emulator-verified:
  search runs, no error chips, both sources alive in feed + search.
- **Reader chrome chapter label.** The webtoon/paged top bar said only
  "จาก `<source>`" — after a drag-to-continue switch there was no telling
  which chapter you landed on. New `chapterLabel` param: "ตอนที่ N" +
  stripped chapter name (shared `stripChapterNumberPrefix` in thai.dart —
  chapter_list's private copy delegates), rendered as a Row with the
  chapter part in the ellipsizing Expanded and the source tail as a
  separate non-truncating Text (user: "จาก go-manga" must stay visible).
  Novel reader already showed the number; untouched.
- **Search/browse cards show the intro text now (class 3 + sibling
  fallback).** Cards only carried a description after being OPENED once
  (rows carry it; listings don't), and the background materialize pass
  skipped fresh-dated, covered cards entirely — the user's exact
  screenshot. `materializeIncompleteGroups` grew a third class: dated +
  covered + UNDESCRIBED → the same one-detail-fetch backfill (bounded:
  `maxDescriptionBackfill = 20`/pass, capped cards stay UNMEMOIZED so a
  later pass picks them up). When the PRIMARY member's site writes no
  synopsis, one sibling member's detail is fetched description-only
  (≤2 tries) and persisted onto the row — go-manga's empty intro must
  not hide bully/up's (user's exact ask). Emulator-verified: the same
  "solo" search showed intros on cards ~90 s after the results, none of
  them visited before.
- **Post-batch review catch (big-model pass, 2026-10-24):** the wakelock
  handover guard made webtoon/paged SKIP their disable when switching
  into the novel reader — and the novel reader never disabled it itself,
  so exiting a novel reached that way left the screen awake forever.
  Novel dispose now disables the wakelock unconditionally (successors
  apply their own keep-awake in initState; a fresh novel open never
  enabled it).
- **Emulator black screen (environment, not app):** a quick-boot
  snapshot restored under a different host GPU state corrupts the guest
  GL stack — system UI renders, Flutter's Impeller GLES draws BLACK
  (both debug and release; airplane-mode A/B ruled the webview lane out;
  cold boot with `-gpu swiftshader_indirect` renders fine).
  `scripts/boot-emu.bat` now always passes `-no-snapshot` (installs
  persist across cold boots anyway). AGENTS.md env section updated.

## 2026-10-28 — two site-rebuild fixes + intro tap-to-collapse

- **Nekopost chapter open failed site-wide: cinfo moved under /api.**
  The site rebuilt onto a SvelteKit frontend (was server-rendered
  pages); the new client bundle calls `www.nekopost.net/api/handler/cinfo`
  while the bare `/handler/cinfo` now 404s — every image/novel chapter
  open died with a parse/network error while listings still worked
  (listings ride `/api/project/*`, unaffected). One-line path fix; the
  CryptoJS `AeyTest` OpenSSL-salt format and the project/detail2/search
  endpoints are unchanged (verified against the live bundle + a live
  decrypt round-trip). `pageItem` rows now also carry `pageName` as a
  FULL image URL alongside bare `fileName` — the adapter prefers a
  non-empty `pageName` (mirrors the site's own `pageName ?? fileName`)
  and only prepends the collectManga base to bare names. Fixture suite
  pins the new `/api/handler/cinfo` path + a full-URL fixture.
- **miku-doujin feed stuck on the first screen: `?paged=` → `?page=`.**
  The theme's own "older" link is `?page=2` now; the old `?paged=N`
  still answers 200 but renders a COPY of page 1 — the merge dedups the
  duplicates, so the miku-filtered feed never grew past 24 cards.
  Genre paths moved `/category/<term>/` → `/genre/<term>/` in the same
  rebuild (old paths 200 EMPTY); tags/cloud/browseGenre all follow.
  Bonus latent bug: `Uri.pathSegments` is already percent-decoded —
  the old extra `Uri.decodeComponent` threw "Illegal percent encoding"
  on Thai terms (first exercised by the new genre-cloud test).
  On-device verified text-only (no 18+ screenshots read, per user):
  miku-filtered feed served distinct titles across three scroll pages.
- **Introduction panel: tap anywhere on the expanded section collapses
  it** (user request) — the expansion is wrapped in an opaque
  GestureDetector with `onCollapse`; the hero toggle still flips both
  ways; tag chips keep their own taps (child detectors win the arena).

## 2026-10-28 (2) — Mix tab, nano-manga, seven UX fixes

- **New sources (db v11, 14 total).** nano-manga.com joins the MAIN feed
  (classic Madara: `.c-tabs-item` rows, `/manga/page/N/`, working `?s=`
  — `madaraConfigs` entry with classicLayout). mangary.com + whytoon.com
  join a NEW **Search Mix** tab (drawer index 1, between ค้นหา and
  Doujin 18+): both run the same "Toonary" Next.js platform — one
  parameterized adapter (`data/sources/toonary/`). Their catalogs mix
  normal and 18+ titles, which is why they get their own universe
  (`mixSourceIds`, `BrowseScope.mix`, `mixBrowseControllerProvider`)
  instead of polluting either existing tab. toondee.com runs the same
  platform but renders chapters/images client-side only (no SSR flight
  data; an RSC-header request returns nothing) — NOT addable without a
  session-bound API; left out.
- **Toonary payloads.** Listings are plain HTML (`/content/<slug>`
  anchors, chips on mangary cards); the chapter list and reader images
  live ONLY in the `self.__next_f.push([1,"…"])` flight chunks — the
  first non-empty `"episodes":[…]` array is the main series (whytoon
  appends related-series previews), the genres array that isn't the
  site-wide dictionary (30+ slugs incl. sports/psychological) is the
  series' own, and `"images":[…]` holds the page URLs (whytoon serves
  them relative → `gd.whytoon.com`). `premium:true` (coin) episodes are
  EXCLUDED — no paywall bypass (decision D).
- **Yaoi filter on the Mix tab (default ON).** Setting `mix_hide_yaoi`
  (Settings → Search Mix; live at fetch time). Applies ONLY to the Mix
  tab: `BrowseRepo.latest(hideYaoi:)` drops cards whose listing chips or
  stored tags match yaoi markers (yaoi / วาย / shounen ai / boys love).
  Yuri is untouched. mangary cards carry chips (instant filter);
  whytoon cards get tags once a detail fetch has stored them.
- **Startup first feed was 10+ s** — `Future.wait` waited for the
  SLOWEST source and a Cloudflare host climbs the WAF ladder 10-40 s.
  `BrowseRepo.latest(onPartial:)` now emits the merged feed after EACH
  source lands; the controller paints partial pages immediately.
- **Detail read-state went stale after long drag-to-next sessions** —
  `openReader`'s future resolves at the FIRST reader→reader handover
  (pushReplacement completes the original push), so the old
  await-then-refresh fired mid-reading. New global `StarRouteObserver`
  (`ui/route_observer.dart`, wired in MaterialApp): detail refreshes
  progress on didPopNext; history reloads the same way.
- **History**: default is now ONE ROW PER CHAPTER (setting
  `history_group_series` default off) + an app-bar toggle; grouped
  ranges went stale when re-reading an older chapter (read 1-47,
  revisit 37, still "1-47"). Tab index fixed to 4 (the Mix tab shifted
  the shell indices).
- **Library New chip respects reading**: when any chapter is completed,
  new = chapters with a NUMBER above the highest completed one — 68
  chapters with ch.66 done shows 2, not 67 (imported-progress case).
  Timestamps only decide when nothing is read.
- **Super favorite** (db v11 `library.favorite`): heart tap 1 = favorite,
  tap 2 = SUPER (star, pins above everything in the library), tap 3 =
  remove. Migration sets existing rows to 1.
- **Bilingual merge + display**: `matchTitles` now also merges when the
  LATIN-ONLY norms are identical (≥12 chars) — "Star-Embracing
  Swordmaster" vs "Star-Embracing Swordmaster ยอดนักดาบผู้โอบอุ้มดารา".
  Detail shows `SeriesDetailVm.displayTitle` (longest link title with
  BOTH scripts) in the app bar/hero/intro.
- **Reader auto-shape detection**: one-shot sources carry no type, so
  miku-doujin/hentaithai always opened as webtoon strips. When nothing
  was chosen explicitly, the webtoon reader watches the first 3 pages'
  aspect and swaps to the PAGED reader once avg h/w < 1.6 (explicit
  per-series/global modes never auto-switch).
- **Library toolbar scope cycle**: new rightmost button cycles
  all → normal → 18+ (library source-scope filter).
- **Webtoons.com (webtoons.com/th) tab — FUTURE work only** (user
  request, explicitly deferred; a Webtoon tab would slot after Mix).

## 2026-11-01 — nekopost signed CDN + nano-manga ajax chapters + Mix search

- **Nekopost image URLs are now SIGNED and short-lived** (CDN change
  probed live 2026-11-01 ~06:30 UTC+7): cinfo's `pageName` full URLs
  carry `?verify=<unix-seconds>-<token>`, unsigned chapter-image URLs
  403 outright (covers `{pid}_cover.jpg` are still open). Symptom on
  the phone: titles opened before the rollout "kept loading forever" —
  their cached `chapter_pages` rows held dead unsigned links, and
  `chapter_pages` was DB-first with no expiry. Fix: `Source
  .pageUrlsExpire` (nekopost → true) — `_pageList` and the download
  queue (`ReaderRepo.pageRowsForDownload`) RE-FETCH the page list on
  every open for such sources, carrying hash/dims/bytes over by URL
  PATH (the signature lives in the query, so a carried hash keeps
  already-downloaded pages as disk hits). Refetch failure (offline)
  falls back to the stale rows. Do NOT cache nekopost page URLs
  anywhere else.
- **nano-manga chapters live behind `{seriesUrl}ajax/chapters/`**
  (Madara 6.8: the page ships an EMPTY `#manga-chapters-holder` +
  spinner; theme `madara-core/script.js` POSTs the fragment — probed
  2026-11-01). `parseClassicDetail` now also reads the synopsis from a
  `post-content_item` whose heading reads Summary/Synopsis/เรื่องย่อ
  (no `.description-summary` on this theme), and chapter dates come
  from the `li.wp-manga-chapter` sibling
  `.chapter-release-date a[title="9 ชั่วโมง ago"]` (strip ` ago`,
  parseRelativeStamp). `detail()` falls back to the ajax POST whenever
  the classic page has no `li.wp-manga-chapter` rows and the holder
  div is present (doujin-lc rows stay server-rendered).
- **Toonary search IS server-rendered**: mangary `/latest?q=…&page=N`,
  whytoon `/browse(/page/N)?q=…` (probed 2026-11-01; /search 404s).
  `ToonaryConfig.searchUri`; `search()` reuses the listing parser, so
  Mix-tab search works and the yaoi filter applies to search too
  (`BrowseRepo.search(hideYaoi:)`).
- **Toonary type = 'manhwa', always** (platform truth). The old
  genre-derived `_typeFromGenres` copied mangary's "Manga -
  มังงะญี่ปุ่น" CATEGORY onto Korean webtoons (user report: "The
  Night After the Divorce" shipped type=manga → paged reader on tall
  strips). `_mergeMetadata` lets a mix-source detail CORRECT an
  existing wrong type (and recomputes `origin` to match).
- **Reader auto-shape detection is now symmetric**
  (`autoDetectFlags(type, override)`): webtoon reader swaps to paged
  when pages are manga-shaped (avg h/w < 1.6 — existing, now also for
  manhwa-typed series); paged reader swaps to webtoon when avg h/w
  ≥ 2.2 after 3 pages (manga-typed only). Explicit per-series/global
  mode choices are never overridden.

### 2026-11-01 (2) — nano round 2: full chapter dates, feed stamps, one date palette

- **nano chapter dates**: only the newest ~2 ajax rows carry the relative
  `c-new-tag` title ("9 ชั่วโมง ago"); every older row carries the date
  as plain SPAN text `17/10/2026`. `_classicChapterDate` reads both, and
  `parseSiteDate` gained a numeric d/m/Y matcher (Thai convention,
  4-digit-year required, month/day range-checked).
- **nano archive rows carry the feed stamp**: each `/manga/` tile lists
  its newest 1-2 chapters — `.chapter` link = number, `.post-on` =
  age (title attr or d/m/Y text). `parseClassicRows` now sets
  chapterCountHint + lastUpdatedMs from the tile, so nano feed cards
  arrive DATED (no background detail fetch needed, no late re-sort
  leap-frogging — user report: the dateless scroll batch jumped the
  feed once enrichment stamped it).
- **Description backfill drains in rounds** (user report: scroll-batch
  cards past the cap never got intros — the "next pass" only ever saw
  the NEXT batch): `materializeIncompleteGroups` re-sweeps (≤6 rounds,
  per-round cap kept) while cards were cap-skipped. Cap-skipped cards
  stay unmemoized; a round with zero cap-skips ends the call (the
  `staleAfter: Duration.zero` re-attempt semantics are unchanged).
- **ONE date palette everywhere**: browse/search card dates now use the
  detail chapter list's user-tuned theme hue ladder
  (`ui/date_age_color.dart`); the old fixed traffic-light
  `relativeAgeColor` remains only for the download sheet rows.

### 2026-11-01 (3) — scroll-load regressions (all feeds, worst on single-site)

- **loadMore partial-clobber**: the progressive-paint callback rode EVERY
  fetch (v1.5.0 regression, not just nano) — a scroll load's partial
  emission REPLACED state.groups with the new page's partial batch,
  deleting the previous pages (user: "always remove the prev one"). Fix:
  `onPartial` is passed only for page 1; scroll loads append whole
  batches.
- **loadMore enrichment missed the visible copies**: enrichment mutated
  the BATCH's group objects while the merged list (mergeGroupLists)
  holds re-wrapped COPIES — scrolled-in cards never showed their
  fetched intro/date. Fix: enrich the merged list.
- **db v12**: nano-manga links ingested before the d/m/Y + release-date
  parsers exist carry chapter rows with no uploadedAt ("ไม่ระบุวันที่"
  on every chapter) — the migration zeroes their series_sources
  fetched_at so the next detail open re-fetches the chapter list WITH
  dates. Other sources untouched.
- Controller lint cleanup: `allowedSourceIds` param/field renamed to
  `scopeSourceIds` (initializing formal; nullable semantics preserved).

### 2026-11-01 (4) — instant intros on partials + bulk hydration + nano accent

- **Intro wait root cause #2**: hydration ran only on the FINAL feed
  emission (after the slowest WAF-ladder source) — fast sources'
  cards sat intro-less for 10-40 s (user report). Partials are now
  AWAITED and hydrated BEFORE painting (`BrowseRepo.latest`'s
  onPartial is `Future<void>`; the controller enriches then emits).
- **Hydration is BULK** (SeriesDao.findByTitleNorms / lastUpdatedAtMany
  / firstCoveredBySeries + TagsDao.tagsOfMany — 4 round-trips instead
  of ~5 per card): the pre-paint hydrate previously cost 1-3 s on a
  full feed, which the user felt as "intros need a full wait".
- **nano-manga accent**: the index palette gave 8th-slot nano PINK —
  read as Slow's red on cards, Dark's orange on the detail page
  (user report + screenshots). `sourceDotColorFor(id, index)` with a
  `nano-manga` → taupe-brown override; id-having call sites updated
  (cards, detail hero, chapter rows, sheet, site list).

## 2026-11-03 — Five new sources (db v13) + Library Mix scope step + postForm lane

User batch: manghaha (Search 18+), niceoppai (Search Mix), oremanga +
madoo-manga + 1668manga (normal Search). 19 seeded sources total
(11 main / 3 mix / 5 adult). Invariants established:

- **`SafeHttp.postForm` + POST-capable cronet lane** (niceoppai's theme
  reads `$_POST` only). The ladder rule now: a Cloudflare-blocked POST
  escalates the host and retries on the CRONET lane (Chrome TLS — the
  fingerprint checks that challenge Dart/curl POSTs pass it); the
  webview tier stays GET-only and a challenged POST there surfaces the
  403. `_withRetries` escalates for every method now (was GET-only),
  `_run` decides whether the new lane can carry the method.
- **Madara ts detail accepts Thai imptdt labels** (1668: "สถานะ/
  ประเภท"; madoo ships English ones) — label checks are OR'd, value
  normalization unchanged.
- **Madara pages() decodes base64 data-URI scripts** before the
  ts_reader regex (1668 hides its whole reader payload in
  `src="data:text/javascript;base64,…"` tags). Decode failures are
  skipped, never fatal.
- **`parseSiteDate` accepts bare 3-letter English months** ("Sep 20,
  2026" — niceoppai chapter rows; previously only full names or dotted
  abbreviations parsed).
- **db migration chaining fixed**: `case 10` (v11) lacked a `continue`
  into `case 11` — a pre-v11 install upgrading to v12+ silently skipped
  the nano fetched_at reset; the chain now runs 10 → 11 → 12 (labels
  `next10:`/`next11:`). Any future case MUST end with a `continue` to
  the next label or older installs lose every later migration.
- **Library scope cycle is all → normal → mix → adult → all**
  (user-specified order; `LibraryScope.mix` between normal and adult).
  "normal" now EXCLUDES mix sources (mirrors BrowseScope.main — the
  three-universe split the user keeps re-confirming).
- **niceoppai series pages server-render only the newest ~70 chapter
  rows** — older chapters of longer series are JS-loaded and not
  fetched (v1 limitation, documented in SOURCES.md).
- **oremanga series URLs are case-sensitive** (`/series/Momiji-to-Kouyou/`)
  — never normalize case on URLs from tiles.
- **niceoppai cover paths contain literal spaces** — adapters must
  encode them (%20) before handing URLs to the image pipeline.

## 2026-11-04 — Post-v1.6.0 reports: 1668 page-CDN referer ban + POST on the webview tier + quiet searchless sources

Three user reports from on-device testing of v1.6.0, all reproduced
against the live sites on 2026-11-04:

- **1668manga old chapters were unreadable** ("can't load this page" on
  every page of Murim's Debt King ch1-3; ch25 fine). The page CDN
  `img.168toon.com` answers 403 "error code: 1011" to ANY request whose
  headers include a Referer on the legacy `/Manga/…/N.jpg` paths (older
  chapters); the dated `2026/MM/DD/<hash>.webp` paths tolerate one.
  No-Referer fetches work for both. Fix = **`Source.imageReferer`**
  (nullable, defaults to `referer`; every `implements Source` adapter
  spells out the default), `MadaraSiteConfig.noImageReferer` (true only
  for 1668manga), and `reader_repo`/`downloads_repo` now pass
  `source.imageReferer` to the pipeline. Covers keep `source.referer`
  (`cdn.1668manga.com` accepts a Referer — probed). CONTRACTS:
  - `SafeHttp._loopFull` normalizes an EMPTY referer string to null — a
    bare `Referer:` header must never reach the wire (header presence is
    what such CDNs check, value notwithstanding).
  - Any future source whose page CDN bans the origin: set
    `noImageReferer` (madara) or override `imageReferer => null` (custom
    adapters) — never strip the referer globally.
- **Cloudflare now challenges POSTs from every non-browser client** on
  niceoppai (curl, Dart/dio, cronet TLS, and even a real Chrome
  `fetch()` AND a real Chrome form-post navigation get "Just a
  moment…" — probed in a live browser 2026-11-04). The only trusted
  client shape left is a WebView document navigation, so the ladder's
  webview tier now carries POSTs: relayed-cronet POST first, then a
  real `WebviewGate.postForm` (`InAppWebView.postUrl` + the shared
  cleared-wait/document-read tail). `_run` routes POSTs straight to
  `_laneFetch` when the host's learned lane is cronet OR webview (a dio
  POST against a webview-tier host is guaranteed dead), and the
  `_CloudflareBlock` catch no longer rethrows for webview-tier POSTs.
  The manual-unlock path (visible challenge dialog) intentionally does
  NOT hook into background search POSTs — if the headless WebView
  cannot solve the challenge the search surfaces an error rather than
  popping a dialog mid-query.
- **Searchless sources return empty results, never a throw**
  (hentaithai: its form is a Google Programmable Search engine that
  returns ZERO results even in a real desktop Chrome, and the /search/
  page lives on hentaithai.com whose TLS certificate is INVALID — the
  app can never accept it). A `SourceException` from `search()`
  rendered the source's row with a red "failed" dot on every Search 18+
  query — indistinguishable from a network failure. Empty list = "no
  results here", throw = "the source errored"; unsupported search is
  the former. 364 tests green, analyze clean.

## 2026-11-04 — inu-manga joins Search Mix (db v14, 20 sources)

User request, probed live 2026-11-04: inu-manga.net is the SAME ts
family as madoo/1668 (Thai imptdt labels, `.eph-num` chapters, plain
inline `ts_reader.run` pages on `img.inu-manga.net`) — a plain
`MadaraSiteConfig` entry, no dedicated adapter. MIX scope
(`mixSourceIds`). Notes:

- homepage tile badges ground the pills: 42 Manhwa / 38 Manga /
  7 Manhua → `['manhwa', 'manga', 'manhua']`.
- no `/genre/` links on its archive → `genres()` returns empty for it;
  the genre picker stays empty (never invent terms).
- chapter lists ship a `ตอนที่ 0` prologue row — chapter 0 sorts first;
  nothing special-cased.
- migration case 13 seeds from index 19 and chains off case 12 via
  `continue next12;` (the Dart-switch chaining rule from 2026-11-03).
- 368 tests green, analyze clean.

## 2026-11-05 — Inu-Manga dual reader layouts (silent sibling fallback)

User report: on "Aru Hi, Damin wo Musabotte Itara…", switching the
detail site to Inu-Manga and opening ch9 still loaded the NICEOPPAI
copy ("จาก niceoppai" in the reader chrome). Diagnosis path that worked:
pulled the device DB (run-as com.jamej.starcodex cat
files/manga_reader.db — NOT databases/) → all three sources had clean
chapter-9 rows (NOT a merge/cross-scope keying bug) → the tap chain
passes the tapped row's own Chapter → so the reader's own-source load
must have FAILED and the whole-chapter sibling fallback
(`loadChapter`: [chapter, ...siblings]) silently served niceoppai.
Probe of the live chapter page found the real cause: **inu-manga
serves TWO reader layouts**. Newer chapters: inline `ts_reader.run`.
Pre-migration uploads (May-2025 era): NO ts_reader payload at all —
plain `<img src>` tags in the theme's ORIGINAL `#readerarea` div, plus
a packed eval'd sprite-zoom script (display layer only — the real imgs
are the plain tags; don't try to decode the sprites).

Fix: `MadaraSource.pages()` fallback chain is now ts_reader images
array → `.reading-content img` → `#readerarea img`. Invariants:

- **A whole-chapter fallback is SILENT by design** (badge-only). When a
  user reports "opened the wrong source", FIRST suspect an own-source
  parse failure — check `LOADCH candidate FAIL` in debug logs or curl
  the chapter URL — before suspecting the site-switch UI or merge
  keying.
- The `#readerarea` selector is scoped: site chrome (logo/ad gifs on
  the www host) lives OUTSIDE the container — the fixture pins that no
  www-host image leaks into the page list.
- 369 tests green, analyze clean.

## 2026-11-07 — ISP DNS blocks: DoH fallback in the network door

User report: "can't connect to slow manga". Diagnosis: the SITE IS UP —
True Internet's resolver answers **NXDOMAIN** for slow-manga.net (it
resolves normally on 8.8.8.8/1.1.1.1 to Cloudflare IPs and serves 200
when connected by IP with SNI). Every app lane resolves through the OS,
so all of them died at `_validate` with "DNS lookup failed". This is a
resolver-level block, not a site outage and not a bug in the ladder.

Fix — `core/net/dns_fallback.dart` + SafeHttp wiring:

- **`DnsFallback.resolve(host)`** runs ONLY after the system resolver
  failed: GET `cloudflare-dns.com/dns-query?name&type=A`
  (accept: application/dns-json), then `dns.google/resolve` as the
  second endpoint; 5–6 s timeouts; session cache (10 min positive,
  60 s negative) + single-flight per host. It speaks dart:io directly,
  NOT SafeHttp — routing it through the door would recurse into DNS
  validation. It is part of the Plan/04 door, not a second one.
- **Only public IPv4 A records are accepted** (`isPublicIpv4` mirrors
  `SafeHttp._validateAddress`: 127/8, 0.0.0.0, 10/8, 172.16/12,
  192.168/16, 169.254/16 all dropped), and `_validate` re-validates
  every DoH answer through `_validateAddress` anyway — a tricked DoH
  endpoint cannot redirect the app into private space.
- **The connect goes by IP with hostname TLS**: SafeHttp installs an
  `HttpClient.connectionFactory` on its dio adapter
  (`IOHttpClientAdapter.createHttpClient`). DoH-cached hosts connect
  `Socket.startConnect(InternetAddress(ip))` and upgrade with
  `SecureSocket.secure(socket, host: url.host)` — SNI AND certificate
  validation stay pinned to the real hostname. All other hosts
  replicate dart's default connect exactly (the app has NO
  badCertificateCallback/keyLog anywhere, so the replica is exact).
  `ConnectionTask.fromSocket` is the SDK-blessed wrapper for this.
- **Scope**: direct lane only. cronet/webview still use system DNS —
  a host that is BOTH resolver-blocked and TLS-fingerprint-blocked
  would still fail (none known today; slow-manga serves dart TLS fine).
- `dns_fallback.dart` must stay pure Dart (NO flutter/foundation
  import — meta neither, `depend_on_referenced_packages`) so
  `dart run tool/…` probes keep compiling on the desktop VM.
- **End-to-end proof on the real blocked network** (host-side
  `flutter test` one-off, since `tool/waf_probe.dart` can't compile on
  the VM — safe_http → webview_gate → inappwebview → dart:ui):
  slow-manga.net 132 KB real title through `SafeHttp()`, go-manga
  unaffected, `.invalid` still throws NetException. 379 tests green.

When a source dies with "DNS lookup failed" for everyone on Thai
ISPs: check `nslookup <host> 8.8.8.8` vs the ISP resolver first —
if public DNS answers, the DoH fallback should already handle it.

## 2026-11-30 — Fullscreen cover viewer (v1.7.3)

User request: "make the title picture clickable, show fullscreen".
Tap the detail hero cover → `showCoverViewer` (cover_viewer.dart), a
black fullscreen dialog. Invariants for anyone touching covers:

- **The candidate walk is SHARED** — `coverCandidates()` in
  cover_thumb.dart replaced `_CoverThumbState._candidates`. Same
  order semantics as before for the grid (thumbnail URL, its
  un-suffixed WP full-size variant, then each sibling-site fallback,
  dedup by URL, AVIF/SVG/data: skipped); the viewer passes
  `fullSizeFirst: true` so each pair flips (full-size original first —
  the viewer wants sharpest, the grid wants fastest). Do not fork this
  logic again.
- **Two-layer open**: the viewer paints the series' cached blob
  (`series.cover_hash` → blobRow) instantly — offline included — while
  a background walk through the same `coverCacheProvider`/pipeline
  upgrades to the sharpest bytes; the swap is an AnimatedSwitcher
  cross-fade keyed on the file path. Both layers can be null (blob
  evicted + every URL dead) → failed-state icon.
- **Gesture-arena trap (cost a debugging round)**: a button nested
  INSIDE a GestureDetector that registers `onDoubleTap` loses its tap
  — `onPressed` never fires and `tester.tap` prints NO warning. The ✕
  close button must stay a SIBLING of the double-tap detector
  (Positioned.fill detector + Positioned button in a Stack), never a
  descendant. Same rule for any future overlay chrome (download
  buttons, share, …) over tappable imagery.
- **Zoom anchor space**: `TransformationController` transforms in the
  InteractiveViewer's local coordinates — anchor double-tap zooms with
  `TapDownDetails.localPosition`, not `globalPosition` (right today
  because the detector fills the viewer box; globalPosition breaks the
  moment the dialog nests in an offset navigator).
- Widget-test rules this batch confirmed (also in AGENTS.md): real
  file IO (temp dirs, fixture writes) must live in `setUp()`, never
  inside the testWidgets body — under FakeAsync it hangs with a
  SILENT 60 s timeout, zero output including debugPrints.

## 2026-11-30 (2) — Cold-start perf + UX polish batch (unreleased)

User request: "review, find room to improve and try do them" (three
read-only audits first: reader UX, library/settings/detail UX, perf).
**Reader features the user REJECTED — do not propose them again:** an
on-screen page indicator/scrubber ("too many things on reading, I like
it clean"), double-tap zoom in the paged reader (pinch is enough;
accidental double-taps), and a brightness control (the phone has one).

Startup / perf invariants:

- **LAZY TABS** (shell.dart): the IndexedStack mounts a tab the FIRST
  time it is selected and keeps it mounted afterwards; unvisited slots
  are `SizedBox.shrink()`. Before this, all seven tabs were built on the
  first frame and all three Browse pages fired ~20 site requests at cold
  start while only the main tab was visible. `_visited.add(index)` runs
  in build with no setState — a new index always arrives through the
  `tabIndexProvider` watch, so that build IS the mounting rebuild.
  Anything a hidden tab used to do at startup (Library/Updates bell DB
  reads, Offline ready-list) now happens on its first visit.
- **Tab constants** `kTabBrowse … kTabSettings` live in core/providers.dart
  and MUST mirror the shell's `_pages` order. Listeners use the names —
  the Offline tab had listened for the literal `3` (= Library) ever since
  the Mix and 18+ tabs were inserted ahead of it.
- **Tab fade**: `_TabFade` (180 ms fade-in of the incoming tab, honors
  `disableAnimations`). NEVER wrap the IndexedStack in an
  AnimatedSwitcher / key it by index — that rebuilds every tab's subtree
  and throws away all tab state; only the opacity above it may animate.
- **Android launch screen**: `@color/star_launch_background` (pure
  BLACK) is `windowBackground` in `values/` and `values-night/`, and
  `windowSplashScreenBackground` in `values-v31/` + `values-night-v31/`
  (Android 12+ shows the launcher icon on it). The stock template's
  `drawable*/launch_background.xml` (hard-coded WHITE) is deleted. A style
  in a versioned folder REPLACES the base style and the night qualifier
  outranks the version qualifier — keep all four folders in sync when
  touching the launch theme. Why black and not the default theme's
  #121318: the first pass used #121318 and the emulator pass (OLED Green
  theme) showed a navy→black step at the first Flutter frame — the native
  side cannot read the persisted theme, so the color follows the OLED
  family (near-invisible step from #121318, white flash gone for
  everyone). A user on a LIGHT app theme sees a dark→light first frame.
- **main() order**: i18n ∥ `openDb` ∥ library dir (record `.wait`), then
  settings + sources. Cache janitor's integrity pass moved 10 s → 30 s
  (it stats every blob). Updates check moved to 45 s and now goes through
  `updatesControllerProvider.notifier.check()` so the bell reloads when
  it lands (the bare repo call never refreshed a mounted bell).
- **ThemeData memo** (app.dart): one instance per `theme id|font id`; the
  font is read with `select` — the app widget used to rebuild the whole
  theme (ColorScheme.fromSeed + GoogleFonts) on every settings write.
- **Thumbnails decode at box width**: `thumbDecodeWidth(context, w)` in
  cover_thumb.dart → `Image.file(cacheWidth:)` on every thumb (browse
  card, library card, detail hero, history/offline/updates covers). The
  blob store keeps full-resolution WebP; a 92×128 thumb used to decode
  and cache all of it. `cover_viewer.dart` stays full-size on purpose.
- **Browse emission coalescing**: `BrowseController._emitCardDoneSoon`
  re-emits at most once per 400 ms during the background backfill (every
  emission re-runs filter+sort and every mounted card's LayoutBuilder /
  TextPainter pass). The final pass always emits; the timer is cancelled
  in `dispose` (a pending Timer at widget-test teardown is fine only
  because the tree — and the notifier — is disposed first).
- **Title-merge caches**: `_titleCandidates` (browse_merge.dart) and
  `_latinMemo` (title_match.dart) — bounded (8192, cleared wholesale).
  `annotateSimilar` skips pairs whose length ratio is < 0.4 (Jaro ≤
  (2 + s/l)/3 and Winkler adds ≤ 0.4·(1 − Jaro), so such a pair cannot
  reach the 0.88 band). The O(N²) pass used to re-normalize both titles
  with three regex passes per pair.
- **Janitor integrity pass**: surviving hashes in a `Set`, so the
  directory walk runs no DB query for known files. A snapshot MISS still
  asks the DB (`known.contains(name) || byHash(name) != null`): a row
  written while the pass runs — a page cached in the reader at that
  moment — must keep its file exactly as the old per-file lookup kept it
  (a Set-only check deleted it as an "orphan"; review pass).

UX invariants:

- **Pull-to-refresh** (`RefreshIndicator` + `AlwaysScrollableScrollPhysics`)
  on Library (→ `load()`), History and Offline (→ `_reload`). Browse had
  it too and it was REMOVED on user request (2026-11-30): the header
  refresh button already re-runs whatever is showing and the pull kept
  firing by accident while scrolling. Do not re-add it to Browse.
- **Static skeletons**: `ui/widgets/static_skeleton.dart`
  (`SkeletonList` / `SkeletonGrid` / `gridColumnsFor`). Library, History
  and Offline show them instead of a bare spinner; they are deliberately
  NOT animated (see the FakeAsync rule above). `LibraryController.load`
  raises `loading` only while there are no cards — a reload after
  add/remove keeps the list on screen.
- **Empty states**: `ui/widgets/empty_state.dart` (icon + message +
  optional action) on Browse, Library, History, Offline, Updates.
- **Haptics**: long-press quick actions (`mediumImpact`), library
  selection + history delete dialogs (`selectionClick`), and the
  pull-to-switch ARM tick — `pullWithFeedback` in pull_next.dart ticks on
  every not-armed → armed transition, so a pull that springs back below
  the threshold re-arms and ticks again (intended).
- **Search overlay history**: per-row ✕ (`SearchHistoryDao.delete`) and
  clear-all. The LOADED list lives in a field (`_history`, null until the
  first open) and is re-read on every open through
  `ref.listenManual(searchOpenProvider)` in initState (auto-closed with
  the element) — never a DB read per rebuild, and none while the sheet is
  closed. State-held, not a `FutureBuilder` future: a future swapped in
  on open has no data for a frame or two, which blanked the rows on every
  open (review pass).
- **Chapter picker** is a StatefulWidget owning its ScrollController:
  fixed row extent 52, opens scrolled so the CURRENT chapter is centered
  (clamped). Picker picks in the paged and novel readers save progress
  before the swap (they used to jump without saving).
- **Paged reader per-page Retry** clears `_error` before re-fetching — it
  stayed set forever, so the page could never recover.
- Settings prefetch slider is 3–12 like the drawer (2 fell outside the
  drawer's range). Detail primary action reads "เริ่มอ่าน ต.N"
  (`detail.start_reading*`) while `vm.lastReadChapterId == null`. Offline
  "delete all" confirms (`offline.delete_all_title/body`); its
  chapter-delete sheet resolves the chapter future once in initState.
- **Drawer header** shows `assets/branding/logo.png` (216 px, LANCZOS
  resize of `Picture/star_codex_icon.png`) as a 48 dp rounded badge.

Widget-test lesson (also in AGENTS.md): hidden IndexedStack tabs are
OFFSTAGE for default finders — `find.byType(X)` skips them, so
`findsNothing` on a hidden tab passes whether or not it is mounted.
Assert mounted-ness with `skipOffstage: false` (shell_lazy_tabs_test).

Found by the audits, deliberately NOT done (user call): Sarabun is
fetched at runtime by google_fonts (first-launch font swap + a Google
dependency; bundling the default family contradicts app_fonts.dart's
"no bundled assets" note). Still open: fat APK / split-ABI (HANDOFF),
`LibraryRepo.load` scanning the chapter table twice, the downloads tick
polling settings + connectivity every second, the novel reader building
a non-builder Column over every paragraph, novel chapter switches
bypassing `replaceReaderRoute` (harmless today).

## 2026-11-30 (3) — Reader page-fetch priority (user-reported)

User report (from an old build, still true in 1.7.3): "if I open
chapter and on page 1, page 2 seems to load FASTER than page 1 …
when I jump from page 1 to page 40 it takes very long, like it loads
page 1-39 first." Root cause confirmed in code: `TaskQueue`
(reader_repo.dart) was a strict FIFO, and every page fetch — visible
page or prefetch — entered it in arrival order. A fast scroll queues a
fetch per page flashed past; the page you LAND on waited behind all of
them. (Page 2 loading "faster" than page 1 on a fresh open was the same
thing: the slot's own build queued page 1's fetch, then seed-prefetch
queued 1..6 — page 1 behind nothing, but any re-queue/retry or sibling
contention reordered it; the structural fix covers both.)

- **`TaskQueue` now takes `{String? id, int priority}`** and serves the
  HIGHEST-priority waiter on every freed slot (first-queued wins ties —
  `strict >` keeps the Queue's insertion order). `reprioritize(id, p)`
  raises a QUEUED task (false = running/finished/unknown);
  `demoteWhere(test, p)` lowers matching queued ids. No timers — still
  FakeAsync-safe.
- **`ReaderRepo.prioritizeVisible(loaded, idx)`** is called by the
  webtoon reader on every page change (and at open, with the resume
  page) and by the paged reader on `_onPageChanged` (and at open): it
  demotes the chapter's earlier queued pages back to reading priority
  and promotes the visible page's fetch to the front. If the page's
  fetch is not queued (disk hit / already running), the promotion arms a
  STICKY flag (`_urgentBeforeQueue`) consumed at enqueue — a promotion
  that arrives while the page's disk-cache check is still running must
  not be lost. Ids are `page:<chapterId>:<idx>`.
- **Reading pages outrank downloads** (`_prioReading = 1`): the
  downloads worker shares this pool (`fetchPage`) with priority 0, so a
  background chapter download can never make the visible page wait.
- **Webtoon seed changed:** `_seedPrefetch(from)` seeds [from..from+5]
  around the RESUME page instead of [0..5] — a chapter reopened at page
  30 used to queue six pages it would not show next.
- Do NOT reintroduce a bare `queue.run(...)` for page fetches — a
  priority-less enqueue is how the regression returns.

Widget-test note: a gated TaskQueue drain loop must pump AFTER
completing a wave — a released waiter starts in a MICROTASK, so
checking the gate list before it runs exits the loop early and leaves a
future forever pending (hung the first version of the new test; now in
AGENTS.md too).

## 2026-12-01 — Post-1.8.0 user bug reports (covers + drawer seek)

Three reports from the released v1.8.0 on the user's phone.

**1. 18+ tab (Manghaha) covers showed grey "HIT-MANGA" posters.** Not a
network failure: the "obito" theme lazy-loads off-screen tiles with the
dummy poster in `src` and the REAL cover in `data-src`
(`dummy_poster_hit-manga.webp` is the exact file in the screenshot).
`parseManghahaTiles`/`parseManghahaDetail` read only `src`. Both now use
`_coverOf` (non-empty `data-src` first, then `src`). Fixture-backed test:
the `I will Plug In`/`Mind Control` lazy tiles must yield their
`uploads/thumbnail/*.jpg`, never the dummy. When adding a source whose
theme lazy-loads, read `data-src` first — Madara/bully/miku/hentaithai
already do.

**2. History rows with no cover (e.g. nano-manga "Ode of the Brave").**
The timeline was deliberately cache-only (`blobRow(cover_hash)`), so it
could only ever show a cover that was both stored AND survived the LRU.
Two ways to lose it permanently: (a) the blob (unpinned — only done
downloads are pinned by `recomputePins`) was evicted; (b) the cover
download failed when the series row was created — `upsertFromDetail`
stores `cover_hash` only on the create/`byNorm` paths and never retries
for an existing `(source,url)` link. `SeriesRepo.coverForSeries(seriesId)`
now serves the blob when present and otherwise refetches from
`series_sources.cover_url` (the same candidate walk as the grid thumbs)
and heals `series.cover_hash`. Never throws; null keeps the placeholder.
Invariant: cache-only image paths must have a repair path, or an evicted
blob is a permanent blank.

`coverCandidates`/the WP size-suffix walk moved from
`ui/browse/cover_thumb.dart` to `data/storage/cover_urls.dart` so the
data layer can share it (cover_thumb re-exports it; existing imports and
tests keep working). History tiles are now KEYED by chapterId so a
filter keystroke doesn't recycle a tile's cover future across rows.

**3. Reader drawer slider could not jump far** ("on page 6 I can scroll
up to around 10, jumping to 30-40 lands back at 10"). Root cause:
`RenderSliverList` estimates `maxScrollExtent` from the children built so
far (viewport + cacheExtent), so the webtoon strip's `ListView.builder`
reported an extent worth ~10 pages and `_jumpTo` clamped there. The
webtoon reader now uses `ListView.custom` with `SlotListDelegate`
(`ui/reader/slot_list.dart`), whose `estimateMaxScrollOffset` returns the
sum of the reader's `_heights` — exact, because every slot has a reserve
(estimate until dims resolve). Do NOT switch back to a plain
`ListView.builder`: the extent must stay truthful for the slider.

Drawer seeks also had a fetch-ordering bug: `_jumpTo` used a 250 ms
`animateTo`, and every intermediate page change called
`prioritizeVisible`/`_prefetchFrom` — so a page-1 → page-40 seek queued
pages 1-39 ahead of the target (the same class of bug as the earlier FIFO
report). Webtoon seeks now `jumpTo` (one update = only the landing page
is promoted); the paged reader uses `jumpToPage` for the same reason.
Seek while dragging is intentional — it previews pages live.

Tests: manghaha lazy-tile parsing, `SlotListDelegate` extent + far jump +
live height fix-up, `coverForSeries` miss → repair → warm hit → LRU
eviction → repair again. 394 tests green, analyze clean. **Shipped as
v1.8.1** (versionCode 32, release commit 49ead6f).

## 2026-12-03 — Webtoon + Bookstore tabs, filter rework, backup file, cover transition, nekopost AI

User requests of 2026-12-03 (binding decisions, one go-ahead covering the
whole batch; each unit lands as its own checklist commit):

1. **Webtoon tab** — webtoons.com/th as its own drawer tab, free episodes
   only, searchable from the global search overlay.
2. **Bookstore tab** ("Browse Bookstore") — coin-shop style sites; the app
   reads FREE chapters only, sorted by update, every catalog category of a
   site in one tab (18+, novels and manhwa are NOT split into separate
   tabs), and the yaoi filter applies. Sites: kairew.com, readtoon.com,
   readaivel.com, pengi.co, readrealm.co, duckki.net, chaply.net.
3. **Cover-to-detail transition** — a shared-element (`Hero`) flight from
   the cover to the detail page.
4. **Backup file** — ONE text file (JSON) holding library / favorites /
   categories / reading history + progress / settings; no images; import
   on another phone restores it.
5. **Nekopost** — add `/novel` and `/ai_project` (Novel AI included) to
   what the app pulls; keep `/manga` and `/original_novel`; `/comic` stays
   out (user: newbie artists, not of interest).
6. **Browse filter sheet** — it opens laggy (too many tag chips); Type
   must be multi-select; a "hide 18+" checkbox (default OFF, placed above
   Status); and a title's type chip reads "Manhwa 18+" / "Novel 18+" when
   it is KNOWN to be adult — never guessed.
7. Per-site research specs are kept in `Docs/Reseach/<site>.md` (the
   user's folder spelling) for future sessions.

### Decisions

- **Scopes and tabs.** `BrowseScope` gains `webtoon` and `bookstore`;
  `webtoonSourceIds` / `bookstoreSourceIds` mirror `mixSourceIds`. Each
  scope gets its own `BrowseController` (same pattern as Mix). Drawer order
  becomes Browse(0) · Mix(1) · 18+(2) · Webtoon(3) · Bookstore(4) ·
  Library(5) · History(6) · Offline(7) · Settings(8) — browse-type tabs
  stay together. `kTab*` (core/providers.dart), `NavigationShell._pages`
  and `browseScopeForTab` (search_overlay.dart) MUST stay in sync; the tab
  index is not persisted, so nothing migrates.
- **Free chapters only (decision D, 2026-10-23, unchanged).** An adapter
  EXCLUDES locked episodes from the chapter list (the Toonary `premium`
  precedent) and never requests locked content. No paywall, login or
  Cloudflare circumvention anywhere in this batch.
- **Adult flag.** `SourceSeries.isAdult` (listing) is the only new field
  adapters set when the site says so. A browse card is adult when any
  member's listing flag is set OR the stored tags match `adultMarkers`
  (`18+`, adult, mature, smut, hentai, nsfw, r18, เฉพาะผู้ใหญ่). The type
  chip gets a " 18+" suffix only then. `BrowseFilters.hideAdult` drops
  those cards (session-only, default off).
- **Type multi-select.** `BrowseFilters.types` (a set; empty = off)
  replaces the single `type`.
- **Filter-sheet lag.** The Tags section built one `FilterChip` per tag
  name in the DB inside a non-lazy `Wrap` — hundreds of chips laid out
  synchronously at open and again on every toggle. The tag cloud is now
  built lazily row by row, with a search field and selected tags pinned.
- **Yaoi filter.** `mix_hide_yaoi` (default on) now also guards the
  Bookstore tab — the user asked for the same filter there.
- **Nekopost feed.** `project/latest` EXCLUDES AI projects entirely
  (probed 2026-12-03: 0 of 50 AI novels and 0 of 8 AI comics appear in the
  regular feeds; AI titles only reach the app through search today).
   `/novel` = type `n`, `/original_novel` = `f`, `/manga` = `m`,
   `/comic` = `c`. `latest()` now merges `project/latest` for m + f + n
   with `project/list/ai` (`type` `cm` comics + `fn` novels,
   `aiLevel: MAJOR_AI`, `sort: latest`), deduplicated by pid. AI rows use
   `latestRelease` as the update stamp and `latestChapterNo` as the
   chapter hint.
- **Backup format** (`format: "starcodex-backup"`, `version: 1`, a single
  JSON text file): `settings` (every key), `categories`, and `series` —
   each with title/type/status/description, tags, category names, library
   membership (favorite ladder, added_at, last_seen_at), its source links
   (source id, url, source title, cover URL, last chapter/updated stamps)
   and the chapters that carry read progress or history (source, number,
   title, url, page index, completed, read_at, times read). No blobs, no
  page lists, no downloads. Import MERGES (never deletes): series by
  `title_norm`, links upserted with `fetched_at = 0` so the next detail
  open refreshes them, chapter rows inserted with `ConflictAlgorithm.
  ignore` so existing local progress always wins, library/category rows
  unioned. Covers and pages re-download from the stored URLs.
- **File access without a new dependency.** A tiny method channel
  (`star_codex/backup`) in `MainActivity.kt` opens Android's document
  picker (`ACTION_CREATE_DOCUMENT` / `ACTION_OPEN_DOCUMENT`, `application/
  json`) and writes/reads the chosen document; Dart builds and parses the
  JSON. No pub dependency is added. (`FlutterActivity` is a plain
  `Activity`, not a `ComponentActivity` — `registerForActivityResult` is
  unavailable there, so the channel uses the classic
  `startActivityForResult` + `onActivityResult` pair with one pending
  reply; read/write run off the main thread like the image slicer.)
- **Backup code.** `data/backup/backup_models.dart` (model + codec,
  `BackupFormatException` for foreign files and NEWER versions),
  `backup_repo.dart` (`BackupRepo.export` / `import` — ONE transaction on
  import; links and chapters of sources this build does not know are
  skipped; `fetched_at = 0` marks restored rows stale), `backup_files.dart`
  (the channel), `backup_providers.dart`; UI `ui/settings/
  settings_backup_section.dart` (Settings → สำรองและกู้คืนข้อมูล: export
  tile, import tile behind a confirm dialog; imported settings are pushed
  through `settingsProvider` so theme etc. apply at once, then the Library
  reloads). Chapter identity is (series, source, number), so a later
  chapter-list refresh updates the restored row and its read state
  survives — a bare "started" marker (page 0, not completed) is encoded as
  `"started": true`. Tests: `backup_test.dart` (codec, rejections, phone A
  → file → phone B, merge idempotency + local-progress-wins, unknown
  sources), `settings_backup_section_test.dart` (mocked channel).
- **Cover transition.** `ui/cover_hero.dart` (`CoverHero`): tag
  `series-cover-<seriesId>`; a cover that renders from a known blob file
  remembers its path, and the detail SKELETON paints that file inside the
  Hero — the flight can only start in the route's first frame, and that
  frame is the skeleton (the series row loads right after the push).
  Sources: Library grid/list covers (`library_card.dart`) and Browse
  cards whose group is already materialized (`SearchGroup.dbSeriesId`,
  set by the DB enrichment and carried across merges); an un-materialized
  Browse card opens with the plain transition. Two hard invariants from
  the SDK: the hero collector skips a DISABLED `HeroMode` but NOT
  offstage widgets, so the shell wraps every tab in
  `HeroMode(enabled: i == index)` (visited tabs stay mounted — the same
  series can sit in Library AND Browse); and a tag may exist once per
  route, so the Browse list gives it to the FIRST card of each series
  only. Placeholders never fly (only the loaded image is wrapped); the
  system "remove animations" setting disables the flight. Reader pushes
  of the detail screen have no source hero and keep the plain route.
- **Sources seed.** New sources append to `_seededSources` with a db
  version bump (the v11/v13/v14 pattern) and ship enabled.

### As built (all units landed 2026-12-03; commits 1573412…38c81d6)

- **Tabs.** Final order as decided: Browse 0 · Mix 1 · 18+ 2 · Webtoon 3
  · Bookstore 4 · Library 5 · History 6 · Offline 7 · Settings 8; db v15
  seeds `webtoon`, v16 seeds the six bookstore rows (27 sources). The
  main feed and the Library "normal" filter use `isNormalSource()` so the
  single-tab universes never leak into them. Scope→controller lives in
  `ui/browse/browse_scope_providers.dart` (the file was split out to keep
  browse_controller.dart at its size limit); `_scoped()` mirrors the
  older providers' settings wiring, and the Bookstore one reads
  `mix_hide_yaoi` for its yaoi resolver.
- **SessionCookies (new).** `core/net/session_cookies.dart`: a per-SITE
  in-memory store, enrolled only by an adapter that needs it
  (`kairew.com`; `readtoon.com` with the seed `rt_guest_mature=1`).
  `SafeHttp` sends `Cookie` on the direct lane and the cronet/webview
  lanes (merged with a relayed clearance cookie) and absorbs `Set-Cookie`
  from both lanes. Matching is host-equal or dot-suffix; only
  `name=value` is kept (attributes and Expires dates are filtered), a
  value the server empties is dropped. Not a general cookie jar: every
  non-enrolled host behaves exactly as before. This is what makes
  kairew's `image5.kairew.com` pages loadable — the reader-page GET in
  `pages()` creates the session grant, and the image pipeline's own
  `getBytes` then carries the pair.
- **JSON POST on the lanes (fix).** `_laneFetch` used to send
  `body is String ? body : null`, so a Map body (nekopost/pengi/duckki/
  chaply JSON POSTs) was silently dropped when the request was re-sent
  on the cronet lane. It is now `jsonEncode`d exactly as dio would.
- **Bookstore feed order.** kairew cards carry no update stamp (the site
  has none), so with the default sort they would all sink under every
  dated card. The Bookstore controller sets `fairUndated`: the repo
  interleaves sources round-robin (both the onPartial and the normal
  page path) and `sortGroups(undatedFollowNeighbours: true)` makes an
  undated card borrow the nearest dated card's sort key — ORDERING only;
  the card still shows no date and nothing is invented. All other tabs
  keep the strict "unknown sinks" rule.
- **Image hosts.** Image-class additions (4 concurrent / 200 ms):
  `.pstatic.net` (webtoon), `image5.kairew.com`, `.nobuild.pro`,
  `.pengi.co` (subdomains only), `cdn.duckki.net`,
  `image.readrealm.co`, `.chaply.net`.
- **readaivel is OUT.** Its reader requires a Cloudflare-Turnstile guest
  session; a catalog that cannot open a chapter is worse than no
  catalog. Recorded in `Docs/Reseach/readaivel.md` and STATE.md.
- **Adapter deviations from the specs** (each re-probed live by the
  worker): kairew chapters via `/search-episode?q=` because
  `/episodes?page=` ignores paging; readtoon novel text is client-built
  (same exchange as pages) not server HTML; chaply's `POST /api/search`
  needs `sortBy:"latest_episode"` (the default order is not by update)
  and a browser UA; webtoon search uses the two paginated search
  sections (not the combined preview), date parsing has a local dotted
  Thai-month table (`พ.ย.`/`ธ.ค.` …) because `core/utils/thai.dart`
  `parseSiteDate` cannot parse those today (left as a shared-util fix for
  later).
- **WAF ladder, JSON APIs (2026-12-03, found on-device).** duckki's zone
  answers a challenged JSON POST with an **empty 204** (`server:
  cloudflare`) — an empty 204 on a non-GET is now challenge-shaped on
  every lane. On the WebView tier a JSON POST runs as a same-origin
  `fetch()` inside the cleared page (`WebviewGate.postJsonInPage`):
  `cf_clearance` is bound to the engine/UA/IP that solved it, so
  relaying the cookie to cronet can stay challenged, and a form
  navigation cannot carry JSON. Form POSTs (niceoppai) keep the
  `postUrl` tier. After a solve, GET bytes are re-fetched through cronet
  with the freshly relayed clearance; the solved document is only the
  fallback (its `outerHTML` is not the API's body). Never automate the
  captcha itself; interactive challenges stay behind the visible
  manual-unlock dialog.
- **Tests.** 551 total, analyze clean; new coverage: cookie store + both
  lanes, JSON POST lane body, Bookstore feed order (round-robin +
  neighbour key, and the main-tab control case), v15/v16 migrations,
  scope/tab mapping, tag-cloud filter sheet, Hero pairing, backup
  codec/repo/widget.

## 2026-12-04 — post-v1.9.0 bug reports (device pass)

- **Novels never open an image reader.** `resolveReaderMode` returns
  `ReaderMode.novel` whenever the series type is `novel`, before any
  per-series/global override: a "paged"/"webtoon" choice on a text
  chapter called `pages()`, which has no images and threw "bad names" —
  the black screen / permanent error the user reported (series 2101 had
  `reader_mode_2101 = 'paged'`). The novel drawer now offers only
  auto/novel and shows the EFFECTIVE mode for a stale image override.
  Content can still disagree with the type: duckki renders some novels
  as page IMAGES — the novel reader therefore falls back to the image
  reader (primes the page cache first) when `novelText` yields nothing
  but the chapter has pages.
- **Novel black-strip layout bug (same report, second cause).** With the
  text loaded, the novel reader's `Stack` had exactly one NON-positioned
  child — the top bar — so the Stack sized itself to the bar (~100 px)
  and `Positioned.fill` clipped the whole chapter to a black strip under
  it (only the first line showed; the loading/error `Center` is
  non-positioned and expands, which is why the error state looked
  normal). The top bar is now inside `Positioned(top/left/right)`: with
  every child positioned the Stack takes the body's full size. Verified
  on-device via the VM service render tree — viewport `411.4×914.3`,
  clip full height (was `411.4×99.8`). The chapter then opens with
  ~1.5 blank lines between the bar and the first word (the bar is an
  overlay; the old 60 px padding put line 1 underneath it — user
  follow-up), and scrolls exactly as before.
- **pengi/duckki readers are client-rendered.** Their `/read/<uid>`
  HTML is an empty Nuxt shell: the raw body carries no
  `img[data-reader-page]`/`div.prose`, which is why every chapter ended
  in "no reader content" (probed on-device 2026-12-04; the research
  captures were Playwright `outerHTML`, i.e. hydrated DOMs). New:
  `WebviewGate.fetchRenderedHtml` / `SafeHttp.getRenderedHtml` navigate
  the WebView, solve the challenge, wait until a ready selector matches
  and the node count settles, then read `document.documentElement
  .outerHTML`. Nuxtshop `pages()`/`novelText()` fall back to it when the
  raw parse finds nothing. Ready selectors are per-kind —
  `img[data-reader-page], div[class*="max-w-[800px]"] img[data-lazy-src]`
  for comics (the shell has unrelated UI lazy-images) and `div.prose`
  for novels (an early generic match read the shell before the text
  painted). Verified on-device: 33 pages + a real WebP per comic,
  pengi novel text 9.8 KB.
- **Bookstore cards show the FREE chapter amount.** Coin-shop listings
  count locked chapters (`total_chapter` includes them); detail chapter
  rows are free-only by construction (decision D). `BrowseCandidate`
  carries `listingCountsPaid` (set from `bookstoreSourceIds`);
  `SearchGroup.chapterCount` prefers `dbChapterCount` for such a card.
  The count is PER PRIMARY SOURCE (`ChaptersDao.countsBySeries` groups
  by series AND source) — a merged card shows the list the detail will
  open, not the sum of sibling links. `materializeIncompleteGroups`
  gained class 4: dated+described coin-shop cards with no stored
  chapter rows still get a detail fetch (burst-capped like class 3),
  so counts correct themselves after paint and persist for later feeds.
- **Debug-build lag.** v1.9.0 added `kDebugMode` success logging for
  EVERY network response (`safe_http direct:` / `safe_http lane:`),
  including each image download — hundreds of logcat writes per scroll
  in debug builds. Removed; failure diagnostics (`source test failed:`)
  stay.
- **Novel appearance settings are novel-only (2026-12-04).** The novel
  drawer stores `novel_font` (family id from `starFonts`),
  `novel_fg_color` / `novel_bg_color` (ARGB ints), plus the existing
  `novel_font_size`, `novel_line_height`, `novel_bg_opacity`; the image
  readers and the app theme never read them. Color defaults come from
  the legacy `novel_theme` presets (light/sepia/dark) — the preset
  control was replaced by the explicit swatches.
- **Filter sheet layout, final (2026-12-04).** The 2026-12-03 split
  layout (fixed tag pane on the bottom half) is SUPERSEDED: the sheet is
  one content-sized scroll, and the tag section is a collapsed header
  ("แท็ก (n)") at the end that expands into the search field + a
  bounded 220 px `TagCloud` (`TagCloud.padding` lets the sheet pass zero
  side padding because its own scroll supplies it). The lazy cloud is
  unchanged. BrowseFilters gained `onlyAdult` / `onlyAi` — the opposites
  of `hideAdult` / `hideAi`; unknown cards never match an only-filter,
  and the UI keeps each hide/only pair exclusive.
- **Novel custom-color dialog (2026-12-04).** An HSV picker: 2D
  saturation/value square, hue strip, hex field, OK/Cancel — replaces
  the first-pass RGB sliders (user feedback: the square is easier).
- **Tests.** 556 total, analyze clean; added: novel resolves text reader
  under image overrides, coin-shop card prefers the stored free count
  (and a normal source keeps its listing hint), per-source chapter
  counts.

## 2026-12-04 (2) — Browse paging under filters + tag judging (user-reported)

Report (normal Browse feed, all sites): tags/chips for 18+ and novel
showed 5–6 titles; scrolling loaded nothing more even after minutes, and
scrolling was laggy. Four separate causes: (a) load-more hung off the
LAST VISIBLE card's builder — under a filter the list was either empty
(no card built → nothing ever loaded) or short (last card always built →
endpoint refetched nonstop); (b) the similar-band pass reran O(n²) over
the whole merged list on every page — 6.5 s of a 7.4 s page merge at
3,000 cards on the UI isolate; (c) `enrichGroups` read its first 120
groups, so scrolled-in cards never received their stored type/tags and
could not match a filter; (d) a tag / 18+ / status filter can only match
cards with a stored row, and no main-feed listing carries those signals
— later pages could not match *by construction*.

- **Load-more is SCREEN-driven now.** The list reports a scroll near its
  end (300 px) and, after every frame, calls
  `BrowseController.fillIfShort()` while the filtered view is empty,
  cannot scroll, or sits at its bottom; `stopFill()` ends a burst once
  the view fills. NEVER put a paging trigger back inside an itemBuilder
  — that is cause (a). Guards: `_paging` (one page pipeline at a time)
  and `_replaceInFlight` (no page 2 while page 1 still streams — a page-2
  fetch bumps `_fetchSeq`, which made every remaining page-1 partial and
  the final emission look superseded; the feed kept only the fast
  sites). `_canPage` = !loading && !loadingMore && !_paging &&
  !endReached && !_replaceInFlight.
- **Burst budgets.** `maxEmptyFillPages` = 6 silent pages (a page that
  adds nothing the filter shows); `maxEmptyDetailPages` = 3 when the
  filter needs detail pages (each un-rowed card costs a fetch before a
  page counts as silent). At the cap `BrowseState.morePaused` goes on and
  the UI offers an explicit "โหลดเพิ่มเติม"; scroll or the button starts
  a fresh burst. A page adding no group AND no member is a STALL (some
  engines repeat their last page) → pause, never an endless loop.
  `endReached` still means every source returned nothing.
- **Similar-band pass is incremental.** `mergeGroupLists` carries the old
  `similarTo` indices (positions unchanged) and `_annotateAppended`
  computes only pairs involving appended groups plus "dirty" old groups
  (gained a member → its primary/title may differ); their stale
  relations are cleared first. `mergeMatches` (same table, no similar
  band) uses a tighter 75 %-length bound. Measured: one page merged into
  3,000 groups 7.4 s → 1.2 s in the test VM. A test pins the incremental
  result to the full `annotateSimilar` pass (including a dirty card whose
  relation must disappear). REMAINING: the incoming-vs-loaded compare is
  still O(page × loaded) on the UI isolate; if deep-scroll merges are
  felt, move `mergeGroupLists` to `Isolate.run` (plain data).
- **Hydration covers every loaded card.** `BrowseRepo.hydrateWindow`
  (120) stays the per-call window; `BrowseController._hydrateAll` chunks
  the page-1/partial/fresh-tail lists, so stored type/tags/intro reach
  cards past the old first-120 window.
- **Filter judge pass** (`browse_filter_judge.dart`, extension
  `BrowseRepo.judgeForFilter`). `BrowseFilters.needsDetail` (tags /
  status / onlyAdult / onlyAi / any type filter) and `needsDetailFor(g,
  f)` decide which cards a detail page can still rescue — a card that
  fails only on signals no listing carries. A card the listing already
  rules out (known type, too few chapters, known-adult under hideAdult…)
  is never a candidate. Each candidate gets ONE detail fetch (same path
  as opening it: `refreshDetail` → row → `applyRowToGroup`), then
  `onCardDone` → coalesced emission, so it appears the moment it matches.
  NEWEST loaded card first (list is page 1 → N, walked reversed), six
  workers take the sites round-robin; safe_http's per-host limiter stays
  the gate.
- **One attempt ledger for both detail passes.** `BrowseRepo.materializeAttempts`
  (primary URL → ms) is public for the judge extension; both passes
  record a card the moment they QUEUE it (synchronously), so they never
  fetch the same card twice even while running concurrently. The judge
  runs BEFORE the generic backfill in `_enrichInBackground` (matches
  surface first).
- **UI.** A 2 px `LinearProgressIndicator` sits under the Browse app bar
  (`starAppBar(bottom:)`, always laid out so the body never jumps) while
  `loadingMore || filling`; the list footer shows
  "กำลังโหลดเพิ่มเติม…", or the explicit load-more button when paused; an
  empty filtered view says "ยังไม่พบเรื่องที่ตรงกับตัวกรอง" with load
  more + clear filters instead of a dead "no results".
  `BrowseFilters.hasConstraints` (everything but sort) picks the copy.
  The status/tag hint text now says unvisited cards are checked one by
  one.
- **Tag semantics unchanged:** multiple selected tags are OR
  (`f.tags.any`). If the user expects AND ("18+ novel"), that is a UI
  decision to confirm before changing it.
- **Tests.** 564 total, analyze clean; added: empty filtered view pages
  until a match; burst pauses and resumes; no page 2 while page 1
  streams; hydration past the window; judge pass makes an
  only-on-detail-tag card visible with exactly one fetch;
  incremental-annotation == full pass; `needsDetailFor` matrix; a widget
  test (filter empties the feed → keeps loading → the match appears).
  The 3,000-card merge benchmark was a temporary test, not committed.


## 2026-12-04 (3) — Performance batch (six items)

User asked for app-wide latency work after the paging/filter batch. All
six landed, one commit each: `76d8268` (worker), `5d035ae` (library),
`58c6ac0` (novel reader), `87abd7a` (card cache), `d5ade76` (isolate
merge + fonts). 570 tests; bench numbers in the commit bodies and
`Docs/PERF_PLAN.md`.

- **Downloads worker is event-driven-ish.** `DownloadsRepo.start()` arms
  a self-scheduling loop: active interval 1 s while
  `downloadsDao.byState('queued')` is non-empty, idle probe 30 s
  otherwise; `wake()` (enqueue/resume) schedules immediately; `stop()`
  cancels. Tests drive `tick()` directly and must not rely on loop
  scheduling (`_loop` gates it). NEW queue-insert paths MUST call
  `wake()` — the detail screen goes through `downloadsRepo.enqueue`.
  Never reintroduce an always-on 1 s periodic timer (two DB queries + a
  connectivity check per second, forever).
- **`LibraryRepo.load()` is library-scoped.** Every chapter/link/tag read
  joins `library`; the dated-chapter collection feeds the new-badge rule
  in ONE pass (the completed sets exist only after the loop). Keep it —
  the chapters table holds every card the feed ever materialized. Test:
  'non-library series never leak into the counts'.
- **Novel reader body is cached.** `_paragraphs` is split once in
  `_open`; `_chapterBody()` returns a cached `Column` (key `novel-body`)
  rebuilt only when the paragraph list INSTANCE or a style input
  (family/size/line/color) changes. Scroll `setState`s must never
  rebuild it — a new `TextSpan` marks every paragraph dirty (spans
  compare by identity) and the old code re-split the text per tick. The
  end-of-chapter button sits OUTSIDE the cached body. Test: 'novel body:
  scrolling keeps the widget, fonts rebuild it'.
- **Page merge runs off-thread.** `mergeGroupListsOffThread`
  (`browse_merge_isolate.dart`) = `Isolate.run(mergeGroupLists)` on
  device, INLINE when `Platform.environment['FLUTTER_TEST'] == 'true'`
  (widget tests are FakeAsync). Results are copies — read the returned
  list. `mergeGroupListsInIsolate` is the un-gated entry the equality
  test uses. Never add heuristic pre-filters that could drop a real
  merge (a duplicate card is a correctness bug here).
- **Fonts are bundled.** Six Thai-capable families × 400/500/600/700 in
  `app/assets/fonts/`, named
  `<Family>-<Regular|Medium|SemiBold|Bold>.ttf` — google_fonts matches
  the asset manifest by that SUFFIX and loads the bytes itself. Files
  are sha256+length-verified against the package metadata (URL:
  `https://fonts.gstatic.com/s/a/<sha256>.ttf`);
  `test/fonts_assets_test.dart` pins every name. Add a family by
  vendoring it the same way + extending that test. Latin-only families
  stay runtime-fetched on purpose.
- **Card measurement cache.** `ResultCard._introLinesFor` memoizes via an
  `Expando` keyed by the SearchGroup instance (dies with the group) with
  every measured input in the inner key — groups are MUTATED in place by
  enrichment, so the instance alone is not enough. Chip-label widths have
  their own bounded memo. Test: 'intro lines: cached across rebuilds,
  recomputed when the card changes'.

## 2026-12-06 — Search redirect guard, oremanga v2 site, image queue, db v17, lazy lists

The user picked items 2/4/5/6 of the post-v1.9.2 audit and reported three
bugs. All landed, one commit each: `bff5e87` (search), `0653f63` (detail
intro), `9451beb` (download snapshot), `ac7abe8` (database), `367fdde`
(lazy lists), `cc5cca9` (image queue), `f3b5c18` (feed polish), `e2a8d8e`
(oremanga). 613 tests; plan, live-probe tools and numbers in
`Docs/BATCH_PLAN_2026-12-06.md`.

- **A redirected search is an empty search.** `SafeHtmlPage.uri` carries
  the URL a GET ENDED on: the WebView lane follows redirects itself and
  reports `location.href` through the `x-final-url` header; every other
  lane leaves the last hop to SafeHttp. `MadaraSource.search()` returns
  `[]` when the final URL lost its `s` parameter, and for the classic
  layout it reads `.c-tabs-item__content` rows ONLY — nano-manga 301s a
  no-match search to its homepage and the shared parser returned the
  homepage's latest grid as "results" (dated feed cards sorted above the
  real hits). `.page-item-detail` is FEED markup, never a search hit.
  `search()` has its own entry point; `_parseTilesBody` keeps the classic
  branch for the FEED (dropping it once emptied nano's feed — pinned).
  Tests: `madara_search_test`, `safe_html_page_uri_test`. Live:
  `tool/search_probe_test.dart` must print `FEED-AS-SEARCH: none`.
- **oremanga.net is a Next.js App Router site** (rebuilt; seen
  2026-12-06). Series `/manga/<slug>` (old `/series/<Slug>/` 301s),
  chapters `/manga/<slug>/chapter-<n>` (old `/<slug>/<n>-<slug>/` 404s —
  `oremangaLegacyChapterUrl` rewrites rows stored before the rebuild).
  A chapter page renders only page 1 as `<img data-pg>`; the ordered list
  is in the RSC flight payload `"pages":[{"index","src","puzzle",…}]`
  (`oremanga_reader.dart`): `access` must be `free` (a paid chapter
  throws parse), pages with a `puzzle` are skipped — never requested or
  decoded. The series page lists only a WINDOW of chapters behind
  "ดูทั้งหมด N ตอน"; the missing integers up to the largest listed number
  are synthesized (capped at N). Feed = `/latest` + `/latest/page/N` (24
  tiles; the homepage shows only the first 12), search = the site's
  public `GET /api/v1/search?q=&page=N` JSON (`/?s=` returns the homepage
  now). Fixtures `oremanga_v2_*`; live probe `tool/oremanga_probe_test.dart`
  (24 tiles / 39 chapters / 52–82 pages). **bully-manga was rebuilt too**
  (`.mc-*` selectors count 0) and its adapter was rewritten in `ac3b8b1`:
  feed `/genres/all` + `/genres/all/N` (never `?page=` — it repeats page
  1), search `/search?keyword=`, series `/<slug>` with the chapter window
  filled to the page's own total, and reader pages from the flight
  payload's `"images":[…]` array (the rendered `<img class="pg">` tags are
  logo placeholders); old chapter URLs already match the new shape, no
  shim. Fixtures `bully_v2_*`; live probe `tool/bully_probe_test.dart`.
- **Images have their own queue per host.** `RateLimiter.acquire(host,
  image: true)` → gate `img:<host>` with the image rule (4 concurrent /
  200 ms), so a chapter's pages never wait behind that site's detail
  fetches. `ImagePipeline` sets `image: true` on `SafeHttp.getBytes` —
  the app's only binary GET. `_imageHostSuffixes` still upgrades
  NON-image requests on those hosts; `registerImageHost` is gone — do not
  reintroduce a host list for images, mark the request. Tests:
  `rate_limiter_test` (fake time needs the `clockMs` seam — FakeAsync
  does not advance `DateTime.now()`).
- **Database v17 + WAL.** WAL is on through the manifest meta-data
  `com.tekartik.sqflite.wal_enabled` (sqflite_android leaves it off):
  `manga_reader.db-wal` / `-shm` sit next to the DB — copy the DB only
  after `am force-stop`. v17 adds `idx_series_sources_link (source_id,
  source_url)` and `idx_downloads_state (state, priority DESC,
  created_at ASC)`; the upgrade chains through `continue next15;` (every
  new `case` must chain the previous one the same way).
- **Chapter upsert reads each series' stored numbers ONCE.**
  `ChaptersDao.upsertAll` builds an identity map per (series, source)
  from one query, falls back to the epsilon query only on an exact miss,
  and a number inserted inside the loop joins the map. An "exact seek
  first" variant was measured and dropped: the old query already used the
  `(series_id, source_id)` index prefix, and the miss-then-fallback made
  first-time saves slower.
- **One write per fetched page.** `ChaptersDao.setPageStored` (hash +
  bytes + dims in one UPDATE); `ReaderRepo.cachedFile` reuses the blob
  row it already read + `blobs.fileExists`. `BlobStore.write` keeps
  `flush: true` on purpose — the blob row must never point at data that
  is not on disk.
- **Download snapshot.** `DownloadsDao.queueRowsWithDetails()` is ONE
  joined query in the old state-rank order; `refreshSnapshot` maps it
  (`_queueRow`). Mid-chapter it is coalesced to one rebuild per second
  (`_refreshSnapshotThrottled`, real time, no timer); `tick()` rebuilds
  unconditionally after a chapter, so the final state is never stale.
  New queue fields go into BOTH the query and `_queueRow`. Hook:
  `debugSnapshotBuilds`.
- **Feed rows are keyed** `<sourceId>|<url>` of the primary member
  (duplicates suffixed `#1`, `#2`) with `findChildIndexCallback`, so a
  re-sorted row keeps its element and cover state; a row whose primary
  member changes reloads once. `_judgeLoadedNow` returns before touching
  state when no filter needs detail pages (it used to emit twice per page
  and flash the activity strip).
- **Detail intro is capped** at 35% of the screen height
  (`_introMaxHeightFraction`) and scrolls inside it — the header is a
  fixed Column, and an uncapped 30+ tag panel left the chapter list 0 px.
- **History / Offline lists are lazy.** `HistoryList`
  (`ui/library/history_list.dart`) is a CustomScrollView + SliverList over
  flattened header/row items; Offline keeps its fixed rows as
  SliverToBoxAdapters and builds the ready groups lazily. Off-screen rows
  are DISPOSED — an expanded offline group collapses once it scrolls far
  out of the window (accepted).
- **Parallel Deepseek workers (workflow).** Five workers on disjoint
  file sets in ONE working tree, Flutter runs serialized through
  `scripts/flutter-locked.sh`; the orchestrator reviews every diff, runs
  the full suite and commits per item. A worker's half-edited file breaks
  compilation for everyone — test runs retry until it compiles. Workers
  report honest "not a win" measurements (the upsert seek above); act on
  them instead of committing the plan as written.

## 2026-12-06 (2) — Dates only tighten; background work yields to the reader

Two user reports after v1.9.4. Plan, measurements and the revision log:
`Docs/BATCH_PLAN_2026-12-06-2.md`.

- **A stored date only ever TIGHTENS (moves earlier), never loosens.**
  `tightenStamp` (`ChaptersDao.upsertAll`): for an existing chapter row a
  later incoming date is ignored, an earlier one (an exact time, or a page
  that admits an older time) replaces it, and no incoming date keeps what
  was stored. Every path that writes a date for an already-known chapter
  goes through it — `_applyDetail`, `upsertFromDetail`, the update
  checker — and the three derive a link's `last_updated_at` from the map
  `upsertAll` RETURNS (the stored value), never from the adapter's raw
  `chapters.last.uploadedAt`. Relative labels ("วันนี้", "2 นาที") are
  anchored at the fetch moment; a refetch of the same chapter is always a
  worse estimate than the first sighting.
- **Listing stamps are sticky BEFORE the first paint.** `feed_sticky.dart`:
  `stickyStamps` / `stickifyItems` read a listing's anchors in one query
  and write them in one transaction (`FeedAnchorDao.getAll` /
  `upsertAll`), and `BrowseRepo` runs them per source BEFORE a partial
  emits, plus in `search()` and `genre()` (they never used to) and in
  `_recentStamps` (the stale re-check wrote the raw grid stamp into
  `series_sources` at every app start — the reported reset). A new field
  that turns a listing stamp into something shown or stored must go
  through `stickyStamps`.
- **A day-level tile takes the stored date of its chapter (or a newer
  one).** `SourceSeries.lastUpdatedIsDayLevel` / `SourceRecentStamp.dayLevel`
  (bully cards — the site shows nothing finer than "today"), carried onto
  `BrowseCandidate.dayLevel`: the tile's stamp is a first-sighting upper
  bound, so when the series link already stores an EARLIER date for the
  same chapter number OR A NEWER ONE (`SeriesDao.linkDatesForUrls`, one
  indexed read per listing) that wins (`stickyStamps`). The "newer"
  half matters because the cached feed page lags the series page — the
  emulator showed a tile at 945 while its page was already at 949 — and
  either way the stored date is the freshest KNOWN update. A stored date
  for an OLDER chapter says nothing and never applies. A card's date is
  the FRESHEST of listing and stored values (`SearchGroup.lastUpdatedMs`),
  so without this a late first sighting shadowed the exact time (seen on
  the emulator: card "just now", its own detail page "11 hours ago").
  Minute/hour labels never take this path — a date-only 20:00 anchor can
  be worse than the label.
- **Day-level cards get their exact time in the same session**
  (`browse_day_level.dart`, an extension on `BrowseRepo`):
  - class 5 of `materializeIncompleteGroups`: a day-level card whose
    chapter has no DATED CHAPTER ROW gets one detail fetch
    (`needsExactTime` / `fetchExactTime`; one bulk read per source per
    round through `SeriesDao.datedChapterNumbersForUrls`). The proof is
    the chapter ROW, never the link date — the grid re-check
    (`_refreshStale`) writes the link alone with a first-sighting date,
    and reading that as "we have the time" left nearly every bully card
    without its exact time (first version, caught before shipping). One
    fetch per new chapter (a dated row for the tile's chapter or a newer
    one counts); the 6 h ledger covers failures.
  - `tightenDayLevelTile`: both `onCardDone` callbacks (backfill + judge)
    tighten the card's tile the moment a fetch stored a date — the feed
    had already stamped its tiles seconds earlier, so otherwise the card
    corrected itself only at the next app start.
  - `BrowseController.cardVisited`: the card tap in `browse_screen.dart`
    AWAITS the detail route and tightens + re-enriches on return.
  New code that writes a series' chapter times must go through one of
  these three to reach a card the same day.
- **bully's one exact time is the series header's "อัปเดต" cell**
  (`dl.d-stats time[datetime]`, `bullySeriesUpdatedMs`), not a chapter row;
  `parseBullyDetail` gives it to the newest chapter. It is Bangkok wall
  time with no offset. Live 2026-12-06: One Piece's newest chapter read
  `2026-11-30T09:12:13` (6.5 days) where the row label said "5 days" — the
  site's labels are cache-time approximations.
- **Background work yields while a reader is on screen.** `ForegroundGuard`
  (`core/foreground_guard.dart`, one instance per container): the three
  readers `enter()` in `initState` and `exit()` in `dispose` — a depth
  counter, because a reader→reader handover builds the successor before
  the predecessor's dispose (the `readerHandsOverSystemBars` window).
  Jobs `await guard.waitForBackground()` BETWEEN units of work: the feed
  backfill and the filter judge before each card, `probeOtherSources`
  before each site, `UpdatesRepo.checkAll` before each link, and the two
  startup timers in `main.dart` (janitor integrity at 30 s, update check
  at 45 s) BEFORE they start. Parked jobs resume together 3 s after the
  last reader closes; nothing is cancelled. The guard is null in unit
  tests (fast path: an already-completed future). Debug builds log
  `FGGUARD park` / `FGGUARD release`.
  - A reader nobody waits on leaves NO timer (the release completer is
    created lazily) — reader widget tests run under FakeAsync.
  - `BrowseController` holds its own paint under a reader: page-1
    partials are dropped and `_replace` awaits the guard before emitting;
    the `seq` check runs again after the wait, so a superseded held page
    is still discarded.
  - In-flight units finish (≤ 6 backfill cards); only the NEXT unit waits.
- **Measured, not guessed.** One real page parse (desktop JIT,
  `tool/parse_bench_test.dart`): 8 ms for a ~4,000-node listing, 35 ms +
  10 ms selector pass for a 484 KB series page with 19,000 nodes — on a
  phone roughly 2–4× that, once per page, all on the UI isolate (56
  `html_parser.parse` call sites in 16 files, none offloaded). The page-1
  feed merges measured ≤ 16 ms for 275 cards (`tool/merge_bench_test.dart`)
  and were left alone.
- **The update checker reads one source's numbers + dates**
  (`ChaptersDao.sourceStamps`); it used to build every Chapter object of
  the series, all sources, per link.
- **Not done (open):** HTML parsing off the UI isolate (the structural
  fix, needs its own batch — Madara's parses are instance methods and the
  widget-test gate runs them inline, so each engine needs an isolate-path
  test); the backfill memo is session-only; reader pages and feed covers
  share one per-host image queue (FIFO); queued downloads keep running
  while reading.

## 2026-12-11 — Detail page ⋯ → รีเฟรช (force re-fetch)

User report: the feed shows a chapter 2–3 minutes after it lands, but
the series detail page still lists the old chapters and there was no
way to reload it. Cause: `SeriesRepo.load` re-fetches a link only when
it has no chapters or is older than `chapterRefreshAfter` (12 h), so a
fresh-but-stale link kept its cached chapter list all day.

- **`SeriesRepo.refresh(id)`** fetches EVERY linked source
  unconditionally, applies the detail, then rebuilds the VM from the
  DB. `load()` keeps its 12 h gate — the menu action is the explicit
  override, so opening a series still costs one fetch per stale link,
  not one per visit. The parallel fetch block is shared as
  `_fetchLinks`; one failing source keeps what is in the DB (doc 09).
- **`DetailController.refresh()`** keeps the painted VM on screen (no
  skeleton flash), swaps in the fresh one when it lands, and returns
  false on failure — a failed refresh never blanks the page. The ⋯ menu
  shows `detail.refreshed` / `detail.refresh_failed`.
- **⋯ menu styling** (same user request): the stock M3 popup sat one
  subtle tone off the OLED page and read as the same black panel. It is
  now `alphaBlend(primary 10%, surfaceContainerHighest)`, outlined with
  `colorScheme.outline`, 250–320 px wide, with a `PopupMenuDivider`
  between every action.
- Tests: `series_repo_test` ("SeriesRepo.refresh" group — a FRESH link
  is re-fetched and a just-landed chapter appears; a failing source
  keeps the stored chapters) and `detail_refresh_menu_test` (opens the
  ⋯ menu, taps รีเฟรช, the new chapter row and the snackbar appear).

## 2026-12-24 — Downloads: 2 chapters at once + the queue row layout

User reports: "it's download one by one chapter" and the queue row's
chapter label sat at the end of the title line, ellipsized away.

- `DownloadsRepo.tick` now picks up to `maxConcurrentChapters = 2`
  queued rows per pass (priority/created order preserved), marks the
  whole batch `running` before any fetch starts, emits one snapshot and
  runs `_runChapter` for the batch with `Future.wait`. Each chapter's own
  pages still fetch serially, and the shared 2-slot `ReaderRepo.queue`
  plus the per-host image gate still cap wire traffic; reading pages
  keep their higher priority. `_runChapter` no longer marks itself
  running (tick does it for the batch).
- `QueueSection` rows: title = series title only; the second line is
  `[status / page progress] … [ตอนที่ N]` with the progress bar under
  it. Queued rows with no page list yet say `offline.queued` ("รอคิว")
  and running rows before the page list lands say `common.loading`,
  instead of "0/0 หน้า".
- Test: `downloads_repo_test` "tick runs 2 chapters at once …" — two
  chapters in flight before either finishes; the third stays queued
  until the next pass.

## 2026-12-24 (2) — Parallel download setting (1–10), row delete, resume-all

User requests: "max 10 parallel … setting i can choose my self", delete
button on the queue rows, "download line stop if it on pause", pause-all
→ resume-all when everything is paused.

- **`downloads_parallel`** (db default `'3'`, range 1–10; slider in
  Settings → Downloads & storage). `DownloadsRepo.tick` reads it fresh
  each pass (`defaultParallel` / `maxParallelLimit`).
- **`ReaderRepo.fetchPageForDownload`** — the downloads worker no longer
  goes through the reader's 2-slot `TaskQueue`; it calls the pipeline
  directly, so the setting really controls chapter concurrency. The
  per-host image gate (4 concurrent / 200 ms) is the wire cap, and the
  worker awaits `ForegroundGuard.waitForBackground()` before EVERY page
  fetch (provider passes the guard), so a reader on screen parks the
  queue — reading keeps the gate (and the 2-slot reader queue).
- **Delete while downloading**: running/queued/paused rows get a delete
  (✕) button next to pause/resume; `_runChapter` checks
  `DownloadsDao.hasRow` between pages and returns if the row is gone.
- **Paused rows look stopped**: the progress bar animates (indeterminate)
  only while `state == 'running'`; queued/paused use a determinate value;
  a paused row with no page list yet reads `offline.paused`.
- **Resume-all**: `DownloadsRepo.resumeAll()` requeues every paused row +
  wakes; the Offline app-bar button shows pause-all while any row is
  active and switches to resume-all (play icon) when only paused rows
  remain.
- Tests: `downloads_repo_test` parallel-3 batch (3 in flight before any
  finishes, 4th next pass), pauseAll → resumeAll → both complete.

## 2026-12-27 — Offline tab rework: a downloaded series opens its title

User report: the Offline page "doesn't have jump to that title with
downloaded" and its overall UX/UI was not good enough.

- **`OfflineSeriesTile`** (`offline_series_tile.dart`): a card row —
  rounded cover (inside the detail flight `Hero` via `CoverHero`), title,
  original title, "N ตอน · X MB" with a done icon, and a ⋯ menu. Tapping
  the row pushes `DetailScreen(seriesId:)` (the old `ExpansionTile` only
  expanded into two delete buttons — a dead end). The ⋯ menu carries
  open title / pick chapters to delete / delete all (same dialogs).
- **Queue rows open their title too** (`QueueSection.onTap`); the
  trailing pause / resume / delete buttons keep their own taps.
- **Waiting rows collapse**: only the first 3 `queued` rows render, the
  rest sit behind "แสดงอีก N ตอนที่รอคิว" / "ย่อรายการที่รอคิว"
  (running / paused / error always show) — a 100-chapter batch used to
  bury the ready list.
- **Header**: a storage card (used / quota bar + "N เรื่อง · M ตอน"
  ready), section headers with muted counts, a tinted Wi-Fi-paused
  banner.
- **Shared popup look**: `widgets/popup_menu_style.dart`
  (`styledPopupMenu` + `styledPopupMenuConstraints`) — the detail ⋯ menu
  and the Offline series menu use one definition.
- Tests: `offline_open_title_test` (tap a downloaded series →
  `DetailScreen`); `offline_lazy_test` now opens the picker through the
  ⋯ menu. The fixture needed a `series_sources` row: the detail page
  reads `links.first` (a series with no link cannot open).

## 2026-12-27 (2) — Popup-menu look reworked (neutral, no outline)

User report: the detail ⋯ menu "look so off style from the other style
it's black green white line and it's big kinda weird" — the 2026-12-11
styling (accent tint, `outline` border, 250–320 px, stock bright
dividers).

- `widgets/popup_menu_style.dart` now returns the app's own elevated
  container (`colorScheme.surfaceContainerHighest` — the same neutral
  tone as chips and the site-switch button), radius 14 with NO side, and
  a 196–260 px width. The stock M3 popup (`surfaceContainer`) stays
  unsuitable on the OLED black themes — rendered on OLED Green it is a
  near-invisible panel (#090909 on #000000), which is why the override
  remains.
- `styledMenuDivider(context)`: a 7 px, inset (16 px), 10 % onSurface
  hairline replaces the stock `PopupMenuDivider` (full-width, and bright
  `outlineVariant` on the OLED themes). Used by the detail ⋯ menu and
  the Offline series ⋯ menu.
- Verified WITHOUT an emulator by rendering goldens from a temporary
  widget test (real `buildTheme` + the bundled Sarabun via `FontLoader`)
  on OLED Green / Stardust / Light and reading the PNGs — the temp test
  and its goldens were deleted, never committed.
