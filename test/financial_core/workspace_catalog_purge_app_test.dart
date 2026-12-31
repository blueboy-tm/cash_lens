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

  testWidgets(
      'permanent delete is available only in trash, requires correct name and cancel leaves data intact',
      (tester) async {
    final root = Directory.systemTemp.createTempSync('cashlens-purge-ui-');
    final original = WorkspaceRepository(p.join(root.path, 'cash-lens-v2'));
    final catalog = WorkspaceCatalog(root.path);
    final backup = p.join(root.path, 'external-export.sqlite');
    try {
      final liveId = await tester.runAsync(() async {
        await original.call<void>('initialize', {
          'currency': CurrencySpec(code: 'TRY', name: 'Lira', exponent: 2),
        });
        final bank = await original.call<int>('account', {
          'name': 'Bank',
          'kind': AccountKind.owned,
          'currency': 'TRY',
        });
        await original.call<int>('opening', {
          'account': bank,
          'currency': 'TRY',
          'amount': '10000',
          'requestId': 'o',
        });
        await original.call<void>('export', {'destination': backup});
        final state = await catalog.moveToTrash(WorkspaceCatalog.defaultId);
        return state.activeId;
      });
      final bytes = File(original.ledgerPath).readAsBytesSync();
      final backupBytes = File(backup).readAsBytesSync();
      await tester.binding.setSurfaceSize(const Size(360, 780));
      tester.platformDispatcher.textScaleFactorTestValue = 1.3;
      await tester.pumpWidget(LedgerCatalogApp(catalog: catalog));
      await settle(tester);
      await tester.tap(find.byTooltip('مدیریت دفترها'));
      await tester.pumpAndSettle();
      final purge = find.byWidgetPredicate(
          (w) => w is IconButton && w.tooltip == 'حذف دائمی دفتر');
      await tester.scrollUntilVisible(purge.hitTestable(), 160,
          scrollable: find.byType(Scrollable).first);
      await tester.pumpAndSettle();
      expect(purge, findsOneWidget);
      await tester.tap(purge);
      await tester.pumpAndSettle();
      final confirm = find.widgetWithText(FilledButton, 'حذف دائمی');
      final typed = find.widgetWithText(TextField, 'نام دقیق دفتر');
      expect(tester.widget<FilledButton>(confirm).onPressed, isNull);
      expect(find.textContaining('این کار قابل بازگشت نیست'), findsOneWidget);
      await tester.ensureVisible(typed);
      await tester.pumpAndSettle();
      await tester.enterText(typed, 'نام اشتباه');
      await tester.pumpAndSettle();
      expect(tester.widget<FilledButton>(confirm).onPressed, isNull);
      await tester.tap(find.text('انصراف'));
      await tester.pumpAndSettle();
      expect(File(original.ledgerPath).readAsBytesSync(), bytes);
      final before =
          await tester.runAsync(() => WorkspaceCatalog(root.path).load());
      expect(before!.trashedEntries.single.id, WorkspaceCatalog.defaultId);
      expect(before.activeId, liveId);

      await tester.ensureVisible(purge);
      await tester.pumpAndSettle();
      await tester.tap(purge);
      await tester.pumpAndSettle();
      await tester.ensureVisible(typed);
      await tester.pumpAndSettle();
      await tester.enterText(typed, 'دفتر اصلی');
      await tester.pumpAndSettle();
      expect(tester.widget<FilledButton>(confirm).onPressed, isNotNull);
      await tester.ensureVisible(confirm);
      await tester.pumpAndSettle();
      await tester.tap(confirm);
      await settle(tester);
      final after =
          await tester.runAsync(() => WorkspaceCatalog(root.path).load());
      expect(after!.trashedEntries, isEmpty);
      expect(after.activeId, liveId);
      expect(Directory(original.directory).existsSync(), isFalse);
      expect(File(backup).readAsBytesSync(), backupBytes);
      expect(purge, findsNothing);
      expect(tester.takeException(), isNull);
    } finally {
      await tester.pumpWidget(const SizedBox());
      tester.platformDispatcher.clearTextScaleFactorTestValue();
      await tester.binding.setSurfaceSize(null);
      root.deleteSync(recursive: true);
    }
  });
}
