import 'package:cash_lens/logic/account/bloc/account_bloc.dart';
import 'package:cash_lens/logic/constants/database/database.dart';
import 'package:cash_lens/logic/constants/router/router.dart';
import 'package:cash_lens/logic/dashboard/cubit/dashboard_cubit.dart';
import 'package:cash_lens/logic/transaction/bloc/transaction_bloc.dart';
import 'package:cash_lens/main.dart';
import 'package:cash_lens/presentation/account/screens/account_list.dart';
import 'package:cash_lens/presentation/base/theme/cash_lens_theme.dart';
import 'package:cash_lens/presentation/dashboard/screens/dashboard.dart';
import 'package:cash_lens/presentation/settings/screens/settings.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/intl.dart' as intl;
import 'package:package_info_plus/package_info_plus.dart';

import 'support/test_database.dart';

void main() {
  setUpAll(() async {
    configureTestSqlite();
    final fonts = FontLoader('Estedad');
    for (final weight in [
      'Regular',
      'Medium',
      'SemiBold',
      'Bold',
      'ExtraBold'
    ]) {
      fonts
          .addFont(rootBundle.load('assets/fonts/Estedad/Estedad-$weight.ttf'));
    }
    await fonts.load();
    PackageInfo.setMockInitialValues(
        appName: 'Cash Lens',
        packageName: 'fixture',
        version: '1.0.0',
        buildNumber: '1',
        buildSignature: '');
  });
  late Database db;
  late DashboardCubit dashboard;
  late AccountBloc accountBloc;
  late TransactionBloc transactionBloc;
  final date = DateTime(2026, 12, 15, 12);
  String money(num amount) =>
      (intl.NumberFormat.decimalPattern('fa')..maximumFractionDigits = 8)
          .format(amount);

  setUp(() {
    db = createTestDatabase();
    Database.instance = db;
    dashboard = DashboardCubit(now: () => date);
    accountBloc = AccountBloc();
    transactionBloc = TransactionBloc();
  });
  tearDown(() async {
    await accountBloc.close();
    await transactionBloc.close();
    await dashboard.close();
    await db.close();
  });
  void size(WidgetTester tester, Size s) {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = s;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
  }

  Widget wrap(Widget home,
          {double scale = 1, Locale locale = const Locale('fa')}) =>
      MaterialApp(
          locale: locale,
          supportedLocales: const [Locale('fa'), Locale('en')],
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          theme: CashLensTheme.light(),
          builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context)
                  .copyWith(textScaler: TextScaler.linear(scale)),
              child: child!),
          home: home);

  testWidgets(
      'empty dashboard creates a personal account through actual application route',
      (tester) async {
    size(tester, const Size(390, 844));
    router.go('/');
    await tester.pumpWidget(MultiBlocProvider(providers: [
      BlocProvider.value(value: accountBloc),
      BlocProvider.value(value: transactionBloc),
      BlocProvider.value(value: dashboard)
    ], child: const App()));
    await tester.pumpAndSettle();
    expect(find.text('هنوز حساب شخصی ندارید'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('dashboard-add-personal')));
    await tester.pumpAndSettle();
    expect(tester.widget<Switch>(find.byType(Switch)).value, true);
    await tester.enterText(find.byType(TextFormField).first, 'حساب آزمایشی');
    final addButton = find.widgetWithText(ElevatedButton, 'افزودن');
    await tester.ensureVisible(addButton);
    await tester.tap(addButton);
    for (var i = 0;
        i < 100 && !(dashboard.state.account?.isNotEmpty ?? false);
        i++) {
      await tester.pump(const Duration(milliseconds: 30));
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)));
    }
    final accounts = dashboard.state.account;
    expect(accounts, isNotEmpty,
        reason:
            'Account addition must reload dashboard after navigation returns');
    expect(accounts?.single.title, 'حساب آزمایشی');
    expect(accounts?.single.personal, true);
    await tester.pumpAndSettle();
    expect(find.text('هنوز حساب شخصی ندارید'), findsNothing);
    expect(find.text('حساب آزمایشی'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('dashboard uses real balances, period selection and privacy',
      (tester) async {
    size(tester, const Size(390, 844));
    await tester.runAsync(() async {
      final id = await db.addAccount(
          title: 'Fixture bank', description: '', personal: true);
      await db.addTransaction(
          title: 'Earlier income',
          account: id,
          amount: 1000,
          description: '',
          date: DateTime(2026, 1, 1));
      await db.addTransaction(
          title: 'Month income',
          account: id,
          amount: 500.5,
          description: '',
          date: date);
      await db.addTransaction(
          title: 'Month expense',
          account: id,
          amount: -20.25,
          description: '',
          date: date);
      await dashboard.reload();
    });
    await tester.pumpWidget(wrap(
        BlocProvider.value(value: dashboard, child: const DashboardScreen())));
    await tester.pumpAndSettle();
    expect(find.text(money(500.5)), findsOneWidget);
    expect(find.text(money(20.25)), findsOneWidget);
    expect(find.text(money(1480.25)), findsWidgets);
    await tester.tap(find.byKey(const ValueKey('dashboard-period-2')));
    await tester.pumpAndSettle();
    expect(find.text(money(1500.5)), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('dashboard-toggle-amounts')));
    await tester.pumpAndSettle();
    expect(find.text(money(1500.5)), findsNothing);
    expect(find.text('••••'), findsWidgets);
    await tester.tap(find.byKey(const ValueKey('dashboard-toggle-amounts')));
    await tester.pumpAndSettle();
    expect(find.text(money(1500.5)), findsOneWidget);
  });

  testWidgets('narrow dashboard at large text scale remains scrollable',
      (tester) async {
    size(tester, const Size(320, 568));
    await tester.runAsync(() => dashboard.reload());
    await tester.pumpWidget(wrap(
        BlocProvider.value(value: dashboard, child: const DashboardScreen()),
        scale: 2));
    await tester.pumpAndSettle();
    await tester
        .ensureVisible(find.byKey(const ValueKey('dashboard-add-personal')));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(
        find.byKey(const ValueKey('dashboard-add-personal')), findsOneWidget);
  });

  testWidgets('account list retains search when no matching accounts exist',
      (tester) async {
    size(tester, const Size(390, 844));
    await tester.runAsync(() async {
      await db.addAccount(title: 'Fixture bank', description: '');
      final ready = accountBloc.stream.firstWhere((s) => s is AccountList);
      accountBloc.add(AccountListEvent());
      await ready;
    });
    await tester.pumpWidget(wrap(BlocProvider.value(
        value: accountBloc, child: const AccountListScreen())));
    await tester.pumpAndSettle();
    expect(find.text('Fixture bank'), findsOneWidget);
    await tester.enterText(find.byType(TextFormField), 'missing');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    for (var i = 0;
        i < 100 &&
            !(accountBloc.state is AccountList &&
                (accountBloc.state as AccountList).accounts.isEmpty);
        i++) {
      await tester.pump(const Duration(milliseconds: 30));
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)));
    }
    await tester.pumpAndSettle();
    expect(find.text('هیچ حسابی یافت نشد!'), findsOneWidget);
    expect(find.byType(TextFormField), findsOneWidget);
    await tester.tap(find.text('پاک کردن جستجو'));
    for (var i = 0;
        i < 100 &&
            !(accountBloc.state is AccountList &&
                (accountBloc.state as AccountList).accounts.isNotEmpty);
        i++) {
      await tester.pump(const Duration(milliseconds: 30));
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)));
    }
    await tester.pumpAndSettle();
    expect(find.text('Fixture bank'), findsOneWidget);
  });

  testWidgets('detail chevrons point forward in Persian and English',
      (tester) async {
    size(tester, const Size(390, 844));
    await tester.runAsync(() async {
      await db.addAccount(
          title: 'Fixture bank', description: '', personal: true);
      await dashboard.reload();
      final ready = accountBloc.stream.firstWhere((s) => s is AccountList);
      accountBloc.add(AccountListEvent());
      await ready;
    });

    for (final locale in [const Locale('fa'), const Locale('en')]) {
      final rtl = locale.languageCode == 'fa';
      for (final (screen, count) in <(Widget, int)>[
        (
          BlocProvider.value(value: dashboard, child: const DashboardScreen()),
          1
        ),
        (
          BlocProvider.value(
              value: accountBloc, child: const AccountListScreen()),
          1
        ),
        (const SettingsScreen(), 3),
      ]) {
        await tester.pumpWidget(wrap(screen, locale: locale));
        await tester.pumpAndSettle();
        final chevrons = find.byIcon(Icons.chevron_right);
        expect(chevrons, findsNWidgets(count));
        if (count == 1) {
          // The end chevron belongs at the card edge, not near the middle.
          final arrow = tester.getRect(chevrons);
          Row? cardRow;
          chevrons.evaluate().single.visitAncestorElements((element) {
            if (element.widget is Row) {
              cardRow = element.widget as Row;
              return false;
            }
            return true;
          });
          final balance = find.descendant(
            of: find.byWidget(cardRow!),
            matching: find.text(
                intl.NumberFormat.decimalPattern(locale.languageCode)
                    .format(0)),
          );
          final amount = tester.getRect(balance);
          if (rtl) {
            expect(arrow.left, lessThan(65));
            expect(amount.left - arrow.right, inInclusiveRange(0, 12));
          } else {
            expect(arrow.right, greaterThan(325));
            expect(arrow.left - amount.right, inInclusiveRange(0, 12));
          }
        }
        expect(Icons.chevron_right.matchTextDirection, isTrue);
        for (final element in chevrons.evaluate()) {
          expect(Directionality.of(element),
              rtl ? TextDirection.rtl : TextDirection.ltr);
          final flips = find.descendant(
            of: find.byWidget(element.widget),
            matching: find.byWidgetPredicate((widget) =>
                widget is Transform && widget.transform.storage[0] == -1),
          );
          expect(flips, rtl ? findsOneWidget : findsNothing);
        }
        expect(tester.takeException(), isNull);
      }
    }
  });

  testWidgets('desktop dashboard and accounts refresh real data',
      (tester) async {
    size(tester, const Size(1000, 720));
    await tester.runAsync(() => dashboard.reload());
    await tester.pumpWidget(wrap(
        BlocProvider.value(value: dashboard, child: const DashboardScreen())));
    await tester.pumpAndSettle();
    expect(find.text('هنوز حساب شخصی ندارید'), findsOneWidget);
    await tester.runAsync(() => db.addAccount(
        title: 'External personal account', description: '', personal: true));
    final dashboardReady = dashboard.stream.firstWhere((s) =>
        s.account?.any((a) => a.title == 'External personal account') ?? false);
    await tester.sendKeyEvent(LogicalKeyboardKey.f5);
    await tester
        .runAsync(() => dashboardReady.timeout(const Duration(seconds: 5)));
    await tester.pumpAndSettle();
    expect(find.text('External personal account'), findsOneWidget);

    await tester.runAsync(() async {
      final ready = accountBloc.stream.firstWhere((s) => s is AccountList);
      accountBloc.add(AccountListEvent());
      await ready;
    });
    await tester.pumpWidget(wrap(BlocProvider.value(
        value: accountBloc, child: const AccountListScreen())));
    await tester.pumpAndSettle();
    await tester.runAsync(
        () => db.addAccount(title: 'External account', description: ''));
    final ready = accountBloc.stream.firstWhere((s) =>
        s is AccountList &&
        s.accounts.any((a) => a.title == 'External account'));
    await tester.tap(find.byTooltip('تازه‌سازی (F5)'));
    await tester.runAsync(() => ready.timeout(const Duration(seconds: 5)));
    await tester.pumpAndSettle();
    expect(find.text('External account'), findsOneWidget);
    expect(tester.takeException(), isNull);
  }, variant: TargetPlatformVariant.desktop());
}
