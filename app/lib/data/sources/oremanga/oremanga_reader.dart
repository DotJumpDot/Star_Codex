import 'dart:convert';

import 'package:html/parser.dart' as html_parser;

/// Chapter-page side of the rebuilt oremanga.net (Next.js App Router): the
/// RSC flight payload carries the ordered page list, and only page 1 is
/// server-rendered as an `<img data-pg>`.

/// `self.__next_f.push([1,"…"])` chunk bodies, concatenated in page order.
/// A chunk body is a JSON-escaped string and the live record can straddle
/// two chunks, so always join before looking for a key. A malformed chunk is
/// skipped so one bad push cannot sink the whole payload.
final RegExp _pushRe =
    RegExp(r'self\.__next_f\.push\(\[1,"((?:[^"\\]|\\.)*)"\]\)');

String joinOremangaFlight(String body) {
  final out = StringBuffer();
  for (final m in _pushRe.allMatches(body)) {
    try {
      out.write(jsonDecode('"${m.group(1)!}"') as String);
    } on FormatException {
      // A malformed chunk must not kill the whole payload join.
    }
  }
  return out.toString();
}

/// Ordered reader page URLs for one chapter page.
///
/// The payload is the source of truth: `data.chapter.access` gates the
/// chapter (`free` only — a paid chapter is never requested), and every
/// `pages[]` entry contributes its `src` in `index` order. A `puzzle`
/// entry is an obfuscated page; it is dropped instead of handing the reader
/// a URL that cannot decode. When the page carries no chapter record at all,
/// the server-rendered `<img data-pg src>` tags are the fallback (the live
/// page renders only page 1 that way).
List<String> parseOremangaPages(String body) {
  final payload = _payloadPages(body);
  if (payload != null) return payload;

  final doc = html_parser.parse(body);
  final out = <String>[];
  for (final img in doc.querySelectorAll('img[data-pg][src]')) {
    final src = img.attributes['src']?.trim() ?? '';
    if (src.startsWith('http') && !out.contains(src)) out.add(src);
  }
  return out;
}

/// `null` → no chapter record (try the rendered tags); `[]` → the record is
/// there but locked, so not even the rendered preview may be read.
List<String>? _payloadPages(String body) {
  final flight = joinOremangaFlight(body);
  final key = flight.indexOf('"pages":[');
  if (key < 0) return null;

  // `access` sits in the same chapter record, immediately before `pages`.
  // Reading the nearest value only keeps a future unrelated record from
  // mis-gating a free chapter.
  final window = flight.substring(key > 1200 ? key - 1200 : 0, key);
  final access = RegExp(r'"access":"([a-z]+)"').allMatches(window).toList();
  if (access.isNotEmpty && access.last.group(1) != 'free') return const [];

  final raw = _balancedArray(flight, key);
  if (raw == null) return null;
  Object? decoded;
  try {
    decoded = jsonDecode(raw);
  } on FormatException {
    return null;
  }
  if (decoded is! List) return null;

  final items = <(int, String)>[];
  var seq = 0;
  for (final e in decoded) {
    if (e is! Map) continue;
    if (e['puzzle'] != null) continue;
    final src = e['src'];
    if (src is! String || !src.startsWith('http')) continue;
    final idx = e['index'];
    items.add((idx is int ? idx : (1 << 20) + seq, src));
    seq++;
  }
  items.sort((a, b) => a.$1.compareTo(b.$1));
  return [for (final it in items) it.$2];
}

/// Balanced `[...]` starting at the first `[` after [from], quote-aware so a
/// bracket inside a string cannot end it early.
String? _balancedArray(String s, int from) {
  final start = s.indexOf('[', from);
  if (start < 0) return null;
  var depth = 0;
  var inString = false;
  var escaped = false;
  for (var i = start; i < s.length; i++) {
    final c = s[i];
    if (inString) {
      if (escaped) {
        escaped = false;
      } else if (c == '\\') {
        escaped = true;
      } else if (c == '"') {
        inString = false;
      }
      continue;
    }
    if (c == '"') {
      inString = true;
    } else if (c == '[') {
      depth++;
    } else if (c == ']') {
      depth--;
      if (depth == 0) return s.substring(start, i + 1);
    }
  }
  return null;
}
