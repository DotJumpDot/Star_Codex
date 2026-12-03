<div align="center">

<img src="Picture/star_codex_logo.png" width="150" alt="Star Codex logo" />

# Star Codex

**Local-first manga · manhwa · manhua · novel reader for Thai sources**

One app instead of seven websites — read like a site, cache like an app.

[![Latest Release](https://img.shields.io/github/v/release/DotJumpDot/Star_Codex?label=release&logo=github)](https://github.com/DotJumpDot/Star_Codex/releases/latest)
[![Platform](https://img.shields.io/badge/platform-Android-3DDC84?logo=android&logoColor=white)](https://github.com/DotJumpDot/Star_Codex/releases/latest)
[![Flutter](https://img.shields.io/badge/Flutter-3.47-02569B?logo=flutter&logoColor=white)](https://flutter.dev)
[![API](https://img.shields.io/badge/Android-7.0%2B-38BDF8?logo=android&logoColor=white)](https://github.com/DotJumpDot/Star_Codex/releases/latest)

*Personal use only — no cloud, no server, no login, no ads. Everything stays on your device.*

</div>

---

## ✨ Features

### Reading
- **3 reader modes** — vertical webtoon, paged manga with LTR/RTL tap zones,
  and a dedicated novel reader (font size, line height, background themes
  and opacity). Switching modes in the reader drawer applies **instantly**
  and resumes at the same spot
- **Reading position resumes automatically** — reopen any chapter exactly
  where you left it
- **Pull-to-continue** — drag past the end of a chapter with resistance +
  progress bar to flow into the next one (no auto-advance timers)
- **Prefetch in every mode** — pages ahead of you download in the
  background (configurable 3–12), so page turns and going back never
  flash a loading spinner
- **Smooth webtoon scrolling** — decoded pages stay in a large memory
  cache and rebuild instantly in both directions, page heights converge
  to the chapter's real shape (no jump-then-settle), height fixes
  never shift what's under your finger, and loading work (hashing,
  slicing, compression) runs off the UI threads so first-time reads
  scroll without stutter
- **Oversized pages just work** — strips taller than the GPU texture
  limit (8k+ px, the "black page" chapters on some sites) are silently
  sliced into GPU-safe bands and cached that way
- **Cross-source chapter fallback** — when one site's page fails, another
  site's copy of the same chapter loads instead, badged with its origin

### Browsing & discovery
- **All 11 live sources in the main feed** — search everything at once,
  filter by site, browse per-site genres, sort the results (latest/oldest
  update, most/fewest chapters — latest update by default), and flip
  the feed between ล่าสุด and ยอดนิยม (server-side popularity on the
  sites that support it); the same title on several sites merges into a
  single card (Thai title kept, original as subtitle). The Search Mix
  tab adds 4 mixed-catalog sites, the Doujin page 5 more of its own, the
  **Webtoon tab** covers webtoons.com/th (free Originals + Canvas), and
  the **Bookstore tab** puts six Thai coin-shop platforms in one feed
  (kairew, readtoon, pengi, duckki, readrealm, chaply — free chapters
  only, locked ones are never requested)
- **Backup file** — export the library, favorites, categories, reading
  history + progress and settings into ONE small JSON text file and
  restore it on another phone; images and page lists are not included,
  and an import merges (never deletes, never rolls progress back)
- **Works offline** — airplane mode shows your visited series from the
  on-device catalog instead of a blank page, downloaded chapters read
  anywhere, and covers/last-update dates persist to disk
- **Doujin (18+) page** — a separate drawer destination with its own
  feed, site filter and scoped search, so adult sources never mix into
  the main browse
- **One-row site selector** — every site on its own line: selection
  circle, colored identity dot, and pills for what the site mostly
  carries (grounded in the sites' own listings)
- **Smart cards** — type chips in per-type colors (มังงะ / มังฮวา /
  นิยาย), chapter counts, and last-update stamps colored by freshness
  (green = hours → grey = years); the leftover space under the chips
  shows the series intro, as many lines as fit
- **The feed is the site's own grid** — page 1 of the feed is built from
  each site's "updated recently" homepage grid, so the card order and
  the "x minutes ago" stamps match the website instead of a local guess
- **Background enrichment** — cards missing dates or covers get them
  filled in automatically from a budgeted detail fetch, no tapping needed;
  dated cards are re-checked every 6 h, and a card the site's grid lists
  is refreshed from that label (no extra request)
- **Skeleton loading** — browse cards and series detail pages show
  shape-matching placeholders while they load, never bare spinners
- **Robust covers** — dead or undecodable (AVIF) covers fall back to
  another site's copy of the same series
- **Fullscreen cover viewer** — tap a series' title picture on its page
  to open it fullscreen (pinch or double-tap to zoom); it shows the
  cached copy instantly, then upgrades to the site's full-size original

### Library & history
- **Library** — categories, grid/list views, cross-source merge (and
  unmerge), unread progress bars, per-series covers
- **"N ตอนใหม่" badges** — green, float to the top of every sort, and
  clear when you visit the series; re-arm when newer chapters land
- **History** — grouped into one row per series with the read-chapter
  range; tap resumes your latest chapter (toggleable in Settings)

### Offline & storage
- **Streaming with silent caching** — every viewed page is stored
  compressed (WebP q80, −58% measured) and content-hash deduplicated
  across sites
- **Self-cleaning cache** — 5 GB LRU by default, configurable, nothing to
  manage
- **Pinned downloads** — pick chapter ranges (even from a specific site)
  with size estimates; capped by a configurable 20 GB quota; the Offline
  tab only lists files that are really on disk

### App
- **Thai-first UI** with a full English toggle
- **25 themes** — Stardust, the Monokai family, Nord, Dracula, Tokyo
  Night, Gruvbox, Rosé Pine, Sakura, Solarized and more, plus a
  **true-black OLED family** (white / red / orange / pink / green
  accents on #000000)
- **12 fonts** — Thai (Sarabun, Prompt, Kanit, IBM Plex Sans Thai, …) and
  Latin picks, live-previewed in Settings
- **Safe by construction** — every network request goes through URL
  scheme/host validation; nothing is ever sent off-device

## 📖 Sources

Main feed (7 live):

| Site | Content | Adapter |
|---|---|---|
| go-manga.com | Manhwa / Manhua / Manga | WordPress-Madara |
| slow-manga.net | Manhwa / Manga | WordPress-Madara |
| up-manga.com | Manhwa / Manhua | WordPress-Madara |
| dark-manga.com | Manhwa | WordPress-Madara |
| fin-manga.com | Manhwa | WordPress-Madara (ts theme) |
| bully-manga.com | Manhwa / Manhua | custom static-site engine |
| nekopost.net | Comics + Thai novels (นิยาย) | custom JSON API |

Doujin 18+ page (separate destination — all 4 enabled):

| Site | Content | Adapter |
|---|---|---|
| ntr-manga.net | Manga (18+) | WordPress-Madara |
| hentaithai.net | Manga (18+) | custom one-shot engine |
| doujin-lc.net | Manhwa (18+) | WordPress-Madara (classic) |
| miku-doujin.com | Manga (18+) | custom one-shot engine |

Cloudflare-blocked sites (dark-manga's whole-site challenge,
doujin-lc/miku's TLS fingerprinting) are handled by the app's **WAF
ladder**: the normal stack first, an embedded Chromium network stack
(cronet) for fingerprint blocks, and an in-app WebView that clears
"Just a moment..." challenges automatically.

## 📥 Download & install

Grab `StarCodex-<version>.apk` from the
[latest release](https://github.com/DotJumpDot/Star_Codex/releases/latest)
and install it (allow "install from unknown sources" when prompted).
Requires Android 7.0+ (API 24).

> **Upgrading from a debug/test build?** Uninstall it first — release
> builds are signed with a different key.

See [what changed in v1.9.2](https://github.com/DotJumpDot/Star_Codex/releases/tag/v1.9.2).

## 🛠️ Tech stack

- **Flutter 3.47 / Dart** — Material 3, no codegen (plain classes, manual
  Riverpod providers)
- **SQLite** (sqflite) — append-only migrations, currently v16
- **Image pipeline** — download → magic-byte validation → SHA-256 dedup →
  WebP q80 recompress (flutter_image_compress) → atomic write; hashing
  and oversized-strip slicing run on background threads/isolates so
  loading never stutters scrolling
- **Scraping** — `html` parser for the Madara/ts/classic themes and the
  custom engines; JSON POST API for nekopost; WAF ladder (dio → cronet →
  webview) for Cloudflare-blocked sites
- **570 tests**, `flutter analyze` clean

## 🔨 Build from source

```powershell
git clone https://github.com/DotJumpDot/Star_Codex.git
cd Star_Codex\app
flutter pub get
flutter build apk --release
```

Release signing uses a keystore kept **outside the repo**
(`%USERPROFILE%\.android\star-codex-key.properties`); without it the
release build falls back to debug signing — see
[Docs/PLAN_NOTES.md](./Docs/PLAN_NOTES.md) for the signing baseline.

Full toolchain setup: [Docs/BUILD.md](./Docs/BUILD.md) ·
Dev loop: [Docs/HOW_TO_RUN.md](./Docs/HOW_TO_RUN.md) ·
Release runbook: [Docs/RELEASING.md](./Docs/RELEASING.md) ·
Per-site reference: [Docs/SOURCES.md](./Docs/SOURCES.md) ·
Architecture: [Docs/ARCHITECTURE.md](./Docs/ARCHITECTURE.md)

## 📁 Repository layout

```
Star_Codex/
├── app/               Flutter project (lib/, test/, android/)
│   └── test/fixtures/ HTML fixtures trimmed from the live sites
├── Docs/
│   ├── Plan/          the complete 16-document build plan
│   ├── ARCHITECTURE.md / BUILD.md / HOW_TO_RUN.md / PLAN_NOTES.md
│   ├── SOURCES.md     per-site reference (adapter, quirks, grid support)
│   ├── RELEASING.md   the release runbook
│   └── HANDOFF.md     session-to-session state
├── Picture/           the Star Codex logo (banner + icon sources)
├── scripts/           emulator boot helpers (boot-emu.bat = windowed,
│                      boot-emu-low.bat = low-load headless)
├── AGENTS.md          operating instructions for AI coding agents
└── CHANGELOG.md       one entry per completed batch
```

## 📜 Status

**v1.9.2 (2026-12-04)** — a fixes-and-speed release. The Browse feed
keeps loading under a filter: "18+"/novel tags used to show a handful of
titles forever, because later cards had no stored tags — the app now
checks each new card's detail page as pages load and shows matches as
they land. Load-more no longer dead-ends an empty filtered view or
refetches nonstop on a short one, and page merging is ~6× faster and
runs off the UI thread. App-wide speed: the download worker sleeps when
the queue is empty, the Library tab reads only your library (110 ms →
5 ms on a large database), the novel reader no longer re-lays-out every
paragraph on every scroll tick, browse cards stop re-measuring text on
each feed update, and the six Thai interface fonts ship inside the app
(no first-run font download).

**v1.9.1 (2026-12-04)** — a fix release on top of v1.9.0. Novels open in
the text reader again (a saved "paged" choice could brick a text chapter,
and the reader's layout could clip the whole chapter to a black strip);
novel settings gained a font picker plus text/background colors with an
HSV custom picker, applied to the novel reader only. pengi and duckki
chapters open again — their readers render client-side, and the app now
reads the hydrated page. Bookstore cards show the free chapter count, not
the locked-inclusive total. The filter sheet is one scroll again with a
collapsible tag section and new "show only 18+" / "show only AI" filters,
and the debug build's per-request network logging (the 1.9.0 lag) is gone.

**v1.9.0 (2026-12-04)** — the biggest content release since v1.0: a
**Webtoon tab** for webtoons.com/th (free Originals + Canvas with their own
update feed, search and genres) and a **Bookstore tab** that puts six Thai
coin-shop platforms in one feed (kairew, readtoon, pengi, duckki, readrealm,
chaply — free chapters only, coin-locked ones are never requested and never
shown). The Browse filter sheet gained a lazily built, searchable tag cloud,
multi-select Type, and hide-18+ / hide-AI switches; adult and AI titles now
carry a "… 18+" / "… AI" chip right on the card. Nekopost adds its novel and
AI-project catalogs, the library's cover now flies into the detail page, and
Settings can export/import the whole library + reading state as ONE JSON
text file. Also fixes Cloudflare-fronted JSON APIs (an empty 204 on a POST
is a challenge, and such a POST must run inside the page that solved it) so
all six new sites connect on the device.

**v1.8.1 (2026-12-01)** — a bug-fix release on top of v1.8.0. The 18+
tab's Manghaha covers load their real artwork again (the site's lazy poster
placeholder was being shown), History rows refetch a cover when its cached
copy has been cleaned up instead of staying blank, and the reader's page
slider can jump to any page — it used to clamp a few pages ahead and a far
jump queued every page in between for download first.

**v1.8.0 (2026-11-30)** — a speed-and-polish release. A cold start now
loads only the feed you are looking at (before, every tab requested its
sites at once), the launch screen is black so the app no longer flashes
white on open, thumbnails decode at display size, and the reader's fetch
queue serves the page you actually jumped to first — a fast scroll from
page 1 to page 40 no longer loads pages 1-39 before it. Pull-to-refresh
reaches Library/History/Offline, plus smaller usability fixes (empty
states, search-history management, chapter picker, skeletons, haptics).

**v1.7.3 (2026-11-30)** — tap the title picture on a series' page to
open it fullscreen: pinch or double-tap to zoom, tap to close. It opens
instantly from the cached copy and upgrades to the site's full-size
original in the background.

**v1.7.2 (2026-11-07)** — ISP DNS blocks no longer kill a source: when
the system resolver fails (Thai ISPs NXDOMAIN manga hosts), the app
resolves over DNS-over-HTTPS and connects to the real server.

**v1.7.1 (2026-11-05)** — Inu-Manga's pre-migration chapters now read
from Inu (the app learned the site's second, older reader layout; these
chapters used to silently load another site's copy).

**v1.7.0 (2026-11-04)** — 1668Manga's older chapters read again (its
image CDN rejects Referer-bearing requests), Inu-Manga joins Search Mix
(20 sources total), Miku-Doujin search works, and searchless Doujin
sites stop showing a red error dot.

**v1.6.0 (2026-11-03)** — five new sites (19 total): Oremanga,
Madoo-Manga and 1668Manga in the main search, Niceoppai on Search Mix,
Manghaha on Search 18+ — all with type pills and working scoped search.
The Library's filter button now cycles through all four views
(All / Normal / Mix / 18+). Post-release fixes (2026-11-04, unreleased):
1668Manga's older chapters read again (its page CDN bans Referer
headers), and Inu-Manga joins Search Mix (20 sources total).

**v1.5.2 (2026-11-01)** — search works on every tab: the overlay assumed
the pre-Mix tab order, so Search Mix did nothing visible and Search 18+
bounced to the main tab; each tab now searches its own sites.

**v1.5.1 (2026-11-01)** — site-change fixes and feed polish: Nekopost's
signed-CDN image links re-fetch per open (chapters never strand on dead
cached links again), nano-manga chapter lists/dates/intros work (the site
moved its chapter list behind a background request), the Search Mix tab is
searchable (yaoi-filtered), Toonary series always read as manhwa with
mis-types auto-corrected, the reader self-corrects its mode by page shape,
scrolling keeps previous pages, cached intros render instantly (bulk DB
hydration), and Nano-Manga got its own accent color.

**v1.5.0 (2026-10-28)** — a Search Mix tab (mangary + whytoon,
normal and 18+ catalogs side by side with yaoi hidden by default),
nano-manga joins the main feed, the first feed paints progressively
instead of waiting for the slowest site, read-state/history refresh
after long reading sessions, history defaults to one row per chapter,
the library counts only chapters above your highest read as new, super
favorites pin to the top, bilingual titles merge and display together,
and the reader auto-switches manga-shaped pages to paged view.

**v1.4.5 (2026-10-28)** — site-rebuild fixes: Nekopost chapters open
again (the site moved its chapter endpoint), the Miku-Doujin feed pages
past the first screen (the site changed its pagination parameter), and
the expanded introduction collapses when tapped anywhere.

**v1.4.4 (2026-10-24)** — chapter-list polish: dateless chapters show
"ไม่ระบุวันที่" at full row height, and update dates are color-coded by
age on a theme-derived ladder (accent for fresh, drifting warm through
yellow/orange to red variants across the years). All 11 build phases
are complete; every batch landed as a commit with a `- [x] item
complete` checklist (see [CHANGELOG.md](./CHANGELOG.md) for the full
history).

**v1.4.3 (2026-10-24)** — fix round from on-phone reports: system bars
no longer return after chapter switches on MIUI (re-assert at entrance
settle), feed update times keep aging truthfully on sites that serve
stale cached copies (sticky anchors, db v10), search cards show the
intro text (borrowing a sibling site's synopsis when the primary has
none), Up-Manga/Dark-Manga search works again (rides the request
ladder), search results got a clear button, the reader top bar shows
the chapter ("ตอนที่ 628 · จาก dark-manga"), and recycled list rows can
no longer show another series' cover. All 11 build phases are complete;
every batch landed as a commit with a `- [x] item complete` checklist
(see [CHANGELOG.md](./CHANGELOG.md) for the full history).

**v1.4.2 (2026-10-23)** — reader pull polish. The drag-to-switch-chapter
indicator now sits in the space the page slide opens (the side the
next/previous chapter comes from) instead of over the artwork, and the
swipe distance to trigger the switch is tuned down — 160 px in the
paged (side-slide) reader, 200 px in webtoon and novel (was
420/400/300). All 11 build phases are complete; every batch landed
as a commit with a `- [x] item complete` checklist (see
[CHANGELOG.md](./CHANGELOG.md) for the full history).

**v1.4.1 (2026-10-23)** — patch: real update dates. The sites' homepages
are served from long-lived caches, so their relative labels ("4 วินาที")
were true only at page-generation time — cards sat "just updated" for
days and skewed the update-date filter. Labels are now anchored at the
page's real generation time (response `Last-Modified` / `Age`), so card
dates tick truthfully and genuinely fresh drops rank on top.

**v1.4.0 (2026-10-23)** — every source loads again. Cloudflare blocks
are answered by a per-site ladder: the normal stack, an embedded
Chromium network stack for TLS-fingerprint blocks (doujin-lc,
miku-doujin — blocked since v1, now live), and an in-app WebView that
clears "Just a moment..." challenges automatically (dark-manga). All 11
sources are enabled by default. The reader's pull-to-switch got a
Webtoon-style rework (page slides with the finger, dot-trail + arrow
indicator, bidirectional, smooth fall-back), the Android bars stay
hidden across chapter switches, hentaithai's feed pages properly, and
fin-manga covers are fixed. All 11 build phases are complete; every
batch landed as a commit with a `- [x] item complete` checklist (see
[CHANGELOG.md](./CHANGELOG.md) for the full history).

**v1.3.1 (2026-10-22)** — bug-fix release: per-chapter read-state
indicators, reader chrome carry-over, hentaithai /image/ detail pages.

## ⚠️ Disclaimer

Personal, local-use project. All content belongs to the source sites —
please support the translators and authors by visiting the original
websites.
