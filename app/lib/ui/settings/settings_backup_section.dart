import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/i18n/i18n.dart';
import '../../core/settings_provider.dart';
import '../../data/backup/backup_files.dart';
import '../../data/backup/backup_models.dart';
import '../../data/backup/backup_providers.dart';
import '../library/library_controller.dart';
import 'settings_storage_sources.dart' show AboutSection;

/// สำรอง & กู้คืนข้อมูล (user request 2026-12-03): export/import ONE text
/// file with library, favorites, categories, reading history + progress
/// and settings — no images. Import merges; nothing existing is deleted.
class BackupSection extends ConsumerStatefulWidget {
  const BackupSection({super.key});

  @override
  ConsumerState<BackupSection> createState() => _BackupSectionState();
}

class _BackupSectionState extends ConsumerState<BackupSection> {
  bool _busy = false;

  Future<void> _export() async {
    if (_busy) return;
    setState(() => _busy = true);
    final messenger = ScaffoldMessenger.of(context);
    try {
      final uri = await BackupFiles.pickSaveTarget(
        BackupFiles.suggestedName(DateTime.now()),
      );
      if (uri == null) return; // user cancelled the picker
      final json = (await ref
              .read(backupRepoProvider)
              .export(appVersion: AboutSection.appVersion))
          .encode();
      await BackupFiles.write(uri, json);
      if (!mounted) return;
      messenger.showSnackBar(
        SnackBar(content: Text(t(context, 'settings.backup.exported'))),
      );
    } catch (_) {
      if (!mounted) return;
      messenger.showSnackBar(
        SnackBar(content: Text(t(context, 'settings.backup.failed'))),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _import() async {
    if (_busy) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(t(dialogContext, 'settings.backup.import_title')),
        content: Text(t(dialogContext, 'settings.backup.import_body')),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(t(dialogContext, 'common.cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(t(dialogContext, 'common.ok')),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() => _busy = true);
    final messenger = ScaffoldMessenger.of(context);
    try {
      final uri = await BackupFiles.pickSource();
      if (uri == null) return; // user cancelled the picker
      final text = await BackupFiles.read(uri);
      final data = BackupData.decode(text);
      final result = await ref.read(backupRepoProvider).import(data);
      // Settings also live in memory (loaded at startup) — push every
      // imported key through the controller so theme etc. apply at once.
      final settings = ref.read(settingsProvider.notifier);
      for (final e in data.settings.entries) {
        await settings.set(e.key, e.value);
      }
      await ref.read(libraryControllerProvider.notifier).load();
      if (!mounted) return;
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            tFmt(context, 'settings.backup.imported', {
              'created': '${result.seriesCreated}',
              'merged': '${result.seriesMerged}',
              'chapters': '${result.chapters}',
            }),
          ),
        ),
      );
    } on BackupFormatException {
      if (!mounted) return;
      messenger.showSnackBar(
        SnackBar(content: Text(t(context, 'settings.backup.not_backup'))),
      );
    } catch (_) {
      if (!mounted) return;
      messenger.showSnackBar(
        SnackBar(content: Text(t(context, 'settings.backup.failed'))),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final hintStyle = theme.textTheme.labelSmall;
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 18, 16, 4),
          child: Align(
            alignment: Alignment.centerLeft,
            child: Text(
              t(context, 'settings.backup.title'),
              style: theme.textTheme.titleSmall?.copyWith(
                color: theme.colorScheme.primary,
              ),
            ),
          ),
        ),
        ListTile(
          dense: true,
          enabled: !_busy,
          leading: const Icon(Icons.upload_file_outlined),
          title: Text(t(context, 'settings.backup.export')),
          subtitle: Text(
            t(context, 'settings.backup.export_hint'),
            style: hintStyle,
          ),
          trailing: _busy
              ? const SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : null,
          onTap: _export,
        ),
        ListTile(
          dense: true,
          enabled: !_busy,
          leading: const Icon(Icons.download_for_offline),
          title: Text(t(context, 'settings.backup.import')),
          subtitle: Text(
            t(context, 'settings.backup.import_hint'),
            style: hintStyle,
          ),
          onTap: _import,
        ),
      ],
    );
  }
}
