import 'package:cash_lens/presentation/base/widgets/desktop_refresh_button.dart';
import 'package:cash_lens/logic/constants/database/database.dart';
import 'package:cash_lens/logic/dashboard/cubit/dashboard_cubit.dart';
import 'package:cash_lens/logic/dashboard/models/models.dart';
import 'package:cash_lens/presentation/base/theme/cash_lens_theme.dart';
import 'package:cash_lens/presentation/base/widgets/loading.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

class DashboardScreen extends StatefulWidget {
  const DashboardScreen(
      {super.key, this.onShowAccounts, this.onSettings, this.active = true});
  final bool active;
  final VoidCallback? onShowAccounts;
  final VoidCallback? onSettings;

  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen> {
  static const _periods = ['امروز', 'این ماه', 'امسال', 'کل'];
  int _period = 1;
  bool _showAmounts = true;
  bool _openingAccount = false;

  Future<void> _addPersonalAccount() async {
    if (_openingAccount) return;
    setState(() => _openingAccount = true);
    try {
      final added = await context
          .pushNamed<bool>('addAccount', queryParameters: {'personal': 'true'});
      if (mounted && added == true) {
        await context.read<DashboardCubit>().reload();
      }
    } finally {
      if (mounted) setState(() => _openingAccount = false);
    }
  }

  Future<void> _openAccount(AccountData account) async {
    await context.pushNamed('transactions',
        pathParameters: {'id': '${account.id}'}, extra: account);
    if (mounted) await context.read<DashboardCubit>().reload();
  }

  IncomeCost? _report(DashboardState state) => switch (_period) {
        0 => state.day,
        1 => state.month,
        2 => state.year,
        _ => state.all,
      };

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(
        toolbarHeight: 66,
        title: Row(children: [
          Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(
                  color: CashLensTheme.accent,
                  borderRadius: BorderRadius.circular(13)),
              child: const Icon(Icons.account_balance_wallet_outlined,
                  color: Colors.white, size: 21)),
          const SizedBox(width: 10),
          Flexible(
              child: Text('Cash Lens',
                  textDirection: TextDirection.ltr,
                  style:
                      text.titleMedium?.copyWith(fontWeight: FontWeight.w800))),
        ]),
        actions: [
          DesktopRefreshButton(
              active: widget.active,
              onRefresh: () => context.read<DashboardCubit>().reload()),
          if (widget.onSettings != null)
            IconButton(
                onPressed: widget.onSettings,
                icon: const Icon(Icons.settings_outlined),
                tooltip: 'تنظیمات'),
          const SizedBox(width: 8),
        ],
      ),
      body: BlocBuilder<DashboardCubit, DashboardState>(
          builder: (context, state) {
        if (!state.accountsLoaded) return const Loading();
        final accounts = state.account ?? const <AccountData>[];
        final balances = state.balances ?? const <double>[];
        final total = balances.fold<double>(0, (sum, amount) => sum + amount);
        final report = _report(state);
        return Center(
            child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 760),
                child: RefreshIndicator(
                  onRefresh: () => context.read<DashboardCubit>().reload(),
                  child: CustomScrollView(
                      physics: const AlwaysScrollableScrollPhysics(),
                      slivers: [
                        SliverPadding(
                            padding: const EdgeInsets.fromLTRB(20, 10, 20, 24),
                            sliver: SliverToBoxAdapter(
                                child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                  Text('داشبورد',
                                      style: text.headlineMedium?.copyWith(
                                          fontWeight: FontWeight.w800)),
                                  const SizedBox(height: 3),
                                  Text('نمای کلی مدیریت مالی شما',
                                      style: text.bodyMedium?.copyWith(
                                          color: CashLensTheme.muted)),
                                ]))),
                        if (accounts.isEmpty)
                          SliverFillRemaining(
                              hasScrollBody: false,
                              child: Padding(
                                  padding:
                                      const EdgeInsets.fromLTRB(20, 0, 20, 20),
                                  child: Center(
                                      child: DashboardEmptyState(
                                          onAdd: _openingAccount
                                              ? null
                                              : _addPersonalAccount,
                                          onShowAccounts:
                                              widget.onShowAccounts))))
                        else
                          SliverPadding(
                              padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
                              sliver: SliverList.list(children: [
                                _TotalCard(
                                    total: total,
                                    accountCount: accounts.length,
                                    visible: _showAmounts,
                                    onToggle: () => setState(
                                        () => _showAmounts = !_showAmounts)),
                                const SizedBox(height: 24),
                                Row(children: [
                                  Expanded(
                                      child: Text('درآمد و هزینه',
                                          style: text.titleMedium?.copyWith(
                                              fontWeight: FontWeight.w800))),
                                  Text(_periods[_period],
                                      style: text.labelLarge?.copyWith(
                                          color: CashLensTheme.accent))
                                ]),
                                const SizedBox(height: 12),
                                Semantics(
                                    container: true,
                                    label: 'بازهٔ گزارش',
                                    child: Container(
                                        padding: const EdgeInsets.all(4),
                                        decoration: BoxDecoration(
                                            color: const Color(0xffe8eeeb),
                                            borderRadius:
                                                BorderRadius.circular(14)),
                                        child: Wrap(
                                            alignment: WrapAlignment.center,
                                            spacing: 4,
                                            runSpacing: 4,
                                            children: [
                                              for (var i = 0;
                                                  i < _periods.length;
                                                  i++)
                                                ChoiceChip(
                                                    key: ValueKey(
                                                        'dashboard-period-$i'),
                                                    label: Text(_periods[i]),
                                                    selected: _period == i,
                                                    showCheckmark: false,
                                                    color: WidgetStateProperty
                                                        .resolveWith((states) =>
                                                            states.contains(
                                                                    WidgetState
                                                                        .selected)
                                                                ? Colors.white
                                                                : Colors
                                                                    .transparent),
                                                    surfaceTintColor:
                                                        Colors.transparent,
                                                    side: BorderSide.none,
                                                    onSelected: (_) => setState(
                                                        () => _period = i))
                                            ]))),
                                const SizedBox(height: 12),
                                LayoutBuilder(builder: (context, constraints) {
                                  final income = _MetricCard(
                                      label: 'درآمد',
                                      amount: report?.income,
                                      visible: _showAmounts,
                                      icon: Icons.south_west_rounded,
                                      color: CashLensTheme.positive);
                                  final cost = _MetricCard(
                                      label: 'هزینه',
                                      amount: report?.cost,
                                      visible: _showAmounts,
                                      icon: Icons.north_east_rounded,
                                      color: CashLensTheme.negative);
                                  if (constraints.maxWidth < 300 ||
                                      MediaQuery.textScalerOf(context)
                                              .scale(1) >
                                          1.5) {
                                    return Column(children: [
                                      income,
                                      const SizedBox(height: 10),
                                      cost
                                    ]);
                                  }
                                  return Row(children: [
                                    Expanded(child: income),
                                    const SizedBox(width: 10),
                                    Expanded(child: cost)
                                  ]);
                                }),
                                const SizedBox(height: 24),
                                Row(children: [
                                  Expanded(
                                      child: Text('حساب‌ها',
                                          style: text.titleMedium?.copyWith(
                                              fontWeight: FontWeight.w800))),
                                  TextButton.icon(
                                      onPressed: _openingAccount
                                          ? null
                                          : _addPersonalAccount,
                                      icon: const Icon(Icons.add, size: 18),
                                      label: const Text('افزودن'))
                                ]),
                                const SizedBox(height: 6),
                                Container(
                                    decoration: CashLensTheme.card(),
                                    child: Column(children: [
                                      for (var i = 0;
                                          i < accounts.length;
                                          i++) ...[
                                        if (i > 0)
                                          const Divider(
                                              height: 1,
                                              indent: 16,
                                              endIndent: 16),
                                        _AccountRow(
                                            account: accounts[i],
                                            amount: i < balances.length
                                                ? balances[i]
                                                : null,
                                            visible: _showAmounts,
                                            onTap: () =>
                                                _openAccount(accounts[i])),
                                      ]
                                    ])),
                              ])),
                      ]),
                )));
      }),
    );
  }
}

class DashboardEmptyState extends StatelessWidget {
  const DashboardEmptyState(
      {super.key, required this.onAdd, this.onShowAccounts});
  final VoidCallback? onAdd;
  final VoidCallback? onShowAccounts;
  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 480),
        child: Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 23, vertical: 30),
            decoration: CashLensTheme.card(radius: 28),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Container(
                  width: 100,
                  height: 100,
                  decoration: BoxDecoration(
                      color: CashLensTheme.tint,
                      borderRadius: BorderRadius.circular(30)),
                  child: Stack(alignment: Alignment.center, children: [
                    const Icon(Icons.account_balance_wallet_outlined,
                        size: 56, color: CashLensTheme.accent),
                    Positioned(
                        left: 9,
                        bottom: 9,
                        child: Container(
                            width: 30,
                            height: 30,
                            decoration: BoxDecoration(
                                color: CashLensTheme.accent,
                                shape: BoxShape.circle,
                                border:
                                    Border.all(color: Colors.white, width: 2)),
                            child: const Icon(Icons.add,
                                size: 19, color: Colors.white))),
                  ])),
              const SizedBox(height: 24),
              Text('هنوز حساب شخصی ندارید',
                  textAlign: TextAlign.center,
                  style:
                      text.titleLarge?.copyWith(fontWeight: FontWeight.w800)),
              const SizedBox(height: 10),
              Text(
                  'اولین حساب خود را اضافه کنید تا موجودی، درآمد و هزینه‌ها را یک‌جا ببینید.',
                  textAlign: TextAlign.center,
                  style: text.bodyMedium
                      ?.copyWith(color: CashLensTheme.muted, height: 1.9)),
              const SizedBox(height: 24),
              SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                      key: const ValueKey('dashboard-add-personal'),
                      onPressed: onAdd,
                      icon: const Icon(Icons.add),
                      label: const Text('افزودن حساب شخصی',
                          textAlign: TextAlign.center))),
              if (onShowAccounts != null) ...[
                const SizedBox(height: 8),
                TextButton(
                    onPressed: onShowAccounts,
                    child: const Text('مشاهده حساب‌ها'))
              ],
            ])));
  }
}

class _AmountText extends StatelessWidget {
  const _AmountText(
      {required this.amount,
      required this.visible,
      this.style,
      this.alignment = AlignmentDirectional.centerStart});
  final double? amount;
  final bool visible;
  final TextStyle? style;
  final AlignmentGeometry alignment;
  @override
  Widget build(BuildContext context) => FittedBox(
      fit: BoxFit.scaleDown,
      alignment: alignment,
      child: Text(
          !visible
              ? '••••'
              : amount == null
                  ? '—'
                  : CashLensTheme.formatAmount(context, amount!),
          textDirection: TextDirection.ltr,
          style: style));
}

class _TotalCard extends StatelessWidget {
  const _TotalCard(
      {required this.total,
      required this.accountCount,
      required this.visible,
      required this.onToggle});
  final double total;
  final int accountCount;
  final bool visible;
  final VoidCallback onToggle;
  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    const pale = Color(0xffc5ded8);
    return Container(
        width: double.infinity,
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
            color: CashLensTheme.deep, borderRadius: BorderRadius.circular(26)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            const Icon(Icons.account_balance_wallet_outlined,
                color: pale, size: 22),
            const SizedBox(width: 8),
            Expanded(
                child: Text('موجودی کل حساب‌های شخصی',
                    style: t.bodyMedium?.copyWith(color: pale))),
            IconButton(
                key: const ValueKey('dashboard-toggle-amounts'),
                tooltip: visible ? 'مخفی کردن مبالغ' : 'نمایش مبالغ',
                onPressed: onToggle,
                icon: Icon(
                    visible
                        ? Icons.visibility_outlined
                        : Icons.visibility_off_outlined,
                    color: pale))
          ]),
          const SizedBox(height: 8),
          _AmountText(
              amount: total,
              visible: visible,
              style: t.displaySmall?.copyWith(
                  color: Colors.white,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -1)),
          const SizedBox(height: 8),
          Text(
              '${MaterialLocalizations.of(context).formatDecimal(accountCount)} حساب فعال  •  ماندهٔ فعلی',
              style: t.bodySmall?.copyWith(color: pale)),
        ]));
  }
}

class _MetricCard extends StatelessWidget {
  const _MetricCard(
      {required this.label,
      required this.amount,
      required this.visible,
      required this.icon,
      required this.color});
  final String label;
  final double? amount;
  final bool visible;
  final IconData icon;
  final Color color;
  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Container(
        width: double.infinity,
        padding: const EdgeInsets.all(14),
        decoration: CashLensTheme.card(radius: 18),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Container(
                width: 30,
                height: 30,
                decoration: BoxDecoration(
                    color: color.withValues(alpha: .12),
                    borderRadius: BorderRadius.circular(10)),
                child: Icon(icon, size: 18, color: color)),
            const SizedBox(width: 8),
            Expanded(
                child: Text(label,
                    style: t.bodySmall?.copyWith(color: CashLensTheme.muted)))
          ]),
          const SizedBox(height: 13),
          _AmountText(
              amount: amount,
              visible: visible,
              style: t.titleLarge?.copyWith(fontWeight: FontWeight.w800))
        ]));
  }
}

class _AccountRow extends StatelessWidget {
  const _AccountRow(
      {required this.account,
      required this.amount,
      required this.visible,
      required this.onTap});
  final AccountData account;
  final double? amount;
  final bool visible;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(18),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(18),
            child: Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
                child: Row(children: [
                  Container(
                      width: 42,
                      height: 42,
                      decoration: BoxDecoration(
                          color: CashLensTheme.tint,
                          borderRadius: BorderRadius.circular(13)),
                      child: const Icon(Icons.account_balance_wallet_outlined,
                          color: CashLensTheme.accent, size: 22)),
                  const SizedBox(width: 10),
                  Expanded(
                      child: Text(account.title,
                          style: t.bodyMedium
                              ?.copyWith(fontWeight: FontWeight.w700))),
                  const SizedBox(width: 8),
                  Expanded(
                      child: _AmountText(
                          amount: amount,
                          visible: visible,
                          alignment: AlignmentDirectional.centerEnd,
                          style: t.titleMedium
                              ?.copyWith(fontWeight: FontWeight.w800))),
                  const SizedBox(width: 4),
                  const Icon(Icons.chevron_right,
                      size: 20, color: CashLensTheme.muted)
                ]))));
  }
}
