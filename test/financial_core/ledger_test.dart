import 'dart:io';
import 'dart:math';

import 'package:cash_lens/logic/financial_core/ledger.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart' as sqlite;

import '../support/test_database.dart';

void main() {
  setUpAll(configureTestSqlite);
  late FinancialLedger ledger;
  late AccountPosition bank, cash, customer, other, intermediary;
  late CurrencySpec x, y;
  final day = DateTime.utc(2026, 1, 1);
  DateTime at(int n) => day.add(Duration(days: n));
  int units(String s) => x.parse(s);

  void register(FinancialLedger l) {
    l.addCurrency(x);
    l.addCurrency(y);
  }

  setUp(() {
    x = CurrencySpec(code: 'X', name: 'Fixture X', exponent: 2);
    y = CurrencySpec(code: 'Y', name: 'Fixture Y', exponent: 0);
    ledger = FinancialLedger.memory();
    register(ledger);
    bank = AccountPosition(
        ledger.createAccount('Owned bank', AccountKind.owned), 'X');
    cash = AccountPosition(
        ledger.createAccount('Owned cash', AccountKind.owned), 'X');
    customer = AccountPosition(
        ledger.createAccount('Counterparty A', AccountKind.counterparty), 'X');
    other = AccountPosition(
        ledger.createAccount('Counterparty B', AccountKind.counterparty), 'X');
    intermediary = AccountPosition(
        ledger.createAccount('Ordinary intermediary', AccountKind.counterparty),
        'Y');
  });
  tearDown(() {
    try {
      ledger.verifyIntegrity();
    } finally {
      ledger.close();
    }
  });

  void openBank([String amount = '10000']) => ledger.openPosition(
      requestId: 'opening', position: bank, amount: units(amount), date: day);
  int purchase({
    String id = 'purchase',
    String cost = '1000',
    String charge = '1050',
    AccountPosition? party,
    int date = 1,
    int? category,
  }) =>
      ledger.purchase(
          requestId: id,
          funding: bank,
          totalCost: units(cost),
          shares: [
            PurchaseShare(
                counterparty: party ?? customer,
                cost: units(cost),
                charge: units(charge))
          ],
          date: at(date),
          category: category);

  test('opening, income, expense, category, and transfer remain distinct', () {
    openBank();
    final category = ledger.createCategory('Custom');
    ledger.income(
        requestId: 'income', position: bank, amount: units('500'), date: at(1));
    ledger.expense(
        requestId: 'expense',
        position: bank,
        amount: units('100'),
        date: at(1),
        category: category);
    final transfer = ledger.transfer(
        requestId: 'transfer',
        from: bank,
        to: cash,
        amount: units('400'),
        date: at(2));
    expect(ledger.balance(bank), units('10000'));
    expect(ledger.balance(cash), units('400'));
    expect(ledger.ownedBalances(), {'X': units('10400')});
    expect(ledger.postings(transfer).map((p) => p.amount),
        [-units('400'), units('400')]);
    final report = ledger.report('X');
    expect(report.income, units('500'));
    expect(report.expense, units('100'));
    expect(report.realizedNet, units('400'));
    expect(ledger.report('X', category: category).expense, units('100'));
    expect(ledger.report('X', toExclusive: at(1)).realizedNet, 0);
    expect(ledger.operationCount, 4);
  });

  test(
      'same account, unknown currency, duplicate request and overflow are atomic',
      () {
    openBank();
    expect(
        () => ledger.transfer(
            requestId: 'self', from: bank, to: bank, amount: 1, date: day),
        throwsArgumentError);
    expect(
        () => ledger.income(
            requestId: 'bad',
            position: AccountPosition(bank.account, 'ZZ'),
            amount: 1,
            date: day),
        throwsArgumentError);
    expect(
        () => ledger.income(
            requestId: 'opening', position: bank, amount: 1, date: day),
        throwsA(isA<sqlite.SqliteException>()));
    expect(
        () => ledger.income(
            requestId: 'overflow',
            position: bank,
            amount: MinorUnits.max,
            date: day),
        throwsRangeError);
    expect(ledger.operationCount, 1);
    expect(ledger.balance(bank), units('10000'));
    expect(ledger.balance(cash), 0);
  });

  test('multiple independent currencies in one account and archived history',
      () {
    openBank();
    final bankY = AccountPosition(bank.account, 'Y');
    ledger.openPosition(
        requestId: 'y', position: bankY, amount: 123400, date: day);
    expect(ledger.balance(bankY), 123400);
    expect(ledger.ownedBalances(), {'X': units('10000'), 'Y': 123400});
    ledger.archiveAccount(bank.account);
    expect(ledger.balance(bank), units('10000'));
    expect(
        () => ledger.income(
            requestId: 'after', position: bank, amount: 1, date: day),
        throwsStateError);
  });

  for (final (received, fx, total) in [
    ('1070', '20', '70'),
    ('1030', '-20', '30')
  ]) {
    test(
        'cross-currency settlement realizes separate purchase margin and FX $fx',
        () {
      openBank();
      purchase();
      expect(ledger.balance(bank), units('9000'));
      expect(ledger.balance(customer), units('1050'));
      expect(ledger.report('X').expectedMargin, units('50'));
      expect(ledger.report('X').realizedMargin, 0);
      final settlement = ledger.exchange(
          requestId: 'customer pays',
          from: customer,
          to: intermediary,
          sourceMinor: units('1050'),
          destinationMinor: 6300000,
          date: at(2));
      expect(ledger.exchangeDetails(settlement).rate.fraction, '6000/1');
      expect(ledger.balance(customer), 0);
      expect(ledger.balance(intermediary), 6300000);
      expect(ledger.availableCredit(customer), 0);
      expect(ledger.balance(bank), units('9000'));
      expect(ledger.report('X').realizedMargin, units('50'));
      expect(ledger.report('X').expectedMargin, 0);
      final conversion = ledger.exchange(
          requestId: 'intermediary pays',
          from: intermediary,
          to: bank,
          sourceMinor: 6300000,
          destinationMinor: units(received),
          date: at(3));
      expect(
          ledger
              .postings(conversion)
              .where((p) => p.account == bank.account)
              .single
              .amount,
          units(received));
      expect(ledger.balance(intermediary), 0);
      expect(ledger.availableCredit(intermediary), 0);
      expect(ledger.balance(bank), units('10000') + units(total));
      final report = ledger.report('X');
      expect(report.realizedMargin, units('50'));
      expect(report.realizedFx, units(fx));
      expect(report.realizedNet, units(total));
      expect(report.income, 0);
      expect(report.expense, 0);
      expect(
          ledger.report('X', toExclusive: at(2)).expectedMargin, units('50'));
      expect(ledger.report('X', toExclusive: at(3)).realizedFx, 0);
    });
  }

  test('one withdrawal funds two shares, each independently settled', () {
    openBank();
    final op = ledger.purchase(
        requestId: 'split',
        funding: bank,
        totalCost: units('10000'),
        date: at(1),
        shares: [
          PurchaseShare.percent(
              counterparty: customer, cost: units('8000'), basisPoints: 500),
          PurchaseShare.percent(
              counterparty: other, cost: units('2000'), basisPoints: 1000)
        ]);
    expect(
        ledger
            .postings(op)
            .where((p) => p.account == bank.account)
            .single
            .amount,
        -units('10000'));
    expect(ledger.balance(bank), 0);
    expect(ledger.balance(customer), units('8400'));
    expect(ledger.balance(other), units('2200'));
    expect(ledger.report('X').expectedMargin, units('600'));
    ledger.transfer(
        requestId: 'partial',
        from: customer,
        to: bank,
        amount: units('4200'),
        date: at(2));
    expect(ledger.balance(customer), units('4200'));
    expect(ledger.balance(other), units('2200'));
    expect(ledger.report('X').realizedMargin, units('200'));
    expect(ledger.report('X').expectedMargin, units('400'));
  });

  test('split mismatch rolls back all shares and operation', () {
    openBank();
    expect(
        () => ledger.purchase(
                requestId: 'bad',
                funding: bank,
                totalCost: units('1000'),
                date: at(1),
                shares: [
                  PurchaseShare(
                      counterparty: customer,
                      cost: units('500'),
                      charge: units('525'))
                ]),
        throwsArgumentError);
    expect(ledger.operationCount, 1);
    expect(ledger.balance(bank), units('10000'));
    expect(ledger.obligations(customer), isEmpty);
  });

  test(
      'prepayment, purchase, cancellation, retained credit and merchant refund',
      () {
    openBank();
    ledger.transfer(
        requestId: 'advance',
        from: customer,
        to: bank,
        amount: units('1500'),
        date: at(1));
    expect(ledger.availableCredit(customer), units('1500'));
    expect(ledger.balance(customer), -units('1500'));
    expect(ledger.report('X').realizedNet, 0);
    purchase(date: 2);
    final q = ledger.obligations(customer).single;
    expect(q.outstanding, 0);
    expect(ledger.balance(customer), -units('450'));
    expect(ledger.availableCredit(customer), units('450'));
    expect(ledger.report('X').realizedMargin, units('50'));
    expect(ledger.balance(bank), units('10500'));
    ledger.cancelObligation(requestId: 'cancel', obligation: q.id, date: at(3));
    expect(
        ledger.balance(bank), units('10500')); // No fictional merchant refund.
    expect(ledger.balance(customer), -units('1500'));
    expect(ledger.availableCredit(customer), units('1500'));
    expect(ledger.report('X').realizedMargin, 0);
    expect(ledger.report('X').unrecoveredCancelledCost, units('1000'));
    ledger.refundMerchant(
        requestId: 'merchant refund',
        obligation: q.id,
        receivedInto: bank,
        amount: units('1000'),
        date: at(4));
    expect(ledger.report('X').unrecoveredCancelledCost, 0);
    expect(ledger.balance(bank), units('11500'));
    ledger.returnCredit(
        requestId: 'return advance',
        funding: bank,
        counterparty: customer,
        amount: units('1500'),
        date: at(5));
    expect(ledger.balance(bank), units('10000'));
    expect(ledger.balance(customer), 0);
    expect(ledger.availableCredit(customer), 0);
    expect(ledger.report('X').realizedNet, 0);
    expect(ledger.obligations(customer).single.cancelled, true);
    expect(ledger.operationCount, 6);
  });

  test('advance routed through a different currency remains credit, not income',
      () {
    openBank();
    ledger.exchange(
        requestId: 'advance',
        from: customer,
        to: intermediary,
        sourceMinor: units('1500'),
        destinationMinor: 9000000,
        date: at(1));
    ledger.exchange(
        requestId: 'settle',
        from: intermediary,
        to: bank,
        sourceMinor: 9000000,
        destinationMinor: units('1500'),
        date: at(2));
    expect(ledger.balance(customer), -units('1500'));
    expect(ledger.availableCredit(customer), units('1500'));
    expect(ledger.balance(bank), units('11500'));
    expect(ledger.balance(intermediary), 0);
    expect(ledger.report('X').realizedNet, 0);
    purchase(date: 3);
    expect(ledger.balance(customer), -units('450'));
    expect(ledger.report('X').realizedMargin, units('50'));
  });

  test('cancel before payment reverses charge without inventing funds', () {
    openBank();
    purchase();
    final id = ledger.obligations(customer).single.id;
    ledger.cancelObligation(requestId: 'cancel', obligation: id, date: at(2));
    expect(ledger.balance(customer), 0);
    expect(ledger.availableCredit(customer), 0);
    expect(ledger.balance(bank), units('9000'));
    expect(ledger.report('X').expectedMargin, 0);
    expect(ledger.report('X').realizedMargin, 0);
  });

  for (final manual in [false, true]) {
    test(
        'combined partial payments with ${manual ? 'manual' : 'oldest-first'} allocation',
        () {
      openBank();
      purchase(id: 'first', cost: '285', charge: '300', date: 1);
      purchase(id: 'second', cost: '665', charge: '700', date: 2);
      final ids = ledger.obligations(customer).map((q) => q.id).toList();
      ledger.transfer(
          requestId: 'payment',
          from: customer,
          to: bank,
          amount: units('600'),
          date: at(3),
          allocations: manual ? {ids.last: units('600')} : null);
      var q = ledger.obligations(customer);
      expect(q[0].outstanding, manual ? units('300') : 0);
      expect(q[1].outstanding, manual ? units('100') : units('400'));
      expect(ledger.report('X').realizedMargin, units('30'));
      ledger.transfer(
          requestId: 'payment2',
          from: customer,
          to: bank,
          amount: units('500'),
          date: at(4));
      q = ledger.obligations(customer);
      expect(q.every((item) => item.outstanding == 0), true);
      expect(ledger.availableCredit(customer), units('100'));
      expect(ledger.balance(customer), -units('100'));
      expect(ledger.report('X').realizedMargin, units('50'));
    });
  }

  test('explicit allocation without new cash movement', () {
    openBank();
    purchase();
    final id = ledger.obligations(customer).single.id;
    ledger.transfer(
        requestId: 'keep credit',
        from: customer,
        to: bank,
        amount: units('500'),
        date: at(2),
        allocations: {});
    final before = ledger.balance(bank);
    ledger.allocateCredit(
        requestId: 'allocate',
        counterparty: customer,
        allocations: {id: units('500')},
        date: at(3));
    expect(ledger.balance(bank), before);
    expect(ledger.obligations(customer).single.outstanding, units('550'));
    expect(ledger.availableCredit(customer), 0);
    expect(ledger.postings(ledger.operationCount), isEmpty);
  });

  test('over-allocation or wrong counterparty is rejected atomically', () {
    openBank();
    purchase();
    purchase(id: 'other', party: other, date: 1);
    final id = ledger.obligations(other).single.id;
    expect(
        () => ledger.transfer(
            requestId: 'bad',
            from: customer,
            to: bank,
            amount: units('500'),
            date: at(2),
            allocations: {id: units('500')}),
        throwsStateError);
    expect(ledger.operationCount, 3);
    expect(ledger.balance(bank), units('8000'));
    expect(ledger.balance(customer), units('1050'));
    expect(ledger.availableCredit(customer), 0);
  });

  test('principal of ordinary loans repaid without profit or false credit', () {
    openBank();
    ledger.transfer(
        requestId: 'loan',
        from: bank,
        to: customer,
        amount: units('500'),
        date: at(1));
    ledger.transfer(
        requestId: 'repay',
        from: customer,
        to: bank,
        amount: units('500'),
        date: at(2));
    expect(ledger.balance(customer), 0);
    expect(ledger.availableCredit(customer), 0);
    expect(ledger.balance(bank), units('10000'));
    expect(ledger.report('X').realizedNet, 0);
  });

  test('intermediary settlement can be partial and use different destinations',
      () {
    openBank();
    purchase();
    ledger.exchange(
        requestId: 'receive',
        from: customer,
        to: intermediary,
        sourceMinor: units('1050'),
        destinationMinor: 6300000,
        date: at(2));
    ledger.exchange(
        requestId: 'part1',
        from: intermediary,
        to: bank,
        sourceMinor: 3150000,
        destinationMinor: units('530'),
        date: at(3));
    ledger.exchange(
        requestId: 'part2',
        from: intermediary,
        to: cash,
        sourceMinor: 3150000,
        destinationMinor: units('540'),
        date: at(4));
    expect(ledger.balance(intermediary), 0);
    expect(ledger.balance(bank), units('9530'));
    expect(ledger.balance(cash), units('540'));
    expect(ledger.report('X').realizedFx, units('20'));
    expect(ledger.report('X').realizedNet, units('70'));
  });

  test(
      'same-currency transfer preserves historical valuation for later exchange',
      () {
    openBank();
    final holding = AccountPosition(
        ledger.createAccount('Holding', AccountKind.owned), 'Y');
    ledger.exchange(
        requestId: 'first fx',
        from: bank,
        to: holding,
        sourceMinor: units('1000'),
        destinationMinor: 6000000,
        date: at(1));
    final otherHolding = AccountPosition(
        ledger.createAccount('Other wallet', AccountKind.owned), 'Y');
    ledger.transfer(
        requestId: 'move',
        from: holding,
        to: otherHolding,
        amount: 6000000,
        date: at(2));
    ledger.exchange(
        requestId: 'reverse fx',
        from: otherHolding,
        to: bank,
        sourceMinor: 6000000,
        destinationMinor: units('1010'),
        date: at(3));
    expect(ledger.balance(holding), 0);
    expect(ledger.balance(otherHolding), 0);
    expect(ledger.balance(bank), units('10010'));
    expect(ledger.report('X').realizedFx, units('10'));
  });

  test('zero and negative margin, partial rounding and category attribution',
      () {
    openBank();
    final category = ledger.createCategory('Custom sales');
    purchase(id: 'loss', cost: '1.00', charge: '0.97', category: category);
    ledger.transfer(
        requestId: 'part1',
        from: customer,
        to: bank,
        amount: units('0.48'),
        date: at(2));
    ledger.transfer(
        requestId: 'part2',
        from: customer,
        to: bank,
        amount: units('0.49'),
        date: at(3));
    expect(ledger.report('X', category: category).realizedMargin, -3);
    expect(ledger.report('X').expectedMargin, 0);
    purchase(id: 'free', cost: '1.00', charge: '0.00', date: 4);
    expect(ledger.report('X').realizedMargin, -103);
    expect(ledger.report('X').expectedMargin, 0);
  });

  test('simple reversal links all postings and cannot reverse twice', () {
    openBank();
    final op = ledger.transfer(
        requestId: 'transfer',
        from: bank,
        to: cash,
        amount: units('100'),
        date: at(1));
    ledger.reverseSimpleOperation(
        requestId: 'reverse', original: op, date: at(2));
    expect(ledger.balance(bank), units('10000'));
    expect(ledger.balance(cash), 0);
    expect(
        () => ledger.reverseSimpleOperation(
            requestId: 'again', original: op, date: at(3)),
        throwsA(isA<sqlite.SqliteException>()));
    expect(ledger.operationCount, 3);
  });

  test(
      'simulated failure after postings start rolls back auxiliary records and cash',
      () {
    final raw = sqlite.sqlite3.openInMemory();
    final isolated = FinancialLedger.withConnection(raw);
    addTearDown(isolated.close);
    register(isolated);
    final a =
        AccountPosition(isolated.createAccount('Bank', AccountKind.owned), 'X');
    final b = AccountPosition(
        isolated.createAccount('Counterparty', AccountKind.counterparty), 'X');
    isolated.openPosition(
        requestId: 'open', position: a, amount: units('1000'), date: day);
    raw.execute('''
      CREATE TRIGGER fixture_failure BEFORE INSERT ON posting
      WHEN NEW.internal_role='tradeCharge'
      BEGIN SELECT RAISE(ABORT,'fixture failure'); END
      ''');
    expect(
        () => isolated.purchase(
            requestId: 'failure',
            funding: a,
            totalCost: units('100'),
            shares: [
              PurchaseShare(
                  counterparty: b, cost: units('100'), charge: units('105'))
            ],
            date: at(1)),
        throwsA(isA<sqlite.SqliteException>()));
    expect(isolated.operationCount, 1);
    expect(isolated.balance(a), units('1000'));
    expect(isolated.balance(b), 0);
    expect(isolated.obligations(b), isEmpty);
    raw.execute('DROP TRIGGER fixture_failure');
    isolated.purchase(
        requestId: 'failure',
        funding: a,
        totalCost: units('100'),
        shares: [
          PurchaseShare(
              counterparty: b, cost: units('100'), charge: units('105'))
        ],
        date: at(1));
    expect(isolated.balance(a), units('900'));
    expect(isolated.balance(b), units('105'));
  });

  test('file-backed ledger persists independently; refuses legacy schema', () {
    final fixture = Directory.systemTemp.createTempSync('cash-lens-ledger-');
    addTearDown(() => fixture.deleteSync(recursive: true));
    final path = '${fixture.path}/new.sqlite';
    final first = FinancialLedger.open(path);
    register(first);
    final pos = AccountPosition(
        first.createAccount('New account', AccountKind.owned), 'X');
    first.openPosition(
        requestId: 'first', position: pos, amount: units('15.50'), date: day);
    first.close();
    final reopened = FinancialLedger.open(path);
    expect(reopened.balance(pos), units('15.50'));
    reopened.close();
    final legacy = File('${fixture.path}/legacy.sqlite');
    final old = sqlite.sqlite3.open(legacy.path);
    old.execute('CREATE TABLE account(id INTEGER PRIMARY KEY, title TEXT)');
    old.execute('PRAGMA user_version=1');
    old.execute("INSERT INTO account(title) VALUES ('fixture')");
    old.dispose();
    final before = legacy.readAsBytesSync();
    expect(() => FinancialLedger.open(legacy.path), throwsStateError);
    expect(legacy.readAsBytesSync(), before);
  });

  test(
      'two counterparties aggregate through one account with independent FX basis',
      () {
    openBank();
    purchase();
    purchase(id: 'second', cost: '200', charge: '220', party: other);
    ledger.exchange(
        requestId: 'receipt A',
        from: customer,
        to: intermediary,
        sourceMinor: units('1050'),
        destinationMinor: 6300000,
        date: at(2));
    ledger.exchange(
        requestId: 'receipt B',
        from: other,
        to: intermediary,
        sourceMinor: units('220'),
        destinationMinor: 1320000,
        date: at(2));
    expect(ledger.balance(customer), 0);
    expect(ledger.balance(other), 0);
    expect(ledger.balance(intermediary), 7620000);
    ledger.exchange(
        requestId: 'part A',
        from: intermediary,
        to: bank,
        sourceMinor: 6300000,
        destinationMinor: units('1070'),
        date: at(3));
    ledger.exchange(
        requestId: 'part B',
        from: intermediary,
        to: cash,
        sourceMinor: 1320000,
        destinationMinor: units('215'),
        date: at(4));
    expect(ledger.balance(intermediary), 0);
    expect(ledger.balance(bank), units('9870'));
    expect(ledger.balance(cash), units('215'));
    expect(ledger.report('X').realizedMargin, units('70'));
    expect(ledger.report('X').realizedFx, units('15'));
    expect(ledger.report('X').realizedNet, units('85'));
  });

  test('counterparty carries separate positive and negative currencies', () {
    openBank();
    final samePersonY = AccountPosition(customer.account, 'Y');
    ledger.openPosition(
        requestId: 'y advance',
        position: samePersonY,
        amount: -6300000,
        date: day);
    purchase();
    expect(ledger.balance(customer), units('1050'));
    expect(ledger.balance(samePersonY), -6300000);
    expect(ledger.availableCredit(samePersonY), 6300000);
    expect(ledger.availableCredit(customer), 0);
    final snapshot =
        ledger.accounts().singleWhere((a) => a.id == customer.account);
    expect(snapshot.balances, {'X': units('1050'), 'Y': -6300000});
    expect(ledger.report('Y').realizedNet, 0);
  });

  test(
      'basis survives a third currency and no gain is invented for the first conversion',
      () {
    openBank();
    ledger.addCurrency(CurrencySpec(code: 'Z', name: 'Fixture Z', exponent: 2));
    final yWallet = AccountPosition(cash.account, 'Y'),
        zWallet = AccountPosition(cash.account, 'Z');
    ledger.exchange(
        requestId: 'first',
        from: bank,
        to: yWallet,
        sourceMinor: units('1000'),
        destinationMinor: 6000000,
        date: at(1));
    expect(ledger.report('Y').realizedFx, 0);
    ledger.exchange(
        requestId: 'second',
        from: yWallet,
        to: zWallet,
        sourceMinor: 6000000,
        destinationMinor: 10000,
        date: at(2));
    expect(ledger.report('Z').realizedFx, 0);
    ledger.exchange(
        requestId: 'third',
        from: zWallet,
        to: bank,
        sourceMinor: 10000,
        destinationMinor: units('1015'),
        date: at(3));
    expect(ledger.report('X').realizedFx, units('15'));
    expect(ledger.balance(yWallet), 0);
    expect(ledger.balance(zWallet), 0);
    expect(ledger.balance(bank), units('10015'));
  });

  test(
      'partial cancellation returns allocated excess credit and corrects margin',
      () {
    openBank();
    purchase();
    ledger.transfer(
        requestId: 'pay',
        from: customer,
        to: bank,
        amount: units('1000'),
        date: at(2));
    final id = ledger.obligations(customer).single.id;
    ledger.cancelChargePortion(
        requestId: 'cancel half',
        obligation: id,
        cost: units('500'),
        charge: units('525'),
        date: at(3));
    final status = ledger.obligations(customer).single;
    expect(status.remainingCost, units('500'));
    expect(status.remainingCharge, units('525'));
    expect(status.outstanding, 0);
    expect(status.cancelled, false);
    expect(ledger.availableCredit(customer), units('475'));
    expect(ledger.balance(customer), -units('475'));
    expect(ledger.report('X').realizedMargin, units('25'));
    expect(ledger.report('X').unrecoveredCancelledCost, units('500'));
    ledger.refundMerchant(
        requestId: 'partial merchant refund',
        obligation: id,
        receivedInto: bank,
        amount: units('300'),
        date: at(4));
    expect(ledger.balance(bank), units('10300'));
    expect(ledger.report('X').unrecoveredCancelledCost, units('200'));
    expect(ledger.report('X', toExclusive: at(4)).unrecoveredCancelledCost,
        units('500'));
    expect(ledger.report('X', toExclusive: at(3)).expectedMargin, 238);
    ledger.cancelObligation(
        requestId: 'cancel rest', obligation: id, date: at(5));
    expect(ledger.balance(customer), -units('1000'));
    expect(ledger.availableCredit(customer), units('1000'));
    expect(ledger.report('X').realizedMargin, 0);
    expect(ledger.report('X').unrecoveredCancelledCost, units('700'));
  });

  test(
      'incorrect payment can be reversed, releasing obligation and realized margin',
      () {
    openBank();
    final buy = purchase();
    final paid = ledger.transfer(
        requestId: 'wrong payment',
        from: customer,
        to: bank,
        amount: units('1050'),
        date: at(2));
    expect(
        () => ledger.reverseOperation(
            requestId: 'blocked correction', original: buy, date: at(3)),
        throwsStateError);
    expect(ledger.operationCount, 3);
    ledger.reverseOperation(
        requestId: 'correct payment', original: paid, date: at(3));
    expect(ledger.balance(bank), units('9000'));
    expect(ledger.balance(customer), units('1050'));
    expect(ledger.obligations(customer).single.outstanding, units('1050'));
    expect(ledger.availableCredit(customer), 0);
    expect(ledger.report('X').realizedMargin, 0);
    expect(ledger.report('X').expectedMargin, units('50'));
    expect(ledger.report('X', toExclusive: at(3)).realizedMargin, units('50'));
    ledger.reverseOperation(
        requestId: 'correct purchase', original: buy, date: at(4));
    expect(ledger.balance(bank), units('10000'));
    expect(ledger.balance(customer), 0);
    expect(ledger.obligations(customer).single.corrected, true);
    expect(ledger.report('X').expectedMargin, 0);
    expect(ledger.report('X').unrecoveredCancelledCost, 0);
  });

  test('exchange correction restores consumed basis and reverses realized FX',
      () {
    openBank();
    purchase();
    final receipt = ledger.exchange(
        requestId: 'receipt',
        from: customer,
        to: intermediary,
        sourceMinor: units('1050'),
        destinationMinor: 6300000,
        date: at(2));
    final paid = ledger.exchange(
        requestId: 'settlement',
        from: intermediary,
        to: bank,
        sourceMinor: 6300000,
        destinationMinor: units('1070'),
        date: at(3));
    expect(
        () => ledger.reverseOperation(
            requestId: 'blocked', original: receipt, date: at(4)),
        throwsStateError);
    ledger.reverseOperation(requestId: 'correct', original: paid, date: at(4));
    expect(ledger.balance(intermediary), 6300000);
    expect(ledger.balance(bank), units('9000'));
    expect(ledger.report('X').realizedFx, 0);
    ledger.exchange(
        requestId: 'corrected exchange',
        from: intermediary,
        to: bank,
        sourceMinor: 6300000,
        destinationMinor: units('1060'),
        date: at(5));
    expect(ledger.report('X').realizedFx, units('10'));
    expect(ledger.report('X').realizedNet, units('60'));
  });

  test(
      'refund correction restores the outstanding merchant refund and historical report',
      () {
    openBank();
    purchase();
    final id = ledger.obligations(customer).single.id;
    ledger.cancelObligation(requestId: 'cancel', obligation: id, date: at(2));
    final op = ledger.refundMerchant(
        requestId: 'wrong refund',
        obligation: id,
        receivedInto: bank,
        amount: units('1000'),
        date: at(3));
    ledger.reverseOperation(requestId: 'correction', original: op, date: at(4));
    expect(ledger.balance(bank), units('9000'));
    expect(ledger.report('X').unrecoveredCancelledCost, units('1000'));
    expect(ledger.report('X', toExclusive: at(4)).unrecoveredCancelledCost, 0);
    ledger.refundMerchant(
        requestId: 'actual refund',
        obligation: id,
        receivedInto: bank,
        amount: units('900'),
        date: at(5));
    expect(ledger.report('X').unrecoveredCancelledCost, units('100'));
  });

  test('statement is chronologically stable and preserves preceding balance',
      () {
    openBank();
    ledger.income(
        requestId: 'later',
        position: bank,
        amount: units('10'),
        date: at(3),
        label: 'Later');
    ledger.expense(
        requestId: 'earlier',
        position: bank,
        amount: units('20'),
        date: at(1),
        label: 'Earlier');
    final entries = ledger.accountStatement(bank, newestFirst: false);
    expect(entries.map((e) => e.balanceAfter),
        [units('10000'), units('9980'), units('9990')]);
    expect(ledger.accountStatement(bank, from: at(3)).single.balanceAfter,
        units('9990'));
    expect(ledger.accountStatement(bank, from: at(3)).single.label, 'Later');
  });

  test('backdated posting that overflows an intermediate balance is rejected',
      () {
    ledger.openPosition(
        requestId: 'large',
        position: bank,
        amount: MinorUnits.max - 1,
        date: day);
    ledger.expense(
        requestId: 'later',
        position: bank,
        amount: MinorUnits.max - 2,
        date: at(2));
    expect(
        () => ledger.income(
            requestId: 'overflow', position: bank, amount: 3, date: at(1)),
        throwsRangeError);
    expect(ledger.balance(bank), 1);
    expect(ledger.operationCount, 2);
  });

  test('one same-currency receipt allocated across two actual destinations',
      () {
    openBank();
    purchase();
    final op = ledger.transferSplit(
        requestId: 'one settlement',
        from: customer,
        destinations: [
          TransferDestination(bank, units('600')),
          TransferDestination(cash, units('450'))
        ],
        date: at(2));
    expect(
        ledger
            .postings(op)
            .where((p) => p.account == customer.account)
            .single
            .amount,
        -units('1050'));
    expect(ledger.balance(customer), 0);
    expect(ledger.balance(bank), units('9600'));
    expect(ledger.balance(cash), units('450'));
    expect(ledger.report('X').realizedMargin, units('50'));
  });

  test(
      'multi-destination exchange is one source event and explicit fee is counted once',
      () {
    openBank();
    purchase();
    ledger.exchange(
        requestId: 'receive',
        from: customer,
        to: intermediary,
        sourceMinor: units('1050'),
        destinationMinor: 6300000,
        date: at(2));
    final op = ledger.exchangeSplit(
        requestId: 'one conversion',
        from: intermediary,
        destinations: [
          ExchangeDestination(
              position: bank,
              sourceMinor: 3150000,
              destinationMinor: units('530')),
          ExchangeDestination(
              position: cash,
              sourceMinor: 3150000,
              destinationMinor: units('540')),
        ],
        fee: ExchangeFee(bank, units('5')),
        date: at(3));
    expect(
        ledger
            .postings(op)
            .where((p) => p.account == intermediary.account)
            .single
            .amount,
        -6300000);
    expect(ledger.exchangeLegs(op).length, 2);
    expect(ledger.accountStatement(bank).first.amount, units('525'));
    expect(ledger.balance(bank), units('9525'));
    expect(ledger.balance(cash), units('540'));
    expect(ledger.balance(intermediary), 0);
    final report = ledger.report('X');
    expect(report.realizedMargin, units('50'));
    expect(report.realizedFx, units('15'));
    expect(report.fxFees, units('5'));
    expect(report.realizedNet, units('65'));
    expect(report.tradeCost, units('1000'));
    expect(report.tradeCharge, units('1050'));
    ledger.reverseOperation(
        requestId: 'wrong fee and exchange', original: op, date: at(4));
    expect(ledger.balance(intermediary), 6300000);
    expect(ledger.balance(bank), units('9000'));
    expect(ledger.balance(cash), 0);
    expect(ledger.report('X').fxFees, 0);
    expect(ledger.report('X').realizedFx, 0);
  });

  test('currency defaults and editable account metadata do not change money',
      () {
    expect(ledger.defaultCurrency, 'X');
    expect(ledger.position(bank.account).currency, 'X');
    final category = ledger.createCategory('Wallets');
    ledger.setDefaultCurrency('Y');
    final id =
        ledger.createAccount('New bank', AccountKind.owned, category: category);
    expect(ledger.position(id).currency, 'Y');
    expect(ledger.position(bank.account).currency, 'X');
    ledger.openPosition(
        requestId: 'funds',
        position: ledger.position(id),
        amount: 100,
        date: day);
    ledger.updateAccount(id,
        name: 'Renamed', preferredCurrency: 'X', category: category);
    final snapshot = ledger.accounts().singleWhere((a) => a.id == id);
    expect(snapshot.name, 'Renamed');
    expect(snapshot.categoryId, category);
    expect(ledger.position(id).currency, 'X');
    expect(ledger.balance(AccountPosition(id, 'Y')), 100);
    ledger.archiveCategory(category);
    expect(ledger.categories(), isEmpty);
    expect(ledger.categories(includeArchived: true).single.archived, true);
  });

  test(
      'financial position distinguishes owned money, receivable and payable per currency',
      () {
    openBank();
    purchase();
    ledger.transfer(
        requestId: 'second advance',
        from: other,
        to: cash,
        amount: units('200'),
        date: at(2));
    final position = ledger.positions()['X']!;
    expect(position.owned, units('9200'));
    expect(position.receivable, units('1050'));
    expect(position.payable, units('200'));
    expect(position.net, units('10050'));
  });

  test(
      'backdated counterparty transfer cannot reinterpret future loan as past repayment',
      () {
    openBank();
    ledger.transfer(
        requestId: 'loan later',
        from: bank,
        to: customer,
        amount: units('500'),
        date: at(3));
    expect(
        () => ledger.transfer(
            requestId: 'earlier advance',
            from: customer,
            to: bank,
            amount: units('500'),
            date: at(1)),
        throwsStateError);
    expect(ledger.balance(customer), units('500'));
    expect(ledger.availableCredit(customer), 0);
    expect(ledger.operationCount, 2);
  });

  test(
      'backdating across later exchange is rejected rather than corrupting basis',
      () {
    openBank();
    final holding = AccountPosition(cash.account, 'Y');
    ledger.exchange(
        requestId: 'fx',
        from: bank,
        to: holding,
        sourceMinor: units('1000'),
        destinationMinor: 6000000,
        date: at(3));
    expect(
        () => ledger.expense(
            requestId: 'backdated',
            position: holding,
            amount: 1000,
            date: at(2)),
        throwsStateError);
    expect(ledger.balance(holding), 6000000);
    expect(ledger.operationCount, 2);
  });

  test('deterministic large single-currency ledger reconciles every movement',
      () {
    openBank();
    final random = Random(7);
    var a = units('10000'), b = 0, income = 0, expense = 0;
    for (var i = 1; i <= 1500; i++) {
      final amount = random.nextInt(1000) + 1;
      final date = day.add(Duration(minutes: i));
      switch (random.nextInt(4)) {
        case 0:
          ledger.income(
              requestId: 'i$i', position: bank, amount: amount, date: date);
          a += amount;
          income += amount;
        case 1:
          ledger.expense(
              requestId: 'e$i', position: bank, amount: amount, date: date);
          a -= amount;
          expense += amount;
        case 2:
          ledger.transfer(
              requestId: 't$i',
              from: bank,
              to: cash,
              amount: amount,
              date: date);
          a -= amount;
          b += amount;
        case 3:
          ledger.transfer(
              requestId: 't$i',
              from: cash,
              to: bank,
              amount: amount,
              date: date);
          a += amount;
          b -= amount;
      }
    }
    expect(ledger.balance(bank), a);
    expect(ledger.balance(cash), b);
    expect(ledger.report('X').income, income);
    expect(ledger.report('X').expense, expense);
    expect(ledger.ownedBalances()['X'], units('10000') + income - expense);
    expect(ledger.accountStatement(bank).first.balanceAfter, a);
    expect(ledger.operationCount, 1501);
  });

  test(
      'operation details retain a single real debit, shares and later payments',
      () {
    openBank();
    final op = ledger.purchase(
        requestId: 'combined',
        funding: bank,
        totalCost: units('1000'),
        shares: [
          PurchaseShare(
              counterparty: customer, cost: units('800'), charge: units('840')),
          PurchaseShare(
              counterparty: other, cost: units('200'), charge: units('220'))
        ],
        date: at(1),
        label: 'Shared purchase');
    final payment = ledger.transfer(
        requestId: 'payment',
        from: customer,
        to: bank,
        amount: units('420'),
        date: at(2));
    final details = ledger.operationDetails(op);
    expect(details.label, 'Shared purchase');
    expect(
        details.postings.where((p) => p.account == bank.account).single.amount,
        -units('1000'));
    expect(details.charges.length, 2);
    expect(details.allocations.single.creditOperation, payment);
    expect(details.allocations.single.amount, units('420'));
    expect(ledger.operationDetails(payment).allocations.single.chargeOperation,
        op);
  });

  test(
      'historical categorized operation can be corrected after category archive',
      () {
    openBank();
    final category = ledger.createCategory('Old custom category');
    final expense = ledger.expense(
        requestId: 'expense',
        position: bank,
        amount: units('100'),
        date: at(1),
        category: category);
    ledger.archiveCategory(category);
    ledger.reverseOperation(
        requestId: 'correction', original: expense, date: at(2));
    expect(ledger.report('X', category: category).expense, 0);
    expect(ledger.balance(bank), units('10000'));
    expect(ledger.operationDetails(expense).reversedBy, isNotNull);
  });

  test('file-backed cross-currency workflow remains consistent across restart',
      () {
    final fixture =
        Directory.systemTemp.createTempSync('cash-lens-complete-ledger-');
    addTearDown(() => fixture.deleteSync(recursive: true));
    final path = '${fixture.path}/ledger.sqlite';
    var persistent = FinancialLedger.open(path);
    register(persistent);
    final a = AccountPosition(
        persistent.createAccount('Bank', AccountKind.owned), 'X');
    final b = AccountPosition(
        persistent.createAccount('Party', AccountKind.counterparty), 'X');
    final c = AccountPosition(
        persistent.createAccount('Holding', AccountKind.counterparty,
            preferredCurrency: 'Y'),
        'Y');
    persistent.openPosition(
        requestId: 'opening', position: a, amount: units('10000'), date: day);
    final purchaseId = persistent.purchase(
        requestId: 'charge',
        funding: a,
        totalCost: units('1000'),
        shares: [
          PurchaseShare.percent(
              counterparty: b, cost: units('1000'), basisPoints: 500)
        ],
        date: at(1));
    final receipt = persistent.exchange(
        requestId: 'receipt',
        from: b,
        to: c,
        sourceMinor: units('1050'),
        destinationMinor: 6300000,
        date: at(2));
    persistent.close();
    persistent = FinancialLedger.open(path);
    expect(persistent.balance(a), units('9000'));
    expect(persistent.balance(b), 0);
    expect(persistent.balance(c), 6300000);
    expect(persistent.exchangeDetails(receipt).rate.fraction, '6000/1');
    persistent.exchange(
        requestId: 'complete',
        from: c,
        to: a,
        sourceMinor: 6300000,
        destinationMinor: units('1070'),
        date: at(3));
    persistent.close();
    persistent = FinancialLedger.open(path);
    expect(persistent.balance(a), units('10070'));
    expect(persistent.balance(b), 0);
    expect(persistent.balance(c), 0);
    expect(persistent.report('X').realizedNet, units('70'));
    expect(
        persistent
            .operationDetails(purchaseId)
            .allocations
            .single
            .creditOperation,
        receipt);
    persistent.close();
    final readonly = sqlite.sqlite3.open(path, mode: sqlite.OpenMode.readOnly);
    try {
      expect(
          readonly.select('PRAGMA integrity_check').single.values.single, 'ok');
      expect(readonly.select('PRAGMA foreign_key_check'), isEmpty);
    } finally {
      readonly.dispose();
    }
  });

  test(
      'precision cannot silently discard historical basis from a tiny exchange',
      () {
    openBank();
    ledger.addCurrency(CurrencySpec(code: 'Z', name: 'Fixture Z', exponent: 0));
    final holding = AccountPosition(cash.account, 'Y');
    final z = AccountPosition(cash.account, 'Z');
    ledger.exchange(
        requestId: 'small lot',
        from: bank,
        to: holding,
        sourceMinor: 100,
        destinationMinor: 1,
        date: at(1));
    ledger.openPosition(
        requestId: 'unrelated z opening', position: z, amount: 1, date: day);
    ledger.income(
        requestId: 'unvalued Y', position: holding, amount: 99, date: at(2));
    expect(
        () => ledger.exchange(
            requestId: 'rounds first lot to zero',
            from: holding,
            to: z,
            sourceMinor: 100,
            destinationMinor: 1,
            date: at(3)),
        throwsStateError);
    expect(ledger.balance(holding), 100);
    expect(ledger.balance(z), 1);
  });

  test('integrity audit detects an externally injected unbalanced record', () {
    final raw = sqlite.sqlite3.openInMemory();
    final isolated = FinancialLedger.withConnection(raw);
    addTearDown(isolated.close);
    register(isolated);
    final pos =
        AccountPosition(isolated.createAccount('Bank', AccountKind.owned), 'X');
    isolated.openPosition(
        requestId: 'opening', position: pos, amount: 10, date: day);
    isolated.verifyIntegrity();
    raw.execute("UPDATE posting SET amount=20 WHERE bucket_id IS NOT NULL");
    expect(isolated.verifyIntegrity, throwsStateError);
  });

  test(
      'mixed deterministic trade, credit, cancellation and exchange ledger stays balanced',
      () {
    openBank('100000');
    final random = Random(261);
    final parties = [customer, other];
    for (var i = 1; i <= 300; i++) {
      final person = parties[random.nextInt(parties.length)];
      final amount = random.nextInt(10000) + 1;
      final date = day.add(Duration(minutes: i));
      final key = 'mix-$i';
      switch (random.nextInt(7)) {
        case 0:
          ledger.purchase(
              requestId: key,
              funding: bank,
              totalCost: amount,
              shares: [
                PurchaseShare.percent(
                    counterparty: person,
                    cost: amount,
                    basisPoints: random.nextInt(1600) - 300)
              ],
              date: date);
        case 1:
          ledger.transfer(
              requestId: key,
              from: person,
              to: bank,
              amount: amount,
              date: date);
        case 2:
          ledger.transfer(
              requestId: key,
              from: bank,
              to: person,
              amount: amount,
              date: date);
        case 3:
          final open = ledger
              .obligations(person)
              .where((q) => !q.cancelled && !q.corrected)
              .toList();
          if (open.isNotEmpty) {
            final q = open[random.nextInt(open.length)];
            ledger.cancelObligation(
                requestId: key, obligation: q.id, date: date);
          }
        case 4:
          ledger.exchange(
              requestId: key,
              from: person,
              to: intermediary,
              sourceMinor: amount,
              destinationMinor: amount * 60,
              date: date);
        case 5:
          final available = ledger.balance(intermediary);
          if (available >= 60) {
            final take = (min(available, amount * 60) ~/ 60) * 60;
            ledger.exchange(
                requestId: key,
                from: intermediary,
                to: cash,
                sourceMinor: take,
                destinationMinor: take ~/ 60,
                date: date);
          }
        case 6:
          final available = min(
              ledger.availableCredit(person), max(0, -ledger.balance(person)));
          if (available > 0) {
            ledger.returnCredit(
                requestId: key,
                funding: bank,
                counterparty: person,
                amount: min(available, amount),
                date: date);
          }
      }
      ledger.verifyIntegrity();
    }
    expect(ledger.operationCount, greaterThan(200));
  });
}
