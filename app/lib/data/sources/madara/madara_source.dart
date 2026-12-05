import 'dart:convert';

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:html/dom.dart' as html_dom;
import 'package:html/parser.dart' as html_parser;

import '../../../core/net/net_exception.dart';
import '../../../core/net/safe_http.dart';
import '../../../core/utils/page_time.dart';
import '../../../core/utils/thai.dart';
import '../../../core/utils/title_norm.dart';
import '../source_api.dart';
import 'configs.dart';

/// Shared adapter for the four Thai aggregator sites (Plan/05).
///
/// All four run WordPress with MangaStream-family ("ts") themes — see the
/// DRIFT RECORD in Plan/05 (live re-verified 2026-10-17). One engine, four
/// [MadaraSiteConfig]s.
class MadaraSource implements Source {
  MadaraSource(this.config, this.http);

  final MadaraSiteConfig config;
  final SafeHttp http;

  @override
  String get id => config.id;
  @override
  String get name => config.name;
  @override
  String get baseUrl => config.baseUrl;
  @override
  String get referer => '$baseUrl/';
  @override
  // 1668manga's page CDN (img.168toon.com) 403s "error code: 1011" on
  // legacy-path requests that carry ANY Referer (probed 2026-11-04);
  // no-Referer fetches succeed for every chapter there.
  String? get imageReferer => config.noImageReferer ? null : referer;
  @override
  bool get supportsNovels => false; // §7.6: novels are nekopost-only

  @override
  // Interface default spelled out: these sites serve permanent page URLs.
  bool get pageUrlsExpire => false;

  /// Page 1 of the update-order feed LEADS with the homepage recent grid
  /// (probed 2026-10-22): the grid is the site's own "updated recently"
  /// view with server-rendered order + precise relative stamps, while the
  /// archive's `order=update` diverges from it — fin intermittently
  /// serves plain A-Z, up/dark sort by the lagging chapterdate, so the
  /// feed order and dates the user cross-checks against the site must
  /// come from the grid. Grid entries that link the series directly are
  /// injected as full items; the archive tail follows (deduped). Chapter
  /// -linked grids (slow-manga) can't inject URLs — their archive order
  /// already matches the grid (probed), so only the precise stamps are
  /// borrowed onto the archive tiles. A grid that fails to load or parses
  /// empty degrades to today's archive-only behavior; popular/page>1 are
  /// archive-only (the grid has no such ordering/pagination).
  @override
  Future<List<SourceSeries>> latest({
    int page = 1,
    bool popular = false,
  }) async {
    Future<List<SourceSeries>> archive() => _parseTiles(
      Uri.parse('$baseUrl/${config.archivePath}/').replace(
        queryParameters: {
          'order': popular ? 'popular' : 'update',
          'page': '$page',
        },
      ),
    );
    if (popular || page > 1) return archive();
    List<SourceRecentStamp> home;
    try {
      home = await recentStamps();
    } catch (_) {
      home = const []; // grid is a garnish — never fail the feed over it
    }
    final archiveItems = await archive();
    if (home.isEmpty) return archiveItems;
    final stampByNorm = {
      for (final e in home) normalizeTitle(e.title): e.stampMs,
    };
    final linked = [
      for (final e in home)
        if (e.url.isNotEmpty)
          SourceSeries(
            url: e.url,
            title: e.title,
            coverUrl: e.coverUrl,
            chapterCountHint: e.chapterCountHint,
            lastUpdatedMs: e.stampMs,
          ),
    ];
    if (linked.isEmpty) {
      // Chapter-linked grids (slow-manga): nothing to inject — the
      // archive keeps its order and only borrows the precise stamps.
      return [for (final s in archiveItems) _withBorrowedStamp(s, stampByNorm)];
    }
    final seen = linked.map((s) => s.url).toSet();
    return [
      ...linked,
      for (final s in archiveItems)
        if (!seen.contains(s.url)) _withBorrowedStamp(s, stampByNorm),
    ];
  }

  /// Archive tile with the grid's precise stamp when the titles match.
  SourceSeries _withBorrowedStamp(
    SourceSeries s,
    Map<String, int> stampByNorm,
  ) {
    final stamp = stampByNorm[normalizeTitle(s.title)];
    return stamp == null
        ? s
        : SourceSeries(
            url: s.url,
            title: s.title,
            coverUrl: s.coverUrl,
            chapterCountHint: s.chapterCountHint,
            type: s.type,
            lastUpdatedMs: stamp,
          );
  }

  @override
  Future<List<SourceSeries>> search(String query, {int page = 1}) async {
    if (!config.searchSupported) {
      throw SourceException(
        id,
        SourceErrorKind.cloudflare,
        detail: 'search endpoint blocked (Cloudflare) — use latest()',
      );
    }
    final uri = Uri.parse('$baseUrl/').replace(
      queryParameters: {
        's': query,
        'post_type': 'wp-manga',
        if (page > 1) 'page': '$page',
      },
    );
    final body = await _fetchPage(uri);
    // Redirect guard (user report 2026-12-06: a search "still shows the
    // normal feed"). nano-manga answers a search with no match with a 301
    // to its homepage; following it turned the site's latest grid into
    // "results". A site that sends the search off its `?s=` URL has no
    // answer for it — that is an empty result, never the feed.
    final finalUrl = body.uri;
    if (finalUrl != null && !finalUrl.queryParameters.containsKey('s')) {
      return const [];
    }
    if (config.classicLayout) {
      // Search rows ONLY — `.page-item-detail` is the archive/homepage
      // grid, which must never pass for a search hit.
      final rows = parseClassicSearchRows(body.body);
      if (_looksLikeCloudflare(body.body) && rows.isEmpty) {
        throw SourceException.cloudflare(id);
      }
      return rows;
    }
    return _parseTilesBody(body.body);
  }

  Future<List<SourceSeries>> _parseTiles(Uri uri) async =>
      _parseTilesBody(await _fetch(uri));

  /// Feed/archive tiles for either layout (search has its own entry point
  /// in [search] — it must never read the archive rows).
  List<SourceSeries> _parseTilesBody(String body) {
    if (config.classicLayout) {
      final rows = parseClassicRows(body);
      if (_looksLikeCloudflare(body) && rows.isEmpty) {
        throw SourceException.cloudflare(id);
      }
      return rows;
    }
    final doc = html_parser.parse(body);
    final tiles = doc.querySelectorAll('.listupd .bsx');
    if (tiles.isEmpty) {
      // A challenge page instead of content → Cloudflare (04 §3).
      if (_looksLikeCloudflare(body)) {
        throw SourceException.cloudflare(id);
      }
      return const [];
    }
    return tiles
        .map((tile) {
          final a = tile.querySelector('a');
          final href = a?.attributes['href'] ?? '';
          final title = (a?.attributes['title'] ?? a?.text ?? '').trim();
          final img = tile.querySelector('img');
          final cover = _bestCoverUrl(img);
          final type = tile.querySelector('.typename')?.text.trim();
          // `.epxs` = latest-chapter label on listing tiles ("ตอนที่ 280",
          // drift-verified 2026-10-17) — the only chapter-count signal in
          // listings/search; used for merge primary-pick + min-chapters filter.
          final latestChapter = parseChapterNumber(
            tile.querySelector('.epxs')?.text.trim() ?? '',
          );
          return SourceSeries(
            url: href,
            title: title,
            coverUrl: _absolutize(cover),
            chapterCountHint: latestChapter?.toInt(),
            type: _normalizeType(type),
          );
        })
        .where((s) => s.url.isNotEmpty && s.title.isNotEmpty)
        .toList();
  }

  /// CLASSIC Madara SEARCH rows only (`.c-tabs-item__content`). Search must
  /// never take `.page-item-detail`: those are archive/homepage rows, and
  /// nano-manga 301s a no-match search to its homepage — the shared parser
  /// returned the site's latest grid as "results" (user report 2026-12-06).
  @visibleForTesting
  List<SourceSeries> parseClassicSearchRows(String body) =>
      _classicRowsOrCloudflare(body, '.c-tabs-item__content');

  List<SourceSeries> _classicRowsOrCloudflare(String body, String selector) {
    final doc = html_parser.parse(body);
    final rows = doc.querySelectorAll(selector);
    if (rows.isEmpty) {
      if (_looksLikeCloudflare(body)) throw SourceException.cloudflare(id);
      return const [];
    }
    return _classicRows(rows);
  }

  /// CLASSIC Madara FEED rows (doujin-lc, config.classicLayout): archive
  /// rows are `.page-item-detail` inside one big-thumbnail listing panel
  /// (the panel itself carries a stray `.c-tabs-item` wrapper — never
  /// select THAT, it matches the whole page). Never nested in each other;
  /// deduped by URL just in case (probed 2026-10-19).
  @visibleForTesting
  List<SourceSeries> parseClassicRows(String body) => _classicRowsOrCloudflare(
        body,
        '.page-item-detail, .c-tabs-item__content',
      );

  List<SourceSeries> _classicRows(Iterable<html_dom.Element> rows) {
    final seen = <String>{};
    final out = <SourceSeries>[];
    for (final row in rows) {
      final a =
          row.querySelector('.post-title a') ??
          row.querySelector('.item-thumb a[href]') ??
          row.querySelector('h3 a') ??
          row.querySelector('h5 a');
      final href = a?.attributes['href'] ?? '';
      final title = (a?.attributes['title'] ?? a?.text ?? '').trim();
      if (href.isEmpty || title.isEmpty || !seen.add(href)) continue;
      final cover = _bestCoverUrl(row.querySelector('img'));
      // Chapter hint + update stamp straight off the row (nano-manga
      // archive rows, probed 2026-11-01): each tile lists its newest 1-2
      // chapters — `.chapter` link text is the number, `.post-on` carries
      // the age ("1 วัน ago" title attr, or "17/10/2026" text). Without
      // this every nano feed card arrived DATELESS and only got a date
      // after the background detail fetch (user report 2026-11-01: the
      // dateless scroll batch leapt around the feed once stamped).
      final firstChapter = row.querySelector(
        '.list-chapter .chapter-item, .chapter-item',
      );
      final chap =
          (firstChapter?.querySelector('.chapter a') ??
                  row.querySelector('.quick-chapter-link, .latest-chap a'))
              ?.text
              .trim();
      final type = row.querySelector('.manga-title-badges')?.text.trim();
      out.add(
        SourceSeries(
          url: href,
          title: title,
          coverUrl: _absolutize(cover),
          chapterCountHint: parseChapterNumber(chap ?? '')?.toInt(),
          type: _normalizeType(type),
          lastUpdatedMs: _classicRowStamp(firstChapter),
        ),
      );
    }
    return out;
  }

  /// The row's newest-chapter age: `.post-on` title attribute first
  /// (relative, precise), then its text ("17/10/2026").
  int? _classicRowStamp(html_dom.Element? chapterItem) {
    final postOn = chapterItem?.querySelector('.post-on');
    if (postOn == null) return null;
    final title = postOn.querySelector('a')?.attributes['title']?.trim();
    if (title != null && title.isNotEmpty) {
      final stamp = parseRelativeStamp(
        title.replaceFirst(RegExp(r'\s+ago$', caseSensitive: false), ''),
      );
      if (stamp != null) return stamp;
    }
    final text = postOn.text.trim();
    return text.isEmpty ? null : parseSiteDate(text);
  }

  /// CLASSIC Madara detail page (doujin-lc): post-title h1,
  /// .post-content_item label/value rows, li.wp-manga-chapter chapter list.
  @visibleForTesting
  SourceSeriesDetail parseClassicDetail(String body, String sourceUrl) {
    final doc = html_parser.parse(body);
    final title =
        (doc.querySelector('.post-title h1') ?? doc.querySelector('h1'))?.text
            .trim() ??
        '';
    if (title.isEmpty) {
      throw SourceException(
        id,
        SourceErrorKind.parse,
        detail: 'no post-title on $sourceUrl',
      );
    }

    String? status;
    String? type;
    for (final item in doc.querySelectorAll('.post-content_item')) {
      final label = item.querySelector('.summary-heading')?.text.trim() ?? '';
      final value = item.querySelector('.summary-content')?.text.trim() ?? '';
      if (value.isEmpty) continue;
      if (label.startsWith('Status')) status = _normalizeStatus(value);
      if (label.startsWith('Type')) type = _normalizeType(value);
    }

    final tags = <String>{
      for (final a in doc.querySelectorAll('.genres-content a, .mg_genres a'))
        if (a.text.trim().isNotEmpty) a.text.trim(),
    }.toList();

    final description =
        (doc.querySelector('.description-summary .summary__content')?.text ??
                doc.querySelector('.manga-excerpt')?.text ??
                '')
            .trim();
    // nano-manga (Madara 6.8) has no description-summary wrapper — the
    // synopsis is a plain post-content_item whose heading reads
    // "Summary" (probed live 2026-11-01; user report: intros missing).
    var descriptionOut = description;
    if (descriptionOut.isEmpty) {
      for (final item in doc.querySelectorAll('.post-content_item')) {
        final heading =
            item.querySelector('.summary-heading, h5')?.text.trim() ?? '';
        final hl = heading.toLowerCase();
        if (hl.startsWith('summary') ||
            hl.startsWith('synopsis') ||
            heading.contains('เรื่องย่อ')) {
          final h5 = item.querySelector('h5');
          var text = item.text.trim();
          if (h5 != null && h5.text.trim().isNotEmpty) {
            text = text.replaceFirst(h5.text.trim(), '').trim();
          }
          if (text.isNotEmpty) {
            descriptionOut = text;
            break;
          }
        }
      }
    }

    final coverImg =
        doc.querySelector('.summary_image img') ??
        doc.querySelector('img.wp-post-image');
    final cover = _absolutize(_bestCoverUrl(coverImg));

    final chapters = _classicChapters(doc);

    return SourceSeriesDetail(
      title: title,
      altTitles: const [],
      description: descriptionOut.isEmpty ? null : descriptionOut,
      tags: tags,
      type: type,
      status: status,
      coverUrl: cover,
      chapters: chapters,
    );
  }

  /// Shared classic chapter-list extraction (doujin-lc server-rendered
  /// rows AND the nano-manga ajax fragment — same `li.wp-manga-chapter`
  /// markup, probed 2026-11-01).
  List<SourceChapter> _classicChapters(html_dom.Document doc) {
    final baseUri = Uri.parse(baseUrl);
    final chapterRows = doc.querySelectorAll('li.wp-manga-chapter a[href]');
    final chapters = <SourceChapter>[];
    for (var i = 0; i < chapterRows.length; i++) {
      final a = chapterRows[i];
      final Uri url;
      try {
        final resolved = baseUri.resolve(a.attributes['href'] ?? '');
        if (!resolved.isScheme('http') && !resolved.isScheme('https')) {
          continue;
        }
        if (resolved.host != baseUri.host) continue;
        if (resolved.path.isEmpty || resolved.path == '/') continue;
        url = resolved;
      } on FormatException {
        continue;
      }
      // Classic anchors often carry the date span INSIDE them — strip it
      // from the label before number parsing.
      final dateEl = a.querySelector('.chapter-date, .chapter-format');
      var label = a.text.trim();
      if (dateEl != null) {
        label = label.replaceAll(dateEl.text.trim(), '').trim();
      }
      if (label.isEmpty) continue;
      final number =
          parseChapterNumber(label) ?? (chapterRows.length - i).toDouble();
      chapters.add(
        SourceChapter(
          url: url.toString(),
          title: label,
          number: number,
          uploadedAt: _classicChapterDate(a, dateEl),
        ),
      );
    }
    chapters.sort((a, b) => a.number.compareTo(b.number));
    return chapters;
  }

  /// Chapter date, classic family. doujin-lc renders it as text in
  /// `.chapter-date`; nano-manga's ajax rows carry the NEWEST ~two as a
  /// relative label in the sibling `.chapter-release-date` anchor's
  /// title attribute ("9 ชั่วโมง ago") and everything older as plain
  /// text in the span itself ("17/10/2026" — probed 2026-11-01; user
  /// report: only the newest chapter carried a date). Relative labels
  /// anchor at fetch time.
  int? _classicChapterDate(html_dom.Element a, html_dom.Element? dateEl) {
    final text =
        (dateEl ?? a.parent?.querySelector('.chapter-date, .chapter-format'))
            ?.text
            .trim();
    if (text != null && text.isNotEmpty) {
      final parsed = parseSiteDate(text);
      if (parsed != null) return parsed;
    }
    final rel = a.parent?.querySelector('.chapter-release-date');
    if (rel != null) {
      final title = rel.querySelector('a')?.attributes['title']?.trim();
      if (title != null && title.isNotEmpty) {
        final stamp = parseRelativeStamp(
          title.replaceFirst(RegExp(r'\s+ago$', caseSensitive: false), ''),
        );
        if (stamp != null) return stamp;
      }
      final spanText = rel.text.trim();
      if (spanText.isNotEmpty) {
        final parsed = parseSiteDate(spanText);
        if (parsed != null) return parsed;
      }
    }
    return null;
  }

  /// Parses an `ajax/chapters/` fragment (nano-manga shape).
  @visibleForTesting
  List<SourceChapter> parseClassicChapters(String fragmentBody) =>
      _classicChapters(html_parser.parse(fragmentBody));

  @override
  Future<SourceSeriesDetail> detail(String sourceUrl) async {
    final body = await _fetch(Uri.parse(sourceUrl));
    final doc = html_parser.parse(body);
    if (_looksLikeCloudflare(body)) throw SourceException.cloudflare(id);
    if (config.classicLayout) {
      final detail = parseClassicDetail(body, sourceUrl);
      if (detail.chapters.isEmpty && body.contains('manga-chapters-holder')) {
        // nano-manga shape (Madara 6.8, user report 2026-11-01: detail
        // always showed 0 chapters): the page ships an EMPTY
        // #manga-chapters-holder and the theme JS POSTs
        // {seriesUrl}ajax/chapters/ for the list. doujin-lc rows are
        // server-rendered, so this fallback only fires for the ajax
        // shape.
        final chapters = await _ajaxChapters(sourceUrl);
        if (chapters.isNotEmpty) {
          return SourceSeriesDetail(
            title: detail.title,
            altTitles: detail.altTitles,
            description: detail.description,
            tags: detail.tags,
            type: detail.type,
            status: detail.status,
            coverUrl: detail.coverUrl,
            chapters: chapters,
          );
        }
      }
      return detail;
    }

    final title = doc.querySelector('h1.entry-title')?.text.trim() ?? '';
    if (title.isEmpty) {
      throw SourceException(
        id,
        SourceErrorKind.parse,
        detail: 'no h1.entry-title on $sourceUrl',
      );
    }

    // Status/Type rows: `<div class="imptdt">Status <i>Ongoing</i></div>`
    // — the newer ts forks (madoo-manga, 1668manga, probed 2026-11-03)
    // localize the labels: "สถานะ Ongoing" / "ประเภท Manhwa".
    String? status;
    String? type;
    for (final row in doc.querySelectorAll('.tsinfo .imptdt')) {
      final text = row.text.trim();
      final value =
          row.querySelector('i, a')?.text.trim() ?? text.split(' ').last;
      if (text.startsWith('Status') || text.startsWith('สถานะ')) {
        status = _normalizeStatus(value);
      }
      if (text.startsWith('Type') || text.startsWith('ประเภท')) {
        type = _normalizeType(value);
      }
    }

    final genres = doc
        .querySelectorAll('.mgen a')
        .map((a) => a.text.trim())
        .where((t) => t.isNotEmpty)
        .toList();

    final description = doc.querySelector('.entry-content-single')?.text.trim();
    final coverImg =
        doc.querySelector('.thumb img') ??
        doc.querySelector('.summary_image img') ??
        doc.querySelector('img.wp-post-image');
    final cover = _absolutize(_bestCoverUrl(coverImg));

    // Chapters: `.eph-num > a` (div or li wrapper depending on site) —
    // site order is newest-first → reversed below.
    final baseUri = Uri.parse(baseUrl);
    final chapterRows = doc.querySelectorAll('.eph-num a[href]');
    final chapters = <SourceChapter>[];
    for (var i = 0; i < chapterRows.length; i++) {
      final a = chapterRows[i];
      // Only real same-host chapter links — skip JS template placeholders
      // like `#/chapter-{{number}}` and cross-origin noise.
      final rawHref = a.attributes['href'] ?? '';
      final Uri url;
      try {
        final resolved = baseUri.resolve(rawHref);
        if (!resolved.isScheme('http') && !resolved.isScheme('https')) {
          continue;
        }
        if (resolved.host != baseUri.host) continue;
        // Fragment-only links (`#/chapter-{{number}}` JS templates) have
        // empty/root paths — real chapter pages do not.
        if (resolved.path.isEmpty || resolved.path == '/') continue;
        url = resolved;
      } on FormatException {
        continue;
      }
      final label =
          a.querySelector('.chapternum')?.text.trim() ?? a.text.trim();
      if (label.isEmpty) continue;
      final number =
          parseChapterNumber(label) ??
          (chapterRows.length - i).toDouble(); // fallback: list index
      final dateText = a.querySelector('.chapterdate')?.text.trim();
      chapters.add(
        SourceChapter(
          url: url.toString(),
          title: label,
          number: number,
          uploadedAt: dateText != null ? parseSiteDate(dateText) : null,
        ),
      );
    }
    chapters.sort((a, b) => a.number.compareTo(b.number));

    return SourceSeriesDetail(
      title: title,
      altTitles: const [], // not present on ts detail pages (05 drift)
      description: (description == null || description.isEmpty)
          ? null
          : description,
      tags: genres,
      type: type,
      status: status,
      coverUrl: cover,
      chapters: chapters,
    );
  }

  @override
  Future<ChapterPages> pages(String chapterUrl) async {
    final body = await _fetch(Uri.parse(chapterUrl));
    // ts_reader.run({... "images":["...","..."] ...}) — keep given order.
    // Some ts forks (1668manga, probed 2026-11-03) ship that script inside
    // Cloudflare's data-URI tags (`src="data:text/javascript;base64,…"`),
    // so decode every base64 payload on the page and scan those too.
    final scanBody = _withDecodedDataScripts(body);
    final m = RegExp(r'"images"\s*:\s*\[([^\]]*)\]').firstMatch(scanBody);
    if (m != null) {
      final urls = m
          .group(1)!
          .split(',')
          .map((s) => s.trim().replaceAll('"', '').replaceAll('\\', ''))
          .where((s) => s.isNotEmpty)
          .toList();
      if (urls.isNotEmpty) return ChapterPages(imageUrls: urls);
    }
    // Fallback: content <img> tags (05 §5). Classic Madara lazy-loads with
    // a base64 svg placeholder in `src` — prefer the lazy attributes and
    // drop data: URIs either way. Two containers, in order:
    //   1. `.reading-content` — classic Madara chapters.
    //   2. `#readerarea` — the ts theme's ORIGINAL reader container.
    //      inu-manga's pre-migration uploads (probed 2026-11-05: "Aru Hi,
    //      Damin…" ch9, May-2025 upload) ship NO ts_reader payload at all,
    //      just plain <img src> tags there — the reader silently fell back
    //      to a sibling source's copy for those chapters (user report:
    //      "already changed the site selection… still loads from
    //      niceoppai").
    final doc = html_parser.parse(body);
    List<String> imgUrlsOf(String selector) => doc
        .querySelectorAll(selector)
        .map((img) {
          final raw =
              img.attributes['data-src'] ??
              img.attributes['data-wpfc-original-src'] ??
              img.attributes['src'];
          return _absolutize(raw);
        })
        .where((u) => u != null && u.isNotEmpty && !u.startsWith('data:'))
        .cast<String>()
        .toList();
    var imgs = imgUrlsOf('.reading-content img');
    if (imgs.isEmpty) imgs = imgUrlsOf('#readerarea img');
    if (imgs.isEmpty) {
      throw SourceException(
        id,
        SourceErrorKind.parse,
        detail:
            'no ts_reader images, no .reading-content img and no '
            '#readerarea img on $chapterUrl',
      );
    }
    return ChapterPages(imageUrls: imgs);
  }

  @override
  Future<String?> novelText(String chapterUrl) async => null;

  /// Appends every base64 data-URI **script** payload on the page
  /// (decoded) to the body, so regex scanners see CF-rocket-wrapped JS
  /// (`src="data:text/javascript;base64,…"`). Non-script data URIs
  /// (inline images) are ignored; payloads that fail to decode are
  /// skipped — they were never scripts.
  String _withDecodedDataScripts(String body) {
    final decoded = StringBuffer();
    for (final m in RegExp(
      r'data:text/javascript;base64,([A-Za-z0-9+/=]{80,})',
    ).allMatches(body)) {
      try {
        decoded.write(
            utf8.decode(base64.decode(m.group(1)!), allowMalformed: true));
        decoded.write('\n');
      } on FormatException {
        // not a script payload — ignore
      }
    }
    if (decoded.isEmpty) return body;
    return '$body\n$decoded';
  }

  /// Genre cloud scraped from the homepage (drift 2026-10-17: the theme
  /// renders `a[href*="/genres/"]` links — both English slugs and Thai-named
  /// genres). The genre ARCHIVE pages themselves are empty JS shells; the
  /// working server-side filter is `/manga/?genres={term}` (see [browseGenre]).
  @override
  Future<List<SourceGenre>> genres() async {
    final body = await _fetch(Uri.parse('$baseUrl/'));
    final doc = html_parser.parse(body);
    final seen = <String>{};
    final genres = <SourceGenre>[];
    for (final a in doc.querySelectorAll('a[href*="/genres/"]')) {
      final href = a.attributes['href'] ?? '';
      final name = a.text.trim();
      if (href.isEmpty || name.isEmpty) continue;
      final term = _genreTermFrom(href);
      if (term == null || !seen.add(term)) continue;
      genres.add(SourceGenre(name: name, term: term));
    }
    return genres;
  }

  /// Server-side genre filter on the listing page — the ONLY working genre
  /// browse on ts themes (Plan/05 drift record). Same `.bsx` tiles as
  /// [latest], so pagination uses the same `page` query parameter.
  @override
  Future<List<SourceSeries>> browseGenre(String term, {int page = 1}) =>
      _parseTiles(
        Uri.parse('$baseUrl/${config.archivePath}/').replace(
          queryParameters: {'genres': term, if (page > 1) 'page': '$page'},
        ),
      );

  /// `/genres/{term}/` → percent-decoded term. Sites emit occasional
  /// malformed hrefs (raw Thai, broken `%` sequences) — skip them; Uri
  /// errors here are ArgumentError/FormatException (both Exception), not
  /// parseable data loss (probed live on slow-manga, Phase 5).
  String? _genreTermFrom(String href) {
    try {
      final path = Uri.parse(baseUrl).resolve(href).pathSegments;
      if (path.length < 2 || path[0] != 'genres') return null;
      return Uri.decodeComponent(path[1]);
    } on Exception {
      return null;
    }
  }

  /// Homepage recent-updates grid stamps — the only PRECISE age signal in
  /// the ts family (probed 2026-10-22: chapterdate rows are date-only and
  /// render in a lagging site timezone, while these grids carry live
  /// relative labels). Two tile shapes share `.listupd .bsx`:
  ///  - go/dark/fin: `.tt a[title]` series link + `.chfiv` pills whose
  ///    `.fivtime` holds the bare label ("6 ชั่วโมง", "2 นาที").
  ///  - slow-manga: a chapter link whose title suffixes the chapter +
  ///    `.epxdate` ("38 วินาที ที่แล้ว"); the clean series title sits in
  ///    `.bigor .tt` text.
  /// Popularity sliders share `.listupd .bsx` but carry no time label, so
  /// the stamp-null check skips them naturally.
  @override
  Future<List<SourceRecentStamp>> recentStamps() async {
    final page = await _fetchPage(Uri.parse('$baseUrl/'));
    if (_looksLikeCloudflare(page.body)) throw SourceException.cloudflare(id);
    final doc = html_parser.parse(page.body);
    // Anchor the labels at the page's GENERATION time, not fetch time:
    // the homepage rides WP Fastest Cache behind the Cloudflare edge and
    // the served copy can be ~a day old, freezing every label inside it
    // (fin/up stuck-"24 วินาที" report 2026-10-23). No header anchor →
    // fetch-now, the pre-fix behavior.
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    final anchorMs = pageGenerationMs(page.headers, nowMs: nowMs) ?? nowMs;
    final out = <SourceRecentStamp>[];
    for (final tile in doc.querySelectorAll('.listupd .bsx')) {
      final fiv = tile.querySelector('.fivtime')?.text.trim();
      final seriesA = tile.querySelector('.tt a');
      if (seriesA != null && fiv != null && fiv.isNotEmpty) {
        final stamp = parseRelativeStamp(fiv, nowMs: anchorMs);
        if (stamp != null) {
          final img = tile.querySelector('img');
          out.add(
            SourceRecentStamp(
              seriesA.attributes['title']?.trim() ?? seriesA.text.trim(),
              _absolutize(seriesA.attributes['href'] ?? '') ?? '',
              stamp,
              coverUrl: _absolutize(_bestCoverUrl(img)),
              chapterCountHint: parseChapterNumber(
                tile.querySelector('.fivchap')?.text.trim() ?? '',
              )?.toInt(),
            ),
          );
          continue;
        }
      }
      final epx = tile.querySelector('.epxdate')?.text.trim();
      if (epx == null || epx.isEmpty) continue;
      final stamp = parseRelativeStamp(epx, nowMs: anchorMs);
      if (stamp == null) continue;
      // Chapter-titled link: prefer the clean series title from `.tt`.
      final a = tile.querySelector('a[title]');
      if (a == null) continue;
      final tt = tile.querySelector('.tt')?.text.trim();
      var title = (tt != null && tt.isNotEmpty)
          ? tt
          : (a.attributes['title']?.trim() ?? '')
                .replaceFirst(RegExp(r'\s+\S+$'), '')
                .trim();
      if (title.isEmpty) continue;
      final img = tile.querySelector('img');
      out.add(
        SourceRecentStamp(
          title,
          '',
          stamp,
          coverUrl: _absolutize(_bestCoverUrl(img)),
          chapterCountHint: parseChapterNumber(
            tile.querySelector('.epxs')?.text.trim() ?? '',
          )?.toInt(),
        ),
      );
    }
    return out;
  }

  /// `{seriesUrl}ajax/chapters/` fragment fetch (nano-manga). Failures
  /// return an empty list — the server-rendered page stays the answer.
  Future<List<SourceChapter>> _ajaxChapters(String sourceUrl) async {
    final base = sourceUrl.endsWith('/') ? sourceUrl : '$sourceUrl/';
    final uri = Uri.parse('${base}ajax/chapters/');
    try {
      final bytes = await _safe(() => http.postJson(uri, const {}), uri);
      return parseClassicChapters(utf8.decode(bytes, allowMalformed: true));
    } on Exception {
      return const [];
    }
  }

  Future<String> _fetch(Uri uri) =>
      _safe(() => http.getHtml(uri, referer: referer), uri);

  /// Page + headers — the homepage grid needs them to anchor its
  /// relative labels at the cache-generation time (page_time.dart).
  Future<SafeHtmlPage> _fetchPage(Uri uri) =>
      _safe(() => http.getHtmlPage(uri, referer: referer), uri);

  Future<T> _safe<T>(Future<T> Function() run, Uri uri) async {
    try {
      return await run();
    } on NetException catch (e) {
      if (e.statusCode == 403) {
        // Distinguish Cloudflare later via body sniff in callers; the 403
        // itself may already be a challenge page (up/dark-manga search).
        throw SourceException(
          id,
          SourceErrorKind.cloudflare,
          detail: 'HTTP 403 at $uri',
        );
      }
      if (e.statusCode == 404) {
        throw SourceException(
          id,
          SourceErrorKind.notFound,
          detail: 'HTTP 404 at $uri',
        );
      }
      throw SourceException(id, SourceErrorKind.network, detail: e.toString());
    }
  }

  bool _looksLikeCloudflare(String body) => looksLikeCloudflarePage(body);

  String? _absolutize(String? url) {
    if (url == null || url.isEmpty) return null;
    return Uri.parse(baseUrl).resolve(url).toString();
  }

  /// Best cover URL from a listing/detail <img>: lazy-loaded tiles carry a
  /// placeholder (base64 / grey gif / site logo) in `src` and the real
  /// image in a data attribute. Prefer the lazy attributes, then src,
  /// skipping data: URIs, svg placeholders and AVIF uploads — Flutter's
  /// engine can't decode AVIF so such covers can never render (slow-manga
  /// uploads, on-device QA 2026-10-18; the card/hero layer falls back to
  /// sibling sites). `data-wpfc-original-src` is WP Fastest Cache's
  /// lazy-load attribute — fin-manga turned it on 2026-10-23 and every
  /// Fin cover in the feed went placeholder until this was added.
  String? _bestCoverUrl(html_dom.Element? img) {
    if (img == null) return null;
    for (final raw in [
      img.attributes['data-src'],
      img.attributes['data-wpfc-original-src'],
      img.attributes['data-lazy-src'],
      img.attributes['src'],
    ]) {
      final v = raw?.trim();
      if (v == null || v.isEmpty || v.startsWith('data:')) continue;
      final lower = v.toLowerCase();
      if (lower.endsWith('.svg') || lower.endsWith('.avif')) continue;
      return v;
    }
    return null;
  }

  String? _normalizeType(String? raw) {
    switch (raw?.trim().toLowerCase()) {
      case 'manga':
        return 'manga';
      case 'manhwa':
        return 'manhwa';
      case 'manhua':
        return 'manhua';
      case 'novel':
        return 'novel';
      default:
        return null;
    }
  }

  String? _normalizeStatus(String? raw) {
    switch (raw?.trim().toLowerCase()) {
      case 'ongoing':
      case 'publishing':
      case 'on going':
        return 'ongoing';
      case 'completed':
      case 'complete':
      case 'end':
        return 'completed';
      default:
        return null;
    }
  }
}
