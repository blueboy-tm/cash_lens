import 'dart:io';

import 'package:cash_lens/logic/financial_core/ledger.dart';
import 'package:cash_lens/logic/financial_core/workspace_catalog.dart';
import 'package:cash_lens/logic/financial_core/workspace_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqlite3/sqlite3.dart' as sqlite;

import '../support/test_database.dart';

void main() {
  configureTestSqlite();

  test(
      'v1 catalog migrates metadata only; trash active/default/last and restore safely',
      () async {
    final root = Directory.systemTemp.createTempSync('cashlens-trash-');
    try {
      final original = WorkspaceRepository(p.join(root.path, 'cash-lens-v2'));
      await original.call<void>('initialize', {
        'currency': CurrencySpec(code: 'TRY', name: 'Lira', exponent: 2),
      });
      final bank = await original.call<int>('account', {
        'name': 'Bank',
        'kind': AccountKind.owned,
        'currency': 'TRY',
      });
      final operation = await original.call<int>('opening', {
        'account': bank,
        'currency': 'TRY',
        'amount': '10000',
        'requestId': 'opening',
      });
      final backup = p.join(root.path, 'backup.sqlite');
      await original.call<void>('export', {'destination': backup});
      final ledgerBytes = File(original.ledgerPath).readAsBytesSync();
      final backupBytes = File(backup).readAsBytesSync();
      // Preserve even an archive that this catalog never opens or interprets.
      final archive = File(original.archivePath)
        ..writeAsStringSync('archive must not be changed');

      // Build the exact old catalog schema: no trash column and version 1.
      const otherId = 'abababababababababababababababab';
      final catalogFile = p.join(root.path, 'cash-lens-v2-catalog.sqlite');
      final old = sqlite.sqlite3.open(catalogFile);
      try {
        old.execute(
            'CREATE TABLE book(id TEXT PRIMARY KEY NOT NULL,name TEXT NOT NULL COLLATE NOCASE UNIQUE)');
        old.execute(
            'CREATE TABLE selected(id INTEGER PRIMARY KEY CHECK(id=1),book_id TEXT NOT NULL REFERENCES book(id))');
        old.execute('INSERT INTO book(id,name) VALUES(?,?)',
            [WorkspaceCatalog.defaultId, 'Personal']);
        old.execute(
            'INSERT INTO book(id,name) VALUES(?,?)', [otherId, 'دفتر جدید']);
        old.execute('INSERT INTO selected(id,book_id) VALUES(1,?)',
            [WorkspaceCatalog.defaultId]);
        old.execute('PRAGMA application_id=1129072179');
        old.execute('PRAGMA user_version=1');
      } finally {
        old.dispose();
      }

      final catalog = WorkspaceCatalog(root.path);
      var state = await catalog.load();
      expect(state.activeId, WorkspaceCatalog.defaultId);
      expect(state.entries.map((e) => e.id),
          [WorkspaceCatalog.defaultId, otherId]);
      expect(state.trashedEntries, isEmpty);
      final migrated = sqlite.sqlite3.open(catalogFile);
      try {
        expect(migrated.select('PRAGMA user_version').single.values.single, 3);
        expect(
            migrated
                .select('SELECT deleted_at FROM book')
                .every((r) => r['deleted_at'] == null),
            isTrue);
      } finally {
        migrated.dispose();
      }

      // Remove the active original default book. Only metadata changes.
      state = await catalog.moveToTrash(WorkspaceCatalog.defaultId);
      expect(state.activeId, otherId);
      expect(state.entries.single.id, otherId);
      final trash = state.trashedEntries.single;
      expect(trash.id, WorkspaceCatalog.defaultId);
      expect(trash.directory, original.directory);
      expect(trash.initialized, isTrue);
      expect(trash.hasArchive, isTrue);
      expect(trash.deletedAt, isNotNull);
      await expectLater(catalog.activate(trash.id), throwsStateError);
      await expectLater(catalog.rename(trash.id, 'Wrong'), throwsStateError);
      await expectLater(catalog.moveToTrash(trash.id), throwsStateError);
      await expectLater(catalog.create('Personal'), throwsStateError);
      await expectLater(
          catalog.importBackup('Personal', backup), throwsStateError);
      expect(File(original.ledgerPath).readAsBytesSync(), ledgerBytes);
      expect(archive.readAsStringSync(), 'archive must not be changed');
      expect(File(backup).readAsBytesSync(), backupBytes);

      // Removing the last live book creates a fresh ID and a unique name,
      // and never initializes or overwrites either removed ledger.
      state = await catalog.moveToTrash(otherId);
      expect(state.entries, hasLength(1));
      expect(state.activeId, isNot(WorkspaceCatalog.defaultId));
      expect(state.activeId, isNot(otherId));
      expect(state.active.name, 'دفتر جدید 2');
      expect(state.active.initialized, isFalse);
      expect(state.trashedEntries.map((e) => e.id).toSet(),
          {WorkspaceCatalog.defaultId, otherId});
      final blankId = state.activeId;
      expect((await WorkspaceCatalog(root.path).load()).activeId, blankId);

      // Restore keeps the same directory, identity, balance and operations;
      // it does not automatically switch away from the current book.
      state = await catalog.restoreFromTrash(WorkspaceCatalog.defaultId);
      expect(state.activeId, blankId);
      expect(state.trashedEntries.single.id, otherId);
      await expectLater(catalog.restoreFromTrash(WorkspaceCatalog.defaultId),
          throwsStateError);
      state = await catalog.activate(WorkspaceCatalog.defaultId);
      expect(state.active.directory, original.directory);
      expect(
          (await original.call<LedgerSnapshot>('snapshot'))
              .positions['TRY']!
              .owned,
          1000000);
      final row = await original
          .call<OperationDetails>('details', {'operation': operation});
      expect(row.id, operation);
      expect(row.kind, 'opening');
      expect(File(original.ledgerPath).readAsBytesSync(), ledgerBytes);
      expect(archive.readAsStringSync(), 'archive must not be changed');

      // Import while another book is trashed remains an independent restore.
      state = await catalog.importBackup('Copy', backup);
      final copyId = state.activeId;
      final copy = WorkspaceRepository(state.active.directory);
      expect(copy.directory, isNot(original.directory));
      expect(
          (await copy.call<LedgerSnapshot>('snapshot')).positions['TRY']!.owned,
          1000000);
      expect(state.trashedEntries.single.id, otherId);
      await copy.call<int>('expense', {
        'account': bank,
        'currency': 'TRY',
        'amount': '5',
        'requestId': 'expense',
      });
      final copyBytes = File(copy.ledgerPath).readAsBytesSync();
      state = await catalog.moveToTrash(copyId);
      expect(state.activeId, WorkspaceCatalog.defaultId);
      expect(state.trashedEntries.map((e) => e.id).toSet(), {otherId, copyId});
      expect(File(copy.ledgerPath).readAsBytesSync(), copyBytes);
      expect(File(original.ledgerPath).readAsBytesSync(), ledgerBytes);
      expect(File(backup).readAsBytesSync(), backupBytes);

      // Trash an inactive blank book without switching active.
      state = await catalog.moveToTrash(blankId);
      expect(state.activeId, WorkspaceCatalog.defaultId);
      expect(state.trashedEntries.map((e) => e.id).toSet(),
          {otherId, copyId, blankId});
      state = await catalog.restoreFromTrash(copyId);
      expect(state.activeId, WorkspaceCatalog.defaultId);
      state = await catalog.activate(copyId);
      expect(
          (await copy.call<LedgerSnapshot>('snapshot')).positions['TRY']!.owned,
          999500);
    } finally {
      root.deleteSync(recursive: true);
    }
  });
}
