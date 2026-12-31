import 'package:cash_lens/presentation/base/widgets/desktop_refresh_button.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('mobile has no desktop refresh action', (tester) async {
    var calls = 0;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
          appBar: AppBar(actions: [
        DesktopRefreshButton(onRefresh: () async {
          calls++;
        }),
      ])),
    ));
    expect(find.byTooltip('تازه‌سازی (F5)'), findsNothing);
    await tester.sendKeyEvent(LogicalKeyboardKey.f5);
    expect(calls, 0);
  }, variant: TargetPlatformVariant.mobile());

  testWidgets('F5 refreshes only the visible page and not behind another route',
      (tester) async {
    var active = 0;
    var inactive = 0;
    await tester.pumpWidget(MaterialApp(
      home: Builder(
          builder: (context) => Scaffold(
                appBar: AppBar(actions: [
                  DesktopRefreshButton(
                      active: false,
                      onRefresh: () async {
                        inactive++;
                      }),
                  DesktopRefreshButton(onRefresh: () async {
                    active++;
                  }),
                ]),
                body: TextButton(
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                        builder: (_) =>
                            const Scaffold(body: Text('Other page'))),
                  ),
                  child: const Text('Next'),
                ),
              )),
    ));
    await tester.sendKeyEvent(LogicalKeyboardKey.f5);
    await tester.pumpAndSettle();
    expect(active, 1);
    expect(inactive, 0);
    await tester.tap(find.text('Next'));
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.f5);
    await tester.pumpAndSettle();
    expect(active, 1);
    expect(inactive, 0);
  }, variant: TargetPlatformVariant.desktop());
}
