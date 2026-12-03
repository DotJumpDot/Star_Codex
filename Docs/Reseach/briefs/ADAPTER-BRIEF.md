# Adapter implementation brief — Webtoon + Bookstore sources (2026-12-03)

You implement ONE site adapter (or one adapter family) for the Star Codex
Flutter app as **new files only**. The live-site spec you work from is in
`Docs/Reseach/<site>.md` (read it fully first); raw captures:
`Docs/Reseach/captures/<site>.tar.gz` (`tar -xzf … -C <dest>` into a
folder OUTSIDE the repo, e.g. `%TEMP%\sc-probe\<site>\`).

## Your files — create only these, never edit anything else

- `app/lib/data/sources/<family>/<family>_source.dart`
  (+ `configs.dart` for a family; + `<family>_parse.dart` etc. if you need
  to split — same folder, ≤ ~400 lines per file)
- `app/test/<family>_source_test.dart`
- `app/test/fixtures/<family>/…` (trimmed real captures, small)

The registry, the `sources` table seed, tabs and scopes are wired by the
orchestrator AFTER your work lands — do not touch them.

## Contract

```dart
class XSource implements Source {
  XSource(this.http);              // exactly one positional parameter
  final SafeHttp http;
  // id / name / baseUrl MUST equal the values in your task prompt
}
```

Read `app/lib/data/sources/source_api.dart` first — it is the interface.
Semantics that matter for this batch:

- `latest(page, popular)` / `search(query, page)` / `browseGenre(term,
  page)` → `List<SourceSeries>`, newest first, `page` starts at 1.
- `detail(sourceUrl)` → the FULL chapter list **ascending by number**,
  **FREE chapters only**: drop every locked/coin row and never request
  locked content (decision D, PLAN_NOTES 2026-10-23 — no paywall work).
- `pages(chapterUrl)` → ordered ABSOLUTE image URLs of a free comic
  chapter. Real text novels: `supportsNovels` true, `pages` returns
  `ChapterPages(imageUrls: [])`, `novelText` returns the chapter text.
- `SourceSeries.type` ∈ `'manga' | 'manhwa' | 'manhua' | 'novel' | null`.
  Vertical-scroll webtoons are `'manhwa'`. An image-rendered "novel" is
  NOT `'novel'` (it must open the comic reader).
- `SourceSeries.isAdult` — true ONLY when the site marks the title adult.
  `SourceSeries.isAi` — only for a real AI section.
- `SourceSeries.genres` — genre NAMES shown on the card. When the card
  carries the site's yaoi marker, include that name (e.g. `'Yaoi'`) so the
  tab's yaoi filter (regex `yaoi|shounen ai|boys love|มังงะวาย|วาย`) drops it.
- `lastUpdatedMs` / `uploadedAt` — epoch ms only when the site gives a
  real timestamp (or where your task prompt defines a day stamp). Never
  invent finer times.
- Chapter `number` is a `double` (1, 2, 2.5); `title`; `url` = the
  site's own stable chapter URL.
- Series URL = the canonical page URL the site itself links (never an
  ephemeral API URL) — it is the series' identity in the app.
- Throw `SourceException(id, SourceErrorKind.network|parse|notFound,
  detail: …)` on failure. After every HTML/JSON fetch of a page:
  `if (looksLikeCloudflarePage(body)) throw SourceException.cloudflare(id);`
  — the app's WAF ladder catches that and retries on a higher tier.

## Network and parsing

- ALL HTTP through the injected `SafeHttp` — read
  `app/lib/core/net/safe_http.dart` (GET/POST helpers, headers, cookies,
  body access) and `app/lib/core/net/waf_gate.dart` (the Cloudflare
  ladder). Never `dart:io` HttpClient / `package:http` directly.
- Precedents to copy from: JSON POST → `nekopost/nekopost_source.dart`
  (`http.postJson`); form POST → `niceoppai/niceoppai_source.dart`; HTML
  with `package:html` → `oremanga/oremanga_source.dart`,
  `manghaha/manghaha_source.dart`, `bully/bully_source.dart`; Next.js RSC
  flight payload (`self.__next_f.push([1,"…"])` chunks, joined then
  scanned) → `toonary/toonary_source.dart`; CryptoJS-compatible AES with
  `package:crypto` only → `nekopost/nekopost_crypto.dart`.
- Dates/numbers: reuse `app/lib/core/utils/thai.dart`
  (`parseSiteDate`, `parseRelativeStamp`, `parseChapterNumber`).
- NO new pub dependencies. Only what `app/pubspec.yaml` already has.

## Tests (required)

- Offline, fixture-based, through the injectable fetcher — copy the
  `FakeApi` pattern from `app/test/nekopost_source_test.dart` (JSON APIs)
  or the fetcher pattern in `app/test/manghaha_source_test.dart` (HTML).
- Cover: listing parse (title, url, cover, type, adult/yaoi flags, stamps),
  detail + chapters (ascending, locked rows dropped — assert the counts),
  `pages` of a FREE chapter (ordered absolute URLs), novel text if any,
  and the URL building for search/genres/latest (assert the request URLs
  and bodies).
- Fixtures are trimmed real captures; keep explicit text out of them
  beyond what the markup needs.
- Run tests like this (never pipe flutter output, it hangs the shell):

  ```
  cd /c/Code/StarCodex/app && export PATH="/c/tools/flutter/bin:$PATH"
  flutter.bat test test/<family>_source_test.dart > %TEMP%/out.log 2>&1; echo $?
  flutter.bat analyze lib/data/sources/<family> test/<family>_source_test.dart > %TEMP%/an.log 2>&1; echo $?
  ```

  then read the log files. Both must be clean before you finish.
- Live check where the site answers plain curl: re-curl the exact
  endpoints your parser relies on to confirm they still answer as the
  spec says (≤ 40 requests, ~1 s apart). Throwaway Dart scripts are fine
  but must not be left in the repo.

## Rules

- Use the Edit/Write tools for source changes. No `git` commands that
  change state (no add/commit/stash/checkout/reset). No `dart format`.
- English only. Doc comment at the top of the adapter: what the site
  serves, where each field comes from, the free-vs-locked rule — in the
  style of the other adapters (that comment, `Docs/SOURCES.md` and
  PLAN_NOTES are kept in sync by the orchestrator).
- If the spec is wrong or incomplete: re-probe (curl) and note the
  correction in your final message. Do not edit `Docs/`.
- If something cannot be done the honest way (captcha, login, paywall,
  cookie the app cannot send), STOP at that feature and report exactly
  what blocks it — never fake it or silently return wrong data.

## Final message

Files created · test count + result · analyze result · every deviation
from the spec · risks the orchestrator must know (cookies on image
fetches, Cloudflare-protected image hosts, request counts per detail
open, paging limits).
