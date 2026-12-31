part of 'transaction_bloc.dart';

sealed class TransactionState {}

final class TransactionInitial extends TransactionState {}

class TransactionObjectSuccess extends TransactionState {
  final int id;

  TransactionObjectSuccess({required this.id});
}

class DeleteTransactionSuccess extends TransactionState {
  final int id;

  DeleteTransactionSuccess({required this.id});
}

class TransactionObjectError extends TransactionState {}

class TransactionList extends TransactionState {
  final List<TxnData> transactions;
  final int count;
  final int page;
  final int? account;
  final String search;

  int get totalPages =>
      (count + Database.transactionPageSize - 1) ~/
      Database.transactionPageSize;

  TransactionList({
    required this.transactions,
    required this.count,
    required this.page,
    required this.account,
    required this.search,
  });
}

class TransactionListFailure extends TransactionState {
  final int? account;
  final String search;
  TransactionListFailure({required this.account, required this.search});
}
