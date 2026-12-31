import 'package:cash_lens/logic/constants/database/database.dart';
import 'package:cash_lens/logic/transaction/bloc/transaction_bloc.dart';
import 'package:cash_lens/logic/transaction/transaction_queries.dart';
import 'package:cash_lens/presentation/base/widgets/balance_view.dart';
import 'package:cash_lens/presentation/base/widgets/empty_list.dart';
import 'package:cash_lens/presentation/base/widgets/loading.dart';
import 'package:cash_lens/presentation/transaction/widgets/pagination_widget.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart' as intl;

class TransactionListScreen extends StatefulWidget {
  const TransactionListScreen({super.key, required this.id, this.account});

  final int id;
  final AccountData? account;

  @override
  State<TransactionListScreen> createState() => _TransactionListScreenState();
}

class _TransactionListScreenState extends State<TransactionListScreen> {
  final scrollController = ScrollController();
  final search = TextEditingController();
  late final TransactionQueries queries = TransactionQueries(
    search: search.text,
    account: widget.id,
  );

  @override
  void initState() {
    super.initState();
    context.read<TransactionBloc>().add(TransactionListEvent(queries: queries));
  }

  @override
  void dispose() {
    scrollController.dispose();
    search.dispose();
    super.dispose();
  }

  void _request() => context.read<TransactionBloc>().add(
        TransactionListEvent(queries: queries),
      );

  bool _matches(int? account, String searchTerm) =>
      account == widget.id && searchTerm == (queries.search ?? '');

  Future<void> _refresh() async {
    final bloc = context.read<TransactionBloc>();
    final result = bloc.stream.timeout(const Duration(seconds: 10)).firstWhere(
          (state) =>
              state is TransactionList &&
                  _matches(state.account, state.search) ||
              state is TransactionListFailure &&
                  _matches(state.account, state.search),
        );
    _request();
    try {
      await result;
    } catch (_) {
      // The screen can be left or a search can supersede this request.
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('تراکنش ها'),
        actions: [
          IconButton(
            onPressed: () => context.pushNamed(
              'transferBalance',
              pathParameters: {'id': widget.id.toString()},
              extra: queries,
            ),
            icon: const Icon(Icons.reply),
          ),
          IconButton(
            onPressed: () => context.pushNamed(
              'addUserTransaction',
              pathParameters: {'id': widget.id.toString()},
              extra: queries,
            ),
            icon: const Icon(Icons.add),
          ),
        ],
      ),
      body: BlocConsumer<TransactionBloc, TransactionState>(
        listener: (context, state) {
          if (state is TransactionList &&
              _matches(state.account, state.search)) {
            queries.page = state.page;
            if (scrollController.hasClients) scrollController.jumpTo(0);
          }
        },
        builder: (context, state) {
          final page = state is TransactionList &&
                  _matches(state.account, state.search) &&
                  state.page == queries.page
              ? state
              : null;
          final failed = state is TransactionListFailure &&
              _matches(state.account, state.search);
          return Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10),
            child: Column(
              children: [
                const SizedBox(height: 10),
                TextFormField(
                  controller: search,
                  onFieldSubmitted: (value) {
                    setState(() {
                      queries.search = value;
                      queries.page = 1;
                    });
                    _request();
                  },
                  decoration: const InputDecoration(
                    labelText: 'جستجو...',
                    prefixIcon: Icon(Icons.search),
                  ),
                ),
                const SizedBox(height: 10),
                Expanded(
                  child: failed
                      ? Center(
                          child: TextButton(
                            onPressed: _request,
                            child: const Text('خطا در بارگذاری؛ تلاش دوباره'),
                          ),
                        )
                      : page == null
                          ? const Loading()
                          : RefreshIndicator(
                              onRefresh: _refresh,
                              child: page.transactions.isEmpty
                                  ? ListView(
                                      physics:
                                          const AlwaysScrollableScrollPhysics(),
                                      children: const [
                                        EmptyList('هیچ تراکنشی یافت نشد!'),
                                      ],
                                    )
                                  : ListView.separated(
                                      controller: scrollController,
                                      physics:
                                          const AlwaysScrollableScrollPhysics(),
                                      itemCount: page.transactions.length,
                                      itemBuilder: (context, index) =>
                                          _transactionRow(
                                        context,
                                        page.transactions[index],
                                      ),
                                      separatorBuilder: (context, index) =>
                                          const Divider(),
                                    ),
                            ),
                ),
                if (page != null)
                  PaginationWidget(
                    total: page.totalPages,
                    currentPage: page.page,
                    onPageChanged: (number) {
                      setState(() => queries.page = number);
                      _request();
                    },
                  ),
                const SizedBox(height: 10),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _transactionRow(BuildContext context, TxnData txn) {
    return InkWell(
      onTap: () => context.pushNamed('editTransaction', extra: [txn, queries]),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                txn.title,
                style: Theme.of(context)
                    .textTheme
                    .bodyLarge!
                    .copyWith(fontSize: 17, fontWeight: FontWeight.w600),
              ),
              const Spacer(),
            ],
          ),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Row(
                children: [
                  const Text(
                    'باقی‌مانده: ',
                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
                  ),
                  BalanceView(
                    txn.balance + txn.amount,
                    style: const TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 14,
                    ),
                  ),
                ],
              ),
              BalanceView(
                txn.amount,
                style: const TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 16,
                ),
              ),
            ],
          ),
          Text(
            intl.DateFormat(intl.DateFormat.YEAR_ABBR_MONTH_WEEKDAY_DAY)
                .format(txn.date),
          ),
        ],
      ),
    );
  }
}
