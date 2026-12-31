import 'package:cash_lens/presentation/transaction/widgets/pagination_widget.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const previous = ValueKey('pagination-previous');
  const next = ValueKey('pagination-next');
  const jump = ValueKey('pagination-jump');
  Finder page(int n) => find.byKey(ValueKey('pagination-page-$n'));
  Future<void> display(WidgetTester tester,
          {required int total,
          required int current,
          required ValueChanged<int> changed,
          TextDirection direction = TextDirection.ltr}) =>
      tester.pumpWidget(MaterialApp(
          home: Scaffold(
              body: Directionality(
                  textDirection: direction,
                  child: PaginationWidget(
                      total: total,
                      currentPage: current,
                      onPageChanged: changed)))));

  testWidgets('empty or single page hides pagination', (tester) async {
    for (final count in [0, 1]) {
      await display(tester, total: count, current: 1, changed: (_) {});
      expect(find.byKey(previous), findsNothing);
      expect(find.byKey(jump), findsNothing);
    }
  });

  testWidgets('first and last bounds and controlled selection', (tester) async {
    final changes = <int>[];
    await display(tester, total: 100, current: 1, changed: changes.add);
    expect(tester.widget<IconButton>(find.byKey(previous)).onPressed, isNull);
    expect(page(1), findsOneWidget);
    expect(page(2), findsOneWidget);
    expect(page(3), findsOneWidget);
    await tester.tap(page(1));
    expect(changes, isEmpty);
    await tester.tap(find.byKey(next));
    expect(changes, [2]);
    await display(tester, total: 100, current: 100, changed: changes.add);
    expect(tester.widget<IconButton>(find.byKey(next)).onPressed, isNull);
    expect(page(98), findsOneWidget);
    expect(page(100), findsOneWidget);
    await tester.tap(find.byKey(previous));
    expect(changes, [2, 99]);
  });

  testWidgets('jump rejects out-of-range values and accepts Persian digits',
      (tester) async {
    final changes = <int>[];
    await display(tester, total: 50, current: 2, changed: changes.add);
    await tester.tap(find.byKey(jump));
    await tester.pumpAndSettle();
    final input = find.byKey(const ValueKey('pagination-jump-input'));
    await tester.enterText(input, '۵۱');
    await tester.tap(find.text('برو'));
    await tester.pumpAndSettle();
    expect(find.text('شماره صفحه معتبر نیست.'), findsOneWidget);
    expect(changes, isEmpty);
    await tester.enterText(input, '۱۷');
    await tester.tap(find.text('برو'));
    await tester.pumpAndSettle();
    expect(changes, [17]);
  });

  testWidgets('narrow RTL layout stays usable for very large page counts',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 640);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final changes = <int>[];
    await display(tester,
        total: 1000000,
        current: 999999,
        changed: changes.add,
        direction: TextDirection.rtl);
    expect(tester.takeException(), isNull);
    expect(page(999998), findsOneWidget);
    expect(page(1000000), findsOneWidget);
    expect(tester.getCenter(find.byKey(previous)).dx,
        greaterThan(tester.getCenter(find.byKey(next)).dx));
    await tester.tap(find.byKey(next));
    expect(changes, [1000000]);
  });
}
