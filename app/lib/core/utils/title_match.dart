import 'jaro_winkler.dart';
import 'title_norm.dart';

/// Result of comparing two normalized title candidates (Plan/07 §2).
enum TitleMatchKind {
  exact, // same title_norm
  alt, // one side's title_norm is in the other's alt titles
  fuzzy, // jaroWinkler >= 0.95 → auto-merge
  similar, // 0.88–0.95 → UI hint only, NEVER auto-merged
  none,
}

/// A title prepared for matching: its normalization key plus normalized
/// alt titles (empty for browse listings, filled from detail pages/DB).
class TitleCandidate {
  const TitleCandidate({required this.norm, this.altNorms = const []});

  factory TitleCandidate.fromRaw(String rawTitle, {List<String> altTitles = const []}) =>
      TitleCandidate(
        norm: normalizeTitle(rawTitle),
        altNorms: altTitles.map(normalizeTitle).toList(growable: false),
      );

  final String norm;
  final List<String> altNorms;
}

/// Memo for [latinOnlyNorm] over NORMALIZED titles. `matchTitles` runs it
/// on both sides of every compared pair, and the feed's similar-band pass
/// is O(N²) over all groups on every emission — while `latinOnlyNorm`
/// re-normalizes from scratch (three regex passes) each call. Memoized,
/// a pair costs one Jaro–Winkler. Keyed by the already-normalized input;
/// bounded, cleared wholesale at the cap (browse titles are short-lived).
const _latinMemoCap = 8192;
final _latinMemo = <String, String?>{};

String? _latinOnly(String norm) {
  if (_latinMemo.length >= _latinMemoCap) _latinMemo.clear();
  if (!_latinMemo.containsKey(norm)) {
    _latinMemo[norm] = latinOnlyNorm(norm);
  }
  return _latinMemo[norm];
}

/// The Plan/07 §2 decision table. Empty norms never match (unknown ≠ same).
TitleMatchKind matchTitles(TitleCandidate a, TitleCandidate b,
    {double fuzzyMerge = 0.95, double similarBand = 0.88}) {
  if (a.norm.isEmpty || b.norm.isEmpty) return TitleMatchKind.none;
  if (a.norm == b.norm) return TitleMatchKind.exact;
  if (a.altNorms.contains(b.norm) || b.altNorms.contains(a.norm)) {
    return TitleMatchKind.alt;
  }
  // Bilingual-suffix rule (user report 2026-10-28): several sources list
  // "English Name ยอดนักดาบผู้โอบอุ้มดารา" while another lists just
  // "English Name" — the full norms fall below the fuzzy band, but the
  // LATIN-ONLY parts are identical, which is the same work. Only fires
  // when both sides keep ≥12 latin chars (latinOnlyNorm guard), so short
  // generic English titles can't link unrelated series.
  final la = _latinOnly(a.norm);
  final lb = _latinOnly(b.norm);
  if (la != null && lb != null && la == lb) return TitleMatchKind.fuzzy;
  // Length pre-filter before the O(len²) Jaro–Winkler: with m ≤ |short|
  // matches, Jaro ≤ (2 + |short|/|long|)/3 and Winkler adds at most
  // 0.4·(1 − Jaro), so a pair under 40% of the other's length scores
  // below 0.88 — it can never reach even the similar band. A feed merge
  // compares every incoming card with every loaded one; skipping the
  // far-length pairs keeps a deep list's page merge from freezing the
  // UI isolate (user report 2026-12-04, scroll lag).
  final na = a.norm.length;
  final nb = b.norm.length;
  if (na < nb ? na * 5 < nb * 2 : nb * 5 < na * 2) return TitleMatchKind.none;
  final jw = jaroWinkler(a.norm, b.norm);
  if (jw >= fuzzyMerge) return TitleMatchKind.fuzzy;
  if (jw >= similarBand) return TitleMatchKind.similar;
  return TitleMatchKind.none;
}

/// True when the kind is one that auto-merges two entries.
bool merges(TitleMatchKind kind) =>
    kind == TitleMatchKind.exact ||
    kind == TitleMatchKind.alt ||
    kind == TitleMatchKind.fuzzy;
