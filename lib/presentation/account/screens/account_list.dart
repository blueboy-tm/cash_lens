import 'package:cash_lens/presentation/base/widgets/desktop_refresh_button.dart';
import 'package:cash_lens/logic/account/bloc/account_bloc.dart';
import 'package:cash_lens/logic/constants/database/database.dart';
import 'package:cash_lens/presentation/base/theme/cash_lens_theme.dart';
import 'package:cash_lens/presentation/base/widgets/balance_view.dart';
import 'package:cash_lens/presentation/base/widgets/empty_list.dart';
import 'package:cash_lens/presentation/base/widgets/loading.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

class AccountListScreen extends StatefulWidget {
  const AccountListScreen({super.key, this.active = true});
  final bool active;
  @override
  State<AccountListScreen> createState() => _AccountListScreenState();
}

class _AccountListScreenState extends State<AccountListScreen> {
  final search = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    search.dispose();
    super.dispose();
  }

  void _search(String value) {
    setState(() => _query = value);
    context.read<AccountBloc>().add(AccountListEvent(search: _query));
  }

  void _clear() {
    search.clear();
    _search('');
  }

  void _add() => context.pushNamed('addAccount', extra: _query);
  Future<void> _refresh() async {
    final bloc = context.read<AccountBloc>();
    final result = bloc.stream
        .timeout(const Duration(seconds: 10))
        .firstWhere((state) => state is AccountList);
    bloc.add(AccountListEvent(search: _query));
    try {
      await result;
    } catch (_) {/* A refresh may be superseded when navigating. */}
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(title: const Text('حساب‌ها'), actions: [
        DesktopRefreshButton(active: widget.active, onRefresh: _refresh),
        TextButton.icon(
            onPressed: _add,
            icon: const Icon(Icons.add),
            label: const Text('افزودن')),
        const SizedBox(width: 8)
      ]),
      body: Center(
          child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 760),
              child: Padding(
                  padding: const EdgeInsets.fromLTRB(20, 10, 20, 12),
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('حساب‌های شما',
                            style: text.headlineSmall
                                ?.copyWith(fontWeight: FontWeight.w800)),
                        const SizedBox(height: 4),
                        Text('موجودی و گردش حساب‌ها را مدیریت کنید.',
                            style: text.bodyMedium
                                ?.copyWith(color: CashLensTheme.muted)),
                        const SizedBox(height: 18),
                        TextFormField(
                            controller: search,
                            onFieldSubmitted: _search,
                            decoration: InputDecoration(
                                labelText: 'جستجو...',
                                prefixIcon: const Icon(Icons.search),
                                suffixIcon: _query.isEmpty
                                    ? null
                                    : IconButton(
                                        onPressed: _clear,
                                        icon: const Icon(Icons.close),
                                        tooltip: 'پاک کردن جستجو'))),
                        const SizedBox(height: 14),
                        Expanded(child: BlocBuilder<AccountBloc, AccountState>(
                            builder: (context, state) {
                          if (state is! AccountList) return const Loading();
                          return RefreshIndicator(
                              onRefresh: _refresh,
                              child: state.accounts.isEmpty
                                  ? ListView(
                                      physics:
                                          const AlwaysScrollableScrollPhysics(),
                                      children: [
                                          EmptyList(
                                              _query.isEmpty
                                                  ? 'هنوز حسابی ندارید'
                                                  : 'هیچ حسابی یافت نشد!',
                                              icon: Icons
                                                  .account_balance_wallet_outlined,
                                              description: _query.isEmpty
                                                  ? 'برای شروع، اولین حساب خود را اضافه کنید.'
                                                  : 'جستجو را تغییر دهید یا پاک کنید.',
                                              action: _query.isEmpty
                                                  ? FilledButton.icon(
                                                      onPressed: _add,
                                                      icon:
                                                          const Icon(Icons.add),
                                                      label: const Text(
                                                          'افزودن حساب'))
                                                  : TextButton(
                                                      onPressed: _clear,
                                                      child: const Text(
                                                          'پاک کردن جستجو')))
                                        ])
                                  : ListView.separated(
                                      physics:
                                          const AlwaysScrollableScrollPhysics(),
                                      itemCount: state.accounts.length,
                                      itemBuilder: (context, i) => _AccountCard(
                                          account: state.accounts[i],
                                          balance: state.sum[i],
                                          onOpen: () => context.pushNamed(
                                                  'transactions',
                                                  extra: state.accounts[i],
                                                  pathParameters: {
                                                    'id':
                                                        '${state.accounts[i].id}'
                                                  }),
                                          onEdit: () => context.pushNamed(
                                                  'editAccount',
                                                  extra: [
                                                    _query,
                                                    state.accounts[i]
                                                  ])),
                                      separatorBuilder: (_, __) =>
                                          const SizedBox(height: 10)));
                        })),
                      ])))),
    );
  }
}

class _AccountCard extends StatelessWidget {
  const _AccountCard(
      {required this.account,
      required this.balance,
      required this.onOpen,
      required this.onEdit});
  final AccountData account;
  final double balance;
  final VoidCallback onOpen, onEdit;
  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(20),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
            onTap: onOpen,
            borderRadius: BorderRadius.circular(20),
            child: Ink(
                padding: const EdgeInsets.all(14),
                decoration: CashLensTheme.card(),
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(children: [
                        Container(
                            width: 42,
                            height: 42,
                            decoration: BoxDecoration(
                                color: CashLensTheme.tint,
                                borderRadius: BorderRadius.circular(13)),
                            child: const Icon(
                                Icons.account_balance_wallet_outlined,
                                color: CashLensTheme.accent)),
                        const SizedBox(width: 10),
                        Expanded(
                            child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                              Text(account.title,
                                  style: t.titleMedium
                                      ?.copyWith(fontWeight: FontWeight.w700)),
                              if (account.personal)
                                Text('حساب شخصی',
                                    style: t.bodySmall
                                        ?.copyWith(color: CashLensTheme.muted))
                            ])),
                        IconButton(
                            onPressed: onEdit,
                            icon: const Icon(Icons.edit_outlined),
                            tooltip: 'ویرایش حساب')
                      ]),
                      const SizedBox(height: 12),
                      const Divider(height: 1),
                      const SizedBox(height: 12),
                      Row(children: [
                        Text('موجودی',
                            style: t.bodyMedium
                                ?.copyWith(color: CashLensTheme.muted)),
                        const SizedBox(width: 12),
                        Expanded(
                            child: FittedBox(
                                fit: BoxFit.scaleDown,
                                alignment: AlignmentDirectional.centerEnd,
                                child: BalanceView(balance,
                                    style: t.titleMedium?.copyWith(
                                        fontWeight: FontWeight.w800)))),
                        const SizedBox(width: 8),
                        const Icon(Icons.chevron_right,
                            color: CashLensTheme.muted)
                      ]),
                    ]))));
  }
}
