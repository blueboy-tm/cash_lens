import 'package:cash_lens/logic/financial_core/ledger.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/test_database.dart';

void main() {
  setUpAll(configureTestSqlite);

  test('large paged statements match exact history, including backdated search',
      () {
    final ledger = FinancialLedger.memory();
    try {
      ledger.addCurrency(CurrencySpec(code: 'TRY', name: 'Lira', exponent: 2));
      final bank = AccountPosition(
          ledger.createAccount('Bank', AccountKind.owned), 'TRY');
      final unrelated = AccountPosition(
          ledger.createAccount('Other', AccountKind.owned), 'TRY');
      final day = DateTime.utc(2024);
      for (var i = 0; i < 1250; i++) {
        ledger.income(
            requestId: 'receipt-$i',
            position: bank,
            amount: i + 1,
            date: day.add(Duration(days: i % 30)),
            label: i % 3 == 0 ? 'Ödeme' : 'Other receipt');
      }
      ledger.income(
          requestId: 'unrelated',
          position: unrelated,
          amount: 10,
          date: day,
          label: 'Ödeme');
      final full = ledger.accountStatement(bank);
      expect(full.length, 1250);
      for (final search in [false, true]) {
        bool matches(String kind, String label) =>
            label.toLowerCase().contains('ödeme');
        final expected = search
            ? full.where((r) => matches(r.kind, r.label)).toList()
            : full;
        final pages = (expected.length + 49) ~/ 50;
        for (final requested in [-1, 1, 2, pages, pages + 1]) {
          final actual = ledger.accountStatementPage(bank,
              page: requested, matches: search ? matches : null);
          final page = requested.clamp(1, pages);
          final slice = expected.skip((page - 1) * 50).take(50);
          expect(actual.count, expected.length);
          expect(actual.pages, pages);
          expect(actual.page, page);
          expect(
              actual.rows.map((r) =>
                  (r.operationId, r.amount, r.balanceAfter, r.date, r.label)),
              slice.map((r) =>
                  (r.operationId, r.amount, r.balanceAfter, r.date, r.label)));
        }
      }
      final empty =
          ledger.accountStatementPage(bank, page: 9, matches: (_, __) => false);
      expect((empty.count, empty.page, empty.pages), (0, 1, 1));
      expect(empty.rows, isEmpty);
      ledger.verifyIntegrity();
    } finally {
      ledger.close();
    }
  });
}
