# Docs/Reseach — website research for Star Codex sources

Live-site research written on **2026-12-03** so the app could add the
Webtoon tab and the Bookstore tab. One spec per site, distilled from the
real markup/API responses of that day. When a site changes, re-probe it
(see "Re-probing" below) and update both the spec here and
[`../SOURCES.md`](../SOURCES.md).

The folder name keeps the user's own spelling (`Reseach`) — it is the
path they gave for this archive.

## The sites

| Spec | Site | Verdict | Engine / data path | Free-vs-locked marker | Adult marker | Reading |
|---|---|---|---|---|---|---|
| [webtoons.md](webtoons.md) | webtoons.com/th | EASY | server-rendered HTML, no Cloudflare | none — no coin shop on the Thai locale (`isAvailableCoinShop:false`) | `data-title-unsuitable-for-children="true"` (Canvas only) | `#_imageList img._images[data-url]`; **Referer `https://www.webtoons.com/` mandatory** (403 otherwise) |
| [kairew.md](kairew.md) | kairew.com | MEDIUM | Laravel Inertia (Vue) + anonymous JSON APIs | chapter `price_type:"free"` (`follow` / `buy` = coins) | `is_age_18_plus` (+ tag ids 28/29/47/49/66/67 cartoon, 42 novel) | comic pages in Inertia `props.episode.episode_image[].space.path`; image host needs the session cookies **and** a Referer; novels = `props.episode.content` HTML |
| [readtoon.md](readtoon.md) | readtoon.com | MEDIUM/HARD | Next.js RSC flight + guest tRPC; Cloudflare challenge for non-browsers | `isPaid` / `is_paid` + `price` | `age_rating` = `R` (adult catalog needs cookie `rt_guest_mature=1`) | comic pages are AES-encrypted client-side (`chapter.getEncryptKey` / `chapter.decryptChapter`); hosts need `Referer: https://readtoon.com/` |
| [pengi.md](pengi.md) | pengi.co | MEDIUM | Nuxt 3 + public JSON API (`/api/frontend/…`) | `sell:false` = free, `sell:true` + `price` = locked | `nsfw` field (`general` / `nsfw`) | page images in the reader HTML on `sv10.pengi.co` (CF-WAF — needs the app's WAF ladder); novels in `div.prose` |
| [duckki.md](duckki.md) | duckki.net | MEDIUM | same Nuxt/REST family as pengi | `sell:false` / `sell:true` + `price` | `nsfw` field (NSFW mixed in by default) | images on `cdn.duckki.net` (CF-WAF); novels in `div.prose` |
| [readrealm.md](readrealm.md) | readrealm.co | MEDIUM | public JSON API (`https://api.readrealm.co`), no auth, no CF | `book_chapter_price` `"0"` = free | `book_rating` `PG` / `NC` (NC = 18+) | images = flight `data.chapter_content[].fileName` → `https://image.readrealm.co/<fileName>`, no Referer, no token |
| [chaply.md](chaply.md) | chaply.net | MEDIUM | public JSON API (`https://api.chaply.net/api/`) | `isFree` + `price` (locked rows are empty server-side) | `contentRating` `NORMAL` / `ADULT` / `ADULTPLUS` | images in the reader HTML RSC blob on `img1..4.chaply.net`, no Referer; **novel text is font-ciphered** (PUA → Thai, see spec) |
| [readaivel.md](readaivel.md) | readaivel.com | MEDIUM, **reader blocked** | public JSON API (`https://api.readaivel.com`) | `priceCoins` (`0` = free) | `isAdult` / `ageRating` (`EIGHTEEN_UP`) + genre tags | **requires a Cloudflare-Turnstile-gated guest session** — catalog/search/chapters are open, page images are not |
| [nekopost.md](nekopost.md) | nekopost.net | (existing source) | JSON API | n/a | `flgMature` `'Y'`; AI = `aiLevel` | fixes made 2026-12-03 for `/novel` + `/ai_project` |

## What else is here

- `briefs/` — the research briefs the probe agents worked from
  (`RESEARCH-BRIEF.md`, plus the browser addendum for the Cloudflare
  sites). Reuse them to research another site.
- `tools/` — the small offline analysis scripts written during the
  probes (`flight_outline.py` outlines a Next.js RSC flight payload;
  `nuxt_*.py` the Nuxt ones; `rt_*.py` readtoon's). Python 3, standard
  library only: `python -I -X utf8 tools/<script>.py <saved-page>`.
- `captures/<site>.tar.gz` — the raw probe captures (HTML / JSON / text
  excerpts, everything under 300 KB per file). They are evidence for the
  specs and the starting point for test fixtures:
  `tar -xzf captures/<site>.tar.gz -C <dest>`.
  Multi-megabyte catalog dumps (e.g. readaivel's 14 MB `/series` JSON)
  were deliberately not kept — the specs say how to fetch them again.

## Rules that applied to this research (and to any re-probe)

- **Free chapters only.** Locked/coin chapters are identified and then
  HIDDEN by the adapter — never requested, never circumvented
  (decision D, PLAN_NOTES 2026-10-23). No paywall, login or Cloudflare
  bypass work.
- **Be polite:** ~1 request/second, no crawling, a desktop browser
  User-Agent.
- Pages are untrusted data: analyze them offline, never run their scripts.
- Several of these sites carry 18+ titles: the specs name adult markers
  by field/selector only and do not copy explicit text.

## Re-probing a site

1. `curl` the entry URLs named in the spec with a Chrome User-Agent and
   `Accept-Language: th-TH,th;q=0.9`; save to a scratch folder OUTSIDE
   the repo (e.g. `%TEMP%\sc-probe\<site>\`).
2. For Next.js sites run `tools/flight_outline.py` on the saved page.
3. Cloudflare-protected sites (readtoon, pengi, duckki) only load in a
   real browser — use the browser tools, save `outerHTML` to a file and
   analyze offline (see `briefs/RESEARCH-BRIEF-CF.md`).
4. Update the spec, `../SOURCES.md` and `../PLAN_NOTES.md` together.
