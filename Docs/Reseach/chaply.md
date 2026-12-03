# Chaply — https://www.chaply.net/ — research report

Date: 2026-12-03. All findings verified live; raw captures listed in §12.

## 1. Summary

| Item | Value |
|---|---|
| Platform | Next.js 15 App-Router front end (`www.chaply.net`, Turbopack chunks, `self.__next_f.push` RSC flight data) + a separate JSON API at **`https://api.chaply.net/api/`** (Laravel-style `{success,data,message}` envelope, no auth for reads) |
| Protection | None for curl. Plain GET 200 on HTML; API 200 with no cookies, no Origin, no Referer. Cloudflare is in front (`server: cloudflare`, `cf-ray`) but does not challenge. |
| Content | Comics + novels. 2,812 titles total (2,741 comics / 71 novels at capture). Thai UI. |
| Monetisation | Per-episode coins. Episode fields `isFree` + `price` are the authoritative free/locked marker. |
| Novels | Body text is served **font-ciphered** (Thai → Private-Use-Area codepoints); decode table is recoverable from the shipped `.ttf` (worked out below, 100 % coverage on two chapters). |
| Verdict | **MEDIUM** — everything needed is available as clean JSON, but (a) the chapter-reader content only exists inside the server-rendered HTML (no content API), and (b) novels need an offline PUA→Thai substitution table derived from the site font. |

Base URL: `https://www.chaply.net`. API base: `https://api.chaply.net/api`.

## 2. Catalog & categories

Two `type` values, used verbatim in every API: **`COMICS`** and **`NOVEL`** (singular). There is no `ALL` token; omitting `type` means "both".

Routes (all Next.js pages; most are client-rendered and call the API below):

| Route | Meaning | Data source |
|---|---|---|
| `/` | Home: best-sellers 7-day, top views, daily best/trending, hot searches, split into comic sections and novel sections | SSR (series JSON embedded in flight data) |
| `/comics` | Comics landing: "การ์ตูนมาใหม่" (new titles), recommended, all-time views, 7-day, daily | SSR |
| `/novels` | Same sections for novels | SSR |
| `/category` | All 32 genres + type tabs ทั้งหมด / นิยาย / การ์ตูน ("พบ 2,722 เรื่อง") | `GET /api/categories` + `GET /api/categories/<slug>/contents` |
| `/category/<genre-slug>` | Genre browse (`/category/fantasy`) | `GET /api/categories/fantasy/contents?page=1&pageSize=20` |
| `/ranking?type=comics\|novel&metric=sales\|views&day=today` | Top-100 ranking | SSR flight data |
| `/search` | Search + filters | `POST /api/search` |
| `/feed` | Personalised recommendations — **login required** ("เข้าสู่ระบบเพื่อใช้งาน") | `/api/feed/...` returns 401 anonymously |
| `/favorites`, `/history` | Account pages, login required | — |

Filter vocabularies (`GET /api/master/...`):

* `content-status`: `ONGOING` (ดำเนินการ), `COMPLETED` (จบแล้ว)
* `rating`: `NORMAL`, `ADULT`, `ADULTPLUS` (18+)
* `content-kind`: `LICENSE`, `FICTION`, `FANCLUB`

**Mixed comics+novels feed — yes, one endpoint does it:** `POST /api/search` with **no `type` field** returns both types in one list, `totalItems: 2812`, ordered strictly by `lastEpisodeAt` descending (verified monotonic over 200 consecutive items; first novel appears at index 107 of that window). This is the single feed the app should use for `latest(page)`.

## 3. Feed (latest updates)

The page-route equivalent does not exist (the `/feed` route is the login-gated recommender). The update feed is the API:

```
GET https://api.chaply.net/api/search/latest/COMICS?sortBy=latest_episode&pageSize=10&pageIndex=0&includeEpisodes=3&collapse=1
GET https://api.chaply.net/api/search/latest/NOVEL?sortBy=latest_episode&pageSize=10&pageIndex=0&includeEpisodes=3&collapse=1
```

* `pageIndex` is 0-based; `pageSize` any value (tested 2/5/10).
* Order = newest `lastEpisodeAt` first (server-side).
* `includeEpisodes=3` attaches the last 3 episodes per series (each with `isFree`); `collapse=1` merges "bursts" of same-batch uploads (response also carries a `burst: {count, previews[]}` field).
* **Do not trust `pagination.totalItems` here** — it echoes the page size (`totalItems: 10, totalPages: 1, hasNextPage: true` for a pageSize-10 request). Page until `items` is empty. (`POST /api/search` *does* report correct totals.)
* Invalid type → `{"items":[],...}` with 200 (e.g. `NOVELS` plural yields empty).

Response item (trimmed):

```json
{"id":"cmmdkwi8p09v96ksdf5h9px2g","title":"Overlord Of Sichuan | จอมราชันแห่งเสฉวน",
 "slug":"overlord-of-sichuan","coverUrl":"https://img2.chaply.net/media/2026/03/05/...jpg",
 "contentRating":"NORMAL","type":"COMICS","totalView":6665,"totalEpisode":55,
 "lastEpisodeAt":"2026-12-03T02:45:57.905Z","status":"PUBLIC",
 "author":{"id":"...","username":"mktall","displayName":"No_Time","avatar":"..."},
 "categories":[{"id":"cmbr83nn300030wgo4hkljcns","name":"แอกชัน"},{"id":"cmk8iwt9t01u06kgze1rfepwy","name":"มูริม"}],
 "lastEpisode":{"title":"ตอนที่ 55","slug":"ตอนที่-55"},
 "latestEpisodes":[{"id":"cmx6yde1v1l0kt5uk11wc43nb","title":"ตอนที่ 55","slug":"ตอนที่-55",
                    "index":55,"isFree":false,"updatedAt":"2026-12-03T02:45:55.939Z","createdAt":"..."}]}
```

Field table (this endpoint):

| Field | JSON path | Sample |
|---|---|---|
| series id (needed for episodes API) | `items[].id` | `cml3o2t5l111o6kqyewuptc89` |
| series URL | `/comics/<slug>` (`/novels/<slug>` when `type=NOVEL`) | `/comics/thedemongod` |
| title | `items[].title` | `เทพมาร` |
| cover | `items[].coverUrl` (absolute, `img1..img4.chaply.net`) | `https://img1.chaply.net/media/2026/02/01/..._thumbnail.jpg` |
| type | `items[].type` | `COMICS` / `NOVEL` |
| genre names | `items[].categories[].name` (+`slug`) | `แอกชัน`, `กำลังภายใน` |
| adult flag | `items[].contentRating` | `NORMAL` / `ADULT` / `ADULTPLUS` |
| last update | `items[].lastEpisodeAt` | `2026-12-03T02:45:57.905Z` (ISO-8601 UTC) |
| chapter count | `items[].totalEpisode` | `55` (number here, string in some endpoints) |
| latest chapter | `items[].lastEpisode.{title,slug}` | `ตอนที่ 55` / `ตอนที่-55` |
| free/locked of latest | `items[].latestEpisodes[].isFree` + `.price`* | `false` |

\* `price` is present on `latestEpisodes` only in some payloads; the chapters endpoint always has it.

**Card markup** (SSR pages `/`, `/comics`, `/novels` — server-rendered `<a class="group ...">`, badges inside `div.absolute.top-2.left-2`):

```html
<a class="group overflow-hidden ... flex flex-col ..." href="/comics/thedemongod">
  <div class="relative ..."><img alt="เทพมาร" ... src="/_next/image?url=https%3A%2F%2Fimg1.chaply.net%2Fmedia%2F...jpg&amp;w=1920&amp;q=70"/>
    <div class="absolute top-2 left-2 flex flex-col gap-1">
      <span data-slot="badge" class="... bg-blue-500/90 ...">การ์ตูน</span>
      <span data-slot="badge" class="... bg-red-500/90 ...">NEW</span></div></div>
  <div class="flex flex-col p-4 ..."><h3 class="font-semibold line-clamp-1 ...">เทพมาร</h3>
    <div class="flex items-center gap-2 mb-3"><svg/><span class="text-sm text-yellow-600 ...">ฮูกๆ</span></div>
    <div class="flex items-center gap-3 text-xs ..."><span class="flex items-center gap-1"><svg/>53,883</span>
      <span class="flex items-center gap-1"><svg/>59<!-- --> ตอน</span></div></div></a>
```

Note: cards carry only a type badge (`การ์ตูน` / `นิยาย`) and `NEW`; **no 18+ overlay** and **no timestamp** in card HTML (checked 47 rendered cards: only `NEW` and `การ์ตูน`). Both must come from JSON.

## 4. Search

`POST https://api.chaply.net/api/search` , `Content-Type: application/json`:

```json
{"title":"dragon","type":"COMICS","pageIndex":0,"pageSize":20,
 "categories":[],"status":[],"rating":[],"kind":[],"tags":[],"userId":"",
 "sortBy":"relevance"}
```

* `pageIndex` 0-based, `pageSize` (20 default in UI). Verified: `"dragon"` + `type:COMICS` → `totalItems: 52`, `totalPages: 18` at pageSize 3 — **real** pagination here.
* `sortBy`: `relevance` (default) and `latest_episode` both work; `title` matches Latin and Thai substrings (server-side, no URL encoding needed — it is JSON).
* Filters that work: `rating:["ADULTPLUS"]` (761 comics), `kind:["LICENSE"]` (1,635), omit `type` for both.
* `categories:[...]` had no observable effect in any shape tried (slug string / `{id}` / `{slug}` / name) — use the `/api/categories/<slug>/contents` endpoint for genre browse instead. `status` also appeared to be ignored.
* Cards: **identical item shape as §3** (Y) — flat variant with `categories` as slug strings and Unix-second timestamps (see §10).

The UI also has `/api/search/popular?page=1&pageSize=20` (hot search terms).

## 5. Genres

`GET https://api.chaply.net/api/categories` → 32 objects:

```json
[{"id":"cmbr83n1200000wgokttfzozm","name":"โรแมนซ์","slug":"romance","description":null,
  "imageUrl":null,"color":null,"displayOrder":0,"createdAt":"2025-06-22T15:01:56.431Z","updatedAt":"..."}]
```

Browse:

```
GET https://api.chaply.net/api/categories/fantasy/contents?page=1&pageSize=20
```

* **1-based `page`** here (page=1 → `pagination.pageIndex: 0`). Correct pagination: `totalItems: 1007, totalPages: 51`.
* Fixed/curated order — `sortBy`, `type`, `rating` params are ignored by this endpoint (`type=COMICS` even yields 0 items).
* Item shape differs from §3 (see §6 field names): `categories` are **slug strings** (`["action","fantasy"]`), `createdAt`/`lastEpisodeAt` are **Unix seconds**, plus `contentStatus`, `kind`, `rating`, `isHidden`, `totalFavorite`, `alterTitle`, `tags`.
* UI route for the same: `/category/<genre-slug>`.

## 6. Detail page

URL pattern: `https://www.chaply.net/comics/<slug>` and `https://www.chaply.net/novels/<slug>` (slugs may be Thai). The page itself is client-rendered; the data endpoint is:

```
GET https://api.chaply.net/api/contents/<slug>
```

Excerpt (comic):

```json
{"id":"cml3o2t5l111o6kqyewuptc89","title":"เทพมาร","slug":"thedemongod",
 "shortDescription":"เรื่องสุดดัง จากนิยายของ...","description":"<p>...</p><p>...</p>",
 "categories":[{"id":"...","name":"แอกชัน","slug":"action"},{"id":"...","name":"กำลังภายใน","slug":"martial-arts"}],
 "type":"COMICS","contentStatus":"ONGOING","contentRating":"NORMAL","contentKind":"LICENSE",
 "coverUrl":"https://img1.chaply.net/media/2026/02/01/..._thumbnail.jpg","authorBy":null,"translateBy":null,
 "tags":[],"totalView":"53889","totalEpisode":"59","totalComment":"9","totalFavorite":"234",
 "funRatingAvg":3.7475,"user":{"username":"TheOwlOne","displayName":"ฮูกๆ","image":null},
 "lastEpisodeAt":"2026-11-28T03:20:34.571Z",
 "lastEpisode":{"title":"ตอนที่ 59","slug":"ตอนที่-59","createdAt":"2026-11-28T03:20:34.571Z"},
 "firstEpisode":{"title":"ตอนที่ 1","slug":"ตอนที่-1","isFree":true}}
```

| Field | JSON path | Sample |
|---|---|---|
| title | `title` | `เทพมาร` |
| alt titles | `alterTitle` (present in list endpoints; empty array here) — no dedicated alt-title field in detail | `[]` |
| description | `description` (HTML `<p>` paragraphs) | `<p>เด็กหนึ่งร้อยคน...</p>` |
| short description | `shortDescription` (plain text) | `เรื่องสุดดัง จากนิยายของ...` |
| genres | `categories[].{name,slug}` | `แอกชัน`, `martial-arts` |
| type | `type` | `COMICS` |
| status | `contentStatus` | `ONGOING` |
| adult | `contentRating` | `NORMAL` |
| kind | `contentKind` | `LICENSE` |
| cover | `coverUrl` | `https://img1.chaply.net/..._thumbnail.jpg` |
| counts | `totalView`, `totalEpisode`, `totalFavorite` (strings) | `"53889"` |
| uploader | `user.displayName` | `ฮูกๆ` |
| first chapter + free flag | `firstEpisode.{slug,isFree}` | `ตอนที่-1`, `true` |

Novel detail has the same shape (`"type":"NOVEL"`, `totalEpisode:"10"`).

The rendered detail page also shows a small rating chip next to the title (`N` was observed for a NORMAL title; the ADULTPLUS title page could not be captured cleanly, so treat `contentRating` in JSON as the reliable 18+ source) and an unlock bar `ปลดล็อกตอนที่เลือก (0)`.

## 7. Chapters

**Endpoint:** `POST https://api.chaply.net/api/episodes/list/<contentId>` body `{"pageIndex":0}` (contentId = series `id` from §6, not the slug).

* Fixed `pageSize: 20`; `pagination.totalItems/totalPages` are correct here (`59 → 3 pages`).
* Order: **ascending** from chapter 1 (oldest first).
* Companion summary endpoint: `GET /api/episodes/page-summary/<contentId>` →
  `{"totalItems":59,"totalPages":3,"pageSize":20,"pages":[{"first":"ตอนที่ 1","last":"ตอนที่ 20"},…]}`

Excerpt:

```json
{"success":true,"data":{"items":[
 {"id":"cml3o55680z5l6kr1q6g9nvax","title":"ตอนที่ 1","slug":"ตอนที่-1",
  "isFree":true,"price":"0","totalComment":"0","createdAt":"2026-02-01T11:39:48.464Z","volume":null},
 …],"pagination":{"totalItems":59,"pageSize":20,"pageIndex":0,"totalPages":3,"hasNextPage":true}}}
```

| Field | JSON path | Sample |
|---|---|---|
| chapter id (reader URL) | `items[].id` | `cml3o55680z5l6kr1q6g9nvax` |
| number/label | `items[].title` | `ตอนที่ 12`, `บทที่ 226 ...`, `01` |
| URL | `/comics/<series-slug>/<episode-id>` (or `/<episode-slug>`) | `/comics/thedemongod/cml3o55680z5l6kr1q6g9nvax` |
| **free** | `items[].isFree` | `true` |
| **locked price (coins)** | `items[].price` | `"0"` free / `"2"` locked |
| publish date | `items[].createdAt` | `2026-02-01T11:39:48.464Z` |
| volume | `items[].volume` | `null` |
| comment count | `items[].totalComment` | `"0"` |

**Free vs locked — real examples (same series, Overlord of Sichuan, 55 eps):**

```
ep 01  isFree:true   price:"0"   createdAt 2026-03-05T14:49:14.556Z
ep 55  isFree:false  price:"2"   createdAt 2026-12-03T02:45:55.939Z
```

Verified in the reader itself: the locked episode (`/comics/overlord-of-sichuan/cmx6yde1v1l0kt5uk11wc43nb`) is served with `"isFree":false,"price":"2","content":"","contentMapping":null` and **zero image items** — the paywall is server-side, so hiding `isFree:false` rows is sufficient and no locked content is ever exposed. The UI list shows the price as a numeric chip before the relative date (`ตอนที่ 9 / 0 / 10 เดือนที่แล้ว`); the detail page has a bulk-unlock bar `ปลดล็อกตอนที่เลือก (0)`.

Not every series has locks: `เทพมาร` is 59/59 free (`price:"0"` on every row). The site is **not** fully free — coins do gate some episodes (e.g. the newest 2–3 chapters of recently updating series, price `2`).

## 8. Reader (comic)

Reader URL: `https://www.chaply.net/comics/<series-slug>/<episode-id>` (episode **slug** also works; Thai slug must be percent-encoded). The page is server-rendered including the page list, so plain curl is enough (no JS).

The images live in the RSC flight stream as a blob list (unescape `\"` first):

```
35:Tacf,{"type":"comics","items":[
 {"key":"https://img1.chaply.net/media/2026/02/01/d0d0298e-...jpg","name":"blob","type":"image","metadata":null},
 {"key":"https://img1.chaply.net/media/2026/02/01/bfa0c981-...jpg","name":"blob","type":"image","metadata":null},
 ...]}
```

* 20 items for the verified chapter, all `type:"image"`, in page order, absolute URLs.
* Hosts: `img1.chaply.net`, `img2.chaply.net` (also `img3`, `img4` appear site-wide). Path form `/media/YYYY/MM/DD/<uuid>.jpg|webp|png`.
* **No token, no signature, no expiry** — plain UUID filenames, stable across requests.
* The same episode object is embedded next to it: `{"episode":{"id":"...","title":"ตอนที่ 1","slug":"ตอนที่-1","index":1,"isFree":true,"price":"0",...,"group":{"id":"...","slug":"thedemongod","title":"...","type":"COMICS","contentRating":"NORMAL",...}},"prevEpisode":null,"nextEpisode":{...}}` — useful for prev/next navigation.

**Referer test** (image `img1.chaply.net/media/2026/02/01/d0d0298e-....jpg`):

| Request | Status | Size | Content-Type |
|---|---|---|---|
| plain GET, desktop UA | 200 | 875,630 | `image/jpeg` |
| GET + `Referer: https://www.chaply.net/` | 200 | 875,630 | `image/jpeg` |

→ **No Referer requirement.**

The site's own `<img>` tags use the Next.js optimizer (`/_next/image?url=...&w=1920&q=70`) for listing covers, but the reader loads the raw `img*.chaply.net` URLs directly.

## 9. Novels

Chapter URL: `https://www.chaply.net/novels/<series-slug>/<episode-id>` (or episode slug). The text is server-rendered inside:

```html
<div class="tiptap ProseMirror prose prose-neutral max-w-none ... font-[family-name:var(--font-prompt-chaply)]">
  <p>…paragraph…</p><p>…paragraph…</p>…
</div>
```

209 `<p>` for the verified chapter; paragraphs are plain inline text, no `<br>`/headings inside. Chapter title is the first `<p>` and also the `<h1>`/`<title>`.

**The body text is font-ciphered.** Characters are replaced by Private-Use-Area codepoints (U+E000–U+E093 plus U+F6D7/F6D8/F8FF) and made readable only by the site's modified font `Prompt CHAPLY` (`https://www.chaply.net/fonts/Prompt/Prompt-Regular-CHAPLY.ttf`, self-hosted family renamed from Prompt; 151 PUA cmap entries; internal family name `Prompt CHABALU`). Combining marks (ี ่ ้ …) and ASCII pass through unchanged. Raw sample of the first paragraph:

```
E013 E010 E010 0E35 0E48 20 31 30 20 E010 E024 E01A E003 E012 E011 E01C E01C E01A E00D E032
decodes to:  บ ท ท ี ่ ␠ 1 0 ␠ ท อ ม ค น ธ ร ร ม ด า   → "บทที่ 10 ทอมคนธรรมดา"
```

Properties verified:

* **Deterministic**: two fetches of the same chapter are byte-identical (no per-request shuffling).
* **Global**: one table decodes both tested novels (two different books, 0 unmapped codepoints each, 9,936 and 7,168 PUA chars).
* Recoverable offline by comparing glyph outlines in the CHAPLY TTF against the same font's Thai glyphs: exact-outline comparison maps 53 of 151 PUA codes, rendered-bitmap IoU ≥ 0.80 maps 67 — and those 67 cover **100 %** of the characters actually used in both chapters (the remaining PUA codes are unused variants).
* Locked novel chapters are served with `"content":""` — same paywall rule as comics.

Decoded sample (verified readable Thai, chapter 10 of a NORMAL-rated novel):

```
บทที่ 10 ทอมคนธรรมดา
"การกินเป็นเรื่องสำคัญ โดยเฉพาะกับเด็กวัยกำลังโตอย่างนาย กินให้เต็มที่ จะได้โตมาแข็งแรง"
ไม่นานกาลาฮัดก็นึกเสียใจที่พูดแบบนั้น เดเมียนกินอาหารเกลี้ยงไปห้าโต๊ะเต็มๆ ...
```

There is **no API** for chapter content (probed `/api/episodes/{id}`, `/detail/`, `/content/`, `/images/` → all 404). The reader HTML is the only source for both comics and novels.

## 10. Dates

| Where | Format | Example | Meaning |
|---|---|---|---|
| `GET /api/search/latest/*` `items[].lastEpisodeAt`, `latestEpisodes[].updatedAt/createdAt` | ISO-8601 UTC string | `2026-12-03T02:45:57.905Z` | true instant |
| `POST /api/episodes/list/*` `items[].createdAt` | ISO-8601 UTC string | `2026-02-01T11:39:48.464Z` | chapter publish time |
| `GET /api/contents/<slug>` `lastEpisodeAt`, `lastEpisode.createdAt` | ISO-8601 UTC string | `2026-11-28T03:20:34.571Z` | last chapter publish |
| `POST /api/search` `items[].lastEpisodeAt/createdAt/updatedAt` | **Unix seconds (number)** | `1796266807` | same instants, different encoding |
| `GET /api/categories/<slug>/contents` `createdAt,lastEpisodeAt,updatedAt` | **Unix seconds (number)** | `1796039477` | ditto |
| Chapter list UI (detail page) | Thai relative label | `10 เดือนที่แล้ว`, `9 เดือนที่แล้ว`, `8 เดือนที่แล้ว` | "10 months ago"; the app should use `createdAt` instead |
| Card UI (listings) | — | no date shown | — |

The relative labels are computed client-side from the ISO/Unix timestamps, so no parsing of Thai labels is required. No absolute `1 ธ.ค. 2026` style strings were found on cards or chapter lists.

## 11. Gaps / risks / open questions

1. **`pagination` on `GET /api/search/latest/*` is broken** (`totalItems` = page size, `hasNextPage` always true). Page until an empty `items` array; that terminates correctly (verified).
2. **Novel decode table** must be extracted from the CHAPLY TTF at build/QA time and hard-coded (or shipped as an asset). The table is stable, but a font re-upload could change it — worth a smoke test in the adapter (unmapped-codepoint counter).
3. **Reader content is HTML-only** — both `pages()` and `novelText()` must fetch the SSR page and regex the flight blob / the `tiptap` div. Two `<p>`-only novels were not found; every free novel chapter checked carried full paragraphs.
4. The `categories` filter in `POST /api/search` appears non-functional; genre browse must use `/api/categories/<slug>/contents`, which has a curated (non-date) order and 1-based `page`.
5. `/feed` (personalised), `/favorites`, `/history`, `/api/feed/similar/*` need login (401) — out of scope.
6. Cards display **no 18+ badge** and no date; `contentRating` from JSON is the only adult marker. The `ADULTPLUS` genre chips `Adult`/`Ecchi`/`NTR` etc. also exist as categories, but the rating field is authoritative.
7. Slugs can be Thai, percent-encoding required; some slugs contain `|`, trailing hyphens, or look numeric (`/comics/7567658658658`). Chapter slugs are Thai with spaces→`-`.
8. `totalEpisode` is a number in the latest/search feeds and a string in `/api/contents` and `/api/categories/...` — normalise.
9. Untested: whether the cipher table changes per font weight (body uses `Prompt-Regular-CHAPLY.ttf`, weight 400) — decode with the Regular file.
10. `/ranking` pages are SSR-only (data in RSC/HTML, no XHR), so a ranking adapter would have to scrape the flight payload.

## 12. Captures

| Path (in `C:\Users\jamej\AppData\Local\Temp\sc-probe\chaply\`) | What it is |
|---|---|
| `home.html` | `/` (437 KB, pre-existing) |
| `comics.html` | `/comics` SSR page incl. series JSON in flight data |
| `novels.html` | `/novels` SSR page |
| `feed.html` | `/feed` (login wall) |
| `category.html` | `/category` shell (genres client-rendered) |
| `detail_comic.html` | `/comics/thedemongod` SSR shell |
| `reader_comic.html` | free comic chapter (20 image URLs in flight blob) |
| `reader_locked.html` | locked comic chapter (no images, `isFree:false`) |
| `reader_novel.html`, `reader_novel_b.html`, `reader_novel3.html` | novel chapters 1 & 3 (ciphered text; b = determinism refetch) |
| `prompt_chaply.ttf` | `{Prompt-Regular-CHAPLY.ttf` cipher font |
| `pua_map.json`, `pua_map2.txt`, `pua_map3.json` | PUA→Thai tables (outline match / render IoU) |
| `decoded_chapter.txt`, `dec2.txt`, `decoded_sample.txt` | decoded novel text samples |
| `api_categories.network-response` | `GET /api/categories` |
| `api_latest_comics.network-response`, `api_latest_novel.network-response` | latest feed (comics / novel) |
| `api_search.network-response` | `POST /api/search` (UI request + body) |
| `api_category_fantasy.network-response` | genre contents page 1 |
| `api_episodes_list.network-response` | chapters page 0 |
| `api_content_comic.json`, `api_content_novel.json`, `api_content_adult.json` | `/api/contents/<slug>` |
| `latest_comics_pretty.json`, `api_p2.json`, `api_all.json`, `api_novels.json`, `eps_overlord.json`, `no_origin.json` | pagination/type probes |
| `master_content-status.json`, `master_rating.json`, `master_content-kind.json` | filter vocabularies |
| `robots.txt`, `sitemap.xml` | site policy/route list |
| `novel_text_shot.png`, `cmp.png` | rendered novel text (readability proof) and glyph comparison |
| `js/` | 4 Next.js chunks inspected |
