import 'dart:io';

import 'package:cash_lens/logic/financial_core/ledger.dart';
import 'package:cash_lens/logic/financial_core/workspace_backup.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/test_database.dart';

void main() {
  configureTestSqlite();
  DateTime date(int day) => DateTime.utc(2026, 1, day);
  late Directory dir;
  late FinancialLedger ledger;
  late AccountPosition bank, customer;
  late int obligation, receipt, allocation;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('cancel-reversal-test-');
    ledger = FinancialLedger.open('${dir.path}/ledger.sqlite');
    ledger.addCurrency(CurrencySpec(code: 'X', name: 'X', exponent: 0));
    bank = ledger.position(ledger.createAccount('Bank', AccountKind.owned,
        preferredCurrency: 'X'));
    customer = ledger.position(ledger.createAccount(
        'Customer', AccountKind.counterparty,
        preferredCurrency: 'X'));
    ledger.purchase(
        requestId: 'purchase',
        funding: bank,
        totalCost: 10000,
        shares: [
          PurchaseShare(counterparty: customer, cost: 10000, charge: 12000)
        ],
        date: date(1));
    obligation = ledger.obligations(customer).single.id;
    receipt = ledger.transfer(
        requestId: 'receive',
        from: customer,
        to: bank,
        amount: 12000,
        allocations: {},
        date: date(2));
    allocation = ledger.allocateCredit(
        requestId: 'allocate',
        counterparty: customer,
        allocations: {obligation: 12000},
        date: date(3));
  });
  tearDown(() {
    ledger.close();
    dir.deleteSync(recursive: true);
  });

  for (final full in [false, true]) {
    test(
        'reject superseded allocation and funding credit after ${full ? 'full' : 'partial'} cancellation',
        () {
      ledger.cancelChargePortion(
          requestId: 'cancel',
          obligation: obligation,
          cost: full ? 10000 : 5000,
          charge: full ? 12000 : 6000,
          date: date(4));
      final margin = full ? 0 : 1000;
      final credit = full ? 12000 : 6000;
      final count = ledger.operationCount;
      final customerBalance = ledger.balance(customer);
      final bankBalance = ledger.balance(bank);
      for (final original in [allocation, receipt]) {
        expect(
            () => ledger.reverseOperation(
                requestId: 'bad-$original', original: original, date: date(5)),
            throwsStateError);
        expect(ledger.operationCount, count);
        expect(ledger.report('X').realizedMargin, margin);
        expect(ledger.availableCredit(customer), credit);
        expect(ledger.balance(customer), customerBalance);
        expect(ledger.balance(bank), bankBalance);
        ledger.verifyIntegrity();
      }
      final backupPath = '${dir.path}/backup.sqlite';
      WorkspaceBackup.export('${dir.path}/ledger.sqlite', backupPath);
      final backup = FinancialLedger.open(backupPath);
      try {
        backup.verifyIntegrity();
        expect(backup.operationCount, count);
        expect(backup.report('X').realizedMargin, margin);
        expect(backup.availableCredit(customer), credit);
      } finally {
        backup.close();
      }
    });
  }
  test('ordinary allocation correction still releases credit and margin', () {
    ledger.reverseOperation(
        requestId: 'correct', original: allocation, date: date(4));
    expect(ledger.report('X').realizedMargin, 0);
    expect(ledger.report('X').expectedMargin, 2000);
    expect(ledger.availableCredit(customer), 12000);
    ledger.verifyIntegrity();
  });
}
