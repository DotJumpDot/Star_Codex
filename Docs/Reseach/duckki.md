# duckki.net — source research report

Research date: 2026-12-03. Read-only browser session (desktop Chrome). Site
passed Cloudflare in a real browser; curl gets `403 Attention Required! |
Cloudflare` on `duckki.net` and on `cdn.duckki.net`.

## 1. Summary

- **Platform:** Nuxt 3 (Vue) + Pinia; a public JSON API under
  `/api/frontend/project/…`. Same engine family as pengi.co, different host and
  catalog.
- **Base URL:** `https://duckki.net`.
- **Protection:** Cloudflare WAF. curl → 403 (`Attention Required!`), browser →
  normal page. Image host `cdn.duckki.net` is also WAF-blocked for curl.
- **Verdict: MEDIUM.** Simple public JSON API and HTML reader, but Cloudflare
  covers both the API and the image host, so the app's WAF ladder is required.

## 2. Catalog & categories

Two catalog pages:

| Catalog | Page | API `type` | item `type` values |
|---|---|---|---|
| Comics | `/comics` | `comic` | `manhwa` (dominant), `manhua`, `manga` |
| Novels | `/novels` | `novel` | `novel` |

- No `/comics-original` or `/novels-original` in the navigation (unlike
  pengi.co); no `*_original` type observed.
- **No audience split:** the catalogue request has no `audience` field and
  returns NSFW titles by default (11/15 `nsfw` on page 1 of `/comics`). The
  `nsfw` request field exists and `"nsfw":"general"` filters to SFW rows
  (verified: 15/15 general). `nsfw:null` = everything.
- Adult titles are marked per row with `nsfw` (`"general"` | `"nsfw"`), plus
  explicit genre slugs.

## 3. Feed (latest updates)

- **Endpoint:** `POST https://duckki.net/api/frontend/project/search`
  body `{"search":null,"sort":"updated","nsfw":null,"status":null,"genre":null,"type":"comic","limit":15,"page":1}`
  → `{"statusCode":200,"statusMessage":"succeed","data":[ …15 rows… ]}`.
- **Order:** `sort:"updated"` = newest chapter update first; rows carry
  `update_date` (epoch ms). Page size 15; paginate with `page`; no
  total/pageCount — stop on empty/short `data`.
- Homepage-only sections come embedded in the page as `home-page-data.comic`
  / `home-page-data.novel` (`last_update`, `popular`, `suggest`,
  `last_create`) and `home-weekly-bestsellers.comic/.novel`; the app should use
  the `project/search` endpoint for the feed.
- One row (trimmed):
  `{"uid":"201f5139aed1299142e10ab62807f01b","title":"จอมยุทธ์นอกคอกแห่งยุทธภพ","title_england":"The Misfit of the Martial World","title_original":"The Misfit of the Martial World (별종)","slug":"the-misfit-of-the-martial-world","author":null,"artist":null,"nsfw":"general","type":"manhwa","status":"active","synopsis":"ตัมรัง…","genre":["murim","martial arts","action","drama","adventure"],"public":"publish","view_count":1,"follow_count":0,"create_date":1795666356254,"update_date":1796265176753,"cover_picture":"https://cdn.duckki.net/1e23336aaf9a9afee26bf9bf17e69826.webp","total_chapter":55,"editor":{"username":"xiaoyun69","penname":"จอมยุทธ์ราตรี"}}`

| Card field | JSON path | sample |
|---|---|---|
| series URL | `/info/<editor.username>/<slug>` | `/info/xiaoyun69/the-misfit-of-the-martial-world` |
| title | `title` (+`title_england`,`title_original`) | … |
| cover | `cover_picture` (absolute) | `https://cdn.duckki.net/<hash>.webp` |
| type | `type` | `manhwa`, `manhua`, `manga`, `novel` |
| genres | `genre[]` (slugs) | `murim`, `martial arts`, `action` |
| adult | `nsfw` | `general` / `nsfw` |
| last update | `update_date` (epoch ms) | `1796265176753` |
| chapters | `total_chapter` | `55` |
| status | `status` | `active`, `completed` |
| extra | `uid`, `uid_owner`, `view_count`, `follow_count`, `create_date`, `synopsis` (HTML), `public`, `editor` | |

## 4. Search

- **Page:** `/search` (textbox + type/sort combos + genre picker); same card
  shape (**Y**).
- **API:** same `POST /api/frontend/project/search` with `search`:
  `{"search":"god","sort":"updated","status":null,"genre":[],"type":"comic","limit":15,"page":1}`
  → `data[]` (15), pagination by `page`, `limit`. No `audience`/`nsfw` key in
  the UI request (add `"nsfw"` only if you want to filter).

## 5. Genres

- No genre-list endpoint; filter is the API field `genre` (array of slugs,
  verified: the "กำลังภายใน / ยุทธภพ" chip sent `["murim"]`).
- Picker labels (37): โชเน็น, โชโจ, เซย์เน็น, โจเซย์, ดราม่า, โรแมนติก, ตลก,
  แอ็คชั่น, ผจญภัย, แฟนตาซี, วิทยาศาสตร์, ระทึกขวัญ, กีฬา, เกม, ฮาเร็ม,
  โรงเรียน, ชีวิต, เหนือธรรมชาติ, ต่างโลก, จิตวิทยา, ประวัติศาสตร์,
  ศิลปะการต่อสู้, อาหาร, ดนตรี, ยูริ, ชายรักชาย, กำลังภายใน / ยุทธภพ,
  เซียน / บำเพ็ญเพียร, ระบบ, ย้อนเวลา / หวนคืน, เกิดใหม่, ทะลุมิติ,
  ดันเจี้ยน / หอคอย, ฮันเตอร์, เนครอแมนเซอร์, แก้แค้น, นางร้าย / ตัวร้าย.
- Slug vocabulary: harvest from row `genre[]`. Observed: `murim`,
  `martial arts` (with a space), `action`, `drama`, `adventure`, `fantasy`,
  `romance`, `comedy`, `harem`, `isekai`, `regression`, `reincarnation`,
  `system`, `dungeon`, `hunter`, `necromancer`, `revenge`, `villainess`,
  `yuri`, `yaoi`, plus NSFW genre slugs (e.g. `adult-*`, `hardcore`).

## 6. Detail page

- **URL:** `https://duckki.net/info/<editorUsername>/<slug>`. The page HTML
  itself has no series data (`__NUXT_DATA__.data` is `{}`); the client calls:
  `POST /api/frontend/project/info-by-slug`
  body `{"username":"xiaoyun69","slug":"the-misfit-of-the-martial-world","token":null}`
  → `{"statusCode":200,"statusMessage":"succeed","data":{…},"owner_project":{…},"is_favorite":false}`.
- `data` record: `_id`, `uid`, `uid_owner`, `list_uid_editor`, `title`,
  `title_england`, `title_original`, `slug`, `author`, `artist`,
  `source_website`, `nsfw`, `type`, `status`, `synopsis` (HTML), `genre[]`,
  `public`, `view_count`, `follow_count`, `create_date`, `update_date`,
  `cover_picture`, `cover_gallery[]`, `total_chapter`, `favorite_count`.
- `owner_project`: `{uid, penname, username, profile_picture, role:"editor", verify_account}`.

## 7. Chapters

- **Endpoint:** `POST https://duckki.net/api/frontend/project/episode/list`
  body `{"project_id":"<project uid>","type":"info","token":null}`
  → `{"statusCode":200,"episode_list":[…]}`; full list in one response
  (comic 55; novel 459), no pagination observed.
- Item keys: `cover_preview`, `uid`, `name`, `episode`, `sell`, `price`,
  `public`, `public_date`, `view_count`, `comment_count`, `create_date`,
  `access`.
- **Free vs locked marker:** `sell` (boolean) + `price` (coins).
  Comic example: 6 free (`sell:false, price:1`), 49 locked from episode 7
  (`sell:true, price:2`). Novel example: 200 free (episodes 1–200), 259 locked
  from 201 (`sell:true, price:1.5`).
  - Free: `{"uid":"3a119dd14b2a55ba0020358a983e2053","name":null,"episode":1,"sell":false,"price":1,"public":"publish","public_date":null,"create_date":1795666408561,"access":false}`
  - Locked: `{"uid":"e22db7ec386c63c2d71f91d1ccf60496","episode":7,"sell":true,"price":2,"public":"publish","access":false}`
- Reader URL: `https://duckki.net/read/<episode.uid>`. `access` is `false` for
  guests on both free and locked episodes — not the free/locked marker.

## 8. Reader (comic)

- Episode page`/read/<episodeUid>` contains all pages in HTML (server-rendered,
  lazy attrs):
  `<img src="https://cdn.duckki.net/6655cb227b43bea7388d9c2ddb6a00b9.webp" loading="lazy" decoding="async" class="…" data-lazy-src="https://cdn.duckki.net/6655cb227b43bea7388d9c2ddb6a00b9.webp" …>`
  — 78 page images (`data-lazy-src` URLs) for the tested free chapter, in
  order inside the `max-w-[800px]` reader container.
- **Image host:** `https://cdn.duckki.net/<hash>.webp` — no path dirs, no
  token/signature/expiry.
- **Referer test:** curl → `403 text/html` (`Attention Required! | Cloudflare`)
  both with and without `Referer: https://duckki.net/` and browser-like
  headers; host is behind the same Cloudflare WAF. Browser loads the images
  normally.
- Episode `cover_preview` uses
  `https://pub-a2f3b184f38240829697bfbf591677e4.r2.dev/<hash>.webp` — open R2,
  `200 image/webp` with no Referer.

## 9. Novels

- Novel read page `/read/<episodeUid>` renders text server-side in
  `<div class="prose prose-slate dark:prose-invert …">`, one paragraph per
  `<p style="white-space:pre-wrap">` (blank paragraphs are `<p><br></p>`):
  `<p style="white-space:pre-wrap">เบื้องใต้ต้นโอ๊ก ตอนที่ 1</p><p style="white-space:pre-wrap"><br></p><p style="white-space:pre-wrap">แม็กซิมิเลียน คาลิปส์เดินวนไปวนมาในห้องรับรองอย่างกระวนกระวาย</p>…`
- Same chapter URL scheme and same `sell` free/locked marker as comics.

## 10. Dates

- API dates are epoch milliseconds: `create_date`, `update_date` (series),
  `create_date`, `public_date` (episodes; `public_date` is null in samples).
- UI formats Thai relative labels client-side; SSR HTML does not contain the
  formatted label. No ISO strings observed.

## 11. Gaps / risks / open questions

- Cloudflare WAF: `duckki.net` API and `cdn.duckki.net` images 403 for curl; a
  browser session is required. The app's dio path will fail without the
  cronet/webview ladder.
- Genre label→slug mapping is partial (verified `murim`; `martial arts` has a
  space). Harvest slugs from row `genre[]`; the rest of the picker labels are
  client-side.
- No `audience` field; the `nsfw` request field filters (`"general"` verified).
  Whether `"nsfw"` selects only adult rows was not verified.
- `sort` values other than `"updated"` not probed; use `"updated"` for
  newest-first.
- Paid episodes (`sell:true`) were not opened; only the free markers were
  recorded.
- Episode list is one response for 459 episodes; extremely long series
  (>1000) were not sampled.

## 12. Captures

Under `C:\Code\StarCodex\.playwright-mcp\` (JSON-encoded outerHTML unless
noted):

- `cap_duckki_home.txt` — `/` homepage (embedded `home-page-data`, bestsellers)
- `cap_duckki_comics.txt` — `/comics` page 1
- `cap_duckki_novels.txt` — `/novels` page 1
- `cap_duckki_detail.txt` — comic detail page (no embedded data)
- `cap_duckki_reader.txt` — free comic chapter `/read/3a119dd1…` (78 page imgs)
- `cap_duckki_novel_detail.txt` — novel detail page
- `cap_duckki_novel_reader.txt` — free novel chapter `/read/163f81e9…` (prose)
- `cap_duckki_req_search1.txt`, `cap_duckki_resp_search1.txt` — catalogue p1
- `cap_duckki_req_novels.txt`, `cap_duckki_resp_novels.txt` — novel catalogue p1
- `cap_duckki_req_info.txt`, `cap_duckki_resp_info.txt` — info-by-slug API
- `cap_duckki_req_eps.txt`, `cap_duckki_resp_eps.txt` — comic episode list (55)
- `cap_duckki_novel_eps_req.txt`, `cap_duckki_novel_eps.txt` — novel episode list (459)
- `cap_duckki_req_search_god.txt`, `cap_duckki_resp_search_god.txt` — text search
- `cap_duckki_req_genre.txt` — genre filter (`["murim"]`)
- `cap_duckki_nsfw_filter.txt` — `nsfw:"general"` filter probe
- Host tests in `C:\Users\jamej\AppData\Local\Temp\sc-probe\duckki\`
  (`img_noref.bin`, `img_ref.bin`, `r2.bin`, `home.html` CF block).
