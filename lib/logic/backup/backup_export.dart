import 'dart:io';

import 'package:cash_lens/logic/constants/database/database.dart';
import 'package:path/path.dart' as p;
import 'publish_backup.dart';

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

    final managed = [
      p.join(liveDirectory, 'cash-lens-v2'),
      p.join(liveDirectory, 'cash-lens-v2-books')
    ];
    if (managed.any((dir) =>
            p.equals(dir, canonicalTarget) ||
            p.isWithin(dir, canonicalTarget)) ||
        ['', '-wal', '-shm', '-journal'].any((suffix) => p.equals(
            canonicalTarget,
            p.join(liveDirectory, 'cash-lens-v2-catalog.sqlite$suffix')))) {
      throw const FileSystemException('Cannot export into a managed workspace');
    }
    if (await FileSystemEntity.type(target.path, followLinks: false) !=
        FileSystemEntityType.notFound) {
      throw const FileSystemException('Choose a new backup filename');
    }
    final staging = await Directory(targetDirectory).createTemp('.cash-lens-');
    try {
      final snapshot = File(p.join(staging.path, 'backup.sqlite'));
      await database.customStatement('VACUUM INTO ?', [snapshot.path]);
      await publishNewBackup(snapshot.path, target.path);
    } finally {
      await staging.delete(recursive: true);
    }
  }
}
