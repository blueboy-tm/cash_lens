import 'dart:io';
import 'package:cash_lens/logic/financial_core/ledger.dart';
import 'package:cash_lens/logic/financial_core/workspace_repository.dart';
import 'package:cash_lens/presentation/base/theme/cash_lens_theme.dart';
import 'package:cash_lens/presentation/financial_core/workspace_app.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

void main() {
  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 140; i++) {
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

  for (final layout in [
    (size: const Size(360, 760), scale: 1.0),
    (size: const Size(320, 640), scale: 1.3),
    (size: const Size(1200, 720), scale: 1.0)
  ]) {
    testWidgets(
        'balance and form layout at ${layout.size}, scale ${layout.scale}',
        (tester) async {
      await tester.binding.setSurfaceSize(layout.size);
      tester.platformDispatcher.textScaleFactorTestValue = layout.scale;
      final temp = Directory.systemTemp.createTempSync('cash-lens-visual-');
      final repo = WorkspaceRepository(p.join(temp.path, 'v2'));
      try {
        await tester.runAsync(() async {
          await repo.call<void>('initialize', {
            'currency': CurrencySpec(code: 'TRY', name: 'لیر', exponent: 2)
          });
          await repo.call<void>('currency',
              {'value': CurrencySpec(code: 'IRT', name: 'تومان', exponent: 0)});
          final bank = await repo.call<int>('account', {
            'name': 'بانک نمونه',
            'kind': AccountKind.owned,
            'currency': 'TRY'
          });
          final a = await repo.call<int>('account', {
            'name': 'طرف‌حساب طلبکار از من',
            'kind': AccountKind.counterparty,
            'currency': 'TRY'
          });
          final b = await repo.call<int>('account', {
            'name': 'طرف‌حساب بدهکار',
            'kind': AccountKind.counterparty,
            'currency': 'TRY'
          });
          await repo.call<int>('account', {
            'name': 'طرف‌حساب صفر',
            'kind': AccountKind.counterparty,
            'currency': 'TRY'
          });
          await repo.call<int>('opening', {
            'account': bank,
            'currency': 'TRY',
            'amount': '1000000000.00',
            'requestId': 'bank'
          });
          await repo.call<int>('opening', {
            'account': a,
            'currency': 'TRY',
            'amount': '-5000',
            'requestId': 'a'
          });
          await repo.call<int>('opening', {
            'account': b,
            'currency': 'TRY',
            'amount': '5250',
            'requestId': 'b'
          });
          await repo.call<int>('opening', {
            'account': b,
            'currency': 'IRT',
            'amount': '90000000',
            'requestId': 'b-irt'
          });
          await repo.call<int>(
              'category', {'name': 'دسته‌بندی بسیار طولانی برای تست'});
        });
        await tester.pumpWidget(LedgerWorkspaceApp(repository: repo));
        await settle(tester);
        expect(tester.takeException(), isNull);
        await tester.tap(find.text('تنظیمات'));
        await tester.pumpAndSettle();
        final backup =
            find.widgetWithText(OutlinedButton, 'گرفتن فایل پشتیبان دفتر');
        final audit = find.widgetWithText(OutlinedButton, 'بررسی سلامت دفتر');
        await tester.scrollUntilVisible(audit, 200,
            scrollable: find.byType(Scrollable).first);
        expect(tester.getRect(audit).top - tester.getRect(backup).bottom,
            greaterThanOrEqualTo(8));
        expect(tester.takeException(), isNull);
        await tester.tap(find.text('حساب‌ها'));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        await tester.scrollUntilVisible(find.text('5,250.00 TRY'), 140,
            scrollable: find.byType(Scrollable).first);
        expect(
            tester.widget<Text>(find.text('5,250.00 TRY').first).style!.color,
            CashLensTheme.positive);
        expect(find.text('طلب من'), findsWidgets);
        await tester.scrollUntilVisible(find.text('0.00 TRY'), 140,
            scrollable: find.byType(Scrollable).first);
        expect(tester.widget<Text>(find.text('0.00 TRY').first).style!.color,
            CashLensTheme.muted);
        await tester.scrollUntilVisible(find.text('-5,000.00 TRY'), 140,
            scrollable: find.byType(Scrollable).first);
        expect(
            tester.widget<Text>(find.text('-5,000.00 TRY').first).style!.color,
            CashLensTheme.negative);
        expect(find.text('بدهی من'), findsWidgets);
        await tester.scrollUntilVisible(find.text('طرف‌حساب بدهکار'), -140,
            scrollable: find.byType(Scrollable).first);
        await tester.ensureVisible(find.text('طرف‌حساب بدهکار'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('طرف‌حساب بدهکار'));
        await settle(tester);
        expect(tester.takeException(), isNull);
        expect(find.text('طلب من'), findsWidgets);
        final summary = find.byKey(const ValueKey('statement-balance-summary'));
        expect(summary, findsOneWidget);
        expect(find.descendant(of: summary, matching: find.byType(Wrap)),
            findsOneWidget);
        expect(
            find.descendant(of: summary, matching: find.text('5,250.00 TRY')),
            findsOneWidget);
        await tester.tap(find.text('ثبت تراکنش'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('عملیات بیشتر'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('تبدیل ارز'));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        // Inspect lower fields as well, including optional category and action.
        await tester.scrollUntilVisible(find.text('تاریخ تراکنش'), 240,
            scrollable: find.byType(Scrollable).first);
        expect(tester.takeException(), isNull);
      } finally {
        await tester.pumpWidget(const SizedBox());
        tester.platformDispatcher.clearTextScaleFactorTestValue();
        await tester.binding.setSurfaceSize(null);
        temp.deleteSync(recursive: true);
      }
    });
  }
}
