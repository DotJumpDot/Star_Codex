import 'package:flutter/services.dart';

/// The Android system document picker + read/write for the backup file,
/// through a tiny method channel in `MainActivity.kt` (`star_codex/backup`).
/// No pub dependency: the picker needs no storage permission.
abstract final class BackupFiles {
  static const _channel = MethodChannel('star_codex/backup');

  /// "Create document" picker. Returns the chosen document's URI string,
  /// or null when the user cancels.
  static Future<String?> pickSaveTarget(String fileName) =>
      _channel.invokeMethod<String>('createDocument', {'name': fileName});

  /// "Open document" picker. Returns the chosen document's URI string, or
  /// null when the user cancels.
  static Future<String?> pickSource() =>
      _channel.invokeMethod<String>('openDocument');

  static Future<void> write(String uri, String content) => _channel
      .invokeMethod<void>('write', {'uri': uri, 'content': content});

  /// Throws when the document cannot be opened or is not valid UTF-8 text.
  static Future<String> read(String uri) async =>
      (await _channel.invokeMethod<String>('read', {'uri': uri}))!;

  /// `starcodex-backup-20261231-1430.json` — sortable, no confusing
  /// locale-dependent formats.
  static String suggestedName(DateTime now) {
    String two(int v) => v.toString().padLeft(2, '0');
    return 'starcodex-backup-'
        '${now.year}${two(now.month)}${two(now.day)}-'
        '${two(now.hour)}${two(now.minute)}.json';
  }
}
