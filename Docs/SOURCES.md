# Sources — per-site reference

One row per seeded source: which adapter talks to it, what its markup
looks like, and what breaks on it. Everything here was probed against the
live sites; when a site changes, update this file **and**
[PLAN_NOTES.md](./PLAN_NOTES.md) in the same batch.

27 sources are seeded and since db v9 (2026-10-23) **all of them ship
enabled** — the WAF ladder made the last two Cloudflare-blocked ones
reachable. Five universes (`app/lib/data/sources/source_registry.dart`):
the main feed (11), the Search Mix tab (4), the Doujin 18+ page (5), the
Webtoon tab (1: webtoons.com/th) and the Bookstore tab (6 coin shops,
free chapters only) — db v15/v16 (2026-12-03). A source belongs to
exactly one universe: the main feed walks `isNormalSource()`, which
excludes every scoped id. Adult/mix/bookstore titles never appear in the
main feed and vice versa.

## At a glance

| Site | Scope | Adapter | Live | Grid feed | Search | Notes |
|---|---|---|---|---|---|---|
| go-manga.com | main | Madara (ts) | ✅ | ✅ family A | ✅ | |
| slow-manga.net | main | Madara (ts) | ✅ | ✅ family B | ✅ | grid is chapter-linked; 2026-11-07: True ISP resolver NXDOMAINs the host — the app's DoH fallback (SafeHttp/DnsFallback) rides through it |
| up-manga.com | main | Madara (ts) | ✅ | ✅ family A | ✅ | 2026-10-24: search rides the WAF ladder (was 403 pre-ladder) |
| dark-manga.com | main | Madara (ts) | ✅ | ✅ family A | ✅ | 2026-10-23: whole site behind the challenge — the WAF ladder's webview tier auto-solves it; 2026-10-24: search re-enabled on the same clearance |
| fin-manga.com | main | Madara (ts) | ✅ | ✅ family A | ✅ | archive order drifts A–Z; 2026-10-23: WPFC lazy covers (data-wpfc-original-src) |
| bully-manga.com | main | custom (Next.js) | ✅ | ✅ (`/genres/all` + paging, relative stamps) | ✅ | rebuilt on Next.js (seen 2026-12-06); adapter rewritten — see the bully section |
| nekopost.net | main | JSON API | ✅ | n/a (API) | ✅ | the only novel carrier |
| nano-manga.com | main | Madara (classic) | ✅ | ✅ | ✅ | added 2026-10-28; 2026-12-06: 301s a no-match search to its homepage — a redirected search is treated as empty |
| oremanga.net | main | custom (Next.js) | ✅ | ✅ (`/latest` + paging, absolute stamps) | ✅ JSON API | rebuilt on Next.js (seen 2026-12-06); adapter rewritten in `e2a8d8e` — see the oremanga section |
| madoo-manga.com | main | Madara (ts) | ✅ | ❌ (no time labels) | ✅ | added 2026-11-03; archive-order feed |
| 1668manga.com | main | Madara (ts) | ✅ | ✅ family B | ✅ | added 2026-11-03; reader data hides in base64 CF scripts |
| mangary.com | MIX | Toonary (Next.js) | ❌ | ✅ | ✅ | normal+18+ mixed; yaoi filtered by default |
| whytoon.com | MIX | Toonary (Next.js) | ❌ | ❌ (no genre pages) | ✅ | BL-heavy; same adapter as mangary |
| niceoppai.net | MIX | custom WP | ✅ | ✅ (unix-sec data-ago) | ✅ POST-only | added 2026-11-03; Adult category in catalog → Mix scope |
| inu-manga.net | MIX | Madara (ts) | ✅ | ✅ family B | ✅ | added 2026-11-04; plain ts config — manga+manhwa+manhua mix |
| ntr-manga.net | Doujin | Madara (ts) | ✅ | ❌ custom grid | ✅ | its own grid markup — not parsed |
| hentaithai.net | Doujin | custom one-shot | ✅ | n/a | ❌ | one-shot; thread page = reader |
| doujin-lc.net | Doujin | Madara (classic) | ✅ | n/a | ✅ | cronet lane unlocks it (2026-10-23); enabled since db v9 |
| miku-doujin.com | Doujin | custom one-shot | ✅ | n/a | ❌ | cronet lane unlocks it (2026-10-23); enabled since db v9 |
| manghaha.com | Doujin | custom WP | ✅ | ✅ (relative stamps) | ✅ | added 2026-11-03; manhwa-heavy |
| webtoons.com (th) | Webtoon | custom HTML | ✅ | ✅ (day schedule + Canvas) | ✅ | added 2026-12-03; free Originals + Canvas; Referer-only image CDN |
| kairew.com | Bookstore | custom JSON+Inertia | ✅ | ✅ | ✅ | added 2026-12-03; free = `price_type:"free"`; episode images need the session cookies + reader-page grant |
| readtoon.com | Bookstore | RSC flight + tRPC | ✅ | ✅ | ✅ | added 2026-12-03; free = `isPaid:false`; pages via a guest AES exchange; 18+ catalog behind the guest age cookie |
| pengi.co | Bookstore | Nuxt (nuxtshop) | ✅ | ✅ | ✅ | added 2026-12-03; free = `sell:false`; Cloudflare-fronted (WAF ladder) |
| duckki.net | Bookstore | Nuxt (nuxtshop) | ✅ | ✅ | ✅ | added 2026-12-03; same adapter as pengi |
| readrealm.co | Bookstore | JSON API + RSC | ✅ | ✅ | ✅ | added 2026-12-03; free = `book_chapter_price:"0"` |
| chaply.net | Bookstore | JSON API | ✅ | ✅ | ✅ | added 2026-12-03; free = `isFree`; novels are font-ciphered (PUA table ported) |

"Grid feed" = whether the site renders a server-side recent-updates grid
that the v1.3.0 grid-head feed can read for exact order + live relative
stamps. See [ARCHITECTURE.md](./ARCHITECTURE.md) → "the update feed".

The grid column was verified by live probe on 2026-10-22 (counting the
`.bsx` tiles, `.fivtime` pills and `.epxdate` stamps each homepage
actually renders).

## The ts theme (go / slow / up / dark / fin, ntr)

One shared adapter (`app/lib/data/sources/madara/`), configured per site in
`configs.dart`. Two grid-label families are parsed today:

- **Family A** — `.chfiv` tiles with a `.fivchap` / `.fivtime` pill. The
  bare label ("6 ชั่วโมง", "2 นาที") is the precise age. The series link
  is `.tt a[title]` (the anchor is INSIDE `.tt`, not wrapping it — this
  trips up fixtures). go / up / dark / fin use this.
- **Family B** (slow-manga) — `.epxdate` on a chapter-linked tile. The
  stamp belongs to the CHAPTER, so it is borrowed onto the matching
  archive tile by normalized title.

Both are parsed by `Source.recentStamps()` and `parseRelativeStamp()`
(`app/lib/core/utils/thai.dart`). A third variant (ntr-manga) exists but
is not parsed — see the per-site quirks below.

The labels are relative to the page's **cache-generation time**, not the
fetch time: the ts homepages ride WP Fastest Cache behind the Cloudflare
edge (`max-age=16070400`), so the served copy can be ~a day old and a
"24 วินาที" in it is 24 s before generation (2026-10-23 user report —
fin/up cards stuck at "24 วินาที" for days). `recentStamps()` anchors
the labels at the response's `Last-Modified` (probed equal to the
plugin's own "file was created" comment), falling back to `Date − Age`
and then to fetch-now — see `core/utils/page_time.dart` and PLAN_NOTES
2026-10-23.

### Per-site quirks

- **slow-manga** — series URLs live under `/manga/{slug}/`; the grid is
  chapter-linked, so stamps are borrowed by title.
- **go-manga** — series URLs are `/<slug>/` (no prefix).
- **up-manga / dark-manga** — `?s=` (search) sits behind a Cloudflare
  challenge (plain 403 pre-ladder, 2026-10-17). Since the WAF ladder
  escalates the HOST on the CF-signed 403, search rides cronet/webview
  like every other page — `searchSupported` is `true` again (2026-10-24).
- **fin-manga** — `/manga/?order=update` intermittently serves A–Z
  instead of newest-first. The homepage grid is the reliable order
  source, which is exactly why v1.3.0 leads with it.
- **ntr-manga** — ts theme, but its tiles carry no type badges and its
  details are untyped (shown as plain Manga). Its homepage DOES render a
  recent-updates grid, but in its **own** markup — `div.ntr-upd-grid` with
  `ntr-upd-card` tiles and an `ntr-upd-eptime` stamp ("8 นาทีที่แล้ว"),
  not the ts `.bsx` / `.fivtime` shape. The Madara parser finds nothing
  there, so the Doujin feed on ntr-manga still uses the archive order.
  Supporting it is a small, self-contained follow-up (a third grid
  family) — the stamps are already in a parseable form.

### The date-only anchor rule (why no fixed time works)

ts chapter rows carry **date-only** timestamps (no time-of-day) rendered in
a **lagging site timezone**. Verified live on 2026-10-22: go-manga's
`solo-leveling` chapter list has 206 `.chapterdate` cells, every one of
them "November 18, 2025" — no time component anywhere. go-manga's
chapter from 6 hours ago reads "Oct 21"; dark-manga's chapter from 2
minutes ago reads "today". No
single anchor is correct on all sites, so date-only strings are anchored
at **local 20:00** (`_dateOnlyMs`) as the best compromise for the evening
drop cluster — and the grid stamps are what the user actually sees, so
the feed shows the grid's time, not ours.

`parseSiteDate` (needs a "ที่แล้ว/ago" marker for relative text) is for
absolute/relative dates; `parseRelativeStamp` (bare labels allowed) is
for grid pills only. Mixing them up is how a date ends up a phantom day
old.

## Custom engines

### bully-manga.com — `app/lib/data/sources/bully/`

Rebuilt on Next.js App Router (probed live 2026-12-06; the old static
engine's `.mc-*`/`.sh-*` selectors and `IMAGE_MAP` count 0). Parsers live in
`bully_parse.dart`:

- feed: `/genres/all`, page N `/genres/all/<N>`. **Never use `?page=`** —
  it serves page 1 again. ~20 tiles per page, the site's own update order
  (no popularity ordering).
- cards: `article.card[data-slug]` — `div.card__cover img` (`data-src` on
  lazy cards, `src` is `/static/images/default-cover.webp`; `.avif`
  candidates are skipped), `h3.card__title a` = title + `/<slug>`,
  `p.card__meta` = type + country ("มังงะเกาหลี", "มังงะจีน", "มังงะ ·
  ต่อสู้"), `.cc--flag[aria-label]` = country, `span.card__ch.num` = latest
  chapter hint ("ตอน 27"), `div.card__eps a.card__go` = newest chapters
  (`b.num` + relative `<span>` "วันนี้"/"5 วัน"). No 18+ badge was seen on
  probed pages; a card carrying one is still marked `isAdult`.
- search: `/search?keyword=<q>&page=<N>` — server-rendered cards, same
  markup. Results are series only (chapter-shaped hrefs are skipped
  defensively).
- detail: `/<slug>` — `h1.d-title` has a `span.d-title__pre` prefix
  ("มังงะ เรื่อง ") to strip, `a.status.d-type` = type (href
  `/genres/<Term>`), `a.chip` = genre tags, `p.d-sum` = synopsis (literal
  `**` bold markers are stripped), `.d-cover img` = cover, `dl.d-stats` =
  rating / total chapters / views / absolute `<time>`. The chapter panel is
  a **server-rendered window** (~20 newest rows); the page's own total
  ("ตอนทั้งหมด" / `small.num` "1,200 ตอน") fills the rest by the permanent
  `/<slug>-ep<N>` URL pattern (4-digit zero padding, `ep0001`). No status
  field is rendered, so `status` stays null.
- genres: `/genres/<Term>[/<N>]`; the menu is the facet nav's
  `a[href="/genres/<Term>"]` links (`all` is the feed, not a genre).
- pages: the ordered list lives in the RSC flight payload — join the
  `self.__next_f.push([1,"…"])` chunks and read `"images":["/img/backcat/
  <slug>-ep<N>_<page>.jpg", …]`. The rendered `<img class="pg">` tags are
  placeholders pointing at `/static/brand/bully-logo-512.webp` and must
  never reach the reader. Paths are permanent (no signature/expiry).
- stored chapter URLs from the old site already match `/<slug>-ep<N>`, so
  there is no rewrite shim.

**Open:** the feed's relative labels ("วันนี้", "N วัน") are anchored at
fetch time — a browse age chip can drift if the feed is cached, same
approximation as the old adapter (`recentStamps` is a hint only).

### nekopost.net — `app/lib/data/sources/nekopost/`

A JSON API, not HTML. Two live payload shapes matter:

- `POST /api/handler/cinfo` with `{p, c}` → decrypted via the app's own
  `nekopost_crypto.dart`. The decrypted payload has keys
  `[projectId, chapterId, chapterNo, pageItem, pageCount]`.
  **Path moved 2026-10-28**: the site rebuilt onto a SvelteKit frontend
  whose bundle calls `www.nekopost.net/api/handler/cinfo` — the bare
  `/handler/cinfo` answers 404 and every chapter open failed. Crypto
  unchanged (CryptoJS passphrase `AeyTest`, OpenSSL salted format).
- In a page item, **`pageNo` is an int** (not a String) and **`fileName`
  is the real key** (`pageName` does not exist). `width`/`height` ride
  along as extra metadata. The old `as String?` casts threw and the
  reader spun forever — see PLAN_NOTES 2026-10-18. **2026-10-28:**
  `pageName` may now be a FULL image URL (`fs?…/collectManga/…`) — the
  adapter prefers a non-empty `pageName` (mirrors the site's own reader)
  and only prepends the collectManga base to bare names.

Novels use `novelContent` when `pageText` is absent. Listings already
carry stamps, so `recentStamps()` is a no-op here.

### nano-manga.com — Madara config (main feed)

Classic Madara layout (same family as doujin-lc): `.c-tabs-item` rows,
`/manga/page/N/` archive, series under `/manga/<slug>/`, working `?s=`
search (probed 2026-10-28). Added as a `madaraConfigs` entry with
`classicLayout: true` — no dedicated adapter.

Theme is Madara 6.8 (2026-11-01 probes): the detail page ships an EMPTY
`#manga-chapters-holder` and the chapter list arrives via POST
`{seriesUrl}ajax/chapters/` (same `li.wp-manga-chapter` rows; the date
rides in the sibling `.chapter-release-date a` title attribute,
"9 ชั่วโมง ago"). The synopsis is a plain `post-content_item` whose
heading reads "Summary" — NOT `.description-summary`. `detail()`
auto-falls back to the ajax POST when the page has no chapter rows and
the holder is present. Dates: newest ~2 rows carry the relative
`c-new-tag` title attribute ("9 ชั่วโมง ago"), older rows the span text
`17/10/2026` (d/m/Y). The `/manga/` archive tiles themselves list each
series' newest 1-2 chapters with ages (`.chapter` + `.post-on`) —
`parseClassicRows` stamps chapterCountHint + lastUpdatedMs from the
tile, so the feed shows dates without a detail fetch.

### mangary.com / whytoon.com — `app/lib/data/sources/toonary/`

One adapter, per-site configs (`configs.dart`). Both are Next.js
App-Router sites on the "Toonary" platform:

- listing: mangary `/latest?page=N` (cards carry genre chips — the Mix
  tab's yaoi filter reads them); whytoon `/browse/page/N`.
- detail `/content/<slug>`: title/description/cover from the HTML;
  chapters + genres ONLY in the flight payload
  (`self.__next_f.push([1,"…"])` chunks) — first non-empty
  `"episodes":[…]` array = main series, first non-dictionary
  `"genres":[…]` = series tags. `premium:true` episodes are EXCLUDED
  (coin-locked, no bypass).
- reader: mangary `/content/<slug>/episode/<no>`, whytoon
  `/content/<slug>/<no>`; images from the flight `"images":[…]` array
  (whytoon relative → `https://gd.whytoon.com/`).
- search: server-rendered `?q=` on the listing route (probed 2026-11-01;
  /search itself 404s) — mangary `/latest?q=…&page=N`, whytoon
  `/browse(/page/N)?q=…`; same card parser as the feed, yaoi filter
  applies. Genre pages: mangary `/latest/<term>`, whytoon none.
- type: ALWAYS 'manhwa' (platform truth — vertical webtoons only). Do
  not re-introduce a genre-derived type: mangary files Korean webtoons
  under its "Manga - มังงะญี่ปุ่น" category.
- toondee.com runs the same platform but ships NO server-side chapter
  or image data (client-only, RSC-header request empty) — not addable
  without a session API; excluded 2026-10-28.

### oremanga.net — `app/lib/data/sources/oremanga/` (main feed)

Rebuilt on **Next.js App Router** (re-probed live 2026-12-06; the
2026-11-03 WordPress theme is gone — every old selector counts 0, old
chapter URLs 404). Server HTML + the RSC flight payload carry everything;
parsers live in `oremanga_parse.dart` (listings/search/detail/legacy URLs)
and `oremanga_reader.dart` (chapter page list).

- series `/manga/<slug>` (old `/series/<Slug>/` 301s here), chapters
  `/manga/<slug>/chapter-<n>`. Chapter numbers may be decimal
  (`chapter-4.5`).
- feed: `/latest` + `/latest/page/N` — 24 tiles per page of
  `li > a[href="/manga/<slug>"]` (cover `<img>` wrapped in
  `/_next/image?url=<encoded>`, title `span.line-clamp-2`, Thai type badge
  `span.absolute` under the thumb, short chapter `<ul>` whose first row
  gives the hint and an absolute `<time dateTime>`). The homepage renders
  only the first 12 of the same listing, so page 1 uses `/latest` (paging
  from the homepage would skip entries 13–24). `popular` is ignored.
- search: GET `/api/v1/search?q=<q>&page=N` → JSON
  `{"hits":[{"slug","titleTh","titleEn","type","latestChapter",
  "contentRating","cover","lastChapterAt"}],…,"hasMore"}` (24/page).
  `/?s=` is DEAD (returns the homepage) and `/search` is a client-only
  shell — do not go back to HTML search. `contentRating` `all|15|18`;
  only `18` sets `isAdult`.
- genres: `/genre/<term>` + `/genre/<term>/page/N` — cover cards with an
  `h3` title and the site's own `18+` badge. `genres()` scrapes the
  footer `/genre/` menu (some terms are the site's hex-encoded Thai
  slugs, passed through verbatim).
- detail `/manga/<slug>`: `h1` title, the `<p>` immediately before it is
  `<type> · <status>` in Thai (`มังงะ/มังฮวา/มังฮัว · กำลังออก/จบแล้ว`),
  `div.series-cover img` cover, `p.whitespace-pre-line` synopsis (empty
  on titles without one), `rounded-full` `/genre/` chips are the tags.
  **Hidden-chapter rule:** the panel
  `section[aria-labelledby="chapters"]` server-renders only a window
  (here 10–39 plus the "อ่านตอนแรก" hero link to chapter 1) while
  `#chapters .tnum` carries the true total ("ตอนทั้งหมด 39"). The parser
  synthesizes every missing integer up to the largest listed number as
  `/manga/<slug>/chapter-<n>`, no date — a wrong guess fails alone in the
  reader (chapter-8/9 URLs verified 200).
- reader: the RSC payload's
  `{"data":{"chapter":{"access":"free"},"pages":[{"index","src","saver",
  "puzzle"}]}}` is the source of truth. Only `access == "free"` chapters
  are used; `puzzle != null` pages are dropped (obfuscated — never
  requested or decoded); `src` URLs come back in `index` order. Only
  page 1 is server-rendered as `<img data-pg="0:0" src>`; the rest are
  empty `<div data-pg>` placeholders, so `.reader-area-main` is gone and
  an `img` sweep would yield exactly one page. Fallback when the page
  carries no chapter record: those `<img data-pg>` tags.
- images: `img.oremanga.net/YYYY/MM/<bucket>/<hash>.jpg` — permanent, no
  signature; 200 with or without a Referer (probed 2026-12-06).
- legacy rows: chapter URLs stored before the rebuild
  (`/<slug>/<n>-<slug>/`) answer 404 and are rewritten in `pages()` to
  `/manga/<slug>/chapter-<n>`.

### madoo-manga.com / 1668manga.com — Madara configs (main feed)

Same ts family as slow/up/dark/fin end to end (added 2026-11-03,
probed live): `/manga/` `.listupd .bsx` archive + `/manga/page/N/`,
`?s=&post_type=wp-manga` search, `h1.entry-title` / `.tsinfo .imptdt` /
`.mgen` / `.eph-num .chapternum|.chapterdate` detail. Plain `madaraConfigs`
entries — no dedicated adapter.

- madoo labels its imptdt rows in ENGLISH ("Status/Type"); 1668
  LOCALIZES them ("สถานะ/ประเภท") — the ts detail parser accepts both.
- 1668's chapter page hides the reader payload in Cloudflare data-URI
  scripts (`<script src="data:text/javascript;base64,…">` containing
  `ts_reader.run(… "images":[…])`); `pages()` decodes every base64
  blob on the page and scans the decoded text too. Images live on
  `img.168toon.com`.
- **`img.168toon.com` hotlink-bans its own origin** (2026-11-04,
  user report: every page of Murim's Debt King chapters 1-3 showed
  "can't load this page" while ch25 worked): the CDN answers 403
  "error code: 1011" to ANY request whose headers include a Referer on
  the legacy `/Manga/…/N.jpg` paths (older chapters); the dated
  `2026/MM/DD/<hash>.webp` paths tolerate one. No-Referer fetches work
  for both, so the 1668manga config sets `noImageReferer` —
  `MadaraSource.imageReferer` returns null and page images are fetched
  referer-less. The cover CDN (`cdn.1668manga.com`) accepts a Referer,
  so covers are unaffected.
- 1668's homepage grid renders `.epxdate` stamps (family B); madoo's
  grid carries no time labels → archive-order feed for it.

### inu-manga.net — Madara config (Search Mix)

Same ts family as madoo/1668 end to end (added 2026-11-04, probed live):
`/manga/` `.listupd .bsx` archive + `/page/N/`, `?s=` search
(`.bsx` results), `h1.entry-title` / `.tsinfo .imptdt` (THAI labels —
สถานะ/ประเภท, already supported) / `.eph-num .chapternum|.chapterdate`
detail, plain inline `ts_reader.run(… "images":[…])` pages on
`img.inu-manga.net`. Plain `madaraConfigs` entry — no dedicated adapter.
Carries a manga+manhwa+manhua mix (homepage tile badges: 42 Manhwa /
38 Manga / 7 Manhua → pills `manhwa, manga, manhua`); no `/genre/`
links on the archive, so the genre picker is empty for it (detail tags
still parse where `.mgen` renders). MIX scope per user request.

- **TWO reader layouts live side by side** (2026-11-05, user report:
  reading "Aru Hi, Damin…" ch9 from Inu opened the NICEOPPAI copy —
  the reader had silently fallen back). Newer chapters ship the inline
  `ts_reader.run` payload; uploads from before the theme's migration
  (e.g. May-2025) ship NO ts_reader at all — plain `<img src>` tags
  inside the ts theme's ORIGINAL `#readerarea` container, plus a packed
  eval'd sprite-zoom script (display layer, not data — ignore it).
  `pages()` fallback order: ts_reader images array → `.reading-content
  img` (classic Madara) → `#readerarea img`.

### niceoppai.net — `app/lib/data/sources/niceoppai/` (MIX scope)

NOPOrange theme (added 2026-11-03, probed live). Mix scope because the
category cloud includes Adult/yaoi — the yaoi filter applies to its
searches like every Mix source (tiles carry no genres, so the filter
only matches after detail data lands).

- feed: `/manga_list/all/any/last-updated/<page>/` — `.fcard.panel`
  tiles; the newest `.fcard__ch` row's `.ago` carries an ABSOLUTE
  unix-seconds stamp in `data-ago` (parse × 1000). Cover paths contain
  literal spaces → encode as %20.
- search: POST `/manga_list/search/` with
  `cmd_wpm_wgt_mng_sch_sbm=Search` + `txt_wpm_wgt_mng_sch_nme=<q>` —
  the theme reads `$_POST` only (GET variants render "Search result of
  ''"). Cloudflare now challenges POSTs from EVERY non-browser client —
  curl, Dart, and even a real Chrome `fetch()`/form navigation get
  "Just a moment…" (re-probed 2026-11-04 after the user reported the
  search dead) — so the POST rides the full ladder: direct → cronet
  (Chrome TLS) → the WebView tier, where a challenged relay POST falls
  back to a real WebView form post (`WebviewGate.postForm`, the only
  client shape the zone trusts). Single page.
- detail `/<Title-Slug>/`: `h1`, itemprop cover img, `.chip--genre`
  genres (exact Manhwa/Manhua/Manga chip = type), `p.series__syn`,
  `.series__facts .fact` rows (สถานะ/ตอนทั้งหมด), `.chrow` chapter rows
  (`data-ch` = number, `.chrow__d` "Sep 20, 2026"). NOTE: the page
  server-renders only the newest ~70 rows; a longer series' older
  chapters arrive via the site's own JS and are NOT fetched (v1
  limitation).
- reader `/<Title-Slug>/<n>/`: `#image-container img[src]` on
  `image7.niceoppai.net`, server-rendered.
- genres: `/manga_list/` sidebar `a[href*="/manga_list/category/"]`;
  browseGenre `/manga_list/category/<Term>/` (single page).

### manghaha.com — `app/lib/data/sources/manghaha/` (Doujin 18+)

"obito" bootstrap theme (added 2026-11-03, probed live). Manhwa-heavy
adult site.

- feed: homepage grid `/?page=N` — `.latest-item-contain` tiles (thumb
  link, `.title a`, newest `.last .d-flex` row = chapter label + Thai
  relative `<small>` stamp). The SAME tile family serves
  `/search/?s=<q>` and `/tag/<name>/` pages — one parser for all three.
- detail `/<slug>/`: `h1.manga-title` reads "อ่านมังงะ <title> แปลไทย"
  (strip prefix/suffix), `img.manga-thumb` cover,
  `.manga-content-heading/.manga-content-value` label rows (สถานะ),
  `.description` (text OUTSIDE the embedded `.tag-list`; "No Story" =
  empty), chapters `.ep-list .ep-item` (`.ep-heading` label,
  `.ep-time` relative stamp).
- reader `/<series>/<chapter>/`: `.manga-image-contain img.page-img`,
  server-rendered, in order.
- genres: homepage `/tag/` links; browseGenre `/tag/<name>/` (single
  page).

### hentaithai.net — `app/lib/data/sources/hentaithai/`

A forum-style community site, not WordPress:

- listing: the homepage is a LANDING page (30 `a.number-even`/`odd`
  cards + a "see all" button). The real feed is the `/page-<N>` chain
  that button points at (2026-10-23): `/page-1814` = newest 24 threads,
  `/page-1813` the next-older 24 — descending page numbers. `latest()`
  learns N from the homepage link once per session and walks down;
  feed cards are `a.col-6.col-md-3` (title attr, style-block cover) —
  a different family from the landing grid. The `/prev-<id>` /
  `/next-<id>` links are per-thread JS navigation that 404 on direct
  GET, not pagination.
- search: NOT implementable (2026-11-04 deep probe) — the site's form
  is a Google Programmable Search widget (`cx=bc72584f2ccd6c0fd`) whose
  engine returned ZERO results even in a real desktop Chrome for every
  query tried (test/a/นรก); the widget's results XHR carries a session
  `cse_tok`, and the `/search/?q=` page the widget ships on lives on
  hentaithai.com — a host serving an INVALID TLS certificate the app
  can never accept. `search()` returns an EMPTY result, never a throw
  (a throw rendered the source's search row with a red "failed" dot on
  every Doujin-page search, which read as a bug).
- the thread page IS detail + reader in one: every page image is inline
  (`img[src*="hentaithai.net/"]` on the s1 CDN). One-shot → one chapter.
- tag browse (`/tag-<id>`) shares the col-6 card family but exposes no
  server-side pagination — page 1 only.

### miku-doujin.com — `app/lib/data/sources/miku/`

WordPress with a fully custom "inz" theme:

- listing: homepage + `?page=N` — cards are `a.inz-a`, the title in
  `.inz-title`/`.inz-title-sm`, the cover in `img.inz-img-thumbnail`
  (lazy `data-src`). **Pagination param is `?page=` (2026-10-28):** the
  theme's own "older" link is `?page=2`; the old `?paged=N` still
  answers 200 but renders a COPY of page 1, which stalled the feed
  after the first screen (dedup ate the duplicates).
- search: POST `/controller/search/general/` with `keysearch=<q>` —
  the endpoint the theme's own header search box injects via its
  inline `search()` (found in the page's inline JS, 2026-11-04). The
  WP `?s=` route renders the homepage verbatim and `wp-json` is 404
  (REST disabled). The response is a FRAGMENT of the feed's `.inz-a`
  cards — `parseMikuListing` reads it unchanged, single page.
  (Earlier note: before 2026-11-04 search() returned empty because
  only the dead routes were known.)
- genres: `/genre/<term>/` paged the same `?page=N` way (2026-10-28 —
  was `/category/`; old paths answer 200 EMPTY). Genre terms in
  `pathSegments` arrive already percent-decoded — a second
  `Uri.decodeComponent` on decoded Thai throws.
- the series page IS the reader (one-shot doujin): all pages are
  `#manga-content img.lazy[data-src]` inline, so the detail reports
  exactly one chapter whose URL is the series URL. Tags come from
  `a[href*="/genre/"]`.

## The Webtoon tab — webtoons.com/th (2026-12-03)

`app/lib/data/sources/webtoon/` (`webtoon_source.dart`,
`webtoon_parse.dart`; spec `Docs/Reseach/webtoons.md`). Scope
`webtoon`, one source, no novels, no coin shop on the Thai section.

- **Feed** = the day's Originals schedule (`/th/originals/<day>`) plus
  the Canvas update list (`/th/canvas/list?genreTab=ALL&sortOrder=UPDATE`)
  — the site's own update order; `popular` switches to `sortOrder=MANA`.
  There is no global update-sorted page, hence the two-part page 1.
- **Search** = `/th/search/originals` + `/th/search/canvas` (separate
  paginated sections, merged originals-first). **Genres** = the
  Originals nav (15 codes, terms `o:<code>`) + the Canvas tabs (26,
  terms `c:<TAB>`); the site ignores `?page=` on genre lists, so pages
  2+ come back empty by design.
- **Chapters** = the series page's list, 10 per page via `div.paginate`;
  deduped by URL (Canvas can repeat/skip episode numbers). Detail costs
  one request per 10 chapters — uncapped for very long Canvas runs.
- **Viewer images** = `div#_imageList img._images[data-url]`; the CDN
  (`webtoon-phinf.pstatic.net`) answers **403 without
  `Referer: https://www.webtoons.com/`** — `imageReferer` is set and
  `.pstatic.net` is image-class in the RateLimiter.
- **Adult marker** = `data-title-unsuitable-for-children="true"`
  (Canvas); Originals observed always false.

## The Bookstore tab — six coin shops (2026-12-03)

Scope `bookstore`. Webtoons + novels in one feed, normal + 18+ side by
side, **FREE chapters only** (decision D, PLAN_NOTES 2026-10-23): every
adapter drops locked/coin episodes from the chapter list and never
requests one. Per-site specs and captures: `Docs/Reseach/` + its
`STATE.md` hand-off table. Yaoi is filtered by default (the Mix setting
`mix_hide_yaoi`, label now covers both tabs). Adult titles must set
`SourceSeries.isAdult` and/or add an `18+` tag so the hide-18+/type
chips work.

- **kairew.com** — `app/lib/data/sources/kairew/`: Laravel + Inertia.
  Feed/search/genres = anonymous JSON (`/api/search/books/all`, opaque
  `snapshot` token, restart once on 409 `SNAPSHOT_EXPIRED`); chapters =
  `/api/books/{id}/search-episode?q=` (the `episodes?page=` param is
  ignored by the site); free = `price_type == "free"`. **Episode images
  need more than a Referer**: the host `image5.kairew.com` requires the
  session cookie pair AND a grant created by loading the reader page —
  `pages()` loads it; `SessionCookies.enable('kairew.com')` makes
  SafeHttp keep the pair and send it to the image host (see PLAN_NOTES
  2026-12-03). Covers need only the Referer.
- **readtoon.com** — RSC flight parsers + a guest tRPC exchange
  (`readtoon_reader.dart`, `readtoon_crypto.dart`): comic pages are
  AES-encrypted per chapter; the exchange is what the site's own reader
  runs, live-verified. Novels return `result.text` from the same
  exchange. free = `isPaid == false`. 18+ catalog = the guest age cookie
  `rt_guest_mature=1` (seeded into SessionCookies by the adapter).
  Image hosts `w./wd.nobuild.pro` 403 without the site Referer.
- **pengi.co / duckki.net** — one Nuxt adapter
  (`sources/nuxtshop/`, `configs.dart`): `POST
  /api/frontend/project/search` with `sort:"updated"`, free =
  `sell:false`, adult = `nsfw`. Both APIs and their image hosts answer
  403 to plain curl → they ride the WAF ladder; the cronet lane now
  encodes JSON POST bodies (a Map body used to be dropped there).
- **readrealm.co** — `api.readrealm.co` (`getSearchBook` per type +
  `getComicsUpdate`/`getNovelsUpdate` stamp windows merged by id),
  free = `book_chapter_price == "0"`, adult = `book_rating == "NC"`;
  comic page URLs and novel text come from the RSC flight. Images on
  `image.readrealm.co` need no headers.
- **chaply.net** — `api.chaply.net/api`, `POST /api/search` with
  `sortBy:"latest_episode"` (the default order is NOT by update), free =
  `isFree`, adult = `contentRating != NORMAL`, needs a browser UA
  (SafeHttp's default). Novels are font-ciphered: `chaply_font.dart`
  maps the 53 PUA codepoints recovered from the site font; unmapped
  codepoints pass through unchanged (never invented).
- **readaivel.com — not included.** Its reader needs a Cloudflare
  Turnstile guest session (`Docs/Reseach/readaivel.md`); listing titles
  but failing every page open is worse than leaving it out.

### Feed order in the Bookstore tab

Five of the six sites date their cards; kairew does not (its listing is
just the site's update order). With the default sort (latest update
first) every kairew card would sink under every dated card, so the
Bookstore controller sets `fairUndated`: the repo interleaves the
sources round-robin and `sortGroups(undatedFollowNeighbours: true)` lets
an undated card borrow the nearest dated card's key for ORDERING only —
the card still shows no date, no stamp is invented. The other tabs
keep the strict "unknown sinks" rule.

## Cloudflare blocks → the WAF ladder (2026-10-23)

Cloudflare blocks sites in two ways, and the app now answers both
(`app/lib/core/net/waf_gate.dart`, per-host ladder; full write-up in
PLAN_NOTES 2026-10-23):

- **TLS fingerprint block** (doujin-lc, miku-doujin): the site serves
  200 to Chrome and 403 to dart:io's handshake. The **cronet tier**
  (embedded Chromium network stack) handshakes like Chrome and passes —
  verified on-device 2026-10-23 (doujin-lc OK 2699 ms, miku OK 1166 ms).
  Both re-enabled everywhere in db v9 (2026-10-23): with the ladder in
  place there is no reason to keep them off.
- **Interactive challenge** (dark-manga, whole site since 2026-10-23):
  "Just a moment..." JS challenge on every request. The **webview tier**
  loads the site in a headless WebView, the managed challenge
  auto-solves (verified: dark-manga OK 1008 ms, no user interaction),
  and follow-up byte traffic rides cronet with the relayed clearance
  cookies. If a site ever demands a human tap, a lock icon appears on
  the source row in Settings → one tap opens the visible verification
  page; after that the headless WebView takes over again.

`up-manga`'s `?s=` search 403 is a CF challenge too — since v1.4.0 it
escalates the host up the ladder like any other page, so search is on
(`searchSupported: true` since 2026-10-24).

## When a site breaks

1. Probe it: `dart run tool/verify_sources.dart --source <id>` (ts sites
   and nekopost), or fetch the page and read the markup.
2. Compare against the table above and the adapter's doc comment —
   both record the expected selectors.
3. Fix the adapter, then update this file + PLAN_NOTES in the same
   batch (the comment in the adapter file is the third copy — keep all
   three in sync).
