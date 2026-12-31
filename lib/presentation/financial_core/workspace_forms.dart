part of 'workspace_app.dart';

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
          title: const Text('تعریف ارز'),
          content: SingleChildScrollView(
              child: Column(mainAxisSize: MainAxisSize.min, children: [
            TextField(
                controller: code,
                decoration:
                    const InputDecoration(labelText: 'کد ارز (مثلاً TRY)')),
            const SizedBox(height: 8),
            TextField(
                controller: name,
                decoration: const InputDecoration(labelText: 'نام ارز')),
            const SizedBox(height: 8),
            TextField(
                controller: precision,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                    labelText: 'تعداد ارقام اعشار (۰ تا ۸)')),
            if (error != null) Text(error!),
          ])),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('انصراف')),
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
                child: const Text('تأیید')),
          ]);
}

class _NameDialog extends StatefulWidget {
  const _NameDialog({required this.title});
  final String title;
  @override
  State<_NameDialog> createState() => _NameDialogState();
}

class _NameDialogState extends State<_NameDialog> {
  final controller = TextEditingController();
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
              decoration: const InputDecoration(labelText: 'نام')),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('انصراف')),
            FilledButton(
                onPressed: controller.text.trim().isEmpty
                    ? null
                    : () => Navigator.pop(context, controller.text.trim()),
                child: const Text('ثبت'))
          ]);
}

class _AccountDialog extends StatefulWidget {
  const _AccountDialog({required this.data});
  final LedgerSnapshot data;
  @override
  State<_AccountDialog> createState() => _AccountDialogState();
}

class _AccountDialogState extends State<_AccountDialog> {
  final name = TextEditingController();
  AccountKind kind = AccountKind.owned;
  late String currency = widget.data.defaultCurrency!;
  int? category;
  @override
  void dispose() {
    name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
          title: const Text('افزودن حساب'),
          content: SingleChildScrollView(
              child: Column(mainAxisSize: MainAxisSize.min, children: [
            TextField(
                controller: name,
                autofocus: true,
                onChanged: (_) => setState(() {}),
                decoration: const InputDecoration(labelText: 'نام حساب')),
            const SizedBox(height: 8),
            DropdownButtonFormField<AccountKind>(
                initialValue: kind,
                decoration: const InputDecoration(labelText: 'نوع حساب'),
                items: const [
                  DropdownMenuItem(
                      value: AccountKind.owned,
                      child: Text('حساب خودم (بانک، نقد و...)')),
                  DropdownMenuItem(
                      value: AccountKind.counterparty,
                      child: Text('طرف‌حساب (طلب و بدهی)')),
                ],
                onChanged: (v) => setState(() => kind = v!)),
            if (widget.data.currencies.length > 1) ...[
              const SizedBox(height: 8),
              DropdownButtonFormField<String>(
                  initialValue: currency,
                  decoration: const InputDecoration(labelText: 'ارز پیش‌فرض'),
                  items: [
                    for (final c in widget.data.currencies)
                      DropdownMenuItem(value: c.code, child: Text(c.name))
                  ],
                  onChanged: (v) => setState(() => currency = v!)),
            ],
            if (widget.data.categories.isNotEmpty) ...[
              const SizedBox(height: 8),
              DropdownButtonFormField<int>(
                  initialValue: category,
                  decoration:
                      const InputDecoration(labelText: 'دسته‌بندی (اختیاری)'),
                  items: [
                    const DropdownMenuItem(
                        value: null, child: Text('بدون دسته‌بندی')),
                    for (final c in widget.data.categories)
                      DropdownMenuItem(value: c.id, child: Text(c.name))
                  ],
                  onChanged: (v) => setState(() => category = v)),
            ],
          ])),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('انصراف')),
            FilledButton(
                onPressed: name.text.trim().isEmpty
                    ? null
                    : () => Navigator.pop(context, <String, Object?>{
                          'name': name.text.trim(),
                          'kind': kind,
                          'currency': currency,
                          'category': category
                        }),
                child: const Text('ثبت'))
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
        error = 'این ارز از قبل تعریف شده است';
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
        throw StateError('ارز و تأیید نهایی لازم است');
      }
      final openings = <OpeningChoice>[];
      for (final r in rows.where((r) => r.include)) {
        if (r.kind == null ||
            r.currency == null ||
            r.name.text.trim().isEmpty ||
            r.amount.text.trim().isEmpty) {
          throw StateError('نوع و مبلغ همهٔ حساب‌های انتخاب‌شده را مشخص کنید');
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
      appBar: AppBar(title: const Text('بازبینی مانده‌های افتتاحیه')),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        const Text(
            'تاریخچه به آرشیو فقط‌خواندنی می‌رود. ارز، نوع حساب و ماندهٔ واقعی را خودتان مشخص کنید. مبلغ قدیمی فقط برای راهنمایی است؛ هیچ درآمد یا هزینه‌ای از آن ساخته نمی‌شود.'),
        const SizedBox(height: 12),
        Wrap(spacing: 8, children: [
          for (final c in currencies) Chip(label: Text(c.name)),
          ActionChip(
              label: const Text('افزودن ارز'),
              avatar: const Icon(Icons.add),
              onPressed: _currency)
        ]),
        const SizedBox(height: 8),
        ListTile(
            title: const Text('تاریخ شروع دفتر جدید'),
            subtitle: Text(date.toString().substring(0, 10)),
            trailing: const Icon(Icons.calendar_month),
            onTap: () async {
              final value = await showDatePicker(
                  context: context,
                  initialDate: date,
                  firstDate: DateTime(1900),
                  lastDate: DateTime.now());
              if (value != null && mounted) setState(() => date = value);
            }),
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
                        subtitle: Text(
                            'ماندهٔ ثبت‌شدهٔ قدیمی: ${r.legacy.total} • ${r.legacy.transactionCount} گردش')),
                    if (r.include) ...[
                      TextField(
                          controller: r.name,
                          onChanged: (_) => setState(() => confirmed = false),
                          decoration: const InputDecoration(
                              labelText: 'نام حساب جدید')),
                      const SizedBox(height: 8),
                      DropdownButtonFormField<AccountKind>(
                          initialValue: r.kind,
                          decoration: const InputDecoration(
                              labelText: 'نوع حساب (انتخاب الزامی)'),
                          items: const [
                            DropdownMenuItem(
                                value: AccountKind.owned,
                                child: Text('حساب خودم')),
                            DropdownMenuItem(
                                value: AccountKind.counterparty,
                                child: Text('طرف‌حساب'))
                          ],
                          onChanged: (v) => setState(() {
                                r.kind = v;
                                confirmed = false;
                              })),
                      const SizedBox(height: 8),
                      DropdownButtonFormField<String>(
                          key:
                              ValueKey('currency-${r.legacy.id}-${r.currency}'),
                          initialValue: r.currency,
                          decoration: const InputDecoration(labelText: 'ارز'),
                          items: [
                            for (final c in currencies)
                              DropdownMenuItem(
                                  value: c.code, child: Text(c.name))
                          ],
                          onChanged: (v) => setState(() {
                                r.currency = v;
                                confirmed = false;
                              })),
                      const SizedBox(height: 8),
                      TextField(
                          controller: r.amount,
                          onChanged: (_) => setState(() => confirmed = false),
                          keyboardType: const TextInputType.numberWithOptions(
                              decimal: true, signed: true),
                          decoration: const InputDecoration(
                              labelText: 'ماندهٔ تأییدشده',
                              helperText:
                                  'طلب مثبت، بدهی منفی؛ صفر را وارد کنید.')),
                    ] else
                      const Text('فقط در آرشیو باقی می‌ماند'),
                  ]))),
        CheckboxListTile(
            value: confirmed,
            onChanged: (v) => setState(() => confirmed = v!),
            title: const Text(
                'مانده‌ها و موارد حذف‌شده از دفتر جدید را بررسی کردم.')),
        if (error != null)
          Text(error!,
              style: TextStyle(color: Theme.of(context).colorScheme.error)),
        FilledButton(
            onPressed: confirmed && currencies.isNotEmpty ? _submit : null,
            child: const Text('ساخت دفتر جدید و آرشیو')),
      ]));
}

class _SplitRow {
  int? account;
  String? currency;
  bool percent = false;
  final amount = TextEditingController(), second = TextEditingController();
  void dispose() {
    amount.dispose();
    second.dispose();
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
  Map<int, int>? allocations;
  @override
  void initState() {
    super.initState();
    account = widget.initial?.id;
    if (widget.initial?.kind == AccountKind.counterparty) command = 'transfer';
    account ??= _sources.isEmpty ? null : _sources.first.id;
  }

  bool get split =>
      const ['transfer', 'exchange', 'purchase'].contains(command);
  List<LedgerAccount> get _sources => widget.data.accounts
      .where((a) => const ['income', 'expense', 'purchase', 'creditReturn']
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
      if (!_sources.any((a) => a.id == account)) {
        account = _sources.isEmpty ? null : _sources.first.id;
      }
      for (final r in rows) {
        r.account = null;
        r.currency = null;
      }
    });
  }

  bool get _canAllocate =>
      const ['transfer', 'exchange'].contains(command) &&
      widget.data.accounts
          .any((a) => a.id == account && a.kind == AccountKind.counterparty);

  Future<void> _manualAllocation() async {
    if (account == null) return;
    try {
      final values = await widget.repository.call<List<ObligationStatus>>(
          'obligations', {'account': account, 'currency': currency});
      if (!mounted) return;
      final result = await showDialog<Map<int, int>>(
          context: context,
          builder: (_) => _AllocationDialog(
              obligations: values
                  .where(
                      (a) => a.outstanding > 0 && !a.cancelled && !a.corrected)
                  .toList(),
              currency: _spec(currency)));
      if (result != null && mounted) setState(() => allocations = result);
    } catch (e) {
      if (mounted) setState(() => error = e.toString());
    }
  }

  Widget _accountPicker(int? selected, List<LedgerAccount> choices,
          ValueChanged<int?> change, String title, Key key) =>
      DropdownButtonFormField<int>(
          key: key,
          initialValue: choices.any((a) => a.id == selected) ? selected : null,
          isExpanded: true,
          decoration: InputDecoration(labelText: title),
          items: [
            for (final a in choices)
              DropdownMenuItem(value: a.id, child: Text(a.name))
          ],
          onChanged: change);
  Widget _currencyPicker(String? selected, List<CurrencySpec> choices,
          ValueChanged<String?> changed, String title, Key key) =>
      DropdownButtonFormField<String>(
          key: key,
          initialValue:
              choices.any((c) => c.code == selected) ? selected : null,
          decoration: InputDecoration(labelText: title),
          items: [
            for (final c in choices)
              DropdownMenuItem(value: c.code, child: Text(c.name))
          ],
          onChanged: changed);
  Widget _number(TextEditingController c, String title) => TextField(
      controller: c,
      keyboardType:
          const TextInputType.numberWithOptions(decimal: true, signed: true),
      decoration: InputDecoration(labelText: title));
  Future<void> _submit() async {
    if (busy) return;
    try {
      if (account == null) throw StateError('حساب را انتخاب کنید');
      final args = <String, Object?>{
        'requestId': _requestId(),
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
          throw StateError('مبلغ مثبت وارد کنید');
        }
        return normalized;
      }

      if (!split || (command == 'purchase' && amount.text.trim().isNotEmpty)) {
        args['amount'] = numText(amount, currency,
            signed: command == 'opening', zero: command == 'purchase');
      }
      if (split || command == 'creditReturn') {
        if ((split ? rows : rows.take(1)).any((r) => r.account == null)) {
          throw StateError('همهٔ مقصدها را انتخاب کنید');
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
                currency:
                    r.currency ?? (throw StateError('ارز مقصد را انتخاب کنید')),
                source: numText(r.amount, currency),
                destination: numText(r.second, r.currency!)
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
  Widget build(BuildContext context) => Scaffold(
      appBar: AppBar(title: const Text('ثبت تراکنش')),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        Text('نوع تراکنش', style: Theme.of(context).textTheme.titleMedium),
        Wrap(spacing: 8, runSpacing: 4, children: [
          for (final value in ['income', 'expense', 'transfer', 'opening'])
            ChoiceChip(
                label: Text(_kindLabel(value)),
                selected: command == value,
                onSelected: (_) => _switch(value),
                selectedColor: value == 'income'
                    ? const Color(0xffc6e8d8)
                    : value == 'expense'
                        ? const Color(0xfff5d0cf)
                        : null),
        ]),
        ExpansionTile(
            title: const Text('عملیات بیشتر'),
            initiallyExpanded: !const [
              'income',
              'expense',
              'transfer',
              'opening'
            ].contains(command),
            children: [
              Wrap(spacing: 8, children: [
                for (final value in [
                  'purchase',
                  if (widget.data.currencies.length > 1) 'exchange',
                  'creditReturn'
                ])
                  ChoiceChip(
                      label: Text(value == 'purchase'
                          ? _kindLabel('charge')
                          : _kindLabel(value)),
                      selected: command == value,
                      onSelected: (_) => _switch(value)),
              ])
            ]),
        const SizedBox(height: 12),
        _accountPicker(
            account,
            _sources,
            (value) => setState(() {
                  account = value;
                  allocations = null;
                  currency = widget.data.accounts
                          .where((a) => a.id == value)
                          .firstOrNull
                          ?.defaultCurrency ??
                      currency;
                  for (final r in rows) {
                    r.account = null;
                  }
                }),
            split ? 'حساب مبدأ' : 'حساب',
            ValueKey('source-$command-$account')),
        if (widget.data.currencies.length > 1) ...[
          const SizedBox(height: 8),
          _currencyPicker(
              currency,
              widget.data.currencies,
              (v) => setState(() {
                    currency = v!;
                    allocations = null;
                    for (final r in rows) {
                      r.currency = null;
                    }
                  }),
              'ارز',
              ValueKey('source-currency-$currency')),
        ],
        const SizedBox(height: 8),
        TextField(
            controller: label,
            decoration:
                const InputDecoration(labelText: 'عنوان یا توضیح (اختیاری)')),
        if (!split || command == 'purchase') ...[
          const SizedBox(height: 8),
          _number(
              amount, command == 'purchase' ? 'کل برداشت (اختیاری)' : 'مبلغ'),
        ],
        if (command == 'opening')
          const Text(
              'ماندهٔ اولیه درآمد نیست. برای طرف‌حساب، طلب مثبت و بدهی منفی است.'),
        if (split || command == 'creditReturn') ...[
          const SizedBox(height: 8),
          for (var i = 0; i < (split ? rows.length : 1); i++)
            Card(
                child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Column(children: [
                      _accountPicker(
                          rows[i].account,
                          _targets,
                          (v) => setState(() => rows[i].account = v),
                          command == 'purchase' || command == 'creditReturn'
                              ? 'طرف‌حساب'
                              : 'حساب مقصد',
                          ValueKey('target-$command-$i-${rows[i].account}')),
                      if (command == 'exchange') ...[
                        const SizedBox(height: 8),
                        _currencyPicker(
                            rows[i].currency,
                            widget.data.currencies
                                .where((c) => c.code != currency)
                                .toList(),
                            (v) => setState(() => rows[i].currency = v),
                            'ارز مقصد',
                            ValueKey(
                                'destination-$i-${rows[i].currency}-$currency')),
                      ],
                      if (split) ...[
                        const SizedBox(height: 8),
                        _number(
                            rows[i].amount,
                            command == 'purchase'
                                ? 'بهای خرید سهم'
                                : command == 'exchange'
                                    ? 'مبلغ مبدأ سهم'
                                    : 'مبلغ مقصد')
                      ],
                      if (command == 'purchase')
                        SwitchListTile(
                            value: rows[i].percent,
                            onChanged: (v) => setState(() {
                                  rows[i].percent = v;
                                  rows[i].second.clear();
                                }),
                            title: const Text('محاسبه با درصد سود')),
                      if (command == 'purchase' || command == 'exchange') ...[
                        const SizedBox(height: 8),
                        _number(
                            rows[i].second,
                            command == 'purchase'
                                ? (rows[i].percent
                                    ? 'درصد سود'
                                    : 'قیمت فروش سهم (با سود)')
                                : 'مبلغ دریافتی'),
                      ],
                      if (split && rows.length > 1)
                        TextButton.icon(
                            onPressed: () =>
                                setState(() => rows.removeAt(i).dispose()),
                            icon: const Icon(Icons.remove_circle_outline),
                            label: const Text('حذف سهم')),
                    ]))),
          if (split)
            OutlinedButton.icon(
                onPressed: () => setState(() => rows.add(_SplitRow())),
                icon: const Icon(Icons.add),
                label: const Text('افزودن سهم یا مقصد')),
        ],
        if (_canAllocate) ...[
          OutlinedButton.icon(
              onPressed: busy ? null : _manualAllocation,
              icon: const Icon(Icons.checklist),
              label: Text(allocations == null
                  ? 'تخصیص دستی پرداخت (اختیاری)'
                  : 'تخصیص دستی: ${allocations!.length} سهم')),
          if (allocations != null)
            TextButton(
                onPressed: () => setState(() => allocations = null),
                child: const Text('تسویهٔ خودکار از قدیمی‌ترین خرید')),
        ],
        if (widget.data.categories.isNotEmpty &&
            const ['income', 'expense', 'purchase', 'exchange']
                .contains(command))
          DropdownButtonFormField<int>(
              initialValue: category,
              decoration:
                  const InputDecoration(labelText: 'دسته‌بندی (اختیاری)'),
              items: [
                const DropdownMenuItem(
                    value: null, child: Text('بدون دسته‌بندی')),
                for (final c in widget.data.categories)
                  DropdownMenuItem(value: c.id, child: Text(c.name))
              ],
              onChanged: (v) => setState(() => category = v)),
        ListTile(
            title: const Text('تاریخ تراکنش'),
            subtitle: Text(date.toLocal().toString().substring(0, 10)),
            trailing: const Icon(Icons.calendar_month),
            onTap: () async {
              final selected = await showDatePicker(
                  context: context,
                  initialDate: date,
                  firstDate: DateTime(1900),
                  lastDate: DateTime.now());
              if (selected != null && mounted) {
                setState(() => date = DateUtils.isSameDay(
                        selected, DateTime.now())
                    ? DateTime.now()
                    : DateTime(selected.year, selected.month, selected.day));
              }
            }),
        if (error != null)
          Text(error!,
              style: TextStyle(color: Theme.of(context).colorScheme.error)),
        if (busy) const LinearProgressIndicator(),
        FilledButton(
            onPressed: busy ? null : _submit, child: const Text('ثبت')),
      ]));
}

class _DetailScreen extends StatefulWidget {
  const _DetailScreen(
      {required this.data,
      required this.repository,
      required this.currency,
      required this.details});
  final LedgerSnapshot data;
  final WorkspaceRepository repository;
  final String currency;
  final OperationDetails details;
  @override
  State<_DetailScreen> createState() => _DetailScreenState();
}

class _DetailScreenState extends State<_DetailScreen> {
  bool busy = false;
  String? error;
  String _name(int? id) =>
      widget.data.accounts.where((a) => a.id == id).firstOrNull?.name ??
      'حساب #$id';
  CurrencySpec _spec(String c) =>
      widget.data.currencies.firstWhere((x) => x.code == c);
  Future<void> _act(
      String command, Map<String, Object?> args, String explanation) async {
    final confirm = await showDialog<bool>(
        context: context,
        builder: (_) => AlertDialog(
                title: const Text('تأیید عملیات'),
                content: Text(explanation),
                actions: [
                  TextButton(
                      onPressed: () => Navigator.pop(context, false),
                      child: const Text('انصراف')),
                  FilledButton(
                      onPressed: () => Navigator.pop(context, true),
                      child: const Text('تأیید')),
                ]));
    if (confirm != true || !mounted) return;
    setState(() => busy = true);
    try {
      await widget.repository.call<int>(command,
          {...args, 'requestId': _requestId(), 'date': DateTime.now()});
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) setState(() => error = e.toString());
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _refund(ObligationStatus charge) async {
    final result = await showDialog<Map<String, Object?>>(
        context: context,
        builder: (_) =>
            _RefundDialog(data: widget.data, currency: widget.currency));
    if (result != null && mounted) {
      await _act('refund', {...result, 'obligation': charge.id},
          'مبلغی که واقعاً از فروشگاه برگشته ثبت شود؟');
    }
  }

  @override
  Widget build(BuildContext context) {
    final d = widget.details;
    return Scaffold(
        appBar: AppBar(title: Text(_displayLabel(d.kind, d.label))),
        body: ListView(padding: const EdgeInsets.all(16), children: [
          Text(_kindLabel(d.kind)),
          Text('شناسه: ${d.id}'),
          if (d.reversedBy != null) const Text('این ثبت اصلاح شده است'),
          for (final p in d.postings.where((p) => p.account != null))
            ListTile(
                title: Text(_name(p.account)),
                trailing: Text(formatLedgerAmount(p.amount, _spec(p.currency)),
                    textDirection: TextDirection.ltr)),
          for (final e in d.exchanges)
            ListTile(
                title: const Text('نرخ تاریخی تبدیل'),
                subtitle:
                    Text('${e.source.currency} → ${e.destination.currency}'),
                trailing: Text(e.rate.fraction)),
          for (final charge in d.charges)
            Card(
                child: Column(children: [
              ListTile(
                  title: Text('سهم #${charge.id}'),
                  subtitle: Text(
                      'هزینه: ${formatLedgerAmount(charge.cost, _spec(widget.currency))}\nقیمت فروش: ${formatLedgerAmount(charge.charge, _spec(widget.currency))}\nطلب باز: ${formatLedgerAmount(charge.outstanding, _spec(widget.currency))}')),
              if (!charge.cancelled && !charge.corrected)
                OutlinedButton(
                    onPressed: busy
                        ? null
                        : () => _act('cancel', {'obligation': charge.id},
                            'فقط تعهد و سود این خرید لغو می‌شود؛ پول واقعی خودکار برنمی‌گردد.'),
                    child: const Text('لغو سهم')),
              if (charge.cancelledCost > 0)
                OutlinedButton(
                    onPressed: busy ? null : () => _refund(charge),
                    child: const Text('ثبت برگشت واقعی فروشگاه')),
            ])),
          if (error != null) Text(error!),
          if (busy) const LinearProgressIndicator(),
          if (d.reversedBy == null &&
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
                    : () => _act('reverse', {'operation': d.id},
                        'این کار ثبت اشتباه را با یک گردش اصلاحی معکوس می‌کند؛ لغو واقعی خرید نیست.'),
                child: const Text('اصلاح ثبت اشتباه')),
        ]));
  }
}

class _RefundDialog extends StatefulWidget {
  const _RefundDialog({required this.data, required this.currency});
  final LedgerSnapshot data;
  final String currency;
  @override
  State<_RefundDialog> createState() => _RefundDialogState();
}

class _RefundDialogState extends State<_RefundDialog> {
  int? account;
  final amount = TextEditingController();
  @override
  void dispose() {
    amount.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
          title: const Text('عودت وجه فروشگاه'),
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            DropdownButtonFormField<int>(
                initialValue: account,
                decoration: const InputDecoration(labelText: 'حساب دریافت'),
                items: [
                  for (final a in widget.data.accounts
                      .where((a) => a.kind == AccountKind.owned))
                    DropdownMenuItem(value: a.id, child: Text(a.name))
                ],
                onChanged: (v) => setState(() => account = v)),
            TextField(
                controller: amount,
                onChanged: (_) => setState(() {}),
                decoration: const InputDecoration(labelText: 'مبلغ واقعی')),
          ]),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('انصراف')),
            FilledButton(
                onPressed: account != null && amount.text.isNotEmpty
                    ? () => Navigator.pop(context, <String, Object?>{
                          'account': account,
                          'currency': widget.currency,
                          'amount': normalizeLedgerAmount(amount.text)
                        })
                    : null,
                child: const Text('ثبت'))
          ]);
}

class _AllocationDialog extends StatefulWidget {
  const _AllocationDialog({required this.obligations, required this.currency});
  final List<ObligationStatus> obligations;
  final CurrencySpec currency;
  @override
  State<_AllocationDialog> createState() => _AllocationDialogState();
}

class _AllocationDialogState extends State<_AllocationDialog> {
  late final fields = {
    for (final o in widget.obligations) o.id: TextEditingController()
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
          throw StateError('مبلغ تخصیص بیشتر از طلب یا منفی است');
        }
        if (amount > 0) result[o.id] = amount;
      }
      Navigator.pop(context, result);
    } catch (e) {
      setState(() => error = e.toString());
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
          title: const Text('تخصیص پرداخت'),
          content: SingleChildScrollView(
              child: Column(mainAxisSize: MainAxisSize.min, children: [
            const Text(
                'مبلغ هر سهم را مشخص کنید. باقی‌مانده در اعتبار طرف‌حساب می‌ماند.'),
            for (final o in widget.obligations)
              Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: TextField(
                      controller: fields[o.id],
                      decoration: InputDecoration(
                          labelText:
                              'خرید #${o.operation} • مانده ${formatLedgerAmount(o.outstanding, widget.currency)}'))),
            if (widget.obligations.isEmpty)
              const Text('طلب خرید بازی وجود ندارد.'),
            if (error != null) Text(error!),
          ])),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('انصراف')),
            FilledButton(onPressed: _submit, child: const Text('تأیید تخصیص'))
          ]);
}
