import 'package:cash_lens/logic/constants/database/database.dart';
import 'package:cash_lens/logic/dashboard/models/models.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

part 'dashboard_state.dart';

class DashboardCubit extends Cubit<DashboardState> {
  DashboardCubit({DateTime Function()? now})
    : _now = now ?? DateTime.now,
      super(DashboardState());

  final DateTime Function() _now;

  Future<void> reload() async {
    final date = _now();
    final accounts = await Database.instance.personalAccounts();

    final balances = <double>[];
    for (final account in accounts) {
      balances.add(await Database.instance.transactionSum(account: account.id));
    }
    emit(
      state.copyWith(
        account: accounts,
        balances: balances,
        accountsLoaded: true,
      ),
    );
    emit(
      state.copyWith(
        day: await Database.instance.incomeCost(
          accounts: accounts,
          from: DateTime(date.year, date.month, date.day),
          toExclusive: DateTime(date.year, date.month, date.day + 1),
        ),
        month: await Database.instance.incomeCost(
          accounts: accounts,
          from: DateTime(date.year, date.month),
          toExclusive: DateTime(date.year, date.month + 1),
        ),
        year: await Database.instance.incomeCost(
          accounts: accounts,
          from: DateTime(date.year, 1),
          toExclusive: DateTime(date.year + 1),
        ),
        all: await Database.instance.incomeCost(accounts: accounts),
      ),
    );
  }
}
