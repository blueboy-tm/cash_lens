import 'dart:io';
import 'package:cash_lens/logic/financial_core/ledger.dart';
import 'package:cash_lens/logic/financial_core/workspace_repository.dart';
import 'package:cash_lens/presentation/financial_core/workspace_app.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

void main() {
  Future<void> waitFor(WidgetTester tester, Finder target) async {
    for (var i = 0; i < 150; i++) {
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump(const Duration(milliseconds: 30));
      if (target.evaluate().isNotEmpty) return;
    }
    expect(target, findsWidgets);
  }

  testWidgets(
      'real workspace dashboard, form error, deposit and persisted statement',
      (tester) async {
    final temp = Directory.systemTemp.createTempSync('cashlens-v2-widget-');
    final repo = WorkspaceRepository(p.join(temp.path, 'v2'));
    try {
      await tester.runAsync(() async {
        await repo.call<void>('initialize',
            {'currency': CurrencySpec(code: 'TRY', name: 'Lira', exponent: 2)});
        await repo.call<int>('account',
            {'name': 'Bank', 'kind': AccountKind.owned, 'currency': 'TRY'});
      });
      await tester.pumpWidget(LedgerWorkspaceApp(repository: repo));
      await waitFor(tester, find.text('ثبت تراکنش'));
      await tester.tap(find.text('ثبت تراکنش'));
      await tester.pumpAndSettle();
      final amount = find.widgetWithText(TextField, 'مبلغ');
      await tester.ensureVisible(amount);
      await tester.enterText(amount, '۱٫۰۰۱');
      await tester.ensureVisible(find.widgetWithText(FilledButton, 'ثبت'));
      await tester.tap(find.widgetWithText(FilledButton, 'ثبت'));
      await tester.pumpAndSettle();
      expect(find.textContaining('precision'), findsOneWidget);
      await tester.ensureVisible(amount);
      await tester.enterText(amount, '۱۲۳٫۴۵');
      await tester.ensureVisible(find.widgetWithText(FilledButton, 'ثبت'));
      await tester.tap(find.widgetWithText(FilledButton, 'ثبت'));
      await waitFor(tester, find.text('123.45 TRY'));
      await tester.pumpAndSettle();
      expect(find.text('123.45 TRY'), findsWidgets);
      expect(find.text('درآمد مستقیم'), findsOneWidget);
      expect(find.text('کل عایدی قطعی'), findsOneWidget);
      expect(find.text('خالص پس از هزینه'), findsOneWidget);
      await tester.tap(find.text('حساب‌ها'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Bank'));
      await waitFor(tester, find.text('واریز'));
      expect(find.text('123.45 TRY'), findsWidgets);
      final snapshot =
          await tester.runAsync(() => repo.call<LedgerSnapshot>('snapshot'));
      expect(snapshot!.positions['TRY']!.owned, 12345);
      expect(tester.takeException(), isNull);
    } finally {
      await tester.pumpWidget(const SizedBox());
      temp.deleteSync(recursive: true);
    }
  });
}
