import 'package:cash_lens/logic/constants/database/database.dart';
import 'package:cash_lens/logic/dashboard/cubit/dashboard_cubit.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/test_database.dart';

void main() {
  setUpAll(configureTestSqlite);
  late Database db;
  late int personalAccount;

  setUp(() async {
    db = createTestDatabase();
    Database.instance = db;
    personalAccount = await db.addAccount(
      title: 'Fixture bank',
      description: '',
      personal: true,
    );
  });
  tearDown(() async => db.close());

  Future<void> record(DateTime date, double amount, {int? account}) async {
    await db.addTransaction(
      title: 'Fixture entry',
      account: account ?? personalAccount,
      amount: amount,
      description: '',
      date: date,
    );
  }

  test(
    'calendar year includes January 1 and December 31, not adjacent years',
    () async {
      await record(DateTime(2025, 12, 31, 23, 59, 59), 300);
      await record(DateTime(2026, 1, 1), 100);
      await record(DateTime(2026, 12, 1), 50);
      await record(DateTime(2026, 12, 31, 23, 59, 59), 25);
      await record(DateTime(2026, 12, 31, 9), -15);
      await record(DateTime(2027, 1, 1), 400);
      final nonPersonal = await db.addAccount(
        title: 'Non-personal',
        description: '',
      );
      await record(DateTime(2026, 12, 31, 12), 900, account: nonPersonal);
      final cubit = DashboardCubit(now: () => DateTime(2026, 12, 31, 12));
      addTearDown(cubit.close);
      await cubit.reload();
      expect(cubit.state.year!.income, 175);
      expect(cubit.state.year!.cost, 15);
      expect(cubit.state.month!.income, 75);
      expect(cubit.state.day!.income, 25);
      expect(cubit.state.all!.income, 875);
      expect(cubit.state.account!.map((a) => a.id), [personalAccount]);
    },
  );

  test('leap day, month and day end boundaries are exclusive', () async {
    await record(DateTime(2024, 1, 31, 23, 59, 59), 100);
    await record(DateTime(2024, 2, 1), 20);
    await record(DateTime(2024, 2, 28, 23, 59, 59), 30);
    await record(DateTime(2024, 2, 29), 40);
    await record(DateTime(2024, 2, 29, 23, 59, 59), -5);
    await record(DateTime(2024, 3, 1), 200);
    final cubit = DashboardCubit(now: () => DateTime(2024, 2, 29, 8));
    addTearDown(cubit.close);
    await cubit.reload();
    expect(cubit.state.day!.income, 40);
    expect(cubit.state.day!.cost, 5);
    expect(cubit.state.month!.income, 90);
    expect(cubit.state.month!.cost, 5);
    expect(cubit.state.year!.income, 390);
  });

  test('empty account reports zero for each period', () async {
    final cubit = DashboardCubit(now: () => DateTime(2026, 1, 1));
    addTearDown(cubit.close);
    await cubit.reload();
    for (final period in [
      cubit.state.day,
      cubit.state.month,
      cubit.state.year,
      cubit.state.all,
    ]) {
      expect(period!.income, 0);
      expect(period.cost, 0);
    }
  });
}
