# Readaivel — site research (Star Codex source probe)

Research date: 2026-12-03. Target: `https://readaivel.com/` (Thai manga/novel aggregator).
All requests were made anonymously, desktop Chrome UA, ~1 s apart. No login, no captcha
solving, no paid content. Catalog/detail/chapter metadata came from the site's own public
JSON API; reader image bytes were never downloaded (blocked by design, see §8).

---

## 1. Summary

| Item | Value |
|---|---|
| Engine / platform | **Next.js 16 App Router (Turbopack)** front-end + separate **`https://api.readaivel.com`** JSON API that self-identifies as **`hiveread-api`**. This is the same "Toonary/hiveread" family as mangary.com (RSC flight payloads, `initialItem` / `initialEpisodes` props, `priceCoins` episodes), but readaivel exposes a **clean public REST API** that mangary-style scraping does not need. |
| Base URL | `https://readaivel.com` |
| API host | `https://api.readaivel.com` (JSON, `Access-Control-Allow-Origin: https://readaivel.com`) |
| CDN | `https://cdn.readaivel.com` (covers, avatars; immutable, no Referer needed) |
| Reader image/media host | `https://media.readaivel.com` (preconnect + `dns-prefetch` only; URLs are delivered **encoded** by the reader token endpoint) |
| Protection | Cloudflare in front (CF-RAY, cf-cache-status), **but curl passes without a challenge**. `robots.txt` is Cloudflare-managed (`Content-Signal: ai-train=no`) and disallows `/search`, `/api/`, `/user/` for crawlers. No login needed for catalog/detail. |
| Catalog size | **5,145 series** = 4,189 `MANGA` + 956 `NOVEL` (one call, `GET /series`). 117 genre tags. |
| **Verdict** | **MEDIUM** overall. Catalog, feed, search, genres, detail, chapter list, free/locked flag: **EASY** (one public JSON API, `priceCoins: 0` = free). **Reader (comic pages) and novel text: BLOCKED for a plain HTTP adapter** — page URLs come from `GET /reader/episodes/<id>/pages`, which returns **403** unless the caller presents either a logged-in Bearer token or a **Cloudflare Turnstile-verified guest session**. No token, no images. |

Why MEDIUM and not HARD: everything the app shows in browse/detail/chapter lists is one
anonymous JSON call, and the 403 is a *single* well-defined gate. The app already ships a
WebView ladder for Cloudflare; if a WebView can complete the (usually invisible) Turnstile
and hand the `X-Guest-Session` string to Dart, comics become readable. Without that, the
source can only be listed (chapters hidden/locked), which is not acceptable as a reader.

---

## 2. Catalog & categories

The site exposes exactly two top-level catalogs plus a type field in the data:

| Catalog | Site URL | Data filter | Count | Pages @24 |
|---|---|---|---|---|
| Comics (มังงะ/การ์ตูน) | `/discover/comic?page=N` | `type == "MANGA"` | 4,189 | 175 |
| Novels (นิยาย) | `/discover/novel?page=N` | `type == "NOVEL"` | 956 | 40 |

- `type` values seen: `MANGA`, `NOVEL` only.
- `originLanguage`: `KOREAN_MANHWA` (3,153), `JAPANESE_MANGA` (502), `CHINESE_MANHUA` (413),
  `THAI` (311), `ENGLISH_COMIC` (23), `null` (743).
- `completionStatus`: `ONGOING`, `COMPLETED`, `HIATUS`, `null`.
- `ageRating`: `ALL`, `SEVEN_UP`, `THIRTEEN_UP`, `SEVENTEEN_UP`, `EIGHTEEN_UP`, `null`.
- The site's own browse is **client-side**: the HTML for `/discover/comic?page=N` only
  server-renders an alphabetical *index* of every title (24 per page) plus a
  `กำลังโหลด…` Suspense placeholder; the card grid is filled in the browser from the API.
  `?category=` / `?genre=` are **not** honoured server-side (identical HTML).
- Site page numbering is 24 per page and matches the catalog size exactly
  (`หน้า 1 จาก 175` for comics, 40 for novels), i.e. `/discover/comic?page=N` ==
  `MANGA` list slice `[(N-1)*24, N*24)`.

**API**: `GET https://api.readaivel.com/series` → **all 5,145 items** in one response,
already **sorted by `lastEpisodePublishedAt` DESC**. Query params `page`, `limit`, `type`,
`category`, `adult`, `includeAdult`, `sort` are all **ignored** (always the full 5,145).
Size: **13.96 MB raw / 2.41 MB brotli** (`Content-Encoding: br`) — fetch once, cache, page
locally. `Access-Control-Allow-Origin` is restricted to the site origin, irrelevant for a
native HTTP client.

Other API roots: `GET /categories` (117 tags), `GET /search`, `GET /series/<slug>`,
`GET /series/<slug>/episodes`, `GET /reader/...` (§7–8).

---

## 3. Feed (latest updates)

**Order is defined by `lastEpisodePublishedAt` (ISO, UTC), newest first.** Verified: the
homepage "อัปเดตล่าสุด" grid is byte-for-byte the `MANGA`-filtered API list's first 24 slugs,
in API order.

| Thing | Value |
|---|---|
| Site URL | `https://readaivel.com/` (latest grid, 24 cards, comics only) and `/discover/comic?page=N` (full catalog, same order) |
| Pagination | `?page=N`, 24/page, 175 pages (comics) / 40 (novels). Grid is client-rendered. |
| API feed | `GET https://api.readaivel.com/series` (all, sorted) — **slice locally** for paging |
| API page size | n/a (single response) |
| Timestamp per card | Yes: API `lastEpisodePublishedAt` / `updatedAt`; HTML shows a relative label |

Real card excerpt (trimmed; `home.html`, first card of the latest grid):

```html
<div class="group block"><a class="block" href="/content/the-invincible-man">
  <div class="relative aspect-[3/4] ..." style="background:linear-gradient(150deg, hsl(16 68% 42%), ...)">
    <img src="https://cdn.readaivel.com/series/series-0ec936/cover-70870882-w640-v2.webp"
         srcSet="...-w384-v2.webp 384w, ...-w640-v2.webp 640w" alt="…" width="640" height="853"/>
    <span class="absolute bottom-2 left-2 rounded bg-primary/90 ...">ตอนที่ <!-- -->81</span>
  </div>
  <div class="mt-2">
    <div class="line-clamp-1 text-sm font-medium ...">…title…</div>
    <div class="mt-0.5 line-clamp-1 text-[11px] text-muted-foreground">ตอนที่ <!-- -->81<!-- --> · 8 นาทีที่แล้ว</div>
  </div></a>
  <a class="flex ... text-[11px] text-primary" href="/@xiaoyun69">…translator…</a>
  <a class="block" href="/content/the-invincible-man"><span class="mt-1 ... text-muted-foreground">…eye icon…34</span>
    <div class="mt-1 flex items-center gap-1 overflow-hidden">
      <span class="inline-flex min-w-0 items-center gap-0.5 rounded bg-muted px-1.5 py-0.5 text-[10px]"><span class="truncate">ต่อสู้</span></span>
      <span class="inline-flex min-w-0 items-center gap-0.5 rounded bg-muted px-1.5 py-0.5 text-[10px]"><span class="truncate">ดราม่า</span></span>
    </div></a></div>
```

Field table (card → JSON → sample):

| Field | HTML selector | API JSON path (`data[]`) | Sample |
|---|---|---|---|
| Series URL | `a[href^="/content/"]` | `"/content/" + slug` | `/content/the-invincible-man` |
| Slug | — | `slug` | `the-invincible-man` |
| Title | `div.line-clamp-1.text-sm.font-medium` | `title` | `บุรุษไร้พ่าย` |
| Alt title | — (hero only) | `altTitle` | `The Invincible Man (무적자)` |
| Cover | `img[src*="cdn.readaivel.com/series/"]` | `coverUrl` (add `-w384-v2` / `-w640-v2` variants; base URL has no width) | `https://cdn.readaivel.com/series/series-0ec936/cover-70870882.webp` |
| Type | — | `type` | `MANGA` |
| Genres shown | `div.mt-1 span.rounded.bg-muted > span.truncate` (max 2 rendered) | `categories[]` (full list, up to 5+) | `["ต่อสู้","ดราม่า","กำลังภายใน","แก้แค้น","Manhwa มังงะเกาหลี"]` |
| Latest chapter | `span` "ตอนที่ N" badge + meta line | `latestChapter` | `81` |
| Update label | `div.text-\[11px\]` → `ตอนที่ 81 · 8 นาทีที่แล้ว` | `lastEpisodePublishedAt` | `2026-12-03T02:29:38.853Z` |
| Modified | — | `updatedAt` | `2026-12-03T02:29:39.330Z` |
| Views | eye icon + number | `viewCount` | `34` |
| Rating | `div[aria-label="ยังไม่มีคะแนน"]` or stars + `5.0 (1)` | `ratingAvg`, `ratingCount` | `0`, `0` |
| Translator | `a[href^="/@"]` | `creatorUsername`, `creatorName`, `creatorAvatarUrl` | `xiaoyun69` |
| Adult flag | (no badge by default — see §5) | `isAdult` (bool), `ageRating` | `false`, `"ALL"` |
| Stable slug-only ids | — | `hue`, `extraProps`, `coverFocalX/Y` | `16`, `[]`, `null` |

---

## 4. Search

| Thing | Value |
|---|---|
| Site URL | `https://readaivel.com/search?q=<term>` (client-rendered; `robots.txt` disallows `/search`) |
| API | `GET https://api.readaivel.com/search?q=<term>&page=N&limit=M&type=MANGA\|NOVEL` |
| Pagination | **Works**: `limit` (default 20) + `page` (verified `page=2&limit=5` returns items 6–10). No `total`/`hasMore` field — stop when a page returns fewer than `limit`. |
| `type` filter | **Works** (`type=NOVEL` returned 20/20 novels) |
| Empty `q` | Returns a paginated list but **NOT sorted by update** (September timestamps, unordered) — do not use as the feed. |
| Same card markup? | **Y** — API items are the identical series object (all card fields above); the site renders the same card component. |

Example: `/search?q=cat` → 11 items, same `data[]` shape as `/series`.

---

## 5. Genres (and the adult / yaoi markers)

**Genre list**: `GET https://api.readaivel.com/categories` → 117 entries
`{"name":"<Thai label>","slug":"<ascii-slug>"}`. Excerpt:

```
doujin | Doujin โดจิน        manga | Manga มังงะญี่ปุ่น     manhwa | Manhwa มังงะเกาหลี
yaoi | Yaoi มังงะวาย        bl | วาย                     gl | ยูริ
adult | ผู้ใหญ่             ecchi | อีโรติก              smut | Smut แฟนฟิค
ntr | NTR แย่งแฟน           doujin | Doujin โดจิน        one-shot | One Shot มังงะสั้น
c-cbb6b3a4 | ภาพขาวดำ      c-b9ed2111 | มังงะแนะนำ       c-373de424 | สลับเพศ
```

Note the 3 `c-<hex>` slugs: categories without a curated slug id.

- **Browse URL pattern (site)**: `https://readaivel.com/discover/comic?category=<slug>`
  (also `?page=N`). The server ignores the param (identical HTML); filtering happens in the
  browser. **There is no per-genre API filter** — `GET /series?category=yaoi` returns all
  5,145. The adapter must filter the full list on `categories[]` (Thai display names) or map
  slugs → Thai names via `/categories`.
- Genre counts in the catalog (top): `มังงะแนะนำ` 3301, `Manhwa มังงะเกาหลี` 3212,
  `โรแมนติก` 2356, `แฟนตาซี` 2140, `ดราม่า` 1702, **`Yaoi มังงะวาย` 1470**,
  `ต่อสู้` 965, `ตลก` 717, **`ผู้ใหญ่` 700**, `ผจญภัย` 587, **`อีโรติก` 366**,
  **`Doujin โดจิน` 234**, **`Smut แฟนฟิค` 62**, `NTR แย่งแฟน` 22. So yaoi/adult content is
  tagged, not hidden.

**Adult markers (exact):**

1. **`isAdult` (boolean)** on every series object (`/series`, `/series/<slug>`, search).
   In the anonymous catalog **all 5,145 items are `isAdult:false`** — the API does not return
   any `isAdult:true` row publicly. It is the field the reader uses to pop the site's
   `AgeGate` dialog.
2. **`ageRating`** — `"EIGHTEEN_UP"` on 14 titles (verified one: `isAdult:false`,
   `ageRating:"EIGHTEEN_UP"`, categories include `อีโรติก`). This is the only 18+ signal that
   actually fires in public data.
3. **Genre tags** `ผู้ใหญ่` (Adult, 700), `อีโรติก` (Erotic, 366), `Yaoi มังงะวาย` (1470),
   `Smut แฟนฟิค`, `NTR แย่งแฟน`, `Doujin โดจิน` — these are what the site's cards show as
   chips. **No `18+` badge was observed on any card** in the anonymous catalog (the only
   `18+` strings on the page are the header toggle and the `/legal#adult` link).
4. **Client-side "18+ mode" toggle** in the header:
   `button[role="switch"][aria-label="เปิดเนื้อหาผู้ใหญ่ (18+)"][aria-checked="false"]`
   (knob glyph `M`), backed by `localStorage["hiveread:age-confirmed"]` plus a
   `hiveread:mature-changed` window event. Because the API list never contains
   `isAdult:true`, this toggle only changes local rendering of the already-returned rows.
5. Legal page anchor `#adult` (`/legal#adult`), text "เนื้อหา 18+".

**Recommendation for the app**: treat a series as adult when
`isAdult == true || ageRating == "EIGHTEEN_UP" || categories contains "ผู้ใหญ่"/"อีโรติก"`,
and expose a yaoi flag when `categories` contains `Yaoi มังงะวาย` or `วาย` or `Smut แฟนฟิค`.

---

## 6. Detail page

URL patterns: series `https://readaivel.com/content/<slug>`; episode
`https://readaivel.com/content/<slug>/<number>`.

API: `GET https://api.readaivel.com/series/<slug>` and
`GET https://api.readaivel.com/series/<slug>/episodes`.

Server-rendered RSC flight excerpt (`detail_the-invincible-man.html`, inside
`self.__next_f.push`, `\"` = JSON escaping):

```
\"slug\":\"the-invincible-man\",\"initialItem\":{\"slug\":\"the-invincible-man\",\"title\":\"…\",
\"type\":\"MANGA\",\"altTitle\":\"The Invincible Man (무적자)\",\"shortDesc\":null,
\"description\":\"$2d\",\"categories\":[\"ต่อสู้\",\"ดราม่า\",\"กำลังภายใน\",\"แก้แค้น\",
\"Manhwa มังงะเกาหลี\"],\"latestChapter\":81,\"isAdult\":false,\"ageRating\":\"ALL\",
\"originLanguage\":\"KOREAN_MANHWA\",\"completionStatus\":\"ONGOING\",\"extraProps\":[],
\"hue\":16,\"coverUrl\":\"https://cdn.readaivel.com/series/series-0ec936/cover-70870882.webp\",
\"heroImageUrl\":null,\"coverFocalX\":null,\"coverFocalY\":null,\"updatedAt\":\"…\",
\"lastEpisodePublishedAt\":\"…\",\"ratingAvg\":0,\"ratingCount\":0,\"viewCount\":34,
\"creatorUsername\":\"xiaoyun69\",\"creatorName\":\"จอมยุทธ์ราตรี\"}
```

Note: `categories` is the genre field (there is **no** `genres` key on this platform), and
`description` is **HTML** (a styled `<div>` block, sometimes 3–6 KB of inline CSS/HTML).

JSON-LD is also present: `@type=Book` with `name`, `alternateName`, `author.name`,
`genre[]`, `datePublished` (= `lastEpisodePublishedAt`), `dateModified` (= `updatedAt`), plus
a `BreadcrumbList`.

Field table:

| Field | JSON path / selector | Sample |
|---|---|---|
| Title | `data.title` | `บุรุษไร้พ่าย` |
| Alt title | `data.altTitle` | `The Invincible Man (무적자)` |
| Description | `data.description` (HTML) / `data.shortDesc` (mostly `null`) | `<div style="background:linear-gradient…">…</div>` |
| Cover | `data.coverUrl` | `…/series-0ec936/cover-70870882.webp` |
| Hero image | `data.heroImageUrl` (usually null) | `null` |
| Genres | `data.categories[]` | `["ต่อสู้","ดราม่า",…]` |
| Type | `data.type` | `MANGA` |
| Status | `data.completionStatus` | `ONGOING` |
| Origin | `data.originLanguage` | `KOREAN_MANHWA` |
| Age | `data.isAdult`, `data.ageRating` | `false`, `ALL` |
| Last chapter | `data.latestChapter` | `81` |
| Updated | `data.updatedAt`, `data.lastEpisodePublishedAt` | `2026-12-03T02:29:39.330Z` |
| Views / rating | `viewCount`, `ratingAvg`, `ratingCount` | `34`, `0`, `0` |
| Translator | `creatorUsername`, `creatorName`, `creatorAvatarUrl` | `xiaoyun69` |
| Chapters | `/series/<slug>/episodes` (see §7) | 81 rows |

---

## 7. Chapters

**Where**: RSC flight prop `initialEpisodes` on the detail page **and** the plain API
`GET https://api.readaivel.com/series/<slug>/episodes`. Order is **ascending by `number`**;
`data.latestChapter` equals the highest number. **No pagination / no load-more** — the full
list is returned (81 rows here, 335 for the largest novel seen).

Flight excerpt (trimmed, two rows: first free, last locked):

```
\"initialEpisodes\":[{\"number\":1,\"title\":null,\"priceCoins\":0,\"priceCurrency\":\"GOLD\",
\"publishedAt\":\"2026-11-28T12:04:47.801Z\"},
 {\"number\":2,\"title\":null,\"priceCoins\":0,\"priceCurrency\":\"GOLD\",\"publishedAt\":\"…\"},
 …
 {\"number\":81,\"title\":\"ตอนที่ 81\",\"priceCoins\":2,\"priceCurrency\":\"GOLD\",
\"publishedAt\":\"2026-12-03T02:29:38.853Z\"}]
```

There is **no `"premium":true` flag on this site** (unlike mangary): the paid marker is
`priceCoins > 0`. Distribution for `the-invincible-man`: 50 free (`priceCoins:0`), 31 locked
(`priceCoins:2`). Reader-side confirmation, `GET /reader/series/<slug>/episodes/81`:

```json
{"success":true,"data":{"episodeId":"cmx6xsg4m0aimqs01bu1weolz","seriesSlug":"the-invincible-man",
"seriesType":"MANGA","number":81,"title":"ตอนที่ 81","pageCount":0,"pages":[],
"locked":true,"priceCoins":2,"priceCurrency":"GOLD"}}
```

Field table:

| Field | JSON path | Sample (free row 1) | Sample (locked row 81) |
|---|---|---|---|
| Number | `number` | `1` | `81` |
| Title | `title` | `null` | `"ตอนที่ 81"` |
| Free vs locked | `priceCoins` (`0` = free) | `0` | `2` |
| Currency | `priceCurrency` | `GOLD` | `GOLD` |
| Published | `publishedAt` (ISO UTC) | `2026-11-28T12:04:47.801Z` | `2026-12-03T02:29:38.853Z` |
| Reader `locked` (meta) | `/reader/series/<slug>/episodes/<n>` → `locked` | field absent | `true` |
| Episode URL | `"/content/" + slug + "/" + number` | `/content/the-invincible-man/1` | `/content/the-invincible-man/81` |

**HTML list marker** (server-rendered rows, useful if scraping instead of the API):

- free row: `… | ตอนที่ 1 | 5 วันที่แล้ว | ฟรี | 5 วันที่แล้ว |` (literal text **`ฟรี`** = free)
- locked row: `… | ตอนที่ 81 | · ตอนที่ 81 | 12 นาทีที่แล้ว | <lock icon>2.00 | 12 นาทีที่แล้ว |`
  (lock SVG `lucide-lock` + price rendered as `2.00`)

Episode URL form is **`/content/<slug>/<number>`** (no `episode` segment) — confirmed in the
detail page anchors and the reader component's `g.push(\`/content/${slug}/${n}\`)`.

---

## 8. Reader (comic) — BLOCKED behind a Turnstile-gated guest session

The site reader page `/content/<slug>/<n>` is fully client-rendered; its RSC flight carries
only `{"slug":…,"episodeNumber":…}`. Images come from three API calls:

```
GET  {api}/reader/series/<slug>/episodes/<n>          # meta (public)
GET  {api}/reader/episodes/<episodeId>/pages?cursor=<i>&limit=<n>   # 403 without session
GET  {api}/reader/episodes/<episodeId>/strip          # long-strip mode, same gate
```

**Step 1 — meta (works anonymously).** `GET /reader/series/the-invincible-man/episodes/1`:

```json
{"success":true,"data":{"episodeId":"cmx0d4u2l3llhs101dqb0qp8b","seriesSlug":"the-invincible-man",
"seriesType":"MANGA","number":1,"title":null,"pageCount":18,
"pages":[{"index":0,"width":760,"height":9150},{"index":1,"width":760,"height":9190}, … ]}}
```

Note the geometry: 18 "pages" of **760 × ~9,000–10,000 px** — each index is already a long
vertical strip, not a normal manga page.

**Step 2 — page URLs (403).** `GET /reader/episodes/<episodeId>/pages?cursor=0&limit=3`
without credentials:

```
HTTP 403
{"success":false,"error":"ต้องยืนยันตัวตนก่อนอ่าน (guest session)"}
```

The client (`shared_2qqo1fdoqskbq.js`, module 60168) sends either
`Authorization: Bearer <hiveread_access cookie>` when logged in, **or**
`X-Guest-Session: <session>` where the session comes from:

```
GET  {api}/reader/turnstile      -> {"success":true,"data":{"siteKey":"0x4AAAAAA…","enabled":true}}
POST {api}/reader/guest-session  body {"turnstileToken":"<Cloudflare Turnstile token>"}
                                 -> {"success":true,"data":{"session":"…"}}
```

`enabled:true` with a live sitekey was confirmed. **There is no anonymous path to page
URLs.** I did not attempt to forge/bypass the token.

**Step 3 — how the URL is delivered** (once a session exists): each token is *obfuscated*,
not signed and not time-limited. Response `{tokens:[{index, seed, parts:[{order,data}]}]}`,
decoded client-side by:

```js
readerPageUrl(t) {                       // seed & parts are hex strings
  let key = hexToBytes(t.seed), out = "";
  for (const p of [...t.parts].sort((a,b)=>a.order-b.order))
    for (const [i,b] of hexToBytes(p.data).entries())
      out += String.fromCharCode(b ^ key[i % key.length]);
  return out;                            // absolute https URL
}
```

So there is no expiry to manage, but the URL is only obtainable through the gated call.
Images presumably live on `https://media.readaivel.com` (preconnect/dns-prefetch) — I could
not fetch one to confirm (no session), so **the chapter-image host is unverified**.

**Referer test** (done on the cover CDN, the images the app *will* load from cards):

| Request | Status | Type | Notes |
|---|---|---|---|
| `GET cdn.readaivel.com/...-w384-v2.webp` no Referer | `200` | `image/webp` | `Cache-Control: public, max-age=31536000, immutable` |
| same + `Referer: https://readaivel.com/` | `200` | `image/webp` | identical 28,808 bytes |

→ **Covers need no Referer.** No token/signature on cover URLs; `-w384-v2`/`-w640-v2`
suffixes are just resize variants (base `coverUrl` also returns the original).

**Reader UI modes** (useful for the app): `hiveread:reader-mode` = `all` (continuous scroll)
or `paged`; preload window `hiveread:reader-preload` ∈ {0,3,5,7,∞}; long-strip mode uses
`/strip` and renders slices.

---

## 9. Novels

- Section: `https://readaivel.com/discover/novel?page=N` (956 titles, 40 pages, client grid).
  Series page is the same route, `/content/<slug>` (e.g. `/content/the-forgotten-field-novel`).
- `type: "NOVEL"`, `originLanguage` often `THAI`.
- Reader meta is the same endpoint and returns **`pageCount: 1`, `pages: [{index:0,…}]`**:

```json
{"success":true,"data":{"episodeId":"cmuab2s1fk8a8pd01eof8ver4","seriesSlug":"the-forgotten-field-novel",
"seriesType":"NOVEL","number":1,"title":"บทนำ","pageCount":1,
"pages":[{"index":0,"width":null,"height":null}]}}
```

- **Text delivery**: the site's novel reader (`F({url})` in the reader chunk) calls
  `fetch(urlFor(0)).then(r => r.text())` and injects the result with
  `dangerouslySetInnerHTML` inside a `prose` container. So a novel chapter is a **single
  HTML document** whose URL comes from the *same* `readerPageUrl` token pipeline — i.e.
  `page index 0` is an `.html` document, not an image. Consequence: novel text sits behind
  the **same Turnstile guest-session gate** as comic pages.
- The document is styled HTML (`<div style=…>`, inline `font-family` names such as
  `Sarabun`/`Kanit`, theme selection on the client) — the app should strip tags to plain
  text or render sanitized HTML.

---

## 10. Dates

| Where | Format | Meaning |
|---|---|---|
| API: `updatedAt`, `lastEpisodePublishedAt`, `publishedAt` | `2026-12-03T02:29:38.853Z` (ISO 8601 UTC, ms) | absolute, authoritative |
| Latest-grid card | `ตอนที่ 81 · 8 นาทีที่แล้ว` | "8 minutes ago" (relative) |
| Latest-grid card, older | `12 ชั่วโมงที่แล้ว`, `5 วันที่แล้ว` | "12 hours ago", "5 days ago" |
| Detail episode row (free) | `ตอนที่ 1 | 5 วันที่แล้ว | ฟรี` | relative + free label |
| Detail episode row (locked) | `ตอนที่ 81 | 12 นาทีที่แล้ว | 2.00` | relative + coin price |
| JSON-LD `Book` | `datePublished`, `dateModified` ISO | = lastEpisodePublishedAt / updatedAt |

Thai relative units seen: `นาทีที่แล้ว` (minutes ago), `ชั่วโมงที่แล้ว` (hours ago),
`วันที่แล้ว` (days ago). No absolute Thai dates were rendered on cards/episodes; the app
should use the ISO values from the API.

---

## 11. Gaps / risks / open questions

1. **Reader gate is the make-or-break.** `GET /reader/episodes/<id>/pages` needs a
   `X-Guest-Session` minted by `POST /reader/guest-session` with a Cloudflare **Turnstile**
   token (`/reader/turnstile` → `enabled:true`). A Dart HTTP client cannot produce it. Only
   a WebView (which the app already has for Cloudflare) can, and even then the session must
   be handed to Dart for the API calls — or all reading must happen inside the WebView.
   Until this is proven end-to-end, treat comic pages and novel text as **unavailable**.
2. **Chapter image host unverified** (`media.readaivel.com` is only a preconnect). Whether
   media URLs need a Referer, and their token lifetime, could not be tested.
3. **`/series` is a 2.4 MB (br) / 14 MB (raw) response.** Fine as a cached catalog, but the
   app must not refetch per page. There is no server-side paging or filtering for the
   catalog (verified: `page`, `limit`, `type`, `category`, `sort` are ignored).
4. **Adult content is never in the anonymous list** (`isAdult:false` on all 5,145). The only
   public 18+ signal is `ageRating:"EIGHTEEN_UP"` (14 titles) plus the `ผู้ใหญ่`/`อีโรติก`
   genre tags (700/366). The header's 18+ toggle is client-side
   (`hiveread:age-confirmed`) and cannot reveal rows the API does not return.
5. **Genres are Thai display strings**, and three category slugs are opaque (`c-<hex>`), so
   slug ↔ name mapping must come from `/categories`.
6. **Descriptions are large HTML blocks** (inline CSS); the app should sanitize/strip.
7. Politeness: `robots.txt` (Cloudflare-managed) disallows `/search` and `/api/` for
   crawlers; a normal user-triggered app request is a different case, but keep the request
   rate low. ~40 page/API requests plus static JS chunks were used for this research.
8. API error shape is uniform: `{"success":false,"error":"<Thai message>"}` with HTTP
   status (404/403). Express-style 404 body: `{"success":false,"error":"Cannot GET <path>"}`.

---

## 12. Captures

All under `C:\Users\jamej\AppData\Local\Temp\sc-probe\readaivel\`:

| File | What it is |
|---|---|
| `home.html` | Pre-existing homepage capture (~385 KB, latest grid + hero) |
| `discover_comic.html` | `/discover/comic` (Suspense placeholder + alphabetical index, `หน้า 1 จาก 175`) |
| `discover_novel.html` | `/discover/novel` |
| `discover_p2.html` | `/discover/comic?page=2` |
| `discover_yaoi.html` | `/discover/comic?category=yaoi` (identical server HTML — param ignored) |
| `detail_the-invincible-man.html` | Series page with `initialItem` + `initialEpisodes` flight data |
| `game_of_shame.html` | Second series page (isAdult:false, 179 KB) |
| `ep1.html` | Free episode reader page `/content/the-invincible-man/1` (client shell only) |
| `search.html` | `/search?q=cat` (client shell) |
| `sitemap.xml`, `sitemap_pages.xml`, `robots.txt` | Route inventory (only `/`, `/discover/*`, `/board`, `/news`, `/legal`, `/download`, `/@user`) |
| `headers_home.txt`, `hdr_reader.txt`, `hdr_img_no_ref.txt`, `hdr_img_ref.txt`, `hdr_ts.txt` | Response headers (CF, cookies, image Referer test, turnstile) |
| `api_root.txt` | `GET api.readaivel.com/` → `{"status":"ok","service":"hiveread-api",…}` |
| `api_series.txt` / `series_full.json` | Full catalog, 5,145 items, sorted by `lastEpisodePublishedAt` desc (13.96 MB raw / 2.41 MB br) |
| `api_detail.json`, `api_episodes.json` | `/series/the-invincible-man`, `/series/the-invincible-man/episodes` (81 rows: 50 free / 31 × 2 coins) |
| `api_categories.json` / `cats.txt` | 117 genre tags (slug + Thai name) |
| `api_search.json`, `api_search_novel.json`, `api_search_p2.json`, `api_s_p2.json`, `api_s_l5.json` | Search + paging tests |
| `api_empty_search_page_1_limit_24.json`, `api_feed_novel_p1.json` | Empty-`q` search (paginated but unordered) |
| `api_reader_meta.json` | Free episode meta: `episodeId`, `pageCount:18`, `pages[{index,width,height}]` |
| `api_locked_meta.json` | Episode 81 meta: `locked:true`, `priceCoins:2`, `pageCount:0` |
| `api_novel_meta.json` | Novel episode meta (NOVEL, 1 page, title `บทนำ`) |
| `api_tokens.json` | 403 guest-session gate on `/reader/episodes/<id>/pages` |
| `api_turnstile.json` | `{"siteKey":"0x4AAAAAA…","enabled":true}` |
| `api_r18.json` | A title with `ageRating:EIGHTEEN_UP` but `isAdult:false` |
| `flight_*.txt` | Reconstructed RSC flight payloads (home/detail/episode/search/discover) |
| `chunk_3wjz4yd0z4wk0.js` | Reader page chunk (reader modes, `pages` usage, novel HTML render) |
| `shared_2qqo1fdoqskbq.js` | API client module 60168 (endpoints, guest session, `readerPageUrl`) |
| `shared_*.js`, `chunk_turbopack.js` | Other Next chunks used to locate the API client |
| `flightdump.py`, `shape.py`, `stats.py` | Offline analysis helpers (read-only) |
