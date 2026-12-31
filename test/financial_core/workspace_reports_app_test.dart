import 'dart:io';
import 'package:cash_lens/logic/financial_core/ledger.dart';
import 'package:cash_lens/logic/financial_core/workspace_repository.dart';
import 'package:cash_lens/presentation/financial_core/workspace_app.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

void main() {
  testWidgets(
      'reports show real monthly flows, category and currency filters at narrow RTL width',
      (tester) async {
    final dir = Directory.systemTemp.createTempSync('cashlens-report-ui-');
    late WorkspaceRepository repo;
    late int categoryA;
    try {
      await tester.runAsync(() async {
        repo = WorkspaceRepository(p.join(dir.path, 'book'));
        await repo.call<void>('initialize', {
          'currency':
              CurrencySpec(code: 'TRY', name: 'Lira fixture', exponent: 2)
        });
        await repo.call<void>('currency', {
          'value':
              CurrencySpec(code: 'USD', name: 'Dollar fixture', exponent: 2)
        });
        final bank = await repo.call<int>('account',
            {'name': 'Bank', 'kind': AccountKind.owned, 'currency': 'TRY'});
        final dollars = await repo.call<int>('account',
            {'name': 'Dollar', 'kind': AccountKind.owned, 'currency': 'USD'});
        categoryA = await repo.call<int>('category', {'name': 'Category A'});
        final categoryB =
            await repo.call<int>('category', {'name': 'Category B'});
        final now = DateTime.now();
        final date = DateTime(now.year, now.month, 1, 12);
        final previous = DateTime(now.year, now.month - 1, 1, 12);
        Future<void> entry(String id, String kind, int account, String currency,
            String amount, int category, DateTime date) async {
          await repo.call<int>(kind, {
            'requestId': id,
            'account': account,
            'currency': currency,
            'amount': amount,
            'category': category,
            'date': date
          });
        }

        await entry('prev', 'income', bank, 'TRY', '50', categoryA, previous);
        await entry('a', 'income', bank, 'TRY', '100', categoryA, date);
        await entry('b', 'income', bank, 'TRY', '25', categoryB, date);
        await entry('spend', 'expense', bank, 'TRY', '20', categoryA, date);
        await entry('foreign', 'income', dollars, 'USD', '70', categoryB, date);
      });
      await tester.binding.setSurfaceSize(const Size(320, 640));
      tester.binding.platformDispatcher.textScaleFactorTestValue = 1.3;
      Future<void> waitFor(Finder finder) async {
        for (var i = 0; i < 180; i++) {
          await tester.runAsync(
              () => Future<void>.delayed(const Duration(milliseconds: 20)));
          await tester.pump(const Duration(milliseconds: 30));
          if (finder.evaluate().isNotEmpty) return;
        }
        expect(finder, findsWidgets);
      }

      await tester.pumpWidget(LedgerWorkspaceApp(repository: repo));
      await waitFor(find.text('گزارش‌ها'));
      await tester.ensureVisible(find.text('گزارش‌ها'));
      await tester.tap(find.text('گزارش‌ها'));
      await waitFor(find.text('نمودار عایدی و هزینه'));
      expect(find.text('125.00 TRY'), findsWidgets);
      expect(find.text('105.00 TRY'), findsWidgets);
      expect(find.text('50.00 TRY'), findsWidgets);
      expect(find.byKey(const ValueKey('report-bar-0')), findsOneWidget);
      final yearChip = find.widgetWithText(ChoiceChip, 'امسال');
      await tester.scrollUntilVisible(yearChip, -160,
          scrollable: find.byType(Scrollable).first);
      await tester.ensureVisible(yearChip);
      await tester.pumpAndSettle();
      await tester.tap(yearChip.hitTestable());
      await tester.pump();
      await waitFor(find.text('نمودار عایدی و هزینه'));
      expect(find.byKey(const ValueKey('report-bar-11')), findsOneWidget);
      expect(find.byKey(const ValueKey('report-bar-12')), findsNothing);
      final annualIncome =
          DateTime.now().month == 1 ? '125.00 TRY' : '175.00 TRY';
      expect(find.text(annualIncome), findsWidgets);
      final monthChip = find.widgetWithText(ChoiceChip, 'این ماه');
      await tester.scrollUntilVisible(monthChip, -160,
          scrollable: find.byType(Scrollable).first);
      await tester.ensureVisible(monthChip);
      await tester.pumpAndSettle();
      await tester.tap(monthChip.hitTestable());
      await tester.pump();
      await waitFor(find.text('125.00 TRY'));
      await tester.pumpAndSettle();
      final category = find.byKey(const ValueKey('report-category-0'));
      await tester.ensureVisible(category);
      await tester.tap(category);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Category A').last);
      await waitFor(find.text('80.00 TRY'));
      await tester.pumpAndSettle();
      expect(
          find.byKey(ValueKey('report-category-$categoryA')), findsOneWidget);
      final currency = find.byKey(const ValueKey('report-currency'));
      await tester.scrollUntilVisible(currency, -160,
          scrollable: find.byType(Scrollable).first);
      await tester.tap(currency);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Dollar fixture (USD)').last);
      await waitFor(find.text('0.00 USD'));
      await tester.pumpAndSettle();
      final filtered = find.byKey(ValueKey('report-category-$categoryA'));
      await tester.scrollUntilVisible(filtered, -160,
          scrollable: find.byType(Scrollable).first);
      await tester.tap(filtered);
      await tester.pumpAndSettle();
      await tester.tap(find.text('همه').last);
      await waitFor(find.text('70.00 USD'));
      expect(tester.takeException(), isNull);
    } finally {
      tester.binding.platformDispatcher.clearTextScaleFactorTestValue();
      await tester.binding.setSurfaceSize(null);
      await tester.pumpWidget(const SizedBox());
      await tester.runAsync(() async => dir.deleteSync(recursive: true));
    }
  });
}
