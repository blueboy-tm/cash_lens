import 'dart:io';

import 'package:cash_lens/logic/financial_core/ledger.dart';
import 'package:cash_lens/logic/financial_core/workspace_catalog.dart';
import 'package:cash_lens/logic/financial_core/workspace_repository.dart';
import 'package:cash_lens/presentation/financial_core/workspace_app.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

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

  testWidgets('rename, switch and import a real backup from the catalog UI',
      (tester) async {
    final root = Directory.systemTemp.createTempSync('cashlens-catalog-ui-');
    final catalog = WorkspaceCatalog(root.path);
    final original = WorkspaceRepository(p.join(root.path, 'cash-lens-v2'));
    final backup = p.join(root.path, 'backup.sqlite');
    try {
      await tester.runAsync(() async {
        await original.call<void>('initialize',
            {'currency': CurrencySpec(code: 'TRY', name: 'Lira', exponent: 2)});
        final bank = await original.call<int>('account', {
          'name': 'Original bank',
          'kind': AccountKind.owned,
          'currency': 'TRY'
        });
        await original.call<int>('opening', {
          'account': bank,
          'currency': 'TRY',
          'amount': '10000',
          'requestId': 'o'
        });
        await original.call<void>('export', {'destination': backup});
      });
      await tester.pumpWidget(LedgerCatalogApp(
          catalog: catalog, pickBackup: (_) => Future.value(backup)));
      await settle(tester);
      expect(find.text('Cash Lens • دفتر اصلی'), findsOneWidget);
      await tester.tap(find.byTooltip('مدیریت دفترها'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('ویرایش نام دفتر'));
      await tester.pumpAndSettle();
      await tester.enterText(find.widgetWithText(TextField, 'نام'), 'Personal');
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'ثبت'));
      await settle(tester);
      await tester.tap(find.byTooltip('بازگشت'));
      await settle(tester);
      expect(find.text('Cash Lens • Personal'), findsOneWidget);
      await tester.tap(find.byTooltip('مدیریت دفترها'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('ساخت دفتر جدید'));
      await tester.pumpAndSettle();
      await tester.enterText(find.widgetWithText(TextField, 'نام'), 'Other');
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'ثبت'));
      await settle(tester);
      expect(find.text('Cash Lens • Other'), findsOneWidget);
      expect(find.text('شروع دفتر جدید'), findsOneWidget);
      await tester.tap(find.byTooltip('مدیریت دفترها'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Personal'));
      await settle(tester);
      expect(find.text('Cash Lens • Personal'), findsOneWidget);
      expect(find.text('10,000.00 TRY'), findsWidgets);
      await tester.tap(find.byTooltip('مدیریت دفترها'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('وارد کردن بکاپ به دفتر جدید'));
      await tester.pumpAndSettle();
      await tester.enterText(
          find.widgetWithText(TextField, 'نام'), 'Recovered');
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'ثبت'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('بدون آرشیو'));
      await settle(tester);
      expect(find.text('Cash Lens • Recovered'), findsOneWidget);
      expect(find.text('10,000.00 TRY'), findsWidgets);
      final state = await tester.runAsync(() => catalog.load());
      expect(state!.active.name, 'Recovered');
      expect(state.active.directory, isNot(original.directory));
      expect(tester.takeException(), isNull);
    } finally {
      await tester.pumpWidget(const SizedBox());
      root.deleteSync(recursive: true);
    }
  });

  testWidgets(
      'confirm trash last workspace, restore original, trash inactive without switching',
      (tester) async {
    final root = Directory.systemTemp.createTempSync('cashlens-trash-ui-');
    final catalog = WorkspaceCatalog(root.path);
    final original = WorkspaceRepository(p.join(root.path, 'cash-lens-v2'));
    try {
      await tester.runAsync(() async {
        await original.call<void>('initialize', {
          'currency': CurrencySpec(code: 'TRY', name: 'Lira', exponent: 2),
        });
        final bank = await original.call<int>('account', {
          'name': 'Original bank',
          'kind': AccountKind.owned,
          'currency': 'TRY'
        });
        await original.call<int>('opening', {
          'account': bank,
          'currency': 'TRY',
          'amount': '10000',
          'requestId': 'o',
        });
      });
      final before = File(original.ledgerPath).readAsBytesSync();
      await tester.binding.setSurfaceSize(const Size(360, 780));
      tester.platformDispatcher.textScaleFactorTestValue = 1.3;
      await tester.pumpWidget(LedgerCatalogApp(catalog: catalog));
      await settle(tester);
      await tester.tap(find.byTooltip('مدیریت دفترها'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byTooltip('حذف دفتر'));
      await tester.tap(find.byTooltip('حذف دفتر'));
      await tester.pumpAndSettle();
      expect(
          find.textContaining('هیچ حساب، تراکنش یا فایل پشتیبانی پاک نمی‌شود'),
          findsOneWidget);
      await tester.tap(find.text('انصراف'));
      await tester.pumpAndSettle();
      expect(find.byTooltip('حذف دفتر'), findsOneWidget);
      await tester.tap(find.byTooltip('حذف دفتر'));
      await tester.pumpAndSettle();
      final confirm = find.widgetWithText(FilledButton, 'انتقال به سطل زباله');
      await tester.ensureVisible(confirm);
      await tester.tap(confirm);
      await settle(tester);
      expect(find.text('Cash Lens • دفتر جدید'), findsOneWidget);
      expect(find.text('شروع دفتر جدید'), findsOneWidget);
      expect(File(original.ledgerPath).readAsBytesSync(), before);

      await tester.tap(find.byTooltip('مدیریت دفترها'));
      await tester.pumpAndSettle();
      final restore = find.byWidgetPredicate(
          (w) => w is IconButton && w.tooltip == 'بازگردانی دفتر');
      await tester.scrollUntilVisible(restore.hitTestable(), 160,
          scrollable: find.byType(Scrollable).first);
      await tester.pumpAndSettle();
      await tester.tap(restore);
      await settle(tester);
      expect(find.byTooltip('بازگردانی دفتر'), findsNothing);
      final defaultTitle = find.text('دفتر اصلی');
      if (defaultTitle.evaluate().isEmpty) {
        await tester.scrollUntilVisible(defaultTitle, -120,
            scrollable: find.byType(Scrollable).first);
      }
      await tester.ensureVisible(defaultTitle);
      await tester.pumpAndSettle();
      await tester.tap(defaultTitle);
      await settle(tester);
      expect(find.text('Cash Lens • دفتر اصلی'), findsOneWidget);
      expect(find.text('10,000.00 TRY'), findsWidgets);

      await tester.tap(find.byTooltip('مدیریت دفترها'));
      await tester.pumpAndSettle();
      final blankTitle = find.text('دفتر جدید');
      if (blankTitle.evaluate().isEmpty) {
        await tester.scrollUntilVisible(blankTitle, 120,
            scrollable: find.byType(Scrollable).first);
      }
      final blankCard =
          find.ancestor(of: blankTitle, matching: find.byType(Card)).first;
      final deleteBlank =
          find.descendant(of: blankCard, matching: find.byTooltip('حذف دفتر'));
      await tester.ensureVisible(deleteBlank);
      await tester.pumpAndSettle();
      await tester.tap(deleteBlank);
      await tester.pumpAndSettle();
      await tester.ensureVisible(confirm);
      await tester.tap(confirm);
      await settle(tester);
      expect(find.text('مدیریت دفترها'), findsOneWidget);
      final state =
          await tester.runAsync(() => WorkspaceCatalog(root.path).load());
      expect(state!.activeId, WorkspaceCatalog.defaultId);
      expect(state.trashedEntries.single.name, 'دفتر جدید');
      expect(File(original.ledgerPath).readAsBytesSync(), before);
      expect(tester.takeException(), isNull);
    } finally {
      await tester.pumpWidget(const SizedBox());
      tester.platformDispatcher.clearTextScaleFactorTestValue();
      await tester.binding.setSurfaceSize(null);
      root.deleteSync(recursive: true);
    }
  });
}
