import 'package:cash_lens/logic/constants/database/database.dart';
import 'package:cash_lens/logic/transaction/bloc/transaction_bloc.dart';
import 'package:cash_lens/logic/transaction/transaction_queries.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/test_database.dart';

void main() {
  setUpAll(configureTestSqlite);
  late Database db;
  late int a;
  late int b;
  final date = DateTime(2026, 5, 10, 12).millisecondsSinceEpoch ~/ 1000;
  setUp(() async {
    db = createTestDatabase();
    Database.instance = db;
    a = await db.addAccount(title: 'Fixture bank', description: '');
    b = await db.addAccount(title: 'Other account', description: '');
    await db.batch((batch) {
      for (var i = 1; i <= 101; i++) {
        batch.customStatement(
            'INSERT INTO txn(title, account, amount, balance, description, date) VALUES (?, ?, ?, ?, ?, ?)',
            [
              'Entry $i',
              a,
              1.0,
              (i - 1).toDouble(),
              i <= 3 ? 'match' : '',
              date
            ]);
      }
      batch.customStatement(
          'INSERT INTO txn(title,account,amount,balance,description,date) VALUES (?,?,?,?,?,?)',
          ['Other entry', b, 2.0, 0.0, 'match', date]);
    });
  });
  tearDown(() async => db.close());

  test('stable pages at equal timestamps have no skipped or duplicate rows',
      () async {
    final one =
        await db.transactionPage(search: '', account: a, requestedPage: 1);
    final two =
        await db.transactionPage(search: '', account: a, requestedPage: 2);
    final three =
        await db.transactionPage(search: '', account: a, requestedPage: 3);
    expect(one.count, 101);
    expect(one.transactions, hasLength(50));
    expect(two.transactions, hasLength(50));
    expect(three.transactions, hasLength(1));
    expect(
        [...one.transactions, ...two.transactions, ...three.transactions]
            .map((x) => x.id),
        List.generate(101, (i) => 101 - i));
  });

  test('deleting last-page row clamps to previous valid page', () async {
    await db.deleteTransaction(1);
    final result =
        await db.transactionPage(search: '', account: a, requestedPage: 3);
    expect(result.count, 100);
    expect(result.page, 2);
    expect(result.transactions, hasLength(50));
  });

  test('search is scoped to account and clamps out-of-range page', () async {
    final result = await db.transactionPage(
        search: 'match', account: a, requestedPage: 99);
    expect(result.page, 1);
    expect(result.count, 3);
    expect(result.transactions.every((row) => row.account == a), true);
    final empty = await db.transactionPage(
        search: 'nothing', account: a, requestedPage: 999);
    expect(empty.page, 1);
    expect(empty.count, 0);
    expect(empty.transactions, isEmpty);
    final low =
        await db.transactionPage(search: '', account: a, requestedPage: 0);
    expect(low.page, 1);
  });

  test('list event captures query before mutable form changes', () async {
    final bloc = TransactionBloc();
    addTearDown(bloc.close);
    final queries = TransactionQueries(search: 'match', account: a, page: 1);
    final event = TransactionListEvent(queries: queries);
    queries.search = 'nothing';
    queries.account = b;
    queries.page = 2;
    final result = bloc.stream.firstWhere((s) => s is TransactionList);
    bloc.add(event);
    final page =
        await result.timeout(const Duration(seconds: 5)) as TransactionList;
    expect(page.search, 'match');
    expect(page.account, a);
    expect(page.count, 3);
  });

  test('rapid page requests settle to most recent requested page', () async {
    final bloc = TransactionBloc();
    addTearDown(bloc.close);
    final newest =
        bloc.stream.firstWhere((s) => s is TransactionList && s.page == 3);
    bloc.add(
        TransactionListEvent(queries: TransactionQueries(account: a, page: 1)));
    bloc.add(
        TransactionListEvent(queries: TransactionQueries(account: a, page: 3)));
    final page =
        await newest.timeout(const Duration(seconds: 5)) as TransactionList;
    expect(page.transactions.single.id, 1);
  });

  test('thousands of transactions retrieve only the requested bounded page',
      () async {
    await db.batch((batch) {
      for (var i = 0; i < 5000; i++) {
        batch.customStatement(
            'INSERT INTO txn(title,account,amount,balance,description,date) VALUES (?,?,?,?,?,?)',
            ['Large fixture', a, 1.0, 0.0, '', date]);
      }
    });
    final last =
        await db.transactionPage(search: '', account: a, requestedPage: 10000);
    expect(last.count, 5101);
    expect(last.page, 103);
    expect(last.transactions, hasLength(1));
    expect(last.transactions.single.id, 1);
  });
}
