import 'dart:io';

import 'package:cash_lens/logic/financial_core/ledger.dart';
import 'package:cash_lens/logic/financial_core/workspace_repository.dart';
import 'package:cash_lens/presentation/financial_core/workspace_app.dart';
import 'package:cash_lens/presentation/financial_core/workspace_preferences.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

void main() {
  for (final layout in [
    (language: 'fa', size: const Size(320, 700), scale: 1.3),
    (language: 'en', size: const Size(1200, 800), scale: 1.0),
  ]) {
    testWidgets('account amounts reach trailing edge in ${layout.language}',
        (tester) async {
      final temp = Directory.systemTemp.createTempSync('cashlens-alignment-');
      final prefs = WorkspacePreferences(documents: temp.path)
        ..update(language: layout.language);
      final repo = WorkspaceRepository(p.join(temp.path, 'book'));
      late int bank;
      await tester.binding.setSurfaceSize(layout.size);
      tester.platformDispatcher.textScaleFactorTestValue = layout.scale;
      addTearDown(() async {
        await tester.binding.setSurfaceSize(null);
        tester.platformDispatcher.clearTextScaleFactorTestValue();
      });
      Future<void> waitFor(Finder finder) async {
        for (var i = 0; i < 160; i++) {
          await tester.runAsync(
              () => Future<void>.delayed(const Duration(milliseconds: 20)));
          await tester.pump(const Duration(milliseconds: 30));
          if (finder.evaluate().isNotEmpty) return;
        }
        expect(finder, findsWidgets);
      }

      try {
        await tester.runAsync(() async {
          await repo.call<void>('initialize', {
            'currency': CurrencySpec(code: 'TRY', name: 'Lira', exponent: 2)
          });
          bank = await repo.call<int>('account', {
            'name': 'Bank sample',
            'kind': AccountKind.owned,
            'currency': 'TRY'
          });
          await repo.call<void>('opening', {
            'requestId': 'open-bank',
            'account': bank,
            'currency': 'TRY',
            'amount': '1234.56'
          });
        });
        await tester.pumpWidget(
            LedgerWorkspaceApp(repository: repo, preferences: prefs));
        final accounts = find.text(prefs.translate('حساب‌ها'));
        await waitFor(accounts);
        await tester.tap(accounts);
        final card = find.byKey(ValueKey('account-card-$bank'));
        await waitFor(card);
        await tester.pumpAndSettle();
        final amount =
            find.descendant(of: card, matching: find.text('1,234.56 TRY'));
        expect(amount, findsOneWidget);
        final cardRect = tester.getRect(card);
        final amountRect = tester.getRect(amount);
        final rtl = layout.language == 'fa';
        final inset = rtl
            ? amountRect.left - cardRect.left
            : cardRect.right - amountRect.right;
        expect(inset, inInclusiveRange(12.0, 24.0));
        final menu = find.descendant(
            of: card, matching: find.byType(PopupMenuButton<String>));
        expect(tester.getRect(menu).bottom, lessThan(amountRect.top));
        await tester.tap(menu);
        await tester.pumpAndSettle();
        expect(find.text(prefs.translate('ویرایش حساب')), findsOneWidget);
        Navigator.of(tester.element(find.text(prefs.translate('ویرایش حساب'))))
            .pop();
        await tester.pumpAndSettle();
        await tester.tap(amount);
        await waitFor(find.byKey(const ValueKey('statement-balance-summary')));
        expect(tester.takeException(), isNull);
      } finally {
        await tester.pumpWidget(const SizedBox());
        prefs.dispose();
        await tester.runAsync(() async => temp.deleteSync(recursive: true));
      }
    });
  }
}
