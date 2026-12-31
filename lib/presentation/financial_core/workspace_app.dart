import 'dart:math';
import 'dart:io';
import 'package:path_provider/path_provider.dart';
import 'package:path/path.dart' as p;
import 'package:share_plus/share_plus.dart';

import 'package:cash_lens/logic/financial_core/ledger.dart';
import 'package:cash_lens/logic/financial_core/legacy_transition.dart';
import 'package:cash_lens/logic/financial_core/workspace_repository.dart';
import 'package:cash_lens/presentation/base/theme/cash_lens_theme.dart';
import 'package:cash_lens/presentation/base/widgets/desktop_refresh_button.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

part 'workspace_forms.dart';

class LedgerWorkspaceApp extends StatelessWidget {
  const LedgerWorkspaceApp({super.key, required this.repository});
  final WorkspaceRepository repository;

  @override
  Widget build(BuildContext context) => MaterialApp(
      title: 'Cash Lens • دفتر جدید',
      debugShowCheckedModeBanner: false,
      theme: CashLensTheme.light().copyWith(
        cardTheme: CardThemeData(
            color: Colors.white,
            elevation: 0,
            shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(20),
                side: const BorderSide(color: CashLensTheme.outline))),
        floatingActionButtonTheme: const FloatingActionButtonThemeData(
            backgroundColor: CashLensTheme.accent,
            foregroundColor: Colors.white,
            elevation: 0,
            focusElevation: 0,
            hoverElevation: 0,
            highlightElevation: 0),
      ),
      locale: const Locale('fa'),
      supportedLocales: const [Locale('fa')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      home: WorkspaceHome(repository: repository));
}

class WorkspaceHome extends StatefulWidget {
  const WorkspaceHome({super.key, required this.repository});
  final WorkspaceRepository repository;
  @override
  State<WorkspaceHome> createState() => _WorkspaceHomeState();
}

class _WorkspaceHomeState extends State<WorkspaceHome> {
  LedgerSnapshot? _data;
  bool _busy = false;
  String? _error;
  int _tab = 0;
  String _period = 'all';
  WorkspaceRepository get repo => widget.repository;
  @override
  void initState() {
    super.initState();
    if (repo.exists) _refresh();
  }

  Future<void> _run(Future<void> Function() action) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await action();
      if (repo.exists) {
        final now = DateTime.now();
        final from = switch (_period) {
          'year' => DateTime(now.year),
          'month' => DateTime(now.year, now.month),
          'day' => DateTime(now.year, now.month, now.day),
          _ => null
        };
        final to = switch (_period) {
          'year' => DateTime(now.year + 1),
          'month' => DateTime(now.year, now.month + 1),
          'day' => DateTime(now.year, now.month, now.day + 1),
          _ => null
        };
        final snapshot = await repo.call<LedgerSnapshot>(
            'snapshot', {'from': from, 'toExclusive': to});
        if (mounted) setState(() => _data = snapshot);
      }
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _refresh() => _run(() async {});
  Future<void> _addCurrency({bool first = false}) async {
    final currency = await showDialog<CurrencySpec>(
        context: context, builder: (_) => const _CurrencyDialog());
    if (currency == null || !mounted) return;
    await _run(() async {
      await repo.call<void>(first ? 'initialize' : 'currency',
          {first ? 'currency' : 'value': currency});
    });
  }

  Future<void> _migrate() async {
    final chosen = await FilePicker.platform.pickFiles(
        dialogTitle: 'انتخاب نسخهٔ پشتیبان قدیمی', type: FileType.any);
    final path = chosen?.files.single.path;
    if (path == null || !mounted) return;
    await _run(() async {
      final accounts = await repo
          .call<List<LegacyAccountSummary>>('inspectLegacy', {'source': path});
      if (!mounted) return;
      final plan = await Navigator.of(context).push<_MigrationPlan>(
          MaterialPageRoute(
              builder: (_) => _MigrationScreen(accounts: accounts)));
      if (plan == null) return;
      await repo.call<void>('migrate', {
        'source': path,
        'reviewed': accounts,
        'currencies': plan.currencies,
        'openings': plan.openings,
        'date': plan.date,
      });
    });
  }

  Future<void> _restoreFresh() async {
    final selected = await FilePicker.platform
        .pickFiles(dialogTitle: 'انتخاب بکاپ دفتر جدید');
    final source = selected?.files.single.path;
    if (source == null || !mounted) return;
    final also = await showDialog<bool>(
        context: context,
        builder: (_) => AlertDialog(
              title: const Text('آرشیو قدیمی'),
              content: const Text(
                  'اگر جداگانه از آرشیو قدیمی بکاپ گرفته‌اید، می‌توانید آن را هم اضافه کنید.'),
              actions: [
                TextButton(
                    onPressed: () => Navigator.pop(context, false),
                    child: const Text('بدون آرشیو')),
                FilledButton(
                    onPressed: () => Navigator.pop(context, true),
                    child: const Text('انتخاب آرشیو'))
              ],
            ));
    if (also == null || !mounted) return;
    String? archive;
    if (also) {
      archive = (await FilePicker.platform
              .pickFiles(dialogTitle: 'انتخاب بکاپ آرشیو'))
          ?.files
          .single
          .path;
      if (archive == null) return;
    }
    await _run(() async {
      await repo
          .call<void>('restoreFresh', {'source': source, 'archive': archive});
    });
  }

  Future<void> _export({bool legacy = false}) async {
    final name =
        'cash-lens-${legacy ? 'archive' : 'v2'}-${DateTime.now().millisecondsSinceEpoch}.sqlite';
    if (Platform.isAndroid || Platform.isIOS) {
      final directory = await getTemporaryDirectory();
      final stage = await directory.createTemp('cash-lens-export-');
      final target = p.join(stage.path, name);
      await _run(() async {
        await repo
            .call<void>('export', {'destination': target, 'legacy': legacy});
        if (mounted) {
          final box = context.findRenderObject() as RenderBox?;
          await SharePlus.instance.share(ShareParams(
              files: [XFile(target)],
              sharePositionOrigin: box == null
                  ? null
                  : box.localToGlobal(Offset.zero) & box.size));
        }
      });
      return;
    }
    final destination = await FilePicker.platform
        .saveFile(dialogTitle: 'ذخیرهٔ فایل پشتیبان', fileName: name);
    if (destination == null) return;
    await _run(() async {
      await repo
          .call<void>('export', {'destination': destination, 'legacy': legacy});
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('فایل پشتیبان ذخیره شد')));
      }
    });
  }

  Future<void> _account() async {
    final data = _data;
    if (data == null) return;
    final result = await showDialog<Map<String, Object?>>(
        context: context, builder: (_) => _AccountDialog(data: data));
    if (result == null) return;
    await _run(() async {
      await repo.call<int>('account', result);
    });
  }

  Future<void> _operation({LedgerAccount? account}) async {
    final data = _data;
    if (data == null) return;
    final changed = await Navigator.of(context).push<bool>(MaterialPageRoute(
        builder: (_) =>
            _OperationScreen(data: data, repository: repo, initial: account)));
    if (changed == true && mounted) await _refresh();
  }

  Future<void> _category() async {
    final name = await showDialog<String>(
        context: context,
        builder: (_) => const _NameDialog(title: 'دسته‌بندی جدید'));
    if (name != null) {
      await _run(() async {
        await repo.call<int>('category', {'name': name});
      });
    }
  }

  Future<void> _statement(LedgerAccount account) async {
    await Navigator.of(context).push(MaterialPageRoute(
        builder: (_) => _StatementScreen(
            repository: repo, data: _data!, account: account)));
    if (mounted) await _refresh();
  }

  String _money(int value, String code) => formatLedgerAmount(
      value, _data!.currencies.firstWhere((c) => c.code == code));
  Widget _value(String label, String value, {Color? color}) => ListTile(
      dense: true,
      title: Text(label),
      trailing: Text(value,
          textDirection: TextDirection.ltr,
          style: TextStyle(color: color, fontWeight: FontWeight.w600)));
  List<Widget> _dashboard() {
    final d = _data!;
    if (d.accounts.isEmpty) {
      return [
        const SizedBox(height: 30),
        const Icon(Icons.account_balance_wallet_outlined,
            size: 72, color: CashLensTheme.accent),
        const Center(child: Text('هنوز حسابی وجود ندارد')),
        const SizedBox(height: 16),
        FilledButton.icon(
            onPressed: _busy ? null : _account,
            icon: const Icon(Icons.add),
            label: const Text('افزودن اولین حساب')),
      ];
    }
    return [
      Text('خلاصهٔ مالی', style: Theme.of(context).textTheme.headlineSmall),
      Wrap(spacing: 8, children: [
        for (final choice in const {
          'all': 'همه',
          'year': 'امسال',
          'month': 'این ماه',
          'day': 'امروز'
        }.entries)
          ChoiceChip(
              label: Text(choice.value),
              selected: _period == choice.key,
              onSelected: _busy
                  ? null
                  : (_) {
                      setState(() => _period = choice.key);
                      _refresh();
                    }),
      ]),
      const SizedBox(height: 12),
      FilledButton.icon(
          onPressed: _busy ? null : () => _operation(),
          icon: const Icon(Icons.add),
          label: const Text('ثبت تراکنش')),
      const SizedBox(height: 12),
      for (final c in [
        ...d.currencies.where((c) => c.code == d.defaultCurrency),
        ...d.currencies.where((c) => c.code != d.defaultCurrency)
      ])
        Card(
            child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
              ListTile(title: Text(c.name), subtitle: Text(c.code)),
              _value('موجودی حساب‌ها',
                  _money(d.positions[c.code]?.owned ?? 0, c.code)),
              if (d.positions[c.code]?.receivable != 0 &&
                  d.positions[c.code]?.receivable != null)
                _value('طلب از دیگران',
                    _money(d.positions[c.code]!.receivable, c.code)),
              if (d.positions[c.code]?.payable != 0 &&
                  d.positions[c.code]?.payable != null)
                _value('بدهی به دیگران',
                    _money(d.positions[c.code]!.payable, c.code)),
              const Divider(),
              _value('درآمد', _money(d.reports[c.code]!.income, c.code),
                  color: CashLensTheme.positive),
              _value('هزینه', _money(d.reports[c.code]!.expense, c.code),
                  color: CashLensTheme.negative),
              if (d.reports[c.code]!.expectedMargin != 0 ||
                  d.reports[c.code]!.realizedMargin != 0) ...[
                _value('سود خرید مورد انتظار',
                    _money(d.reports[c.code]!.expectedMargin, c.code)),
                _value('سود خرید قطعی',
                    _money(d.reports[c.code]!.realizedMargin, c.code)),
              ],
              if (d.reports[c.code]!.realizedFx != 0)
                _value('سود یا زیان تبدیل',
                    _money(d.reports[c.code]!.realizedFx, c.code)),
              _value('نتیجهٔ قطعی',
                  _money(d.reports[c.code]!.realizedNet, c.code)),
            ])),
      const SizedBox(height: 12),
      OutlinedButton(
          onPressed: () => setState(() => _tab = 1),
          child: const Text('مشاهدهٔ حساب‌ها')),
    ];
  }

  List<Widget> _accounts() => [
        FilledButton.icon(
            onPressed: _busy ? null : _account,
            icon: const Icon(Icons.add),
            label: const Text('افزودن حساب')),
        for (final a in _data!.accounts)
          Card(
              child: ListTile(
            leading: Icon(a.kind == AccountKind.owned
                ? Icons.account_balance_wallet_outlined
                : Icons.person_outline),
            title: Text(a.name),
            subtitle:
                Text(a.kind == AccountKind.owned ? 'حساب خودم' : 'طرف‌حساب'),
            trailing: Row(mainAxisSize: MainAxisSize.min, children: [
              Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    for (final balance in a.balances.entries.take(2))
                      Text(_money(balance.value, balance.key),
                          textDirection: TextDirection.ltr),
                  ]),
              const SizedBox(width: 12),
              const Icon(Icons.chevron_right),
            ]),
            onTap: _busy ? null : () => _statement(a),
          )),
        if (_data!.accounts.isEmpty)
          const Center(child: Text('حسابی پیدا نشد')),
      ];

  List<Widget> _settings() => [
        Text('ارزها', style: Theme.of(context).textTheme.titleLarge),
        for (final c in _data!.currencies)
          Card(
              child: ListTile(
                  title: Text(c.name),
                  subtitle: Text('${c.code} • ${c.exponent}'),
                  trailing: c.code == _data!.defaultCurrency
                      ? const Icon(Icons.check_circle)
                      : null,
                  onTap: _busy
                      ? null
                      : () => _run(() async {
                            await repo.call<void>(
                                'defaultCurrency', {'currency': c.code});
                          }))),
        OutlinedButton.icon(
            onPressed: _busy ? null : () => _addCurrency(),
            icon: const Icon(Icons.add),
            label: const Text('افزودن ارز')),
        const SizedBox(height: 12),
        Text('دسته‌بندی‌ها', style: Theme.of(context).textTheme.titleLarge),
        for (final c in _data!.categories) ListTile(title: Text(c.name)),
        OutlinedButton.icon(
            onPressed: _busy ? null : _category,
            icon: const Icon(Icons.add),
            label: const Text('افزودن دسته‌بندی')),
        const SizedBox(height: 12),
        if (repo.hasArchive)
          OutlinedButton.icon(
              onPressed: _busy
                  ? null
                  : () => Navigator.of(context).push(MaterialPageRoute(
                      builder: (_) => _ArchiveScreen(repository: repo))),
              icon: const Icon(Icons.archive_outlined),
              label: const Text('آرشیو قدیمی (فقط خواندنی)')),
        OutlinedButton.icon(
            onPressed: _busy ? null : () => _export(),
            icon: const Icon(Icons.save_alt),
            label: const Text('گرفتن فایل پشتیبان دفتر')),
        if (repo.hasArchive)
          OutlinedButton.icon(
              onPressed: _busy ? null : () => _export(legacy: true),
              icon: const Icon(Icons.archive_outlined),
              label: const Text('گرفتن فایل پشتیبان آرشیو')),
        OutlinedButton.icon(
            onPressed: _busy
                ? null
                : () => _run(() async {
                      await repo.call<void>('audit');
                      if (mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                                content: Text('سلامت دفتر تأیید شد')));
                      }
                    }),
            icon: const Icon(Icons.verified_outlined),
            label: const Text('بررسی سلامت دفتر')),
      ];

  @override
  Widget build(BuildContext context) {
    final data = _data;
    return Scaffold(
      appBar: AppBar(title: const Text('Cash Lens • دفتر جدید'), actions: [
        if (data != null) DesktopRefreshButton(onRefresh: _refresh)
      ]),
      bottomNavigationBar: data == null
          ? null
          : NavigationBar(
              selectedIndex: _tab,
              onDestinationSelected: (i) => setState(() => _tab = i),
              destinations: const [
                  NavigationDestination(
                      icon: Icon(Icons.dashboard_outlined), label: 'داشبورد'),
                  NavigationDestination(
                      icon: Icon(Icons.account_balance_wallet_outlined),
                      label: 'حساب‌ها'),
                  NavigationDestination(
                      icon: Icon(Icons.settings_outlined), label: 'تنظیمات'),
                ]),
      body: SafeArea(
          child: Column(children: [
        if (_busy) const LinearProgressIndicator(),
        if (_error != null)
          Padding(
              padding: const EdgeInsets.all(12),
              child: Text(_error!,
                  style:
                      TextStyle(color: Theme.of(context).colorScheme.error))),
        Expanded(
            child: RefreshIndicator(
                onRefresh: _refresh,
                child: ListView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: const EdgeInsets.all(20),
                  children: data == null
                      ? [
                          const Icon(Icons.account_balance_wallet_outlined,
                              size: 80, color: CashLensTheme.accent),
                          const SizedBox(height: 20),
                          const Center(child: Text('دفتر مالی جدید')),
                          const Padding(
                              padding: EdgeInsets.symmetric(vertical: 20),
                              child: Text(
                                  'دفتر جدید مستقل است. فایل قبلی تغییر نمی‌کند. از صفر شروع کنید یا یک نسخهٔ پشتیبان را فقط برای آرشیو و مانده‌های تأییدشده انتخاب کنید.')),
                          FilledButton(
                              onPressed: _busy || repo.exists
                                  ? null
                                  : () => _addCurrency(first: true),
                              child: const Text('شروع دفتر جدید')),
                          OutlinedButton(
                              onPressed: _busy || repo.exists ? null : _migrate,
                              child: const Text('انتقال از نسخهٔ قدیمی')),
                          OutlinedButton(
                              onPressed:
                                  _busy || repo.exists ? null : _restoreFresh,
                              child: const Text('بازیابی بکاپ دفتر جدید')),
                          if (repo.exists)
                            OutlinedButton(
                                onPressed: _busy ? null : _refresh,
                                child: const Text('تلاش مجدد')),
                        ]
                      : switch (_tab) {
                          0 => _dashboard(),
                          1 => _accounts(),
                          _ => _settings()
                        },
                ))),
      ])),
    );
  }
}

class _StatementScreen extends StatefulWidget {
  const _StatementScreen(
      {required this.repository, required this.data, required this.account});
  final WorkspaceRepository repository;
  final LedgerSnapshot data;
  final LedgerAccount account;
  @override
  State<_StatementScreen> createState() => _StatementScreenState();
}

typedef _Page = ({List<StatementEntry> rows, int page, int pages, int count});

class _StatementScreenState extends State<_StatementScreen> {
  late String _currency;
  _Page? _result;
  String? _error;
  bool _busy = false;
  String _search = '';
  int _generation = 0;
  @override
  void initState() {
    super.initState();
    _currency = widget.account.defaultCurrency ?? widget.data.defaultCurrency!;
    _load(1);
  }

  Future<void> _load(int page) async {
    if (!mounted) return;
    final generation = ++_generation;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final result = await widget.repository.call<_Page>('statement', {
        'account': widget.account.id,
        'currency': _currency,
        'page': page,
        'search': _search,
      });
      if (mounted && generation == _generation) {
        setState(() => _result = result);
      }
    } catch (e) {
      if (mounted && generation == _generation) {
        setState(() => _error = e.toString());
      }
    } finally {
      if (mounted && generation == _generation) setState(() => _busy = false);
    }
  }

  CurrencySpec get _spec =>
      widget.data.currencies.firstWhere((c) => c.code == _currency);
  Future<void> _add() async {
    final changed = await Navigator.of(context).push<bool>(MaterialPageRoute(
        builder: (_) => _OperationScreen(
            data: widget.data,
            repository: widget.repository,
            initial: widget.account,
            initialCurrency: _currency)));
    if (changed == true && mounted) await _load(1);
  }

  Future<void> _details(StatementEntry entry) async {
    try {
      final details = await widget.repository
          .call<OperationDetails>('details', {'operation': entry.operationId});
      if (!mounted) return;
      final changed = await Navigator.of(context).push<bool>(MaterialPageRoute(
          builder: (_) => _DetailScreen(
              data: widget.data,
              repository: widget.repository,
              currency: _currency,
              details: details)));
      if (changed == true) await _load(1);
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
      appBar: AppBar(title: Text(widget.account.name), actions: [
        DesktopRefreshButton(onRefresh: () => _load(_result?.page ?? 1))
      ]),
      floatingActionButton: FloatingActionButton.extended(
          onPressed: _busy ? null : _add,
          icon: const Icon(Icons.add),
          label: const Text('ثبت تراکنش')),
      body: Column(children: [
        Padding(
            padding: const EdgeInsets.all(12),
            child: Column(children: [
              if (widget.data.currencies.length > 1)
                DropdownButtonFormField<String>(
                    initialValue: _currency,
                    decoration: const InputDecoration(labelText: 'ارز'),
                    items: [
                      for (final c in widget.data.currencies)
                        DropdownMenuItem(value: c.code, child: Text(c.name))
                    ],
                    onChanged: (value) {
                      if (value != null) {
                        setState(() {
                          _currency = value;
                          _result = null;
                        });
                        _load(1);
                      }
                    }),
              const SizedBox(height: 8),
              TextField(
                  decoration: const InputDecoration(
                      prefixIcon: Icon(Icons.search),
                      hintText: 'جست‌وجوی تراکنش‌ها'),
                  onChanged: (v) {
                    _search = v;
                    _load(1);
                  }),
            ])),
        if (_busy) const LinearProgressIndicator(),
        if (_error != null) Text(_error!),
        if (_result != null)
          Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            IconButton(
                onPressed: _busy || _result!.page <= 1
                    ? null
                    : () => _load(_result!.page - 1),
                icon: const Icon(Icons.chevron_left)),
            Text('${_result!.page} / ${_result!.pages}',
                textDirection: TextDirection.ltr),
            IconButton(
                onPressed: _busy || _result!.page >= _result!.pages
                    ? null
                    : () => _load(_result!.page + 1),
                icon: const Icon(Icons.chevron_right)),
          ]),
        Expanded(
            child: RefreshIndicator(
                onRefresh: () => _load(_result?.page ?? 1),
                child: ListView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: const EdgeInsets.fromLTRB(12, 0, 12, 90),
                    children: [
                      if (!_busy && (_result?.rows.isEmpty ?? true))
                        const Center(child: Text('تراکنشی پیدا نشد')),
                      for (final entry in _result?.rows ?? <StatementEntry>[])
                        Card(
                            child: ListTile(
                                title: Text(
                                    _displayLabel(entry.kind, entry.label)),
                                subtitle: Text(
                                    '${_kindLabel(entry.kind)} • ${entry.date.toLocal().toString().substring(0, 10)}'),
                                trailing: Column(
                                    mainAxisSize: MainAxisSize.min,
                                    crossAxisAlignment: CrossAxisAlignment.end,
                                    children: [
                                      Text(
                                          formatLedgerAmount(
                                              entry.amount, _spec),
                                          textDirection: TextDirection.ltr,
                                          style: TextStyle(
                                              color: entry.amount < 0
                                                  ? CashLensTheme.negative
                                                  : CashLensTheme.positive,
                                              fontWeight: FontWeight.bold)),
                                      Text(
                                          formatLedgerAmount(
                                              entry.balanceAfter, _spec),
                                          textDirection: TextDirection.ltr),
                                    ]),
                                onTap: _busy ? null : () => _details(entry))),
                    ]))),
      ]));
}

String _kindLabel(String value) =>
    const {
      'opening': 'ماندهٔ افتتاحیه',
      'income': 'واریز',
      'expense': 'برداشت',
      'transfer': 'انتقال',
      'exchange': 'تبدیل ارز',
      'charge': 'خرید و فروش',
      'cancelCharge': 'لغو خرید',
      'merchantRefund': 'بازپرداخت فروشگاه',
      'returnCredit': 'بازگشت اعتبار',
      'creditReturn': 'بازگشت اعتبار',
      'reversal': 'اصلاح ثبت',
      'allocate': 'تخصیص اعتبار'
    }[value] ??
    value;

String _displayLabel(String kind, String label) {
  const systemLabels = {
    'opening': 'Opening position',
    'cancelCharge': 'Cancel charge',
    'merchantRefund': 'Merchant refund',
    'returnCredit': 'Return credit',
    'reversal': 'Reversal',
    'allocate': 'Allocate credit'
  };
  return label.isEmpty || label == systemLabels[kind]
      ? _kindLabel(kind)
      : label;
}

class _ArchiveScreen extends StatefulWidget {
  const _ArchiveScreen({required this.repository});
  final WorkspaceRepository repository;
  @override
  State<_ArchiveScreen> createState() => _ArchiveScreenState();
}

class _ArchiveScreenState extends State<_ArchiveScreen> {
  late final Future<List<LegacyAccountSummary>> accounts =
      widget.repository.call('archiveAccounts');
  @override
  Widget build(BuildContext context) => Scaffold(
      appBar: AppBar(title: const Text('آرشیو قدیمی • فقط خواندنی')),
      body: FutureBuilder<List<LegacyAccountSummary>>(
          future: accounts,
          builder: (context, snapshot) {
            if (snapshot.hasError) {
              return Center(child: Text(snapshot.error.toString()));
            }
            if (!snapshot.hasData) {
              return const Center(child: CircularProgressIndicator());
            }
            return ListView(children: [
              for (final a in snapshot.data!)
                ListTile(
                    title: Text(a.name),
                    subtitle: Text(
                        '${a.transactionCount} تراکنش • ${a.total} (واحد قدیمی)'),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => Navigator.of(context).push(MaterialPageRoute(
                        builder: (_) => _ArchiveEntries(
                            repository: widget.repository, account: a)))),
            ]);
          }));
}

class _ArchiveEntries extends StatefulWidget {
  const _ArchiveEntries({required this.repository, required this.account});
  final WorkspaceRepository repository;
  final LegacyAccountSummary account;
  @override
  State<_ArchiveEntries> createState() => _ArchiveEntriesState();
}

class _ArchiveEntriesState extends State<_ArchiveEntries> {
  int page = 0;
  @override
  Widget build(BuildContext context) => Scaffold(
      appBar: AppBar(title: Text(widget.account.name)),
      body: Column(children: [
        Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          IconButton(
              onPressed: page > 0 ? () => setState(() => page--) : null,
              icon: const Icon(Icons.chevron_left)),
          Text('${page + 1}'),
          IconButton(
              onPressed: (page + 1) * 50 < widget.account.transactionCount
                  ? () => setState(() => page++)
                  : null,
              icon: const Icon(Icons.chevron_right)),
        ]),
        Expanded(
            child: FutureBuilder<List<LegacyTransaction>>(
                future: widget.repository.call('archiveTransactions',
                    {'account': widget.account.id, 'offset': page * 50}),
                builder: (context, snapshot) {
                  if (snapshot.hasError) {
                    return Center(child: Text(snapshot.error.toString()));
                  }
                  if (!snapshot.hasData) {
                    return const Center(child: CircularProgressIndicator());
                  }
                  return ListView(children: [
                    for (final t in snapshot.data!)
                      ListTile(
                          title: Text(t.title),
                          subtitle: Text(
                              '${t.description} • ${t.date.toString().substring(0, 10)}'),
                          trailing:
                              Text(t.amount, textDirection: TextDirection.ltr))
                  ]);
                })),
      ]));
}
