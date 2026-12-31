import 'package:flutter_test/flutter_test.dart';
import 'support/test_database.dart';

void main() {
  setUpAll(configureTestSqlite);
  test(
      'legacy running balance derives from chronology even after delete or search',
      () async {
    final db = createTestDatabase();
    try {
      final first = await db.addAccount(title: 'Account A', description: '');
      final other = await db.addAccount(title: 'Account B', description: '');
      final late = await db.addTransaction(
          title: 'Late entry',
          account: first,
          amount: 20,
          description: '',
          date: DateTime(2026, 1, 2));
      final early = await db.addTransaction(
          title: 'Early entry',
          account: first,
          amount: 100,
          description: '',
          date: DateTime(2026, 1, 1));
      expect(
          (await db.transactionList(search: 'Late', account: first))
              .single
              .balance,
          100);
      await db.deleteTransaction(early);
      expect(
          (await db.transactionList(search: 'Late', account: first))
              .single
              .balance,
          0);
      await db.updateTransaction(late,
          title: 'Late entry',
          account: other,
          amount: 20,
          balance: 999,
          description: '',
          date: DateTime(2026, 1, 2));
      expect(
          (await db.transactionList(search: 'Late', account: other))
              .single
              .balance,
          0);
    } finally {
      await db.close();
    }
  });
}
