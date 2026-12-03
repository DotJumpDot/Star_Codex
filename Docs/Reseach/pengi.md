# pengi.co — source research report

Research date: 2026-12-03. Read-only browser session (desktop Chrome). Site
passed Cloudflare in a real browser; curl gets `403 Attention Required! |
Cloudflare` on both `pengi.co` and `sv10.pengi.co`.

## 1. Summary

- **Platform:** Nuxt 3 (Vue) with Pinia; server data in `__NUXT_DATA__`
  (devalue flat array) and a public JSON API under `/api/frontend/project/…`.
- **Base URL:** `https://pengi.co`.
- **Protection:** Cloudflare WAF. curl → 403 (`Attention Required!`), browser →
  normal page. Cover/image host `sv10.pengi.co` is also behind the WAF;
  `pub-*.r2.dev` (episode cover_preview) is open.
- **Verdict: MEDIUM.** Data model is simple and fully public (no login, no
  token for free content), but both the API and the image host sit behind
  Cloudflare for non-browser clients — the app's WAF ladder applies.

## 2. Catalog & categories

Four catalog pages, all with the same card shape; each maps to a `type` value
in the API:

| Catalog | Page | API `type` | item `type` values |
|---|---|---|---|
| Comics | `/comics` | `comic` | `manga`, `manhua` |
| Novels | `/novels` | `novel` | `novel` |
| Comics Original | `/comics-original` | `comic_original` | (original works) |
| Novels Original | `/novels-original` | `novel_original` | `novel_original` |

- **Audience split:** request field `audience` = `"general"` (default) or
  `"adult"`. `audience:"adult"` returns general + nsfw items mixed (14/50
  `nsfw` in probe), so the app can use one feed and filter on `nsfw`.
- The site has a client-side "adult content mode" (`state.$sadult-content-mode`)
  and a content-mode button on the search page; no server gate observed for
  the JSON API.

## 3. Feed (latest updates)

- Two endpoints:
  - `POST https://pengi.co/api/frontend/project/search` — the catalogue grid /
    infinite scroll (this is the real feed):
    body `{"audience":"general","search":null,"sort":"updated","nsfw":null,"status":null,"genre":null,"type":"comic","limit":15,"page":2}`
  - `POST https://pengi.co/api/frontend/project/list` — homepage sections only:
    body `{"audience":"general","type":"comic"}` →
    `{last_update:[16], popular:[16], suggest:[10], last_create:[10]}`.
- **Order:** `sort:"updated"` = newest updated first (matches the UI "ตอนล่าสุด").
  Rows carry `update_date` (epoch ms). Page size 15; page N is passed directly
  (`page:2` returned the next 15 rows). No total/pageCount field — stop when
  `data` is empty or shorter than `limit`.
- Response: `{"statusCode":200,"statusMessage":"succeed","data":[ …rows… ]}`.
- One row (trimmed):
  `{"uid":"8f1da7174d7e1eb87b838558024fd38d","uid_owner":"ca16…","title":"ผมเป็นแค่นักผจญภัยแรงค์ D …","title_england":"D-kyuu Boukensha no Ore, …","title_original":"D級冒険者の俺、…","slug":"d-kyuu-boukensha-no-ore-naze-ka-yuusha-party-ni-kanyuu-sareta-ageku-oujo-ni-tsukima-towareteru","author":null,"artist":null,"nsfw":"general","type":"manga","status":"active","synopsis":"…","genre":["fantasy","adventure",…],"public":"publish","view_count":…,"follow_count":…,"create_date":1796015758695,"update_date":1796264267401,"cover_picture":"https://sv10.pengi.co/bee5eeaaf3f1ca6eefdc86027efbbb05.webp","total_chapter":70,"editor":{"uid":"…","username":"hiowkaojungmanga","penname":"หิวข้าวจัง","profile_picture":"https://sv10.pengi.co/…webp"}}`

| Card field | JSON path | sample |
|---|---|---|
| series URL | `/info/<editor.username>/<slug>` | `/info/hiowkaojungmanga/the-god-tier-guardian-…` |
| title | `title` (`title_england`, `title_original` also present) | … |
| cover | `cover_picture` (absolute) | `https://sv10.pengi.co/<hash>.webp` |
| type | `type` | `manga`, `manhua`, `novel`, `novel_original` |
| genres | `genre[]` (slugs) | `fantasy`, `adventure`, `harem` |
| adult | `nsfw` = `"general"` or `"nsfw"` | `nsfw` |
| last update | `update_date` (epoch ms) | `1796264267401` |
| chapters | `total_chapter` | `70` |
| status | `status` | `active`, `completed` |
| extra | `uid`, `uid_owner`, `view_count`, `follow_count`, `create_date`, `synopsis` (HTML), `public`, `editor` | |

## 4. Search

- **Page:** `/search` (textbox + type/sort combos + genre picker). Results are
  the same cards, same JSON shape (**Y**).
- **API:** same `POST /api/frontend/project/search`, with `search:"god"`:
  `{"search":"god","sort":"updated","audience":"general","status":null,"genre":[],"type":"comic","limit":15,"page":1}`
  → 15 rows, `data` array only; pagination = `page`, `limit` (no total).
- Type is fixed per request (`comic`/`novel`/`comic_original`/`novel_original`);
  the page switches type with a combobox.

## 5. Genres

- No genre-list endpoint found; there is no genre page on this site. The
  filter is a field of the search API: `"genre":["yuri"]` (array of slugs,
  verified: clicking the "ยูริ" chip sent `["yuri"]`; `null`/`[]` = all).
- The UI picker shows 26 Thai labels: โชเน็น, โชโจ, เซย์เน็น, โจเซย์, ดราม่า,
  โรแมนติก, ตลก, แอ็คชั่น, ผจญภัย, แฟนตาซี, วิทยาศาสตร์, ระทึกขวัญ, กีฬา,
  เกม, ฮาเร็ม, โรงเรียน, ชีวิต, เหนือธรรมชาติ, ต่างโลก, จิตวิทยา,
  ประวัติศาสตร์, ศิลปะการต่อสู้, อาหาร, ดนตรี, ยูริ, ชายรักชาย (+no-adult
  toggle). Labels are rendered client-side; slug mapping is not in the HTML.
- Practical genre vocabulary: harvest slugs from row `genre[]` arrays.
  Observed: `fantasy, adventure, action, harem, isekai, romance, drama, comedy,
  school, seinen, shounen, shojo, josei, sports, supernatural, psychological,
  historical, martial-arts, yuri, yaoi, adult-fantasy, adult-harem,
  adult-comedy, adult-romance, mature, hardcore, uncensored, ahegao, loli,
  gyaru, tan-girl, monster-girl, maid-cafe, small-breasts, large-breasts,
  full-color, demon-angel-vampire, family, sister, student,
  older-younger-sister`.

## 6. Detail page

- **URL:** `https://pengi.co/info/<editorUsername>/<slug>`; data key
  `project-info:<username>:<slug>.project.data` in `__NUXT_DATA__`.
- Excerpt:
  `"project":{"statusCode":200,"data":{"_id":"6b0d068e…","uid":"3a762def…","title":"[ อ่านฟรี 15 ตอนแรก ] หกเจ้าหญิงตกหลุมรักอัศวินเทพ","title_england":"The God-Tier Guardian and the Love of Six Princesses","slug":"the-god-tier-guardian-and-the-love-of-six-princesses","author":"Towa Akatsuki","artist":"Hisashi Kakoyama","nsfw":"general","type":"manga","status":"active","synopsis":"<p>…</p>","genre":["fantasy","adventure","school","action","harem"],"public":"publish","view_count":3376,"follow_count":81,"create_date":1796015758695,"update_date":1796264267401,"cover_picture":"https://sv10.pengi.co/bee5eeaaf3f1ca6eefdc86027efbbb05.webp","total_chapter":70,"cover_gallery":["https://sv10.pengi.co/…webp"],"favorite_count":81},"owner_project":{"username":"hiowkaojungmanga","penname":"หิวข้าวจัง","role":"editor"},"is_favorite":false}`
- Field table: `title`, `title_england`, `title_original`, `synopsis` (HTML),
  `genre[]`, `nsfw`, `type`, `status`, `cover_picture`, `cover_gallery[]`,
  `total_chapter`, `author`, `artist`, `view_count`, `follow_count`,
  `update_date`, `create_date`, `owner_project`.

## 7. Chapters

- **Endpoint:** `POST https://pengi.co/api/frontend/project/episode/list`
  body `{"project_id":"<project uid>","audience":"general","type":"info","token":null}`
  → `{"statusCode":200,"episode_list":[…]}`, full list in one response
  (70 episodes seen; no pagination).
- Item keys: `cover_preview`, `uid`, `name`, `episode`, `sell`, `price`,
  `public`, `public_date`, `view_count`, `comment_count`, `create_date`,
  `access`.
- **Free vs locked marker:** `sell` (boolean) + `price` (coins).
  Free = `sell:false, price:1`; locked = `sell:true, price:5`.
  - Free example (episode 1): `{"uid":"c5116e01ea9200bb75e037c21f99c1fd","name":"เด็กหนุ่มไร้สี","episode":1,"sell":false,"price":1,"public":"publish","public_date":null,"create_date":1796015772431,"access":false}`
  - Locked example (episode 16): `{"uid":"926f589a9ed993657fb64ce916a199ed","name":"ผลึกบุปผา","episode":16,"sell":true,"price":5,"public":"publish","access":false}`
  - This series: episodes 1–15 free, 16–70 locked. Novel example: 5 free,
    3 locked (price 3).
- Episode reader URL: `https://pengi.co/read/<episode.uid>`. `access` is
  `false` for every guest (including free ones) — not the free/locked marker.

## 8. Reader (comic)

- Episode page `/read/<episodeUid>` contains all page images server-rendered:
  `<img data-reader-page="1" src="https://sv10.pengi.co/373b2e5659c23d86fee721157c8876237e1b4b53.webp">`
  — page numbers 1..N (`data-reader-page`), 54 pages for the tested free
  episode, absolute URLs.
- **Image host:** `https://sv10.pengi.co/<sha1-like>.webp` (no path dirs, no
  query, no token/expiry).
- **Referer test:** curl → `403 text/html` (`Attention Required! | Cloudflare`)
  both with and without `Referer: https://pengi.co/` and browser-like headers;
  the host is behind the same Cloudflare WAF. In the browser the images load
  (the site's own cookie/clearance applies). Treat the image host as
  CF-protected: the app needs the WAF ladder (or WebView) for page images.
- Episode `cover_preview` uses `https://pub-0c3b3661bb684647b1fe13a9030a18fc.r2.dev/<hash>.webp`
  — open R2, `200 image/webp` with no Referer.

## 9. Novels

- Novel read page `/read/<episodeUid>` is server-rendered text in
  `<div class="prose prose-slate dark:prose-invert …">`; paragraphs are
  `<div>…</div>` blocks separated by `<div><br></div>`, e.g.
  `…">1 เริ่มจะหลงยัยตัวเล็กคนนี้เข้าให้แล้ว<div><br></div><div>เด็กผู้หญิงตัวเล็กกำลังถูกเบียด…</div>`
- Same chapter URL scheme and same `sell` free/locked marker as comics. No
  image exchange involved; the text is directly in HTML.

## 10. Dates

- API dates are epoch milliseconds: `create_date`, `update_date`,
  `public_date` (null for normal episodes) — e.g. `1796264267401`.
- UI renders Thai relative labels client-side ("x ชั่วโมงที่แล้ว"); the SSR
  HTML does not contain the formatted label. No ISO strings observed in the
  API.

## 11. Gaps / risks / open questions

- Cloudflare WAF: `pengi.co` API and `sv10.pengi.co` images return 403 to curl.
  A browser session is required; app must use its WAF ladder for JSON and
  images (the app's `cronet`/`webview` paths), or accept that images fail on
  the `dio` path.
- Genre label→slug mapping is client-side; only `ยูริ`→`yuri` verified. Use the
  slugs present in row `genre[]` for `genres()` and filters.
- `sort` values other than `"updated"` were not probed (UI combobox); use
  `"updated"` for the newest-first feed.
- `audience:"adult"` includes both general and nsfw items; whether nsfw series
  require adult mode to read was not tested (no nsfw account state involved).
- The `nsfw` request field did NOT filter in a probe (`"nsfw":"nsfw"` still
  returned 50/50 general rows); use `audience:"adult"` to get a mixed feed and
  filter rows on the `nsfw` field client-side.
- `token` in the episode/list body is `null` for guests; free episodes read
  fine. Paid episodes are marked `sell:true` and must be hidden; no attempt was
  made to open one.
- Episode list is a single response (no pagination observed). Very long series
  (>1000 episodes) were not sampled.

## 12. Captures

Under `C:\Code\StarCodex\.playwright-mcp\` (JSON-encoded outerHTML unless
noted):

- `cap_pengi_comics.txt` — `/comics` page 1 (Nuxt payload)
- `cap_pengi_novels.txt` — `/novels` page 1
- `cap_pengi_detail.txt` — comic detail `/info/hiowkaojungmanga/the-god-tier-…`
- `cap_pengi_reader.txt` — free comic episode `/read/c5116e01…` (54 page imgs)
- `cap_pengi_novel_detail.txt` — novel detail `/info/MayuriT00az/oneesan-ha-…`
- `cap_pengi_novel_reader.txt` — free novel episode `/read/57faa1b9…` (prose)
- `cap_pengi_search_page.txt` — `/search` page shell
- `cap_pengi_req_list.txt`, `cap_pengi_resp_list.txt` — homepage list API
- `cap_pengi_req_search2.txt`, `cap_pengi_resp_search2.txt` — catalogue page 2
- `cap_pengi_req_episodes.txt`, `cap_pengi_resp_episodes.txt` — comic episode list (70)
- `cap_pengi_novel_episodes_req.txt`, `cap_pengi_novel_episodes.txt` — novel episode list (8)
- `cap_pengi_req_search_god.txt`, `cap_pengi_resp_search_god.txt` — text search
- `cap_pengi_req_search_yuri.txt` — genre filter (`["yuri"]`)
- `cap_pengi_req_comics_orig.txt`, `cap_pengi_req_novels_orig.txt` — original catalog request bodies
- `cap_pengi_api_adult50.txt`, `cap_pengi_api_nsfw_probe.txt` — audience probes
- Referer/magic tests in `C:\Users\jamej\AppData\Local\Temp\sc-probe\pengi\`
  (`img_noref.bin`, `img_ref.bin`, `r2.bin` + `home.html` CF block page).
