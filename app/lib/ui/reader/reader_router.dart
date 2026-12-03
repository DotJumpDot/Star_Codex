import 'package:flutter/material.dart';

import '../../data/dao/chapters_dao.dart';
import '../../data/dao/series_dao.dart';
import 'novel_reader_screen.dart';
import 'paged_reader_screen.dart';
import 'reader_screen.dart';

enum ReaderMode { webtoon, paged, novel }

/// Plan/11 §Shared plumbing — the per-series override
/// (`reader_mode_<seriesId>` ∈ auto|webtoon|paged|novel) wins over the
/// type default: manga → paged, novel → novel, else webtoon.
///
/// A NOVEL has no image pages: an image-mode choice (per-series "paged" /
/// "webtoon", or a global default of one) must never route it to the
/// image readers — that only produced `pages()` → "bad names" → a black
/// error screen the user could not read past (on-device report
/// 2026-12-03). Novels always resolve to the text reader.
ReaderMode resolveReaderMode(String? type, String? override) {
  if (type == 'novel') return ReaderMode.novel;
  switch (override) {
    case 'webtoon':
      return ReaderMode.webtoon;
    case 'paged':
      return ReaderMode.paged;
    case 'novel':
      return ReaderMode.novel;
  }
  return readerModeForType(type);
}

ReaderMode readerModeForType(String? type) => switch (type) {
  'manga' => ReaderMode.paged,
  'novel' => ReaderMode.novel,
  _ => ReaderMode.webtoon,
};

/// Doc 14 default-mode setting: the per-series override wins; 'auto' falls
/// through to the global default (`reader_mode_default`) and then the
/// type default. Pass the result as [openReader]'s modeOverride.
String? effectiveModeOverride(String perSeries, String globalDefault) {
  if (perSeries != 'auto') return perSeries;
  return globalDefault == 'auto' ? null : globalDefault;
}

/// Aspect-based mode self-correction (user reports 2026-10-28 +
/// 2026-11-01: type tags are only as good as the SITE's tagging —
/// nekopost files every comic under 'm', mangary files webtoons under
/// its "Manga" category). Only when NO explicit override chose the mode:
///  - untyped OR manhwa-typed series open in the webtoon reader, which
///    swaps to paged when pages turn out manga-shaped (existing 2026-10-28
///    behavior, extended to manhwa-typed);
///  - manga-typed series open in the paged reader, which swaps to
///    webtoon when pages turn out to be tall strips.
/// Explicit user/global choices are never second-guessed.
({bool toPaged, bool toWebtoon}) autoDetectFlags(String? type, String? override) => (
  toPaged: override == null && (type == null || type == 'manhwa'),
  toWebtoon: override == null && type == 'manga',
);

/// The single entry point every chapter tap funnels through (detail rows,
/// continue button, "read from which site" picker).
Future<void> openReader(
  BuildContext context, {
  required Chapter chapter,
  required String sourceId,
  required SeriesDao seriesDao,
  String? modeOverride,
}) async {
  final series = await seriesDao.byId(chapter.seriesId);
  final mode = resolveReaderMode(series?.type, modeOverride);
  final detect = autoDetectFlags(series?.type, modeOverride);
  if (!context.mounted) return;
  await Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => switch (mode) {
        ReaderMode.webtoon => ReaderScreen(
          chapter: chapter,
          autoDetectPaged: detect.toPaged,
        ),
        ReaderMode.paged =>
          PagedReaderScreen(chapter: chapter, autoDetectWebtoon: detect.toWebtoon),
        ReaderMode.novel => NovelReaderScreen(chapter: chapter),
      },
    ),
  );
}

/// System-bars handover between two readers (user report 2026-10-23:
/// the Android status/navigation bars came back after a force-drag
/// chapter switch and after a webtoon↔paged mode flip). The incoming
/// reader asserts immersive in its initState, but the OUTGOING reader's
/// dispose only runs when the new route's entrance animation COMPLETES —
/// its "restore the bars" call landed last and un-hid them. While this
/// flag is set, a disposing reader skips the restore: its successor
/// owns the system-UI state.
bool readerHandsOverSystemBars = false;

/// Every reader→reader replacement (chapter switch, mode flip) goes
/// through HERE so the handover flag is always set around the swap.
Future<void> replaceReaderRoute(
  BuildContext context,
  WidgetBuilder builder,
) async {
  readerHandsOverSystemBars = true;
  try {
    await Navigator.of(context)
        .pushReplacement(MaterialPageRoute<void>(builder: builder));
  } finally {
    // The old route's dispose (during the await above) already consumed
    // the flag; clear it defensively in case the swap never landed.
    readerHandsOverSystemBars = false;
  }
}

/// Mode flips apply to the OPEN reader, not just the next chapter (user
/// report 2026-10-19: flipping เว็บตูน ↔ หน้าต่อหน้า in the drawer used to
/// need an exit + re-enter). Callers save progress FIRST so the
/// replacement resumes at the same spot; when the freshly resolved mode
/// lands on the same screen as [current], this is a no-op.
Future<void> replaceWithResolvedReader(
  BuildContext context, {
  required Chapter chapter,
  required ReaderMode current,
  required SeriesDao seriesDao,
  String? modeOverride,
  bool chromeVisible = true,
}) async {
  final series = await seriesDao.byId(chapter.seriesId);
  final mode = resolveReaderMode(series?.type, modeOverride);
  if (mode == current || !context.mounted) return;
  await replaceReaderRoute(
    context,
    (_) => switch (mode) {
      ReaderMode.webtoon => ReaderScreen(
        chapter: chapter,
        chromeVisible: chromeVisible,
      ),
      ReaderMode.paged => PagedReaderScreen(
        chapter: chapter,
        chromeVisible: chromeVisible,
      ),
      ReaderMode.novel => NovelReaderScreen(
        chapter: chapter,
        chromeVisible: chromeVisible,
      ),
    },
  );
}
