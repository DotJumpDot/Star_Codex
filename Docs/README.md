# Star Codex — Docs

Local-first, Android manga/manhwa/manhua/novel reader ("Star Codex") for
27 live Thai sites in five tabs (11 in the main feed, 4 mixed-catalog for
search, 5 doujin, 1 webtoon, 6 coin shops), built with Flutter. Personal
use only.
Repo: https://github.com/DotJumpDot/Star_Codex (this folder is the repo root).

| Doc | What it is |
|---|---|
| [HANDOFF.md](./HANDOFF.md) | Session-to-session state + the release recipe — **read first** |
| [SOURCES.md](./SOURCES.md) | Per-site reference: adapter, quirks, grid support, known blocks |
| [ARCHITECTURE.md](./ARCHITECTURE.md) | How the app is put together (Maki-style overview) |
| [BUILD.md](./BUILD.md) | Setting up the toolchain on this PC and building the APK |
| [RELEASING.md](./RELEASING.md) | The release runbook: bump → build → sign → publish |
| [HOW_TO_RUN.md](./HOW_TO_RUN.md) | Dev workflow: run on phone, hot reload, verify sources, logs |
| [PLAN_NOTES.md](./PLAN_NOTES.md) | Post-plan invariants & gotchas (source quirks, migrations, covers) |
| [PERF_PLAN.md](./PERF_PLAN.md) | The v1.9.2 performance batch plan + measured numbers |
| [BATCH_PLAN_2026-12-06.md](./BATCH_PLAN_2026-12-06.md) | The v1.9.3/v1.9.4 batch plan (search, detail, oremanga, db, images, lazy lists, bully rewrite) |
| [BATCH_PLAN_2026-12-06-2.md](./BATCH_PLAN_2026-12-06-2.md) | The v1.9.5 batch plan (feed dates, reader yield, day-level exact times) |
| [QA-ON-DEVICE.md](./QA-ON-DEVICE.md) | The v1.0.0 on-device QA log (8 bugs found + fixed) |
| [QA-SESSION-PROGRESS.md](./QA-SESSION-PROGRESS.md) | The detailed working log behind that QA log |
| [../CHANGELOG.md](../CHANGELOG.md) | One line per completed batch (repo root) |
| [Plan/](./Plan/) | The complete build plan (16 documents) — start at [Plan/README.md](./Plan/README.md) |

## Project in one paragraph

**Star Codex** is a Flutter Android app that reads from **27 live Thai
sites in five tabs**: the main feed (11 — six WordPress-Madara sites,
madoo, 1668, oremanga, bully-manga, and nekopost, which also carries
นิยาย novels), the **Search Mix tab** (4 mixed normal+18+ catalogs, yaoi
filtered by default), the **Doujin 18+ page** (5), the **Webtoon tab**
(webtoons.com/th — free Originals + Canvas) and the **Bookstore tab**
(6 Thai coin shops, free chapters only — a locked chapter is never
requested). All 27 ship enabled; Cloudflare-blocked sites climb the WAF
ladder (dio → cronet → webview). A source belongs to exactly one tab —
see [SOURCES.md](./SOURCES.md).
Reading is streaming like a website; every viewed page is silently
cached as WebP q80, content-hash deduplicated across sites (measured
−58% size), with an LRU cache (5 GB default) that cleans itself and a
20 GB pinned-download quota. The same title on several sites merges into
one library entry (Thai title kept, original name shown as subtitle)
with per-chapter source fallback, and cards enrich themselves in the
background (dates, covers) when the listings alone don't carry them.
The update feed itself is built from each site's own recent-updates
grid, so its order and its "x minutes ago" stamps match the website
(since v1.3.0); a stored date only ever ages, and day-labelled sites get
their chapter's exact time fetched once per new chapter.
Navigation is a left drawer — Browse · Mix · Doujin 18+ · Webtoon ·
Bookstore · Library · History · Offline · Settings. Thai-first UI with an
English toggle, 26 themes (including a true-black OLED family), 12 fonts.
SQLite schema v17. No server, no cloud, no login.

## Key decisions

See [Plan/00-DECISIONS.md](./Plan/00-DECISIONS.md) — the locked contract
(filter defaults OFF, streaming reading, storage rules, source set).
Post-plan changes are recorded in [PLAN_NOTES.md](./PLAN_NOTES.md) and
the [CHANGELOG](../CHANGELOG.md).
