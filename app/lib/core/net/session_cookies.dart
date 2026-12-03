/// Anonymous session cookies, per SITE (2026-12-03 — Bookstore tab).
///
/// Why: some coin-shop sites tie their image host to the visitor session.
/// kairew.com serves an episode image only when the request carries the
/// Laravel `kairew_session` + `XSRF-TOKEN` pair that any page GET of the
/// same session sets, plus a grant that loading the reader page creates.
/// Nothing in the app kept cookies before — every request went out
/// cookie-less, so each page image answered 403.
///
/// Deliberately narrow — this is NOT a general cookie jar:
/// - only sites enrolled with [enable] take part; every other host is
///   untouched (the older sources behave exactly as before);
/// - a site's cookies go to the site itself and its subdomains
///   (`kairew.com` → `image5.kairew.com`), on every lane of `SafeHttp`;
/// - only `name=value` is kept — no expiry, path or Secure flag: the
///   store lives in memory for the process lifetime and is rebuilt from
///   the next page GET after a restart;
/// - a cookie the server empties is dropped.
abstract final class SessionCookies {
  SessionCookies._();

  static final Map<String, Map<String, String>> _jars = {};

  /// `Set-Cookie` attributes (never cookie names) — a joined header is
  /// split on `;` and `,`, so these must not be mistaken for pairs.
  static const _attributes = {
    'expires', 'max-age', 'domain', 'path', 'secure', 'httponly',
    'samesite', 'partitioned', 'priority', 'version',
  };

  static final RegExp _pair = RegExp(r'^([^\s=]+)=(.*)$');

  /// Enrolls [site] (the registrable host, e.g. `kairew.com`). [seed] is
  /// sent until the server replaces it.
  static void enable(String site, {Map<String, String> seed = const {}}) {
    _jars.putIfAbsent(site, () => {}).addAll(seed);
  }

  /// The enrolled site a host belongs to, or null when it takes no part.
  static String? siteFor(String host) {
    final h = host.toLowerCase();
    for (final site in _jars.keys) {
      if (h == site || h.endsWith('.$site')) return site;
    }
    return null;
  }

  /// `Cookie` header value for [host], or null when it has none.
  static String? headerFor(String host) {
    final jar = _jars[siteFor(host)];
    if (jar == null || jar.isEmpty) return null;
    return jar.entries.map((e) => '${e.key}=${e.value}').join('; ');
  }

  /// Stores every `name=value` found in the given `Set-Cookie` values
  /// (separate values or comma/semicolon-joined — both lanes of SafeHttp
  /// report them differently). No-op for hosts that take no part.
  static void absorb(String host, Iterable<String> setCookies) {
    final jar = _jars[siteFor(host)];
    if (jar == null) return;
    for (final value in setCookies) {
      for (final token in value.split(RegExp(r'[;,]'))) {
        final match = _pair.firstMatch(token.trim());
        if (match == null) continue;
        final name = match.group(1)!;
        if (_attributes.contains(name.toLowerCase())) continue;
        final content = match.group(2)!.trim();
        if (content.isEmpty) {
          jar.remove(name); // the server deleted it
        } else {
          jar[name] = content;
        }
      }
    }
  }

  /// Snapshot of a site's cookies (tests + diagnostics).
  static Map<String, String> of(String site) =>
      Map.unmodifiable(_jars[site] ?? const {});

  /// Forgets every site (tests).
  static void clear() => _jars.clear();
}
