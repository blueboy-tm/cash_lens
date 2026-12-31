import 'package:cash_lens/presentation/base/theme/cash_lens_theme.dart';
import 'package:cash_lens/presentation/transaction/widgets/amount_input.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Widget app(Widget child) => MaterialApp(
        theme: CashLensTheme.light(),
        home: Scaffold(
            body: Directionality(
          textDirection: TextDirection.rtl,
          child: child,
        )),
      );

  testWidgets('deposit and withdrawal show active contrast and retain sign',
      (tester) async {
    final changes = <double>[];
    await tester
        .pumpWidget(app(AmountInput(value: 125, onChanged: changes.add)));

    SegmentedButton<bool> control() => tester
        .widget<SegmentedButton<bool>>(find.byType(SegmentedButton<bool>));
    Color? background(Set<WidgetState> states) =>
        control().style?.backgroundColor?.resolve(states);
    Color? foreground(Set<WidgetState> states) =>
        control().style?.foregroundColor?.resolve(states);

    expect(control().selected, {false});
    expect(control().showSelectedIcon, isTrue);
    expect(background({WidgetState.selected}), CashLensTheme.positive);
    expect(foreground({WidgetState.selected}), Colors.white);
    expect(background({}), Colors.white);
    await tester.tap(find.text('برداشت'));
    await tester.pumpAndSettle();
    expect(control().selected, {true});
    expect(background({WidgetState.selected}), CashLensTheme.negative);
    expect(foreground({WidgetState.selected}), Colors.white);
    expect(changes.last, -125);
    await tester.tap(find.text('واریز'));
    await tester.pumpAndSettle();
    expect(control().selected, {false});
    expect(changes.last, 125);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'editing withdrawal preserves selection and hidden transfer toggle',
      (tester) async {
    await tester.pumpWidget(app(AmountInput(value: -42, onChanged: (_) {})));
    final control = tester.widget<SegmentedButton<bool>>(
      find.byType(SegmentedButton<bool>),
    );
    expect(control.selected, {true});
    await tester.pumpWidget(app(AmountInput(
      key: const ValueKey('transfer'),
      value: 42,
      hideToggleButtons: true,
      onChanged: (_) {},
    )));
    expect(find.byType(SegmentedButton<bool>), findsNothing);
    expect(find.byType(TextFormField), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('direction selector fits a narrow screen at large text scale',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 568);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(app(MediaQuery(
      data: const MediaQueryData(textScaler: TextScaler.linear(2)),
      child: AmountInput(value: 42, onChanged: (_) {}),
    )));
    await tester.pumpAndSettle();
    expect(find.text('واریز'), findsOneWidget);
    expect(find.text('برداشت'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
