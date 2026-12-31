import 'dart:io';

import 'package:cash_lens/presentation/base/theme/cash_lens_theme.dart';
import 'package:cash_lens/presentation/financial_core/workspace_window_appearance.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

double contrast(Color a, Color b) {
  final x = a.computeLuminance();
  final y = b.computeLuminance();
  return x > y ? (x + .05) / (y + .05) : (y + .05) / (x + .05);
}

void main() {
  test('dark surfaces preserve readable text and action contrast', () {
    final theme = CashLensTheme.dark();
    final c = theme.colorScheme;
    expect(theme.brightness, Brightness.dark);
    expect(theme.scaffoldBackgroundColor, isNot(c.surface));
    expect(theme.inputDecorationTheme.fillColor, isNot(c.surface));
    for (final background in [
      theme.scaffoldBackgroundColor,
      c.surface,
      theme.inputDecorationTheme.fillColor!,
      c.secondaryContainer,
    ]) {
      expect(contrast(c.onSurface, background), greaterThanOrEqualTo(4.5));
      expect(
          contrast(c.onSurfaceVariant, background), greaterThanOrEqualTo(4.5));
    }
    expect(contrast(c.primary, c.onPrimary), greaterThanOrEqualTo(4.5));
    expect(contrast(const Color(0xff83d8b4), c.surface),
        greaterThanOrEqualTo(4.5));
    expect(contrast(const Color(0xffffaaa5), c.surface),
        greaterThanOrEqualTo(4.5));
  });

  testWidgets('native window follows light, dark and live system brightness',
      (tester) async {
    final calls = <MethodCall>[];
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(WorkspaceWindowAppearance.channel,
        (call) async {
      calls.add(call);
      return null;
    });
    final dispatcher = tester.binding.platformDispatcher;
    addTearDown(() {
      messenger.setMockMethodCallHandler(
          WorkspaceWindowAppearance.channel, null);
      dispatcher.clearPlatformBrightnessTestValue();
    });
    Widget app(ThemeMode mode) => MaterialApp(
          theme: CashLensTheme.light(),
          darkTheme: CashLensTheme.dark(),
          themeMode: mode,
          builder: (_, child) => WorkspaceWindowAppearance(child: child!),
          home: const Scaffold(body: Text('Test')),
        );
    await tester.pumpWidget(app(ThemeMode.light));
    await tester.pumpAndSettle();
    await tester.pumpWidget(app(ThemeMode.dark));
    await tester.pumpAndSettle();
    dispatcher.platformBrightnessTestValue = Brightness.dark;
    await tester.pumpWidget(app(ThemeMode.system));
    await tester.pumpAndSettle();
    dispatcher.platformBrightnessTestValue = Brightness.light;
    await tester.pumpAndSettle();
    expect(calls.map((call) => call.method).toSet(), {'setDarkMode'});
    expect(calls.map((call) => call.arguments), [false, true, false]);
  }, skip: !Platform.isLinux && !Platform.isWindows);
}
