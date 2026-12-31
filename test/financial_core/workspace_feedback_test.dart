import 'dart:io';
import 'package:cash_lens/logic/financial_core/ledger.dart';
import 'package:cash_lens/logic/financial_core/workspace_repository.dart';
import 'package:cash_lens/presentation/financial_core/workspace_app.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

void main() {
  Future<void> settleWorker(WidgetTester tester) async {
    for (var i = 0; i < 150; i++) {
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump(const Duration(milliseconds: 30));
      if (i > 12 &&
          find.byType(LinearProgressIndicator).evaluate().isEmpty &&
          !tester.binding.hasScheduledFrame) {
        break;
      }
    }
    await tester.pumpAndSettle();
  }

  Future<void> choose(WidgetTester tester, Finder dropdown, String text) async {
    await tester.ensureVisible(dropdown);
    await tester.tap(dropdown);
    await tester.pumpAndSettle();
    await tester.tap(find.text(text).last);
    await tester.pumpAndSettle();
  }

  testWidgets(
      'edit mistaken empty account and delete another through the visible UI',
      (tester) async {
    final temp =
        Directory.systemTemp.createTempSync('cashlens-feedback-account-');
    final repo = WorkspaceRepository(p.join(temp.path, 'v2'));
    try {
      await tester.runAsync(() async {
        await repo.call<void>('initialize',
            {'currency': CurrencySpec(code: 'TRY', name: 'Lira', exponent: 2)});
        await repo.call<int>('account',
            {'name': 'Mistake', 'kind': AccountKind.owned, 'currency': 'TRY'});
        await repo.call<int>('account',
            {'name': 'Remove', 'kind': AccountKind.owned, 'currency': 'TRY'});
      });
      await tester.pumpWidget(LedgerWorkspaceApp(repository: repo));
      await settleWorker(tester);
      await tester.tap(find.text('حساب‌ها'));
      await tester.pumpAndSettle();
      Finder menu(String name) => find.descendant(
          of: find.ancestor(
              of: find.text(name), matching: find.byType(ListTile)),
          matching: find.byType(PopupMenuButton<String>));
      await tester.tap(menu('Mistake'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('ویرایش حساب'));
      await tester.pumpAndSettle();
      await choose(tester, find.byType(DropdownButtonFormField<AccountKind>),
          'طرف‌حساب (طلب و بدهی)');
      await tester.enterText(
          find.widgetWithText(TextField, 'نام حساب'), 'Person');
      await tester.tap(find.widgetWithText(FilledButton, 'ثبت'));
      await settleWorker(tester);
      expect(find.text('Person'), findsOneWidget);
      await tester.tap(menu('Remove'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('حذف حساب'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'حذف'));
      await settleWorker(tester);
      final snapshot =
          await tester.runAsync(() => repo.call<LedgerSnapshot>('snapshot'));
      expect(snapshot!.accounts.single.name, 'Person');
      expect(snapshot.accounts.single.kind, AccountKind.counterparty);
      expect(tester.takeException(), isNull);
    } finally {
      await tester.pumpWidget(const SizedBox());
      temp.deleteSync(recursive: true);
    }
  });
  testWidgets(
      'rate plus destination amount computes partial FX and preserves remaining debt',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(440, 950));
    final temp = Directory.systemTemp.createTempSync('cashlens-feedback-rate-');
    final repo = WorkspaceRepository(p.join(temp.path, 'v2'));
    try {
      await tester.runAsync(() async {
        await repo.call<void>('initialize',
            {'currency': CurrencySpec(code: 'TRY', name: 'Lira', exponent: 2)});
        await repo.call<void>('currency',
            {'value': CurrencySpec(code: 'TOMAN', name: 'Toman', exponent: 0)});
        await repo.call<int>('account',
            {'name': 'Bank', 'kind': AccountKind.owned, 'currency': 'TRY'});
        final c = await repo.call<int>('account', {
          'name': 'Exchange',
          'kind': AccountKind.counterparty,
          'currency': 'TOMAN'
        });
        await repo.call<int>('opening', {
          'account': c,
          'currency': 'TOMAN',
          'requestId': 'fixture',
          'amount': '60000000'
        });
      });
      await tester.pumpWidget(LedgerWorkspaceApp(repository: repo));
      await settleWorker(tester);
      await tester.tap(find.text('حساب‌ها'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Exchange'));
      await settleWorker(tester);
      await tester.tap(find.text('ثبت تراکنش'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('عملیات بیشتر'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('تبدیل ارز'));
      await tester.pumpAndSettle();
      await choose(
          tester,
          find.widgetWithText(DropdownButtonFormField<int>, 'حساب مقصد'),
          'Bank');
      await choose(
          tester,
          find.widgetWithText(DropdownButtonFormField<String>, 'ارز مقصد'),
          'Lira');
      await choose(
          tester,
          find.widgetWithText(
              DropdownButtonFormField<String>, 'روش وارد کردن مبالغ'),
          'مبلغ دریافتی + نرخ');
      final rate = find.widgetWithText(TextField, 'نرخ توافقی');
      await tester.ensureVisible(rate);
      await tester.enterText(rate, '۵۹۰۰');
      final received =
          find.widgetWithText(TextField, 'مبلغ دریافتی مقصد (Lira)');
      await tester.ensureVisible(received);
      await tester.enterText(received, '۱۰۰۰۰');
      await tester.pumpAndSettle();
      expect(find.text('59,000,000 TOMAN'), findsOneWidget);
      final submit = find.widgetWithText(FilledButton, 'ثبت');
      await tester.scrollUntilVisible(submit, 150,
          scrollable: find.byType(Scrollable).first);
      await tester.tap(submit);
      await tester.pumpAndSettle();
      expect(find.text('بررسی نهایی تبدیل ارز'), findsOneWidget);
      await tester.tap(find.widgetWithText(FilledButton, 'تأیید تبدیل'));
      await settleWorker(tester);
      final snapshot =
          await tester.runAsync(() => repo.call<LedgerSnapshot>('snapshot'));
      expect(snapshot!.positions['TOMAN']!.receivable, 1000000);
      expect(snapshot.positions['TRY']!.owned, 1000000);
      expect(
          snapshot.accounts
              .firstWhere((a) => a.name == 'Exchange')
              .estimates['TOMAN']!
              .minor,
          16949);
      expect(find.textContaining('169.49 TRY'), findsWidgets);
      await tester.tap(find.text('ثبت تراکنش'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('عملیات بیشتر'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('تبدیل ارز'));
      await tester.pumpAndSettle();
      final lock = find.text('تبدیل مانده در همین حساب');
      await tester.ensureVisible(lock);
      await tester.tap(lock);
      await tester.pumpAndSettle();
      final source =
          find.widgetWithText(TextField, 'مبلغ کسرشده از مبدأ (Toman)');
      final agreedRate = find.widgetWithText(TextField, 'نرخ توافقی');
      await tester.scrollUntilVisible(agreedRate, 150,
          scrollable: find.byType(Scrollable).first);
      await tester.enterText(agreedRate, '5900');
      await tester.scrollUntilVisible(source, 100,
          scrollable: find.byType(Scrollable).first);
      await tester.enterText(source, '1000000');
      await tester.pumpAndSettle();
      expect(find.text('169.49 TRY'), findsWidgets);
      await tester.scrollUntilVisible(submit, 150,
          scrollable: find.byType(Scrollable).first);
      await tester.tap(submit);
      await tester.pumpAndSettle();
      expect(find.textContaining('هیچ دریافتی'), findsNothing);
      expect(find.textContaining('دریافت بانکی یا نقدی ثبت نمی‌شود'),
          findsOneWidget);
      await tester.tap(find.widgetWithText(FilledButton, 'تأیید تبدیل'));
      await settleWorker(tester);
      final locked =
          await tester.runAsync(() => repo.call<LedgerSnapshot>('snapshot'));
      expect(locked!.positions['TOMAN']!.receivable, 0);
      expect(locked.positions['TRY']!.receivable, 16949);
      expect(locked.positions['TRY']!.owned, 1000000);

      expect(tester.takeException(), isNull);
    } finally {
      await tester.pumpWidget(const SizedBox());
      await tester.binding.setSurfaceSize(null);
      temp.deleteSync(recursive: true);
    }
  });
}
