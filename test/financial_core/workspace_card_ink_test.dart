import 'dart:io';

import 'package:cash_lens/logic/financial_core/ledger.dart';
import 'package:cash_lens/logic/financial_core/workspace_catalog.dart';
import 'package:cash_lens/logic/financial_core/workspace_repository.dart';
import 'package:cash_lens/presentation/financial_core/workspace_app.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets(
      'rounded card material clips ink on account, statement, currency and book screens',
      (tester) async {
    final temp = Directory.systemTemp.createTempSync('cashlens-card-');
    final catalog = WorkspaceCatalog(temp.path);
    try {
      await tester.runAsync(() async {
        final state = await catalog.load();
        final repo = WorkspaceRepository(state.active.directory);
        await repo.call<void>('initialize', {
          'currency':
              CurrencySpec(code: 'TRY', name: 'Lira sample', exponent: 2)
        });
        final bank = await repo.call<int>('account', {
          'name': 'Bank sample',
          'kind': AccountKind.owned,
          'currency': 'TRY'
        });
        await repo.call<int>('income', {
          'requestId': 'income',
          'account': bank,
          'currency': 'TRY',
          'amount': '30',
          'label': 'Sample income'
        });
      });
      await tester.binding.setSurfaceSize(const Size(440, 920));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      Future<void> waitFor(Finder finder) async {
        for (var i = 0; i < 160; i++) {
          await tester.runAsync(
              () => Future<void>.delayed(const Duration(milliseconds: 20)));
          await tester.pump(const Duration(milliseconds: 30));
          if (finder.evaluate().isNotEmpty) return;
        }
        expect(finder, findsWidgets);
      }

      void expectClipped(String title) {
        final card = find
            .ancestor(of: find.text(title), matching: find.byType(Card))
            .first;
        expect(card, findsOneWidget);
        final material = tester.widget<Material>(find
            .descendant(
                of: card,
                matching: find.byWidgetPredicate(
                    (w) => w is Material && w.type == MaterialType.card))
            .first);
        expect(material.clipBehavior, Clip.antiAlias);
        expect(material.shape, isA<RoundedRectangleBorder>());
        final shape = material.shape! as RoundedRectangleBorder;
        expect(shape.borderRadius.resolve(TextDirection.rtl).topLeft.x, 20);
      }

      await tester.pumpWidget(LedgerCatalogApp(catalog: catalog));
      await waitFor(find.text('حساب‌ها'));
      await tester.tap(find.text('حساب‌ها'));
      await waitFor(find.text('Bank sample'));
      expectClipped('Bank sample');
      await tester.tap(find.text('Bank sample'));
      await waitFor(find.text('Sample income'));
      expectClipped('Sample income');
      Navigator.of(tester.element(find.text('Sample income'))).pop();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.tap(find.text('تنظیمات'));
      await waitFor(find.text('Lira sample'));
      expectClipped('Lira sample');
      final manage = find.ancestor(
          of: find.text('مدیریت دفترها و وارد کردن بکاپ'),
          matching:
              find.byWidgetPredicate((w) => w is ListTile && w.onTap != null));
      await waitFor(manage);
      await tester.ensureVisible(manage);
      await tester.pumpAndSettle();
      await tester.tap(manage);
      await waitFor(find.text('مدیریت دفترها'));
      await tester.pumpAndSettle();
      expectClipped('دفتر اصلی');
      expect(tester.takeException(), isNull);
    } finally {
      await tester.pumpWidget(const SizedBox());
      await tester.runAsync(() async => temp.deleteSync(recursive: true));
    }
  });
}
