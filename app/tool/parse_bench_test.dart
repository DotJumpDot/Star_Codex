// Parse-cost benchmark for REAL listing/series pages — a tool, never part
// of the default suite (tool/). Every adapter parses its HTML on the UI
// isolate, so one parse = one UI-thread stall of the same length; this
// measures that stall per saved page (desktop JIT — phones are slower).
//
//   SC_BENCH_DIR=<folder of *.html> flutter test tool/parse_bench_test.dart
//
// SC_BENCH_OUT (optional) also receives the table as a text file.
import 'dart:io';

import 'package:html/dom.dart';
import 'package:html/parser.dart' as html_parser;
import 'package:flutter_test/flutter_test.dart';

int _nodes(Node n) {
  var c = 1;
  for (final child in n.nodes) {
    c += _nodes(child);
  }
  return c;
}

void main() {
  final dir = Platform.environment['SC_BENCH_DIR'];
  final outFile = Platform.environment['SC_BENCH_OUT'];

  test('html parse cost per real page', () {
    if (dir == null || !Directory(dir).existsSync()) {
      markTestSkipped('SC_BENCH_DIR not set or missing');
      return;
    }
    final files = Directory(dir)
        .listSync()
        .whereType<File>()
        .where((f) => f.path.endsWith('.html'))
        .toList()
      ..sort((a, b) => a.path.compareTo(b.path));
    expect(files, isNotEmpty);
    const runs = 9;
    final out = StringBuffer();
    out.writeln(
      '${'file'.padRight(30)}${'KB'.padLeft(6)}${'nodes'.padLeft(8)}'
      '${'median'.padLeft(9)}${'min'.padLeft(7)}${'max'.padLeft(7)}'
      '${'selectorMs'.padLeft(12)}',
    );
    for (final f in files) {
      final body = f.readAsStringSync();
      // Warm-up (JIT + allocator).
      for (var i = 0; i < 3; i++) {
        html_parser.parse(body);
      }
      final times = <double>[];
      var nodes = 0;
      for (var i = 0; i < runs; i++) {
        final sw = Stopwatch()..start();
        final doc = html_parser.parse(body);
        final us = sw.elapsedMicroseconds;
        if (i == 0) nodes = _nodes(doc);
        times.add(us / 1000);
      }
      // A typical adapter selector pass over the finished DOM.
      final doc = html_parser.parse(body);
      final swSel = Stopwatch()..start();
      doc.querySelectorAll(
        'li.wp-manga-chapter, .listing-chapters_wrap li, a.ch, .c-tabs-item__content, '
        '.page-item-detail, li.a-h, .row-content-bottom, article.card',
      );
      final selMs = swSel.elapsedMicroseconds / 1000;
      times.sort();
      final median = times[times.length ~/ 2];
      final name = f.uri.pathSegments.last;
      out.writeln(
        '${name.padRight(30)}${(body.length ~/ 1024).toString().padLeft(6)}'
        '${nodes.toString().padLeft(8)}'
        '${median.toStringAsFixed(1).padLeft(9)}'
        '${times.first.toStringAsFixed(1).padLeft(7)}'
        '${times.last.toStringAsFixed(1).padLeft(7)}'
        '${selMs.toStringAsFixed(1).padLeft(12)}',
      );
    }
    final text = out.toString();
    // ignore: avoid_print
    print('\n$text');
    if (outFile != null) File(outFile).writeAsStringSync(text);
  }, timeout: const Timeout(Duration(minutes: 5)));
}
