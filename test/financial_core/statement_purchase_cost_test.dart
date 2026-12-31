import 'dart:io';

import 'package:cash_lens/logic/financial_core/ledger.dart';
import 'package:cash_lens/logic/financial_core/workspace_repository.dart';
import 'package:cash_lens/presentation/financial_core/workspace_app.dart';
import 'package:cash_lens/presentation/financial_core/workspace_preferences.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import '../support/test_database.dart';

void main() {
  setUpAll(configureTestSqlite);

  test('original cost is grouped per beneficiary, not the full bank debit', () {
    final l = FinancialLedger.memory();
    try {
      l.addCurrency(CurrencySpec(code: 'TRY', name: 'Lira', exponent: 2));
      final bank =
          AccountPosition(l.createAccount('Bank', AccountKind.owned), 'TRY');
      final first = AccountPosition(
          l.createAccount('First', AccountKind.counterparty), 'TRY');
      final second = AccountPosition(
          l.createAccount('Second', AccountKind.counterparty), 'TRY');
      final at = DateTime.utc(2026);
      l.openPosition(
          requestId: 'open', position: bank, amount: 100000, date: at);
      final op = l.purchase(
          requestId: 'split',
          funding: bank,
          totalCost: 30000,
          label: 'Sample purchase',
          date: at.add(const Duration(days: 1)),
          shares: [
            PurchaseShare(counterparty: first, cost: 10000, charge: 10500),
            PurchaseShare(counterparty: second, cost: 15000, charge: 16000),
            PurchaseShare(counterparty: first, cost: 5000, charge: 5200),
          ]);
      l.transfer(
          requestId: 'payment',
          from: first,
          to: bank,
          amount: 1000,
          date: at.add(const Duration(days: 2)));
      for (final search in [false, true]) {
        final row = l
            .accountStatementPage(first,
                pageSize: 1,
                page: search ? 1 : 2,
                matches:
                    search ? (_, label) => label == 'Sample purchase' : null)
            .rows
            .single;
        expect(row.operationId, op);
        expect((row.amount, row.purchaseCost, row.balanceAfter),
            (15700, 15000, 15700));
      }
      expect(l.accountStatement(first).last.purchaseCost, 15000);
      expect(l.accountStatement(first).first.purchaseCost, isNull);
      expect(l.accountStatementPage(second).rows.single.purchaseCost, 15000);
      final bankRow =
          l.accountStatement(bank).singleWhere((r) => r.operationId == op);
      expect((bankRow.amount, bankRow.purchaseCost), (-30000, null));
      expect(l.balance(first), 14700);
      l.verifyIntegrity();
    } finally {
      l.close();
    }
  });

  for (final language in ['fa', 'en']) {
    testWidgets('compact original amount on purchase cards in $language',
        (tester) async {
      final temp = Directory.systemTemp.createTempSync('statement-cost-');
      final repo = WorkspaceRepository(p.join(temp.path, 'book'));
      final prefs = WorkspacePreferences(documents: temp.path)
        ..update(language: language);
      await tester.binding.setSurfaceSize(const Size(320, 740));
      tester.platformDispatcher.textScaleFactorTestValue = 1.25;
      addTearDown(() async {
        await tester.binding.setSurfaceSize(null);
        tester.platformDispatcher.clearTextScaleFactorTestValue();
      });
      Future<void> waitFor(Finder finder) async {
        for (var i = 0; i < 180; i++) {
          await tester.runAsync(
              () => Future<void>.delayed(const Duration(milliseconds: 20)));
          await tester.pump(const Duration(milliseconds: 30));
          if (finder.evaluate().isNotEmpty) return;
        }
        expect(finder, findsWidgets);
      }

      Finder card(String title) => find
          .ancestor(of: find.text(title), matching: find.byType(Card))
          .first;
      Finder within(String title, String content) =>
          find.descendant(of: card(title), matching: find.text(content));
      try {
        await tester.runAsync(() async {
          await repo.call<void>('initialize', {
            'currency': CurrencySpec(code: 'TRY', name: 'Lira', exponent: 2)
          });
          final bank = await repo.call<int>('account',
              {'name': 'Bank', 'kind': AccountKind.owned, 'currency': 'TRY'});
          final a = await repo.call<int>('account', {
            'name': 'Customer A',
            'kind': AccountKind.counterparty,
            'currency': 'TRY'
          });
          final b = await repo.call<int>('account', {
            'name': 'Customer B',
            'kind': AccountKind.counterparty,
            'currency': 'TRY'
          });
          await repo.call<int>('purchase', {
            'requestId': 'multi',
            'account': bank,
            'currency': 'TRY',
            'amount': '300',
            'label': 'Split purchase',
            'shares': [
              (account: a, cost: '100', charge: '105'),
              (account: b, cost: '200', charge: '220')
            ],
            'date': DateTime.utc(2026, 1, 1),
          });
          await repo.call<int>('purchase', {
            'requestId': 'equal',
            'account': bank,
            'currency': 'TRY',
            'amount': '40',
            'label': 'At cost',
            'shares': [(account: a, cost: '40', charge: '40')],
            'date': DateTime.utc(2026, 1, 2),
          });
        });
        await tester.pumpWidget(
            LedgerWorkspaceApp(repository: repo, preferences: prefs));
        await waitFor(find.text(prefs.translate('حساب‌ها')));
        await tester.tap(find.text(prefs.translate('حساب‌ها')));
        await waitFor(find.text('Customer A'));
        await tester.tap(find.text('Customer A'));
        await waitFor(find.text('At cost'));
        await tester.scrollUntilVisible(find.text('Split purchase'), 100,
            scrollable: find.byType(Scrollable).first);
        await tester.pumpAndSettle();
        final label = prefs.translate('بهای خرید');
        expect(within('Split purchase', label), findsOneWidget);
        expect(within('Split purchase', '100.00 TRY'), findsOneWidget);
        expect(within('Split purchase', '105.00 TRY'), findsWidgets);
        expect(within('Split purchase', '200.00 TRY'), findsNothing);
        expect(within('At cost', label), findsNothing);
        final small =
            tester.widget<Text>(within('Split purchase', '100.00 TRY'));
        final primary =
            tester.widget<Text>(within('Split purchase', '105.00 TRY').first);
        expect(small.style!.fontWeight, isNot(FontWeight.w700));
        expect(primary.style!.fontWeight, FontWeight.w700);
        expect(tester.takeException(), isNull);
      } finally {
        await tester.pumpWidget(const SizedBox());
        prefs.dispose();
        await tester.runAsync(() async => temp.deleteSync(recursive: true));
      }
    });
  }
}
