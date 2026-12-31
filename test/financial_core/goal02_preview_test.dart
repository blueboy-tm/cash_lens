import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../tool/goal02_preview.dart';
import '../support/test_database.dart';

void main() {
  setUpAll(configureTestSqlite);

  Future<void> open(WidgetTester tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1200, 2000);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(const Goal02PreviewApp());
    await tester.pumpAndSettle();
  }

  String value(WidgetTester tester, String key) =>
      tester.widget<Text>(find.byKey(ValueKey(key))).data!;

  Future<void> press(WidgetTester tester, String key) async {
    final target = find.byKey(ValueKey(key));
    if (target.evaluate().isEmpty) {
      await tester.scrollUntilVisible(target, 300,
          scrollable: find.byType(Scrollable).first);
    }
    await tester.ensureVisible(target);
    await tester.tap(target);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  }

  Future<void> enter(WidgetTester tester, String key, String text) async {
    final target = find.byKey(ValueKey(key));
    if (target.evaluate().isEmpty) {
      await tester.scrollUntilVisible(target, 300,
          scrollable: find.byType(Scrollable).first);
    }
    await tester.ensureVisible(target);
    await tester.enterText(target, text);
    await tester.pumpAndSettle();
  }

  testWidgets(
      'actual workbench executes purchase, two exchange rates and 70 profit',
      (tester) async {
    await open(tester);
    expect(value(tester, 'balance-bank'), '10,000.00');
    await press(tester, 'purchase');
    expect(value(tester, 'balance-bank'), '9,000.00');
    expect(value(tester, 'balance-party'), '1,050.00');
    expect(value(tester, 'profit-expected'), '50.00');
    await press(tester, 'receive-exchange');
    expect(value(tester, 'balance-party'), '0.00');
    expect(value(tester, 'balance-holding'), '6,300,000');
    expect(value(tester, 'profit-margin'), '50.00');
    await press(tester, 'settle');
    expect(value(tester, 'balance-bank'), '10,070.00');
    expect(value(tester, 'balance-holding'), '0');
    expect(value(tester, 'profit-fx'), '20.00');
    expect(value(tester, 'profit-total'), '70.00');
  });

  testWidgets(
      'workbench handles prepayment, cancellation, actual refunds and reset',
      (tester) async {
    await open(tester);
    await enter(tester, 'paid-input', '1500');
    await enter(tester, 'received-input', '9000000');
    await press(tester, 'receive-exchange');
    await enter(tester, 'settle-bank-source', '9000000');
    await enter(tester, 'settle-bank-received', '1500');
    await press(tester, 'settle');
    expect(value(tester, 'available-credit'), '1,500.00');
    expect(value(tester, 'balance-bank'), '11,500.00');
    expect(value(tester, 'profit-total'), '0.00');
    await press(tester, 'purchase');
    expect(value(tester, 'balance-party'), '-450.00');
    expect(value(tester, 'profit-total'), '50.00');
    await press(tester, 'cancel-1');
    expect(value(tester, 'balance-party'), '-1,500.00');
    expect(value(tester, 'unrecovered-cost'), '1,000.00');
    expect(value(tester, 'profit-total'), '0.00');
    await press(tester, 'merchant-refund-1');
    await press(tester, 'merchant-refund-confirm');
    expect(value(tester, 'unrecovered-cost'), '0.00');
    await press(tester, 'return-credit');
    expect(value(tester, 'balance-bank'), '10,000.00');
    expect(value(tester, 'available-credit'), '0.00');
    expect(value(tester, 'balance-party'), '0.00');
    await press(tester, 'reset');
    expect(value(tester, 'balance-bank'), '10,000.00');
    expect(value(tester, 'profit-total'), '0.00');
  });
}
