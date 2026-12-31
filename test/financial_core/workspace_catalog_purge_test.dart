import 'dart:io';

import 'package:cash_lens/logic/financial_core/ledger.dart';
import 'package:cash_lens/logic/financial_core/workspace_catalog.dart';
import 'package:cash_lens/logic/financial_core/workspace_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqlite3/sqlite3.dart' as sqlite;

import '../support/test_database.dart';

Future<void> initialize(WorkspaceRepository repo) async {
  await repo.call<void>('initialize', {
    'currency': CurrencySpec(code: 'TRY', name: 'Lira', exponent: 2),
  });
  final bank = await repo.call<int>('account', {
    'name': 'Bank',
    'kind': AccountKind.owned,
    'currency': 'TRY',
  });
  await repo.call<int>('opening', {
    'account': bank,
    'currency': 'TRY',
    'amount': '10000',
    'requestId': 'o',
  });
}

void main() {
  configureTestSqlite();

  test(
      'permanent deletion only removes an explicitly trashed workspace, and releases its name',
      () async {
    final root = Directory.systemTemp.createTempSync('cashlens-purge-');
    try {
      final original = WorkspaceRepository(p.join(root.path, 'cash-lens-v2'));
      await initialize(original);
      final backup = p.join(root.path, 'external-export.sqlite');
      await original.call<void>('export', {'destination': backup});
      final backupBytes = File(backup).readAsBytesSync();
      File(original.archivePath).writeAsStringSync('archived content');
      final catalog = WorkspaceCatalog(root.path);
      var state = await catalog.load();
      final name = state.active.name;
      await expectLater(
          catalog.purgeFromTrash(state.activeId), throwsStateError);
      await expectLater(catalog.purgeFromTrash('../outside'), throwsStateError);
      expect(original.exists, isTrue);

      state = await catalog.create('Sibling');
      final siblingId = state.activeId;
      final sibling = WorkspaceRepository(state.active.directory);
      await initialize(sibling);
      final siblingBytes = File(sibling.ledgerPath).readAsBytesSync();
      await expectLater(catalog.purgeFromTrash(siblingId), throwsStateError);
      state = await catalog.moveToTrash(WorkspaceCatalog.defaultId);
      expect(state.trashedEntries.single.id, WorkspaceCatalog.defaultId);
      state = await catalog.purgeFromTrash(WorkspaceCatalog.defaultId);
      expect(state.activeId, siblingId);
      expect(state.trashedEntries, isEmpty);
      expect(Directory(original.directory).existsSync(), isFalse);
      expect(File(original.archivePath).existsSync(), isFalse);
      expect(File(backup).readAsBytesSync(), backupBytes);
      expect(File(sibling.ledgerPath).readAsBytesSync(), siblingBytes);
      expect((await WorkspaceCatalog(root.path).load()).entries.single.id,
          siblingId);
      await expectLater(catalog.restoreFromTrash(WorkspaceCatalog.defaultId),
          throwsStateError);
      state = await catalog.create(name);
      expect(state.active.name, name);
      expect(state.activeId, isNot(WorkspaceCatalog.defaultId));
      expect(state.active.directory, isNot(original.directory));
      expect(state.active.initialized, isFalse);
    } finally {
      root.deleteSync(recursive: true);
    }
  });

  test(
      'purge refuses workspace, nested and managed-parent symlinks and never erases target',
      () async {
    final root = Directory.systemTemp.createTempSync('cashlens-purge-safety-');
    try {
      final external = Directory(p.join(root.path, 'outside'))..createSync();
      final externalFile = File(p.join(external.path, 'keep'))
        ..writeAsStringSync('keep');
      final catalog = WorkspaceCatalog(root.path);
      var state = await catalog.create('Linked');
      final entry = state.active;
      state = await catalog.moveToTrash(entry.id);
      final parent = Directory(p.dirname(entry.directory))
        ..createSync(recursive: true);
      final link = Link(entry.directory)..createSync(external.path);
      await expectLater(catalog.purgeFromTrash(entry.id), throwsStateError);
      expect(link.existsSync(), isTrue);
      expect(externalFile.readAsStringSync(), 'keep');
      expect(
          (await catalog.load()).trashedEntries.single.purgePending, isFalse);

      link.deleteSync();
      final dir = Directory(entry.directory)..createSync();
      final nested = Link(p.join(dir.path, 'nested'))
        ..createSync(externalFile.path);
      await expectLater(catalog.purgeFromTrash(entry.id), throwsStateError);
      expect(nested.existsSync(), isTrue);
      expect(externalFile.readAsStringSync(), 'keep');
      nested.deleteSync();
      dir.deleteSync();

      parent.deleteSync();
      final parentLink = Link(parent.path)..createSync(external.path);
      final unexpected = Directory(p.join(external.path, entry.id))
        ..createSync();
      final protectedFile = File(p.join(unexpected.path, 'ledger.sqlite'))
        ..writeAsStringSync('external');
      await expectLater(catalog.purgeFromTrash(entry.id), throwsStateError);
      expect(protectedFile.readAsStringSync(), 'external');
      expect(parentLink.existsSync(), isTrue);
      expect((await catalog.load()).trashedEntries.single.id, entry.id);
      parentLink.deleteSync();
    } finally {
      root.deleteSync(recursive: true);
    }
  },
      skip: Platform.isWindows
          ? 'Creating symbolic links may require Windows developer mode'
          : false);

  test(
      'v2 migration and interrupted quarantine distinguish recoverable preparation from irreversible cleanup',
      () async {
    final root = Directory.systemTemp.createTempSync('cashlens-purge-crash-');
    try {
      final original = WorkspaceRepository(p.join(root.path, 'cash-lens-v2'));
      await initialize(original);
      final bytes = File(original.ledgerPath).readAsBytesSync();
      const activeId = 'abababababababababababababababab';
      final dbPath = p.join(root.path, 'cash-lens-v2-catalog.sqlite');
      final v2 = sqlite.sqlite3.open(dbPath);
      try {
        v2.execute(
            'CREATE TABLE book(id TEXT PRIMARY KEY NOT NULL,name TEXT NOT NULL COLLATE NOCASE UNIQUE,deleted_at INTEGER CHECK(deleted_at IS NULL OR deleted_at>=0))');
        v2.execute(
            'CREATE TABLE selected(id INTEGER PRIMARY KEY CHECK(id=1),book_id TEXT NOT NULL REFERENCES book(id))');
        v2.execute('INSERT INTO book(id,name,deleted_at) VALUES(?,?,?)',
            [WorkspaceCatalog.defaultId, 'Personal', 1]);
        v2.execute('INSERT INTO book(id,name) VALUES(?,?)', [activeId, 'Live']);
        v2.execute('INSERT INTO selected(id,book_id) VALUES(1,?)', [activeId]);
        v2.execute('PRAGMA application_id=1129072179');
        v2.execute('PRAGMA user_version=2');
      } finally {
        v2.dispose();
      }

      final catalog = WorkspaceCatalog(root.path);
      var state = await catalog.load();
      expect(state.activeId, activeId);
      expect(state.trashedEntries.single.purgePending, isFalse);
      void marker(String id, String token, int phase) {
        final db = sqlite.sqlite3.open(dbPath);
        try {
          expect(db.select('PRAGMA user_version').single.values.single, 3);
          db.execute('UPDATE book SET purge_token=?,purge_phase=? WHERE id=?',
              [token, phase, id]);
        } finally {
          db.dispose();
        }
      }

      // Simulate a crash immediately after rename, before irreversible phase.
      const token0 = '10101010101010101010101010101010';
      final q0 = p.join(root.path, '.cash-lens-purge-$token0');
      marker(WorkspaceCatalog.defaultId, token0, 0);
      Directory(original.directory).renameSync(q0);
      state = await catalog.load();
      expect(state.trashedEntries.single.purgePending, isTrue);
      expect(state.trashedEntries.single.purgeStarted, isFalse);
      state = await catalog.restoreFromTrash(WorkspaceCatalog.defaultId);
      expect(state.activeId, activeId);
      expect(File(original.ledgerPath).readAsBytesSync(), bytes);
      expect(Directory(q0).existsSync(), isFalse);

      // Simulate durable phase 1 after rename, when some files could already
      // have been removed. No partial ledger may be offered for restoration.
      state = await catalog.moveToTrash(WorkspaceCatalog.defaultId);
      const token1 = '20202020202020202020202020202020';
      final q1 = p.join(root.path, '.cash-lens-purge-$token1');
      marker(WorkspaceCatalog.defaultId, token1, 1);
      Directory(original.directory).renameSync(q1);
      state = await catalog.load();
      expect(state.trashedEntries.single.purgeStarted, isTrue);
      await expectLater(catalog.restoreFromTrash(WorkspaceCatalog.defaultId),
          throwsStateError);

      // Unexpected recreation of the original path must not be deleted.
      final unexpected = Directory(original.directory)..createSync();
      final sentinel = File(p.join(unexpected.path, 'new-file'))
        ..writeAsStringSync('new');
      await expectLater(
          catalog.purgeFromTrash(WorkspaceCatalog.defaultId), throwsStateError);
      expect(sentinel.readAsStringSync(), 'new');
      expect(Directory(q1).existsSync(), isTrue);
      unexpected.deleteSync(recursive: true);
      state = await catalog.purgeFromTrash(WorkspaceCatalog.defaultId);
      expect(state.activeId, activeId);
      expect(state.trashedEntries, isEmpty);
      expect(Directory(q1).existsSync(), isFalse);

      // If cleanup finished but metadata commit did not, retry releases the
      // name without touching any other directory.
      state = await catalog.create('Blank');
      final blank = state.active;
      state = await catalog.moveToTrash(blank.id);
      marker(blank.id, '30303030303030303030303030303030', 1);
      state = await catalog.purgeFromTrash(blank.id);
      expect(state.activeId, activeId);
      expect(state.trashedEntries, isEmpty);
      expect(state.entries.single.id, activeId);
    } finally {
      root.deleteSync(recursive: true);
    }
  });
}
