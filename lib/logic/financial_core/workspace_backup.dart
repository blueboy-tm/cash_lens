import 'dart:io';
import 'package:path/path.dart' as p;
import 'package:sqlite3/sqlite3.dart' as sqlite;
import 'ledger.dart';
import '../backup/publish_backup.dart';
import 'ledger_schema.dart';
import 'legacy_transition.dart';

/// A v2 backup is a consistent standalone snapshot, not a copy of a live WAL
/// database. An optional legacy archive is exported/restored separately.
abstract final class WorkspaceBackup {
  static void _snapshot(String source, String destination,
      {required bool legacy}) {
    if (!File(source).existsSync()) throw StateError('Source file not found');
    final db = sqlite.sqlite3.open(source, mode: sqlite.OpenMode.readOnly);
    try {
      db.execute('PRAGMA trusted_schema=OFF');
      if (!legacy &&
          (db.select('PRAGMA application_id').single.values.single !=
                  financialApplicationId ||
              !{priorFinancialSchemaVersion, financialSchemaVersion}.contains(
                  db.select('PRAGMA user_version').single.values.single))) {
        throw const FormatException('Not a supported financial ledger');
      }
      db.execute('VACUUM INTO ?', [destination]);
    } finally {
      db.dispose();
    }
    if (legacy) {
      LegacyTransition.inspect(destination);
    } else {
      final check = FinancialLedger.open(destination);
      try {
        check.verifyBackupSchema();
        check.verifyIntegrity();
      } finally {
        check.close();
      }
    }
  }

  /// Refuse existing destinations, including live database aliases and files
  /// used by other applications. A failed backup leaves source unchanged.
  static void export(String source, String destination, {bool legacy = false}) {
    final target = File(p.absolute(destination));
    if (FileSystemEntity.typeSync(target.path, followLinks: false) !=
        FileSystemEntityType.notFound) {
      throw StateError('Choose a new backup filename');
    }
    final parent = target.parent;
    if (!parent.existsSync()) throw StateError('Destination folder not found');
    final stage = parent.createTempSync('.cash-lens-backup-');
    try {
      final snapshot = p.join(stage.path, 'backup.sqlite');
      _snapshot(source, snapshot, legacy: legacy);
      if (FileSystemEntity.typeSync(target.path, followLinks: false) !=
          FileSystemEntityType.notFound) {
        throw StateError('Choose a new backup filename');
      }
      publishNewBackupSync(snapshot, target.path);
    } finally {
      stage.deleteSync(recursive: true);
    }
  }

  /// Restore into a fresh workspace only; existing active ledger and original
  /// backup may never be overwritten. Optional v1 archive remains read-only.
  static void restoreFresh(String source, String destination,
      {String? archive}) {
    final target = Directory(p.absolute(destination));
    if (FileSystemEntity.typeSync(target.path, followLinks: false) !=
        FileSystemEntityType.notFound) {
      throw StateError('Workspace already exists');
    }
    target.parent.createSync(recursive: true);
    final stage = target.parent.createTempSync('.cash-lens-restore-');
    try {
      _snapshot(source, p.join(stage.path, LegacyTransition.ledgerName),
          legacy: false);
      if (archive != null) {
        _snapshot(archive, p.join(stage.path, LegacyTransition.archiveName),
            legacy: true);
      }
      if (FileSystemEntity.typeSync(target.path, followLinks: false) !=
          FileSystemEntityType.notFound) {
        throw StateError('Workspace already exists');
      }
      stage.renameSync(target.path);
    } finally {
      if (stage.existsSync()) stage.deleteSync(recursive: true);
    }
  }
}
