import 'package:cash_lens/logic/constants/database/database.dart';
import 'package:cash_lens/logic/transaction/bloc/transaction_bloc.dart';
import 'package:cash_lens/logic/transaction/transaction_queries.dart';
import 'package:cash_lens/presentation/transaction/screens/transaction_list.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/test_database.dart';

void main() {
  setUpAll(configureTestSqlite);
  late Database db;
  late TransactionBloc bloc;
  late int account;
  setUp(() async {
    db = createTestDatabase();
    Database.instance = db;
    bloc = TransactionBloc();
    account = await db.addAccount(title: 'Fixture bank', description: '');
    final seconds = DateTime(2026, 5, 1).millisecondsSinceEpoch ~/ 1000;
    await db.batch((batch) {
      for (var i = 1; i <= 51; i++) {
        batch.customStatement(
            'INSERT INTO txn(title,account,amount,balance,description,date) VALUES (?,?,?,?,?,?)',
            ['Entry $i', account, 1.0, (i - 1).toDouble(), '', seconds]);
      }
    });
  });
  tearDown(() async {
    await bloc.close();
    await db.close();
  });

  Future<void> waitFor(
      WidgetTester tester, Future<TransactionState> future) async {
    await tester.runAsync(() => future.timeout(const Duration(seconds: 5)));
    await tester.pumpAndSettle();
  }

  testWidgets(
      'screen navigates pages, keeps search on empty results and clamps after deletion',
      (tester) async {
    final initial =
        bloc.stream.firstWhere((s) => s is TransactionList && s.page == 1);
    await tester.pumpWidget(MaterialApp(
        home: BlocProvider.value(
            value: bloc, child: TransactionListScreen(id: account))));
    await waitFor(tester, initial);
    expect(find.text('Entry 51'), findsOneWidget);
    final second =
        bloc.stream.firstWhere((s) => s is TransactionList && s.page == 2);
    await tester.tap(find.byKey(const ValueKey('pagination-next')));
    await waitFor(tester, second);
    expect(find.text('Entry 1'), findsOneWidget);
    final clamped =
        bloc.stream.firstWhere((s) => s is TransactionList && s.count == 50);
    await tester.runAsync(() async {
      await db.deleteTransaction(1);
      bloc.add(TransactionListEvent(
          queries: TransactionQueries(account: account, page: 2)));
    });
    await waitFor(tester, clamped);
    expect(find.byKey(const ValueKey('pagination-next')), findsNothing);
    expect(find.text('Entry 51'), findsOneWidget);
    final field = find.byType(TextFormField);
    final empty =
        bloc.stream.firstWhere((s) => s is TransactionList && s.count == 0);
    await tester.enterText(field, 'missing');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await waitFor(tester, empty);
    expect(find.text('هیچ تراکنشی یافت نشد!'), findsOneWidget);
    expect(field, findsOneWidget);
    final recovered =
        bloc.stream.firstWhere((s) => s is TransactionList && s.count == 50);
    await tester.enterText(field, '');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await waitFor(tester, recovered);
    expect(find.text('Entry 51'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
