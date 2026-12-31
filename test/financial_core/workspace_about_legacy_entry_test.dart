import 'dart:io';

import 'package:cash_lens/logic/financial_core/ledger.dart';
import 'package:cash_lens/logic/financial_core/workspace_catalog.dart';
import 'package:cash_lens/logic/financial_core/workspace_repository.dart';
import 'package:cash_lens/presentation/financial_core/workspace_app.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path/path.dart' as p;
import 'package:sqlite3/sqlite3.dart' as sqlite;

import '../support/test_database.dart';

void main() {
  configureTestSqlite();

  Future<void> waitFor(WidgetTester tester, Finder finder) async {
    for (var i = 0; i < 180; i++) {
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump(const Duration(milliseconds: 30));
      if (finder.evaluate().isNotEmpty) return;
    }
    expect(finder, findsWidgets);
  }

  testWidgets(
      'Settings About displays the real package version and contact links',
      (tester) async {
    final dir = Directory.systemTemp.createTempSync('cashlens-about-');
    final repo = WorkspaceRepository(p.join(dir.path, 'book'));
    PackageInfo.setMockInitialValues(
        appName: 'Cash Lens',
        packageName: 'fixture',
        version: '2.0.0',
        buildNumber: '2',
        buildSignature: '');
    try {
      await tester.runAsync(() async {
        await repo.call<void>('initialize',
            {'currency': CurrencySpec(code: 'TRY', name: 'Lira', exponent: 0)});
      });
      await tester.binding.setSurfaceSize(const Size(320, 640));
      tester.binding.platformDispatcher.textScaleFactorTestValue = 1.3;
      await tester.pumpWidget(LedgerWorkspaceApp(repository: repo));
      await waitFor(tester, find.text('تنظیمات'));
      await tester.tap(find.text('تنظیمات'));
      await tester.pumpAndSettle();
      final about = find.text('دربارهٔ برنامه');
      await tester.scrollUntilVisible(about, 150);
      await tester.tap(about);
      await tester.pumpAndSettle();
      expect(find.text('نسخه: 2.0.0'), findsOneWidget);
      expect(find.text('طراحی و توسعه: ارشیا ایهامی'), findsOneWidget);
      for (final url in [
        'https://github.com/blueboy-tm',
        'https://t.me/blueboy_tm'
      ]) {
        final button = find.widgetWithText(TextButton, url);
        expect(button, findsOneWidget);
        expect(tester.widget<TextButton>(button).onPressed, isNotNull);
      }
      await tester.tap(find.text('بستن'));
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsNothing);
      expect(tester.takeException(), isNull);
    } finally {
      tester.binding.platformDispatcher.clearTextScaleFactorTestValue();
      await tester.binding.setSurfaceSize(null);
      await tester.pumpWidget(const SizedBox());
      await tester.runAsync(() async => dir.deleteSync(recursive: true));
    }
  });

  testWidgets(
      'Existing v1 data is offered for explicit review without migration',
      (tester) async {
    final dir = Directory.systemTemp.createTempSync('cashlens-legacy-entry-');
    final source = File(p.join(dir.path, 'cash_lens.sqlite'));
    final repo = WorkspaceRepository(p.join(dir.path, 'cash-lens-v2'));
    try {
      final db = sqlite.sqlite3.open(source.path);
      db.execute('PRAGMA user_version=1');
      db.execute(
          'CREATE TABLE account(id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT,title TEXT NOT NULL,description TEXT NOT NULL,created_date INTEGER NOT NULL,personal INTEGER NOT NULL)');
      db.execute(
          'CREATE TABLE txn(id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT,title TEXT NOT NULL,account INTEGER NOT NULL,amount REAL NOT NULL,balance REAL NOT NULL,description TEXT NOT NULL,date INTEGER NOT NULL)');
      db.execute("INSERT INTO account VALUES(1,'Old Bank','',0,1)");
      db.execute("INSERT INTO txn VALUES(1,'Start',1,1000,0,'',0)");
      db.dispose();
      final bytes = source.readAsBytesSync();
      await tester
          .pumpWidget(LedgerCatalogApp(catalog: WorkspaceCatalog(dir.path)));
      final existing =
          find.text('بازبینی و وارد کردن اطلاعات نسخهٔ قدیمی موجود');
      await waitFor(tester, existing);
      expect(repo.exists, isFalse);
      expect(source.readAsBytesSync(), bytes);
      await tester.ensureVisible(existing);
      await tester.tap(existing);
      await waitFor(tester, find.text('بازبینی مانده‌های افتتاحیه'));
      expect(repo.exists, isFalse);
      expect(source.readAsBytesSync(), bytes);
      await tester.pumpAndSettle();
      Navigator.of(tester.element(find.text('بازبینی مانده‌های افتتاحیه')))
          .pop();
      await waitFor(tester, existing);
      expect(repo.exists, isFalse);
      expect(source.readAsBytesSync(), bytes);
      expect(tester.takeException(), isNull);
    } finally {
      await tester.pumpWidget(const SizedBox());
      await tester.runAsync(() async => dir.deleteSync(recursive: true));
    }
  });
}
