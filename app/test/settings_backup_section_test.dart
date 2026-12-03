import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';

import 'package:star_codex/core/i18n/i18n.dart';
import 'package:star_codex/core/providers.dart';
import 'package:star_codex/ui/settings/settings_backup_section.dart';

import 'helpers.dart';

/// Backup section in Settings (user request 2026-12-03): the export tile
/// drives the Android picker channel end to end (mocked here) and writes
/// the backup JSON into the chosen document. One widget test per file.
Future<void> main() async {
  TestWidgetsFlutterBinding.ensureInitialized();
  GoogleFonts.config.allowRuntimeFetching = false;
  await I18nService.load();
  final db = await openTestDb();

  const channel = MethodChannel('star_codex/backup');

  testWidgets('backup section: export picks a document and writes the JSON',
      (tester) async {
    final calls = <MethodCall>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      channel,
      (call) async {
        calls.add(call);
        // The picker: a URI for create, nothing else answers.
        return call.method == 'createDocument' ? 'content://docs/backup.json' : null;
      },
    );
    addTearDown(() => tester
        .binding.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null));

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          dbProvider.overrideWithValue(db),
          initialSettingsProvider.overrideWithValue(const {}),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: ListView(children: const [BackupSection()]),
          ),
        ),
      ),
    );

    expect(find.text('ส่งออกไฟล์สำรอง'), findsOneWidget);
    expect(find.text('นำเข้าไฟล์สำรอง'), findsOneWidget);

    await tester.tap(find.text('ส่งออกไฟล์สำรอง'));
    // Picker reply → DB export → write → snackbar.
    for (var i = 0; i < 6; i++) {
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 100)));
      await tester.pump();
    }

    expect(calls.map((c) => c.method), ['createDocument', 'write']);
    final name = (calls[0].arguments as Map)['name'] as String;
    expect(name, startsWith('starcodex-backup-'));
    expect(name, endsWith('.json'));
    final written = (calls[1].arguments as Map);
    expect(written['uri'], 'content://docs/backup.json');
    expect(
      written['content'],
      contains('"format": "starcodex-backup"'),
      reason: 'the document gets the backup JSON, nothing else',
    );
    expect(find.text('บันทึกไฟล์สำรองแล้ว'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
