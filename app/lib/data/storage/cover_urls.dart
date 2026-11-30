/// Cover URL candidates — shared by the UI cover widgets and the
/// data-layer cover repair path (History timeline). Pure functions, no
/// Flutter imports so unit tests can exercise them directly.
library;

/// WP thumbnail size suffix on upload URLs ("-214x300" before the ext).
final _wpSizeSuffix = RegExp(r'-\d{2,4}x\d{2,4}(?=\.[a-zA-Z0-9]+$)');

/// Flutter's engine cannot decode AVIF, and the pipeline keeps originals
/// it can't re-encode — a cover on such a URL can never render.
bool _renderable(String url) =>
    !url.toLowerCase().endsWith('.avif') &&
    !url.toLowerCase().endsWith('.svg') &&
    !url.startsWith('data:');

/// Ordered (url, referer) candidates a cover can render from, shared by
/// the grid thumb, the fullscreen cover viewer and the data-layer cover
/// repair: [url], its un-suffixed WP full-size variant, then each
/// [fallbacks] entry the same way (dedup by URL, unrenderable candidates
/// skipped).
///
/// [fullSizeFirst] flips each pair so the sharper original is tried
/// ahead of the thumbnail — the fullscreen viewer wants the best bytes,
/// the grid wants the small fast ones.
List<(String, String)> coverCandidates({
  required String url,
  required String referer,
  List<(String, String)> fallbacks = const [],
  bool fullSizeFirst = false,
}) {
  final seen = <String>{};
  final out = <(String, String)>[];
  void add(String u, String r) {
    if (!_renderable(u) || !seen.add(u)) return;
    final bare = u.replaceFirst(_wpSizeSuffix, '');
    final hasBare = bare != u && _renderable(bare) && seen.add(bare);
    if (fullSizeFirst && hasBare) {
      out.add((bare, r));
      out.add((u, r));
    } else {
      out.add((u, r));
      if (hasBare) out.add((bare, r));
    }
  }

  add(url, referer);
  for (final (u, r) in fallbacks) {
    add(u, r);
  }
  return out;
}
