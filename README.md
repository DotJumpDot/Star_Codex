<div align="center">

<img src="Picture/star_codex_logo.png" width="150" alt="Star Codex logo" />

# Star Codex

**Local-first manga · manhwa · manhua · novel reader for Thai sources**

One app instead of 27 websites — read like a site, cache like an app.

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
- **27 live sites in five tabs** — the main feed carries 11 (six
  WordPress-Madara sites, madoo, 1668, oremanga, bully-manga, and
  nekopost for comics + Thai novels). Search everything at once,
  filter by site, browse per-site genres, sort the results (latest/oldest
  update, most/fewest chapters — latest update by default), and flip
  the feed between ล่าสุด and ยอดนิยม (server-side popularity on the
  sites that support it); the same title on several sites merges into a
  single card (Thai title kept, original as subtitle). The Search Mix
  tab adds 4 mixed-catalog sites, the Doujin page 5 more of its own, the
  **Webtoon tab** covers webtoons.com/th (free Originals + Canvas), and
  the **Bookstore tab** puts six Thai coin-shop platforms in one feed
  (kairew, readtoon, pengi, duckki, readrealm, chaply — free chapters
  only, locked ones are never requested). A source belongs to exactly one
  tab; adult and mixed catalogs never appear in the main feed.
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
- **Dates only ever age** — a card's age never snaps back to "just now"
  after a refresh or an app start, even on sites that label chapters by
  day only ("today"): the series page's exact time is fetched once per
  new chapter, so the card shows the chapter's real age and keeps it
- **Refresh a series on demand** — the detail page's ⋯ menu re-fetches
  every linked site immediately, so a chapter the feed already shows
  appears without waiting out the 12 h link cache; the menu panel is
  tinted and outlined so it stands out from the page
- **Reading priority** — background refreshes, cover work and the
  library update check pause while a chapter is open and resume shortly
  after you leave the reader, so reading right after opening the app is
  smooth
- **Background enrichment** — cards missing dates or covers get them
  filled in automatically from a budgeted detail fetch, no tapping needed;
  dated cards are re-checked every 6 h, a card the site's grid lists is
  refreshed from that label (no extra request), and a day-labelled card
  fetches its series page once per new chapter to pin the exact time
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
  with size estimates; capped by a configurable 20 GB quota; up to 10
  chapters download at the same time (adjustable in Settings, default 3)
  and the queue shows each one's page progress, with per-row pause /
  resume / delete and a pause-all / resume-all button; the Offline tab
  only lists files that are really on disk, and tapping a downloaded
  series (or a queue row) jumps straight to its title
- **Offline shelf** — the Offline page is a readable shelf: a storage
  card with the used space and how much is ready, per-series cards with
  cover and "N chapters · X MB", counts on every section, and a long
  waiting queue folded behind "show N more" so the ready list stays in
  reach

### App
- **Thai-first UI** with a full English toggle
- **26 themes** — Stardust, the Monokai family, Nord, Dracula, Tokyo
  Night, Gruvbox, Rosé Pine, Sakura, Solarized and more, plus a
  **true-black OLED family** (white / red / orange / pink / green
  accents on #000000)
- **12 fonts** — Thai (Sarabun, Prompt, Kanit, IBM Plex Sans Thai, …) and
  Latin picks, live-previewed in Settings
- **Safe by construction** — every network request goes through URL
  scheme/host validation; nothing is ever sent off-device

## 📖 Sources

**27 live sites across five tabs — all of them enabled.** A source belongs
to exactly one tab; adult and mixed catalogs never appear in the main
feed.

Main feed (11):

| Site | Content | Adapter |
|---|---|---|
| go-manga.com | Manhwa / Manhua / Manga | WordPress-Madara (ts) |
| slow-manga.net | Manhwa / Manga | WordPress-Madara (ts) |
| up-manga.com | Manhwa / Manhua | WordPress-Madara (ts) |
| dark-manga.com | Manhwa | WordPress-Madara (ts) |
| fin-manga.com | Manhwa | WordPress-Madara (ts) |
| nano-manga.com | Manhwa / Manga | WordPress-Madara (classic) |
| madoo-manga.com | Manhwa | WordPress-Madara (ts) |
| 1668manga.com | Manhwa / Manhua | WordPress-Madara (ts) |
| oremanga.net | Manhwa / Manga | custom (Next.js) |
| bully-manga.com | Manhwa / Manhua | custom (Next.js) |
| nekopost.net | Comics + Thai novels (นิยาย) | custom JSON API |

Search Mix tab (4 — normal + 18+ catalogs, yaoi filtered by default):

| Site | Content | Adapter |
|---|---|---|
| mangary.com | mixed manga / webtoon | Toonary (Next.js) |
| whytoon.com | mixed, BL-heavy | Toonary (Next.js) |
| niceoppai.net | mixed manga | custom WordPress |
| inu-manga.net | manga / manhwa / manhua | WordPress-Madara (ts) |

Doujin 18+ page (5 — separate destination):

| Site | Content | Adapter |
|---|---|---|
| ntr-manga.net | Manga (18+) | WordPress-Madara (ts) |
| doujin-lc.net | Manhwa (18+) | WordPress-Madara (classic) |
| hentaithai.net | Manga (18+) | custom one-shot |
| miku-doujin.com | Manga (18+) | custom one-shot |
| manghaha.com | Manhwa (18+) | custom WordPress |

Webtoon tab (1):

| Site | Content | Adapter |
|---|---|---|
| webtoons.com/th | Free Originals + Canvas | custom HTML |

Bookstore tab (6 Thai coin shops — free chapters only, locked ones are
never requested):

| Site | Content | Adapter |
|---|---|---|
| kairew.com | webtoons + novels | custom JSON + Inertia |
| readtoon.com | webtoons + novels | RSC flight + tRPC |
| pengi.co | webtoons + novels | Nuxt (nuxtshop) |
| duckki.net | webtoons + novels | Nuxt (nuxtshop) |
| readrealm.co | webtoons + novels | JSON API + RSC |
| chaply.net | webtoons + novels | JSON API |

Cloudflare-blocked sites (dark-manga's whole-site challenge, doujin-lc's
and miku's TLS fingerprinting, pengi's front) are handled by the app's
**WAF ladder**: the normal stack first, an embedded Chromium network stack
(cronet) for fingerprint blocks, and an in-app WebView that clears
"Just a moment..." challenges automatically.

## 📥 Download & install

Grab `StarCodex-<version>.apk` from the
[latest release](https://github.com/DotJumpDot/Star_Codex/releases/latest)
and install it (allow "install from unknown sources" when prompted).
Requires Android 7.0+ (API 24).

> **Upgrading from a debug/test build?** Uninstall it first — release
> builds are signed with a different key.

See [what changed in v1.9.9](https://github.com/DotJumpDot/Star_Codex/releases/tag/v1.9.9).

## 🛠️ Tech stack

- **Flutter 3.47 / Dart** — Material 3, no codegen (plain classes, manual
  Riverpod providers)
- **SQLite** (sqflite) — append-only migrations, currently v17
- **Image pipeline** — download → magic-byte validation → SHA-256 dedup →
  WebP q80 recompress (flutter_image_compress) → atomic write; hashing
  and oversized-strip slicing run on background threads/isolates so
  loading never stutters scrolling
- **Scraping** — `html` parser for the Madara/ts/classic themes and the
  custom engines; JSON POST API for nekopost; WAF ladder (dio → cronet →
  webview) for Cloudflare-blocked sites
- **675 tests**, `flutter analyze` clean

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

## ⚠️ Disclaimer

Personal, local-use project. All content belongs to the source sites —
please support the translators and authors by visiting the original
websites.
