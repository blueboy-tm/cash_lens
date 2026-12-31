import 'dart:io';

import 'package:cash_lens/logic/financial_core/ledger.dart';
import 'package:cash_lens/logic/financial_core/legacy_transition.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqlite3/sqlite3.dart' as sqlite;
import '../support/test_database.dart';

void main() {
  configureTestSqlite();
  late Directory dir;
  late String source, target;
  late List<int> original;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('ledger-transition-');
    source = p.join(dir.path, 'v1.sqlite');
    target = p.join(dir.path, 'v2');
    final db = sqlite.sqlite3.open(source);
    db.execute('PRAGMA user_version=1');
    db.execute(
        'CREATE TABLE account(id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT,title TEXT NOT NULL,description TEXT NOT NULL,created_date INTEGER NOT NULL,personal INTEGER NOT NULL)');
    db.execute(
        'CREATE TABLE txn(id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT,title TEXT NOT NULL,account INTEGER NOT NULL,amount REAL NOT NULL,balance REAL NOT NULL,description TEXT NOT NULL,date INTEGER NOT NULL)');
    db.execute(
        "INSERT INTO account VALUES(1,'Bank','',0,1),(2,'Person','',0,0)");
    db.execute(
        "INSERT INTO txn VALUES(1,'Start',1,1000,0,'',0),(2,'Paid',1,-100,1000,'',1),(3,'Advance',2,-200,0,'',2)");
    db.dispose();
    original = File(source).readAsBytesSync();
  });
  tearDown(() => dir.deleteSync(recursive: true));

  void transition(
          {String amount = '900', List<LegacyAccountSummary>? reviewed}) =>
      LegacyTransition.create(
          source: source,
          destination: target,
          reviewed: reviewed ?? LegacyTransition.inspect(source),
          currencies: [CurrencySpec(code: 'TRY', name: 'Lira', exponent: 2)],
          openings: [
            OpeningChoice(
                legacyId: 1,
                name: 'Bank',
                kind: AccountKind.owned,
                currency: 'TRY',
                amount: amount),
            const OpeningChoice(
                legacyId: 2,
                name: 'Person',
                kind: AccountKind.counterparty,
                currency: 'TRY',
                amount: '-200'),
          ],
          date: DateTime.utc(2026));

  test('keeps historical transactions and carries reviewed openings only', () {
    transition();
    expect(File(source).readAsBytesSync(), original);
    final archive = p.join(target, LegacyTransition.archiveName);
    expect(LegacyTransition.transactions(archive, 1).length, 2);
    final ledger =
        FinancialLedger.open(p.join(target, LegacyTransition.ledgerName));
    try {
      final summary = ledger.positions()['TRY']!;
      expect(summary.owned, 90000);
      expect(summary.payable, 20000);
      expect(ledger.report('TRY').income, 0);
      expect(ledger.report('TRY').expense, 0);
      expect(ledger.operationCount, 2);
      ledger.verifyIntegrity();
    } finally {
      ledger.close();
    }
  });
  test('invalid opening leaves no destination or source change', () {
    expect(() => transition(amount: '0.001'), throwsFormatException);
    expect(Directory(target).existsSync(), false);
    expect(File(source).readAsBytesSync(), original);
  });
  test('existing destination is never replaced', () {
    transition();
    final archive = File(p.join(target, LegacyTransition.archiveName));
    final contents = archive.readAsBytesSync();
    expect(transition, throwsStateError);
    expect(archive.readAsBytesSync(), contents);
  });
  test('changed reviewed snapshot is refused', () {
    final review = LegacyTransition.inspect(source);
    final db = sqlite.sqlite3.open(source);
    db.execute("INSERT INTO txn VALUES(4,'Changed',1,50,0,'',3)");
    db.dispose();
    expect(() => transition(reviewed: review), throwsStateError);
    expect(Directory(target).existsSync(), false);
  });
}
