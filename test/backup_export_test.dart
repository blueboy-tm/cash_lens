import 'dart:io';

import 'package:cash_lens/logic/backup/backup_export.dart';
import 'package:cash_lens/logic/backup/backup_restore.dart';
import 'package:cash_lens/logic/constants/database/database.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqlite3/sqlite3.dart' as sqlite;

import 'support/test_database.dart';

void main() {
  setUpAll(configureTestSqlite);
  late Directory fixture;
  late File live;
  late Database db;
  late int account;
  setUp(() async {
    fixture = await Directory.systemTemp.createTemp('cash-lens-export-test-');
    live = File(p.join(fixture.path, 'live.sqlite'));
    db = Database.withExecutor(NativeDatabase.createInBackground(live,
        isolateSetup: configureTestSqlite));
    await db.customStatement('PRAGMA journal_mode=WAL');
    account = await db.addAccount(title: 'Fixture account', description: '');
    await db.addTransaction(
      title: 'Fixture income',
      account: account,
      amount: 123.45,
      description: '',
    );
  });
  tearDown(() async {
    await db.close();
    await fixture.delete(recursive: true);
  });

  test('export is a standalone restorable snapshot of the live WAL database',
      () async {
    final backup = File(p.join(fixture.path, 'backup with spaces.sqlite'));
    await BackupExport.save(db,
        destination: backup.path, activePath: live.path);
    final exported =
        sqlite.sqlite3.open(backup.path, mode: sqlite.OpenMode.readOnly);
    try {
      expect(
          exported.select('PRAGMA integrity_check').single.values.single, 'ok');
      expect(exported.select('PRAGMA user_version').single.values.single, 1);
      expect(
          exported.select('SELECT amount FROM txn').single['amount'], 123.45);
    } finally {
      exported.dispose();
    }
    final restored = createTestDatabase();
    try {
      await BackupRestore.restore(restored, backup.path);
      expect(await restored.transactionSum(account: account), 123.45);
      expect(await db.transactionSum(account: account), 123.45);
    } finally {
      await restored.close();
    }
    expect(fixture.listSync().whereType<Directory>(), isEmpty);
  });

  test('export refuses to overwrite live database or its sidecars', () async {
    for (final suffix in ['', '-wal', '-shm', '-journal']) {
      await expectLater(
        BackupExport.save(db,
            destination: live.path + suffix, activePath: live.path),
        throwsA(isA<FileSystemException>()),
      );
    }
    expect(await db.transactionSum(account: account), 123.45);
  });

  test('cannot overwrite another book or an existing backup', () async {
    final managed = Directory(p.join(fixture.path, 'cash-lens-v2'))
      ..createSync();
    final futureBook = p.join(managed.path, 'ledger.sqlite');
    await expectLater(
        BackupExport.save(db, destination: futureBook, activePath: live.path),
        throwsA(isA<FileSystemException>()));
    expect(File(futureBook).existsSync(), false);
    final prior = File(p.join(fixture.path, 'previous.sqlite'))
      ..writeAsStringSync('keep');
    await expectLater(
        BackupExport.save(db, destination: prior.path, activePath: live.path),
        throwsA(isA<FileSystemException>()));
    expect(prior.readAsStringSync(), 'keep');
    final catalog = p.join(fixture.path, 'cash-lens-v2-catalog.sqlite');
    await expectLater(
        BackupExport.save(db, destination: catalog, activePath: live.path),
        throwsA(isA<FileSystemException>()));
  });

  test('invalid destination cannot damage live data', () async {
    await expectLater(
      BackupExport.save(db,
          destination: p.join(fixture.path, 'missing', 'backup.sqlite'),
          activePath: live.path),
      throwsA(isA<FileSystemException>()),
    );
    expect(await db.transactionSum(account: account), 123.45);
  });
}
