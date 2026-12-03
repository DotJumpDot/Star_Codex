# Batch state — 2026-12-03 (Webtoon + Bookstore tabs, filters, backup, transition)

A running continuation note for this batch. The binding decisions and
the design live in [`../PLAN_NOTES.md`](../PLAN_NOTES.md) → section
"2026-12-03"; the per-site specs are the files next to this one.
**Update this file at every commit** so a fresh session can pick up.

## Units (each its own checklist commit + push)

| # | Unit | State |
|---|---|---|
| 0 | Research archive (`Docs/Reseach/`) + batch plan (PLAN_NOTES) | committed |
| 1 | Nekopost feed (type `n` + AI lists) + Browse filter sheet (lazy tag cloud + search, multi-select Type, hide 18+/AI, "… 18+ / AI" type chips) | committed — 403 tests, analyze clean |
| 2 | Cover-to-detail `Hero` transition (Library → detail first, then Browse) | committed — 404 tests, analyze clean |
| 3 | Backup file export/import (text JSON; `star_codex/backup` method channel) | not started |
| 4 | Webtoon tab (webtoons.com source + drawer tab + scoped search) | not started — spec ready: [webtoons.md](webtoons.md) |
| 5 | Bookstore tab (7 sites, free chapters only, sort by update, yaoi filter) | not started — specs ready for kairew, readtoon, pengi, duckki, readrealm, chaply |
| 6 | Docs sync (SOURCES, PLAN_NOTES, HANDOFF, CHANGELOG, README, AGENTS) | at the end |

## Unit 1 — what landed (files)

- `app/lib/data/sources/source_api.dart`: `SourceSeries.isAdult`,
  `SourceSeries.isAi` (listing-level flags, default false).
- `app/lib/data/repo/browse_merge.dart`: `BrowseCandidate.isAdult/isAi`,
  `SearchGroup.isAdult/isAi` (listing flag OR stored tag), `adultMarkers`
  + `isAdultTag`, `isAiTag`, `BrowseFilters.types` (set — replaced the
  single `type`), `BrowseFilters.hideAdult/hideAi`, `filterGroups`.
- `app/lib/data/repo/browse_repo.dart`: candidates + sticky-stamp copy
  carry both flags.
- `app/lib/data/sources/nekopost/nekopost_source.dart`: see
  [nekopost.md](nekopost.md).
- `app/lib/ui/browse/tag_cloud.dart` (NEW): `TagCloud` (lazy rows) +
  `TagChip`; `app/lib/ui/browse/filter_sheet.dart`: two-pane layout when
  ≥ 9 tags are stored (scrolling header + fixed search/cloud pane),
  plain chip wrap below that.
- `app/lib/ui/browse/result_card.dart`: type chip label suffix.
- i18n `th.json` / `en.json`: `browse.filter.hide_adult`,
  `browse.filter.hide_ai`, `browse.filter.tags_search`,
  `browse.filter.tags_none`.
- Tests: `test/filter_sheet_test.dart` (NEW), additions in
  `browse_repo_test.dart`, `nekopost_source_test.dart`.

### Gotchas learned in unit 1 (keep in mind for similar UI work)

- A `TextField` inside a scroll view: focusing it makes Flutter scroll
  until the caret rect (padded by `scrollPadding`, 20 dp) is fully
  visible — a search field above its results pushes the results away.
  Keep such a field OUTSIDE the scroll view (the split layout does).
- Default finders treat slivers outside the viewport as OFFSTAGE
  (`find.byType(X)` misses them) — use `skipOffstage: false` or scroll
  first in widget tests.
- In widget tests, scroll animations need real time:
  `pump(const Duration(milliseconds: 600))`, not just `pump()`.
- A shrinking scroll view clamps its offset through a ballistic
  animation; it does not jump.

## Decisions still open (ask the user once units 4–5 are reached)

- **readaivel**: catalog/search/chapters are open, but page images need
  a Cloudflare-Turnstile guest session → reading is not implementable
  the honest way. Recommendation: leave it out of Bookstore (or add it
  later only if the WebView tier can obtain the session without a
  captcha).
- **readtoon**: comic pages are AES-encrypted (timestamp-keyed, via
  tRPC). Implementable (the nekopost CryptoJS port is the precedent) but
  the hardest adapter of the batch; plus a Cloudflare challenge on every
  page fetch (WAF ladder).
- **pengi / duckki**: page-image hosts sit behind a Cloudflare WAF —
  image bytes must ride the WAF ladder too (verify the image pipeline's
  fetch path uses `SafeHttp`).
- **WEBTOON feed**: there is no global update-sorted page; candidates
  are per-genre `/th/genres/<code>?sortOrder=UPDATE` (no timestamps;
  `badge_up2` = updated today) interleaved, or the weekday schedule
  `/th/originals/<day>`.

## Working rules for this batch (unchanged)

- English only. Code edits through the Edit/Write tools. No new pub
  dependencies without approval. Never `git add` build artifacts.
- Free chapters only; no paywall/login/Cloudflare circumvention.
- Never open or screenshot the Mix / 18+ / Bookstore tabs on the
  emulator and never read 18+ screenshots — text dumps only.
- Full gates per unit: `flutter analyze` + `flutter test` (redirect
  output to a file, never pipe it), checklist commit, push.
