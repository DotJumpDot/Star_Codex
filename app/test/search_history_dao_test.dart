import 'package:flutter_test/flutter_test.dart';

import 'package:star_codex/data/dao/search_history_dao.dart';

import 'helpers.dart';

/// `search_history` per-row removal (the search overlay's ✕) and clear.
void main() {
  late SearchHistoryDao dao;

  setUp(() async {
    dao = SearchHistoryDao(await openTestDb());
  });

  test('delete drops one query, keeps the rest newest-first', () async {
    await dao.record('one', atMs: 1);
    await dao.record('two', atMs: 2);
    await dao.record('three', atMs: 3);

    expect(await dao.delete('two'), 1);
    expect(await dao.recent(), ['three', 'one']);
    // Unknown query: a no-op, not an error.
    expect(await dao.delete('missing'), 0);
    expect(await dao.recent(), ['three', 'one']);
  });

  test('clear empties the list', () async {
    await dao.record('one', atMs: 1);
    await dao.clear();
    expect(await dao.recent(), isEmpty);
  });
}
