import 'package:cash_lens/logic/financial_core/ledger.dart';
import 'package:flutter_test/flutter_test.dart';
import '../support/test_database.dart';

void main() {
  configureTestSqlite();
  test(
      'exact flow analytics reconciles categories, reversal, fee and previous month',
      () {
    final l = FinancialLedger.memory();
    try {
      l.addCurrency(CurrencySpec(code: 'X', name: 'Fixture X', exponent: 2));
      l.addCurrency(CurrencySpec(code: 'Y', name: 'Fixture Y', exponent: 0));
      final bank =
          AccountPosition(l.createAccount('Bank', AccountKind.owned), 'X');
      final cash =
          AccountPosition(l.createAccount('Cash', AccountKind.owned), 'X');
      final customer = AccountPosition(
          l.createAccount('Person', AccountKind.counterparty), 'X');
      final holding = AccountPosition(
          l.createAccount('Exchange', AccountKind.counterparty), 'Y');
      final business = l.createCategory('Business');
      final personal = l.createCategory('Personal');
      final dec = DateTime(2025, 12, 10);
      DateTime jan(int day) => DateTime(2026, 1, day, 12);
      l.openPosition(requestId: 'o', position: bank, amount: 100000, date: dec);
      l.income(
          requestId: 'prev',
          position: bank,
          amount: 5000,
          date: dec,
          category: personal);
      l.income(
          requestId: 'i',
          position: bank,
          amount: 10000,
          date: jan(1),
          category: personal);
      final exp = l.expense(
          requestId: 'expense',
          position: bank,
          amount: 2000,
          date: jan(2),
          category: personal);
      l.reverseOperation(requestId: 'rev', original: exp, date: jan(3));
      l.expense(
          requestId: 'expense2',
          position: bank,
          amount: 3000,
          date: jan(4),
          category: personal);
      l.transfer(
          requestId: 't', from: bank, to: cash, amount: 1000, date: jan(5));
      l.purchase(
          requestId: 'p',
          funding: bank,
          totalCost: 4000,
          shares: [
            PurchaseShare(counterparty: customer, cost: 4000, charge: 5000)
          ],
          date: jan(6),
          category: business);
      l.transfer(
          requestId: 'settle',
          from: customer,
          to: bank,
          amount: 5000,
          date: jan(7));
      l.exchange(
          requestId: 'x1',
          from: bank,
          to: holding,
          sourceMinor: 10000,
          destinationMinor: 600000,
          date: jan(8),
          category: business);
      l.exchange(
          requestId: 'x2',
          from: holding,
          to: bank,
          sourceMinor: 600000,
          destinationMinor: 10500,
          date: jan(9),
          category: business,
          fee: ExchangeFee(bank, 200));
      // Unrelated foreign money must not enter selected-currency reports.
      final foreign =
          AccountPosition(l.createAccount('Foreign', AccountKind.owned), 'Y');
      l.income(
          requestId: 'foreign',
          position: foreign,
          amount: 999999,
          date: jan(10));
      final from = DateTime(2026, 1, 1), to = DateTime(2026, 2, 1);
      LedgerAnalytics report({int? category}) => l.analytics('X',
          from: from,
          toExclusive: to,
          previousFrom: DateTime(2025, 12, 1),
          previousToExclusive: from,
          category: category);
      final all = report();
      expect(all.grouping, ReportGrouping.day);
      expect(all.buckets.length, 31);
      expect(all.report.income, 10000);
      expect(all.report.expense, 3000);
      expect(all.report.realizedMargin, 1000);
      expect(all.report.realizedFx, 300);
      expect(all.report.fxFees, 200);
      expect(all.report.realizedEarnings, 11300);
      expect(all.report.realizedNet, 8300);
      expect(all.previousReport.income, 5000);
      expect(all.buckets[1].flow.expense, 2000);
      expect(all.buckets[2].flow.expense, -2000);
      expect(MinorUnits.sum(all.categoryFlows.map((c) => c.flow.net)), 8300);
      expect(report(category: business).report.realizedNet, 1300);
      expect(report(category: personal).report.realizedNet, 7000);
      final yearly = l.analytics('X',
          from: DateTime(2026),
          toExclusive: DateTime(2027),
          previousFrom: DateTime(2025),
          previousToExclusive: DateTime(2026));
      expect(yearly.grouping, ReportGrouping.month);
      expect(yearly.buckets.length, 12);
      expect(yearly.buckets.first.flow.net, 8300);
      l.verifyIntegrity();
    } finally {
      l.close();
    }
  });
}
