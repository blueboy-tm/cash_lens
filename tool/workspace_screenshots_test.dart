// Real Flutter widget renders using a disposable file-backed workspace.
// Run explicitly with CASH_LENS_SCREENSHOT_DIR and CASH_LENS_DEMO_WORKSPACE.
import 'dart:io';
import 'dart:ui' as ui;
import 'package:cash_lens/logic/financial_core/ledger.dart';
import 'package:cash_lens/logic/financial_core/workspace_repository.dart';
import 'package:cash_lens/presentation/financial_core/workspace_app.dart';
import 'package:cash_lens/presentation/financial_core/workspace_preferences.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

void main() {
  final output = Platform.environment['CASH_LENS_SCREENSHOT_DIR'];
  final workspace = Platform.environment['CASH_LENS_DEMO_WORKSPACE'];
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    if (output == null || workspace == null) return;
    final fonts = FontLoader('Estedad');
    for (final weight in ['Regular', 'Medium', 'Bold']) {
      fonts.addFont(Future.value(ByteData.sublistView(
          File('assets/fonts/Estedad/Estedad-$weight.ttf').readAsBytesSync())));
    }
    await fonts.load();
    final icons = FontLoader('MaterialIcons');
    icons.addFont(Future.value(ByteData.sublistView(File(p.join(
            Platform.environment['FLUTTER_ROOT'] ??
                Platform.resolvedExecutable
                    .split('${p.separator}bin${p.separator}cache${p.separator}')
                    .first,
            'bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf'))
        .readAsBytesSync())));
    await icons.load();
  });
  testWidgets('capture actual v2 UI with synthetic account history',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(440, 950));
    final boundary = GlobalKey();
    final repo = WorkspaceRepository(workspace!);
    Future<void> waitFor(Finder finder) async {
      for (var i = 0; i < 200; i++) {
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 20)));
        await tester.pump(const Duration(milliseconds: 30));
        if (finder.evaluate().isNotEmpty) return;
      }
      expect(finder, findsWidgets);
    }

    Future<void> capture(String name) async {
      await tester.pumpAndSettle();
      final render =
          boundary.currentContext!.findRenderObject() as RenderRepaintBoundary;
      final bytes = await tester.runAsync(() async {
        final image = await render.toImage(pixelRatio: 2);
        try {
          return (await image.toByteData(format: ui.ImageByteFormat.png))!
              .buffer
              .asUint8List();
        } finally {
          image.dispose();
        }
      });
      File(p.join(output!, name)).writeAsBytesSync(bytes!);
      expect(tester.takeException(), isNull);
    }

    await tester.runAsync(() async {
      if (repo.exists) return;
      await repo.call<void>('initialize',
          {'currency': CurrencySpec(code: 'TRY', name: 'لیر', exponent: 2)});
      await repo.call<void>('currency',
          {'value': CurrencySpec(code: 'TOMAN', name: 'تومان', exponent: 0)});
      final bank = await repo.call<int>('account',
          {'name': 'بانک نمونه', 'kind': AccountKind.owned, 'currency': 'TRY'});
      final person = await repo.call<int>('account', {
        'name': 'طرف‌حساب نمونه',
        'kind': AccountKind.counterparty,
        'currency': 'TRY'
      });
      final holding = await repo.call<int>('account', {
        'name': 'حساب واسط',
        'kind': AccountKind.counterparty,
        'currency': 'TOMAN'
      });
      await repo.call<int>('opening', {
        'requestId': 'demo-opening',
        'account': bank,
        'currency': 'TRY',
        'amount': '10000'
      });
      await repo.call<int>('purchase', {
        'requestId': 'demo-purchase',
        'account': bank,
        'currency': 'TRY',
        'label': 'خرید نمونه',
        'amount': '1000',
        'shares': [(account: person, cost: '1000', charge: '1050')]
      });
      await repo.call<int>('exchange', {
        'requestId': 'demo-exchange1',
        'account': person,
        'currency': 'TRY',
        'label': 'دریافت و تسویه',
        'targets': [
          (
            account: holding,
            currency: 'TOMAN',
            source: '1050',
            destination: '6300000'
          )
        ]
      });
      await repo.call<int>('exchange', {
        'requestId': 'demo-exchange2',
        'account': holding,
        'currency': 'TOMAN',
        'label': 'تسویه به بانک',
        'targets': [
          (
            account: bank,
            currency: 'TRY',
            source: '6300000',
            destination: '1070'
          )
        ]
      });
    });
    final preferences = WorkspacePreferences();
    addTearDown(preferences.dispose);
    if (Platform.environment['CASH_LENS_SCREENSHOT_THEME'] == 'dark') {
      preferences.update(themeMode: ThemeMode.dark);
    }
    await tester.pumpWidget(RepaintBoundary(
        key: boundary,
        child: LedgerWorkspaceApp(repository: repo, preferences: preferences)));
    await waitFor(find.text('10,070.00 TRY'));
    await capture('01-dashboard.png');
    await tester.tap(find.text('گزارش‌ها'));
    await waitFor(find.text('نمودار عایدی و هزینه'));
    await capture('08-report-overview.png');
    await tester.ensureVisible(find.text('نمودار عایدی و هزینه'));
    await capture('09-report-chart.png');
    Navigator.of(tester.element(find.text('نمودار عایدی و هزینه'))).pop();
    await tester.pumpAndSettle();
    await tester.tap(find.text('حساب‌ها'));
    await tester.pumpAndSettle();
    await capture('02-accounts.png');
    await tester.tap(find.text('بانک نمونه'));
    await waitFor(find.text('تسویه به بانک'));
    await capture('03-statement.png');
    await tester.tap(find.text('ثبت تراکنش'));
    await tester.pumpAndSettle();
    await capture('04-operation.png');
    await tester.tap(find.text('عملیات بیشتر'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('خرید و فروش'));
    await tester.pumpAndSettle();
    await capture('05-purchase.png');
    Navigator.of(tester.element(find.text('نوع تراکنش'))).pop();
    await tester.pumpAndSettle();
    Navigator.of(tester.element(find.text('تسویه به بانک'))).pop();
    await tester.pump(const Duration(milliseconds: 400));
    for (var i = 0; i < 200; i++) {
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump(const Duration(milliseconds: 30));
      if (find.byType(LinearProgressIndicator).evaluate().isEmpty) break;
    }
    await tester.pumpAndSettle();
    await tester.tap(find.text('تنظیمات'));
    await tester.pumpAndSettle();
    await capture('06-settings.png');
    final empty = WorkspaceRepository(p.join(workspace, 'unused-preview'));
    await tester
        .pumpWidget(RepaintBoundary(key: GlobalKey(), child: const SizedBox()));
    await tester.pumpWidget(RepaintBoundary(
        key: boundary, child: LedgerWorkspaceApp(repository: empty)));
    await tester.pumpAndSettle();
    await capture('07-start-migration.png');
    await tester.pumpWidget(const SizedBox());
    await tester.binding.setSurfaceSize(null);
  }, skip: output == null || workspace == null);
}
