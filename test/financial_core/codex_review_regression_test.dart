import 'package:cash_lens/logic/financial_core/ledger.dart';
import 'package:flutter_test/flutter_test.dart';
import '../support/test_database.dart';

void main() {
  configureTestSqlite();
  late FinancialLedger l;
  DateTime d(int day) => DateTime.utc(2026, 1, day);
  AccountPosition account(String name, AccountKind kind,
          [String currency = 'X']) =>
      l.position(l.createAccount(name, kind, preferredCurrency: currency));
  setUp(() {
    l = FinancialLedger.memory();
    for (final c in ['X', 'Y']) {
      l.addCurrency(CurrencySpec(code: c, name: c, exponent: 0));
    }
  });
  tearDown(() => l.close());

  test('reject reversal that would strand valuation basis, without committing',
      () {
    final bank = account('Bank', AccountKind.owned),
        wallet = account('Wallet', AccountKind.owned, 'Y');
    l.openPosition(requestId: 'o', position: wallet, amount: -100, date: d(1));
    final income =
        l.income(requestId: 'i', position: wallet, amount: 100, date: d(2));
    l.exchange(
        requestId: 'x',
        from: bank,
        to: wallet,
        sourceMinor: 100,
        destinationMinor: 100,
        date: d(3));
    final n = l.operationCount;
    expect(
        () =>
            l.reverseOperation(requestId: 'bad', original: income, date: d(4)),
        throwsStateError);
    expect(l.operationCount, n);
    expect(l.balance(wallet), 100);
    l.verifyIntegrity();
  });
  test('rate lock of purchase-linked receivable must not realize unpaid profit',
      () {
    final bank = account('Bank', AccountKind.owned),
        person = account('Person', AccountKind.counterparty);
    l.purchase(
        requestId: 'p',
        funding: bank,
        totalCost: 100,
        shares: [PurchaseShare(counterparty: person, cost: 100, charge: 110)],
        date: d(1));
    expect(
        () => l.exchange(
            requestId: 'bad',
            from: person,
            to: AccountPosition(person.account, 'Y'),
            sourceMinor: 110,
            destinationMinor: 220,
            date: d(2)),
        throwsStateError);
    expect(l.report('X').realizedMargin, 0);
    expect(l.report('X').expectedMargin, 10);
    expect(l.balance(person), 110);
    expect(l.operationCount, 1);
    l.verifyIntegrity();
  });
  test('no backdated allocation across a later allocation and correction', () {
    final bank = account('Bank', AccountKind.owned),
        person = account('Person', AccountKind.counterparty);
    l.purchase(
        requestId: 'p',
        funding: bank,
        totalCost: 90,
        shares: [PurchaseShare(counterparty: person, cost: 90, charge: 100)],
        date: d(1));
    final q = l.obligations(person).single.id;
    l.transfer(
        requestId: 'receipt',
        from: person,
        to: bank,
        amount: 100,
        date: d(2),
        allocations: {});
    final a = l.allocateCredit(
        requestId: 'late',
        counterparty: person,
        allocations: {q: 100},
        date: d(4));
    l.reverseOperation(requestId: 'reverse', original: a, date: d(5));
    expect(
        () => l.allocateCredit(
            requestId: 'bad',
            counterparty: person,
            allocations: {q: 100},
            date: d(3)),
        throwsStateError);
    expect(l.report('X', toExclusive: d(5)).realizedMargin, 10);
    expect(l.report('X', toExclusive: d(5)).expectedMargin, 0);
    l.verifyIntegrity();
  });
  test('combined posting delta and currency totals must fit before commit', () {
    final bank = account('Bank', AccountKind.owned),
        person = account('Person', AccountKind.counterparty);
    l.openPosition(requestId: 'o', position: person, amount: -1, date: d(1));
    expect(
        () => l.purchase(
            requestId: 'bad',
            funding: bank,
            totalCost: 0,
            shares: [
              PurchaseShare(
                  counterparty: person, cost: 0, charge: MinorUnits.max),
              PurchaseShare(counterparty: person, cost: 0, charge: 1)
            ],
            date: d(2)),
        throwsRangeError);
    expect(l.balance(person), -1);
    // Separate currency keeps the existing negative counterparty balance
    // independent from the owned aggregate bound under test.
    final a = account('A', AccountKind.owned, 'Y'),
        b = account('B', AccountKind.owned, 'Y');
    l.openPosition(
        requestId: 'max', position: a, amount: MinorUnits.max, date: d(1));
    expect(
        () => l.openPosition(
            requestId: 'too much', position: b, amount: 1, date: d(2)),
        throwsRangeError);
    expect(l.balance(b), 0);
    l.verifyIntegrity();
  });
  test('linked actions cannot change archived accounts', () {
    final bank = account('Bank', AccountKind.owned),
        person = account('Person', AccountKind.counterparty);
    final purchase = l.purchase(
        requestId: 'p',
        funding: bank,
        totalCost: 90,
        shares: [PurchaseShare(counterparty: person, cost: 90, charge: 100)],
        date: d(1));
    final q = l.obligations(person).single.id;
    l.archiveAccount(person.account);
    expect(
        () =>
            l.cancelObligation(requestId: 'cancel', obligation: q, date: d(2)),
        throwsStateError);
    expect(
        () => l.reverseOperation(
            requestId: 'rev', original: purchase, date: d(2)),
        throwsStateError);
    expect(l.balance(person), 100);
    l.restoreAccount(person.account);
    l.cancelObligation(requestId: 'ok', obligation: q, date: d(2));
    expect(l.balance(person), 0);
    l.verifyIntegrity();
  });
}
