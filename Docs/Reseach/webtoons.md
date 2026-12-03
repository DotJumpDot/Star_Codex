# WEBTOON Thai — source research report

Site: https://www.webtoons.com/th/  (LINE WEBTOON Thailand, `serviceZone: GLOBAL`, `contentLanguageCode: th`)
Research date: 2026-12-03. All requests: desktop Chrome UA, `Accept-Language: th-TH,th;q=0.9,en;q=0.8`, no cookies, ~1 s apart. ~35 requests total.

## 1. Summary

| | |
|---|---|
| Platform | Server-rendered HTML (JAMstack pages + small inline JS state: `window.__episodeListState__`, `window.__challengeTitleHomeState__`). No Next.js flight data, no API needed for the core features. |
| Base URL | `https://www.webtoons.com/th/` |
| Protection | None. No Cloudflare, no captcha, no login needed. HTML pages need no Referer. The **image CDN requires `Referer: https://www.webtoons.com/`** (see §8). |
| Feasibility | **EASY** — every required field is in plain HTML; only caveat is that there is no single cross-catalog "latest" feed (per-genre + per-weekday lists only, §3) and image requests must carry the Referer. |

## 2. Catalog & categories

Two separate catalogs. Everything (incl. novels and tiptoons) is image-based; nothing is coin-locked on this locale.

| Catalog | What | URLs |
|---|---|---|
| **Originals** | Official series, incl. genre `web_novel` ("นิยาย" novels) and `tiptoon` ("ทิปตูน" short-form comics). All-ages (no adult flags observed). | Per-genre full list: `https://www.webtoons.com/th/genres/<genre_code>?sortOrder=UPDATE`·Weekday schedule: `https://www.webtoons.com/th/originals/<monday..sunday>?sortOrder=UPDATE` (also `MANA` = popularity default, `LIKEIT`)·Completed schedule: `https://www.webtoons.com/th/originals/complete?sortOrder=UPDATE`·Landing: `https://www.webtoons.com/th/originals` (defaults to today's weekday)·Ranking: `https://www.webtoons.com/th/ranking`, `/ranking/originals`, `/ranking/canvas`, `/ranking/popular`, `/ranking/trending` (20 items each, no pagination) |
| **Canvas** | User-published series; this is where the 18+ titles are. | Browse: `https://www.webtoons.com/th/canvas/list?genreTab=<TAB>&sortOrder=UPDATE&page=N` (20 cards/page)·Landing: `https://www.webtoons.com/th/canvas` (curated sections)·Title pages: `https://www.webtoons.com/th/canvas/<slug>/list?title_no=N`·Ranking: `/th/ranking/canvas` |

Notes:
- `/th/genres` (genre landing) **defaults to the first genre (romance)**; there is no all-genres list — `/th/genres/all` is 404. The 655-card "all genres" page in earlier captures was actually the romance list.
- Originals genre codes (15, from the genre nav): `romance, romantic_fantasy, drama, action, fantasy, bl_gl, comedy, thriller, horror, web_novel, slice_of_life, heartwarming, historical, tiptoon, local`.
- Canvas `genreTab` codes (26, incl. ALL): `ALL, ACTION, ANIMALS, ALL_AGES, BL_GL, COMEDY, CRIME_MYSTERY, DRAMA, FANTASY, HEARTWARMING, HISTORICAL, HORROR, INSPIRATIONAL, POST_APOCALYPTIC, ROMANCE, ROMANTIC_FANTASY, SCHOOL, SF, SHORT_STORY, SLICE_OF_LIFE, SPORTS, SUPERNATURAL, THRILLER, TIPTOON, ZOMBIES, SUPER_HERO`.
- Discriminating Originals vs Canvas: URL path (`/th/canvas/…` vs `/th/<genre>/…`), search cards carry `data-webtoon-type="WEBTOON"` vs `"CHALLENGE"`, and card markup differs (Canvas browse uses `a.challenge_item`, square `?type=f164_164` cover). Originals `title_no` values observed are 4–5 digits, Canvas 6–7 digits — informal only, not a contract.

## 3. Feed (latest updates)

**There is no single global newest-first feed across the whole catalog.** The best update-ordered lists are:

1. **Per genre (Originals, includes web_novel/tiptoon):** `https://www.webtoons.com/th/genres/<genre_code>?sortOrder=UPDATE`
   - The entire genre is returned on one page (655 cards for romance; no pagination, `?page=2` is ignored/returns the same page).
   - Order is genuinely newest-chapter-first: verified card #1 (`title_no=11741`, newest ep **2 ธ.ค. 2026**) vs card #400 (`title_no=3630`, newest ep **26 พ.ย. 2021**).
2. **Weekday schedule (Originals):** `https://www.webtoons.com/th/originals/<day>?sortOrder=UPDATE` — only that weekday's series (113 on Thursday, no pagination). With `sortOrder=MANA` (popularity, default) or `LIKEIT`.
3. **Completed (Originals):** `https://www.webtoons.com/th/originals/complete?sortOrder=UPDATE` — 1,086 cards, one page; no `badge_up2` on it, so treat as a "completed catalog" list rather than an update feed.

Canvas has no update feed; use `/th/canvas/list?genreTab=ALL&sortOrder=UPDATE&page=N` (20/page).

**Cards carry NO timestamp.** The only recency hints are badges: `span.badge_up2` (text "อัป" = updated) and `span.badge_new2` ("ใหม่" = new). The app cannot show a per-card update time; it can only preserve list order (and derive a date by opening the series page).

Card excerpt (`ul.webtoon_list > li > a.link._genre_title_a`):

```html
<a href="https://www.webtoons.com/th/romance/roots-of-the-heart/list?title_no=11741"
   class="link _genre_title_a" data-title-no="11741" data-genre="ROMANCE" data-language-code="th">
  <div class="image_wrap" data-title-unsuitable-for-children="false"
       data-title-unsuitable-for-children-skin="harmful_black_skin1">
    <img loading="lazy" src="https://webtoon-phinf.pstatic.net/.../2Thumb_Poster.jpg?type=q90" width="192" height="249" alt="">
    <div class="badge_area _badge_area"><span class="badge_up2">อัป</span></div>
  </div>
  <div class="info_text">
    <strong class="title">เมื่อหัวใจหยั่งรากรัก</strong>
    <div class="author">Mewmimiu</div>
    <div class="view_count type_like">ถูกใจ!</div>
  </div>
</a>
```

Field table (genre update card):

| Field | Selector / attr | Sample |
|---|---|---|
| series URL | `a.link._genre_title_a[href]` | `https://www.webtoons.com/th/romance/roots-of-the-heart/list?title_no=11741` |
| title number | `a[data-title-no]` | `11741` |
| genre (code) | `a[data-genre]` | `ROMANCE` |
| title | `strong.title` | `เมื่อหัวใจหยั่งรากรัก` |
| author | `div.author` | `Mewmimiu` |
| cover | `div.image_wrap > img[src]` (host `webtoon-phinf.pstatic.net`, `?type=q90`) | `…/2Thumb_Poster.jpg?type=q90` |
| adult | `div.image_wrap[data-title-unsuitable-for-children]` (`"true"`/`"false"`) | `false` |
| update/new badge | `div.badge_area span.badge_up2` / `span.badge_new2` | `อัป` / `ใหม่` |
| likes label/count | `div.view_count.type_like` | `ถูกใจ!` or `1,972` |

Weekday schedule cards use `a.link._originals_title_a` with the same child structure (`img`, `.badge_area`, `strong.title`, `.author`, `div.genre`, `.view_count.type_like`).

## 4. Search

| Endpoint | Result |
|---|---|
| `https://www.webtoons.com/th/search?keyword=<q>` | Combined preview: two sections, each with total count (`<em class="number">`) and "view all" link. **Originals section** = `ul.webtoon_list` (12 cards), **Canvas section** = `ul.webtoon_list.type_small` (10 cards). Same card markup as feed, but `a.link._card_item[data-title-no][data-webtoon-type]` and `div.view_count` = `เข้าชม 311K ครั้ง`. No pagination on this page. |
| `https://www.webtoons.com/th/search/originals?keyword=<q>&page=N` | 30 cards/page; pagination `div.list_pagination._pagination` → `a.pagination[href="/th/search/originals?keyword=…&page=2"]`, current page `aria-current="true"`. |
| `https://www.webtoons.com/th/search/canvas?keyword=<q>&page=N` | 28 cards/page (page 1 observed); same card markup, `data-webtoon-type="CHALLENGE"`. Pagination identical. |

Card markup Y/N: yes, same card shape everywhere (cover `img`, `strong.title`, `div.author`, `div.view_count`, adult flags on `div.image_wrap`).

Language: Thai queries work (keyword `รัก` → 405 Originals / 4,262 Canvas). **English queries also work** — they match English titles/alt titles: `omniscient` → 1 Original ("Omniscient Reader อ่านชะตาวันสิ้นโลก"), `tower` → 8 Canvas. So English input is usable but only hits titles that contain the English words (Thai-titled originals won't match English keywords).

Search card excerpt:

```html
<a href="https://www.webtoons.com/th/romance/tidal-warning/list?title_no=11624"
   class="link _card_item" data-title-no="11624" data-webtoon-type="WEBTOON">
  <div class="image_wrap" data-title-unsuitable-for-children="false" ...>
    <img src="https://webtoon-phinf.pstatic.net/20261105_298/...jpg?type=q90" width="192" height="249" alt="">
    <div class="badge_area _badge_area"><span class="badge_new2">ใหม่</span></div>
  </div>
  <div class="info_text">
    <strong class="title">โปรดระวัง คลื่นรักกำลังมา</strong>
    <div class="author">mattgom / guildo</div>
    <div class="view_count">เข้าชม 311K ครั้ง</div>
  </div>
</a>
```

## 5. Genres

- Originals genre nav is embedded in every `/th/genres…` page (links `https://www.webtoons.com/th/genres/<code>?sortOrder=UPDATE`), 15 codes (list in §2).
- Browse pattern: `/th/genres/<code>?sortOrder=UPDATE` (newest update first) or `?sortOrder=LIKEIT` (likes). Whole genre on one page.
- Canvas genres: `genreTab` tabs on `/th/canvas/list?genreTab=<CODE>` (26 codes in §2), same `sortOrder=UPDATE|MANA|LIKEIT`.
- Ranking (originals/canvas/popular/trending) has 20 entries, no pagination.

## 6. Detail page

URL patterns:
- Originals: `https://www.webtoons.com/th/<genre>/<slug>/list?title_no=N` (the `<genre>/<slug>` part must be the real one that the site generates; a wrong/absent path 404s for viewers).
- Canvas: `https://www.webtoons.com/th/canvas/<slug>/list?title_no=N`.

Excerpt (Originals):

```html
<div class="detail_header type_black">
  <span class="thmb"><img src="https://webtoon-phinf.pstatic.net/…/011_Detail_PC_cha.png" height="240" alt="…"></span>
  <div class="info">
    <h2 class="genre g_romantic_fantasy">โรแมนซ์แฟนตาซี</h2>
    <h1 class="subj">ฟิลเลียโรเซ่กับคำทำนายแห่งมงกุฎหนาม</h1>
    <div class="author_area"> Ryuta , YUMI , kim youngji … </div>
  </div>
</div>
…
<p class="day_info"><span class="txt_ico_completed"></span>ฟรีทุกวัน</p>
<p class="summary">"ฟิลเลีย' นักบวชฝึกหัดตัวน้อย…</p>
```

Field table:

| Field | Selector | Notes |
|---|---|---|
| title | `h1.subj` | Canvas: `h3.subj._challengeTitle` |
| genre | `h2.genre.g_<code>` | Canvas: one or more `p.genre` (main + sub) |
| authors | `div.author_area` text (Canvas: `a.author`) | `, ` separated |
| status / schedule | `p.day_info` | Ongoing: `<span class="txt_ico_up">อัป</span>ทุกๆ วันพฤหัสบดี`; Completed: `<span class="txt_ico_completed"></span>ฟรีทุกวัน` — the span class is the status marker |
| synopsis | `p.summary` | Canvas: `og:description` / `twitter:description` meta (no `p.summary` observed) |
| cover | `span.thmb img[src]` or `meta[property="og:image"]` | og:image host `swebtoon-phinf.pstatic.net`, `?type=crop540_540` |
| chapter count | `span.episode_count` | `167 ตอน` (Originals; absent on Canvas) |
| age rating | `.age_text._ageTextParagraph > span.ico_mature_15._matureSpan` | present but `display:none` until JS on Canvas adult titles |
| stats | `em.cnt` pairs (subscribers/likes) | optional |

## 7. Chapters

Episode list: `ul#_listUl > li._episodeItem[data-episode-no]`, 10 per page, newest first. Pagination `div.paginate a.pg_page` (`&page=N`, relative hrefs). `&sort=oldest` flips the order. **Full episode-number list** also in `window.__episodeListState__.episodeListParam.serviceEpisodeNoList` (array newest→oldest; no titles/dates there).

Excerpt:

```html
<li class="_episodeItem detail_list_item" id="episode_167" data-episode-no="167">
  <a href="…/th/romantic-fantasy/philia-rose…/ep167-ตอนจบ/viewer?title_no=5713&episode_no=167"
     class="detail_list_link">
    <span class="thmb"><img src="…/thumb_20260519144022_209.jpg?type=f160_151" width="77" height="73" alt="Ep.167 (ตอนจบ)"></span>
    <span class="subj"><span>Ep.167 (ตอนจบ)</span></span>
    <span class="manage_blank"></span>
    <span class="date">20 พ.ย. 2026</span>
    <span class="like_area _likeitArea">…200</span>
    <span class="tx">#167</span>
  </a>
</li>
```

| Field | Selector | Sample |
|---|---|---|
| episode no | `li[data-episode-no]` | `167` |
| chapter URL | `a.detail_list_link[href]` | full viewer URL (path is required, see §8) |
| title | `.subj span` | `Ep.167 (ตอนจบ)` |
| date | `span.date` | `20 พ.ย. 2026` |
| number label | `span.tx` | `#167` |
| likes | `span.like_area em + text` | `200` |

### Free vs locked
**On the Thai service everything is free.** Evidence:
- Page config on every page: `isAvailableCoinShop: false`; menu has only a dead `menu.coin.shop` string.
- `episodeList.js` hardcodes `productPolicy:"FREE_POLICY"` for episode clicks.
- No lock/coin/price/daily-pass/fast-pass markup or strings anywhere: checked newest episodes of an ongoing original (eps 315…306), a completed 167-ep original (eps 167…158, page 2 = 157…148, last page = 7…1 — 2023 episodes), and a 45-ep original; every `li` is identical. No `ico_lock3`/`ico_money`/`_btnLock`/price text in any episode list. Completed series show `ฟรีทุกวัน` ("free every day").
- Caveat: this is the anonymous view. There is no way to see a logged-in-only "wait-or-pay" marker; treat all listed episodes as free but keep a defensive check for `.ico_lock3` / price text in case the locale changes.

## 8. Reader (comic)

Viewer URL **must include the full path** (`/<genre>/<slug>/<ep-slug>/viewer?title_no=N&episode_no=M`) — `/th/viewer?…` and `/th/<genre>/<slug>/viewer?…` both 404.

Page images live in `div#_imageList.viewer_img` as lazy `<img>` whose **real URL is in `data-url`**; `src` is a transparent placeholder:

```html
<div class="viewer_img _img_viewer_area" id="_imageList">
  <img src="https://webtoons-static.pstatic.net/image/bg_transparency.png" width="800" height="1000.0"
       alt="image" class="_images"
       data-url="https://webtoon-phinf.pstatic.net/20261123_119/1795409856667JHXJW_JPEG/17954098566365205_0001.jpg?type=q90"
       rel="nofollow" ondragstart="return false;" …>
  …
  <img … data-url="…/17954098550338499_0187.jpg?type=q90">
</div>
```

- 187 images for the sampled free episode; ordered top→bottom; all absolute URLs.
- Host: `webtoon-phinf.pstatic.net` (Akamai/nfront). No token, no signature; only `?type=q90` (a resize/quality preset). The path contains an upload timestamp folder (`20261123_119`), not an expiry.
- **Referer test (same URL):**
  - no `Referer` → `403 text/html` (476 B, `Server: AkamaiGHost`)
  - `Referer: https://example.com/` → `403 text/html`
  - `Referer: https://www.webtoons.com/` → `200 image/jpeg`, 70,970 B, `Cache-Control: max-age=2592000`
  → **The app must send `Referer: https://www.webtoons.com/` for every `webtoon-phinf` image.**
- Cover/og images on `swebtoon-phinf.pstatic.net` did **not** require a Referer (200 with and without).
- Viewer header: `p.logo`, `a.subj` (series link), `h1.subj_episode` (episode title), `div.paginate.v2` prev/next links (absolute viewer URLs). No auth.

## 9. Novels

- "Novels" = genre `web_novel` ("นิยาย"), 28 titles at time of check; titles are suffixed `[นิยาย]` (e.g. `DARK MOON: เมืองสีเทา [นิยาย]`). They are Originals (same detail/chapter markup, `title_no` 4–5 digits).
- **Chapters are images, not text.** Two samples: 31 images (700px wide, variable heights) and 23 images; `div#_imageList` + `data-url`, identical to comics. No text block/JSON text field exists in the viewer HTML (`episode_text`, `viewer_text` absent).
- So `novelText()` is not implementable from this site: treat web_novel/tip-toon as normal image comics. `tiptoon` ("ทิปตูน", 9 titles) is a Thai short-form comic format, also standard image episodes.

## 10. Dates

Episode rows: absolute Thai dates `D MMM YYYY` with Buddhist-era **Gregorian** years as used by the site (2026, not 2569): `1 ธ.ค. 2026`, `20 พ.ย. 2026`, `26 พ.ย. 2021`. No relative labels ("x นาทีที่แล้ว") exist on any listing; `ตอนที่แล้ว` is just "previous episode".

Month abbreviations (all 12 verified in real episode rows):

| token | month | token | month |
|---|---|---|---|
| ม.ค. | Jan | ก.ค. | Jul |
| ก.พ. | Feb | ส.ค. | Aug |
| มี.ค. | Mar | ก.ย. | Sep |
| เม.ย. | Apr | ต.ค. | Oct |
| พ.ค. | May | พ.ย. | Nov |
| มิ.ย. | Jun | ธ.ค. | Dec |

The weekday schedule uses day names, not dates: `จันทร์ อังคาร พุธ พฤหัสบดี ศุกร์ เสาร์ อาทิตย์` + `จบแล้ว` (completed).

## 11. Gaps / risks / open questions

- **No global update feed.** To build a cross-genre `latest()` the app must either (a) merge the 15 per-genre Originals update lists (order within each genre is correct, but there are no timestamps to interleave them across genres), or (b) use the weekday schedule `/th/originals/<today>?sortOrder=UPDATE` (originals only, that day only) plus Canvas browse pages. No endpoint exposes a per-card timestamp.
- **Pagination of genre lists does not exist** — one request returns an entire genre (655 cards for romance). Fine for the app, unusual for a source.
- Locked/paid episodes: none found on the Thai locale (config `isAvailableCoinShop:false`, `FREE_POLICY`); could not test a logged-in session (out of scope). Keep a defensive marker check.
- Adult: only Canvas titles are flagged (`data-title-unsuitable-for-children="true"`), and anonymous access is fully allowed (series 200, viewer 200 with page images). The 18+ notice is a client-side popup only. Originals observed carry `false` everywhere (romance, horror, complete schedule).
- Canvas episode lists: 10/page like Originals; no total count element observed on the detail page; `&page=2` works.
- Ranked lists (`/th/ranking/...`) were only skimmed (20 items, no pagination); not needed for the core adapter.
- `?type=` image presets observed: `q90` (full page images and card covers), `f160_151` (episode thumbs), `f164_164` (Canvas square cover), `crop540_540` (og cover), `l366_570` (home banner). Not documented by the site; other values may exist.

## 12. Captures

Pre-existing (from the earlier discovery session): `home.html`, `series.html` (Omniscient Reader, title_no 2106), `upd.html` (= romance genre list), `episodeList.js`, `c_*.html`, `p_*.html` (feed/originals/canvas/ranking/search captures).

New in this session:

| Path | What |
|---|---|
| `viewer_315.html` | Original episode viewer (Omniscient Reader ep 315, 187 images in `#_imageList`) |
| `viewer_simple.html`, `viewer_slugonly.html` | 404 proofs: short/slug-only viewer URLs fail |
| `linewebtoon.css` | Site CSS (paywall/lock class inventory) |
| `search_en.html` | `/th/search?keyword=tower` (English query, Canvas results) |
| `search_en_omniscient.html` | `/th/search?keyword=omniscient` (English query, 1 Original) |
| `search_originals_p1.html` | `/th/search/originals?keyword=รัก` page 1 (30 cards + pagination) |
| `search_canvas_p1.html` | `/th/search/canvas?keyword=รัก` page 1 (28 cards + pagination) |
| `genres_fresh.html` | `/th/genres?sortOrder=UPDATE` → romance-only, 655 cards, sort controls |
| `genres_all_test.html` | `/th/genres/all` → 404 |
| `genre_horror.html` | `/th/genres/horror?sortOrder=UPDATE` (31 cards, no adult flags) |
| `genre_webnovel.html`, `genre_tiptoon.html` | web_novel (28) and tiptoon (9) genre lists |
| `originals_thu_update.html` | `/th/originals/thursday?sortOrder=UPDATE` (113 cards, 80 updated badges) |
| `originals_complete.html` | `/th/originals/complete?sortOrder=UPDATE` (1,086 cards) |
| `canvas_list_all.html` | `/th/canvas/list?genreTab=ALL` (20 cards/page, 26 genre tabs) |
| `adult_series.html` | Adult Canvas series page (title_no 1111112) — loads anonymously, 10 eps, age-badge markup |
| `adult_viewer.html` | Adult Canvas episode viewer — 200, 64 page images, notice popup only |
| `novel_series_4994.html`, `novel_viewer_3.html` | WEB_NOVEL "DARK MOON" series + ep 3 (31 image pages) |
| `novel_series_7234.html`, `novel_viewer_7234_3.html` | WEB_NOVEL "Her Pheromone" series + ep 3 (23 image pages) |
| `series_9709.html` | Ongoing Original (45 eps) — day_info `อัปทุกๆ วันพฤหัสบดี` |
| `series_5713.html`, `_p2`, `_p8`, `_p9`, `_p17` | Completed Original (167 eps) — status `จบแล้ว`/`ฟรีทุกวัน`; deep pages for date/month verification |
| `series_11741.html`, `series_3630.html` | Ordering proof (newest eps 2 ธ.ค. 2026 vs 26 พ.ย. 2021) |
| `hdr_noref.txt`, `hdr_ref.txt` | Image CDN response headers (403 Akamai vs 200 nfront) |
| `REPORT.md` | This report |

Analysis scratch files: `v*.txt`, `s*.txt`, `g*.txt`, `o*.txt`, `a*.txt`, `n*.txt`, `c*.txt`, `w*.txt`, `d*.txt`, `enc*.txt`, `cv*.txt`, `di*.txt`, `sp*.txt`, `vw1.txt`, `r1.txt`, `ord1.txt`, `rel1.txt` (small greps behind the tables above).
