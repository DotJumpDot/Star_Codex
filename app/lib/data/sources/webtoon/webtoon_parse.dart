/// WEBTOON Thai (webtoons.com/th) markup parsers — split from the source
/// class so the card/detail/reader shapes stay unit-testable without any
/// network. Every selector here was probed on the LIVE site 2026-12-03
/// (captures in `Docs/Reseach/captures/webtoons.tar.gz`); the class doc
/// comment in `webtoon_source.dart` carries the field table.
library;

import 'package:html/dom.dart' as html_dom;
import 'package:html/parser.dart' as html_parser;

import '../../../core/utils/thai.dart';
import '../source_api.dart';

/// Originals weekday slugs, indexed by `DateTime.weekday - 1`
/// (Monday first). The schedule URL is `/th/originals/<slug>`.
const webtoonWeekdaySlugs = <String>[
  'monday',
  'tuesday',
  'wednesday',
  'thursday',
  'friday',
  'saturday',
  'sunday',
];

/// `https://www.webtoons.com` — the resolution base for card hrefs.
const webtoonOrigin = 'https://www.webtoons.com';

/// Originals listing cards — used by the weekday schedule
/// (`a.link._originals_title_a`) and the per-genre list
/// (`a.link._genre_title_a`); both share the same child structure:
/// `div.image_wrap > img[src]`, `div.image_wrap[data-title-unsuitable-
/// for-children]`, optional `span.badge_up2`/`span.badge_new2`,
/// `strong.title`, `div.author`, `div.genre`, `div.view_count`.
///
/// [dayMidnightMs] is the LOCAL midnight epoch of the schedule day
/// (`/th/originals/<weekday>` = that day's series). Cards then carry
/// `dayMidnightMs - position*60000` so the app's time sort keeps the
/// site's within-day order while placing whole days correctly. Null for
/// the per-genre catalog (no day context → no stamp).
List<SourceSeries> parseWebtoonOriginalsCards(
  String body, {
  int? dayMidnightMs,
}) {
  final doc = html_parser.parse(body);
  final anchors =
      doc.querySelectorAll('a.link._originals_title_a, a.link._genre_title_a');
  final out = <SourceSeries>[];
  final seen = <String>{};
  for (var i = 0; i < anchors.length; i++) {
    final a = anchors[i];
    final href = _abs(a.attributes['href']);
    final title = a.querySelector('strong.title')?.text.trim() ?? '';
    if (href == null || title.isEmpty || !seen.add(href)) continue;
    out.add(SourceSeries(
      url: href,
      title: title,
      coverUrl: _abs(a.querySelector('div.image_wrap img')?.attributes['src']),
      type: 'manhwa',
      lastUpdatedMs: dayMidnightMs == null ? null : dayMidnightMs - i * 60000,
      genres: _cardGenres(a.querySelector('div.genre')?.text),
      isAdult: _cardIsAdult(a),
    ));
  }
  return out;
}

/// Canvas browse cards (`/th/canvas/list?genreTab=…`) — `a.challenge_item`
/// with `span.img_area[data-title-unsuitable-for-children] > img[src]`,
/// `p.genre`, `p.subj`, `p.author`; the square cover uses `?type=f164_164`.
///
/// Canvas cards carry no date. `span.badge_up2` ("อัป" = updated today) is
/// the only recency hint, so only those cards get a stamp:
/// `todayMidnightMs - (indexOffset + position)*60000`. [indexOffset] keeps
/// the stamp order monotonic across pages (20 cards/page).
List<SourceSeries> parseWebtoonCanvasCards(
  String body, {
  int? todayMidnightMs,
  int indexOffset = 0,
}) {
  final doc = html_parser.parse(body);
  final anchors = doc.querySelectorAll('a.challenge_item');
  final out = <SourceSeries>[];
  final seen = <String>{};
  for (var i = 0; i < anchors.length; i++) {
    final a = anchors[i];
    final href = _abs(a.attributes['href']);
    final title = a.querySelector('p.subj')?.text.trim() ?? '';
    if (href == null || title.isEmpty || !seen.add(href)) continue;
    final updatedToday = a.querySelector('span.badge_up2') != null;
    out.add(SourceSeries(
      url: href,
      title: title,
      coverUrl: _abs(a.querySelector('img[src]')?.attributes['src']),
      type: 'manhwa',
      lastUpdatedMs: updatedToday && todayMidnightMs != null
          ? todayMidnightMs - (indexOffset + i) * 60000
          : null,
      genres: _cardGenres(a.querySelector('p.genre')?.text),
      isAdult: _cardIsAdult(a),
    ));
  }
  return out;
}

/// Search result cards (`/th/search/originals|canvas`) — `a.link._card_item`
/// with `div.image_wrap > img[src]`, `strong.title`, `div.author`, the
/// adult flag on `div.image_wrap` and `data-webtoon-type` telling an
/// Original ("WEBTOON") from a Canvas series ("CHALLENGE"). No dates.
List<SourceSeries> parseWebtoonSearchCards(String body) {
  final doc = html_parser.parse(body);
  final out = <SourceSeries>[];
  final seen = <String>{};
  for (final a in doc.querySelectorAll('a.link._card_item')) {
    final href = _abs(a.attributes['href']);
    final title = a.querySelector('strong.title')?.text.trim() ?? '';
    if (href == null || title.isEmpty || !seen.add(href)) continue;
    out.add(SourceSeries(
      url: href,
      title: title,
      coverUrl: _abs(a.querySelector('div.image_wrap img')?.attributes['src']),
      type: 'manhwa',
      isAdult: _cardIsAdult(a),
    ));
  }
  return out;
}

/// Detail-page header (page 1 of the chapter list): title
/// `h1.subj` (Originals) or `h3.subj` (Canvas), genres `h2.genre` /
/// `p.genre`, synopsis `p.summary` (Canvas: `og:description` meta),
/// status from `p.day_info span.txt_ico_completed` / `span.txt_ico_up`,
/// cover from `og:image` (falls back to `span.thmb img`).
/// Chapters are parsed separately and merged by the source class.
SourceSeriesDetail parseWebtoonDetailHeader(String body, String sourceUrl) {
  final doc = html_parser.parse(body);
  final title = _nonEmpty(doc.querySelector('h1.subj')?.text) ??
      _nonEmpty(doc.querySelector('h3.subj')?.text) ??
      '';
  if (title.isEmpty) {
    throw SourceException(
      'webtoon',
      SourceErrorKind.parse,
      detail: 'no series title on $sourceUrl',
    );
  }
  final tags = <String>[];
  for (final el in doc.querySelectorAll(
      '.detail_header h2.genre, .detail_header p.genre')) {
    final text = el.text.trim();
    if (text.isNotEmpty && !tags.contains(text)) tags.add(text);
  }
  return SourceSeriesDetail(
    title: title,
    description: _nonEmpty(doc.querySelector('p.summary')?.text) ??
        _nonEmpty(_meta(doc, 'og:description')),
    tags: tags,
    type: 'manhwa',
    status: _status(doc),
    coverUrl: _abs(_meta(doc, 'og:image')) ??
        _abs(doc.querySelector('span.thmb img')?.attributes['src']),
    chapters: const [],
  );
}

/// One chapter-list page: every `ul#_listUl > li._episodeItem` row.
/// Rows carrying a lock/price marker (`.ico_lock3`, `.ico_money`,
/// `._btnLock`) are dropped defensively — the Thai service is free today
/// (`isAvailableCoinShop:false`, `FREE_POLICY`), so this should never
/// fire; if the locale ever sells episodes the app must not open them.
List<SourceChapter> parseWebtoonChapterRows(String body) {
  final doc = html_parser.parse(body);
  final out = <SourceChapter>[];
  for (final li in doc.querySelectorAll('ul#_listUl li._episodeItem')) {
    if (li.querySelector('.ico_lock3, .ico_money, ._btnLock') != null) {
      continue;
    }
    final a = li.querySelector('a.detail_list_link') ?? li.querySelector('a');
    final href = _abs(a?.attributes['href']);
    if (href == null) continue;
    final title = _nonEmpty(li.querySelector('.subj span')?.text) ??
        _nonEmpty(li.querySelector('.subj')?.text) ??
        '';
    final number = double.tryParse(li.attributes['data-episode-no'] ?? '') ??
        parseChapterNumber(title);
    if (number == null) continue;
    out.add(SourceChapter(
      url: href,
      title: title.isEmpty ? 'ตอนที่ ${formatChapterNumber(number)}' : title,
      number: number,
      uploadedAt: _parseWebtoonDate(
        li.querySelector('span.date')?.text.trim() ?? '',
      ),
    ));
  }
  return out;
}

/// Page numbers advertised by `div.paginate a.pg_page` / `a.pg_next`
/// (`&page=N` hrefs). The current page is a `<a href="#">` and simply
/// does not contribute. Only pages 1–10 of a block appear per response,
/// so callers walk the highest advertised page until it stops growing.
Set<int> parseWebtoonChapterPageNumbers(String body) {
  final doc = html_parser.parse(body);
  final out = <int>{};
  for (final a in doc
      .querySelectorAll('div.paginate a.pg_page, div.paginate a.pg_next')) {
    final href = a.attributes['href'] ?? '';
    final n = int.tryParse(Uri.tryParse(href)?.queryParameters['page'] ?? '');
    if (n != null && n > 0) out.add(n);
  }
  return out;
}

/// Total chapter-list page count derived from the inline
/// `window.__episodeListState__.episodeListParam.serviceEpisodeNoList`
/// array (the site's own full episode-number list, 10 rows per page).
/// Absent on Canvas pages → null, and the source walks the paginate block
/// instead.
int? parseWebtoonChapterPageHint(String body) {
  final m = RegExp(r'serviceEpisodeNoList\s*:\s*\[([^\]]*)\]').firstMatch(body);
  if (m == null) return null;
  final count = m
      .group(1)!
      .split(',')
      .where((part) => part.trim().isNotEmpty)
      .length;
  if (count == 0) return null;
  return (count + 9) ~/ 10;
}

/// Viewer page images: `div#_imageList img._images` in top→bottom order.
/// The REAL page URL is `data-url`; `src` is a transparent placeholder
/// (`webtoons-static.pstatic.net/image/bg_transparency.png`) and must never
/// be used. All `data-url` values are absolute (`webtoon-phinf.pstatic.net`).
List<String> parseWebtoonPageImages(String body) {
  final doc = html_parser.parse(body);
  final out = <String>[];
  for (final img in doc.querySelectorAll('#_imageList img._images')) {
    final url = _abs(img.attributes['data-url']);
    if (url != null) out.add(url);
  }
  return out;
}

/// Originals genre tabs from any `/th/genres…` page
/// (`a.snb_tab[data-genre]`, e.g. `romance`, `web_novel`, `tiptoon`) with
/// their Thai display names.
List<SourceGenre> parseWebtoonOriginalsGenres(String body) {
  final doc = html_parser.parse(body);
  final out = <SourceGenre>[];
  final seen = <String>{};
  for (final a in doc.querySelectorAll('a.snb_tab[data-genre]')) {
    final href = a.attributes['href'] ?? '';
    if (!href.contains('/th/genres/')) continue;
    final code = (a.attributes['data-genre'] ?? '').trim().toLowerCase();
    final name = a.text.trim();
    if (code.isEmpty || name.isEmpty || !seen.add(code)) continue;
    out.add(SourceGenre(name: 'ออริจินัล · $name', term: 'o:$code'));
  }
  return out;
}

/// Canvas genre tabs from `/th/canvas/list` (`a.snb_tab` with
/// `?genreTab=<TAB>`, incl. `ALL`).
List<SourceGenre> parseWebtoonCanvasGenres(String body) {
  final doc = html_parser.parse(body);
  final out = <SourceGenre>[];
  final seen = <String>{};
  for (final a in doc.querySelectorAll('a.snb_tab')) {
    final uri = Uri.tryParse(a.attributes['href'] ?? '');
    final tab = uri?.queryParameters['genreTab']?.trim();
    final name = a.text.trim();
    if (tab == null || tab.isEmpty || name.isEmpty || !seen.add(tab)) continue;
    out.add(SourceGenre(name: 'Canvas · $name', term: 'c:$tab'));
  }
  return out;
}

// --- helpers ---------------------------------------------------------------

/// Thai month abbreviations with the site's embedded dots (`ธ.ค.`,
/// `พ.ย.`, … — spec §10) plus the full names. [parseSiteDate] cannot eat
/// the internal dots (`[Thai]+\.?` allows only ONE trailing dot), so the
/// site's `D MMM YYYY` rows need this local table before it can fall
/// back for anything else.
const _webtoonThaiMonths = <String, int>{
  'ม.ค.': 1, 'ก.พ.': 2, 'มี.ค.': 3, 'เม.ย.': 4, 'พ.ค.': 5, 'มิ.ย.': 6,
  'ก.ค.': 7, 'ส.ค.': 8, 'ก.ย.': 9, 'ต.ค.': 10, 'พ.ย.': 11, 'ธ.ค.': 12,
  'มกราคม': 1, 'กุมภาพันธ์': 2, 'มีนาคม': 3, 'เมษายน': 4,
  'พฤษภาคม': 5, 'มิถุนายน': 6, 'กรกฎาคม': 7, 'สิงหาคม': 8,
  'กันยายน': 9, 'ตุลาคม': 10, 'พฤศจิกายน': 11, 'ธันวาคม': 12,
};

/// `20 พ.ย. 2026` → that day at LOCAL 20:00 (the same anchor
/// [parseSiteDate] uses for date-only rows; the site shows no clock time).
int? _parseWebtoonDate(String raw) {
  final s = raw.trim();
  if (s.isEmpty) return null;
  final m = RegExp(r'(\d{1,2})\s+(\S+)\s+(\d{4})').firstMatch(s);
  if (m != null) {
    final month = _webtoonThaiMonths[m.group(2)];
    if (month != null) {
      return DateTime(
        int.parse(m.group(3)!),
        month,
        int.parse(m.group(1)!),
        20,
      ).millisecondsSinceEpoch;
    }
  }
  return parseSiteDate(s);
}

String? _meta(html_dom.Document doc, String property) => _nonEmpty(doc
    .querySelector('meta[property="$property"]')
    ?.attributes['content']);

String? _status(html_dom.Document doc) {
  final day = doc.querySelector('p.day_info');
  if (day == null) return null;
  if (day.querySelector('span.txt_ico_completed') != null) return 'completed';
  if (day.querySelector('span.txt_ico_up') != null) return 'ongoing';
  return null;
}

/// The card's genre text plus a Thai yaoi marker when the site files the
/// title under its BL catalog (Canvas/Originals `BL_GL`, displayed as
/// "LGBTQ+ / Y") so the Mix tab's yaoi filter (`วาย` in browse_repo)
/// recognizes it — the site itself never spells "yaoi".
List<String> _cardGenres(String? text) {
  final t = text?.trim() ?? '';
  if (t.isEmpty) return const [];
  final lower = t.toLowerCase();
  final bl = lower.contains('lgbtq') ||
      t.contains('วาย') ||
      RegExp(r'(^|[^a-z])bl([^a-z]|$)').hasMatch(lower);
  return [t, if (bl && !t.contains('วาย')) 'วาย'];
}

bool _cardIsAdult(html_dom.Element card) {
  final el = card.querySelector('[data-title-unsuitable-for-children]');
  return el?.attributes['data-title-unsuitable-for-children']
          ?.trim()
          .toLowerCase() ==
      'true';
}

String? _nonEmpty(String? s) =>
    (s == null || s.trim().isEmpty) ? null : s.trim();

/// Resolve an href/src against [webtoonOrigin]; only http(s) URLs with a
/// real path survive (a `#` placeholder must never become a series,
/// chapter or image URL).
String? _abs(String? raw) {
  final t = raw?.trim();
  if (t == null || t.isEmpty) return null;
  final parsed = Uri.tryParse(t);
  if (parsed == null) return null;
  final resolved = Uri.parse(webtoonOrigin).resolveUri(parsed);
  if (!resolved.isScheme('http') && !resolved.isScheme('https')) return null;
  if (resolved.host.isEmpty) return null;
  if (resolved.path.isEmpty || resolved.path == '/') return null;
  return resolved.toString();
}
