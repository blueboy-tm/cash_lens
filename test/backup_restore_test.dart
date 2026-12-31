import 'dart:io';

import 'package:cash_lens/logic/backup/backup_restore.dart';
import 'package:cash_lens/logic/constants/database/database.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart' as sqlite;

import 'support/test_database.dart';

void main() {
  setUpAll(configureTestSqlite);
  late Directory fixture;
  late Database target;
  late int existing;
  final date = DateTime(2025, 12, 1, 12);

  setUp(() async {
    fixture = await Directory.systemTemp.createTemp('cash-lens-backup-test-');
    target = createTestDatabase();
    existing = await target.addAccount(
      title: 'Existing account',
      description: '',
    );
    await target.addTransaction(
      title: 'Existing entry',
      account: existing,
      amount: 99,
      description: 'Keep on failure',
      date: date,
    );
  });
  tearDown(() async {
    await target.close();
    await fixture.delete(recursive: true);
  });

  Future<File> createBackup({bool empty = false, int? count}) async {
    final file = File('${fixture.path}/backup.sqlite');
    final source = Database.withExecutor(NativeDatabase(file));
    try {
      // Opening the database creates the exact production schema.
      await source.accountList('');
      if (!empty) {
        final first = await source.addAccount(
          title: 'Archived bank',
          description: 'Synthetic',
          personal: true,
          createdDate: date,
        );
        final second = await source.addAccount(
          title: 'Archived cash',
          description: 'Synthetic',
          createdDate: date,
        );
        final deleted = await source.addAccount(
          title: 'Deleted account',
          description: '',
        );
        await source.deleteAccount(deleted);
        if (count != null) {
          await source.batch((batch) {
            for (var i = 0; i < count; i++) {
              batch.customStatement(
                'INSERT INTO txn(title, account, amount, balance, description, date) VALUES (?, ?, ?, ?, ?, ?)',
                [
                  'Bulk fixture',
                  first,
                  1.5,
                  i * 1.5,
                  '',
                  date.millisecondsSinceEpoch ~/ 1000,
                ],
              );
            }
          });
        } else {
          await source.addTransaction(
            title: 'Archived income',
            account: first,
            amount: 123.5,
            description: 'Metadata',
            date: date,
          );
          await source.addTransaction(
            title: 'Archived cost',
            account: second,
            amount: -9.25,
            description: 'Metadata',
            date: date,
          );
          final stale = await source.addTransaction(
            title: 'Deleted item',
            account: first,
            amount: 1,
            description: '',
            date: date,
          );
          await source.deleteTransaction(stale);
        }
      }
    } finally {
      await source.close();
    }
    return file;
  }

  Future<void> expectExisting() async {
    final accounts = await target.select(target.account).get();
    final rows = await target.select(target.txn).get();
    expect(accounts.single.title, 'Existing account');
    expect(rows.single.title, 'Existing entry');
    expect(await target.transactionSum(account: existing), 99);
  }

  test('invalid backup leaves current records intact', () async {
    final file = await File('${fixture.path}/invalid.sqlite')
        .writeAsString('NOT A DATABASE');
    final original = await file.readAsBytes();
    await expectLater(
      BackupRestore.restore(target, file.path),
      throwsA(anything),
    );
    await expectExisting();
    expect(await file.readAsBytes(), original);
  });

  test('valid SQLite database with unrelated tables is rejected', () async {
    final file = File('${fixture.path}/unrelated.sqlite');
    final raw = sqlite.sqlite3.open(file.path);
    raw.execute('PRAGMA user_version=1');
    raw.execute('CREATE TABLE unrelated(id INTEGER PRIMARY KEY)');
    raw.dispose();
    await expectLater(
      BackupRestore.restore(target, file.path),
      throwsA(isA<FormatException>()),
    );
    await expectExisting();
  });

  test('incompatible schema version is rejected', () async {
    final file = await createBackup();
    final raw = sqlite.sqlite3.open(file.path);
    raw.execute('PRAGMA user_version=2');
    raw.dispose();
    await expectLater(
      BackupRestore.restore(target, file.path),
      throwsA(isA<FormatException>()),
    );
    await expectExisting();
  });

  test(
    'orphaned transactions are rejected before changing current data',
    () async {
      final file = await createBackup();
      final raw = sqlite.sqlite3.open(file.path);
      raw.execute('PRAGMA foreign_keys=OFF');
      raw.execute('UPDATE txn SET account=99999 WHERE id=1');
      raw.dispose();
      await expectLater(
        BackupRestore.restore(target, file.path),
        throwsA(isA<FormatException>()),
      );
      await expectExisting();
    },
  );

  test('valid backup restores exact rows, IDs, sequences and amounts without modifying source', () async {
    final file = await createBackup();
    final original = await file.readAsBytes();
    await BackupRestore.restore(target, file.path);
    await BackupRestore.restore(
      target,
      file.path,
    ); // Repeated restore does not duplicate rows.
    final accounts = await target.select(target.account).get();
    final txns = await target.select(target.txn).get();
    expect(accounts.map((a) => a.id), [1, 2]);
    expect(accounts.map((a) => a.title), ['Archived bank', 'Archived cash']);
    expect(accounts.first.createdDate, date);
    expect(accounts.first.personal, true);
    expect(txns.map((t) => t.id), [1, 2]);
    expect(txns.map((t) => t.amount), [123.5, -9.25]);
    expect(txns.first.date, date);
    expect(txns.first.description, 'Metadata');
    expect(await target.transactionSum(account: 1), 123.5);
    expect(await target.transactionSum(account: 2), -9.25);
    expect(await file.readAsBytes(), original);
    expect(await target.addAccount(title: 'Next account', description: ''), 4);
    expect(
      await target.addTransaction(
        title: 'Next entry',
        account: 1,
        amount: 2,
        description: '',
        date: date,
      ),
      4,
    );
  });

  test('failure during restore rolls back deletes and inserts', () async {
    final file = await createBackup();
    await target.customStatement(
      "CREATE TRIGGER block_restore BEFORE INSERT ON txn WHEN NEW.title = 'Archived cost' BEGIN SELECT RAISE(ABORT, 'test failure'); END",
    );
    await expectLater(
      BackupRestore.restore(target, file.path),
      throwsA(anything),
    );
    await expectExisting();
    expect(await target.addAccount(title: 'Next account', description: ''), 2);
    await target.customStatement('DROP TRIGGER block_restore');
    await BackupRestore.restore(target, file.path);
    expect(await target.select(target.txn).get(), hasLength(2));
  });

  test(
    'large backup copies multiple bounded batches without duplication',
    () async {
      final file = await createBackup(count: 1003);
      await BackupRestore.restore(target, file.path);
      expect(await target.transactionCount(search: ''), 1003);
      expect(await target.transactionSum(account: 1), 1504.5);
    },
  );

  test(
    'valid empty backup replaces existing records with an empty database',
    () async {
      final file = await createBackup(empty: true);
      await BackupRestore.restore(target, file.path);
      expect(await target.select(target.account).get(), isEmpty);
      expect(await target.select(target.txn).get(), isEmpty);
    },
  );

  test(
    'restores a file-backed background database and persists after reopen',
    () async {
      final file = await createBackup();
      final liveFile = File('${fixture.path}/live.sqlite');
      Database openLive() => Database.withExecutor(
        NativeDatabase.createInBackground(
          liveFile,
          isolateSetup: configureTestSqlite,
        ),
      );
      var live = openLive();
      try {
        await live.addAccount(title: 'Old account', description: '');
        await BackupRestore.restore(live, file.path);
        expect(await live.transactionSum(account: 1), 123.5);
        await live.close();
        live = openLive();
        expect(await live.transactionCount(search: ''), 2);
        expect(await live.transactionSum(account: 2), -9.25);
      } finally {
        await live.close();
      }
    },
  );
}
