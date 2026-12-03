import 'dart:io' show Platform;
import 'dart:isolate' show Isolate;

import 'browse_merge.dart';

/// [mergeGroupLists] away from the UI isolate (2026-12-04 perf batch).
///
/// A page merge compares every incoming card with every loaded one —
/// linear per page, but ~0.2–0.3 s on a phone once ten pages are loaded,
/// which lands as a hitch between pages. The groups/candidates are plain
/// data (strings, numbers, lists), so a copy into a short-lived isolate is
/// cheap and the merge itself no longer blocks frames. Results are COPIES
/// — callers must read the returned list, never the input objects.
///
/// Inside `flutter test` the merge runs INLINE: widget tests use FakeAsync
/// and an isolate round-trip would never complete without real-async
/// drains on every page load. The gate is `FLUTTER_TEST`, set by
/// `flutter test` itself (flutter_tester_device.dart).
Future<List<SearchGroup>> mergeGroupListsOffThread(
  List<SearchGroup> existing,
  List<SearchGroup> incoming,
) {
  if (Platform.environment['FLUTTER_TEST'] == 'true') {
    return Future.value(mergeGroupLists(existing, incoming));
  }
  return mergeGroupListsInIsolate(existing, incoming);
}

/// Always off-thread. Tests call this directly (the gate above would make
/// it inline) to prove the isolate path itself produces the same list.
Future<List<SearchGroup>> mergeGroupListsInIsolate(
  List<SearchGroup> existing,
  List<SearchGroup> incoming,
) => Isolate.run(() => mergeGroupLists(existing, incoming));
