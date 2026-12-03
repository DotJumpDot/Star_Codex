# ReadRealm — https://readrealm.co/ — source research

Research date: 2026-12-03. Read-only; no app code touched. All captures in this
directory (see §12).

## 1. Summary

| | |
|---|---|
| Platform | **Next.js 14 App Router** (React Server Components / `self.__next_f.push` flight data), client data via **axios/SWR** |
| Base site | `https://readrealm.co` |
| **API base** | **`https://api.readrealm.co`** (public, JSON, no auth needed for catalog/detail/chapter-list/reader) |
| Image host | `https://image.readrealm.co` (public CDN, no Referer, no tokens, no expiry) |
| Protection | None effective for curl — plain GET 200, no Cloudflare challenge. (The `/cdn-cgi/scripts/.../email-decode.min.js` tag and a `cf` cookie are the only Cloudflare traces.) |
| Adult content | `book_rating` = `PG` (general) or **`NC` = "18+ ขึ้นไป (NC)"** (verified in the rating filter UI text) |
| Coin system | Yes. `chapter_price` > 0 = coin-locked; `0` = free. Buyer state in `isPaid` |
| Verdict | **MEDIUM** — clean JSON API for feed/detail/chapters, no bot protection; but the paginated "latest" feed cards carry no timestamps, and chapter **content** (comic pages + novel HTML) exists only inside the server-rendered RSC flight payload, not behind a content API. |

Key URL correction to the known facts: series URLs are **`/comic/<book_ID>`** and
**`/novel/<book_ID>`** (singular type, 20-char ID) — not `/comics/<slug>`.
`/comics` and `/novels` are the catalog landing pages.

## 2. Catalog & categories

Catalog types (`book_type`): **`comic`** and **`novel`**. Both are fully
server/API-driven; `/comics` and `/novels` are marketing landing pages built
from section endpoints.

### Landing-page section endpoints (no auth, no params)

| Section | Endpoint | Items |
|---|---|---|
| Comics latest | `GET https://api.readrealm.co/reader/comics/getComicsUpdate` | 30, newest first |
| Comics popular | `/reader/comics/getComicsPopular` | n/a |
| Comics 7-day sales | `/reader/comics/getComics7DaySales` | |
| Comics 7-day views | `/reader/comics/getComics7DayViews` | |
| Comics random | `/reader/comics/getComicsRandomRecommend` | |
| Comics fantasy | `/reader/comics/getComicsFantasy` | category 3 |
| Popular comic writers | `/reader/comics/getWritersComicPopular` | |
| Novels latest | `GET /reader/novels/getNovelsUpdate` | 40, newest first |
| Novels popular | `/reader/novels/getNovelsPopular` | |
| Novels ended | `/reader/novels/getNovelsEnded` | completed |
| Novels wuxia | `/reader/novels/getNovelsWuxia` | category 5 |
| Novels 7-day sales / views / random | `/reader/novels/getNovels7DaySales`, `getNovels7DayViews`, `getNovelsRandomRecommend` | |
| Popular novel writers | `/reader/novels/getWritersNovelPopular` | |

`getComicsUpdate`/`getNovelsUpdate` ignore a `page` param (byte-identical
response with `?page=2`). They are fixed-size "recent window" lists and are the
**only card lists that carry a timestamp and the last chapter name**.

### The real, paginated catalog: `/search`

```
GET https://api.readrealm.co/reader/book/getSearchBook
      ?searchText=&searchType=comic|novel&searchCategory=&searchStatus=
      &searchRating=&searchComicType=&searchSort=update|popular&page=N
```

- **`page` is REQUIRED** — omitting it returns HTTP 500
  `{"statusCode":500,"message":"An error occurred processing within the server."}`.
  `page` is 1-based; **20 items per page**; stop when a page returns < 20.
- `searchSort`: `update` (newest chapter update first — same order as
  `getComicsUpdate`, verified ID-identical for comics top-20) or `popular`
  (views desc — verified 2.7M → 2.3M → 2.1M…).
- `searchStatus`: empty = all, `ended` = completed (all `book_status:true`),
  `continue` = ongoing.
- `searchRating`: empty = all, `PG`, or `NC` (18+).
- `searchCategory`: index into the 22-name list below; matches
  `category_main` **or** `category_secondary` (category=3 returned items with
  main 3 and items with secondary 3).
- `searchComicType`: comic-only sub-type filter; values not enumerated in the
  JS we captured — API returns `book_comic_type: "manhua"` (likely
  `manga`/`manhwa`/`manhua`).
- `searchText`: matches title **and** tags (a tag search returned 8 novels).
  Thai text works URL-encoded.
- UI: `<site>/search?searchType=comic|novel&searchSort=update|popular&searchCategory=N&searchStatus=ended&searchRating=NC&searchText=<q>`
  (the UI mirrors params into the page URL and uses infinite scroll).

## 3. Feed (latest updates)

Canonical ordered feed for the app: `getSearchBook ... searchSort=update&page=N`
(20/page). Order = newest chapter publish first. For the newest slice, timestamps
are available from `getComicsUpdate` (30) / `getNovelsUpdate` (40), which have
the same order (comics verified identical).

Card JSON (list item) — real trimmed excerpt (from `getSearchBook`, comic):

```json
{"book_type":"comic","book_ID":"3E8jmDbO0KpexZwR5qpa",
 "book_subject":"หลังจากเข้าสู่ระบบได้ 30 วัน ...",
 "book_cover":{"fileId":"4_z63afc54...","fileName":"comics-cover/313e53ce-....webp"},
 "book_status":false,
 "book_category":{"category_main":"21","category_secondary":"6"},
 "book_synopsis":"หลังจากเข้าสู่ระบบได้ 30 วัน\r\n,...",
 "book_tags":[],
 "book_rating":"PG","book_comic_type":"manhua","book_content_type":"translate",
 "book_views_count":948,"book_chapter_count":14,"book_comment_count":2,
 "book_writer":{"username":"...","profile_name":"...","writer_account_activate":true,...},
 "book_lc_data":{"status":"UNLIC"}}
```

Update-feed item adds (only on `getComicsUpdate`/`getNovelsUpdate`):
`"book_chapter_last_ID":"eAvjx2yMQKgr23loqKb1"`,
`"book_chapter_last_name":"ตอนที่ 16"`,
`"book_chapter_last_publish":"2026-12-02T22:49:02.424Z"`.

Card field table:

| Field | JSON path | Sample |
|---|---|---|
| series URL | `/` + `book_type` + `/` + `book_ID` | `/comic/3E8jmDbO0KpexZwR5qpa` |
| title | `book_subject` | (Thai) |
| cover URL | `https://image.readrealm.co/` + `book_cover.fileName` | `…/comics-cover/313e…b160.webp` |
| type | `book_type` (`comic`/`novel`) | `comic` |
| comic sub-type | `book_comic_type` (search responses only) | `manhua` |
| genres on card | `book_category.category_main` / `.category_secondary` → category array (§5) | `21` (`ระบบ`) |
| adult | `book_rating` == `NC` | `PG` / `NC` |
| last update | `book_chapter_last_publish` (ISO Z) — update endpoints only | `2026-12-02T22:49:02.424Z` |
| chapter count | `book_chapter_count` | `14` |
| last chapter label | `book_chapter_last_name` — update endpoints only | `ตอนที่ 16` |
| completed | `book_status` true | `false` |
| views / comments | `book_views_count` / `book_comment_count` | `948` / `2` |
| tags (searchable) | `book_tags` (array of strings) | `["เปลี่ยนอาชีพ","การ์ดเกม"]` |
| suspended | `book_update_lock` true or `book_writer.writer_account_activate` false → card greyscale + "ถูกระงับ" | absent normally |

Card DOM (Next.js `BookCoverItemHorizontalFull`): root `div.bg-base-200.rounded-2xl`;
link `a[href="/{book_type}/{book_ID}"]`; cover `img` (LazyLoadImage);
status badge `div.bg-success` text `จบ`; category text
`{main}` or `{main} x {secondary}`; bottom bar with chapter/view/comment icons;
`#tag` links to `/search?searchType={type}&searchText={tag}`. Carousel card adds
an "อัปเดต" badge when `book_chapter_last_update` is within 24 h.

Note: the "latest" grid card does **not** render the timestamp or last chapter
name — they exist only in the update-feed JSON (used for ordering/badge).

## 4. Search

Same endpoint as §2/§3: `GET /reader/book/getSearchBook` with `searchText` +
filters + `page` (required, 20/page). Same card shape as the catalog (**Y**),
including `book_comic_type` and `book_tags`, but **without** any chapter
timestamp/last-chapter fields.

`/search` UI page mirrors the same params in the browser URL. Empty result = `[]`.

## 5. Genres

The genre list is a **hardcoded 0-based array in the JS** (module 97716, chunk
`search/page-e16aab04387da565.js`), not an API:

```
[0] รักโรแมนติก      [1] ดราม่า           [2] ตลก,คอมเมดี้    [3] แฟนตาซี
[4] เกมออนไลน์      [5] กำลังภายใน       [6] แอคชั่น          [7] ผจญภัย
[8] อดีต,อนาคต      [9] โบราณ,ย้อนยุค     [10] ไซไฟ,วิทยาศาสตร์ [11] ระทึกขวัญ
[12] สืบสวน         [13] สะท้อนชีวิต      [14] แฟนฟิค (FanFiction) [15] วาย (Yaoi)
[16] ยูริ (Yuri)    [17] ฮาเร็ม           [18] ต่างโลก         [19] ชีวิตในโรงเรียน
[20] เกิดใหม่       [21] ระบบ
```

`isCategoryName(v)` returns `array[Number(v)]`; `0` behaves as "unset" in the
detail-page code path. Browse URL pattern:

`/search?searchType=comic&searchCategory=3` — or API
`…/getSearchBook?…&searchCategory=3&page=N`.

Multi-category display on cards: `main x secondary` (e.g. `21 x 6`).

## 6. Detail page

URL pattern: **`https://readrealm.co/comic/<book_ID>`** and
**`https://readrealm.co/novel/<book_ID>`**. (HTML shell only; data comes from)

```
GET https://api.readrealm.co/reader/book/getBookHomePage?book_type=comic|novel&book_id=<ID>
```

Real field dump (comic `3E8jmDbO0KpexZwR5qpa`):

```json
{"book_subject":"หลังจากเข้าสู่ระบบได้ 30 วัน ...","book_type":"comic",
 "book_ID":"3E8jmDbO0KpexZwR5qpa",
 "book_cover":{"fileId":"...","fileName":"comics-cover/313e....webp"},
 "book_rating":"PG","book_content_type":"translate","book_status":false,
 "book_category":{"category_main":"21","category_secondary":"6"},
 "book_tag":[],"book_writer":{"username":"...","profile_name":"...","writer_account_activate":true},
 "book_details":"<p><strong>...</p>","book_synopsis":"...",
 "book_views":948,"book_like":11,"book_chapter_count":16,
 "book_first_chapter":"6d7mRYPMYX1L0w1yxe5Z",
 "book_chapter_last_update":"2026-12-02T22:49:02.424Z",
 "book_publish":true,"book_lock":false,"book_lc_data":{"status":"UNLIC"}}
```

| Field | JSON path | Notes |
|---|---|---|
| title | `book_subject` | |
| alt titles | `book_tag[]` | mixed tags; sometimes alternate names, sometimes genre keywords — no dedicated alt-title field |
| description | `book_details` (HTML `<p>…`) + `book_synopsis` (plain) | strip tags |
| cover | `https://image.readrealm.co/` + `book_cover.fileName` | `.webp` |
| genres | `book_category.category_main` / `category_secondary` | category array §5 |
| type | `book_type` | `comic`/`novel` |
| status | `book_status` (true = completed) | |
| adult | `book_rating` (`NC` = 18+) | |
| chapter count | `book_chapter_count` | |
| first chapter | `book_first_chapter` (chapter ID) | |
| last update | `book_chapter_last_update` (ISO Z) | |
| translation vs original | `book_content_type` (`translate` seen) | |
| suspended/locked | `book_lock`, `book_publish` | |

## 7. Chapters

Chapter list = API (not in the detail HTML):

```
GET https://api.readrealm.co/reader/book/getListChaptersSectionPage
      ?book_type=comic|novel&book_id=<ID>&start_index=<N>&sort=asc|desc
```

- **`start_index` is a 1-based CHAPTER ordinal**, not a page number:
  `start_index=1` → chapters 1–50, `start_index=51` → 51–100 (verified: first
  title "ตอนที่ 51"). **50 chapters per call.** `start_index=0` → HTTP 500.
- `sort=asc` (oldest first) / `sort=desc` (newest first); omitting `sort` → 500.
- Response: `{"isLastRead": <chapterID|null>, "data":[ … ]}`.

Real response excerpt (`sort=asc`, comic):

```json
{"isLastRead":null,"data":[
 {"isPaid":false,"isViewed":false,"book_chapter_ID":"6d7mRYPMYX1L0w1yxe5Z",
  "book_chapter_title":"ตอนที่ 1","book_chapter_price":"0",
  "book_chapter_comment_count":0,"book_chapter_publish":"1 ปีที่แล้ว"}, …]}
```

| Field | JSON path | Sample |
|---|---|---|
| chapter ID | `book_chapter_ID` | `6d7mRYPMYX1L0w1yxe5Z` |
| title | `book_chapter_title` | `ตอนที่ 16` |
| publish date | `book_chapter_publish` — **pre-formatted Thai relative string** | `4 ชั่วโมงที่แล้ว` |
| **free vs locked** | **`book_chapter_price`** (string number) — `"0"` free, `>0` coin price | `"0"` / `"1"` |
| purchased | `isPaid` (true only if logged in and bought) | `false` |
| read | `isViewed` | `false` |
| comments | `book_chapter_comment_count` | `0` |

Chapter URL: **`/comic/chapter/<book_chapter_ID>`** / `/novel/chapter/<book_chapter_ID>`.

**Free-vs-locked marker — verified real examples** (series
`D41g7aRnbdkXzjK25wxY`, 1412 chapters, rating NC):
- FREE: `{"book_chapter_ID":"vlgP3Zm7wkML37EKqaw0","book_chapter_title":"ตอนที่ 1 …","book_chapter_price":"0","isPaid":false}`
- LOCKED: `{"book_chapter_ID":"ELpDnxJBqYw96BVkzr59","book_chapter_title":"ตอนที่ 51 …","book_chapter_price":"1","isPaid":false}`

UI confirmation (detail chunk): row renders coin icon
`/images/icon-read-coin.svg` + price only when `book_chapter_price > 0`; if
`isPaid` shows `ซื้อแล้ว` ("already bought"); price ≤ 0 renders nothing.
Reader gate (same logic): `content_details.chapter_price > 0` and
`isUser?.paid !== true` → locked paywall component; else content.

There is also a reader-modal list `GET /reader/book/getListChapters?book_type=&book_ID=&page=N&sort=asc`
(50/page) — same fields, useful for a flat chapter picker.
`POST /reader/book/getListChaptersPay {book_type,book_ID}` exists but returns
**401 Unauthorized** anonymously — do not use.

## 8. Reader (comic)

URL: `/comic/chapter/<chapter_ID>`; the chapter payload is **server-rendered
into the RSC flight data** of that HTML (`self.__next_f.push`). No content API.

Flight excerpt (trimmed):

```
6a:I[97714,[...],""]
66:["$","div",null,{...,"isBookType":"comic","isChapterID":"6d7mRYPMYX1L0w1yxe5Z",
 "data":{"content_details":{"book_type":"comic","book_ID":"3E8jmDbO0KpexZwR5qpa",
  "book_subject":"...","book_cover":{...},"writer_username":"...","writer_name":"...",
  "chapter_ID":"6d7mRYPMYX1L0w1yxe5Z","chapter_title":"ตอนที่ 1","chapter_price":0,
  "chapter_note":"^ ^","chapter_publish":true,
  "next_chapter":"amA9B8ZwljO6Lp0bqW46","prev_chapter":null},
 "isUser":null,
 "chapter_content":[
   {"fileId":"4_z...","fileName":"comics-content/2025/1/3/uxnaouelwa2xkapi.ija3gx3y8az5kmte"},
   {"fileId":"4_z...","fileName":"comics-content/2025/1/3/wtungzw8jbs7zbm4.9lra4wmsc6ch87xo"}, …]}}
```

- 14 entries in this free chapter (count == page count). Array order = page order.
- **Image URL = `https://image.readrealm.co/` + `fileName`** (absolute path, no
  query string, **no token / no signature / no expiry**).
- `fileName` has **no file extension** (`comics-content/2025/1/3/<rand>.<rand>`).

Referer test (real page image):

| Request | Status | Content-Type | Size |
|---|---|---|---|
| no Referer | **200** | `application/octet-stream` | 698,939 B |
| `Referer: https://readrealm.co/` | **200** | `application/octet-stream` | 698,939 B |

→ **No Referer required.** The CDN serves bytes as `application/octet-stream`
because the object has no extension — a client must sniff/decode by content
(Flutter `Image.memory`/`Image.network` decodes fine). Cover images
(`…cover/….webp`) return `image/webp`.

Extraction for an adapter: GET the chapter HTML, unescape the flight chunks,
find the `"data":{…}` object containing `"chapter_content":[`, JSON-decode that
object, then map `chapter_content[].fileName`. (The site itself fetches each
image with plain `fetch()` and no headers.)

## 9. Novels

URL: `/novel/chapter/<chapter_ID>`. Text is delivered exactly like comic content
— in the RSC flight payload, but as an **HTML string reference**:

```
"data":{"content_details":{…,"chapter_ID":"b9ky13JezVVjZeVm850g",
        "chapter_title":"ตอนที่ 1 …","chapter_price":0,"next_chapter":"…","prev_chapter":null},
        "isUser":null,"chapter_content":"$6b"}
```

`"$6b"` is a flight row reference; the text is in row `6b` of the same payload:

```
6b:T4a08,<p>"ฉัน... ข้ามมิติมาเหรอเนี่ย? ..."</p><p>เหยียนฮวาจ้องมองร่างกาย...</p><p>...</p>
```

- Format: HTML, paragraphs only (`<p>…</p>`), no images in the sample.
- `T<hexlen>,` is the flight text-row prefix (hex byte length); strip it.
- Rendering: `dangerouslySetInnerHTML` with sanitize — the app should strip
  HTML tags to plain text (paragraph-break on `</p>`).
- Reader gate identical: `chapter_price > 0` → paywall.

## 10. Dates

| Where | Field / text | Format | Meaning |
|---|---|---|---|
| `getComicsUpdate` / `getNovelsUpdate` | `book_chapter_last_publish` | `2026-12-02T22:49:02.424Z` | ISO-8601 UTC, parse directly |
| `getBookHomePage` | `book_chapter_last_update` | `2026-12-02T22:49:02.424Z` | ISO-8601 UTC |
| chapter list (`getListChaptersSectionPage`) | `book_chapter_publish` | **pre-formatted Thai relative**: `4 ชั่วโมงที่แล้ว` (4 hours ago), `15 วันที่แล้ว` (15 days ago), `1 ปีที่แล้ว` (1 year ago), `2 วันที่แล้ว` | NOT a date — server-computed relative label, no absolute timestamp available |
| carousel card badge | computed | `book_chapter_last_update` within last 24 h → "อัปเดต" badge | |
| search cards | — | **no date field at all** | |

Practical implication: for the feed, take ordering from the server (sort=update)
and get exact timestamps only for the newest 30/40 items via the update
endpoints; the chapter list only yields relative Thai labels.

## 11. Gaps / risks / open questions

- **Chapter content has no JSON API** — it lives only in the server-rendered
  flight data of the chapter HTML page. An adapter must parse RSC payload text
  (fragile if the site changes framework version). Verified on one free comic
  chapter and one free novel chapter.
- The paginated latest feed (`getSearchBook&searchSort=update`) has **no
  timestamp or last-chapter fields** on its cards; only the fixed 30/40-item
  update endpoints do. If the app needs timestamps on every feed page, it must
  accept missing ones beyond the first window.
- `book_comic_type` enum only partially observed (`manhua`); `manga`/`manhwa`
  inferred, not verified.
- `book_content_type` other values (e.g. `original`) not observed; all sampled
  items were `translate`.
- Category filter matches main **or** secondary; category id 0 ("รักโรแมนติก")
  vs "unset" ambiguity in the detail UI code (`if(0===t) return t`) —
  treat `"0"` as the romance category in listings, but note the detail-page
  helper returns 0 (falsy) for it.
- `getComicsUpdate` ignores pagination (fixed 30) — no way to page that endpoint.
- `getListChaptersSectionPage` `start_index=0` errors; use 1-based chapter
  ordinals (50 per call).
- `POST /reader/book/getListChaptersPay` requires login (401 anonymously).
- Adult content is present (`book_rating:"NC"`); the app must filter it by
  default. Sampling showed NC titles are mixed into the normal update feed
  (2 of 40 novels), i.e. the feed is NOT adult-filtered server-side.
- No rate limiting observed, but keep requests ~1 s apart.
- `book_lc_data.status` = `"UNLIC"` on everything sampled (probably a
  licensing flag); ignore.
- `book_chapter_count` can lag between endpoints for the same series (search
  card said 14, detail/update said 16); the authoritative count is the detail
  page + chapter-list length.

## 12. Captures

| File | What |
|---|---|
| `home.html` | earlier capture of `https://readrealm.co/comics` (landing) |
| `search.html` | `/search?searchType=comic&searchSort=update` HTML shell |
| `novels.html` | `/novels` landing HTML |
| `detail_comic.html` | `/comic/3E8jmDbO0KpexZwR5qpa` HTML shell |
| `detail_novel.html` | `/novel/kAQapdyO69lZzXZNwE6o` HTML shell |
| `reader_comic.html` | `/comic/chapter/6d7mRYPMYX1L0w1yxe5Z` — contains full flight chapter payload |
| `reader_novel.html` | `/novel/chapter/b9ky13JezVVjZeVm850g` — contains full flight chapter payload |
| `manual.html` | `/manual` (usage guide; coin system TOC) |
| `sitemap.xml` | `/sitemap.xml` (static pages only) |
| `flight.txt` | unescaped flight data of `home.html` |
| `novels_flight.txt` | unescaped flight data of `novels.html` |
| `reader_comic_flight.txt` | unescaped flight data of `reader_comic.html` (chapter content) |
| `reader_novel_flight.txt` | unescaped flight data of `reader_novel.html` (chapter text row 6b) |
| `search_page_pretty.txt` | de-minified search page chunk (params, category/rating/sort enums) |
| `extract_flight.py` | helper: unescape `self.__next_f.push` chunks (offline) |
| `webpack.js`, `main_app.js` | Next.js runtime chunks |
| `comics_page.js`, `novels_page.js`, `search_page.js` | page chunks (endpoint URLs) |
| `c8326.js`, `c413.js`, `504-*.js`, `2721-*.js`, `4848-*.js`, `2753-*.js`, `8553-*.js`, `8691-*.js`, `3587-*.js`, `8280-*.js`, `870fdd6f-*.js` | shared chunks; `8280` = card components (`BookCoverItem*`, category/status badges) |
| `detail_comic_page.js`, `detail_novel_page.js`, `177-*.js`, `3544-*.js`, `6804-*.js` | detail-page chunks; `3544` = detail + chapter list + paywall logic + category array |
| `6111-*.js`, `842-*.js`, `7555-*.js`, `3433-*.js` | reader chunks; `3433` = `ContentComic`/`ContentNovel`, `ComicLoadImg` (image URL), free/locked gate |
| `api_comics_update.json` | `getComicsUpdate` — 30 comics, full fields incl. timestamps |
| `api_novels_update.json` | `getNovelsUpdate` — 40 novels (includes 2× `NC`) |
| `api_search_comic_update.json`, `api_search_a.json`, `api_search_%E0%B8%81.json` | failed 500 probes (missing `page`) |
| `s_comic.json` | `getSearchBook` comic update page 1 (20) |
| `s_novel.json` | `getSearchBook` novel update page 1 (20) |
| `s_page2.json` | comic update page 2 |
| `s_text_a.json`, `s_text_thai.json`, `s_tag.json` | text/tag search samples |
| `s_ended.json` | `searchStatus=ended` (all `book_status:true`) |
| `s_pop.json` | `searchSort=popular` (views desc) |
| `s_cat3.json` | `searchCategory=3` (main-or-secondary match proof) |
| `home_comic.json`, `home_novel.json` | `getBookHomePage` detail payloads |
| `c1.json`, `c2b.json`, `c4.json` | chapter lists (comic asc 16, novel asc 50, comic desc 16) |
| `chap_comic_asc.json`, `chap_comic_desc.json`, `c3.json` | 500 probes (bad sort / missing sort / start_index=0) |
| `chap_nc_p1.json`, `chap_nc_p20.json`, `chap_nc_p29.json` | adult novel chapter pages (free + coin examples) |
| `chap_novel_si51.json` | proof `start_index` = chapter ordinal |
| `paylist_novel.json` | 401 Unauthorized from `getListChaptersPay` |
| `t1.json`, `t2.json`, `t3.json` | search param probes (`page` required; update page ignored) |
| `search_snip.txt`, `detail_api_snip.txt`, `reader_api_snip.txt`, `content_use.txt`, `card_snip.txt`, `comic_flight_seg.txt`, `novel_flight_seg.txt`, `home_shape.txt`, `chap_shape.txt`, `novels_shape.txt`, `search_card_shape.txt`, `api_shape.txt`, `manual_text.txt` | analysis excerpts used for this report |
