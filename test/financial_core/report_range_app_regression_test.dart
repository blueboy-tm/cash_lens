import 'dart:io';

import 'package:cash_lens/logic/financial_core/ledger.dart';
import 'package:cash_lens/logic/financial_core/workspace_repository.dart';
import 'package:cash_lens/presentation/financial_core/workspace_app.dart';
import 'package:cash_lens/presentation/financial_core/workspace_preferences.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import '../support/test_database.dart';

void main() {
  configureTestSqlite();

  testWidgets('report range error stays in UI and changing currency recovers',
      (tester) async {
    final dir = Directory.systemTemp.createTempSync('cashlens-report-range-');
    final repo = WorkspaceRepository(p.join(dir.path, 'book'));
    final prefs = WorkspacePreferences()..language = 'en';
    const message =
        'Report totals exceed the supported range. Choose a different period or category.';
    try {
      await tester.runAsync(() async {
        await repo.call<void>('initialize',
            {'currency': CurrencySpec(code: 'TRY', name: 'Lira', exponent: 0)});
        await repo.call<void>('currency',
            {'value': CurrencySpec(code: 'USD', name: 'Dollar', exponent: 0)});
        final account = await repo.call<int>('account',
            {'name': 'Bank', 'kind': AccountKind.owned, 'currency': 'TRY'});
        final now = DateTime.now();
        final latest = DateTime(now.year, now.month, 1);
        final previous = DateTime(now.year, now.month - 1, 1);
        final original = await repo.call<int>('expense', {
          'requestId': 'expense',
          'account': account,
          'currency': 'TRY',
          'amount': '1',
          'date': previous
        });
        await repo.call<int>('reverse',
            {'requestId': 'reversal', 'operation': original, 'date': latest});
        await repo.call<int>('income', {
          'requestId': 'income',
          'account': account,
          'currency': 'TRY',
          'amount': '${MinorUnits.max}',
          'date': latest
        });
      });

      Future<void> waitFor(Finder finder) async {
        for (var i = 0; i < 180; i++) {
          await tester.runAsync(
              () => Future<void>.delayed(const Duration(milliseconds: 20)));
          await tester.pump(const Duration(milliseconds: 30));
          if (finder.evaluate().isNotEmpty) return;
        }
        expect(finder, findsWidgets);
      }

      await tester
          .pumpWidget(LedgerWorkspaceApp(repository: repo, preferences: prefs));
      await waitFor(find.text('Reports'));
      await tester.ensureVisible(find.text('Reports'));
      await tester.tap(find.text('Reports'));
      await waitFor(find.text(message));
      expect(tester.takeException(), isNull);
      expect(find.text('Retry'), findsWidgets);
      expect(find.text('Earnings and expenses chart'), findsNothing);
      final currency = find.byKey(const ValueKey('report-currency'));
      await tester.ensureVisible(currency);
      await tester.tap(currency);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Dollar (USD)').last);
      await waitFor(find.text('Earnings and expenses chart'));
      expect(find.text(message), findsNothing);
      expect(tester.takeException(), isNull);
    } finally {
      await tester.pumpWidget(const SizedBox());
      prefs.dispose();
      await tester.runAsync(() async => dir.deleteSync(recursive: true));
    }
  });
}
