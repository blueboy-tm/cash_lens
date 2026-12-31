import 'dart:io';

import 'package:cash_lens/logic/financial_core/ledger.dart';
import 'package:cash_lens/logic/financial_core/workspace_repository.dart';
import 'package:cash_lens/presentation/financial_core/workspace_app.dart';
import 'package:cash_lens/presentation/financial_core/workspace_preferences.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

typedef CreditOverview = ({int available, List<ObligationStatus> obligations});
Future<CreditOverview> credit(WorkspaceRepository repo, int party) =>
    repo.call<CreditOverview>(
        'creditAllocationOverview', {'account': party, 'currency': 'TRY'});
DateTime at(int day) => DateTime.utc(2024, 1, day);

void main() {
  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 180; i++) {
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump(const Duration(milliseconds: 30));
      if (i > 12 &&
          find.byType(LinearProgressIndicator).evaluate().isEmpty &&
          find.byType(CircularProgressIndicator).evaluate().isEmpty &&
          !tester.binding.hasScheduledFrame) {
        break;
      }
    }
    await tester.pumpAndSettle();
  }

  Future<void> reveal(WidgetTester tester, Finder finder,
      {double delta = 130}) async {
    if (finder.evaluate().isEmpty) {
      await tester.scrollUntilVisible(finder, delta,
          scrollable: find.byType(Scrollable).first);
    }
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await reveal(tester, finder);
    await tester.tap(finder);
    await settle(tester);
  }

  Future<void> enter(WidgetTester tester, Finder finder, String value) async {
    await reveal(tester, finder);
    await tester.enterText(finder, value);
    await tester.pumpAndSettle();
  }

  Future<void> choose(WidgetTester tester, Finder field, String option) async {
    await tap(tester, field);
    await tester.tap(find.text(option).last);
    await settle(tester);
  }

  Future<(int, int)> purchaseFixture(WorkspaceRepository repo,
      {required bool retain}) async {
    await repo.call<void>('initialize',
        {'currency': CurrencySpec(code: 'TRY', name: 'Lira', exponent: 2)});
    final bank = await repo.call<int>('account',
        {'name': 'Bank', 'kind': AccountKind.owned, 'currency': 'TRY'});
    final party = await repo.call<int>('account',
        {'name': 'Party', 'kind': AccountKind.counterparty, 'currency': 'TRY'});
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
      'amount': '1000',
      'label': 'Buy',
      'shares': [(account: party, cost: '1000', charge: '1050')],
      'date': at(2),
    });
    if (retain) {
      await repo.call<int>('transfer', {
        'requestId': 'already-applied',
        'account': party,
        'currency': 'TRY',
        'targets': [(account: bank, amount: '200')],
        'date': at(3),
      });
    }
    await repo.call<int>('transfer', {
      'requestId': 'paid',
      'account': party,
      'currency': 'TRY',
      'targets': [(account: bank, amount: retain ? '500' : '1000')],
      'date': retain ? at(4) : at(3),
      if (retain) 'allocations': <int, int>{},
    });
    return (bank, party);
  }

  Future<void> statement(WidgetTester tester, String name) async {
    await tap(tester, find.text('حساب‌ها'));
    await tap(tester, find.text(name));
    await settle(tester);
  }

  testWidgets(
      'partially cancel a purchase share and record a capped real merchant refund',
      (tester) async {
    final root = Directory.systemTemp.createTempSync('cashlens-ui-partial-');
    final repo = WorkspaceRepository(p.join(root.path, 'book'));
    try {
      final ids =
          (await tester.runAsync(() => purchaseFixture(repo, retain: false)))!;
      await tester.binding.setSurfaceSize(const Size(390, 820));
      tester.platformDispatcher.textScaleFactorTestValue = 1.2;
      await tester.pumpWidget(LedgerWorkspaceApp(repository: repo));
      await settle(tester);
      await statement(tester, 'Party');
      await tap(tester, find.text('Buy'));
      await settle(tester);
      final partial = find.widgetWithText(OutlinedButton, 'لغو بخشی از سهم');
      await tap(tester, partial);
      final cost = find.widgetWithText(TextField, 'بهای خرید لغوشده');
      final charge = find.widgetWithText(TextField, 'مبلغ فروش لغوشده');
      await enter(tester, cost, '1001');
      await enter(tester, charge, '525');
      final confirm = find.widgetWithText(FilledButton, 'تأیید');
      await tap(tester, confirm);
      expect(find.textContaining('مبلغ لغو باید در محدودهٔ باقی‌مانده باشد'),
          findsOneWidget);
      await enter(tester, cost, '500');
      await tap(tester, confirm);
      expect(find.textContaining('تنها بخش انتخاب‌شده'), findsOneWidget);
      await tap(tester, confirm);
      await settle(tester);
      final after = (await tester.runAsync(
          () => credit(WorkspaceRepository(repo.directory), ids.$2)))!;
      expect(after.obligations.single.remainingCost, 50000);
      expect(after.available, 47500);
      await tap(tester, find.text('Buy'));
      await settle(tester);
      expect(find.textContaining('ماندهٔ قابل بازپرداخت فروشگاه: 500.00 TRY'),
          findsOneWidget);
      await tap(tester,
          find.widgetWithText(OutlinedButton, 'ثبت برگشت واقعی فروشگاه'));
      await choose(
          tester,
          find.widgetWithText(DropdownButtonFormField<int>, 'حساب دریافت'),
          'Bank');
      final amount = find.widgetWithText(TextField, 'مبلغ واقعی');
      await enter(tester, amount, '600');
      await tap(tester, find.widgetWithText(FilledButton, 'ثبت'));
      expect(find.textContaining('مبلغ بازپرداخت باید مثبت'), findsOneWidget);
      await enter(tester, amount, '300');
      await tap(tester, find.widgetWithText(FilledButton, 'ثبت'));
      await tap(tester, confirm);
      await settle(tester);
      final refunded = (await tester.runAsync(
          () => credit(WorkspaceRepository(repo.directory), ids.$2)))!;
      expect(refunded.obligations.single.refundableCost, 20000);
      final snapshot = (await tester.runAsync(() =>
          WorkspaceRepository(repo.directory)
              .call<LedgerSnapshot>('snapshot')))!;
      expect(
          snapshot.accounts.singleWhere((a) => a.id == ids.$1).balances['TRY'],
          1030000);
      expect(tester.takeException(), isNull);
    } finally {
      await tester.pumpWidget(const SizedBox());
      tester.platformDispatcher.clearTextScaleFactorTestValue();
      await tester.binding.setSurfaceSize(null);
      root.deleteSync(recursive: true);
    }
  });

  testWidgets(
      'apply retained credit without cash, inspect zero-row allocation and reverse it',
      (tester) async {
    final root = Directory.systemTemp.createTempSync('cashlens-ui-credit-');
    final repo = WorkspaceRepository(p.join(root.path, 'book'));
    final prefs = WorkspacePreferences()..update(dateLanguage: 'en');
    try {
      final ids =
          (await tester.runAsync(() => purchaseFixture(repo, retain: true)))!;
      await tester.binding.setSurfaceSize(const Size(320, 700));
      tester.platformDispatcher.textScaleFactorTestValue = 1.3;
      await tester
          .pumpWidget(LedgerWorkspaceApp(repository: repo, preferences: prefs));
      await settle(tester);
      await statement(tester, 'Party');
      await tap(tester, find.text('ثبت تراکنش'));
      await tap(tester, find.text('عملیات بیشتر'));
      await tap(tester, find.text('تخصیص اعتبار'));
      await settle(tester);
      expect(
          find.textContaining('اعتبار قابل تخصیص: 500.00 TRY'), findsOneWidget);
      await tap(tester, find.text('انتخاب خریدهای قابل تسویه'));
      final dialog = find.byType(AlertDialog);
      Finder inDialog(String text) =>
          find.descendant(of: dialog, matching: find.text(text));
      expect(inDialog('Buy'), findsOneWidget);
      expect(inDialog(prefs.date(at(2))), findsOneWidget);
      expect(inDialog('1,000.00 TRY'), findsOneWidget);
      expect(inDialog('1,050.00 TRY'), findsOneWidget);
      expect(inDialog('200.00 TRY'), findsOneWidget);
      expect(inDialog('850.00 TRY'), findsOneWidget);
      expect(inDialog('مبلغ تسویه‌شده'), findsOneWidget);
      expect(inDialog('ماندهٔ قابل تسویه'), findsOneWidget);
      expect(tester.takeException(), isNull);
      final field = find.descendant(
          of: find.byType(AlertDialog), matching: find.byType(TextField));
      expect(field, findsOneWidget);
      await enter(tester, field, '600');
      final confirmAllocation =
          find.widgetWithText(FilledButton, 'تأیید تخصیص');
      await tap(tester, confirmAllocation);
      expect(find.textContaining('مجموع تخصیص بیشتر از اعتبار موجود است.'),
          findsOneWidget);
      await enter(tester, field, '500');
      await tap(tester, confirmAllocation);
      await tap(tester, find.widgetWithText(FilledButton, 'ثبت'));
      await settle(tester);
      var overview = (await tester.runAsync(
          () => credit(WorkspaceRepository(repo.directory), ids.$2)))!;
      expect(overview.available, 0);
      expect(overview.obligations.single.outstanding, 35000);
      await tap(tester, find.text('تخصیص اعتبار'));
      await settle(tester);
      expect(find.text('جزئیات تخصیص اعتبار'), findsOneWidget);
      expect(find.textContaining('مبلغ 500.00 TRY'), findsOneWidget);
      await tap(
          tester, find.widgetWithText(OutlinedButton, 'اصلاح ثبت اشتباه'));
      await tap(tester, find.widgetWithText(FilledButton, 'تأیید'));
      await settle(tester);
      overview = (await tester.runAsync(
          () => credit(WorkspaceRepository(repo.directory), ids.$2)))!;
      expect(overview.available, 50000);
      expect(overview.obligations.single.outstanding, 85000);
      final snapshot = (await tester.runAsync(() =>
          WorkspaceRepository(repo.directory)
              .call<LedgerSnapshot>('snapshot')))!;
      expect(
          snapshot.accounts.singleWhere((a) => a.id == ids.$1).balances['TRY'],
          970000);
      expect(find.text('اصلاح ثبت'), findsOneWidget);
      expect(tester.takeException(), isNull);
    } finally {
      await tester.pumpWidget(const SizedBox());
      tester.platformDispatcher.clearTextScaleFactorTestValue();
      await tester.binding.setSurfaceSize(null);
      prefs.dispose();
      root.deleteSync(recursive: true);
    }
  });

  testWidgets(
      'record a separate owned account fee in a chosen currency and verify actual debit',
      (tester) async {
    final root = Directory.systemTemp.createTempSync('cashlens-ui-fee-');
    final repo = WorkspaceRepository(p.join(root.path, 'book'));
    try {
      final ids = (await tester.runAsync(() async {
        await repo.call<void>('initialize',
            {'currency': CurrencySpec(code: 'TRY', name: 'Lira', exponent: 2)});
        await repo.call<void>('currency',
            {'value': CurrencySpec(code: 'TOMAN', name: 'Toman', exponent: 0)});
        final bank = await repo.call<int>('account',
            {'name': 'Bank', 'kind': AccountKind.owned, 'currency': 'TRY'});
        final cash = await repo.call<int>('account',
            {'name': 'Cash', 'kind': AccountKind.owned, 'currency': 'TRY'});
        final fx = await repo.call<int>('account', {
          'name': 'Exchange',
          'kind': AccountKind.counterparty,
          'currency': 'TOMAN'
        });
        await repo.call<int>('opening', {
          'requestId': 'cash',
          'account': cash,
          'currency': 'TOMAN',
          'amount': '100000',
          'date': at(1)
        });
        await repo.call<int>('opening', {
          'requestId': 'fx',
          'account': fx,
          'currency': 'TOMAN',
          'amount': '60000000',
          'date': at(1)
        });
        return (bank, cash, fx);
      }))!;
      await tester.binding.setSurfaceSize(const Size(390, 820));
      tester.platformDispatcher.textScaleFactorTestValue = 1.2;
      await tester.pumpWidget(LedgerWorkspaceApp(repository: repo));
      await settle(tester);
      await statement(tester, 'Exchange');
      await tap(tester, find.text('ثبت تراکنش'));
      final heading = find.text('نوع تراکنش');
      final firstChip = find.widgetWithText(ChoiceChip, 'واریز');
      expect(tester.getRect(firstChip).top - tester.getRect(heading).bottom,
          greaterThanOrEqualTo(8));
      final more = find.widgetWithText(ExpansionTile, 'عملیات بیشتر');
      final tile = tester.widget<ExpansionTile>(more);
      expect(tile.shape, isA<RoundedRectangleBorder>());
      expect(tile.collapsedShape, tile.shape);
      expect((tile.shape as RoundedRectangleBorder).side, BorderSide.none);
      expect(tile.clipBehavior, Clip.antiAlias);
      await tap(tester, find.text('عملیات بیشتر'));
      await tap(tester, find.text('تبدیل ارز'));
      await choose(
          tester,
          find.widgetWithText(DropdownButtonFormField<int>, 'حساب مقصد'),
          'Bank');
      await choose(
          tester,
          find.widgetWithText(DropdownButtonFormField<String>, 'ارز مقصد'),
          'Lira');
      await enter(
          tester,
          find.widgetWithText(TextField, 'مبلغ کسرشده از مبدأ (Toman)'),
          '5900000');
      await enter(tester,
          find.widgetWithText(TextField, 'مبلغ دریافتی مقصد (Lira)'), '1000');
      // Adding and removing an extra destination leaves the first one intact
      // and gives the destructive row action its own vertical breathing room.
      await tap(tester, find.text('افزودن مقصد دیگر'));
      final second = find.byKey(const ValueKey('target-exchange-1-null'));
      await reveal(tester, second);
      final card = find.ancestor(of: second, matching: find.byType(Card)).first;
      final remove = find.descendant(
          of: card, matching: find.widgetWithText(TextButton, 'حذف مقصد'));
      await reveal(tester, remove);
      final group = tester.widget<Column>(
          find.ancestor(of: remove, matching: find.byType(Column)).first);
      final index = group.children.indexWhere((child) => child is TextButton);
      expect(index, greaterThan(0));
      expect(group.children[index - 1], isA<SizedBox>());
      expect((group.children[index - 1] as SizedBox).height,
          greaterThanOrEqualTo(12));
      await tap(tester, remove);
      final feeToggle =
          find.widgetWithText(SwitchListTile, 'کارمزد تبدیل ارز (اختیاری)');
      await reveal(tester, feeToggle);
      final toggle = tester.widget<SwitchListTile>(feeToggle);
      expect(toggle.shape, isA<RoundedRectangleBorder>());
      expect(
          find.ancestor(
              of: feeToggle,
              matching: find.byWidgetPredicate((w) =>
                  w is Material &&
                  w.clipBehavior == Clip.antiAlias &&
                  w.shape == toggle.shape)),
          findsWidgets);
      await tap(tester, feeToggle);
      await choose(
          tester,
          find.widgetWithText(
              DropdownButtonFormField<int>, 'حساب پرداخت کارمزد'),
          'Cash');
      await choose(
          tester,
          find.widgetWithText(DropdownButtonFormField<String>, 'ارز کارمزد'),
          'Toman');
      await enter(
          tester, find.widgetWithText(TextField, 'مبلغ کارمزد'), '5000');
      await tap(tester, find.widgetWithText(FilledButton, 'ثبت'));
      expect(find.text('کارمزد جداگانه از Cash کسر می‌شود:'), findsOneWidget);
      expect(find.text('5,000 TOMAN'), findsWidgets);
      await tap(tester, find.widgetWithText(FilledButton, 'تأیید تبدیل'));
      await settle(tester);
      final snapshot = (await tester.runAsync(() =>
          WorkspaceRepository(repo.directory)
              .call<LedgerSnapshot>('snapshot')))!;
      expect(
          snapshot.accounts.singleWhere((a) => a.id == ids.$1).balances['TRY'],
          100000);
      expect(
          snapshot.accounts
              .singleWhere((a) => a.id == ids.$2)
              .balances['TOMAN'],
          95000);
      expect(
          snapshot.accounts
              .singleWhere((a) => a.id == ids.$3)
              .balances['TOMAN'],
          54100000);
      expect(snapshot.reports['TOMAN']!.fxFees, 5000);
      expect(snapshot.reports['TOMAN']!.realizedFx, -5000);
      await tap(tester, find.text('تبدیل ارز'));
      await settle(tester);
      expect(find.text('کارمزد تبدیل ارز: 5,000 TOMAN'), findsOneWidget);
      expect(tester.takeException(), isNull);
    } finally {
      await tester.pumpWidget(const SizedBox());
      tester.platformDispatcher.clearTextScaleFactorTestValue();
      await tester.binding.setSurfaceSize(null);
      root.deleteSync(recursive: true);
    }
  });
}
