import 'dart:io';
import 'package:cash_lens/logic/financial_core/ledger.dart';
import 'package:cash_lens/logic/financial_core/workspace_backup.dart';
import 'package:path/path.dart' as p;
import 'package:sqlite3/sqlite3.dart' as sqlite;
import 'package:flutter_test/flutter_test.dart';
import '../support/test_database.dart';

void main() {
  configureTestSqlite();
  final path = Platform.environment['CASHLENS_AUDIT_FIXTURE'];
  test('current isolated test ledger passes enhanced metadata audit', () {
    final ledger = FinancialLedger.open(path!);
    try {
      ledger.verifyBackupSchema();
      ledger.verifyIntegrity();
    } finally {
      ledger.close();
    }
  }, skip: path == null);
  test('isolated fixture backup roundtrip preserves all logical rows', () {
    final root = Directory.systemTemp.createTempSync('cashlens-review-');
    final original = File(path!).readAsBytesSync();
    final backup = p.join(root.path, 'backup.sqlite');
    final restored = p.join(root.path, 'restored');
    try {
      WorkspaceBackup.export(path, backup);
      WorkspaceBackup.restoreFresh(backup, restored);
      expect(File(path).readAsBytesSync(), original);
      final sourceDb =
          sqlite.sqlite3.open(path, mode: sqlite.OpenMode.readOnly);
      final restoredDb = sqlite.sqlite3.open(p.join(restored, 'ledger.sqlite'),
          mode: sqlite.OpenMode.readOnly);
      try {
        final tables = sourceDb.select(
            "SELECT name FROM sqlite_master WHERE type='table' AND name NOT LIKE 'sqlite_%'");
        for (final table in tables) {
          final name = table['name'] as String;
          final quoted = name.replaceAll('"', '""');
          final query = 'SELECT * FROM "$quoted" ORDER BY rowid';
          expect(restoredDb.select(query).rows, sourceDb.select(query).rows,
              reason: 'Roundtrip differs in $name');
        }
      } finally {
        sourceDb.dispose();
        restoredDb.dispose();
      }
    } finally {
      root.deleteSync(recursive: true);
    }
  }, skip: path == null);
}
