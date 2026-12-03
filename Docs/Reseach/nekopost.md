# nekopost.net — feed types and the AI-project lists (probed 2026-12-03)

Nekopost has been a Star Codex source since v1 (adapter
`app/lib/data/sources/nekopost/nekopost_source.dart`; see SOURCES.md for
the reader/novel payloads). This note records what was found when the
user reported that **Novel AI titles from `https://www.nekopost.net/ai_project`
never show in the app while comic AI titles do**, and asked for the
`/novel` page to be added as well (`/comic` stays out: "newbie artists,
not my interest").

## What each site page requests

All calls are JSON `POST`s to `https://www.nekopost.net/api/…` (no
cookies needed for anonymous use).

| Site page | Endpoint | Body |
|---|---|---|
| `/manga` | `project/latest` | `{"type":"m","paging":{"pageNo":1,"pageSize":N}}` |
| `/original_novel` | `project/latest` | `{"type":"f", …}` |
| `/novel` | `project/latest` | `{"type":"n", …}` |
| `/comic` | `project/latest` | `{"type":"c", …}` → rows come back as `projectType` **`d`** |
| `/ai_project` | `project/list/ai` | `{"type":"cm"｜"fn"｜"all","aiLevel":"MAJOR_AI","sort":"latest"｜"popular","paging":{…}}` |
| search | `project/search` | `{"keyword":"…","status":0,"paging":{…}}` |
| detail | `project/detail2` | `{"pid":N}` |

`project/latest` answers `{ "listChapter": [ … ] }` — one newest-chapter
record per project (`pid`, `projectName`, `chapterNo` (a STRING, e.g.
"37" or "212.1,213,214"), `releaseDate` ISO, `coverVersion`, `status`,
`projectType`). Rows carry **no AI field**.

`project/list/ai` answers `{ "listProject": [ … ], "paging":
{pageNo,pageSize,totalRecord,totalPages} }` — PROJECT summaries:
`pid`, `projectName`, `aliasName`, `projectType`, `authorName`, `info`
(description), `noChapter`, `coverVersion`, `concatCate`, `aiLevel`,
`updateDate` and `latestRelease` (Laravel sql-null structs
`{"String":"2026-12-03T02:03:54Z","Valid":true}`), `latestChapterNo`
(same struct), `aiLevelUpdateDate`.

## The findings

1. **`project/latest` excludes AI projects entirely.** Probed by
   collecting the pids of `project/list/ai` (`fn`: 50 rows, `cm`: all 8)
   and scanning `project/latest` for `n` (83 projects), `m` (163) and
   `f` (36): **0 of 50 AI novels and 0 of 8 AI comics** appear in the
   regular feeds. AI titles only reached the app through *search* —
   which is why AI comics looked fine (the user had found them in
   search) while AI novels never did.
2. **AI novels are ordinary `projectType: "n"` projects** (all 50 rows of
   `list/ai` `fn` were `n`); AI comics are `m` (7) + `d` (1).
3. **Type `n` was never requested by the app** — `latest()` only asked
   for `m` and `f` ("original novels surface via search", a Phase-6
   decision). That is the whole `/novel` page missing.
4. `aiLevel` has three values: `MAJOR_AI` (what `/ai_project` shows by
   default), `MINOR_AI` (20 of the first 50 `fn` rows when `aiLevel` is
   omitted) and `NONE`. Counts on the day: 253 `MAJOR_AI` novels
   (22 pages of 12), 8 AI comics.
5. Detail (`projectInfo.Project`) carries the content flags as `'Y'/'N'`
   strings: `flgMature`, `flgIntense`, `flgViolent`, `flgGlue`,
   `flgReligion`, `flgLc`, plus `aiLevel` and `mainCategory`.

## What changed in the adapter (2026-12-03)

- `latest()` now merges **five** requests and dedupes by pid:
  `project/latest` for `m`, `f`, **`n`** + `project/list/ai` for **`cm`**
  and **`fn`** (`aiLevel: MAJOR_AI`, `sort: latest`, 15 per page).
  `/comic` (`c`) is deliberately not requested.
- AI rows map the summary shape: `latestRelease` → update stamp (falls
  back to `updateDate`), `latestChapterNo` → chapter hint (falls back to
  `noChapter`); they are flagged `isAi: true` so the Browse chip reads
  "… AI" and the "hide AI" filter can drop them.
- A new `_sqlNull()` helper reads the Laravel sql-null struct (a plain
  string passes through); `_seriesFromSummary` uses it too.
- Detail adds a stored **`18+`** tag when `flgMature == 'Y'` and a stored
  **`AI`** tag when `aiLevel == 'MAJOR_AI'` — stored tags are what the
  Browse card's "… 18+" / "… AI" chip and the hide filters read for
  series that are not coming from an AI listing.

Fixtures: `app/test/fixtures/nekopost/nekopost-ai-fn.json`,
`nekopost-ai-cm.json` (4 rows each, description field removed). Tests:
`app/test/nekopost_source_test.dart` ("latest: requests m + f + n and
both AI lists…", "detail: mature and AI flags become stored 18+ / AI
tags").

## Caveats

- The merged nekopost feed page is now up to 75 items (5 × 15). AI
  novels update many times a day, so they cluster at the top of the
  time-sorted Browse feed; "hide AI" or a Type filter narrows it.
- A `MAJOR_AI` filter mirrors the site page; `MINOR_AI` titles are not
  flagged (they are ordinary feed entries if they appear there at all —
  not verified).
