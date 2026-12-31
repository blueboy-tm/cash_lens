part of 'workspace_app.dart';

const _formTileShape =
    RoundedRectangleBorder(borderRadius: BorderRadius.all(Radius.circular(12)));

/// Give tappable tiles their own clipped ink surface. Padding on a parent
/// card is not enough to prevent square hover/ripple painting inside it.
Widget _roundedFormTile(Widget child) => Material(
    color: Colors.transparent,
    shape: _formTileShape,
    clipBehavior: Clip.antiAlias,
    child: child);

DateTime _changeDate(DateTime original, DateTime selected) => DateTime(
    selected.year,
    selected.month,
    selected.day,
    original.hour,
    original.minute,
    original.second,
    original.millisecond,
    original.microsecond);

Widget _timeTile(
        BuildContext context, DateTime date, ValueChanged<DateTime> changed,
        {bool enabled = true}) =>
    ListTile(
      title: Text(_tr(context, 'ساعت تراکنش')),
      subtitle: Text(WorkspacePreferencesScope.of(context).time(date)),
      trailing: const Icon(Icons.schedule),
      onTap: !enabled
          ? null
          : () async {
              final selected = await showTimePicker(
                context: context,
                initialTime: TimeOfDay.fromDateTime(date),
                builder: (context, child) => MediaQuery(
                    data: MediaQuery.of(context)
                        .copyWith(alwaysUse24HourFormat: true),
                    child: child!),
              );
              if (selected != null && context.mounted) {
                changed(DateTime(date.year, date.month, date.day, selected.hour,
                    selected.minute));
              }
            },
    );

bool _decimalComma(BuildContext context) => const {'de', 'es', 'fr', 'tr'}
    .contains(WorkspacePreferencesScope.of(context).language);

String? _amountError(
    BuildContext context, int precision, bool signed, String text) {
  if (LedgerAmountFormatter(precision: precision, signed: signed)
          .errorFor(text) ==
      null) {
    return null;
  }
  return precision == 0
      ? _tr(context, 'این ارز اعشار ندارد؛ مبلغ را اصلاح کنید.')
      : _tr(context, 'حداکثر {0} رقم اعشار مجاز است.', [precision]);
}

String _requestId() =>
    'ui-${DateTime.now().microsecondsSinceEpoch}-${Random.secure().nextInt(1 << 30)}';

class _CurrencyDialog extends StatefulWidget {
  const _CurrencyDialog();
  @override
  State<_CurrencyDialog> createState() => _CurrencyDialogState();
}

class _CurrencyDialogState extends State<_CurrencyDialog> {
  final code = TextEditingController(),
      name = TextEditingController(),
      precision = TextEditingController(text: '2');
  String? error;
  @override
  void dispose() {
    code.dispose();
    name.dispose();
    precision.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
          title: Text(_tr(context, "تعریف ارز")),
          content: SingleChildScrollView(
              child: Column(mainAxisSize: MainAxisSize.min, children: [
            TextField(
                controller: code,
                decoration: InputDecoration(
                    labelText: _tr(context, "کد ارز (مثلاً TRY)"))),
            const SizedBox(height: 12),
            TextField(
                controller: name,
                decoration:
                    InputDecoration(labelText: _tr(context, "نام ارز"))),
            const SizedBox(height: 12),
            TextField(
                controller: precision,
                keyboardType: TextInputType.number,
                decoration: InputDecoration(
                    labelText: _tr(context, "تعداد ارقام اعشار (۰ تا ۸)"))),
            if (error != null) Text(error!),
          ])),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(context),
                child: Text(_tr(context, "انصراف"))),
            FilledButton(
                onPressed: () {
                  try {
                    Navigator.pop(
                        context,
                        CurrencySpec(
                            code: code.text,
                            name: name.text,
                            exponent: int.parse(
                                normalizeLedgerAmount(precision.text))));
                  } catch (e) {
                    setState(() => error = e.toString());
                  }
                },
                child: Text(_tr(context, "تأیید"))),
          ]);
}

class _NameDialog extends StatefulWidget {
  const _NameDialog({required this.title, this.initial = ''});
  final String title, initial;
  @override
  State<_NameDialog> createState() => _NameDialogState();
}

class _NameDialogState extends State<_NameDialog> {
  late final controller = TextEditingController(text: widget.initial);
  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
          title: Text(widget.title),
          content: TextField(
              controller: controller,
              autofocus: true,
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(labelText: _tr(context, "نام"))),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(context),
                child: Text(_tr(context, "انصراف"))),
            FilledButton(
                onPressed: controller.text.trim().isEmpty
                    ? null
                    : () => Navigator.pop(context, controller.text.trim()),
                child: Text(_tr(context, "ثبت")))
          ]);
}

class _AccountDialog extends StatefulWidget {
  const _AccountDialog({required this.data, this.existing});
  final LedgerSnapshot data;
  final LedgerAccount? existing;
  @override
  State<_AccountDialog> createState() => _AccountDialogState();
}

class _AccountDialogState extends State<_AccountDialog> {
  late final name = TextEditingController(text: widget.existing?.name ?? '');
  late AccountKind kind = widget.existing?.kind ?? AccountKind.owned;
  late String currency =
      widget.existing?.defaultCurrency ?? widget.data.defaultCurrency!;
  late int? category =
      widget.data.categories.any((c) => c.id == widget.existing?.categoryId)
          ? widget.existing!.categoryId
          : null;
  @override
  void dispose() {
    name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
          title: Text(widget.existing == null
              ? _tr(context, "افزودن حساب")
              : _tr(context, "ویرایش حساب")),
          content: SingleChildScrollView(
              child: Column(mainAxisSize: MainAxisSize.min, children: [
            TextField(
                controller: name,
                autofocus: true,
                onChanged: (_) => setState(() {}),
                decoration:
                    InputDecoration(labelText: _tr(context, "نام حساب"))),
            const SizedBox(height: 12),
            DropdownButtonFormField<AccountKind>(
                isExpanded: true,
                initialValue: kind,
                decoration:
                    InputDecoration(labelText: _tr(context, "نوع حساب")),
                items: [
                  DropdownMenuItem(
                      value: AccountKind.owned,
                      child: Text(_tr(context, "حساب خودم (بانک، نقد و...)"),
                          overflow: TextOverflow.ellipsis)),
                  DropdownMenuItem(
                      value: AccountKind.counterparty,
                      child: Text(_tr(context, "طرف‌حساب (طلب و بدهی)"),
                          overflow: TextOverflow.ellipsis)),
                ],
                onChanged: widget.existing?.hasHistory == true
                    ? null
                    : (v) => setState(() => kind = v!)),
            if (widget.existing?.hasHistory == true)
              Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(
                      _tr(context, "نوع حساب دارای تراکنش قابل تغییر نیست."))),
            if (widget.data.currencies.length > 1) ...[
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                  isExpanded: true,
                  initialValue: currency,
                  decoration:
                      InputDecoration(labelText: _tr(context, "ارز پیش‌فرض")),
                  items: [
                    for (final c in widget.data.currencies)
                      DropdownMenuItem(
                          value: c.code,
                          child: Text(c.name, overflow: TextOverflow.ellipsis))
                  ],
                  onChanged: (v) => setState(() => currency = v!)),
            ],
            if (widget.data.categories.isNotEmpty) ...[
              const SizedBox(height: 12),
              DropdownButtonFormField<int>(
                  isExpanded: true,
                  initialValue: category,
                  decoration: InputDecoration(
                      labelText: _tr(context, "دسته‌بندی (اختیاری)")),
                  items: [
                    DropdownMenuItem(
                        value: null,
                        child: Text(_tr(context, "بدون دسته‌بندی"))),
                    for (final c in widget.data.categories)
                      DropdownMenuItem(
                          value: c.id,
                          child: Text(c.name, overflow: TextOverflow.ellipsis))
                  ],
                  onChanged: (v) => setState(() => category = v)),
            ],
          ])),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(context),
                child: Text(_tr(context, "انصراف"))),
            FilledButton(
                onPressed: name.text.trim().isEmpty
                    ? null
                    : () => Navigator.pop(context, <String, Object?>{
                          'name': name.text.trim(),
                          'kind': kind,
                          'currency': currency,
                          'category': category
                        }),
                child: Text(_tr(context, "ثبت")))
          ]);
}

class _MigrationPlan {
  const _MigrationPlan(this.currencies, this.openings, this.date);
  final List<CurrencySpec> currencies;
  final List<OpeningChoice> openings;
  final DateTime date;
}

class _OpeningRow {
  _OpeningRow(this.legacy) : name = TextEditingController(text: legacy.name);
  final LegacyAccountSummary legacy;
  final TextEditingController name, amount = TextEditingController();
  bool include = true;
  AccountKind? kind;
  String? currency;
  void dispose() {
    name.dispose();
    amount.dispose();
  }
}

class _MigrationScreen extends StatefulWidget {
  const _MigrationScreen({required this.accounts});
  final List<LegacyAccountSummary> accounts;
  @override
  State<_MigrationScreen> createState() => _MigrationScreenState();
}

class _MigrationScreenState extends State<_MigrationScreen> {
  late final rows = widget.accounts.map(_OpeningRow.new).toList();
  final currencies = <CurrencySpec>[];
  DateTime date = DateTime.now();
  String? error;
  bool confirmed = false;
  @override
  void dispose() {
    for (final r in rows) {
      r.dispose();
    }
    super.dispose();
  }

  Future<void> _currency() async {
    final value = await showDialog<CurrencySpec>(
        context: context, builder: (_) => const _CurrencyDialog());
    if (value == null || !mounted) return;
    setState(() {
      if (currencies.any((c) => c.code == value.code)) {
        error = _tr(context, "این ارز از قبل تعریف شده است");
        return;
      }
      currencies.add(value);
      for (final r in rows) {
        r.currency ??= value.code;
      }
      error = null;
      confirmed = false;
    });
  }

  void _submit() {
    try {
      if (currencies.isEmpty || !confirmed) {
        throw StateError(_tr(context, "ارز و تأیید نهایی لازم است"));
      }
      final openings = <OpeningChoice>[];
      for (final r in rows.where((r) => r.include)) {
        if (r.kind == null ||
            r.currency == null ||
            r.name.text.trim().isEmpty ||
            r.amount.text.trim().isEmpty) {
          throw StateError(
              _tr(context, "نوع و مبلغ همهٔ حساب‌های انتخاب‌شده را مشخص کنید"));
        }
        final amount = normalizeLedgerAmount(r.amount.text);
        currencies.firstWhere((c) => c.code == r.currency).parse(amount);
        openings.add(OpeningChoice(
            legacyId: r.legacy.id,
            name: r.name.text.trim(),
            kind: r.kind!,
            currency: r.currency!,
            amount: amount));
      }
      Navigator.pop(
          context, _MigrationPlan(List.of(currencies), openings, date));
    } catch (e) {
      setState(() => error = e.toString());
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
      appBar: AppBar(title: Text(_tr(context, "بازبینی مانده‌های افتتاحیه"))),
      body: ListView(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
          children: [
            Text(_tr(context,
                "تاریخچه به آرشیو فقط‌خواندنی می‌رود. ارز، نوع حساب و ماندهٔ واقعی را خودتان مشخص کنید. مبلغ قدیمی فقط برای راهنمایی است؛ هیچ درآمد یا هزینه‌ای از آن ساخته نمی‌شود.")),
            const SizedBox(height: 12),
            Wrap(spacing: 8, children: [
              for (final c in currencies) Chip(label: Text(c.name)),
              ActionChip(
                  label: Text(_tr(context, "افزودن ارز")),
                  avatar: const Icon(Icons.add),
                  onPressed: _currency)
            ]),
            const SizedBox(height: 12),
            ListTile(
                title: Text(_tr(context, "تاریخ شروع دفتر جدید")),
                subtitle: Text(_date(context, date, time: false)),
                trailing: const Icon(Icons.calendar_month),
                onTap: () async {
                  final value = await showDatePicker(
                      context: context,
                      initialDate: date,
                      firstDate: DateTime(1900),
                      lastDate: DateTime.now());
                  if (value != null && mounted) {
                    setState(() => date = _changeDate(date, value));
                  }
                }),
            _timeTile(context, date, (time) => setState(() => date = time)),
            for (final r in rows)
              Card(
                  child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Column(children: [
                        CheckboxListTile(
                            value: r.include,
                            onChanged: (v) => setState(() {
                                  r.include = v!;
                                  confirmed = false;
                                }),
                            title: Text(r.legacy.name),
                            subtitle: Text(_tr(
                                context,
                                "ماندهٔ ثبت‌شدهٔ قدیمی: {0} • {1} گردش",
                                [r.legacy.total, r.legacy.transactionCount]))),
                        if (r.include) ...[
                          TextField(
                              controller: r.name,
                              onChanged: (_) =>
                                  setState(() => confirmed = false),
                              decoration: InputDecoration(
                                  labelText: _tr(context, "نام حساب جدید"))),
                          const SizedBox(height: 12),
                          DropdownButtonFormField<AccountKind>(
                              isExpanded: true,
                              initialValue: r.kind,
                              decoration: InputDecoration(
                                  labelText:
                                      _tr(context, "نوع حساب (انتخاب الزامی)")),
                              items: [
                                DropdownMenuItem(
                                    value: AccountKind.owned,
                                    child: Text(_tr(context, "حساب خودم"))),
                                DropdownMenuItem(
                                    value: AccountKind.counterparty,
                                    child: Text(_tr(context, "طرف‌حساب")))
                              ],
                              onChanged: (v) => setState(() {
                                    r.kind = v;
                                    confirmed = false;
                                  })),
                          const SizedBox(height: 12),
                          DropdownButtonFormField<String>(
                              isExpanded: true,
                              key: ValueKey(
                                  'currency-${r.legacy.id}-${r.currency}'),
                              initialValue: r.currency,
                              decoration: InputDecoration(
                                  labelText: _tr(context, "ارز")),
                              items: [
                                for (final c in currencies)
                                  DropdownMenuItem(
                                      value: c.code,
                                      child: Text(c.name,
                                          overflow: TextOverflow.ellipsis))
                              ],
                              onChanged: (v) => setState(() {
                                    r.currency = v;
                                    confirmed = false;
                                  })),
                          const SizedBox(height: 12),
                          TextField(
                              controller: r.amount,
                              textDirection: TextDirection.ltr,
                              inputFormatters: [
                                LedgerAmountFormatter(
                                    decimalComma: _decimalComma(context),
                                    precision: currencies
                                            .where((c) => c.code == r.currency)
                                            .firstOrNull
                                            ?.exponent ??
                                        0,
                                    signed: true)
                              ],
                              onChanged: (_) =>
                                  setState(() => confirmed = false),
                              keyboardType:
                                  const TextInputType.numberWithOptions(
                                      decimal: true, signed: true),
                              decoration: InputDecoration(
                                  labelText: _tr(context, "ماندهٔ تأییدشده"),
                                  helperMaxLines: 2,
                                  helperText: _tr(context,
                                      "طلب مثبت، بدهی منفی؛ صفر را وارد کنید."))),
                        ] else
                          Text(_tr(context, "فقط در آرشیو باقی می‌ماند")),
                      ]))),
            CheckboxListTile(
                value: confirmed,
                onChanged: (v) => setState(() => confirmed = v!),
                title: Text(_tr(context,
                    "مانده‌ها و موارد حذف‌شده از دفتر جدید را بررسی کردم."))),
            if (error != null)
              Text(error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error)),
            FilledButton(
                onPressed: confirmed && currencies.isNotEmpty ? _submit : null,
                child: Text(_tr(context, "ساخت دفتر جدید و آرشیو"))),
          ]));
}

class _SplitRow {
  int? account;
  String? currency;
  bool percent = false;
  String rateMode = 'both';
  bool rateSourcePerDestination = true;
  final amount = TextEditingController(),
      second = TextEditingController(),
      rate = TextEditingController();
  void dispose() {
    amount.dispose();
    second.dispose();
    rate.dispose();
  }
}

class _OperationScreen extends StatefulWidget {
  const _OperationScreen(
      {required this.data,
      required this.repository,
      this.initial,
      this.initialCurrency});
  final WorkspaceRepository repository;
  final LedgerSnapshot data;
  final LedgerAccount? initial;
  final String? initialCurrency;
  @override
  State<_OperationScreen> createState() => _OperationScreenState();
}

class _OperationScreenState extends State<_OperationScreen> {
  String command = 'income';
  late String currency = widget.initialCurrency ??
      widget.initial?.defaultCurrency ??
      widget.data.defaultCurrency!;
  int? account, category;
  final amount = TextEditingController(), label = TextEditingController();
  DateTime date = DateTime.now();
  final rows = <_SplitRow>[_SplitRow()];
  String? error;
  bool busy = false;
  final String _submissionId = _requestId();
  Map<int, int>? allocations;
  int? _availableCredit;
  bool includeFee = false;
  int? feeAccount;
  String? feeCurrency;
  final feeAmount = TextEditingController();
  List<LedgerAccount> get _ownedAccounts =>
      widget.data.accounts.where((a) => a.kind == AccountKind.owned).toList();
  bool _hasOpenPurchases = false;
  int _allocationGeneration = 0;
  @override
  void initState() {
    super.initState();
    account = widget.initial?.id;
    if (widget.initial?.kind == AccountKind.counterparty) command = 'transfer';
    account ??= _sources.isEmpty ? null : _sources.first.id;
    _checkAllocations();
  }

  bool get split =>
      const ['transfer', 'exchange', 'purchase'].contains(command);
  List<LedgerAccount> get _sources => widget.data.accounts
      .where((a) => command == 'allocate'
          ? a.kind == AccountKind.counterparty
          : const ['income', 'expense', 'purchase', 'creditReturn']
                  .contains(command)
              ? a.kind == AccountKind.owned
              : true)
      .toList();
  List<LedgerAccount> get _targets => widget.data.accounts
      .where((a) => command == 'purchase' || command == 'creditReturn'
          ? a.kind == AccountKind.counterparty
          : command == 'exchange' || a.id != account)
      .toList();
  CurrencySpec _spec(String code) =>
      widget.data.currencies.firstWhere((c) => c.code == code);
  @override
  void dispose() {
    amount.dispose();
    label.dispose();
    feeAmount.dispose();
    for (final r in rows) {
      r.dispose();
    }
    super.dispose();
  }

  void _switch(String value) {
    setState(() {
      command = value;
      allocations = null;
      error = null;
      includeFee = false;
      feeAccount = null;
      feeCurrency = null;
      feeAmount.clear();
      if (!_sources.any((a) => a.id == account)) {
        final selected = _sources.firstOrNull;
        account = selected?.id;
        currency = selected?.defaultCurrency ?? currency;
      }
      for (final r in rows) {
        r.account = null;
        r.currency = null;
        r.rateMode = 'both';
        r.rate.clear();
      }
    });
    _checkAllocations();
  }

  bool get _canAllocate =>
      const ['transfer', 'exchange', 'allocate'].contains(command) &&
      widget.data.accounts
          .any((a) => a.id == account && a.kind == AccountKind.counterparty);

  Future<void> _checkAllocations() async {
    final generation = ++_allocationGeneration;
    if (mounted) {
      setState(() {
        _hasOpenPurchases = false;
        _availableCredit = null;
      });
    }
    if (!_canAllocate || account == null) return;
    final retained = command == 'allocate';
    try {
      final List<ObligationStatus> values;
      int? available;
      final position = {'account': account, 'currency': currency};
      if (retained) {
        final overview = await widget.repository
            .call<({int available, List<ObligationStatus> obligations})>(
                'creditAllocationOverview', position);
        available = overview.available;
        values = overview.obligations;
      } else {
        values = await widget.repository
            .call<List<ObligationStatus>>('obligations', position);
      }
      if (mounted && generation == _allocationGeneration) {
        setState(() {
          _availableCredit = available;
          _hasOpenPurchases = values
              .any((a) => a.outstanding > 0 && !a.cancelled && !a.corrected);
        });
      }
    } catch (e) {
      if (retained && mounted && generation == _allocationGeneration) {
        setState(() => error = e.toString());
      }
      // For payment transfers, normal automatic allocation remains available.
    }
  }

  Future<void> _manualAllocation() async {
    if (account == null) return;
    final generation = _allocationGeneration;
    final retained = command == 'allocate';
    final position = {'account': account, 'currency': currency};
    try {
      final List<ObligationStatus> values;
      int? available;
      if (retained) {
        final overview = await widget.repository
            .call<({int available, List<ObligationStatus> obligations})>(
                'creditAllocationOverview', position);
        available = overview.available;
        values = overview.obligations;
      } else {
        values = await widget.repository
            .call<List<ObligationStatus>>('obligations', position);
      }
      if (!mounted || generation != _allocationGeneration) return;
      final open = values
          .where((a) => a.outstanding > 0 && !a.cancelled && !a.corrected)
          .toList();
      if (retained) {
        setState(() {
          _availableCredit = available;
          _hasOpenPurchases = open.isNotEmpty;
        });
        if (available! <= 0 || open.isEmpty) return;
      }
      final result = await showDialog<Map<int, int>>(
          context: context,
          builder: (_) => _AllocationDialog(
              obligations: open,
              currency: _spec(currency),
              maxTotal: available,
              initial: allocations));
      if (result != null && mounted && generation == _allocationGeneration) {
        setState(() => allocations = result);
      }
    } catch (e) {
      if (mounted && generation == _allocationGeneration) {
        setState(() => error = e.toString());
      }
    }
  }

  void _toggleFee(bool enabled) {
    setState(() {
      includeFee = enabled;
      if (enabled) {
        final payer =
            _ownedAccounts.where((a) => a.id == account).firstOrNull ??
                _ownedAccounts.firstOrNull;
        feeAccount = payer?.id;
        feeCurrency = payer?.defaultCurrency ?? currency;
      } else {
        feeAccount = null;
        feeCurrency = null;
        feeAmount.clear();
      }
    });
  }

  Widget _accountPicker(int? selected, List<LedgerAccount> choices,
          ValueChanged<int?> change, String title, Key key) =>
      DropdownButtonFormField<int>(
          isExpanded: true,
          key: key,
          initialValue: choices.any((a) => a.id == selected) ? selected : null,
          decoration: InputDecoration(labelText: title),
          items: [
            for (final a in choices)
              DropdownMenuItem(
                  value: a.id,
                  child: Text(a.name, overflow: TextOverflow.ellipsis))
          ],
          onChanged: change);
  Widget _currencyPicker(String? selected, List<CurrencySpec> choices,
          ValueChanged<String?> changed, String title, Key key) =>
      DropdownButtonFormField<String>(
          isExpanded: true,
          key: key,
          initialValue:
              choices.any((c) => c.code == selected) ? selected : null,
          decoration: InputDecoration(labelText: title),
          items: [
            for (final c in choices)
              DropdownMenuItem(
                  value: c.code,
                  child: Text(c.name, overflow: TextOverflow.ellipsis))
          ],
          onChanged: changed);
  Widget _number(TextEditingController c, String title,
          {String? code,
          int? precision,
          bool signed = false,
          VoidCallback? changed}) =>
      TextField(
          controller: c,
          textDirection: TextDirection.ltr,
          inputFormatters: [
            LedgerAmountFormatter(
                decimalComma: _decimalComma(context),
                precision: precision ?? _spec(code ?? currency).exponent,
                signed: signed)
          ],
          keyboardType: TextInputType.numberWithOptions(
              decimal: (precision ?? _spec(code ?? currency).exponent) > 0,
              signed: signed),
          onChanged: (_) {
            if (changed != null) {
              changed();
            } else {
              setState(() {});
            }
          },
          decoration: InputDecoration(
              labelText: title,
              errorText: _amountError(
                  context,
                  precision ?? _spec(code ?? currency).exponent,
                  signed,
                  c.text)));

  String _asDecimal(int minor, String code) => normalizeLedgerAmount(
      formatLedgerAmount(minor, _spec(code)).split(' ').first);

  String _computed(_SplitRow r) {
    final dest = r.currency ??
        (throw StateError(_tr(context, "ارز مقصد را انتخاب کنید")));
    final quote = ExchangeQuote(normalizeLedgerAmount(r.rate.text));
    final sourceSpec = _spec(currency), destSpec = _spec(dest);
    final known = r.rateMode == 'source'
        ? destSpec.parse(normalizeLedgerAmount(r.second.text))
        : sourceSpec.parse(normalizeLedgerAmount(r.amount.text));
    if (known <= 0) throw StateError(_tr(context, "مبلغ باید مثبت باشد"));
    final calculated = r.rateSourcePerDestination
        ? (r.rateMode == 'source'
            ? quote.sourceFor(known, sourceSpec, destSpec)
            : quote.destinationFor(known, sourceSpec, destSpec))
        : (r.rateMode == 'source'
            ? quote.destinationFor(known, destSpec, sourceSpec)
            : quote.sourceFor(known, destSpec, sourceSpec));
    if (calculated <= 0) {
      throw StateError(_tr(context, "مبلغ محاسبه‌شده باید مثبت باشد"));
    }
    return _asDecimal(calculated, r.rateMode == 'source' ? currency : dest);
  }

  Widget _computedPreview(_SplitRow r) {
    String value;
    try {
      final code = r.rateMode == 'source' ? currency : r.currency!;
      value = formatLedgerAmount(_spec(code).parse(_computed(r)), _spec(code));
    } catch (_) {
      value = '—';
    }
    return InputDecorator(
        decoration: InputDecoration(
            labelText: r.rateMode == 'source'
                ? _tr(context, "مبلغ کسرشده از مبدأ (محاسبه‌شده)")
                : _tr(context, "مبلغ دریافتی (محاسبه‌شده)")),
        child: Align(
            alignment: AlignmentDirectional.centerStart,
            child: Text(value, textDirection: TextDirection.ltr)));
  }

  Future<void> _submit() async {
    if (busy) return;
    try {
      if (account == null) {
        throw StateError(_tr(context, "حساب را انتخاب کنید"));
      }
      final args = <String, Object?>{
        'requestId': _submissionId,
        'account': account,
        'currency': currency,
        'date': date,
        'label': label.text,
        'category': category,
        'allocations': allocations,
      };
      String numText(TextEditingController c, String code,
          {bool signed = false, bool zero = false}) {
        final normalized = normalizeLedgerAmount(c.text);
        final n = _spec(code).parse(normalized);
        if (!signed && (n < 0 || (!zero && n == 0))) {
          throw StateError(_tr(context, "مبلغ مثبت وارد کنید"));
        }
        return normalized;
      }

      if (command == 'allocate') {
        final selected = allocations;
        if (selected == null || selected.isEmpty) {
          throw StateError(
              _tr(context, 'حداقل یک مبلغ از اعتبار را تخصیص دهید.'));
        }
        if (MinorUnits.sum(selected.values) > (_availableCredit ?? 0)) {
          throw StateError(
              _tr(context, 'مجموع تخصیص بیشتر از اعتبار موجود است.'));
        }
      } else if (!split ||
          (command == 'purchase' && amount.text.trim().isNotEmpty)) {
        args['amount'] = numText(amount, currency,
            signed: command == 'opening', zero: command == 'purchase');
      }
      if (split || command == 'creditReturn') {
        if ((split ? rows : rows.take(1)).any((r) => r.account == null)) {
          throw StateError(_tr(context, "همهٔ مقصدها را انتخاب کنید"));
        }
        if (command == 'transfer') {
          args['targets'] = [
            for (final r in rows)
              (account: r.account!, amount: numText(r.amount, currency))
          ];
        }
        if (command == 'exchange') {
          args['targets'] = [
            for (final r in rows)
              (
                account: r.account!,
                currency: r.currency ??
                    (throw StateError(_tr(context, "ارز مقصد را انتخاب کنید"))),
                source: r.rateMode == 'source'
                    ? _computed(r)
                    : numText(r.amount, currency),
                destination: r.rateMode == 'destination'
                    ? _computed(r)
                    : numText(r.second, r.currency!)
              )
          ];
        }
        if (command == 'purchase') {
          String asDecimal(int minor) => normalizeLedgerAmount(
              formatLedgerAmount(minor, _spec(currency)).split(' ').first);
          String chargeFor(_SplitRow r) {
            if (!r.percent) return numText(r.second, currency, zero: true);
            final cost =
                _spec(currency).parse(numText(r.amount, currency, zero: true));
            final basisPoints =
                MinorUnits.parse(normalizeLedgerAmount(r.second.text), 2);
            return asDecimal(PurchaseShare.percent(
                    counterparty: AccountPosition(r.account!, currency),
                    cost: cost,
                    basisPoints: basisPoints)
                .charge);
          }

          args['amount'] ??= asDecimal(MinorUnits.sum(rows.map((r) =>
              _spec(currency).parse(numText(r.amount, currency, zero: true)))));
          args['shares'] = [
            for (final r in rows)
              (
                account: r.account!,
                cost: numText(r.amount, currency, zero: true),
                charge: chargeFor(r)
              )
          ];
        }
        if (command == 'creditReturn') {
          args['counterparty'] = rows.first.account;
        }
      }
      if (command == 'exchange') {
        if (includeFee) {
          if (feeAccount == null || feeCurrency == null) {
            throw StateError(
                _tr(context, 'حساب و ارز پرداخت کارمزد را انتخاب کنید.'));
          }
          args['fee'] = (
            account: feeAccount!,
            currency: feeCurrency!,
            amount: numText(feeAmount, feeCurrency!)
          );
        }
        final fee =
            args['fee'] as ({int account, String currency, String amount})?;
        final targets = args['targets'] as List<
            ({
              int account,
              String currency,
              String source,
              String destination
            })>;
        final sourceName =
            widget.data.accounts.firstWhere((a) => a.id == account).name;
        final approved = await showDialog<bool>(
            context: context,
            builder: (_) => AlertDialog(
                  title: Text(_tr(context, "بررسی نهایی تبدیل ارز")),
                  content: SingleChildScrollView(
                      child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                        for (final target in targets) ...[
                          if (target.account == account)
                            Padding(
                                padding: const EdgeInsets.only(bottom: 6),
                                child: Text(
                                    _tr(context,
                                        "تبدیل مانده در همان حساب؛ دریافت بانکی یا نقدی ثبت نمی‌شود."),
                                    style: const TextStyle(
                                        fontWeight: FontWeight.bold))),
                          Text(
                              _tr(context, "از {0} کسر می‌شود:", [sourceName])),
                          Text(
                              formatLedgerAmount(
                                  _spec(currency).parse(target.source),
                                  _spec(currency)),
                              textDirection: TextDirection.ltr,
                              style:
                                  const TextStyle(fontWeight: FontWeight.bold)),
                          Text(_tr(context, "به {0} اضافه می‌شود:", [
                            widget.data.accounts
                                .firstWhere((a) => a.id == target.account)
                                .name
                          ])),
                          Text(
                              formatLedgerAmount(
                                  _spec(target.currency)
                                      .parse(target.destination),
                                  _spec(target.currency)),
                              textDirection: TextDirection.ltr,
                              style:
                                  const TextStyle(fontWeight: FontWeight.bold)),
                          const Divider(),
                        ],
                        if (fee != null) ...[
                          Text(_tr(
                              context, 'کارمزد جداگانه از {0} کسر می‌شود:', [
                            widget.data.accounts
                                .firstWhere((a) => a.id == fee.account)
                                .name
                          ])),
                          Text(
                              formatLedgerAmount(
                                  _spec(fee.currency).parse(fee.amount),
                                  _spec(fee.currency)),
                              textDirection: TextDirection.ltr,
                              style:
                                  const TextStyle(fontWeight: FontWeight.bold)),
                          const Divider(),
                        ],
                        Text(_tr(context,
                            "لطفاً هر دو مبلغ و ارز را قبل از ثبت بررسی کنید.")),
                      ])),
                  actions: [
                    TextButton(
                        onPressed: () => Navigator.pop(context, false),
                        child: Text(_tr(context, "بازگشت و اصلاح"))),
                    FilledButton(
                        onPressed: () => Navigator.pop(context, true),
                        child: Text(_tr(context, "تأیید تبدیل")))
                  ],
                ));
        if (approved != true || !mounted) return;
      }
      setState(() {
        busy = true;
        error = null;
      });
      await widget.repository.call<int>(command, args);
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) setState(() => error = e.toString());
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
      canPop: !busy,
      child: Scaffold(
          appBar: AppBar(title: Text(_tr(context, "ثبت تراکنش"))),
          body: ListView(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
              children: [
                Text(_tr(context, "نوع تراکنش"),
                    style: Theme.of(context).textTheme.titleMedium),
                const SizedBox(height: 10),
                Wrap(
                    alignment: WrapAlignment.start,
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final value in [
                        'income',
                        'expense',
                        'transfer',
                        'opening'
                      ])
                        ChoiceChip(
                            label: Text(_kindLabel(context, value)),
                            selected: command == value,
                            onSelected: (_) => _switch(value),
                            selectedColor: value == 'income'
                                ? CashLensTheme.positive
                                : value == 'expense'
                                    ? CashLensTheme.negative
                                    : null,
                            checkmarkColor: command == value &&
                                    const ['income', 'expense'].contains(value)
                                ? Colors.white
                                : null,
                            labelStyle: command == value &&
                                    const ['income', 'expense'].contains(value)
                                ? const TextStyle(
                                    color: Colors.white,
                                    fontWeight: FontWeight.w700)
                                : null),
                    ]),
                const SizedBox(height: 12),
                ListTileTheme.merge(
                    shape: _formTileShape,
                    child: ExpansionTile(
                        shape: _formTileShape,
                        collapsedShape: _formTileShape,
                        clipBehavior: Clip.antiAlias,
                        tilePadding: const EdgeInsets.symmetric(horizontal: 12),
                        childrenPadding: const EdgeInsets.fromLTRB(8, 4, 8, 12),
                        expandedAlignment: AlignmentDirectional.centerStart,
                        expandedCrossAxisAlignment: CrossAxisAlignment.start,
                        title: Text(_tr(context, "عملیات بیشتر")),
                        initiallyExpanded: !const [
                          'income',
                          'expense',
                          'transfer',
                          'opening'
                        ].contains(command),
                        children: [
                          SizedBox(
                              width: double.infinity,
                              child: Wrap(
                                  alignment: WrapAlignment.start,
                                  spacing: 8,
                                  runSpacing: 8,
                                  children: [
                                    for (final value in [
                                      'purchase',
                                      if (widget.data.currencies.length > 1)
                                        'exchange',
                                      'creditReturn',
                                      if (widget.data.accounts.any((a) =>
                                          a.kind == AccountKind.counterparty))
                                        'allocate',
                                    ])
                                      ChoiceChip(
                                          label: Text(value == 'purchase'
                                              ? _kindLabel(context, 'charge')
                                              : _kindLabel(context, value)),
                                          selected: command == value,
                                          onSelected: (_) => _switch(value)),
                                  ]))
                        ])),
                const SizedBox(height: 12),
                _accountPicker(account, _sources, (value) {
                  setState(() {
                    account = value;
                    allocations = null;
                    currency = widget.data.accounts
                            .where((a) => a.id == value)
                            .firstOrNull
                            ?.defaultCurrency ??
                        currency;
                    for (final r in rows) {
                      r.account = null;
                      r.currency = null;
                      r.rateMode = 'both';
                      r.rate.clear();
                    }
                  });
                  _checkAllocations();
                }, split ? _tr(context, "حساب مبدأ") : _tr(context, "حساب"),
                    ValueKey('source-$command-$account')),
                if (widget.data.currencies.length > 1) ...[
                  const SizedBox(height: 12),
                  _currencyPicker(currency, widget.data.currencies, (v) {
                    setState(() {
                      currency = v!;
                      allocations = null;
                      for (final r in rows) {
                        r.currency = null;
                        r.rateMode = 'both';
                        r.rate.clear();
                      }
                    });
                    _checkAllocations();
                  }, _tr(context, "ارز"),
                      ValueKey('source-currency-$currency')),
                ],
                if (command != 'allocate') ...[
                  const SizedBox(height: 12),
                  TextField(
                      controller: label,
                      decoration: InputDecoration(
                          labelText: _tr(context, "عنوان یا توضیح (اختیاری)"))),
                ],
                if (command != 'allocate' &&
                    (!split || command == 'purchase')) ...[
                  const SizedBox(height: 12),
                  _number(
                      amount,
                      command == 'purchase'
                          ? _tr(context, "کل برداشت (اختیاری)")
                          : _tr(context, "مبلغ"),
                      signed: command == 'opening'),
                ],
                if (command == 'opening')
                  Text(_tr(context,
                      "ماندهٔ اولیه درآمد نیست. برای طرف‌حساب، طلب مثبت و بدهی منفی است.")),
                if (command == 'exchange' &&
                    account != null &&
                    widget.data.accounts.any((a) =>
                        a.id == account &&
                        a.kind == AccountKind.counterparty)) ...[
                  const SizedBox(height: 12),
                  Card(
                      child: Padding(
                          padding: const EdgeInsets.all(12),
                          child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Text(_tr(context, "توافق نرخ بدون دریافت پول"),
                                    style: const TextStyle(
                                        fontWeight: FontWeight.bold)),
                                Text(_tr(context,
                                    "اگر نرخ قطعی شده ولی پرداخت هنوز انجام نشده، ارز ماندهٔ همان طرف‌حساب را تبدیل کنید. پرداخت‌های بعدی با انتقال ثبت می‌شوند.")),
                                if (rows.length == 1 &&
                                    rows.first.account != account)
                                  OutlinedButton(
                                      onPressed: () => setState(() {
                                            final r = rows.first;
                                            r.account = account;
                                            r.currency = widget
                                                        .data.defaultCurrency !=
                                                    currency
                                                ? widget.data.defaultCurrency
                                                : widget.data.currencies
                                                    .where((c) =>
                                                        c.code != currency)
                                                    .firstOrNull
                                                    ?.code;
                                            r.rateMode = r.currency == null
                                                ? 'both'
                                                : 'destination';
                                            r.rateSourcePerDestination = true;
                                            r.rate.clear();
                                          }),
                                      child: Text(_tr(context,
                                          "تبدیل مانده در همین حساب"))),
                              ]))),
                ],
                if (split || command == 'creditReturn') ...[
                  const SizedBox(height: 12),
                  for (var i = 0; i < (split ? rows.length : 1); i++)
                    Card(
                        child: Padding(
                            padding: const EdgeInsets.all(12),
                            child: Column(children: [
                              _accountPicker(
                                  rows[i].account,
                                  _targets,
                                  (v) => setState(() => rows[i].account = v),
                                  command == 'purchase' ||
                                          command == 'creditReturn'
                                      ? _tr(context, "طرف‌حساب")
                                      : _tr(context, "حساب مقصد"),
                                  ValueKey(
                                      'target-$command-$i-${rows[i].account}')),
                              if (command == 'exchange') ...[
                                const SizedBox(height: 12),
                                _currencyPicker(
                                    rows[i].currency,
                                    widget.data.currencies
                                        .where((c) => c.code != currency)
                                        .toList(),
                                    (v) => setState(() {
                                          rows[i].currency = v;
                                          rows[i].rateMode = 'both';
                                          rows[i].rate.clear();
                                        }),
                                    _tr(context, "ارز مقصد"),
                                    ValueKey(
                                        'destination-$i-${rows[i].currency}-$currency')),
                              ],
                              if (command == 'exchange') ...[
                                const SizedBox(height: 12),
                                if (rows[i].currency != null)
                                  DropdownButtonFormField<String>(
                                    isExpanded: true,
                                    key: ValueKey(
                                        'rate-mode-$i-${rows[i].currency}'),
                                    initialValue: rows[i].rateMode,
                                    decoration: InputDecoration(
                                        labelText: _tr(
                                            context, "روش وارد کردن مبالغ")),
                                    items: [
                                      DropdownMenuItem(
                                          value: 'both',
                                          child: Text(_tr(context,
                                              "وارد کردن هر دو مبلغ"))),
                                      DropdownMenuItem(
                                          value: 'source',
                                          child: Text(_tr(
                                              context, "مبلغ دریافتی + نرخ"))),
                                      DropdownMenuItem(
                                          value: 'destination',
                                          child: Text(
                                              _tr(context, "مبلغ مبدأ + نرخ"))),
                                    ],
                                    onChanged: (v) =>
                                        setState(() => rows[i].rateMode = v!),
                                  ),
                                if (rows[i].rateMode != 'both' &&
                                    rows[i].currency != null) ...[
                                  const SizedBox(height: 12),
                                  DropdownButtonFormField<bool>(
                                    isExpanded: true,
                                    initialValue:
                                        rows[i].rateSourcePerDestination,
                                    decoration: InputDecoration(
                                        labelText: _tr(context,
                                            "قیمت یک واحد از کدام ارز؟")),
                                    items: [
                                      DropdownMenuItem(
                                          value: true,
                                          child: Text(_tr(
                                              context, "۱ {0} = چند {1}؟", [
                                            _spec(rows[i].currency!).name,
                                            _spec(currency).name
                                          ]))),
                                      DropdownMenuItem(
                                          value: false,
                                          child: Text(_tr(
                                              context, "۱ {0} = چند {1}؟", [
                                            _spec(currency).name,
                                            _spec(rows[i].currency!).name
                                          ]))),
                                    ],
                                    onChanged: (v) => setState(() {
                                      rows[i].rateSourcePerDestination = v!;
                                      rows[i].rate.clear();
                                    }),
                                  ),
                                  const SizedBox(height: 12),
                                  _number(
                                      rows[i].rate, _tr(context, "نرخ توافقی"),
                                      precision: 12,
                                      changed: () => setState(() {})),
                                  const SizedBox(height: 6),
                                  Text(
                                      rows[i].rateSourcePerDestination
                                          ? '1 ${rows[i].currency!} = ${rows[i].rate.text.isEmpty ? '…' : rows[i].rate.text} $currency'
                                          : '1 $currency = ${rows[i].rate.text.isEmpty ? '…' : rows[i].rate.text} ${rows[i].currency!}',
                                      textDirection: TextDirection.ltr,
                                      textAlign: TextAlign.center,
                                      style: Theme.of(context)
                                          .textTheme
                                          .titleMedium
                                          ?.copyWith(
                                              fontWeight: FontWeight.bold)),
                                ],
                                const SizedBox(height: 12),
                                if (rows[i].rateMode == 'source')
                                  _computedPreview(rows[i])
                                else
                                  _number(
                                      rows[i].amount,
                                      _tr(context, "مبلغ کسرشده از مبدأ ({0})",
                                          [_spec(currency).name]),
                                      changed: () => setState(() {})),
                                const SizedBox(height: 12),
                                if (rows[i].rateMode == 'destination')
                                  _computedPreview(rows[i])
                                else
                                  _number(
                                      rows[i].second,
                                      _tr(context, "مبلغ دریافتی مقصد{0}", [
                                        rows[i].currency == null
                                            ? ''
                                            : ' (${_spec(rows[i].currency!).name})'
                                      ]),
                                      code: rows[i].currency,
                                      changed: () => setState(() {})),
                              ] else if (split) ...[
                                const SizedBox(height: 12),
                                _number(
                                    rows[i].amount,
                                    command == 'purchase'
                                        ? _tr(context, "بهای خرید")
                                        : _tr(context, "مبلغ انتقال")),
                                if (command == 'purchase') ...[
                                  const SizedBox(height: 8),
                                  _roundedFormTile(SwitchListTile(
                                      shape: _formTileShape,
                                      contentPadding:
                                          const EdgeInsets.symmetric(
                                              horizontal: 8),
                                      value: rows[i].percent,
                                      onChanged: (v) => setState(() {
                                            rows[i].percent = v;
                                            rows[i].second.clear();
                                          }),
                                      title: Text(
                                          _tr(context, "محاسبه با درصد سود")))),
                                  const SizedBox(height: 12),
                                  _number(
                                      rows[i].second,
                                      rows[i].percent
                                          ? _tr(context, "درصد سود")
                                          : _tr(context, "قیمت فروش (با سود)"),
                                      precision: rows[i].percent ? 2 : null,
                                      signed: rows[i].percent),
                                ],
                              ],
                              if (split && rows.length > 1) ...[
                                const SizedBox(height: 12),
                                TextButton.icon(
                                    onPressed: () => setState(
                                        () => rows.removeAt(i).dispose()),
                                    icon:
                                        const Icon(Icons.remove_circle_outline),
                                    label: Text(command == 'purchase'
                                        ? _tr(context, "حذف سهم")
                                        : _tr(context, "حذف مقصد"))),
                              ],
                            ]))),
                  if (split)
                    OutlinedButton.icon(
                        onPressed: () => setState(() => rows.add(_SplitRow())),
                        icon: const Icon(Icons.add),
                        label: Text(command == 'purchase'
                            ? _tr(context, "افزودن طرف‌حساب")
                            : _tr(context, "افزودن مقصد دیگر"))),
                ],
                if (command == 'exchange' && _ownedAccounts.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  Card(
                      child: Padding(
                          padding: const EdgeInsets.all(12),
                          child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                _roundedFormTile(SwitchListTile(
                                  shape: _formTileShape,
                                  contentPadding:
                                      const EdgeInsets.symmetric(horizontal: 8),
                                  title: Text(_tr(
                                      context, 'کارمزد تبدیل ارز (اختیاری)')),
                                  value: includeFee,
                                  onChanged: busy ? null : _toggleFee,
                                )),
                                if (includeFee) ...[
                                  const SizedBox(height: 8),
                                  Text(_tr(context,
                                      'فقط کارمزدی را ثبت کنید که جداگانه پرداخت شده است؛ از مبالغ تبدیل کم نمی‌شود.')),
                                  const SizedBox(height: 12),
                                  _accountPicker(feeAccount, _ownedAccounts,
                                      (v) {
                                    setState(() {
                                      feeAccount = v;
                                      feeCurrency = _ownedAccounts
                                              .where((a) => a.id == v)
                                              .firstOrNull
                                              ?.defaultCurrency ??
                                          currency;
                                      feeAmount.clear();
                                    });
                                  }, _tr(context, 'حساب پرداخت کارمزد'),
                                      ValueKey('fee-account-$feeAccount')),
                                  const SizedBox(height: 12),
                                  _currencyPicker(
                                      feeCurrency, widget.data.currencies, (v) {
                                    setState(() {
                                      feeCurrency = v;
                                      feeAmount.clear();
                                    });
                                  }, _tr(context, 'ارز کارمزد'),
                                      ValueKey('fee-currency-$feeCurrency')),
                                  const SizedBox(height: 12),
                                  _number(
                                      feeAmount, _tr(context, 'مبلغ کارمزد'),
                                      code: feeCurrency ?? currency),
                                ],
                              ]))),
                ],
                if (command == 'allocate') ...[
                  const SizedBox(height: 12),
                  Text(_tr(context,
                      'اعتبار موجود طرف‌حساب را به خریدها تخصیص دهید؛ هیچ پول تازه‌ای جابه‌جا نمی‌شود.')),
                  const SizedBox(height: 8),
                  if (_availableCredit != null)
                    Text(_tr(context, 'اعتبار قابل تخصیص: {0}', [
                      formatLedgerAmount(_availableCredit!, _spec(currency))
                    ])),
                  if (_availableCredit != null &&
                      (!_hasOpenPurchases || _availableCredit! <= 0))
                    Text(_tr(context,
                        'اعتبار قابل تخصیص یا خرید تسویه‌نشده‌ای وجود ندارد.')),
                  if (allocations != null && allocations!.isNotEmpty)
                    Text(_tr(context, 'مجموع اعتبار انتخاب‌شده: {0}', [
                      formatLedgerAmount(
                          MinorUnits.sum(allocations!.values), _spec(currency))
                    ])),
                ],
                if (_canAllocate &&
                    _hasOpenPurchases &&
                    (command != 'allocate' || (_availableCredit ?? 0) > 0)) ...[
                  OutlinedButton.icon(
                      onPressed: busy ? null : _manualAllocation,
                      icon: const Icon(Icons.checklist),
                      label: Text(allocations == null
                          ? (command == 'allocate'
                              ? _tr(context, 'انتخاب خریدهای قابل تسویه')
                              : _tr(context,
                                  "انتخاب خریدهای قابل تسویه (اختیاری)"))
                          : _tr(context, "خریدهای انتخاب‌شده: {0}",
                              [allocations!.length]))),
                  if (allocations != null && command != 'allocate')
                    TextButton(
                        onPressed: () => setState(() => allocations = null),
                        child: Text(
                            _tr(context, "تسویهٔ خودکار از قدیمی‌ترین خرید"))),
                ],
                if (widget.data.categories.isNotEmpty &&
                    const ['income', 'expense', 'purchase', 'exchange']
                        .contains(command)) ...[
                  const SizedBox(height: 12),
                  DropdownButtonFormField<int>(
                      isExpanded: true,
                      initialValue: category,
                      decoration: InputDecoration(
                          labelText: _tr(context, "دسته‌بندی (اختیاری)")),
                      items: [
                        DropdownMenuItem(
                            value: null,
                            child: Text(_tr(context, "بدون دسته‌بندی"))),
                        for (final c in widget.data.categories)
                          DropdownMenuItem(
                              value: c.id,
                              child:
                                  Text(c.name, overflow: TextOverflow.ellipsis))
                      ],
                      onChanged: (v) => setState(() => category = v)),
                ],
                const SizedBox(height: 12),
                ListTile(
                    title: Text(_tr(context, "تاریخ تراکنش")),
                    subtitle: Text(_date(context, date, time: false)),
                    trailing: const Icon(Icons.calendar_month),
                    onTap: busy
                        ? null
                        : () async {
                            final selected = await showDatePicker(
                                context: context,
                                initialDate: date,
                                firstDate: DateTime(1900),
                                lastDate: DateTime.now());
                            if (selected != null && mounted) {
                              setState(
                                  () => date = _changeDate(date, selected));
                            }
                          }),
                _timeTile(context, date, (time) => setState(() => date = time),
                    enabled: !busy),
                if (error != null)
                  Text(error!,
                      style: TextStyle(
                          color: Theme.of(context).colorScheme.error)),
                if (busy) const LinearProgressIndicator(),
                const SizedBox(height: 12),
                FilledButton(
                    onPressed: busy ||
                            (command == 'allocate' &&
                                (allocations == null ||
                                    allocations!.isEmpty ||
                                    (_availableCredit ?? 0) <= 0))
                        ? null
                        : _submit,
                    child: Text(_tr(context, "ثبت"))),
              ])));
}

class _DetailScreen extends StatefulWidget {
  const _DetailScreen(
      {required this.data,
      required this.repository,
      required this.currency,
      required this.details,
      this.readOnly = false});
  final bool readOnly;
  final LedgerSnapshot data;
  final WorkspaceRepository repository;
  final String currency;
  final OperationDetails details;
  @override
  State<_DetailScreen> createState() => _DetailScreenState();
}

class _DetailScreenState extends State<_DetailScreen> {
  bool busy = false;
  final String _actionId = _requestId();
  String? error;
  String _name(int? id) =>
      [...widget.data.accounts, ...widget.data.archivedAccounts]
          .where((a) => a.id == id)
          .firstOrNull
          ?.name ??
      _tr(context, "حساب #{0}", [id]);
  CurrencySpec _spec(String c) =>
      widget.data.currencies.firstWhere((x) => x.code == c);
  Future<void> _act(
      String command, Map<String, Object?> args, String explanation) async {
    final confirm = await showDialog<bool>(
        context: context,
        builder: (_) => AlertDialog(
                title: Text(_tr(context, "تأیید عملیات")),
                content: Text(explanation),
                actions: [
                  TextButton(
                      onPressed: () => Navigator.pop(context, false),
                      child: Text(_tr(context, "انصراف"))),
                  FilledButton(
                      onPressed: () => Navigator.pop(context, true),
                      child: Text(_tr(context, "تأیید"))),
                ]));
    if (confirm != true || !mounted) return;
    setState(() => busy = true);
    try {
      await widget.repository.call<int>(
          command, {...args, 'requestId': _actionId, 'date': DateTime.now()});
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) {
        setState(() => error = e is StateError &&
                e.message ==
                    'A cancellation superseded this allocation or credit'
            ? _tr(context,
                'این تخصیص یا اعتبار پس از لغو خرید تغییر کرده است و اصلاح مستقیم آن مجاز نیست.')
            : e.toString());
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _editMetadata() async {
    final result = await showDialog<({String title, String description})>(
        context: context,
        builder: (_) => _OperationMetadataDialog(details: widget.details));
    if (result == null || !mounted) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await widget.repository.call<void>('editOperationMetadata', {
        'operation': widget.details.id,
        'title': result.title,
        'description': result.description,
      });
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) setState(() => error = e.toString());
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _partialCancel(ObligationStatus charge) async {
    final result = await showDialog<Map<String, Object?>>(
        context: context,
        builder: (_) => _PartialCancelDialog(
            charge: charge, currency: _spec(charge.currency)));
    if (result != null && mounted) {
      await _act(
          'partialCancel',
          {...result, 'obligation': charge.id},
          _tr(
              context,
              'تنها بخش انتخاب‌شده از سهم {0} لغو می‌شود؛ بازگشت پول واقعی جدا ثبت می‌شود.',
              [_name(charge.beneficiary)]));
    }
  }

  Future<void> _refund(ObligationStatus charge) async {
    final result = await showDialog<Map<String, Object?>>(
        context: context,
        builder: (_) => _RefundDialog(
            data: widget.data,
            currency: charge.currency,
            maxRefund: charge.refundableCost));
    if (result != null && mounted) {
      await _act('refund', {...result, 'obligation': charge.id},
          _tr(context, "مبلغی که واقعاً از فروشگاه برگشته ثبت شود؟"));
    }
  }

  @override
  Widget build(BuildContext context) {
    final d = widget.details;
    return PopScope(
        canPop: !busy,
        child: Scaffold(
            appBar: AppBar(
                title: Text(_displayLabel(context, d.kind, d.label)),
                actions: [
                  if (!widget.readOnly)
                    IconButton(
                        tooltip: _tr(context, 'ویرایش عنوان و توضیح'),
                        icon: const Icon(Icons.edit_outlined),
                        onPressed: busy ? null : _editMetadata),
                ]),
            body: ListView(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
                children: [
                  Text(_kindLabel(context, d.kind)),
                  Text(_tr(context, "شناسه: {0}", [d.id])),
                  if (d.description.isNotEmpty)
                    ListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(_tr(context, 'توضیح')),
                        subtitle: SelectableText(d.description)),
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(_tr(context, 'تاریخ و ساعت تراکنش')),
                    subtitle: Text(_date(context, d.date)),
                    leading: const Icon(Icons.schedule),
                  ),
                  if (d.reversedBy != null)
                    Text(_tr(context, "این ثبت اصلاح شده است")),
                  for (final p in d.postings.where((p) => p.account != null))
                    Card(
                        child: Padding(
                            padding: const EdgeInsets.all(12),
                            child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  Text(_name(p.account)),
                                  _amountLine(
                                      context,
                                      _tr(context, "مبلغ گردش"),
                                      formatLedgerAmount(
                                          p.amount, _spec(p.currency)),
                                      color: _balanceColor(context, p.amount),
                                      strong: true),
                                ]))),
                  for (final e in d.exchanges)
                    Card(
                        child: Padding(
                            padding: const EdgeInsets.all(12),
                            child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  Text(_tr(context, "نرخ تاریخی تبدیل"),
                                      style: Theme.of(context)
                                          .textTheme
                                          .titleMedium),
                                  Text(
                                      '${e.source.currency} → ${e.destination.currency}',
                                      textDirection: TextDirection.ltr),
                                  SelectableText(e.rate.fraction,
                                      textDirection: TextDirection.ltr),
                                ]))),
                  for (final fee
                      in d.postings.where((p) => p.internalRole == 'fxFee'))
                    Card(
                        child: Padding(
                            padding: const EdgeInsets.all(12),
                            child: Text(_tr(context, 'کارمزد تبدیل ارز: {0}', [
                              formatLedgerAmount(
                                  fee.amount, _spec(fee.currency))
                            ])))),
                  if (d.allocations.isNotEmpty)
                    Card(
                        child: ListTileTheme.merge(
                            shape: _formTileShape,
                            child: ExpansionTile(
                              shape: _formTileShape,
                              collapsedShape: _formTileShape,
                              clipBehavior: Clip.antiAlias,
                              title: Text(_tr(context, 'جزئیات تخصیص اعتبار')),
                              initiallyExpanded: d.kind == 'allocate',
                              childrenPadding: const EdgeInsets.all(12),
                              children: [
                                for (final a in d.allocations) ...[
                                  Text(_tr(
                                      context,
                                      'تخصیص #{0} • {1}\nخرید #{2} / سهم #{3}\nاعتبار #{4} • مبلغ {5}\nسود قطعی {6}',
                                      [
                                        a.operation,
                                        _name(a.beneficiary),
                                        a.chargeOperation,
                                        a.obligation,
                                        a.creditOperation,
                                        formatLedgerAmount(
                                            a.amount, _spec(a.currency)),
                                        formatLedgerAmount(a.realizedMargin,
                                            _spec(a.currency)),
                                      ])),
                                  if (a.reversedBy != null)
                                    Text(_tr(
                                        context,
                                        'تخصیص در رویداد #{0} آزاد شده است.',
                                        [a.reversedBy])),
                                  const Divider(),
                                ],
                              ],
                            ))),
                  for (final charge in d.charges)
                    Card(
                        child: Padding(
                            padding: const EdgeInsets.all(12),
                            child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  Text(
                                      _tr(context, "{0} • سهم #{1}", [
                                        _name(charge.beneficiary),
                                        charge.id
                                      ]),
                                      style: Theme.of(context)
                                          .textTheme
                                          .titleMedium),
                                  const SizedBox(height: 8),
                                  Text(_tr(
                                      context,
                                      "هزینه: {0}\nقیمت فروش: {1}\nطلب باز: {2}",
                                      [
                                        formatLedgerAmount(charge.cost,
                                            _spec(charge.currency)),
                                        formatLedgerAmount(charge.charge,
                                            _spec(charge.currency)),
                                        formatLedgerAmount(charge.outstanding,
                                            _spec(charge.currency))
                                      ])),
                                  if (d.cancellation case final event?
                                      when event.obligation == charge.id) ...[
                                    const SizedBox(height: 8),
                                    _amountLine(
                                      context,
                                      _tr(context, 'بهای خرید لغوشده'),
                                      formatLedgerAmount(
                                          event.cost, _spec(charge.currency)),
                                      strong: true,
                                    ),
                                    _amountLine(
                                      context,
                                      _tr(context, 'مبلغ فروش لغوشده'),
                                      formatLedgerAmount(
                                          event.charge, _spec(charge.currency)),
                                    ),
                                  ],
                                  if (charge.cancelledCost > 0 ||
                                      charge.cancelledCharge > 0) ...[
                                    const SizedBox(height: 8),
                                    Text(_tr(
                                        context,
                                        'بهای خرید باقیمانده: {0}\nمبلغ فروش باقیمانده: {1}\nماندهٔ قابل بازپرداخت فروشگاه: {2}',
                                        [
                                          formatLedgerAmount(
                                              charge.remainingCost,
                                              _spec(charge.currency)),
                                          formatLedgerAmount(
                                              charge.remainingCharge,
                                              _spec(charge.currency)),
                                          formatLedgerAmount(
                                              charge.refundableCost,
                                              _spec(charge.currency)),
                                        ])),
                                  ],
                                  const SizedBox(height: 8),
                                  if (!widget.readOnly &&
                                      !charge.cancelled &&
                                      !charge.corrected)
                                    OutlinedButton(
                                        onPressed: busy
                                            ? null
                                            : () => _act(
                                                'cancel',
                                                {'obligation': charge.id},
                                                _tr(
                                                    context,
                                                    "تعهد و سود سهم {0} لغو می‌شود؛ پول واقعی خودکار برنمی‌گردد.",
                                                    [
                                                      _name(charge.beneficiary)
                                                    ])),
                                        child: Text(_tr(context, "لغو سهم"),
                                            textAlign: TextAlign.center)),
                                  if (!widget.readOnly &&
                                      !charge.cancelled &&
                                      !charge.corrected)
                                    OutlinedButton(
                                        onPressed: busy
                                            ? null
                                            : () => _partialCancel(charge),
                                        child: Text(
                                            _tr(context, 'لغو بخشی از سهم'),
                                            textAlign: TextAlign.center)),
                                  if (!widget.readOnly &&
                                      charge.refundableCost > 0)
                                    OutlinedButton(
                                        onPressed:
                                            busy ? null : () => _refund(charge),
                                        child: Text(
                                            _tr(context,
                                                "ثبت برگشت واقعی فروشگاه"),
                                            textAlign: TextAlign.center)),
                                ]))),
                  if (error != null) Text(error!),
                  if (busy) const LinearProgressIndicator(),
                  if (!widget.readOnly &&
                      d.reversedBy == null &&
                      d.reverses == null &&
                      const [
                        'opening',
                        'income',
                        'expense',
                        'transfer',
                        'exchange',
                        'charge',
                        'allocate',
                        'merchantRefund',
                        'returnCredit'
                      ].contains(d.kind))
                    OutlinedButton(
                        onPressed: busy
                            ? null
                            : () => _act(
                                'reverse',
                                {'operation': d.id},
                                _tr(context,
                                    "این کار ثبت اشتباه را با یک گردش اصلاحی معکوس می‌کند؛ لغو واقعی خرید نیست.")),
                        child: Text(_tr(context, "اصلاح ثبت اشتباه"))),
                ])));
  }
}

class _OperationMetadataDialog extends StatefulWidget {
  const _OperationMetadataDialog({required this.details});
  final OperationDetails details;
  @override
  State<_OperationMetadataDialog> createState() =>
      _OperationMetadataDialogState();
}

class _OperationMetadataDialogState extends State<_OperationMetadataDialog> {
  late final title = TextEditingController(text: widget.details.label);
  late final description =
      TextEditingController(text: widget.details.description);

  @override
  void dispose() {
    title.dispose();
    description.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
          scrollable: true,
          title: Text(_tr(context, 'ویرایش عنوان و توضیح')),
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            TextField(
                key: const ValueKey('metadata-title'),
                controller: title,
                decoration: InputDecoration(labelText: _tr(context, 'عنوان'))),
            const SizedBox(height: 12),
            TextField(
                key: const ValueKey('metadata-description'),
                controller: description,
                maxLines: 4,
                decoration: InputDecoration(labelText: _tr(context, 'توضیح'))),
          ]),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(context),
                child: Text(_tr(context, 'انصراف'))),
            FilledButton(
                onPressed: () => Navigator.pop(context,
                    (title: title.text, description: description.text)),
                child: Text(_tr(context, 'ثبت'))),
          ]);
}

class _PartialCancelDialog extends StatefulWidget {
  const _PartialCancelDialog({required this.charge, required this.currency});
  final ObligationStatus charge;
  final CurrencySpec currency;
  @override
  State<_PartialCancelDialog> createState() => _PartialCancelDialogState();
}

class _PartialCancelDialogState extends State<_PartialCancelDialog> {
  final cost = TextEditingController();
  final charge = TextEditingController();
  String? error;
  @override
  void dispose() {
    cost.dispose();
    charge.dispose();
    super.dispose();
  }

  void _submit() {
    try {
      String value(TextEditingController field) =>
          field.text.trim().isEmpty ? '0' : normalizeLedgerAmount(field.text);
      final costText = value(cost), chargeText = value(charge);
      final c = widget.currency.parse(costText),
          q = widget.currency.parse(chargeText);
      if (c < 0 ||
          q < 0 ||
          c > widget.charge.remainingCost ||
          q > widget.charge.remainingCharge ||
          (c == 0 && q == 0)) {
        throw StateError(_tr(context,
            'مبلغ لغو باید در محدودهٔ باقی‌مانده باشد و هر دو مقدار نمی‌توانند صفر باشند.'));
      }
      Navigator.pop(context, <String, Object?>{
        'currency': widget.currency.code,
        'cost': costText,
        'charge': chargeText,
      });
    } catch (e) {
      setState(() => error = e.toString());
    }
  }

  Widget _field(TextEditingController field, String title, int max) =>
      TextField(
          controller: field,
          textDirection: TextDirection.ltr,
          inputFormatters: [
            LedgerAmountFormatter(
                precision: widget.currency.exponent,
                decimalComma: _decimalComma(context))
          ],
          keyboardType: TextInputType.numberWithOptions(
              decimal: widget.currency.exponent > 0),
          onChanged: (_) => setState(() => error = null),
          decoration: InputDecoration(
            labelText: _tr(context, title),
            helperText: _tr(context, 'حداکثر: {0}',
                [formatLedgerAmount(max, widget.currency)]),
            errorText: _amountError(
                context, widget.currency.exponent, false, field.text),
          ));

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: Text(_tr(context, 'لغو بخشی از سهم')),
        content: SingleChildScrollView(
            child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(_tr(context,
                'بخش لغوشدهٔ بهای خرید و مبلغ فروش را وارد کنید؛ مبلغی از بانک جابه‌جا نمی‌شود.')),
            const SizedBox(height: 12),
            _field(cost, 'بهای خرید لغوشده', widget.charge.remainingCost),
            const SizedBox(height: 12),
            _field(charge, 'مبلغ فروش لغوشده', widget.charge.remainingCharge),
            if (error != null)
              Text(error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error)),
          ],
        )),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: Text(_tr(context, 'انصراف'))),
          FilledButton(onPressed: _submit, child: Text(_tr(context, 'تأیید'))),
        ],
      );
}

class _RefundDialog extends StatefulWidget {
  const _RefundDialog(
      {required this.data, required this.currency, required this.maxRefund});
  final LedgerSnapshot data;
  final String currency;
  final int maxRefund;
  @override
  State<_RefundDialog> createState() => _RefundDialogState();
}

class _RefundDialogState extends State<_RefundDialog> {
  int? account;
  final amount = TextEditingController();
  String? error;
  CurrencySpec get _spec =>
      widget.data.currencies.firstWhere((c) => c.code == widget.currency);

  void _submit() {
    try {
      final value = normalizeLedgerAmount(amount.text);
      final n = _spec.parse(value);
      if (n <= 0 || n > widget.maxRefund) {
        throw StateError(_tr(context,
            'مبلغ بازپرداخت باید مثبت و حداکثر برابر ماندهٔ قابل بازپرداخت باشد.'));
      }
      Navigator.pop(context, <String, Object?>{
        'account': account,
        'currency': widget.currency,
        'amount': value,
      });
    } catch (e) {
      setState(() => error = e.toString());
    }
  }

  @override
  void dispose() {
    amount.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
          title: Text(_tr(context, "عودت وجه فروشگاه")),
          content: SingleChildScrollView(
              child: Column(mainAxisSize: MainAxisSize.min, children: [
            Text(_tr(context, 'ماندهٔ قابل بازپرداخت: {0}',
                [formatLedgerAmount(widget.maxRefund, _spec)])),
            const SizedBox(height: 12),
            DropdownButtonFormField<int>(
                isExpanded: true,
                initialValue: account,
                decoration:
                    InputDecoration(labelText: _tr(context, "حساب دریافت")),
                items: [
                  for (final a in widget.data.accounts
                      .where((a) => a.kind == AccountKind.owned))
                    DropdownMenuItem(
                        value: a.id,
                        child: Text(a.name, overflow: TextOverflow.ellipsis))
                ],
                onChanged: (v) => setState(() => account = v)),
            const SizedBox(height: 12),
            TextField(
                controller: amount,
                textDirection: TextDirection.ltr,
                inputFormatters: [
                  LedgerAmountFormatter(
                      decimalComma: _decimalComma(context),
                      precision: widget.data.currencies
                          .firstWhere((c) => c.code == widget.currency)
                          .exponent)
                ],
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                onChanged: (_) => setState(() => error = null),
                decoration: InputDecoration(
                    labelText: _tr(context, "مبلغ واقعی"),
                    errorText: _amountError(
                        context, _spec.exponent, false, amount.text))),
            if (error != null)
              Text(error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error)),
          ])),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(context),
                child: Text(_tr(context, "انصراف"))),
            FilledButton(
                onPressed:
                    account != null && amount.text.isNotEmpty ? _submit : null,
                child: Text(_tr(context, "ثبت")))
          ]);
}

class _AllocationDialog extends StatefulWidget {
  const _AllocationDialog(
      {required this.obligations,
      required this.currency,
      this.maxTotal,
      this.initial});
  final List<ObligationStatus> obligations;
  final CurrencySpec currency;
  final int? maxTotal;
  final Map<int, int>? initial;
  @override
  State<_AllocationDialog> createState() => _AllocationDialogState();
}

class _AllocationDialogState extends State<_AllocationDialog> {
  late final fields = {
    for (final o in widget.obligations)
      o.id: TextEditingController(
          text: widget.initial?[o.id] == null
              ? ''
              : formatLedgerAmount(widget.initial![o.id]!, widget.currency)
                  .split(' ')
                  .first)
  };
  String? error;
  @override
  void dispose() {
    for (final v in fields.values) {
      v.dispose();
    }
    super.dispose();
  }

  void _submit() {
    try {
      final result = <int, int>{};
      for (final o in widget.obligations) {
        final value = fields[o.id]!.text;
        if (value.trim().isEmpty) continue;
        final amount = widget.currency.parse(normalizeLedgerAmount(value));
        if (amount < 0 || amount > o.outstanding) {
          throw StateError(_tr(context, "مبلغ تخصیص بیشتر از طلب یا منفی است"));
        }
        if (amount > 0) result[o.id] = amount;
      }
      if (widget.maxTotal != null) {
        if (result.isEmpty) {
          throw StateError(
              _tr(context, 'حداقل یک مبلغ از اعتبار را تخصیص دهید.'));
        }
        if (MinorUnits.sum(result.values) > widget.maxTotal!) {
          throw StateError(
              _tr(context, 'مجموع تخصیص بیشتر از اعتبار موجود است.'));
        }
      }
      Navigator.pop(context, result);
    } catch (e) {
      setState(() => error = e.toString());
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
          title: Text(_tr(context,
              widget.maxTotal != null ? 'تخصیص اعتبار' : "تخصیص پرداخت")),
          insetPadding:
              const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
          content: SizedBox(
              width: 440,
              child: SingleChildScrollView(
                  child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                    Text(_tr(context,
                        "مبلغ هر سهم را مشخص کنید. باقی‌مانده در اعتبار طرف‌حساب می‌ماند.")),
                    if (widget.maxTotal != null)
                      Text(_tr(context, 'اعتبار قابل تخصیص: {0}', [
                        formatLedgerAmount(widget.maxTotal!, widget.currency)
                      ])),
                    for (final o in widget.obligations) ...[
                      const SizedBox(height: 12),
                      Card(
                        margin: EdgeInsets.zero,
                        child: Padding(
                            padding: const EdgeInsets.all(12),
                            child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  Text(
                                      o.purchaseLabel.trim().isEmpty
                                          ? _tr(context, 'خرید بدون عنوان')
                                          : o.purchaseLabel,
                                      style: Theme.of(context)
                                          .textTheme
                                          .titleMedium),
                                  const SizedBox(height: 4),
                                  Text(
                                      _tr(context, 'خرید #{0} / سهم #{1}',
                                          [o.operation, o.id]),
                                      style: Theme.of(context)
                                          .textTheme
                                          .bodySmall),
                                  Text(_date(context, o.purchaseDate),
                                      style: Theme.of(context)
                                          .textTheme
                                          .bodySmall),
                                  if (o.cancelledCost > 0 ||
                                      o.cancelledCharge > 0) ...[
                                    const SizedBox(height: 8),
                                    Text(
                                        _tr(context,
                                            'مبالغ پس از لغو بخشی از سهم'),
                                        style: Theme.of(context)
                                            .textTheme
                                            .bodySmall),
                                  ],
                                  const SizedBox(height: 8),
                                  _amountLine(
                                      context,
                                      _tr(context, 'بهای خرید'),
                                      formatLedgerAmount(
                                          o.remainingCost, widget.currency)),
                                  _amountLine(
                                      context,
                                      _tr(context, 'قیمت فروش (با سود)'),
                                      formatLedgerAmount(
                                          o.remainingCharge, widget.currency)),
                                  _amountLine(
                                      context,
                                      _tr(context, 'مبلغ تسویه‌شده'),
                                      formatLedgerAmount(
                                          o.paid, widget.currency)),
                                  _amountLine(
                                      context,
                                      _tr(context, 'ماندهٔ قابل تسویه'),
                                      formatLedgerAmount(
                                          o.outstanding, widget.currency),
                                      strong: true),
                                  const SizedBox(height: 12),
                                  TextField(
                                      key:
                                          ValueKey('allocation-amount-${o.id}'),
                                      controller: fields[o.id],
                                      textDirection: TextDirection.ltr,
                                      inputFormatters: [
                                        LedgerAmountFormatter(
                                            decimalComma:
                                                _decimalComma(context),
                                            precision: widget.currency.exponent)
                                      ],
                                      keyboardType:
                                          TextInputType.numberWithOptions(
                                              decimal:
                                                  widget.currency.exponent > 0),
                                      onChanged: (_) =>
                                          setState(() => error = null),
                                      decoration: InputDecoration(
                                          labelText: _tr(context, 'مبلغ تخصیص'),
                                          errorText: _amountError(
                                              context,
                                              widget.currency.exponent,
                                              false,
                                              fields[o.id]!.text))),
                                ])),
                      ),
                    ],
                    if (widget.obligations.isEmpty)
                      Text(_tr(context, "طلب خرید بازی وجود ندارد.")),
                    if (error != null) ...[
                      const SizedBox(height: 12),
                      Text(error!,
                          style: TextStyle(
                              color: Theme.of(context).colorScheme.error)),
                    ],
                  ]))),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(context),
                child: Text(_tr(context, "انصراف"))),
            FilledButton(
                onPressed: _submit, child: Text(_tr(context, "تأیید تخصیص")))
          ]);
}
