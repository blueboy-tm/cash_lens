import 'dart:io';

import 'package:cash_lens/logic/financial_core/ledger.dart';
import 'package:cash_lens/logic/financial_core/workspace_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import '../support/test_database.dart';

typedef Overview = ({int available, List<ObligationStatus> obligations});
typedef Page = ({List<StatementEntry> rows, int page, int pages, int count});

DateTime at(int day) => DateTime.utc(2024, 1, day);
Future<int> account(WorkspaceRepository repo, String name, AccountKind kind,
        [String currency = 'TRY']) =>
    repo.call<int>(
        'account', {'name': name, 'kind': kind, 'currency': currency});
Future<Page> statement(WorkspaceRepository repo, int id,
        [String currency = 'TRY']) =>
    repo.call<Page>('statement', {'account': id, 'currency': currency});
Future<Overview> overview(WorkspaceRepository repo, int id) =>
    repo.call<Overview>(
        'creditAllocationOverview', {'account': id, 'currency': 'TRY'});

void main() {
  configureTestSqlite();

  test(
      'retained-credit application and correction + partial cancellation/refund appear exactly once',
      () async {
    final root = Directory.systemTemp.createTempSync('cashlens-advanced-');
    final repo = WorkspaceRepository(p.join(root.path, 'book'));
    try {
      await repo.call<void>('initialize',
          {'currency': CurrencySpec(code: 'TRY', name: 'Lira', exponent: 2)});
      final bank = await account(repo, 'Bank', AccountKind.owned);
      final party = await account(repo, 'Party', AccountKind.counterparty);
      final other = await account(repo, 'Other', AccountKind.counterparty);
      await repo.call<int>('opening', {
        'requestId': 'open',
        'account': bank,
        'currency': 'TRY',
        'amount': '10000',
        'date': at(1)
      });
      await repo.call<int>('purchase', {
        'requestId': 'buy',
        'account': bank,
        'currency': 'TRY',
        'amount': '1100',
        'shares': [
          (account: party, cost: '1000', charge: '1050'),
          (account: other, cost: '100', charge: '110')
        ],
        'date': at(2),
      });
      final obligation = (await overview(repo, party)).obligations.single.id;
      final otherObligation =
          (await overview(repo, other)).obligations.single.id;
      final receipt = await repo.call<int>('transfer', {
        'requestId': 'keep-credit',
        'account': party,
        'currency': 'TRY',
        'targets': [(account: bank, amount: '1000')],
        'allocations': <int, int>{},
        'date': at(3),
      });
      expect((await overview(repo, party)).available, 100000);
      final before = await repo.call<LedgerSnapshot>('snapshot');
      final bankBefore = await statement(repo, bank);

      // Reject wrong party and excess while preserving all balances/credit.
      for (final allocations in [
        {otherObligation: 1},
        {obligation: 100001}
      ]) {
        await expectLater(
            repo.call<int>('allocate', {
              'requestId': 'invalid-$allocations',
              'account': party,
              'currency': 'TRY',
              'allocations': allocations,
              'date': at(4),
            }),
            throwsA(anything));
      }
      final allocated = await repo.call<int>('allocate', {
        'requestId': 'allocate',
        'account': party,
        'currency': 'TRY',
        'allocations': {obligation: 50000},
        'date': at(4),
      });
      expect((await overview(repo, party)).available, 50000);
      expect(
          (await overview(repo, party)).obligations.single.outstanding, 55000);
      final details = await repo
          .call<OperationDetails>('details', {'operation': allocated});
      expect(details.postings, isEmpty);
      expect(details.allocations.single.amount, 50000);
      expect(details.allocations.single.beneficiary, party);
      expect(details.allocations.single.currency, 'TRY');
      expect(details.allocations.single.creditOperation, receipt);
      var page = await statement(repo, party);
      expect(page.rows.first.operationId, allocated);
      expect(page.rows.first.amount, 0);
      expect(page.rows.first.balanceAfter, 5000);
      expect((await statement(repo, bank)).count, bankBefore.count);
      expect(
          (await statement(repo, other))
              .rows
              .where((r) => r.operationId == allocated),
          isEmpty);
      final during = await repo.call<LedgerSnapshot>('snapshot');
      expect(during.positions['TRY']!.owned, before.positions['TRY']!.owned);
      expect(during.reports['TRY']!.realizedMargin, 2381);

      final reversed = await repo.call<int>('reverse', {
        'requestId': 'reverse allocation',
        'operation': allocated,
        'date': at(5),
      });
      expect((await overview(repo, party)).available, 100000);
      expect(
          (await overview(repo, party)).obligations.single.outstanding, 105000);
      page = await statement(repo, party);
      expect(
          page.rows.take(2).map((r) => r.operationId), [reversed, allocated]);
      expect(
          page.rows
              .take(2)
              .every((r) => r.amount == 0 && r.balanceAfter == 5000),
          isTrue);
      expect(
          (await repo
                  .call<OperationDetails>('details', {'operation': allocated}))
              .reversedBy,
          reversed);
      expect(
          (await repo
                  .call<OperationDetails>('details', {'operation': reversed}))
              .postings,
          isEmpty);

      final again = await repo.call<int>('allocate', {
        'requestId': 'allocate again',
        'account': party,
        'currency': 'TRY',
        'allocations': {obligation: 100000},
        'date': at(6),
      });
      final cancelled = await repo.call<int>('partialCancel', {
        'requestId': 'partial',
        'obligation': obligation,
        'currency': 'TRY',
        'cost': '500',
        'charge': '525',
        'date': at(7),
      });
      var status = (await overview(repo, party)).obligations.single;
      expect(status.remainingCost, 50000);
      expect(status.remainingCharge, 52500);
      expect(status.refundableCost, 50000);
      expect(status.outstanding, 0);
      expect((await overview(repo, party)).available, 47500);
      expect(
          (await repo.call<LedgerSnapshot>('snapshot'))
              .reports['TRY']!
              .realizedMargin,
          2500);
      page = await statement(repo, party);
      expect(page.rows.where((r) => r.operationId == cancelled).single.amount,
          -52500);
      expect(page.rows.where((r) => r.operationId == again).single.amount, 0);

      // A cost-only cancellation has no cash posting, but is visible as one
      // linked audit row. No fictitious bank or unrelated customer activity.
      final costOnly = await repo.call<int>('partialCancel', {
        'requestId': 'cost-only',
        'obligation': obligation,
        'currency': 'TRY',
        'cost': '100',
        'charge': '0',
        'date': at(8),
      });
      expect(
          (await repo
                  .call<OperationDetails>('details', {'operation': costOnly}))
              .postings,
          isEmpty);
      page = await statement(repo, party);
      expect(
          page.rows.where((r) => r.operationId == costOnly).single.amount, 0);
      expect(page.rows.first.balanceAfter, -47500);
      expect(page.rows.map((r) => r.operationId).toSet().length, page.count);
      expect(
          (await statement(repo, bank))
              .rows
              .where((r) => r.operationId == costOnly),
          isEmpty);
      expect(
          (await statement(repo, other))
              .rows
              .where((r) => r.operationId == costOnly),
          isEmpty);

      final refund = await repo.call<int>('refund', {
        'requestId': 'real refund',
        'obligation': obligation,
        'account': bank,
        'currency': 'TRY',
        'amount': '300',
        'date': at(9),
      });
      status = (await overview(repo, party)).obligations.single;
      expect(status.refundedCost, 30000);
      expect(status.refundableCost, 30000);
      await expectLater(
          repo.call<int>('refund', {
            'requestId': 'excess refund',
            'obligation': obligation,
            'account': bank,
            'currency': 'TRY',
            'amount': '301',
            'date': at(10),
          }),
          throwsA(anything));
      await repo.call<int>('reverse', {
        'requestId': 'refund correction',
        'operation': refund,
        'date': at(11)
      });
      expect((await overview(repo, party)).obligations.single.refundableCost,
          60000);
      await repo.call<void>('audit');
      final direct = FinancialLedger.open(repo.ledgerPath);
      try {
        final ranged = direct.accountStatement(AccountPosition(party, 'TRY'),
            from: at(4), toExclusive: at(8), newestFirst: false);
        expect(ranged.map((r) => r.operationId),
            [allocated, reversed, again, cancelled]);
        expect(ranged.first.balanceAfter, 5000);
        expect(ranged.last.balanceAfter, -47500);
      } finally {
        direct.close();
      }
    } finally {
      root.deleteSync(recursive: true);
    }
  });

  test(
      'worker FX fee uses separately paid owned account and currency, net profit once and survives backup',
      () async {
    final root = Directory.systemTemp.createTempSync('cashlens-adv-fee-');
    final repo = WorkspaceRepository(p.join(root.path, 'book'));
    try {
      await repo.call<void>('initialize',
          {'currency': CurrencySpec(code: 'TRY', name: 'Lira', exponent: 2)});
      await repo.call<void>('currency',
          {'value': CurrencySpec(code: 'TOMAN', name: 'Toman', exponent: 0)});
      final bank = await account(repo, 'Bank', AccountKind.owned);
      final cash = await account(repo, 'Cash', AccountKind.owned);
      final party = await account(repo, 'Party', AccountKind.counterparty);
      final fx =
          await account(repo, 'Exchange', AccountKind.counterparty, 'TOMAN');
      await repo.call<int>('opening', {
        'requestId': 'bank',
        'account': bank,
        'currency': 'TRY',
        'amount': '10000',
        'date': at(1)
      });
      await repo.call<int>('opening', {
        'requestId': 'cash',
        'account': cash,
        'currency': 'TRY',
        'amount': '20',
        'date': at(1)
      });
      await repo.call<int>('purchase', {
        'requestId': 'purchase',
        'account': bank,
        'currency': 'TRY',
        'amount': '1000',
        'shares': [(account: party, cost: '1000', charge: '1050')],
        'date': at(2),
      });
      await repo.call<int>('exchange', {
        'requestId': 'settle',
        'account': party,
        'currency': 'TRY',
        'targets': [
          (
            account: fx,
            currency: 'TOMAN',
            source: '1050',
            destination: '6300000'
          )
        ],
        'date': at(3),
      });
      final converted = {
        'account': fx,
        'currency': 'TOMAN',
        'targets': [
          (
            account: bank,
            currency: 'TRY',
            source: '6300000',
            destination: '1070'
          )
        ],
        'date': at(4),
      };
      await expectLater(
          repo.call<int>('exchange', {
            ...converted,
            'requestId': 'invalid',
            'fee': (account: party, currency: 'TRY', amount: '5'),
          }),
          throwsA(anything));
      final op = await repo.call<int>('exchange', {
        ...converted,
        'requestId': 'fx and fee',
        'fee': (account: cash, currency: 'TRY', amount: '5'),
      });
      var snapshot = await repo.call<LedgerSnapshot>('snapshot');
      int balance(int id) =>
          snapshot.accounts.singleWhere((a) => a.id == id).balances['TRY'] ?? 0;
      expect(balance(bank), 1007000);
      expect(balance(cash), 1500);
      expect(snapshot.positions['TOMAN']!.receivable, 0);
      expect(snapshot.reports['TRY']!.realizedMargin, 5000);
      expect(snapshot.reports['TRY']!.realizedFx, 1500);
      expect(snapshot.reports['TRY']!.fxFees, 500);
      expect(snapshot.reports['TRY']!.realizedNet, 6500);
      final details =
          await repo.call<OperationDetails>('details', {'operation': op});
      expect(
          details.postings
              .where((p) => p.internalRole == 'fxFee')
              .single
              .amount,
          500);
      expect(
          details.postings.where((p) => p.account == cash).single.amount, -500);
      final backup = p.join(root.path, 'backup.sqlite');
      await repo.call<void>('export', {'destination': backup});
      final restored = WorkspaceRepository(p.join(root.path, 'restored'));
      await restored.call<void>('restoreFresh', {'source': backup});
      expect(
          (await restored.call<LedgerSnapshot>('snapshot'))
              .reports['TRY']!
              .fxFees,
          500);
      await restored.call<void>('audit');
      await repo.call<int>('reverse',
          {'requestId': 'reverse fx', 'operation': op, 'date': at(5)});
      snapshot = await repo.call<LedgerSnapshot>('snapshot');
      expect(balance(bank), 900000);
      expect(balance(cash), 2000);
      expect(snapshot.positions['TOMAN']!.receivable, 6300000);
      expect(snapshot.reports['TRY']!.realizedFx, 0);
      expect(snapshot.reports['TRY']!.fxFees, 0);
      await repo.call<void>('audit');
    } finally {
      root.deleteSync(recursive: true);
    }
  });
}
