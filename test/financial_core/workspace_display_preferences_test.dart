import 'dart:io';

import 'package:cash_lens/logic/financial_core/ledger.dart';
import 'package:cash_lens/logic/financial_core/workspace_repository.dart';
import 'package:cash_lens/presentation/financial_core/workspace_app.dart';
import 'package:cash_lens/presentation/financial_core/workspace_preferences.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

void main() {
  Future<void> waitFor(WidgetTester tester, Finder finder) async {
    for (var i = 0; i < 160; i++) {
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump(const Duration(milliseconds: 30));
      if (finder.evaluate().isNotEmpty) return;
    }
    expect(finder, findsWidgets);
  }

  Future<void> choose(WidgetTester tester, String key, String option) async {
    final field = find.byKey(ValueKey(key));
    await tester.ensureVisible(field);
    await tester.tap(field);
    await tester.pumpAndSettle();
    await tester.tap(find.text(option).last);
    await tester.pumpAndSettle();
  }

  test('preferences persist independently of date locale, theme and ledger',
      () {
    final temp = Directory.systemTemp.createTempSync('cashlens-display-');
    try {
      final first = WorkspacePreferences(documents: temp.path);
      first.update(
          language: 'ku',
          dateLanguage: 'tr',
          namedMonths: true,
          themeMode: ThemeMode.dark);
      final restored = WorkspacePreferences(documents: temp.path);
      expect(restored.language, 'ku');
      expect(restored.dateLanguage, 'tr');
      expect(restored.themeMode, ThemeMode.dark);
      expect(restored.date(DateTime(2026, 8, 12, 16, 31, 5)),
          '12 Ağustos 2026 16:31:05');
      restored.update(language: 'en');
      expect(restored.date(DateTime(2026, 8, 12, 16, 31, 5)),
          '12 Ağustos 2026 16:31:05');
      restored.update(dateLanguage: 'en');
      expect(restored.date(DateTime(2026, 2, 3, 8, 2, 1)),
          '3 February 2026 08:02:01');
      for (final locale in [
        ('ar', 'أغسطس'),
        ('de', 'August'),
        ('es', 'agosto'),
        ('fr', 'août'),
      ]) {
        restored.update(language: locale.$1, dateLanguage: locale.$1);
        expect(restored.date(DateTime(2026, 8, 12, 16, 31, 5)),
            contains(locale.$2));
        final reopened = WorkspacePreferences(documents: temp.path);
        expect(reopened.language, locale.$1);
        expect(reopened.dateLanguage, locale.$1);
        reopened.dispose();
      }
      restored.update(dateLanguage: 'en');

      restored.update(namedMonths: false, themeMode: ThemeMode.system);
      expect(
          restored.date(DateTime(2026, 2, 3, 8, 2, 1)), '2026-02-03 08:02:01');
      expect(temp.listSync().map((f) => p.basename(f.path)),
          ['cash-lens-v2-ui.json']);
      first.dispose();
      restored.dispose();
    } finally {
      temp.deleteSync(recursive: true);
    }
  });

  testWidgets(
      'select settings, change language and theme, inspect split at narrow RTL and LTR widths',
      (tester) async {
    final temp = Directory.systemTemp.createTempSync('cashlens-display-ui-');
    final repo = WorkspaceRepository(p.join(temp.path, 'v2'));
    final prefs = WorkspacePreferences(documents: temp.path);
    final moment = DateTime(2026, 8, 12, 16, 31, 5);
    try {
      await tester.runAsync(() async {
        await repo.call<void>('initialize',
            {'currency': CurrencySpec(code: 'TRY', name: 'Lira', exponent: 2)});
        final bank = await repo.call<int>('account',
            {'name': 'Bank', 'kind': AccountKind.owned, 'currency': 'TRY'});
        final a = await repo.call<int>('account', {
          'name': 'مریم با نام طولانی نمونه',
          'kind': AccountKind.counterparty,
          'currency': 'TRY'
        });
        final b = await repo.call<int>('account', {
          'name': 'Fatemeh',
          'kind': AccountKind.counterparty,
          'currency': 'TRY'
        });
        await repo.call<int>('purchase', {
          'account': bank,
          'currency': 'TRY',
          'amount': '90',
          'shares': [
            (account: a, cost: '50', charge: '55'),
            (account: b, cost: '40', charge: '44')
          ],
          'requestId': 'split',
          'label': 'خرید نمونه',
          'date': moment,
        });
      });
      await tester.binding.setSurfaceSize(const Size(440, 900));
      await tester
          .pumpWidget(LedgerWorkspaceApp(repository: repo, preferences: prefs));
      await waitFor(tester, find.text('تنظیمات'));
      expect(Directionality.of(tester.element(find.text('تنظیمات'))),
          TextDirection.rtl);
      await tester.tap(find.text('تنظیمات'));
      await tester.pumpAndSettle();
      await choose(tester, 'زبان برنامه', 'English');
      expect(find.text('Settings'), findsOneWidget);
      expect(Directionality.of(tester.element(find.text('Settings'))),
          TextDirection.ltr);
      await choose(tester, 'تم برنامه', 'Dark');
      expect(Theme.of(tester.element(find.text('Settings'))).brightness,
          Brightness.dark);
      await choose(tester, 'زبان نمایش تاریخ', 'Türkçe');
      await choose(tester, 'قالب تاریخ', 'Month name');
      expect(prefs.date(moment), '12 Ağustos 2026 16:31:05');
      await choose(tester, 'زبان برنامه', 'Kurdî (Kurmancî)');
      expect(prefs.language, 'ku');
      expect(prefs.dateLanguage, 'tr');
      expect(Directionality.of(tester.element(find.byType(NavigationBar))),
          TextDirection.ltr);
      for (final option in [
        ('العربية', 'ar', TextDirection.rtl),
        ('Deutsch', 'de', TextDirection.ltr),
        ('Español', 'es', TextDirection.ltr),
        ('Français', 'fr', TextDirection.ltr),
      ]) {
        await choose(tester, 'زبان برنامه', option.$1);
        expect(prefs.language, option.$2);
        expect(prefs.dateLanguage, 'tr');
        expect(Directionality.of(tester.element(find.byType(NavigationBar))),
            option.$3);
        expect(find.text(prefs.translate('تنظیمات')), findsWidgets);
        expect(tester.takeException(), isNull);
        await tester.binding.setSurfaceSize(const Size(320, 640));
        tester.platformDispatcher.textScaleFactorTestValue = 1.3;
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        await tester.binding.setSurfaceSize(const Size(440, 900));
        tester.platformDispatcher.clearTextScaleFactorTestValue();
        await tester.pumpAndSettle();
      }
      await choose(tester, 'زبان برنامه', 'English');
      await tester.tap(find.text('Accounts'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Bank'));
      await tester.tap(find.text('Bank'));
      await waitFor(tester, find.text('خرید نمونه'));
      expect(find.textContaining('12 Ağustos 2026 16:31:05'), findsWidgets);
      await tester.tap(find.text('خرید نمونه'));
      await waitFor(tester, find.text('Transaction date and time'));
      expect(find.text('12 Ağustos 2026 16:31:05'), findsOneWidget);
      await tester.binding.setSurfaceSize(const Size(320, 640));
      tester.platformDispatcher.textScaleFactorTestValue = 1.3;
      await tester.pumpAndSettle();
      for (final lang in ['en', 'fa']) {
        prefs.update(language: lang);
        await tester.pumpAndSettle();
        for (final person in ['مریم با نام طولانی نمونه', 'Fatemeh']) {
          final title = find
              .textContaining('$person • ${lang == 'en' ? 'Share' : 'سهم'} #');
          if (title.evaluate().isEmpty) {
            await tester.scrollUntilVisible(title, 180,
                scrollable: find.byType(Scrollable).first);
          }
          final card =
              find.ancestor(of: title, matching: find.byType(Card)).first;
          final button = find
              .descendant(of: card, matching: find.byType(OutlinedButton))
              .first;
          await tester.ensureVisible(button);
          await tester.pumpAndSettle();
          final bounds = tester.getRect(card);
          final b = tester.getRect(button);
          expect(bounds.left <= b.left && bounds.right >= b.right, isTrue);
          expect(bounds.top <= b.top && bounds.bottom >= b.bottom, isTrue);
          expect(tester.takeException(), isNull);
        }
        await tester.drag(find.byType(ListView).first, const Offset(0, 1500));
        await tester.pumpAndSettle();
      }
    } finally {
      await tester.pumpWidget(const SizedBox());
      tester.platformDispatcher.clearTextScaleFactorTestValue();
      await tester.binding.setSurfaceSize(null);
      prefs.dispose();
      temp.deleteSync(recursive: true);
    }
  });

  testWidgets(
      'select clock time, change the date, and persist both in the statement',
      (tester) async {
    final temp = Directory.systemTemp.createTempSync('cashlens-clock-ui-');
    final repo = WorkspaceRepository(p.join(temp.path, 'v2'));
    final prefs = WorkspacePreferences()
      ..update(language: 'en', dateLanguage: 'en');
    int bank = 0;
    try {
      await tester.runAsync(() async {
        await repo.call<void>('initialize',
            {'currency': CurrencySpec(code: 'TRY', name: 'Lira', exponent: 2)});
        bank = await repo.call<int>('account',
            {'name': 'Bank', 'kind': AccountKind.owned, 'currency': 'TRY'});
      });
      await tester.binding.setSurfaceSize(const Size(520, 900));
      await tester
          .pumpWidget(LedgerWorkspaceApp(repository: repo, preferences: prefs));
      await waitFor(tester, find.text('Record transaction'));

      await tester.tap(find.text('Record transaction'));
      await tester.pumpAndSettle();
      await tester.enterText(find.widgetWithText(TextField, 'Amount'), '10');
      final timeTile = find.widgetWithText(ListTile, 'Transaction time');
      await tester.ensureVisible(timeTile);

      await tester.tap(timeTile);
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('Switch to text input mode'));
      await tester.pumpAndSettle();
      final clockFields = find.descendant(
          of: find.byType(TimePickerDialog), matching: find.byType(TextField));
      expect(clockFields, findsNWidgets(2));
      await tester.enterText(clockFields.at(0), '13');
      await tester.enterText(clockFields.at(1), '27');

      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      expect(find.text('13:27:00'), findsOneWidget);
      final dateTile = find.widgetWithText(ListTile, 'Transaction date');
      await tester.ensureVisible(dateTile);

      await tester.tap(dateTile);
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Switch to input'));
      await tester.pumpAndSettle();
      await tester.enterText(
          find.descendant(
              of: find.byType(DatePickerDialog),
              matching: find.byType(TextField)),
          '8/12/2020');

      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      expect(find.text('2020-08-12'), findsOneWidget);
      expect(find.text('13:27:00'), findsOneWidget);
      final save = find.widgetWithText(FilledButton, 'Save');
      await tester.ensureVisible(save);

      await tester.tap(save);
      await waitFor(tester, find.text('10.00 TRY'));

      final page = await tester.runAsync(() => WorkspaceRepository(
              repo.directory)
          .call<({List<StatementEntry> rows, int page, int pages, int count})>(
              'statement', {'account': bank, 'currency': 'TRY'}));
      expect(page!.rows.single.date.toLocal(), DateTime(2020, 8, 12, 13, 27));
      expect(tester.takeException(), isNull);
    } finally {
      await tester.pumpWidget(const SizedBox());
      await tester.binding.setSurfaceSize(null);
      prefs.dispose();
      temp.deleteSync(recursive: true);
    }
  });
}
