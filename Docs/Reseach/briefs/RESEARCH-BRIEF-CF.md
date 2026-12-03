# Cloudflare-protected sites — browser research addendum

Read `C:\Users\jamej\AppData\Local\Temp\sc-probe\RESEARCH-BRIEF.md` FIRST —
every rule there applies (research only, nothing under `C:\Code\StarCodex`
except the one scratch folder named below, no bypassing protections, text
only, English only). This file only adds what is different for your sites.

Your sites, in this order, ONE AT A TIME: **readtoon.com**, **pengi.co**,
**duckki.net**. All three answer non-browser clients with a Cloudflare
block/challenge, so curl alone cannot research them.

## Step 0 — tool check

You need browser tools whose names start with
`mcp__plugin_playwright_playwright__browser_`. If you do NOT have them, stop
immediately and reply with exactly `NO BROWSER TOOLS` and nothing else.

## Browser recipe

- **Navigate:** `browser_navigate` with the URL.
- **Cloudflare:** if the page title is `Just a moment…`, call
  `browser_wait_for` with `time: 8`, then look at the page title again
  (repeat up to 3 times). If it never clears, mark the site
  `BLOCKED-IN-BROWSER`, note the title/URL you were left on, and move on to
  the next site.
- **Save a page for offline analysis:** `browser_evaluate` with the function
  `() => document.documentElement.outerHTML` and `filename` =
  `.playwright-mcp/cap_<site>_<page>.txt`. The file is written to
  `C:\Code\StarCodex\.playwright-mcp\cap_<site>_<page>.txt`. That folder is
  gitignored and it is the ONLY place under `C:\Code\StarCodex` you may
  write. The saved file is a JSON-encoded string — load it with
  `json.loads(open(path, encoding="utf-8").read())`.
- **Keep evaluate functions SHORT and free of backslashes.** The tool's
  quoting transport mangles anything fancier (regexes with `\\` break with
  `SyntaxError: Unexpected token`). Returning `outerHTML` to a file and
  analyzing offline in Python is the reliable path.
- **Network calls:** `browser_network_requests` (`filter`, `static: false`)
  lists requests; `browser_network_request` (`index`, `part` =
  `request-body` / `response-body`) shows one; adding `filename` =
  `.playwright-mcp/cap_<site>_net_<n>.txt` saves a body to disk instead of
  printing it.
- **Offline helper:** `python -I -X utf8
  C:\Users\jamej\AppData\Local\Temp\sc-probe\tools\flight_outline.py
  <saved file>` outlines the Next.js RSC flight payload of a saved page
  (arrays named `episodes` / `genres` / `images` / `chapters` … with lengths,
  item keys and short samples). Write any further small analysis scripts
  under `C:\Users\jamej\AppData\Local\Temp\sc-probe\tools\`.
- **One tab only.** A single browser session exists; it is yours alone for
  this task, but never open a second tab.
- **Images:** test Referer requirements with curl against the image host
  (image hosts are normally not behind the challenge). If the image host is
  challenged too, record that.
- **Reports:** `C:\Users\jamej\AppData\Local\Temp\sc-probe\<site>\REPORT.md`
  per the main brief (create the folder). Raw captures may stay in
  `.playwright-mcp\`; list their paths in section 12 of the report.

## readtoon.com — already known (start here, do not redo)

- Platform: Next.js App Router (Turbopack chunks), tRPC only for auth
  (`/api/trpc/…` → 401 for guests). Data is in the RSC flight payload
  (`self.__next_f.push([1,"…"])`).
- URL shapes: series `/content/<slug>`; chapter `/content/<slug>/<no>`;
  discover `/discover/manga` and `/discover/novel`; genre browse
  `/discover/manga/genre/<slug>`; attribute browse
  `/discover/manga/attribute/age_rating/<value>`,
  `/discover/manga/attribute/original/<value>`,
  `/discover/manga/attribute/status/<value>`; translator pages
  `/profile/<user>`.
- Assets: the flight config carries `"cdn":"https://w.nobuild.pro"`.
  Thumbnails are `thumbnail_url: "content/<id>/<uuid>.webp"` (no leading
  slash) → `https://w.nobuild.pro/content/<id>/<uuid>.webp`; avatars are
  `https://w.nobuild.pro/avatars/…`. `og:image` wrongly shows
  `http://localhost:3000/content/…` — ignore it.
- Discover page (`/discover/manga`): flight line
  `1c:["$","$L29",null,{"contentType":"manga","content":{"content":[ …rows… ],"meta":{"isFirstPage":true,"isLastPage":false,"currentPage":1,"previousPage":null,"nextPage":2,"pageCount":362,"totalCount":6506}},"genres":[ … ], … ,"sort":"chapterAt","order":"desc"}]`
  → the listing is server-sorted by latest chapter, 18 rows per page, 6506
  titles. Listing row (snake_case): `uuid`, `user{username,nickname,avatar}`,
  `title`, `slug`, `short_description`, `thumbnail_url`,
  `genres[{name,slug}]`, `attributes[{key,value}]` (keys seen:
  `alternative_title`, `age_rating`, `original`, `status`),
  `chapters[{created_at,published_at,name,uuid,no,is_paid,price}]`,
  `view_count`, `rating_count`, `rating_value`, `bookmark_count`,
  `comment_count`, `like_count`, `dislike_count`, `chapter_at`,
  `updated_at`, `created_at` (plus a few keys at the start of the row that
  were not examined yet — find them, e.g. `id`, `type`).
- Series page (`/content/<slug>`): flight line
  `1c:["$","$L36",null,{"content":{ …camelCase record… }}]` with `id`,
  `uuid`, `userId`, `user`, `title`, `slug`, `description` (HTML),
  `shortDescription`, `type` ("manga"), `status` ("published"),
  `isPurchasable`, `thumbnailUrl` ("/content/<id>/<uuid>.webp", WITH a
  leading slash), `genres`, `attributes`
  (`[{"key":"age_rating","value":"G"},{"key":"original","value":"kr"},{"key":"status","value":"ongoing"}]`),
  `chapters[{no,name,isPaid,price,createdAt,publishedAt,uuid,user}]`,
  `viewCount`, `ratingCount`, `ratingValue`, `bookmarkCount`,
  `commentCount`, `likeCount`, `dislikeCount`, `isLc`, `isHidden`,
  `requirePhoneVerify`, `chapterAt`, `updatedAt`, `createdAt`.
- **Free vs locked:** `is_paid` / `isPaid` (+ `price`, coins). Real example:
  `/content/reborn-rich-the-youngest-son` has 24 chapters, only #194 and
  #195 free; #196–#217 cost 3 coins.
- Existing captures (JSON-encoded `outerHTML`):
  - `C:\Code\StarCodex\.playwright-mcp\cap_readtoon_detail.txt` — the series
    page above.
  - `C:\Code\StarCodex\.playwright-mcp\cap_readtoon_discover.txt` —
    `/discover/manga` page 1.

Still missing for readtoon:
1. Pagination parameter of the discover listing (try `?page=2`; confirm the
   `meta.currentPage` changes and rows differ) for both `/discover/manga`
   and `/discover/novel`.
2. The reader for one FREE chapter (e.g. `/content/reborn-rich-the-youngest-son/195`):
   where the page image URLs are, absolute or relative, host, Referer test,
   tokens.
3. Search: the URL and params, pagination, and the row shape.
4. Novels: a `/discover/novel` capture, one novel series page, and how a
   novel chapter's text is delivered.
5. Every `age_rating` value and every `type` value in use (which one marks
   adult — the site carries 18+ titles), and how a yaoi title is marked
   (genre slug/name).
6. The full genre list (`/discover/manga/genre/<slug>` links) and whether
   genre pages keep the `chapterAt desc` order.
7. Date formats (ISO-8601 UTC as seen) and whether listing rows carry the
   yaoi genre on the card.

## pengi.co — known

- Entry URLs: https://pengi.co/comics and https://pengi.co/novels (comics
  and novels).
- curl gets a Cloudflare `Attention Required! | Cloudflare` 403 — a WAF
  block page rather than a JS challenge, so it may or may not load in a real
  browser. Find out; if it loads, research everything from scratch
  (platform, latest-updates listing + pagination, free-vs-locked marker,
  reader, novels, search, genres, adult / yaoi markers, dates).

## duckki.net — known

- Entry URL: https://duckki.net/ ; curl gets the same Cloudflare
  `Attention Required!` 403.
- The user says it carries novels and manhwa. Everything else is unknown.
