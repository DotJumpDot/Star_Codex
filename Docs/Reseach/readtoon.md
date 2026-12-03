# readtoon.com — source research report

Research date: 2026-12-03. Read-only; browser session with desktop Chrome. All
URLs are https unless noted.

## 1. Summary

- **Platform:** Next.js App Router (Turbopack) — data is server-rendered in the
  RSC flight payload (`self.__next_f.push([1,"…"])`) plus a small public tRPC
  API (`/api/trpc/…`). Guest access works for everything documented here.
- **Base URL:** `https://readtoon.com`.
- **Protection:** Cloudflare challenge for non-browser clients (curl); a real
  browser passes immediately. A guest age-consent cookie (`rt_guest_mature=1`)
  unlocks the adult catalog.
- **Verdict: MEDIUM.** Catalog/search/detail/chapters are plain flight data and
  public tRPC. The comic reader needs a small CryptoJS-compatible AES chain
  (client constants, no login) to turn `chapter.getEncryptKey` +
  `chapter.decryptChapter` responses into CDN image URLs, and every image/thumb
  request must send `Referer: https://readtoon.com/`.

## 2. Catalog & categories

Two content types, each with its own discover root:

| Catalog | URL | total (2026-12-03) |
|---|---|---|
| Comics | `https://readtoon.com/discover/manga` | 6,506 titles |
| Novels | `https://readtoon.com/discover/novel` | 1,823 titles |

- Genre browse: `/discover/manga/genre/<slug>` and
  `/discover/novel/genre/<slug>` (e.g. `/discover/novel/genre/yaoi`).
- Attribute browse: `/discover/manga/attribute/age_rating/<value>`,
  `/discover/manga/attribute/original/<value>` (`kr`,`cn`,`th`),
  `/discover/manga/attribute/status/<value>` (`ongoing`).
- The public tRPC listing endpoint used by the UI is
  `GET /api/trpc/content.list?input=<urlencoded JSON>` with
  `{"json":{"q":"<term>","sort":"chapterAt"|"relevant","limit":N,"page":N,
  "order":"desc","contentType":"manga"|"novel"}}`; response:
  `{"result":{"data":{"json":{"content":[…rows…],"meta":{…}}}}}`
- Adult catalog (manga) needs `rt_guest_mature=1` cookie; otherwise adult genre
  pages return `totalCount: 0` and the page shows the 18+ modal
  (`ยืนยัน อายุ 18+`). With the cookie: `/discover/manga/genre/adult` →
  9,182 titles, 511 pages.

## 3. Feed (latest updates)

- **URL:** `https://readtoon.com/discover/manga` (comics) /
  `https://readtoon.com/discover/novel` (novels); page 2+ is `?page=2`.
- **Page size:** 18 rows. Manga = 362 pages / 6,506; novel = 102 / 1,823.
- **Order:** server-sorted by latest chapter (`"sort":"chapterAt","order":"desc"`);
  rows carry `chapter_at`. Confirmed down the page and across pages.
- Flight line:
  `1c:["$","$L29",null,{"contentType":"manga","content":{"content":[ …rows… ],"meta":{"isFirstPage":true,"isLastPage":false,"currentPage":1,"previousPage":null,"nextPage":2,"pageCount":362,"totalCount":6506}},"genres":[ … ], … ,"sort":"chapterAt","order":"desc"}]`
- One listing row (search response, same shape as discover):
  `{"uuid":"a9738efe-…","user":{"username":"dessertyaoi","nickname":"…","avatar":"avatars/…webp"},"title":"One-Room TA","slug":"one-room-tas","short_description":"…","thumbnail_url":"content/28695/4b32835e-7fc8-4b65-94c0-769b2549b705.webp","genres":[{"name":"Yaoi มังงะวาย","slug":"yaoi"}, …],"attributes":[{"key":"alternative_title","value":"One-Room TA"},{"key":"age_rating","value":"G"},{"key":"original","value":"kr"},{"key":"status","value":"ongoing"}],"chapters":[{"created_at":"2026-11-30T13:27:14.000Z","published_at":"…","name":null,"uuid":"…","no":20,"is_paid":true,"price":"3"},…],"view_count":370,…,"chapter_at":"2026-11-30T13:27:14.000Z","updated_at":"…","created_at":"…"}`

| Card field | JSON path | sample |
|---|---|---|
| series URL | `/content/` + `slug` | `/content/one-room-tas` |
| title | `title` | `One-Room TA` |
| cover | `"https://w.nobuild.pro/" + thumbnail_url` | `…/content/28695/….webp` |
| type | not on card; catalog URL determines `manga`/`novel` | — |
| genres | `genres[].slug/.name` | `yaoi`, `manhwa`, … |
| adult | `attributes.age_rating` (`R`) and/or `genres` contains `adult` | `R` |
| last update | `chapter_at` (ISO-8601 UTC) | `2026-11-30T13:27:14.000Z` |
| chapters | `chapters[]` (latest few) | `no`, `is_paid`, `price` |
| extra | `view_count`, `rating_value`, `bookmark_count`, `comment_count`, `like_count`, `dislike_count`, `updated_at`, `created_at`, `user`, `short_description` | |

Note: listing rows do **not** carry `id` or a `type` field — only slug/uuid.

## 4. Search

- UI: in-page dialog (no URL change), tabs Manga / Novel; results are cards.
- API (public, guest 200): `GET /api/trpc/content.list?input={"json":{"q":"one","sort":"relevant","limit":5,"page":1,"order":"desc","contentType":"manga"}}`
- Response = same `{content:[…rows…],meta:{…}}` shape as the feed; `meta.pageCount:815,totalCount:4071` for q=one. Pagination via `meta.nextPage`/`page` param.
- Novel tab: same endpoint with `"contentType":"novel"`.
- Same card markup: **Y** (identical row keys).

## 5. Genres

The discover page's flight embeds the full filter list (34 genres, with title
counts as of 2026-12-03): action 2946, adult 9549, adventure 1618, comedy 3188,
doujin 2975, drama 6857, ecchi 6328, fantasy 6757, harem 1346, historical 382,
horror 303, isekai 1197, manga 3486, manhua 845, manhwa 13539, martial-arts 1194,
ntr 438, office 614, one-shot 1985, psychological 665, romance 11267,
school-life 1256, sci-fi 189, shounen 435, smut 711, sports 174, supernatural
1624, system 731, tensei 1189, yaoi 7436, yuri 218, uncolored 1119,
recommended-manga 13074, gender-swap 104.

- Browse: `/discover/<manga|novel>/genre/<slug>` — same 18/page pagination and
  the same `sort:"chapterAt","order":"desc"` order (verified on
  `/discover/manga/genre/adult` and `/discover/novel/genre/yaoi`).
- Names are Thai-first with English prefix (e.g. `Yaoi มังงะวาย`); slug is the
  stable key.

## 6. Detail page

- **URL:** `https://readtoon.com/content/<slug>` (e.g.
  `/content/cunning-fish-of-the-forest-novel`, `/content/4i85oesc`).
- Flight line: `1c:["$","$L36",null,{"content":{"id":32496,"uuid":"724d8c1e-…","userId":364956,"user":{"username":"…","nickname":"…","avatar":null},"title":"Reborn Rich - เกิดใหม่ทั้งที ขอเป็นเศรษฐีตระกูลดัง","slug":"reborn-rich-the-youngest-son","description":"<p>…</p>",…}}]`
- Record fields (camelCase): `id`, `uuid`, `userId`, `user`, `title`, `slug`,
  `description` (HTML), `shortDescription`, `type` (`manga` | `novel`),
  `status`, `isPurchasable`, `thumbnailUrl` (`/content/<id>/<uuid>.webp` with
  leading slash — prefix `https://w.nobuild.pro`), `genres`, `attributes`,
  `chapters`, `viewCount`, `ratingCount`, etc.

| Field | JSON path | sample |
|---|---|---|
| title | `content.title` | `Reborn Rich - …` |
| alt title | `attributes[key=alternative_title].value` | `교활한 숲속의 물고기` |
| description | `content.description` (HTML) | `<p>…</p>` |
| genres | `content.genres` | 4–7 `{name,slug}` |
| age rating | `attributes[key=age_rating].value` | `G`, `PG-13`, `R` |
| original | `attributes[key=original].value` | `kr`,`cn`,`th` |
| status | `attributes[key=status].value` | `ongoing` |
| type | `content.type` | `manga` / `novel` |
| cover | `https://w.nobuild.pro` + `thumbnailUrl` | `…/content/32496/….webp` |

Adult example `/content/4i85oesc`: `type:"manga"`, `age_rating:"R"`,
genres include `adult`,`yaoi`,`ecchi`; free 4 of 19 chapters.

## 7. Chapters

- Full chapter list is inside the detail flight record — no separate API, no
  pagination seen (210 chapters on the novel above fit in one payload).
- `chapters[{no,name,isPaid,price,createdAt,publishedAt,uuid,user}]`
  (listing rows use snake_case: `is_paid`, `price`, `published_at`).
- **Free vs locked marker:** `isPaid` / `is_paid` (boolean) + `price`
  (string, coins). Free = `isPaid:false, price:"0"`; locked = `isPaid:true,
  price:"3"` / `"5"` / `"1.5"`.
  - Real free: `/content/cunning-fish-of-the-forest-novel/50` →
    `{"no":50,"name":null,"isPaid":false,"price":"0","createdAt":"2026-12-01T10:25:13.000Z","publishedAt":"…","uuid":"ef6b3bb1-…"}`
  - Real locked: same series `{"no":52,"name":null,"isPaid":true,"price":"1.5",…}`
  - Adult example `/content/4i85oesc`: free `no:4 price:"0"`, locked `no:6
    price:"5"`.
- Chapter URL: `/content/<slug>/<no>` (no uses the numeric field).
- Novels: free chapters are usually the first N (e.g. 1–50 free, 52–210 paid);
  the list itself is unsorted in flight (newest first observed) — sort by `no`.

## 8. Reader (comic)

Chapter page `/content/<slug>/<no>` has no image URLs in HTML; the reader runs
a two-call exchange. Captured on free chapter
`/content/reborn-rich-the-youngest-son/195`:

1. `GET /api/trpc/chapter.getEncryptKey?input={"json":{"contentSlug":"reborn-rich-the-youngest-son","chapterNo":195,"timestamp":1796266405}}`
   → `{"result":{"data":{"json":"[620c8c94-…]U2FsdGVkX19/qP+I5kK43HJ1rZ+YcmTO…"}}}`
2. AES-decrypt that string (CryptoJS/OpenSSL `Salted__` format, passphrase
   `"<timestamp>0"`, one leading `[uuid]` stripped) → `{"bot":false,"html":"U2FsdGVk…","body":"U2FsdGVk…"}`.
3. `e = AES.decrypt(html, '<rect width="100" height="100" x="50" y="50" fill="purple" /> ')`
   (fixed literal from the bundle, trailing space).
4. `s = AES.decrypt(body, e)` — per-chapter key (any UTF-8 string; here a short
   sentence).
5. `air = AES.encrypt(e, "0")` (CryptoJS string passphrase `"0"`).
6. `POST /api/trpc/chapter.decryptChapter` body
   `{"json":{"contentSlug":"reborn-rich-the-youngest-son","chapterNo":195,"air":"U2FsdGVk…","token":null}}`
   → `{"result":{"data":{"json":{"data":"[c417e93f-…]U2FsdGVk…"}}}}`.
7. Strip `[uuid]`, AES-decrypt with `s` → `{"type":"manga","base":"https://wd.nobuild.pro","result":["content/724d8c1e-eedc-4bd5-9ffe-78a29e66f6e1/195/5e0104ab-050f-45cd-b857-f856ee719d3c.webp", …]}` — 26 relative paths; URL = `base` + `/` + path.
- `token` is `localStorage["_$NETHER_TOKEN"]` when logged in, else null; guest
  works for free chapters.
- **Image host:** `wd.nobuild.pro`. **Referer test:** without Referer → `403
  text/html`; with `Referer: https://readtoon.com/` → `200 image/webp`
  (RIFF/WEBP magic). URLs contain UUID filenames only — no token, signature or
  expiry parameter observed.
- Thumbnails/avatars use `w.nobuild.pro` and need the same Referer (403 vs 200).

## 9. Novels

- Novel chapter text is server-rendered HTML, not flight data: a
  `<div class="prose mx-auto …">` containing one `<p>` per paragraph
  (`white-space: pre-wrap`; chapter heading appears as e.g. `#050`).
  Captured `/content/cunning-fish-of-the-forest-novel/50` (rating G, romance).
- The flight `chapter` object has `content` = series meta only
  (`{uuid,slug,title,thumbnailUrl,attributes,status,type:"novel"}`), no text;
  and `name:null` for this site's chapters (no per-chapter title).
- Same chapter URL scheme and same `isPaid` marker as comics; novel chapters
  are not images (no reader exchange involved — text is directly in HTML).

## 10. Dates

- All machine timestamps are ISO-8601 UTC: `2026-12-03T02:52:15.000Z`
  (`chapter_at`, `updated_at`, `created_at`, chapter `createdAt`/`publishedAt`).
- Means true instant; display Thai relative labels client-side. No Thai
  date strings in flight data (listing and detail use ISO only).

## 11. Gaps / risks / open questions

- The comic reader AES chain must be reimplemented in the app
  (CryptoJS-compatible: EVP_BytesToKey MD5, AES-256-CBC, PKCS7). Constants are
  public bundle strings (chunk `/_next/static/chunks/2xb4rgx8x3ysd.js`, crypto
  helper module 90271 in `3kii259b7xe9s.js`). No login needed for free chapters.
- The `getEncryptKey` timestamp must be the same unix second used for the
  request and the `"<timestamp>0"` passphrase; clock skew vs server tolerances
  not tested.
- Adult content: guest cookie `rt_guest_mature=1` unlocks the adult catalog;
  without it `genre/adult` is empty even though the genre exists. Some `adult`
  genre titles carry `age_rating:"G"` (theme vs explicit) — use both markers.
- `type` values observed: `manga`, `novel` only. Listing rows have no `type`;
  the adapter should tag rows by the catalog it requested.
- Search `limit` maximum not probed (used 5 in UI); use ≤50.
- Cloudflare: the tRPC/image hosts may still challenge non-browser HTTP
  clients; the app's existing WAF ladder applies. Browser session passed with
  no interstitial.

## 12. Captures

All under `C:\Code\StarCodex\.playwright-mcp\` (JSON-encoded outerHTML unless
noted):

- `cap_readtoon_discover.txt`, `cap_readtoon_discover_p2.txt` — `/discover/manga` p1/p2
- `cap_readtoon_novel.txt` — `/discover/novel` p1
- `cap_readtoon_novel_detail.txt` — `/content/cunning-fish-of-the-forest-novel`
- `cap_readtoon_novel_ch50.txt` — free novel chapter 50 (prose div)
- `cap_readtoon_reader.txt` — free comic chapter `/content/reborn-rich-the-youngest-son/195`
- `cap_readtoon_net_key.txt` — getEncryptKey response body (JSON)
- `cap_readtoon_net_decrypt_req.txt`, `cap_readtoon_net_decrypt.txt` — decryptChapter request/response
- `cap_readtoon_net_search.txt` — content.list search response
- `cap_readtoon_genre_adult.txt` — adult genre before consent (0 rows)
- `cap_readtoon_genre_adult2.txt` — after consent click, before reload
- `cap_readtoon_genre_adult3.txt` — adult genre after reload (9,182 titles)
- `cap_readtoon_adult_detail.txt` — `/content/4i85oesc` (adult, rating R)
- `cap_readtoon_novel_genre_yaoi.txt` — `/discover/novel/genre/yaoi`
- Decryption artifacts in `C:\Users\jamej\AppData\Local\Temp\sc-probe\readtoon\`:
  `enc_key.b64`, `key_stage1.json`, `body_plain.txt` (chapter key),
  `images_try_body.txt` (decrypted image list, 26 pages), `chunk_reader.js`,
  `chunk_3kii.js`, `img_ref.bin` (webp proof).
