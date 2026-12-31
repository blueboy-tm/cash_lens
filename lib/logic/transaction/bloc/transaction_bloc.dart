import 'package:cash_lens/logic/constants/database/database.dart';
import 'package:cash_lens/logic/transaction/transaction_queries.dart';
import 'package:drift/drift.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

part 'transaction_event.dart';
part 'transaction_state.dart';

class TransactionBloc extends Bloc<TransactionEvent, TransactionState> {
  TransactionBloc() : super(TransactionInitial()) {
    on<AddTransactionEvent>(_addTransaction);
    on<TransferBalanceEvent>(_transferBalance);
    on<EditTransactionEvent>(_updateTransaction);
    on<DeleteTransactionEvent>(_deleteTransaction);
    on<TransactionListEvent>(_transactionList);
  }

  _transferBalance(
    TransferBalanceEvent event,
    Emitter<TransactionState> emit,
  ) async {
    try {
      final id = await Database.instance.transferBalance(
        title: event.title,
        from: event.from,
        to: event.to,
        amount: event.amount,
        description: event.description,
        date: event.date,
      );
      emit(TransactionObjectSuccess(id: id));
    } catch (error, stackTrace) {
      addError(error, stackTrace);
      emit(TransactionObjectError());
    }
  }

  _addTransaction(
    AddTransactionEvent event,
    Emitter<TransactionState> emit,
  ) async {
    final id = await Database.instance.addTransaction(
      title: event.title,
      account: event.account,
      amount: event.amount,
      description: event.description,
      date: event.date,
    );
    emit(TransactionObjectSuccess(id: id));
  }

  _updateTransaction(
    EditTransactionEvent event,
    Emitter<TransactionState> emit,
  ) async {
    final success = await Database.instance.updateTransaction(
      event.id,
      title: event.title,
      account: event.account,
      amount: event.amount,
      balance: event.balance,
      description: event.description,
      date: event.date,
    );
    if (success) {
      final txnList = Database.instance.select(Database.instance.txn)
        ..where(
          (tbl) =>
              tbl.date.isBiggerThanValue(event.date!) &
              tbl.account.equals(event.account!),
        );
      double previusBalance = event.amount! + event.balance!;
      for (final txn in await txnList.get()) {
        await Database.instance.updateTransaction(
          txn.id,
          title: txn.title,
          account: txn.account,
          amount: txn.amount,
          balance: previusBalance,
          description: txn.description,
          date: txn.date,
        );
        previusBalance += txn.amount;
      }
      emit(TransactionObjectSuccess(id: event.id));
    } else {
      emit(TransactionObjectError());
    }
  }

  _deleteTransaction(
    DeleteTransactionEvent event,
    Emitter<TransactionState> emit,
  ) async {
    final id = await Database.instance.deleteTransaction(event.id);
    emit(DeleteTransactionSuccess(id: id));
  }

  int _listRequest = 0;

  _transactionList(
    TransactionListEvent event,
    Emitter<TransactionState> emit,
  ) async {
    final request = ++_listRequest;
    final search = event.queries.search ?? '';
    final account = event.queries.account;
    try {
      final result = await Database.instance.transactionPage(
        search: search,
        account: account,
        requestedPage: event.queries.page,
      );
      if (request != _listRequest || emit.isDone) return;
      emit(
        TransactionList(
          transactions: result.transactions,
          count: result.count,
          page: result.page,
          account: account,
          search: search,
        ),
      );
    } catch (error, stackTrace) {
      if (request != _listRequest || emit.isDone) return;
      addError(error, stackTrace);
      emit(TransactionListFailure(account: account, search: search));
    }
  }
}
