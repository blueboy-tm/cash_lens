import 'package:cash_lens/logic/constants/database/database.dart';
import 'package:cash_lens/logic/transaction/bloc/transaction_bloc.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/test_database.dart';

void main() {
  setUpAll(configureTestSqlite);
  late Database db;
  late TransactionBloc bloc;
  late int source;
  late int destination;
  final date = DateTime(2026, 4, 15, 12);

  setUp(() async {
    db = createTestDatabase();
    Database.instance = db;
    bloc = TransactionBloc();
    source = await db.addAccount(title: 'Source', description: '');
    destination = await db.addAccount(title: 'Destination', description: '');
    await db.addTransaction(
      title: 'Opening',
      account: source,
      amount: 250,
      description: '',
      date: date.subtract(const Duration(days: 1)),
    );
  });

  tearDown(() async {
    await bloc.close();
    await db.close();
  });

  Future<TransactionState> transfer({
    required int from,
    required int to,
    double amount = 100,
  }) {
    final result = bloc.stream.firstWhere(
      (state) =>
          state is TransactionObjectSuccess || state is TransactionObjectError,
    );
    bloc.add(
      TransferBalanceEvent(
        title: 'Transfer',
        from: from,
        to: to,
        amount: amount,
        description: 'Synthetic fixture',
        date: date,
      ),
    );
    return result.timeout(const Duration(seconds: 5));
  }

  test(
      'invalid transfer is rejected and aggregate balance works without account filter',
      () async {
    expect(await db.transactionSum(), 250);
    expect(await transfer(from: source, to: source),
        isA<TransactionObjectError>());
    expect(await transfer(from: source, to: destination, amount: 0),
        isA<TransactionObjectError>());
    expect(await db.select(db.txn).get(), hasLength(1));
    expect(await db.transactionSum(), 250);
  });

  test('successful transfer creates exactly two balanced entries', () async {
    final state = await transfer(from: source, to: destination);
    expect(state, isA<TransactionObjectSuccess>());
    final rows = await db.select(db.txn).get();
    expect(rows, hasLength(3));
    final debit = rows.singleWhere((r) => r.account == source && r.amount < 0);
    final credit = rows.singleWhere((r) => r.account == destination);
    expect(debit.amount, -100);
    expect(credit.amount, 100);
    expect(debit.date, credit.date);
    expect(debit.balance, 250);
    expect(credit.balance, 0);
    expect((state as TransactionObjectSuccess).id, credit.id);
    expect(await db.transactionSum(account: source), 150);
    expect(await db.transactionSum(account: destination), 100);
  });

  test(
    'failure of destination insert rolls back source and reports error',
    () async {
      final state = await transfer(from: source, to: 999999);
      expect(state, isA<TransactionObjectError>());
      final rows = await db.select(db.txn).get();
      expect(rows, hasLength(1));
      expect(await db.transactionSum(account: source), 250);
      expect(await db.transactionSum(account: destination), 0);
    },
  );

  test('failure of source insert creates no destination entry', () async {
    final state = await transfer(from: 999999, to: destination);
    expect(state, isA<TransactionObjectError>());
    expect(await db.select(db.txn).get(), hasLength(1));
    expect(await db.transactionSum(account: source), 250);
    expect(await db.transactionSum(account: destination), 0);
  });

  test(
    'valid transfer after a failure succeeds without partial records',
    () async {
      expect(
        await transfer(from: source, to: 999999),
        isA<TransactionObjectError>(),
      );
      expect(
        await transfer(from: source, to: destination),
        isA<TransactionObjectSuccess>(),
      );
      expect(await db.select(db.txn).get(), hasLength(3));
      expect(await db.transactionSum(account: source), 150);
      expect(await db.transactionSum(account: destination), 100);
    },
  );
}
