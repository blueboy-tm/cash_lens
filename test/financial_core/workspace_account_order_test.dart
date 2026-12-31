import 'dart:io';

import 'package:cash_lens/logic/financial_core/ledger.dart';
import 'package:cash_lens/logic/financial_core/workspace_repository.dart';
import 'package:cash_lens/presentation/financial_core/workspace_app.dart';
import 'package:flutter/material.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

Future<WorkspaceRepository> setupBook(String directory) async {
  final repo = WorkspaceRepository(directory);
  await repo.call<void>('initialize', {
    'currency': CurrencySpec(code: 'TRY', name: 'Lira', exponent: 2),
  });
  return repo;
}

Future<int> account(WorkspaceRepository repo, String name) =>
    repo.call<int>('account', {
      'name': name,
      'kind': AccountKind.owned,
      'currency': 'TRY',
    });

Future<List<int>> ids(WorkspaceRepository repo) async =>
    (await repo.call<LedgerSnapshot>('snapshot'))
        .accounts
        .map((a) => a.id)
        .toList();

void main() {
  test('manual ordering persists, validates membership and isolates books',
      () async {
    final root = Directory.systemTemp.createTempSync('cash-lens-order-');
    try {
      final first = await setupBook(p.join(root.path, 'first'));
      final second = await setupBook(p.join(root.path, 'second'));
      final a = await account(first, 'A');
      final b = await account(first, 'B');
      final c = await account(first, 'C');
      final another = await account(second, 'Another');
      await first.call<void>('opening', {
        'requestId': 'opening-time',
        'account': a,
        'currency': 'TRY',
        'amount': '100'
      });
      expect(await ids(first), [a, b, c]);
      await first.call<void>('reorderAccounts', {
        'accounts': [c, a, b]
      });
      final reopened = WorkspaceRepository(first.directory);
      expect(await ids(reopened), [c, a, b]);
      await expectLater(
          reopened.call<void>('reorderAccounts', {
            'accounts': [a, a, c]
          }),
          throwsA(anything));
      expect(await ids(reopened), [c, a, b]);
      expect(await ids(second), [another]);
      await reopened.call<void>('archiveAccount', {'account': a});
      expect(await ids(reopened), [c, b]);
      await reopened.call<void>('restoreAccount', {'account': a});
      expect(await ids(reopened), [c, a, b]);
      await reopened.call<void>('deleteAccount', {'account': c});
      final d = await account(reopened, '0 New account');
      expect(await ids(reopened), [a, b, d]);
      final snapshot = await reopened.call<LedgerSnapshot>('snapshot');
      expect(snapshot.positions['TRY']!.owned, 10000);
      await reopened.call<void>('audit');
    } finally {
      root.deleteSync(recursive: true);
    }
  });

  for (final desktop in [true, false]) {
    testWidgets(
        'reorder through account screen and preserve on reopen (desktop=$desktop)',
        (tester) async {
      debugDefaultTargetPlatformOverride =
          desktop ? TargetPlatform.linux : TargetPlatform.android;
      final root = Directory.systemTemp.createTempSync('cash-lens-order-ui-');
      late WorkspaceRepository repo;
      late int a, b, c;
      try {
        await tester.runAsync(() async {
          repo = await setupBook(p.join(root.path, 'book'));
          a = await account(repo, 'A account');
          b = await account(repo, 'B account');
          c = await account(repo, 'C account');
        });
        await tester.binding.setSurfaceSize(const Size(360, 780));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        Future<void> waitFor(Finder finder) async {
          for (var i = 0; i < 160; i++) {
            await tester.runAsync(
                () => Future<void>.delayed(const Duration(milliseconds: 20)));
            await tester.pump(const Duration(milliseconds: 20));
            if (finder.evaluate().isNotEmpty) return;
          }
          expect(finder, findsWidgets);
        }

        await tester.pumpWidget(LedgerWorkspaceApp(repository: repo));
        await waitFor(find.text('حساب‌ها'));
        await tester.tap(find.text('حساب‌ها'));
        await waitFor(find.text('A account'));
        await tester.tap(find.text('مرتب‌سازی حساب‌ها'));
        await tester.pumpAndSettle();
        expect(find.byType(ReorderableListView), findsOneWidget);
        await tester.tap(find.byKey(ValueKey('move-up-$c')));
        await tester.pumpAndSettle();
        expect(tester.getTopLeft(find.text('C account')).dy,
            lessThan(tester.getTopLeft(find.text('B account')).dy));
        final handle = find.byKey(ValueKey('drag-account-$c'));
        final gesture = await tester.startGesture(tester.getCenter(handle),
            kind: desktop ? PointerDeviceKind.mouse : PointerDeviceKind.touch);
        await tester.pump(Duration(milliseconds: desktop ? 200 : 650));
        await gesture.moveBy(const Offset(0, -24));
        await tester.pump(const Duration(milliseconds: 100));
        for (var i = 0; i < 5; i++) {
          await gesture.moveBy(const Offset(0, -24));
          await tester.pump(const Duration(milliseconds: 100));
        }
        await gesture.up();
        await tester.pumpAndSettle();
        expect(tester.getTopLeft(find.text('C account')).dy,
            lessThan(tester.getTopLeft(find.text('A account')).dy));
        await tester.tap(find.text('ذخیرهٔ ترتیب'));
        await tester.pump(const Duration(milliseconds: 400));
        await waitFor(find.text('A account'));
        expect(
            await tester
                .runAsync(() => ids(WorkspaceRepository(repo.directory))),
            [c, a, b]);
        expect(tester.takeException(), isNull);
      } finally {
        debugDefaultTargetPlatformOverride = null;
        await tester.pumpWidget(const SizedBox());
        await tester.runAsync(() async => root.deleteSync(recursive: true));
      }
    });
  }
}
