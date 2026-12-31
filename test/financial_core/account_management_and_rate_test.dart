import 'package:cash_lens/logic/financial_core/ledger.dart';
import 'package:cash_lens/presentation/financial_core/ledger_amount_formatter.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import '../support/test_database.dart';

void main() {
  configureTestSqlite();
  test(
      'total realized earnings includes direct receipts and realized margins exactly once',
      () {
    const report = FinancialReport(
        income: 3000000,
        expense: 4000,
        expectedMargin: 1190,
        realizedMargin: 70000,
        realizedFx: 34746,
        unrecoveredCancelledCost: 0,
        tradeCost: 0,
        tradeCharge: 0,
        fxFees: 0);
    expect(report.realizedEarnings, 3104746);
    expect(report.realizedNet, 3100746);
  });

  test(
      'agreed cross-currency receivable is locked before split or late payment',
      () {
    final l = FinancialLedger.memory();
    try {
      final trySpec = CurrencySpec(code: 'TRY', name: 'Lira', exponent: 2);
      final irt = CurrencySpec(code: 'IRT', name: 'Toman', exponent: 0);
      l.addCurrency(trySpec);
      l.addCurrency(irt);
      final bank = l.position(l.createAccount('Bank', AccountKind.owned));
      final cash = l.position(l.createAccount('Cash', AccountKind.owned));
      final customer =
          l.position(l.createAccount('Person', AccountKind.counterparty));
      final holder = l.createAccount('Intermediary', AccountKind.counterparty,
          preferredCurrency: 'IRT');
      final hT = l.position(holder),
          hL = l.position(holder, currencyCode: 'TRY');
      l.openPosition(
          requestId: 'o',
          position: bank,
          amount: 1000000,
          date: DateTime.utc(2026));
      l.exchange(
          requestId: 'advance',
          from: customer,
          to: hT,
          sourceMinor: 1000000,
          destinationMinor: 60000000,
          date: DateTime.utc(2026, 1, 2));
      final agreed =
          ExchangeQuote('5900').destinationFor(60000000, irt, trySpec);
      l.exchange(
          requestId: 'agreement',
          from: hT,
          to: hL,
          sourceMinor: 60000000,
          destinationMinor: agreed,
          date: DateTime.utc(2026, 1, 2, 1));
      expect(l.balance(hT), 0);
      expect(l.balance(hL), 1016949);
      expect(l.balance(bank), 1000000);
      expect(l.report('TRY').realizedFx, 16949);
      l.transfer(
          requestId: 'pay-later',
          from: hL,
          to: bank,
          amount: 1000000,
          date: DateTime.utc(2026, 2, 2));
      expect(l.balance(hL), 16949);
      expect(l.balance(bank), 2000000);
      l.transfer(
          requestId: 'pay-final',
          from: hL,
          to: cash,
          amount: 16949,
          date: DateTime.utc(2026, 3, 2));
      expect(l.balance(hL), 0);
      expect(l.balance(cash), 16949);
      expect(l.balance(customer), -1000000);
      expect(l.report('TRY').realizedFx, 16949);
      l.verifyIntegrity();
    } finally {
      l.close();
    }
  });

  test('display estimate uses the latest valid direct rate, never alters debt',
      () {
    final l = FinancialLedger.memory();
    try {
      l.addCurrency(CurrencySpec(code: 'TRY', name: 'Lira', exponent: 2));
      l.addCurrency(CurrencySpec(code: 'IRT', name: 'Toman', exponent: 0));
      final holder = l.createAccount('Intermediary', AccountKind.counterparty,
          preferredCurrency: 'IRT');
      final bank = l.createAccount('Bank', AccountKind.owned);
      final h = l.position(holder), b = l.position(bank);
      l.openPosition(
          requestId: 'o',
          position: h,
          amount: 60000000,
          date: DateTime.utc(2026));
      expect(
          l
              .accounts(includeEstimates: true)
              .firstWhere((a) => a.id == holder)
              .estimates,
          isEmpty);
      final good = l.exchange(
          requestId: 'part',
          from: h,
          to: b,
          sourceMinor: 59000000,
          destinationMinor: 1000000,
          date: DateTime.utc(2026, 1, 2));
      final estimate = l
          .accounts(includeEstimates: true)
          .firstWhere((a) => a.id == holder)
          .estimates['IRT']!;
      expect(estimate.currency, 'TRY');
      expect(estimate.minor, 16949);
      expect(l.balance(h), 1000000);
      final bad = l.exchange(
          requestId: 'bad',
          from: h,
          to: b,
          sourceMinor: 2,
          destinationMinor: 10000,
          date: DateTime.utc(2026, 1, 3));
      l.reverseOperation(
          requestId: 'undo-bad', original: bad, date: DateTime.utc(2026, 1, 4));
      expect(
          l
              .accounts(includeEstimates: true)
              .firstWhere((a) => a.id == holder)
              .estimates['IRT']!
              .minor,
          16949);
      l.reverseOperation(
          requestId: 'undo-good',
          original: good,
          date: DateTime.utc(2026, 1, 5));
      expect(l.balance(h), 60000000);
      expect(
          l
              .accounts(includeEstimates: true)
              .firstWhere((a) => a.id == holder)
              .estimates,
          isEmpty);
      l.verifyIntegrity();
    } finally {
      l.close();
    }
  });

  test(
      'unused account can change type and delete; history is protected even after zero balance',
      () {
    final l = FinancialLedger.memory();
    try {
      l.addCurrency(CurrencySpec(code: 'X', name: 'Currency X', exponent: 2));
      final a = l.createAccount('Mistake', AccountKind.owned);
      l.updateAccount(a, name: 'Person', kind: AccountKind.counterparty);
      expect(l.accounts().single.kind, AccountKind.counterparty);
      l.deleteUnusedAccount(a);
      expect(l.accounts(), isEmpty);
      final b = l.createAccount('Bank', AccountKind.owned);
      final pos = l.position(b);
      l.openPosition(
          requestId: 'o', position: pos, amount: 100, date: DateTime.utc(2026));
      l.expense(
          requestId: 'e',
          position: pos,
          amount: 100,
          date: DateTime.utc(2026, 1, 2));
      expect(l.balance(pos), 0);
      expect(l.accounts().single.hasHistory, true);
      expect(() => l.deleteUnusedAccount(b), throwsStateError);
      expect(
          () => l.updateAccount(b, name: 'Bad', kind: AccountKind.counterparty),
          throwsStateError);
      l.archiveAccount(b);
      expect(l.accounts(), isEmpty);
      expect(l.accounts(includeArchived: true).single.name, 'Bank');
      l.restoreAccount(b);
      expect(l.accounts().single.hasHistory, true);
      expect(l.operationCount, 2);
      l.verifyIntegrity();
    } finally {
      l.close();
    }
  });
  test(
      'exact rate arithmetic supports both source and destination, other precisions',
      () {
    final a = CurrencySpec(code: 'TOMAN', name: 'Toman', exponent: 0);
    final b = CurrencySpec(code: 'TRY', name: 'Lira', exponent: 2);
    final quote = ExchangeQuote('5900');
    expect(quote.sourceFor(b.parse('10000'), a, b), 59000000);
    expect(quote.destinationFor(a.parse('1000000'), a, b), 16949);
    expect(quote.destinationFor(a.parse('60000000'), a, b), 1016949);
    expect(
        ExchangeQuote('0.005')
            .sourceFor(100, b, CurrencySpec(code: 'Y', name: 'Y', exponent: 2)),
        1);
    expect(() => ExchangeQuote('0'), throwsFormatException);
  });
  test('formatted typing preserves units, cursor, Persian digits and precision',
      () {
    const fmt = LedgerAmountFormatter(precision: 2, signed: true);
    TextEditingValue value(String s) => TextEditingValue(
        text: s, selection: TextSelection.collapsed(offset: s.length));
    var v = fmt.formatEditUpdate(value(''), value('۱۰۰۰۰٫۵۰'));
    expect(v.text, '10,000.50');
    expect(v.selection.baseOffset, 9);
    expect(fmt.formatEditUpdate(v, value('10,000.501')).text, '10,000.501');
    expect(fmt.errorFor('10,000.501'), isNotNull);
    expect(fmt.formatEditUpdate(value(''), value('.5')).text, '0.5');
    expect(fmt.formatEditUpdate(value(''), value('-1000')).text, '-1,000');
    const zero = LedgerAmountFormatter(precision: 0);
    expect(
        zero.formatEditUpdate(value(''), value('۶۰۰۰۰۰۰۰')).text, '60,000,000');
    expect(zero.formatEditUpdate(value(''), value('4.5')).text, '4.5');
    final point = zero.formatEditUpdate(value('4'), value('4.'));
    expect(zero.formatEditUpdate(point, value('4.5')).text, '4.5');
    expect(zero.errorFor('4.5'), isNotNull);
    expect(fmt.formatEditUpdate(value(''), value('1,5')).text, '');
    const grouped = TextEditingValue(
        text: '1,234', selection: TextSelection.collapsed(offset: 2));
    expect(
        fmt
            .formatEditUpdate(
                grouped,
                const TextEditingValue(
                    text: '1234',
                    selection: TextSelection.collapsed(offset: 1)))
            .text,
        '234');
  });
}
