import 'dart:io';

import 'package:cash_lens/logic/financial_core/ledger.dart';
import 'package:cash_lens/logic/financial_core/workspace_backup.dart';
import 'package:cash_lens/logic/financial_core/workspace_repository.dart';
import 'package:cash_lens/presentation/financial_core/workspace_app.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqlite3/sqlite3.dart' as sqlite;

import '../support/test_database.dart';

void main() {
  configureTestSqlite();

  test(
      'prior-schema migration and backup preserve financial records and metadata',
      () {
    final dir = Directory.systemTemp.createTempSync('metadata-');
    try {
      final source = p.join(dir.path, 'prior.sqlite');
      var ledger = FinancialLedger.open(source);
      ledger.addCurrency(CurrencySpec(code: 'TRY', name: 'Lira', exponent: 2));
      final bank = AccountPosition(
          ledger.createAccount('Bank', AccountKind.owned), 'TRY');
      final category = ledger.createCategory('Salary');
      final date = DateTime.utc(2026, 1, 1);
      final op = ledger.income(
          requestId: 'income',
          position: bank,
          amount: 10000,
          date: date,
          label: 'Original',
          category: category);
      ledger.close();

      final old = sqlite.sqlite3.open(source);
      old.execute('DROP TABLE operation_description');
      old.execute('PRAGMA user_version=1');
      final beforePosting = old.select('SELECT * FROM posting').rows;
      final operationCount =
          old.select('SELECT COUNT(*) AS n FROM operation').single['n'];
      old.dispose();
      final original = File(source).readAsBytesSync();
      final oldBackup = p.join(dir.path, 'old-import');
      WorkspaceBackup.restoreFresh(source, oldBackup);
      expect(File(source).readAsBytesSync(), original);
      final restoredOld =
          FinancialLedger.open(p.join(oldBackup, 'ledger.sqlite'));
      restoredOld.verifyBackupSchema();
      restoredOld.verifyIntegrity();
      expect(restoredOld.operationDetails(op).label, 'Original');
      restoredOld.close();
      ledger = FinancialLedger.open(source);
      ledger.verifyBackupSchema();
      ledger.editOperationMetadata(op,
          title: 'Updated', description: 'A separate note');
      expect(ledger.operationDetails(op).description, 'A separate note');
      expect(ledger.operationDetails(op).label, 'Updated');
      expect(ledger.operationDetails(op).date, date);
      expect(ledger.operationDetails(op).categoryId, category);
      expect(ledger.balance(bank), 10000);
      expect(ledger.report('TRY').realizedNet, 10000);
      expect(ledger.accountStatementPage(bank).rows.single.label, 'Updated');
      ledger.verifyIntegrity();
      ledger.close();
      final newBackup = p.join(dir.path, 'backup.sqlite');
      WorkspaceBackup.export(source, newBackup);
      final target = p.join(dir.path, 'new-import');
      WorkspaceBackup.restoreFresh(newBackup, target);
      final restored = FinancialLedger.open(p.join(target, 'ledger.sqlite'));
      restored.verifyBackupSchema();
      restored.verifyIntegrity();
      expect(restored.operationDetails(op).description, 'A separate note');
      restored.editOperationMetadata(op, title: '', description: '');
      expect(restored.operationDetails(op).description, '');
      restored.close();
      final check = sqlite.sqlite3.open(source);
      expect(check.select('SELECT * FROM posting').rows, beforePosting);
      expect(check.select('SELECT COUNT(*) AS n FROM operation').single['n'],
          operationCount);
      check.dispose();
    } finally {
      dir.deleteSync(recursive: true);
    }
  });

  test('tampered old schema rejected without partial migration', () {
    final dir = Directory.systemTemp.createTempSync('metadata-tamper-');
    try {
      final path = p.join(dir.path, 'ledger.sqlite');
      FinancialLedger.open(path).close();
      final db = sqlite.sqlite3.open(path);
      db.execute('DROP TABLE operation_description');
      db.execute('PRAGMA user_version=1');
      db.execute('CREATE TABLE injected (v TEXT)');
      db.dispose();
      final before = File(path).readAsBytesSync();
      expect(() => FinancialLedger.open(path), throwsFormatException);
      expect(File(path).readAsBytesSync(), before);
      expect(
          () => WorkspaceBackup.restoreFresh(path, p.join(dir.path, 'restore')),
          throwsFormatException);
      expect(File(path).readAsBytesSync(), before);
    } finally {
      dir.deleteSync(recursive: true);
    }
  });

  testWidgets('transaction details edit text only and reload the statement',
      (tester) async {
    final dir = Directory.systemTemp.createTempSync('metadata-ui-');
    final repo = WorkspaceRepository(p.join(dir.path, 'book'));
    late int op;
    Future<void> waitFor(Finder finder) async {
      for (var i = 0; i < 180; i++) {
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 20)));
        await tester.pump(const Duration(milliseconds: 30));
        if (finder.evaluate().isNotEmpty) return;
      }
      expect(finder, findsWidgets);
    }

    try {
      await tester.runAsync(() async {
        await repo.call<void>('initialize',
            {'currency': CurrencySpec(code: 'TRY', name: 'Lira', exponent: 0)});
        final account = await repo.call<int>('account', {
          'name': 'Bank fixture',
          'kind': AccountKind.owned,
          'currency': 'TRY'
        });
        op = await repo.call<int>('income', {
          'requestId': 'original',
          'account': account,
          'currency': 'TRY',
          'amount': '100',
          'label': 'Original title'
        });
      });
      await tester.pumpWidget(LedgerWorkspaceApp(repository: repo));
      await waitFor(find.text('حساب‌ها'));
      await tester.tap(find.text('حساب‌ها'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Bank fixture'));
      await waitFor(find.text('Original title'));
      await tester.tap(find.text('Original title'));
      final edit = find.byTooltip('ویرایش عنوان و توضیح');
      await waitFor(edit);
      await tester.pumpAndSettle();
      await tester.tap(edit);
      await tester.pumpAndSettle();
      await tester.enterText(
          find.byKey(const ValueKey('metadata-title')), 'New title');
      await tester.enterText(
          find.byKey(const ValueKey('metadata-description')), 'New note');
      await tester.tap(find.widgetWithText(FilledButton, 'ثبت'));
      await waitFor(find.widgetWithText(ListTile, 'New title'));
      await tester.pumpAndSettle();
      final details = await tester.runAsync(
          () => repo.call<OperationDetails>('details', {'operation': op}));
      expect(details!.description, 'New note');
      expect(details.label, 'New title');
      expect(details.postings.where((row) => row.account != null).single.amount,
          100);
      await tester.tap(find.text('New title'));
      await waitFor(find.text('New note'));
      expect(tester.takeException(), isNull);
    } finally {
      await tester.pumpWidget(const SizedBox());
      await tester.runAsync(() async => dir.deleteSync(recursive: true));
    }
  });
}
