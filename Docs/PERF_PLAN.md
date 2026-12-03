# Performance batch — plan (2026-12-04)

A working plan (not a historical `Docs/Plan/` phase doc). Six items the
user approved after the post-v1.9.1 paging batch. **ALL SIX ARE
IMPLEMENTED** (commits below); this file keeps the design + numbers.
Each item ended in its own `Perf: …` checklist commit.

| # | Item | Commit | Result |
|---|---|---|---|
| 1 | Download worker sleeps while idle | `76d8268` | 1 Hz loop → active 1 s / idle 30 s probe; wake on enqueue |
| 2 | Library load reads only library series | `5d035ae` | 62k-row table: 110 ms → 5 ms per load, flat as it grows |
| 3 | Novel reader body out of the scroll rebuild | `58c6ac0` | body widget cached; split once; one style per body |
| 4 | Page merge off the UI isolate | `d5ade76` | `Isolate.run` merge (inline in tests), equality-tested |
| 5 | Bundle the Thai fonts | `d5ade76` | 24 TTFs (6 families × 4 weights), 1.71 MB raw / 1.52 MB in-APK |
| 6 | Card text measurement cache | `87abd7a` | per-group intro-line memo + label-width memo |

Final gates: analyze clean, **570 tests green**.

Claims are tagged **verified** (read in the code this session) or
**to verify** (investigation pending). Line numbers refer to the state at
commit `076c460`.

## Ground rules

- One item = one commit `Perf: <item>` with a `- [x]` checklist body;
  push after each.
- Gates per item: `flutter analyze` clean, `flutter test` green (564
  baseline), numbers recorded in the commit body, no new dependency,
  files stay under ~400 lines, all UI text through `t()`.
- Every item starts from a repeatable measurement (a temporary test or a
  probe; deleted before the commit) — "it feels faster" is not a DoD.
- Behavior changes are allowed only where the item says so; otherwise
  output stays byte-identical.
- Keep the phone as the final judge (as always for feel/perf DoDs).

## Measurements we have so far

- Page merge, 200 incoming into 3,000 loaded groups: **7.43 s → 1.19 s**
  in the test VM before/after the incremental annotation pass
  (`076c460`).
- Browse view pass (`filterGroups` + `sortGroups`) per emission:
  ≈ **1 ms at 3,000** groups, ≈ **2 ms at 10,000** (test VM, measured) —
  NOT a hotspot; no work planned there.
- Still to measure per item: idle tick cost (1), Library load with a
  large chapter table (2), long-chapter open/scroll build cost (3),
  UI-thread merge time at depth (4), font loading on cold start (5),
  card rebuild cost during backfill emissions (6).

---

## Item 1 — The download worker should sleep when idle  [READY]

### Problem (verified)

`DownloadsRepo.start()` (`downloads_repo.dart:160`) arms
`Timer.periodic(1 s)` for the whole app lifetime. Every `tick()`
(`:234`) does, even with nothing queued:

1. `settingsDao.getAll()` (a DB query through the sqflite isolate),
2. `isUnmetered()` (a connectivity_plus platform-channel call) when
   `downloads_wifi_only`,
3. `downloadsDao.byState('queued')` (a second DB query).

That is ~2 DB round-trips + 1 platform call per second, forever,
competing with the UI isolate for frames and battery. The repo already
has `stop()` and tests drive `tick()` directly (never `start()`).
Queueing goes straight to `downloadsDao.enqueue(...)` from
`ui/detail/detail_controller.dart:187` — the only call site — so the
worker is never told that work arrived.

### Change

- `downloads_repo.dart`
  - Replace the always-on periodic timer with a self-scheduling loop:
    `_awake` (queued/running rows exist) → next tick in 1 s;
    idle → a single slow probe (30 s) instead of a 1 Hz loop.
  - `start()` arms the loop; `stop()` cancels it (both paths).
  - `wake()` (public): `_awake = true` + schedule a tick immediately —
    called when a chapter is enqueued or resumed.
  - `tick()`: after the pass, recompute `_awake` with the existing
    active-row helper (`downloads_repo.dart:56`) and schedule the next
    tick accordingly; when idle and nothing ran, do not refresh the
    snapshot (already true).
  - `resume()` also calls `wake()`.
- `detail_controller.dart`: enqueue through a new
  `downloadsRepo.enqueueChapter(...)` (DAO insert + `wake()`), keeping
  the DAO method for tests.

### Tests

- Existing downloads tests (they call `tick()` directly) must stay
  green.
- New: with `fakeAsync`, an ENQUEUED chapter is picked up within 1 s of
  `start()`; with an EMPTY queue, no tick happens for ≥ 10 s (i.e. no
  DAO reads), proving the idle sleep.
- New: `wake()` after an idle period triggers a tick within 1 s.

### DoD

- analyze + all tests green.
- Measured: idle 10 s window = ≤ 1 DB read (was ≈ 20).
- No change to queue semantics, retries, backoff, Wi-Fi pause, or the
  snapshots stream.

### Risk

Low. The only new failure mode is a missed wake (a chapter enqueued
outside the known path) — the 30 s probe bounds the wait; `restore`
paths (`library_repo` deletes) only remove rows.

---

## Item 2 — Library load reads only library series, in one chapter pass  [DESIGNED]

### Problem (verified — full body read)

`LibraryRepo.load()` (`library_repo.dart:48`) runs, on every Library open
/ pull-to-refresh, FOUR queries that are not bounded by the library:

1. the whole `chapters` table with a correlated
   `EXISTS(SELECT 1 FROM read_progress …)` per row — numbers /
   completed / maxUpdated (`:61`),
2. the whole `chapters` table again (`uploaded_at IS NOT NULL`) — the
   "new chapters" badges (`:100`),
3. the whole `series_sources` table (`:131`) — sites, alt titles, cover
   fallbacks,
4. the whole `series_tags` JOIN `tags` (`:146`) — tag names per card.

`chapters` grows with every materialized card (background date/intro
backfill and now the filter judge pass), so a 100-series Library pays
for the chapters of every series ever browsed — twice — plus all links
and all tags, decoded on the UI isolate.

### Change

- Constrain queries 1–4 with
  `JOIN library l ON l.series_id = c.series_id` (equivalent
  `IN (SELECT series_id FROM library)` for the link/tag queries).
- Merge scans 1 and 2 into ONE chapter pass: collect
  `(seriesId, number, uploadedAt?)` per row, then compute the
  new-chapter set AFTER the loop (the completed-threshold rule needs the
  complete `completed` sets, which exist only after the pass). Output
  must stay identical, including the dedupe-by-number rule.
- No API change (`load()` signature, `LibraryCard` fields, ordering).

### Tests

- Existing: `library_repo_test.dart` (uses `load()` at `:113`, `:476`),
  `library_refresh_test.dart`, `library_scope_test.dart`,
  `library_widget_test.dart` — all must stay green unchanged.
- New: a NON-library series with chapters, source links and tags must
  not change any count / badge / order (proves the restriction is
  correct, not just fast).
- Bench (temporary test): seed 300 library series and 3,000
  non-library series (× 20 chapters each); time `load()` before/after.

### DoD

- Identical output on the existing fixtures; the isolation test passes.
- Bench: load time no longer scales with total materialized series;
  numbers in the commit body.

---

## Item 3 — Novel reader: stop re-splitting/re-laying-out the chapter on every scroll tick  [DESIGNED]

### Problem (verified)

- `NovelReaderScreen.build()` recomputes `text!.split('\n\n')` on EVERY
  build (`novel_reader_screen.dart:377`) — and `_onScroll` calls
  `setState` whenever the integer percent changes (`:200`–`:204`), i.e.
  roughly every 1 % of chapter scroll.
- The body is `SingleChildScrollView` + one `Column` over EVERY
  paragraph (`:439`–`:491`), each `Text` calling `GoogleFonts.getFont(...)`
  inline (`:466`). The end-of-chapter "next chapter" button is the
  Column's last child (`:474`) so it rides along.
- Consequence per percent tick: re-split the whole chapter, N font
  lookups, and **every paragraph's `RenderParagraph` marked for layout
  again** — Flutter compares `InlineSpan` by IDENTITY, and the build
  creates new `TextSpan`s, so identical text still re-lays out. On a
  60–80 paragraph chapter that is tens of ms per tick; on a very long
  chapter it is visible scroll jank, and dragging the font-size slider
  re-flows everything per tick.

### Rejected approach: `ListView.builder` (lazy paragraphs)

Progress for novels is a **scroll percent** (`page_index` = percent,
doc 11 B): save = `offset / maxScrollExtent`, restore =
`jumpTo(max * percent / 100)` (`:148`–`:157`, `:209`). With a lazy list,
`maxScrollExtent` is an ESTIMATE extrapolated from the few built
paragraphs — wrong by a lot when paragraph heights vary (a 1-line vs
6-line paragraph), so "continue where you left off" could land several
paragraphs away, and the saved percent itself would drift as the
estimate changes. An anchor-based progress (first visible paragraph +
fraction) would fix that, but it changes how every existing saved
reading position is interpreted — not worth it for a cost that is a
one-time layout, not per-frame.

### Change (the actual waste)

Keep the scroll view + `Column` (exact progress, exact rendering), and
remove the per-build work:

1. **Split once.** Compute `List<String> _paragraphs` when the text
   arrives (in `_open`), stored in state — not in `build()`.
2. **Cache the chapter body as a widget.** Build the paragraph
   `Column` once and keep it in a field; reuse the SAME instance in
   `build`. Flutter's `Element.updateChild` short-circuits on an
   identical widget instance, so a scroll `setState` rebuilds only the
   chrome/overlays — paragraphs are not rebuilt and not re-laid out.
   Invalidate the cache only when the paragraphs or the style inputs
   change (font family, size, line height, text color).
3. **Move the end-of-chapter button OUT of the cached Column** (a
   sibling below it), so `_endVisible` toggling does not invalidate the
   body (a single relayout at the very end was acceptable, but keeping
   it out is free).
4. **One `TextStyle`** per body build (`GoogleFonts.getFont(...)` once),
   shared by all paragraphs.
5. Keep everything else identical: padding (incl. the 1.5-line top
   gap), pull-to-next/prev, `_endVisible`/`_ensureNext`, progress
   save/restore, tap-to-toggle chrome, theme colors/opacity.

### Follow-up (only if measured): open cost on very long chapters

All paragraphs still lay out once when the chapter opens. Typical
chapters are 5–30 KB (60–300 paragraphs) — one layout is fine. If a
pathological chapter (≈200 KB) is measured slow on the emulator, a lazy
list can be revisited WITH anchor-based progress (paragraph index +
fraction), migrating old percent values on read. Not planned now.

### Tests

- Widget test with a synthetic 120-paragraph chapter: capture the body
  widget (keyed), scroll (drag) → the SAME widget instance is still
  mounted (proves no rebuild/relayout); then change the font size →
  a new body instance (proves invalidation).
- A counter on the split (debug-only field or a spy) proves `split` runs
  once per chapter load, not per build.
- Progress: existing behavior unchanged — save at ~50 %, reopen, lands
  at the same offset (percent math untouched).
- Existing novel-reader tests stay green.

### DoD

- Analyze + tests green.
- Emulator: scrolling a long chapter no longer rebuilds the body (the
  widget-identity test is the invariant); font-size slider drag re-flows
  once per change, not per tick.
- Measured (temporary instrumentation): paragraph layout count per
  scroll tick goes from N to 0.

### Risk

Low: no progress semantics, no rendering change — only rebuild scope.
The one subtlety is the cache key (style inputs) — a missed input would
render with a stale style after changing it; the style-change test
pins it.

---

## Item 4 — Move the page merge off the UI isolate  [DESIGNED]

### Problem (measured)

After `076c460` the merge is linear per page but still
**UI-isolate**: ~1.2 s for one page into 3,000 groups in the test VM
(≈ 0.2–0.3 s on a phone by the usual JIT/AOT ratio), called from
`BrowseController._loadPage` (`browse_controller.dart:428`). At depth
this is a visible hitch per page during a filtered fill or a deep
scroll. (`filterGroups`/`sortGroups` measured ~1–2 ms at 10,000 — not
part of this item.)

### Change

- New `browse_merge_isolate.dart`:
  `Future<List<SearchGroup>> mergeGroupListsOffThread(existing, incoming)`
  → `Isolate.run(() => mergeGroupLists(existing, incoming))`
  (plain data — `SearchGroup`/`BrowseCandidate`/strings/ints — copies
  cheaply).
- Test gate (**verified**): `flutter test` sets `FLUTTER_TEST=true` in
  the tester process (`flutter_tester_device.dart:127–138`), so the
  wrapper runs the INLINE merge when
  `Platform.environment['FLUTTER_TEST'] == 'true'` — FakeAsync widget
  tests can never hang on an isolate round-trip.
- `BrowseController._loadPage` awaits the wrapper instead of the
  synchronous call; the supersede check (`seq != _fetchSeq`) stays
  immediately after the await.
- One plain `test()` calls the wrapper directly (real async, no test
  gate) and asserts equality with the inline merge — proves the isolate
  path itself works.
- Rejected alternative: heuristic n-gram pre-filters inside
  `matchTitles` — risks a missed merge (a duplicate card), which this
  app treats as a correctness bug.

### Tests / DoD

- All existing tests green (inline path in tests) + the
  wrapper-equality test.
- Bench: UI-thread blocking per page at 3,000 groups drops to the
  copy/serialization cost (single-digit ms expected); the merge's wall
  time is unchanged, just off-thread.
- Emulator: a deep filtered fill stays responsive while pages merge.

---

## Item 5 — Bundle fonts (APK size decision)  [DESIGNED — needs the user's scope call]

### Problem (verified)

`pubspec.yaml` declares no `fonts:` (only the commented template) and
no font assets ship. Text styling goes through
`GoogleFonts.getTextTheme` (`app_themes.dart:145`),
`GoogleFonts.getFont` (`app_fonts.dart:41`, the font-picker previews)
and the novel body (`novel_reader_screen.dart:466`). google_fonts
fetches each family at first use, keeps a disk cache, and loads the
cached files into the engine on later launches — text renders with a
fallback until that completes (a visible re-flow at startup).

### Mechanism (verified in google_fonts 8.2.1)

`google_fonts_base.dart:134`–`160`: before any network/file-cache
attempt it reads `AssetManifest`, and
`findFamilyWithVariantAssetPath` (`:294`–`:322`) returns the first
bundled asset whose filename ENDS WITH
`"<Family>-<Variant>"` (variant parts: `Regular`, `Medium`, `SemiBold`,
`Bold`, `Italic`… — e.g. `Sarabun-SemiBold.ttf`). The asset's folder is
irrelevant (endsWith match), and bundled bytes skip the downloaded-file
hash check. So:

- vendor TTFs named exactly `<Family>-<Variant>.ttf`,
- declare them under `assets:` in `pubspec.yaml` (a `fonts:` family
  block is NOT required — google_fonts loads the bytes itself),
- keep `GoogleFonts.config.allowRuntimeFetching` as-is on device (the
  bundled hit comes first); widget tests already run with it `false`,
  and the current
  `google_fonts was unable to load font Sarabun-Regular … not found in
  the application assets` line is the acceptance signal: it must
  disappear for every bundled family/variant.

Weights actually used: 400/500 (Material 3 text theme),
600 (browse card titles), plus whatever a `base` style carries (app bar
titles w500, buttons w500) — bundle 400/500/600/700 to have no fetch at
all. Italic is never requested by the app.

### Scope choice (user)

Exact TTF sizes will be measured with `curl -I` before committing
(Thai+Latin TTFs are ~150–400 KB each). Rough APK impact for
4 weights/family:

- **A. default only (Sarabun)** ≈ +0.6–1.0 MB — fixes cold start for
  the default theme; other picks still fetch once.
- **B. all Thai-capable families (6)** ≈ +3.5–6 MB — no fetch for any
  Thai font pick. **Recommendation.**
- **C. all 12 picker families** ≈ +7–12 MB — includes Latin-only ones.

Latin-only fallback: unbundled families keep the current behavior.

### Tests / DoD

- A test asserts the bundled files exist in the asset manifest (name +
  variant), so a rename can't silently regress it to a fetch.
- Widget tests: the "not found in the application assets" warning is
  gone for bundled families (checked in the run log).
- Emulator: first frame after install renders in Sarabun (no swap).
- Record the exact APK delta in the commit body.

### Risk

APK growth only; no behavior change. Binary assets go into git
(branding assets already do) — deliberate choice.

---

## Item 6 — Browse cards: stop re-measuring text on every emission  [DESIGNED]

### Problem (verified — full build read)

`ResultCard` is a `StatelessWidget`; `SliverChildBuilderDelegate
.shouldRebuild` is always `true`, so EVERY list emission rebuilds all
mounted rows. During the first minute of a feed the background backfill
re-emits at most every 400 ms (`_cardEmitWindow`), and each build runs:

- `_introLines(...)` (`result_card.dart:241`–`:285`): a `TextPainter`
  layout of the title at the real width, plus one `_textWidth(...)`
  `TextPainter` per chip label (type + up to N site badges),
- the badge map (per member: `_sourceName` + `_sourceIndex` linear
  scans over the source list + `sourceDotColorFor`),
- `relativeParts(now)` time formatting, `_cover` member fallback list
  allocation, `_SimilarStrip`.

≈ 4–6 text layouts per card per emission × ~8–10 mounted cards, 2.5×/s.
`result_card_test.dart` pins `maxLines inInclusiveRange(2, 4)` and
`TextOverflow.ellipsis`, so the cached value must be identical.

### Change

1. A bounded static cache for `_textWidth` (key: label + fontSize +
   fontWeight; clear wholesale at a cap — same pattern as the
   `_titleCandidates` cache). The label universe is tiny (~27 site
   short names + 6 type labels).
2. Convert `ResultCard` to a `StatefulWidget` that caches `introLines`
   keyed by (group identity, available width); recompute only when the
   group INSTANCE or the width changes — coalesced emissions reuse the
   same group objects, so this skips the measurement on every
   non-changing emission. (`initState` + `didUpdateWidget`.)
3. Keep the widget tree, layout and visuals identical — this item must
   not change a single pixel.

### Tests / DoD

- `result_card_test.dart` (maxLines 2–4 + ellipsis) and all browse
  widget tests stay green.
- New: a counter test — pump the same card across several rebuilds with
  the same group instance and width; `_introLines` must run ONCE
  (expose a `@visibleForTesting` counter or a static test hook).
- Emulator: first minute of the feed scrolls without micro-stutter;
  `dumpsys gfxinfo` frame stats before/after as a rough signal.

### Risk

Low; the cache key is the only subtlety (group identity + width + the
theme-dependent styles derive from context — theme changes rebuild the
whole tree anyway).

---

## Execution order & commits

1. **Item 1** — download worker sleep (`Perf: download worker sleeps`).
2. **Item 2** — library queries (`Perf: library load restricted`).
3. **Item 3** — novel reader list (`Perf: novel reader lazy list`).
4. **Item 6** — card measurement cache (`Perf: browse card measurement cache`).
5. **Item 4** — off-thread merge (`Perf: page merge off the UI thread`).
6. **Item 5** — fonts, only after the user picks the scope
   (`Perf: bundle fonts`).

After all landed: one docs sync commit (CHANGELOG, PLAN_NOTES
invariants, HANDOFF, README test count), a full emulator pass, and the
phone feel check handed to the user.

## Revision log

- **v0 (2026-12-04)** — draft from the reads done so far: item 1 READY;
  items 2, 3, 4, 6 have explicit **to verify** points; item 5 is OPEN
  (APK-size decision). No code written.
- **v1 (2026-12-04)** — investigation round complete; no code written:
  - Item 1 — READY, unchanged (verified `start()`/`tick()`, the single
    enqueue call site, the active-row helper, and that tests drive
    `tick()` directly).
  - Item 2 — DESIGNED: found a FOURTH unbounded query (`series_tags`
    JOIN) besides the two chapter scans and `series_sources`; tests
    located (`library_repo_test` :113/:476, refresh/scope/widget).
  - Item 3 — REDESIGNED away from `ListView.builder`: a lazy list makes
    the saved scroll-percent restore unreliable (maxScrollExtent is an
    estimate for variable-height paragraphs), so the fix keeps the exact
    scroll math and instead caches the body widget instance (scroll
    `setState` then cannot rebuild/relayout paragraphs), splits the text
    once, and shares one `TextStyle`. Lazy list documented as a
    follow-up gated on measuring a pathological chapter.
  - Item 4 — DESIGNED: gate confirmed — `flutter test` sets
    `FLUTTER_TEST=true` (`flutter_tester_device.dart:127–138`).
  - Item 5 — mechanism CONFIRMED in google_fonts 8.2.1 (bundled-asset
    manifest match by `<Family>-<Variant>` filename suffix; hashes only
    checked for downloaded files). Scope options revised: +0.6–1 MB
    (Sarabun) / +3.5–6 MB (6 Thai families) / +7–12 MB (all 12);
    recommendation B. Needs the user's pick.
  - Item 6 — DESIGNED: full per-build work list confirmed; the existing
    card test pins the intro line count, so the cache must reproduce it
    exactly.
- **v2 (2026-12-04)** — implemented, one commit per item (table at the
  top). Deviations from the plan as written:
  - Item 6 uses an `Expando` keyed by the group instance instead of
    converting `ResultCard` to a StatefulWidget — same lifetime guarantee
    with a much smaller diff; the memo key still includes every measured
    input because enrichment MUTATES groups in place.
  - Item 5's size estimate was too high: the six Thai families × four
    weights measured 1.71 MB raw (1.52 MB compressed inside the APK).
    Files are verified against google_fonts' own sha256+length metadata
    and named `<Family>-<Regular|Medium|SemiBold|Bold>.ttf`; the
    widget-suite "not found in the application assets" warnings are gone.
  - Item 4's test gate uses `Platform.environment['FLUTTER_TEST']` and an
    `mergeGroupListsInIsolate` entry point that a plain test calls
    directly so the real isolate path is exercised.
