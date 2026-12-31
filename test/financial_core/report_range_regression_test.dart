import 'package:cash_lens/logic/financial_core/ledger.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/test_database.dart';

void main() {
  configureTestSqlite();

  late FinancialLedger ledger;
  late AccountPosition bank;
  final first = DateTime(2025, 1, 1, 12);
  final second = DateTime(2025, 2, 1, 12);
  final jan = DateTime(2025, 1, 1);
  final feb = DateTime(2025, 2, 1);
  final mar = DateTime(2025, 3, 1);
  final apr = DateTime(2025, 4, 1);

  void openLedger() {
    ledger = FinancialLedger.memory();
    ledger.addCurrency(CurrencySpec(code: 'X', name: 'Fixture', exponent: 0));
    bank =
        AccountPosition(ledger.createAccount('Bank', AccountKind.owned), 'X');
  }

  void populateOverflow({int? category, bool offsetOtherCategory = false}) {
    final expense = ledger.expense(
        requestId: 'expense',
        position: bank,
        amount: 1,
        date: first,
        category: category);
    ledger.reverseOperation(
        requestId: 'reversal', original: expense, date: second);
    if (offsetOtherCategory) {
      final otherCategory = ledger.createCategory('Other');
      ledger.expense(
          requestId: 'offset',
          position: bank,
          amount: 1,
          date: second,
          category: otherCategory);
    }
    ledger.income(
        requestId: 'income',
        position: bank,
        amount: MinorUnits.max,
        date: second,
        category: category);
    ledger.verifyIntegrity();
  }

  test('analytics rejects selected and previous report derived net overflow',
      () {
    openLedger();
    try {
      populateOverflow();
      expect(ledger.positions()['X']!.owned, MinorUnits.max);
      // All stored amounts and the individual selected-flow totals are valid.
      final selected = ledger.report('X', from: feb, toExclusive: mar);
      expect(selected.income, MinorUnits.max);
      expect(selected.expense, -1);
      expect(() => selected.realizedNet, throwsRangeError);
      expect(
          () => ledger.analytics('X',
              from: feb,
              toExclusive: mar,
              previousFrom: jan,
              previousToExclusive: feb),
          throwsRangeError);
      expect(
          () => ledger.analytics('X',
              from: mar,
              toExclusive: apr,
              previousFrom: feb,
              previousToExclusive: mar),
          throwsRangeError);
      final valid = ledger.analytics('X',
          from: apr,
          toExclusive: DateTime(2025, 5, 1),
          previousFrom: mar,
          previousToExclusive: apr);
      expect(valid.report.realizedNet, 0);
      expect(valid.positions!.net, MinorUnits.max);
    } finally {
      ledger.close();
    }
  });

  test(
      'analytics rejects a derived bucket overflow despite valid selected total',
      () {
    openLedger();
    try {
      populateOverflow();
      final selected = ledger.report('X', from: jan, toExclusive: mar);
      expect(selected.realizedNet, MinorUnits.max);
      expect(
          () => ledger.analytics('X',
              from: jan,
              toExclusive: mar,
              previousFrom: DateTime(2024, 11, 1),
              previousToExclusive: jan),
          throwsRangeError);
    } finally {
      ledger.close();
    }
  });

  test('analytics rejects category derived net overflow while total is valid',
      () {
    openLedger();
    try {
      final category = ledger.createCategory('Overflow');
      populateOverflow(category: category, offsetOtherCategory: true);
      final selected = ledger.report('X', from: feb, toExclusive: mar);
      expect(selected.realizedNet, MinorUnits.max);
      expect(
          () => ledger
              .report('X', from: feb, toExclusive: mar, category: category)
              .realizedNet,
          throwsRangeError);
      expect(
          () => ledger.analytics('X',
              from: feb,
              toExclusive: mar,
              previousFrom: jan,
              previousToExclusive: feb),
          throwsRangeError);
    } finally {
      ledger.close();
    }
  });

  test('position overflow is rejected on write; valid report remains readable',
      () {
    openLedger();
    try {
      final debtor = AccountPosition(
          ledger.createAccount('Debtor', AccountKind.counterparty), 'X');
      ledger.openPosition(
          requestId: 'bank',
          position: bank,
          amount: MinorUnits.max,
          date: first);
      expect(
          () => ledger.openPosition(
              requestId: 'debtor', position: debtor, amount: 1, date: first),
          throwsRangeError);
      ledger.verifyIntegrity();
      final position = ledger.positions()['X']!;
      expect(position.owned, MinorUnits.max);
      expect(position.receivable, 0);
      final report = ledger.analytics('X',
          from: feb,
          toExclusive: mar,
          previousFrom: jan,
          previousToExclusive: feb);
      expect(report.positions!.net, MinorUnits.max);
    } finally {
      ledger.close();
    }
  });
}
