import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/providers.dart';
import 'backup_repo.dart';

final backupRepoProvider = Provider<BackupRepo>(
  (ref) => BackupRepo(ref.watch(dbProvider)),
);
