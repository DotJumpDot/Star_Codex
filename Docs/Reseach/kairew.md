# Kairew — source research report

Site: https://kairew.com/  ·  Captured 2026-12-03  ·  Research only, read-only.

## 1. Summary

- **Platform:** Laravel backend + **Inertia.js SPA** (Vue 3 + Vuetify 3, Vite build).
  Every HTML page is a thin shell: the real data is in
  `<div id="app" data-page="{HTML-entity-encoded JSON}">` and all content is
  loaded from plain JSON endpoints. `useEncryptedData` and
  `devtools-protection` chunks are **decoys / anti-copy UI**: the
  `useEncryptedData` module is a stub (`isDataEncrypted:()=>!1`), no payload is
  encrypted. `devtools-protection` is client-side only (right-click/F12/keys
  blocking plus a `debugger`-statement trap loop); it has no effect on HTTP.
- **Protection:** Cloudflare in front, but plain `curl` with a desktop UA gets
  200 on HTML and JSON. Only the **image host** enforces extra rules
  (§8). No login needed for catalog, search, detail, chapter lists.
- **Verdict: MEDIUM.** Catalog/search/detail/chapter-list are trivial JSON
  (GET, totally anonymous). Two real costs: (a) chapter **page images** need a
  session cookie pair obtained by loading the reader page + a `Referer`
  header; (b) the newest-first feed has **no timestamp field** and its tie
  order is unstable between requests (use the `snapshot` token for paging).
  The plain (no-special) feed is not chronological at all (order appears
  editorial/random) — do not use it as the "latest" feed.
- Catalog size: **8,670 books** with `eighteen_mode=true` (4,052 with
  `false`). Types are only `cartoon` and `novel`.

### Working CSRF recipe for the POST API (verified)

```bash
UA="Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36"
curl -sS -L --compressed -A "$UA" -c jar.txt -o home.html https://kairew.com/
# csrf_token = props.csrf_token inside the data-page JSON of home.html
# XSRF-TOKEN cookie must be URL-DECODED before use as a header
curl -sS --compressed -A "$UA" -b jar.txt \
  -H "Accept: application/json, text/plain, */*" \
  -H "Content-Type: application/json" \
  -H "X-Requested-With: XMLHttpRequest" \
  -H "X-CSRF-TOKEN: $CSRF" -H "X-XSRF-TOKEN: $XSRF_DECODED" \
  -H "Referer: https://kairew.com/" -H "Origin: https://kairew.com" \
  --data-raw '{"scope":"home","phase":"critical","eighteen_mode":true}' \
  https://kairew.com/api/home-data
```

- Without any CSRF header: **HTTP 419 `{"message":"CSRF token mismatch."}`**
  (both with cookies and without).
- Required: session cookie from `GET /` **plus** a CSRF header. The site sends
  both `X-CSRF-TOKEN` (props value) and `X-XSRF-TOKEN` (decoded cookie); the
  props value is stable for the whole session.
- **All GET APIs need no cookies, no CSRF, no referer** — verified
  `GET /api/search/books/all` and `GET /api/books/{id}/episodes` with an
  empty cookie jar → 200.
- `POST .../renew-image-token` returns **204 No Content** (same CSRF rules).

## 2. Catalog & categories

URLs: `GET /manga` (landing, Inertia component `Landing`, `props.type="cartoon"`),
`GET /novel` (same component, `type="novel"`), `GET /search` (component
`Member/Search`, browse UI). The landing pages only render rankings (10 items);
the full catalog is the search API.

**Book types (`entity=book`)** — only two:

| type | meaning | URL segment |
|---|---|---|
| `cartoon` | comics (manga/manhwa/manhua, translated or original) | `/cartoon/...` |
| `novel` | prose novels (translated, fanfic, original) | `/novel/...` |

`entity=writer` is a separate result kind (author search), not a book type.

**Categories** (`category.id` / `category.value`, 8 total, each tied to a type):

| id | book_type | value |
|---|---|---|
| 1 | cartoon | การ์ตูนแปลไทย (translated comics) |
| 8 | cartoon | Original |
| 17 | cartoon | แฟนตาซี (fantasy) |
| 18 | cartoon | การ์ตูนแต่งเอง (self-published comics) |
| 4 | novel | นิยายแปลไทย (translated novels) |
| 7 | novel | แฟนฟิค (fanfic) |
| 13 | novel | Original |
| 19 | novel | นิยายแต่งเอง (self-published novels) |

**Site "sections"** (`special_list`, 16 values) — usable as
`filter_special_list[]=<value>`:
`hit`, `new` (มาใหม่), `weekly`, `book_super_user` (PDF), `continue_read`,
`update` (พึ่งอัปเดต = just updated), `cartoon_18`, `novel_18`,
`top_cartoon_sale`, `top_cartoon_read`, `top_novel_sale`, `top_novel_read`,
`cartoon_alltime`, `novel_alltime`, `cartoon_sale_7d`, `novel_sale_7d`.

**Adult mode:** `eighteen_mode=true|false` on every request. `false` drops the
adult catalog server-side (8,670 → 4,052 books, zero `is_age_18_plus` items on
page 1). Send `true` to receive everything; the app can split 18+ locally.

**`POST /api/home-data`** (home page): body
`{"scope":"home","phase":"critical","eighteen_mode":true}` then the same with
`"phase":"secondary"`; `landing_cartoon` / `landing_novel` for `/manga` /
`/novel`. Returns fixed buckets of 10 items, **no pagination** — not the feed
to use. Observed keys: `cartoon_new`, `update`, `book_hit.{action,drama,fantasy,romance,yaoi}`
(critical); `novel`, `book_super_user`, `top_{cartoon,novel}[_sale]`,
`top_*_sale_7d/_30d`, `cartoon_18`, `novel_18`, `writer_list`, `top_webboard`,
`webboard_list`, `continue_read` (secondary). Response wrapper:
`{"status":true,"data":{...}}`.

## 3. Feed (latest updates)

The real paginated feed is the search endpoint with the `update` special:

```
GET https://kairew.com/api/search/books/all?entity=book&page=1&per_page=28
    &eighteen_mode=true&filter_special_list[]=update
```

- Response wrapper: `{"success":true,"data":{entity,items,filters,page,per_page,total,has_more,snapshot}}`.
- `total` = 8,645 for the update feed (vs 8,670 for the whole catalog);
  `has_more:true`; `per_page` accepted (28 default in the site JS, 10 tested OK).
- **Pagination:** offset paging with an opaque `snapshot` (sha1-looking hex,
  e.g. `43561581ba82cfe63249a0eb413ec1aa89b5496a`). Send it back as
  `&snapshot=...` for page ≥ 2; page 2 with the snapshot had **zero overlap**
  with page 1. If the snapshot expires the API returns **409** with
  `{"code":"SNAPSHOT_EXPIRED"}` → restart from page 1 (the site then passes
  `seen_ids=<csv of ids>`).
- **Order:** the site's "just updated" order. There is **no timestamp in the
  card**. Identical repeated requests returned the same item set in a
  *slightly different order* (ties are unstable); the `snapshot` freezes the
  order for pagination. This is the only newest-first source the site exposes;
  the plain (no-special) feed is not ordered by update at all and is also
  unstable between requests.
- No `sort` parameter exists in the client query builder.

Card excerpt (trimmed):

```json
{"id":5341,"type":"cartoon","name":"เทมเมอร์สุดแกร่งหวนคืนจากต่างโลก…",
 "excerpt":"วาตารุกับรูมิกลับจากต่างโลก…","tags":[2,24,35,37,38,53,52],
 "book_status":"ongoing","is_age_18_plus":false,"share_episode_count":10,
 "view_count":2094,"like_count":15,
 "category":{"id":1,"value":"การ์ตูนแปลไทย"},
 "image":{"path":"https://image5.kairew.com/uploads/book_cover/5341@6a3937b233416.png?v=2026-02"},
 "original":{"name_url":"tamer-returns-from-another-world-with-pet"},
 "writer":{"id":3725,"username":"JustJangMaPlae","name":"justjang maplae",
           "writer_level":{"sort_order":1,"name":"สีขาว (Ash White)","color":"#D1D5DB","image":null}}}
```

| field | path | sample / meaning |
|---|---|---|
| id | `id` | 5341 |
| type | `type` | `cartoon` \| `novel` |
| title | `name` | Thai (often + English after `\|`) |
| description | `excerpt` | short blurb |
| tags | `tags` | array of integer tag ids (dictionary §5) |
| status | `book_status` | `ongoing` \| `finish` |
| adult | `is_age_18_plus` | bool (the 18+ marker) |
| episode count | `share_episode_count` | **total published episodes**, not free count (24 = 24 eps; 4 = 4 eps) |
| views / likes | `view_count` / `like_count` | int |
| category | `category.{id,value}` | table §2 |
| cover | `image.path` | absolute `https://image5.kairew.com/...` (+`?v=YYYY-MM`) |
| slug source | `original.name_url` | e.g. `tamer-returns-from-another-world-with-pet` |
| writer | `writer.{id,username,name}` | username used in the detail URL |
| date | — | **none exposed** |

## 4. Search

```
GET https://kairew.com/api/search/books/all
    ?entity=book&q=<text>&page=1&per_page=28&eighteen_mode=true
    [&filter_book_type[]=cartoon&filter_book_type[]=novel]
    [&filter_category[]=<id>] [&filter_tag[]=<id>]
    [&filter_book_status[]=ongoing|finish]
    [&filter_special_list[]=<special>] [&snapshot=<hex>] [&seen_ids=1,2,3]
```

- Anonymous GET, no cookies needed (verified 200 with an empty jar).
- `q` is a plain name substring match; `q=Ultimate` → 16 hits,
  `q=Prodigy` → 6; `q=one piece` → 0 (title absent). Same card shape as the
  feed — **yes**, identical item objects.
- Array params use Laravel/axios `filter_x[]=v` syntax.
- Response `data` also carries `filters` — the full dictionary (§5) — so the
  app gets tags/categories from the first search call.
- `entity=writer` returns author results (`data.items` = writer objects,
  `data.entity="writer"`), not needed for the book feed.
- The site's human URL is `/search?q=&type=&category=&tag=&book_status=&special=`
  (params mapped 1:1 to the API filters).

## 5. Genres

Genre dictionary = `data.filters.tag_list` in any search response (46 tags,
each `{id, value, book_type}`), plus `category_list` (§2) and
`book_status_list` (`ongoing`=ยังไม่จบ, `finish`=จบแล้ว).

Browse by genre: `filter_tag[]=<tag id>` (optionally `+ filter_book_type[]`).
Full tag list (id / book_type / name):

```
2 cartoon Action            5 novel โรแมนติก        6 novel ดราม่า
12 cartoon Drama           16 novel แฟนตาซี        20 cartoon การ์ตูนฮิต
23 cartoon ย้อนยุค (มูริม)   24 cartoon Fantasy       25 cartoon Romance
26 cartoon ย้อนเวลา         27 cartoon แก้แค้น        28 cartoon 18+
29 cartoon NC (มีฉากผู้ใหญ่) 31 cartoon Comedy        33 cartoon ระทึกขวัญ
34 cartoon ฮาเร็ม           35 cartoon ต่างโลก (Isekai) 36 cartoon ยาโอย (Yaoi)
37 cartoon ผจญภัย           38 cartoon ระบบ          39 novel ย้อนยุค
40 novel โรแมนซ์           41 novel ยาโอย (Yaoi)    42 novel 18+
43 novel เกิดใหม่           44 novel ระบบ           45 novel ต่างโลก
46 cartoon ประวัติศาสตร์     47 cartoon วัยผู้ใหญ่ (Mature)
48 cartoon วัยทำงาน (Josei)  49 cartoon ฉากล่อแหลม (Smut)
51 cartoon สาวน้อย (shoujo)  52 cartoon Shounen       53 cartoon เหนือธรรมชาติ (Supernatural)
54 cartoon Sports           55 cartoon ศิลปะการต่อสู้ (Martial Arts)  56 cartoon สยองขวัญ (Horror)
57 cartoon เร้นลับ (Mystery)  58 cartoon School Life   59 cartoon Seinen
61 cartoon Tragedy          62 cartoon physiological 64 cartoon Sci-fi
65 cartoon Yaoi             66 cartoon Adult         67 cartoon Smut
```

**Yaoi detection:** cartoon tags `36`, `65`; novel tag `41`.
**Adult detection:** `is_age_18_plus` bool OR cartoon tags
`28/29/47/49/66/67`, novel tag `42`.

## 6. Detail page

Pattern: `GET /{type}/{writer_username}/{id}-{slug}` (e.g.
`/cartoon/unknownprince/10283-kanako`). The **id resolves the book** — a wrong
username and wrong slug both still return the page (tested
`/cartoon/whatever/10283-x` → `Member/Book/Index`, book id 10283). Canonical
URL is available as `meta.url` on the reader page and can be rebuilt from the
card (`slugify(original.name_url ?? name)`).

All data is in the Inertia `props.book_data` (no API call needed):

```json
{"id":10283,"type":"cartoon","name":"…","original_id":10301,"category_id":1,
 "excerpt":"…","description":"long text","price":0,"share_episode_count":4,
 "view_count":39,"like_count":1,"comment_count":0,"rating":null,
 "category":{"id":1,"value":"การ์ตูนแปลไทย"},
 "image":{"path":"https://image5.kairew.com/uploads/book_cover/10283@…jpg?v=2026-02"},
 "original":{"id":10301,"name":"…","name_url":"unknownprince-056"},
 "writer":{"id":11590,"username":"unknownprince","name":"…",
           "image_profile":"…","writer_level":{…}},
 "main_tag_id":28,
 "tag_list":[{"id":28,"value":"18+"},{"id":29,"value":"NC (มีฉากผู้ใหญ่)"},…],
 "episodes":[{episode objects…}]}
```

| field | path | notes |
|---|---|---|
| title | `book_data.name` | |
| alt title | `book_data.original.name` | original-language/alt name |
| description | `book_data.description` (also `excerpt`) | |
| tags (names!) | `book_data.tag_list[].{id,value}` | full names, unlike cards |
| primary tag | `book_data.main_tag_id` | |
| type | `book_data.type` | cartoon/novel |
| status | via card/`book_status` on cards; detail object has no `book_status` — use the card or the listing | |
| cover | `book_data.image.path` | |
| category | `book_data.category` | |
| writer | `book_data.writer.{username,name,id}` | |
| episodes | `book_data.episodes` | embedded; for large novels use the API (§7) |

## 7. Chapters

Endpoint: `GET /api/books/{book_id}/episodes?page=N` (anonymous, plain JSON
**array**, no wrapper). **50 per page, ascending (oldest first)** — page 1 of
the 170-episode novel 2252 was chapters 1–50. Loop until fewer than 50 items.
The detail page also embeds `book_data.episodes` (all 4 for the tested small
book; completeness for large books unverified — use the paged API).

Episode object:

```json
{"id":234629,"book_id":6635,"name":"00","status":null,
 "price_type":"free","price":0,
 "image_cover":"https://image5.kairew.com/uploads/book_cover/6635@….jpg?v=2026-02",
 "share_datetime":"2026-08-15 20:30:41",
 "created_at":"2026-08-15T13:30:41.000000Z",
 "view_count":62,"like_count":0,"comment_count":0,"is_in_bookshelf":false}
```

**Free vs coin-locked marker = `price_type`:**

| price_type | meaning | real example (book 6635) |
|---|---|---|
| `free` | readable anonymously, `price:0` | id 234629 `"name":"00"`, `price_type:"free"` |
| `follow` | paid / unlock-by-follow, **not free** | id 238035 `"name":"05"`, `price_type:"follow"`, `price:1.8` |
| `buy` | coin-purchase, **not free** | id 268518 `"name":"13"`, `price_type:"buy"`, `price:1.8` |

Book 6635 pattern: eps 00–04 `free`, 05–12 `follow`, 13–23 `buy`.
Novel 2252 page 1: 44 `free`, 6 `buy`. Only `price_type === "free"` is safe to
show; `price` is an int or decimal (`0`, `2`, `1.8`) — parse defensively.
`status` was `null` on every observed episode (unused/hidden flag).

`share_episode_count` on cards = total episodes published (verified 24↔24 and
4↔4), **not** the number of free episodes.

`GET /api/books/{book}/search-episode` exists (chapter search) but was not
tested — the full list can be filtered client-side.

## 8. Reader (comic)

URL: `GET /{type}/book/{book_id}/read/{episode_id}` (no writer/slug), e.g.
`/cartoon/book/6635/read/234629`. All data is in Inertia `props.episode`
(component `Member/Book/Read`):

```json
"episode":{"id":234629,"book_id":6635,"name":"00","ep_number":1,
 "message_to_reader":null,"content":null,"price_type":"free","price":"0.00",
 "share_type":"share","share_datetime":"2026-08-15 20:30:41",
 "image_cover":"…","view_count":62,"like_count":0,"comment_count":0,
 "created_at":"2026-08-15 20:30:41","comments":[],
 "episode_image":[
   {"id":4100824,"episode_id":234629,"space_id":4284085,"order":1,
    "space":{"id":4284085,"path":"https://image5.kairew.com/uploads/episode/234629/4284085@6a806a02058ef.webp"}},
   …7 entries…]}
```

- Page images: `props.episode.episode_image[]`, ordered by `order`, URL in
  `space.path` — absolute, host **`image5.kairew.com`**, no query token and no
  signature (`…/uploads/episode/{episode_id}/{space_id}@{contenthash}.webp`).
- **Locked chapters:** the reader page returns component **`Member/Login`**
  (HTTP 200, no `episode` prop) for both `follow` and `buy` episodes when
  anonymous. That is the reader-level lock signal.
- **`renew-image-token`:** `POST /{type}/book/{book_id}/read/{episode_id}/renew-image-token`
  → **204**. The client calls it (body `null`, 10 s timeout) only when an image
  `<img>` fails to load, then retries the same URL 1 s later (`max_retries:1`).
  The image URL never changes; the endpoint only refreshes the session-side
  grant. CSRF is required (same POST rules as §1).

### Image-host access matrix (host `image5.kairew.com`, episode image)

| request | result |
|---|---|
| no cookies, no Referer | **403** Cloudflare "Attention Required!" HTML |
| Referer only | **403** `text/plain` `Forbidden` (app-level) |
| cookies from `GET /` only, + Referer | **403** `Forbidden` |
| **session + XSRF cookies + Referer** | **200** `image/webp` 165,602 B |
| cookies, **no Referer** | **403** Cloudflare |
| only `kairew_session` (or only `XSRF-TOKEN`) + Referer | **403** `Forbidden` |

**Conclusion:** episode images need (1) the cookie pair from the same session,
(2) a `Referer` header (any `https://kairew.com/...` or even the image host
itself — the value is not validated against the page), and (3) a session grant
that is created by **loading the reader page**: a fresh jar from `GET /` alone
still gets 403 on the image. The adapter flow must be: GET reader page →
parse `space.path` → download each image with the same cookie jar and
`Referer: https://kairew.com/`.

### Covers

- `image5.kairew.com` covers need **only `Referer`** (no cookies): 200
  `image/jpeg` with Referer, 403 Cloudflare without.
- Cleaner fallback, no headers at all:
  `https://kairew.com/image-proxy/book_cover/{filename}` (strip the
  `?v=YYYY-MM` query) → 200 `image/jpeg`. Generic proxies exist:
  `image-proxy/{path}`, `image-proxy/site_data/{folder}/{filename}`.
  (The generic proxy was **not** tested on episode images — deliberately, to
  avoid probing an access-control boundary.)

## 9. Novels

- `type` value = **`novel`**; reader URL `/novel/book/{book_id}/read/{episode_id}`.
- Chapter list: same `GET /api/books/{book}/episodes` (50/page). `price_type`
  works the same (`free` / `buy`; `follow` may appear).
- Chapter text is delivered **inside the Inertia page**:
  `props.episode.content` = raw HTML string; `episode_image` is empty for
  novels. `content` can be large (302 KB for one chapter; the page was 618 KB
  with inline base64 images).
- Structure: `<p dir="ltr">…</p>` paragraphs, occasional `<strong>`, `<br>`,
  `&nbsp;`, and inline `<img src="data:image/jpeg;base64,…">` decorations.
  Excerpt (text elided):

```html
<p dir="ltr"><img src="data:image/jpeg;base64,/9j/4AAQSkZJRg…"></p>
<p dir="ltr">…paragraph text…</p>
<p><strong>&nbsp;</strong></p>
<p dir="ltr">…paragraph text…</p>
<p><strong><br><br></strong></p>
<p>&nbsp;</p>
```

The app must strip HTML (and probably drop `data:` images) to get plain text.
`message_to_reader` is `null` on observed chapters.

## 10. Dates

- No date is shown or returned on feed/search cards — the only ordering
  signal is the item order (§3).
- Episode objects carry two timestamps:
  - `share_datetime`: `"YYYY-MM-DD HH:MM:SS"` — **Thai local time (UTC+7)**,
    no zone marker. This is the publish/share date.
  - `created_at`: ISO-8601 UTC, `"2026-08-15T13:30:41.000000Z"`.
  - They usually differ by the +7 h offset (`2026-08-15 20:30:41` ↔
    `2026-08-15T13:30:41Z`), but can differ by months when an episode was
    scheduled/re-shared (74577: `share_datetime 2026-07-02`, `created_at
    2026-03-08`). Use `share_datetime` for display, treating it as UTC+7.
- No relative labels (`x นาทีที่แล้ว`) exist on the saved pages; the "new"
  signal is the site's own `new`/`update` sections.

## 11. Gaps / risks / open questions

1. **Newest-first order is not strictly timestamped and tie order is
   unstable** between identical requests. Use `filter_special_list[]=update`
   and always pass the returned `snapshot` for pages ≥ 2 (page 1 order is
   frozen by the snapshot it returns). Do not merge pages fetched without a
   snapshot.
2. **No per-card update timestamp**, so the app cannot display "updated X ago"
   for this source; only the site order is available.
3. `per_page` was tested at 10 and 28; the upper bound was not probed (site
   default 28). Episode pages appear fixed at 50 (no `per_page` tested).
4. `snapshot` lifetime unknown; the client code handles **409
   `SNAPSHOT_EXPIRED`** by restarting pagination, so the adapter should do the
   same.
5. Episode-image access depends on a session grant created by the reader page
   GET; the exact expiry is unknown (the `renew-image-token` fallback exists
   for that). Keep one cookie jar per source session and re-GET the reader
   page if images start 403-ing.
6. `/api/books/{book}/search-episode` and the `comments` array were not
   probed (not needed for the adapter).
7. `price_type` may have more values than `free/follow/buy`; treat anything
   not `free` as locked.
8. Only `cartoon` and `novel` types were observed; `writer` is an entity, not
   a book type.
9. `book_data.episodes` on the detail page is complete for small books; for
   large novels always use the paged API.
10. Anti-scraping: images are drawn to `<canvas>` and right-click/devtools are
    blocked client-side. Plain HTTP works; no need to emulate the canvas.

## 12. Captures

All under `C:\Users\jamej\AppData\Local\Temp\sc-probe\kairew\`:

| file | what |
|---|---|
| `home.html`, `home2.html` | `GET /` Inertia shell (Welcome) |
| `jar.txt`, `jar_fresh.txt`, `jar_sess.txt`, `jar_xsrf.txt`, `xsrf_decoded.txt` | cookie jars / decoded XSRF token |
| `routes.txt` | all 317 Ziggy routes (text) |
| `home_critical.json`, `home_secondary.json` | `POST /api/home-data` responses (home, phases) |
| `landing_landing_cartoon.json`, `landing_landing_novel.json` | landing scopes |
| `landing_manga.html`, `landing_novel.html`, `search.html` | `/manga`, `/novel`, `/search` shells |
| `search_all_p1.json`, `search_all_p2.json` | search API page 1 + page 2 with snapshot |
| `search_update_p1.json`, `s_update_repeat.json`, `s_update_cartoon.json`, `s_update_p2.json` | `update` feed, repeat, type filter, page 2 |
| `s_nsfw_off.json`, `s_18.json`, `s_nocookie.json` | `eighteen_mode=false`, `cartoon_18`, no-cookie test |
| `s_q.json`, `s_q_Ultimate.json`, `s_q_Prodigy.json` | search `q` tests |
| `search_filters.json` | complete filters dictionary (tags/categories/status/special) |
| `book_10283.html`, `book_data_10283.txt` | detail page + extracted `book_data` |
| `book_wrongslug.html` | wrong-user/wrong-slug detail test |
| `episodes_6635.json`, `episodes_10283.json`, `episodes_novel_2252.json`, `episodes_nocookie.json` | episode lists (free/mixed/novel/no-cookie) |
| `read_free.html`, `read_novel.html` | free comic reader + novel reader |
| `read_locked_413340.html`, `read_locked_413341.html` | locked (`follow`, `buy`) → `Member/Login` |
| `js/` | downloaded Vite chunks: `app`, `Welcome`, `Landing-Bc-OktRJ.js`, `Search-DHnSUo_n.js`, `Read-6HgQuS5c.js`, `useImageTokenRenewal-JYGYWeTF.js`, `useEncryptedData-b-AU5Och.js`, `devtools-protection-D3AvVGaI.js`, others |
| `search_chunk_slice.txt` | excerpt of the Search chunk (query builder) |
