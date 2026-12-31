import 'dart:io';

import 'package:cash_lens/logic/financial_core/ledger.dart';
import 'package:cash_lens/logic/financial_core/workspace_repository.dart';
import 'package:cash_lens/presentation/financial_core/workspace_app.dart';
import 'package:cash_lens/presentation/financial_core/workspace_preferences.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

void main() {
  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 150; i++) {
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump(const Duration(milliseconds: 35));
      if (i > 12 &&
          find.byType(LinearProgressIndicator).evaluate().isEmpty &&
          !tester.binding.hasScheduledFrame) {
        break;
      }
    }
    await tester.pumpAndSettle();
  }

  testWidgets('each cost-only cancellation shows its own amount in history',
      (tester) async {
    final root =
        Directory.systemTemp.createTempSync('cashlens-cancel-details-');
    final repo = WorkspaceRepository(p.join(root.path, 'ledger'));
    try {
      final ids = (await tester.runAsync(() async {
        await repo.call<void>('initialize',
            {'currency': CurrencySpec(code: 'TRY', name: 'Lira', exponent: 2)});
        final bank = await repo.call<int>('account',
            {'name': 'Bank', 'kind': AccountKind.owned, 'currency': 'TRY'});
        final party = await repo.call<int>('account', {
          'name': 'Party',
          'kind': AccountKind.counterparty,
          'currency': 'TRY'
        });
        await repo.call<int>('opening', {
          'requestId': 'opening',
          'account': bank,
          'currency': 'TRY',
          'amount': '1000',
          'date': DateTime.utc(2024, 1, 1)
        });
        await repo.call<int>('purchase', {
          'requestId': 'purchase',
          'account': bank,
          'currency': 'TRY',
          'amount': '100',
          'shares': [(account: party, cost: '100', charge: '120')],
          'date': DateTime.utc(2024, 1, 2)
        });
        final obligations = await repo.call<List<ObligationStatus>>(
            'obligations', {'account': party, 'currency': 'TRY'});
        final ids = <int>[];
        for (final (days, cost) in [(3, '10'), (4, '20')]) {
          ids.add(await repo.call<int>('partialCancel', {
            'requestId': 'cancel-$days',
            'obligation': obligations.single.id,
            'currency': 'TRY',
            'cost': cost,
            'charge': '0',
            'date': DateTime.utc(2024, 1, days),
          }));
        }
        for (var i = 0; i < ids.length; i++) {
          final d = await repo
              .call<OperationDetails>('details', {'operation': ids[i]});
          expect(d.postings, isEmpty);
          expect(d.cancellation!.cost, [1000, 2000][i]);
          expect(d.cancellation!.charge, 0);
          expect(d.charges.single.cancelledCost, 3000);
        }
        await repo.call<void>('audit');
        return ids;
      }))!;
      expect(ids.length, 2);
      await tester.binding.setSurfaceSize(const Size(390, 840));
      await tester.pumpWidget(LedgerWorkspaceApp(repository: repo));
      await settle(tester);
      await tester.tap(find.text('حساب‌ها'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Party'));
      await settle(tester);
      final cancellations = find.widgetWithText(ListTile, 'لغو خرید');
      expect(cancellations, findsNWidgets(2));
      for (final (index, cost) in [(0, '20.00 TRY'), (1, '10.00 TRY')]) {
        await tester.tap(cancellations.at(index));
        await settle(tester);
        final label = find.text('بهای خرید لغوشده');
        await tester.ensureVisible(label);
        await tester.pumpAndSettle();
        expect(label, findsOneWidget);
        expect(find.text(cost), findsOneWidget);
        expect(find.text('مبلغ فروش لغوشده'), findsOneWidget);
        expect(tester.takeException(), isNull);
        Navigator.of(tester.element(label)).pop();
        await settle(tester);
      }
    } finally {
      await tester.pumpWidget(const SizedBox());
      await tester.binding.setSurfaceSize(null);
      root.deleteSync(recursive: true);
    }
  });

  testWidgets('overflow in a dashboard report leaves accounts accessible',
      (tester) async {
    final root =
        Directory.systemTemp.createTempSync('cashlens-dashboard-range-');
    final repo = WorkspaceRepository(p.join(root.path, 'ledger'));
    try {
      final now = DateTime.now();
      final today = DateTime(now.year, now.month, now.day);
      await tester.runAsync(() async {
        await repo.call<void>('initialize',
            {'currency': CurrencySpec(code: 'TRY', name: 'Lira', exponent: 0)});
        final bank = await repo.call<int>('account',
            {'name': 'Bank', 'kind': AccountKind.owned, 'currency': 'TRY'});
        final expense = await repo.call<int>('expense', {
          'requestId': 'expense',
          'account': bank,
          'currency': 'TRY',
          'amount': '1',
          'date': today.subtract(const Duration(days: 1))
        });
        await repo.call<int>('reverse',
            {'requestId': 'reverse', 'operation': expense, 'date': today});
        await repo.call<int>('income', {
          'requestId': 'income',
          'account': bank,
          'currency': 'TRY',
          'amount': MinorUnits.max.toString(),
          'date': today
        });
        await repo.call<void>('audit');
        final snapshot = await repo.call<LedgerSnapshot>('snapshot',
            {'from': today, 'toExclusive': today.add(const Duration(days: 1))});
        expect(snapshot.reports.containsKey('TRY'), isFalse);
        expect(snapshot.accounts.single.balances['TRY'], MinorUnits.max);
      });
      await tester.binding.setSurfaceSize(const Size(390, 840));
      await tester.pumpWidget(LedgerWorkspaceApp(repository: repo));
      await settle(tester);
      await tester.tap(find.widgetWithText(ChoiceChip, 'امروز'));
      await settle(tester);
      expect(find.textContaining('مبلغ گزارش از محدوده'), findsOneWidget);
      await tester.tap(find.text('حساب‌ها'));
      await tester.pumpAndSettle();
      expect(find.text('Bank'), findsOneWidget);
      expect(tester.takeException(), isNull);
    } finally {
      await tester.pumpWidget(const SizedBox());
      await tester.binding.setSurfaceSize(null);
      root.deleteSync(recursive: true);
    }
  });
  testWidgets('German decimal comma stores one and a half units, not 150',
      (tester) async {
    final root =
        Directory.systemTemp.createTempSync('cashlens-decimal-locale-');
    final repo = WorkspaceRepository(p.join(root.path, 'ledger'));
    final prefs = WorkspacePreferences()..update(language: 'de');
    try {
      await tester.runAsync(() async {
        await repo.call<void>('initialize',
            {'currency': CurrencySpec(code: 'TRY', name: 'Lira', exponent: 2)});
        await repo.call<int>('account',
            {'name': 'Bank', 'kind': AccountKind.owned, 'currency': 'TRY'});
      });
      await tester.binding.setSurfaceSize(const Size(390, 840));
      await tester
          .pumpWidget(LedgerWorkspaceApp(repository: repo, preferences: prefs));
      await settle(tester);
      await tester.tap(find.text(prefs.translate('ثبت تراکنش')));
      await tester.pumpAndSettle();
      final amount = find.widgetWithText(TextField, prefs.translate('مبلغ'));
      await tester.ensureVisible(amount);
      await tester.showKeyboard(amount);
      final controller = tester.widget<TextField>(amount).controller!;
      for (final char in ['1', ',', '5', '0']) {
        final next = controller.text + char;
        tester.testTextInput.updateEditingValue(TextEditingValue(
            text: next,
            selection: TextSelection.collapsed(offset: next.length)));
        await tester.pumpAndSettle();
      }
      expect(controller.text, '1.50');
      final save = find.widgetWithText(FilledButton, prefs.translate('ثبت'));
      await tester.ensureVisible(save);
      await tester.tap(save);
      await settle(tester);
      final snapshot =
          (await tester.runAsync(() => repo.call<LedgerSnapshot>('snapshot')))!;
      expect(snapshot.positions['TRY']!.owned, 150);
      expect(tester.takeException(), isNull);
    } finally {
      await tester.pumpWidget(const SizedBox());
      await tester.binding.setSurfaceSize(null);
      prefs.dispose();
      root.deleteSync(recursive: true);
    }
  });
}
