import 'dart:io';

import 'package:cash_lens/logic/constants/database/database.dart';
import 'package:path/path.dart' as p;

/// Creates a consistent standalone SQLite snapshot without copying a live
/// database file (which may have committed changes in its WAL).
abstract final class BackupExport {
  static Future<void> save(
    Database database, {
    required String destination,
    required String activePath,
  }) async {
    final target = File(p.absolute(destination));
    final live = File(p.absolute(activePath));
    final targetDirectory = await target.parent.resolveSymbolicLinks();
    final liveDirectory = await live.parent.resolveSymbolicLinks();
    final canonicalTarget = p.join(targetDirectory, p.basename(target.path));
    for (final suffix in ['', '-wal', '-shm', '-journal']) {
      final protected = p.join(liveDirectory, p.basename(live.path) + suffix);
      if (p.equals(canonicalTarget, protected) ||
          (await File(protected).exists() &&
              await target.exists() &&
              await FileSystemEntity.identical(target.path, protected))) {
        throw const FileSystemException('Cannot overwrite the active database');
      }
    }

    // Stage on the destination filesystem. Only replace an existing backup
    // after SQLite successfully finishes the complete snapshot.
    final staging = await Directory(targetDirectory).createTemp('.cash-lens-');
    try {
      final snapshot = File(p.join(staging.path, 'backup.sqlite'));
      await database.customStatement('VACUUM INTO ?', [snapshot.path]);
      await snapshot.rename(target.path);
    } finally {
      await staging.delete(recursive: true);
    }
  }
}
