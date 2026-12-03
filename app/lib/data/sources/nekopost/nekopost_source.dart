import 'dart:convert';

import 'package:flutter/foundation.dart' show debugPrint, kDebugMode;
import 'package:html/parser.dart' as html_parser;

import '../../../core/net/safe_http.dart';
import '../../../core/utils/thai.dart';
import '../source_api.dart';
import 'nekopost_crypto.dart';

/// Logic ported from keiyoushi/extensions th.nekopost (Apache-2.0) and
/// live-verified against www.nekopost.net on 2026-10-17 (Plan/06 §4).
/// All endpoints are JSON POSTs; chapter payloads arrive AES-encrypted.
class NekopostSource implements Source {
  NekopostSource(this.http);

  final SafeHttp http;

  static const _base = 'https://www.nekopost.net';
  static const _api = '$_base/api/';

  /// Project ids above this are served from the fs host (site split — the
  /// wrong host answers 200 with a placeholder, Plan/06 §4).
  static const _fileHostThreshold = 17500;
  static const _wwwFiles = 'https://www.osemocphoto.com/collectManga/';
  static const _fsFiles = 'https://fs.osemocphoto.com/collectManga/';

  @override
  String get id => 'nekopost';
  @override
  String get name => 'Nekopost';
  @override
  String get baseUrl => _base;

  /// Image hosts require the site as Referer (Plan/06 §3).
  @override
  String get referer => '$_base/';
  @override
  String? get imageReferer => referer;

  @override
  bool get supportsNovels => true;

  /// cinfo's pageName URLs carry a short-lived `?verify=` signature
  /// (CDN change 2026-11-01) — cached page lists go dead fast.
  @override
  bool get pageUrlsExpire => true;

  String _fileHost(int pid) => pid > _fileHostThreshold ? _fsFiles : _wwwFiles;

  String? _coverUrl(int pid, Object? coverVersion) {
    final v = (coverVersion as num?)?.toInt() ?? 0;
    final base = '${_fileHost(pid)}$pid/${pid}_cover.jpg';
    return v > 0 ? '$base?ver=$v' : base;
  }

  /// Nekopost "manga" (m), "comic" (c), "doujin" (d) are paged comics →
  /// type 'manga' (Plan/06 §3); translated (f) + original (n) novels →
  /// 'novel'.
  static String? _typeFor(Object? projectType) => switch (projectType) {
    'm' || 'c' || 'd' => 'manga',
    'f' || 'n' => 'novel',
    _ => null,
  };

  /// Status ints: 1 ongoing, 2 completed, 3 licensed (skipped in detail).
  static String? _statusFor(Object? raw) => switch ((raw as num?)?.toInt()) {
    1 => 'ongoing',
    2 => 'completed',
    _ => null,
  };

  Future<Object?> _post(String path, Map<String, Object?> body) async {
    final bytes = await http.postJson(Uri.parse('$_api$path'), body);
    return jsonDecode(utf8.decode(bytes, allowMalformed: true));
  }

  /// cinfo moved UNDER /api (site rebuild — SvelteKit frontend calls
  /// `$api/handler/cinfo`, probed live 2026-10-28; the old
  /// `/handler/cinfo` answers 404) and still answers with an OpenSSL
  /// "Salted__" AES payload, not JSON.
  Future<Map<String, Object?>> _cinfo(int pid, int chapterId) async {
    if (kDebugMode) debugPrint('NEKO cinfo START p=$pid c=$chapterId');
    final bytes = await http.postJson(Uri.parse('$_base/api/handler/cinfo'), {
      'p': pid,
      'c': chapterId,
    });
    if (kDebugMode) debugPrint('NEKO cinfo BYTES ${bytes.length}');
    final decrypted = decryptCryptoJs(utf8.decode(bytes, allowMalformed: true));
    final decoded = jsonDecode(decrypted);
    if (kDebugMode) debugPrint('NEKO cinfo DECODED ok');

    if (decoded is! Map<String, Object?>) {
      throw SourceException(
        id,
        SourceErrorKind.parse,
        detail: 'cinfo payload is not a map',
      );
    }
    return decoded;
  }

  static Never _notMap(Object? response) {
    final text = response.toString();
    throw SourceException(
      'nekopost',
      SourceErrorKind.parse,
      detail:
          'API error body: '
          '${text.substring(0, text.length > 80 ? 80 : text.length)}',
    );
  }

  @override
  Future<List<SourceSeries>> search(String query, {int page = 1}) async {
    final response = await _post('project/search', {
      'keyword': query.trim(),
      'status': 0,
      'paging': {'pageNo': page, 'pageSize': 100},
    });
    if (response is! Map<String, Object?>) _notMap(response);
    final list = response['listProject'] as List<Object?>? ?? const [];
    return [
      for (final raw in list)
        if (raw is Map<String, Object?>) _seriesFromSummary(raw),
    ];
  }

  /// Latest feed = the site's /manga (m) + /original_novel (f) + /novel
  /// (n) listings (each already newest-first; novels must not vanish from
  /// Browse — decision D3) PLUS the /ai_project lists (user request
  /// 2026-12-03): `project/latest` EXCLUDES AI projects entirely — probed
  /// 2026-12-03, 0 of 50 AI novels and 0 of 8 AI comics appear in the
  /// regular feeds — so they come from `project/list/ai`: comics `cm` +
  /// novels `fn`, `MAJOR_AI` (the site page's own default), newest first.
  /// `/comic` (c) stays out on purpose (user: newbie artists, not of
  /// interest). Deduped by pid.
  @override
  Future<List<SourceSeries>> latest({
    int page = 1,
    bool popular = false,
  }) async {
    final results = await Future.wait([
      _latestType('m', page),
      _latestType('f', page),
      _latestType('n', page),
      _aiLatest('cm', page),
      _aiLatest('fn', page),
    ]);
    final seen = <String>{};
    return [
      for (final list in results)
        for (final s in list)
          if (seen.add(s.url)) s,
    ];
  }

  /// `project/list/ai` rows are PROJECT summaries (`listProject`), not
  /// newest-chapter records: the update stamp is `latestRelease` and the
  /// chapter hint `latestChapterNo` — both Laravel sql-null structs.
  Future<List<SourceSeries>> _aiLatest(String type, int page) async {
    final response = await _post('project/list/ai', {
      'type': type,
      'aiLevel': 'MAJOR_AI',
      'sort': 'latest',
      'paging': {'pageNo': page, 'pageSize': 15},
    });
    if (response is! Map<String, Object?>) _notMap(response);
    final list = response['listProject'] as List<Object?>? ?? const [];
    return [
      for (final raw in list)
        if (raw is Map<String, Object?>)
          SourceSeries(
            url: _projectUrl((raw['pid'] as num).toInt()),
            title: raw['projectName'] as String? ?? '',
            coverUrl: _coverUrl(
              (raw['pid'] as num).toInt(),
              raw['coverVersion'],
            ),
            chapterCountHint:
                parseChapterNumber(_sqlNull(raw['latestChapterNo']) ?? '')
                    ?.toInt() ??
                (raw['noChapter'] as num?)?.toInt(),
            lastUpdatedMs: _isoToMs(
              _sqlNull(raw['latestRelease']) ?? _sqlNull(raw['updateDate']),
            ),
            type: _typeFor(raw['projectType']),
            isAi: true,
          ),
    ];
  }

  /// Laravel sql-null struct `{"String": "…", "Valid": true}` → the string
  /// when valid, else null. A plain string passes through.
  static String? _sqlNull(Object? v) {
    if (v is String) return v;
    if (v is! Map<String, Object?>) return null;
    final valid = v['Valid'];
    if (valid != true && valid != 1) return null;
    return v['String'] as String?;
  }

  Future<List<SourceSeries>> _latestType(String type, int page) async {
    final response = await _post('project/latest', {
      'type': type,
      'paging': {'pageNo': page, 'pageSize': 15},
    });
    if (response is! Map<String, Object?>) _notMap(response);
    final list = response['listChapter'] as List<Object?>? ?? const [];
    return [
      for (final raw in list)
        if (raw is Map<String, Object?>)
          SourceSeries(
            url: _projectUrl((raw['pid'] as num).toInt()),
            title: raw['projectName'] as String? ?? '',
            coverUrl: _coverUrl(
              (raw['pid'] as num).toInt(),
              raw['coverVersion'],
            ),
            // listChapter rows are newest-chapter records: chapterNo is a
            // STRING ("37") and releaseDate the chapter's ISO stamp —
            // without these the latest feed showed neither count nor
            // update time (user QA 2026-10-18).
            chapterCountHint: parseChapterNumber(
              raw['chapterNo'] as String? ?? '',
            )?.toInt(),
            lastUpdatedMs: _isoToMs(raw['releaseDate'] as String?),
            type: _typeFor(raw['projectType']),
          ),
    ];
  }

  /// ISO stamps arrive as "2026-10-18T14:10:40Z" or "…+07:00" — both
  /// parse with DateTime.parse. Null for absent/invalid values.
  static int? _isoToMs(String? iso) {
    if (iso == null || iso.isEmpty) return null;
    return DateTime.tryParse(iso)?.millisecondsSinceEpoch;
  }

  String _projectUrl(int pid) => 'nekopost:project:$pid';

  SourceSeries _seriesFromSummary(Map<String, Object?> raw) {
    final pid = (raw['pid'] as num).toInt();
    // updateDate is a sql-null struct: {"String": "...", "Valid": true}.
    final updMs = _isoToMs(_sqlNull(raw['updateDate']));
    return SourceSeries(
      url: _projectUrl(pid),
      title: raw['projectName'] as String? ?? '',
      coverUrl: _coverUrl(pid, raw['coverVersion']),
      chapterCountHint: (raw['noChapter'] as num?)?.toInt(),
      lastUpdatedMs: updMs,
      type: _typeFor(raw['projectType']),
    );
  }

  @override
  Future<SourceSeriesDetail> detail(String sourceUrl) async {
    final pid = _pidFrom(sourceUrl);
    final response = await _post('project/detail2', {'pid': pid});
    if (response is! Map<String, Object?>) {
      // Dead/deleted ids answer 200 with `"sql: no rows in result set"`.
      throw SourceException(
        id,
        SourceErrorKind.notFound,
        detail: response.toString(),
      );
    }
    final info = response['projectInfo'];
    if (info is! Map<String, Object?>) {
      throw SourceException(id, SourceErrorKind.notFound, detail: 'no info');
    }
    final project = info['Project'] as Map<String, Object?>? ?? const {};
    final statusInt = (project['status'] as num?)?.toInt();
    if (statusInt == 3) {
      throw SourceException(
        id,
        SourceErrorKind.notFound,
        detail: 'licensed — not readable (decision D5: public only)',
      );
    }
    final title = project['projectName'] as String? ?? '';
    final alias = (project['aliasName'] as String?)?.trim() ?? '';
    final categories = info['ListCate'] as List<Object?>? ?? const <Object?>[];
    // Content flags ride the detail payload as 'Y'/'N' strings: a mature
    // title gets a stored "18+" tag (the Browse "hide 18+" filter and the
    // "… 18+" type chip read stored tags — 2026-12-03) and an AI project
    // (the /ai_project page's `MAJOR_AI` level) a stored "AI" tag.
    final mature = project['flgMature'] == 'Y';
    final ai = project['aiLevel'] == 'MAJOR_AI';

    final chapters = [
      for (final raw in info['ListChapter'] as List<Object?>? ?? const [])
        if (raw is Map<String, Object?>) _chapterFrom(pid, raw),
    ]..sort((a, b) => a.number.compareTo(b.number));

    return SourceSeriesDetail(
      title: title,
      altTitles: [if (alias.isNotEmpty && alias != title) alias],
      description: (project['info'] as String?)?.trim(),
      tags: [
        for (final c in categories)
          if (c is Map)
            if (c['CateName'] is String &&
                (c['CateName'] as String).trim().isNotEmpty)
              (c['CateName'] as String).trim(),
        if (mature) '18+',
        if (ai) 'AI',
      ],
      type: _typeFor(project['projectType']),
      status: _statusFor(statusInt),
      coverUrl: _coverUrl(pid, project['coverVersion']),
      chapters: chapters,
    );
  }

  SourceChapter _chapterFrom(int pid, Map<String, Object?> raw) {
    final chapterId = (raw['ChapterID'] as num).toInt();
    final no = raw['ChapterNo'] as String? ?? '';
    final name = raw['ChapterName'] as String? ?? no;
    final number = double.tryParse(no) ?? parseChapterNumber(name) ?? 0.0;
    final published =
        ((raw['PublishDate'] as Map<String, Object?>?)?['String'] as String?);
    return SourceChapter(
      url: 'nekopost:chapter:$pid:$chapterId',
      title: name,
      number: number,
      uploadedAt: published == null ? null : _isoToMs(published),
    );
  }

  (int, int) _chapterIds(String chapterUrl) {
    final parts = chapterUrl.split(':');
    if (parts.length != 4 || parts[0] != 'nekopost' || parts[1] != 'chapter') {
      throw SourceException(
        id,
        SourceErrorKind.parse,
        detail: 'bad chapter url: $chapterUrl',
      );
    }
    final pid = int.tryParse(parts[2]);
    final cid = int.tryParse(parts[3]);
    if (pid == null || cid == null) {
      throw SourceException(
        id,
        SourceErrorKind.parse,
        detail: 'bad chapter ids: $chapterUrl',
      );
    }
    return (pid, cid);
  }

  int _pidFrom(String sourceUrl) {
    final parts = sourceUrl.split(':');
    final pid = parts.length == 3 && parts[1] == 'project'
        ? int.tryParse(parts[2])
        : null;
    if (pid == null) {
      throw SourceException(
        id,
        SourceErrorKind.parse,
        detail: 'bad project url: $sourceUrl',
      );
    }
    return pid;
  }

  @override
  Future<ChapterPages> pages(String chapterUrl) async {
    if (kDebugMode) debugPrint('NEKO pages ENTER $chapterUrl');
    final (pid, cid) = _chapterIds(chapterUrl);
    final info = await _cinfo(pid, cid);
    final items = info['pageItem'] as List<Object?>? ?? const [];
    final sorted = [
      for (final raw in items)
        if (raw is Map<String, Object?>) raw,
    ]..sort((a, b) => _pageNo(a).compareTo(_pageNo(b)));
    final base = '${_fileHost(pid)}$pid/$cid/';
    // pageItem rows now carry pageName as a FULL url (site rebuild
    // 2026-10-28) with fileName the bare name — use a full url as-is and
    // only prepend the collectManga base for bare names.
    String pageUrl(Map<String, Object?> page) {
      final name = _fileName(page);
      return name.startsWith('http') ? name : '$base$name';
    }

    final urls = <String>[for (final page in sorted) pageUrl(page)];
    if (kDebugMode) debugPrint('NEKO pages mapped n=${urls.length}');
    if (urls.isEmpty || urls.any((u) => u.endsWith('/'))) {
      if (kDebugMode) debugPrint('NEKO pages THROW bad names');
      throw SourceException(
        id,
        SourceErrorKind.parse,
        detail: 'pageItem missing file names',
      );
    }
    return ChapterPages(imageUrls: urls);
  }

  /// QA on-device 2026-10-18: live payloads use INT `pageNo`
  /// ({pageNo: 1, fileName: "…_1.jpg", width, height}) — the previous
  /// `as String?` casts blew up with a TypeError, which made every
  /// image-chapter open on the nekopost source fail its candidate.
  /// 2026-10-28: `pageName` may be a full url — the site's own reader
  /// resolves `pageName ?: fileName`, so a non-empty pageName wins.
  static String _fileName(Map<String, Object?> page) {
    final pn = page['pageName'];
    if (pn is String && pn.isNotEmpty) return pn;
    final fn = page['fileName'];
    if (fn is String && fn.isNotEmpty) return fn;
    return '';
  }

  static double _pageNo(Map<String, Object?> page) =>
      double.tryParse('${page['pageNo']}') ?? 0;

  @override
  Future<String?> novelText(String chapterUrl) async {
    final (pid, cid) = _chapterIds(chapterUrl);
    final info = await _cinfo(pid, cid);
    if (kDebugMode) {
      debugPrint(
        'NEKO novelText keys=${info.keys.toList()} '
        'pageTextLen=${(info['pageText'] as String?)?.length} '
        'novelLen=${(info['novelContent'] as String?)?.length}',
      );
    }
    var html =
        (info['pageText'] as String?) ??
        (info['novelContent'] as String?) ??
        '';
    if (html.isEmpty) return null;

    // Inline-media placeholders resolve to the chapter's file directory.
    final fileBase = '${_fileHost(pid)}$pid/$cid/';
    html = html
        .replaceAll('{file_fs}', fileBase)
        .replaceAll('{file_img}', fileBase)
        .replaceAll('{file_audio}', fileBase);

    return _htmlToParagraphs(html);
  }

  /// Stamps already ride the listings/API — no homepage grid needed.
  @override
  Future<List<SourceRecentStamp>> recentStamps() async => const [];

  /// Plan/06 §3: plain-text paragraphs separated by `\n\n`; Thai kept
  /// as-is, inline images dropped (text reader renders text only).
  static String _htmlToParagraphs(String html) {
    final fragment = html_parser.parseFragment(html);
    final paragraphs = <String>[];
    for (final node in fragment.nodes) {
      final text = (node.text ?? '')
          .replaceAll('\u00A0', ' ')
          .replaceAll(RegExp(r'[ \t]+'), ' ')
          .trim();
      if (text.isNotEmpty) paragraphs.add(text);
    }
    return paragraphs.join('\n\n');
  }

  /// Nekopost has category metadata but no server-side genre filter that
  /// behaves like the ts-theme's /?genres= — browse-by-genre stays
  /// unsupported for this source (Plan/08 genre picker shows nothing).
  @override
  Future<List<SourceGenre>> genres() async => const [];

  @override
  Future<List<SourceSeries>> browseGenre(String term, {int page = 1}) async =>
      const [];
}
