import 'dart:convert';

import '../../../core/net/net_exception.dart';
import '../../../core/net/safe_http.dart';
import '../source_api.dart';
import 'readtoon_crypto.dart';
import 'readtoon_flight.dart';

/// The ReadToon comic reader exchange (probed 2026-12-03, spec §8):
///
/// 1. `GET /api/trpc/chapter.getEncryptKey?input={json:{contentSlug,
///    chapterNo, timestamp}}` → `result.data.json` = `[uuid]` + a
///    CryptoJS payload encrypted with the passphrase `"<timestamp>0"`.
/// 2. Decrypt it → `{bot, html, body}` (`bot:true` needs a logged-in
///    token; guests get `false` for free chapters).
/// 3. `html` decrypts with the bundle's fixed SVG literal → the
///    per-chapter key; `body` decrypts with that key → the opaque string
///    `s`; `air = AES.encrypt(chapterKey, "0")`.
/// 4. `POST /api/trpc/chapter.decryptChapter` `{json:{contentSlug,
///    chapterNo, air, token:null}, meta:{values:{token:["undefined"]},
///    v:1}}` → `result.data.json.data` = `[uuid]` + a payload encrypted
///    with `s`.
/// 5. Decrypt → `{type, base, result:[relative paths]}`; URLs are
///    `base + '/' + path` on `https://wd.nobuild.pro`.
///
/// Novel chapters run the SAME exchange; their payload carries
/// `result.text` (sanitized HTML with one `<p>` per paragraph) instead of
/// an image list — the site's novel reader injects it into a client-built
/// `div.prose` (live-probed 2026-12-03: the raw chapter page contains no
/// prose block).
///
/// Every response is checked for a Cloudflare challenge body first.

const _base = 'https://readtoon.com';

/// `result.data.json` of a tRPC response (shape-checked). tRPC reports its
/// own errors inside a 200 body, so the payload is validated here.
Object? readtoonTrpcJson(String body) {
  Object? decoded;
  try {
    decoded = jsonDecode(body);
  } on FormatException {
    final text = body.length > 180 ? body.substring(0, 180) : body;
    throw SourceException('readtoon', SourceErrorKind.parse,
        detail: 'tRPC response is not JSON: $text');
  }
  if (decoded is! Map<String, Object?>) {
    throw const SourceException('readtoon', SourceErrorKind.parse,
        detail: 'tRPC response is not a JSON object');
  }
  final result = decoded['result'];
  if (result is! Map<String, Object?>) {
    final text = body.length > 180 ? body.substring(0, 180) : body;
    throw SourceException('readtoon', SourceErrorKind.parse,
        detail: 'tRPC error body: $text');
  }
  final data = result['data'];
  if (data is! Map<String, Object?>) {
    throw const SourceException('readtoon', SourceErrorKind.parse,
        detail: 'tRPC result without data');
  }
  return data['json'];
}

/// Maps a transport failure the way every ReadToon request does: a 403 is
/// the expected Cloudflare challenge shape for a non-browser client.
SourceException readtoonHttpError(NetException e, Uri uri) {
  if (e.statusCode == 403) {
    return SourceException('readtoon', SourceErrorKind.cloudflare,
        detail: 'HTTP 403 at $uri');
  }
  if (e.statusCode == 404) {
    return SourceException('readtoon', SourceErrorKind.notFound,
        detail: 'HTTP 404 at $uri');
  }
  return SourceException('readtoon', SourceErrorKind.network,
      detail: e.toString());
}

/// [timestamp] pins the unix second used by the key request AND the
/// `"<timestamp>0"` passphrase (tests replay the captured exchange);
/// production passes null → the current second.
Future<List<String>> decryptChapterPages({
  required SafeHttp http,
  required String referer,
  required String slug,
  required double no,
  int? timestamp,
}) async {
  final payload = await decryptChapterPayload(
    http: http,
    referer: referer,
    slug: slug,
    no: no,
    timestamp: timestamp,
  );
  return readtoonPageUrls(payload);
}

/// The complete exchange → the decrypted chapter payload. Comic
/// chapters carry `result` as an image-path list; novel chapters carry
/// `result.text` (the HTML the site renders into its `div.prose`).
Future<Map<String, Object?>> decryptChapterPayload({
  required SafeHttp http,
  required String referer,
  required String slug,
  required double no,
  int? timestamp,
}) async {
  final ts = timestamp ?? DateTime.now().millisecondsSinceEpoch ~/ 1000;
  final chapterNo = no == no.roundToDouble() ? no.toInt() : no;

  // 1. guest key exchange — the encrypted stage-1 payload.
  final input = jsonEncode({
    'json': {
      'contentSlug': slug,
      'chapterNo': chapterNo,
      'timestamp': ts,
    },
  });
  final keyUri = Uri.parse('$_base/api/trpc/chapter.getEncryptKey')
      .replace(queryParameters: {'input': input});
  final keyBody = await _getJson(http, keyUri, referer);
  final keyPayload = readtoonTrpcJson(keyBody);
  if (keyPayload is! String) {
    throw _parse('getEncryptKey did not return a string');
  }
  // 2. stage 1: passphrase "<timestamp>0" → {bot, html, body}.
  final stage1 =
      _decryptMap(stripReadtoonUuidPrefix(keyPayload), '${ts}0', 'getEncryptKey');
  if (stage1['bot'] == true) {
    throw _parse('getEncryptKey is bot-locked — a logged-in token is required');
  }
  final html = stage1['html'];
  final bodyLeg = stage1['body'];
  if (html is! String || bodyLeg is! String) {
    throw _parse('getEncryptKey payload lacks html/body');
  }
  // 3. html leg (fixed SVG literal passphrase) is the per-chapter key.
  final String chapterKey;
  try {
    chapterKey = decryptCryptoJs(html, passphrase: readtoonSvgPassphrase);
  } on FormatException catch (e) {
    throw _parse('reader html leg: $e');
  }
  // 4. body leg decrypts with that key → the opaque key string `s`.
  final String s;
  try {
    s = decryptCryptoJs(bodyLeg, passphrase: chapterKey);
  } on FormatException catch (e) {
    throw _parse('reader body leg: $e');
  }
  // 5. air = AES.encrypt(chapterKey, "0").
  final air = encryptCryptoJs(chapterKey, passphrase: '0');

  // 6. chapter.decryptChapter → [uuid] + payload encrypted with `s`.
  final decryptBody = <String, Object?>{
    'json': <String, Object?>{
      'contentSlug': slug,
      'chapterNo': chapterNo,
      'air': air,
      'token': null,
    },
    'meta': <String, Object?>{
      'values': <String, Object?>{'token': ['undefined']},
      'v': 1,
    },
  };
  final decryptBodyText = await _postJson(
    http,
    Uri.parse('$_base/api/trpc/chapter.decryptChapter'),
    decryptBody,
    referer,
  );
  final decryptPayload = readtoonTrpcJson(decryptBodyText);
  if (decryptPayload is! Map<String, Object?> ||
      decryptPayload['data'] is! String) {
    throw _parse('decryptChapter returned no data string');
  }
  // 7. strip [uuid], decrypt with `s` → {type, base, result}.
  return _decryptMap(
      stripReadtoonUuidPrefix(decryptPayload['data'] as String),
      s,
      'decryptChapter');
}

/// Comic payload `result` → absolute page URLs (`base + '/' + path`).
List<String> readtoonPageUrls(Map<String, Object?> payload) {
  final base = payload['base'] is String &&
          (payload['base'] as String).isNotEmpty
      ? payload['base'] as String
      : readtoonImageCdn;
  final raw = payload['result'];
  if (raw is! List) {
    throw _parse('decryptChapter result is not an image list');
  }
  final urls = <String>[];
  for (final entry in raw) {
    if (entry is! String || entry.trim().isEmpty) continue;
    var path = entry.trim();
    if (path.startsWith('http://') || path.startsWith('https://')) {
      urls.add(path);
      continue;
    }
    while (path.startsWith('/')) {
      path = path.substring(1);
    }
    urls.add('$base/$path');
  }
  return urls;
}

SourceException _parse(String detail) =>
    SourceException('readtoon', SourceErrorKind.parse, detail: detail);

Future<String> _getJson(SafeHttp http, Uri uri, String referer) async {
  String body;
  try {
    body = await http.getHtml(uri, referer: referer);
  } on NetException catch (e) {
    throw readtoonHttpError(e, uri);
  }
  if (looksLikeCloudflarePage(body)) {
    throw SourceException.cloudflare('readtoon');
  }
  return body;
}

Future<String> _postJson(SafeHttp http, Uri uri, Map<String, Object?> body,
    String referer) async {
  String text;
  try {
    final bytes = await http.postJson(uri, body, referer: referer);
    text = utf8.decode(bytes, allowMalformed: true);
  } on NetException catch (e) {
    throw readtoonHttpError(e, uri);
  }
  if (looksLikeCloudflarePage(text)) {
    throw SourceException.cloudflare('readtoon');
  }
  return text;
}

Map<String, Object?> _decryptMap(
    String payload, String passphrase, String context) {
  try {
    final plain = decryptCryptoJs(payload, passphrase: passphrase);
    final decoded = jsonDecode(plain);
    if (decoded is Map<String, Object?>) return decoded;
    throw _parse('$context payload is not a JSON object');
  } on FormatException catch (e) {
    throw _parse('$context decrypt failed: $e');
  }
}
