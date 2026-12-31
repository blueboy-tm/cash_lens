part of 'workspace_app.dart';

class _ReportsScreen extends StatefulWidget {
  const _ReportsScreen({required this.repository, required this.data});
  final WorkspaceRepository repository;
  final LedgerSnapshot data;
  @override
  State<_ReportsScreen> createState() => _ReportsScreenState();
}

class _ReportsScreenState extends State<_ReportsScreen> {
  late String _currency =
      widget.data.defaultCurrency ?? widget.data.currencies.first.code;
  String _period = 'month';
  int? _category;
  DateTimeRange? _custom;
  LedgerAnalytics? _result;
  late List<LedgerCategory> _categories = widget.data.categories;
  String? _error;
  bool _reportRangeError = false;
  bool _loading = true;
  int _generation = 0;
  int _selectedBucket = 0;
  final _chartScroll = ScrollController();
  @override
  void dispose() {
    _chartScroll.dispose();
    super.dispose();
  }

  CurrencySpec get _spec =>
      widget.data.currencies.singleWhere((c) => c.code == _currency);
  String _money(int value) => formatLedgerAmount(value, _spec);

  ({DateTime from, DateTime to, DateTime previousFrom}) _range() {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    if (_period == 'year') {
      return (
        from: DateTime(now.year),
        to: DateTime(now.year + 1),
        previousFrom: DateTime(now.year - 1)
      );
    }
    if (_period == 'week') {
      final from = DateTime(today.year, today.month, today.day - 6);
      return (
        from: from,
        to: DateTime(today.year, today.month, today.day + 1),
        previousFrom: DateTime(from.year, from.month, from.day - 7)
      );
    }
    if (_period == 'custom' && _custom != null) {
      final from = _custom!.start, last = _custom!.end;
      final days = DateTime.utc(last.year, last.month, last.day)
              .difference(DateTime.utc(from.year, from.month, from.day))
              .inDays +
          1;
      return (
        from: DateTime(from.year, from.month, from.day),
        to: DateTime(last.year, last.month, last.day + 1),
        previousFrom: DateTime(from.year, from.month, from.day - days)
      );
    }
    return (
      from: DateTime(now.year, now.month),
      to: DateTime(now.year, now.month + 1),
      previousFrom: DateTime(now.year, now.month - 1)
    );
  }

  String _rangeLabel(DateTime from, DateTime to) {
    final end = to.subtract(const Duration(milliseconds: 1));
    return '${_date(context, from, time: false)} – ${_date(context, end, time: false)}';
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final generation = ++_generation;
    final dates = _range();
    setState(() {
      _loading = true;
      _error = null;
      _reportRangeError = false;
      _result = null;
      _selectedBucket = 0;
    });
    try {
      final value = await widget.repository.call<LedgerAnalytics>('analytics', {
        'currency': _currency,
        'from': dates.from,
        'toExclusive': dates.to,
        'previousFrom': dates.previousFrom,
        'previousToExclusive': dates.from,
        'category': _category,
      });
      if (mounted && generation == _generation) {
        setState(() {
          _result = value;
          _categories = value.categories;
          final latest = value.buckets.lastIndexWhere((b) =>
              b.flow.income != 0 ||
              b.flow.expense != 0 ||
              b.flow.margin != 0 ||
              b.flow.fx != 0);
          _selectedBucket = latest >= 0 ? latest : 0;
        });
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted ||
              generation != _generation ||
              !_chartScroll.hasClients) {
            return;
          }
          final center = _selectedBucket * 78.0 -
              _chartScroll.position.viewportDimension / 2 +
              39;
          _chartScroll
              .jumpTo(center.clamp(0.0, _chartScroll.position.maxScrollExtent));
        });
      }
    } on RangeError {
      if (mounted && generation == _generation) {
        setState(() => _reportRangeError = true);
      }
    } catch (e) {
      if (mounted && generation == _generation) {
        setState(() => _error = e.toString());
      }
    } finally {
      if (mounted && generation == _generation) {
        setState(() => _loading = false);
      }
    }
  }

  Future<void> _choosePeriod(String value) async {
    if (value == 'custom') {
      final now = DateTime.now();
      final today = DateTime(now.year, now.month, now.day);
      final dates = _range();
      final last = dates.to.subtract(const Duration(milliseconds: 1));
      final result = await showDateRangePicker(
        context: context,
        firstDate: DateTime(1900),
        lastDate: today,
        initialDateRange: DateTimeRange(
            start: dates.from.isAfter(today) ? today : dates.from,
            end: last.isAfter(today) ? today : last),
      );
      if (result == null || !mounted) return;
      _custom = result;
    }
    if (!mounted) return;
    setState(() => _period = value);
    _load();
  }

  Widget _value(String text, int amount,
          {bool loss = false, bool strong = false}) =>
      _amountLine(context, _tr(context, text), _money(amount),
          strong: strong,
          color: _balanceColor(context, loss ? -amount : amount));

  Widget _section(String text, List<Widget> items, {String? subtitle}) => Card(
      child: Padding(
          padding: const EdgeInsets.all(16),
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(_tr(context, text),
                style: Theme.of(context).textTheme.titleMedium),
            if (subtitle != null) ...[
              const SizedBox(height: 4),
              Text(subtitle,
                  textDirection: TextDirection.ltr,
                  style: Theme.of(context).textTheme.bodySmall),
            ],
            const SizedBox(height: 8),
            ...items,
          ])));

  Widget _legend(String label, Color color) =>
      Row(mainAxisSize: MainAxisSize.min, children: [
        Container(
            width: 10,
            height: 10,
            decoration: BoxDecoration(
                color: color, borderRadius: BorderRadius.circular(3))),
        const SizedBox(width: 6),
        Text(_tr(context, label))
      ]);

  Widget _trend(LedgerAnalytics data) {
    final buckets = data.buckets;
    if (buckets.isEmpty) return const SizedBox.shrink();
    final green = _balanceColor(context, 1), red = _balanceColor(context, -1);
    final scale = buckets.fold<int>(
        1,
        (limit, b) =>
            max(limit, max(b.flow.earnings.abs(), b.flow.expense.abs())));
    final hasNegative =
        buckets.any((b) => b.flow.earnings < 0 || b.flow.expense < 0);
    final positiveHeight = hasNegative ? 66.0 : 132.0;
    final negativeHeight = hasNegative ? 66.0 : 0.0;
    Widget bar(int value, Color color) => Stack(children: [
          const SizedBox(width: 18, height: 132),
          if (value >= 0)
            Positioned(
                bottom: negativeHeight,
                left: 0,
                right: 0,
                child: Container(
                    height: positiveHeight * value.abs() / scale,
                    decoration: BoxDecoration(
                        color: color,
                        borderRadius: const BorderRadius.vertical(
                            top: Radius.circular(3))))),
          if (value < 0)
            Positioned(
                top: positiveHeight,
                left: 0,
                right: 0,
                child: Container(
                    height: negativeHeight * value.abs() / scale,
                    decoration: BoxDecoration(
                        color: color,
                        borderRadius: const BorderRadius.vertical(
                            bottom: Radius.circular(3))))),
        ]);
    final selected = buckets[_selectedBucket.clamp(0, buckets.length - 1)];
    return _section('نمودار عایدی و هزینه', [
      Wrap(spacing: 16, runSpacing: 8, children: [
        _legend('کل عایدی قطعی', green),
        _legend('هزینه', red),
      ]),
      const SizedBox(height: 8),
      Directionality(
          textDirection: TextDirection.ltr,
          child: SingleChildScrollView(
              controller: _chartScroll,
              scrollDirection: Axis.horizontal,
              child:
                  Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                for (var i = 0; i < buckets.length; i++)
                  Material(
                    key: ValueKey('report-bar-$i'),
                    borderRadius: BorderRadius.circular(12),
                    clipBehavior: Clip.antiAlias,
                    color: i == _selectedBucket
                        ? Theme.of(context).colorScheme.secondaryContainer
                        : Colors.transparent,
                    child: InkWell(
                      borderRadius: BorderRadius.circular(12),
                      onTap: () => setState(() => _selectedBucket = i),
                      child: Tooltip(
                        message:
                            '${_rangeLabel(buckets[i].from, buckets[i].toExclusive)}\n'
                            '${_tr(context, "کل عایدی قطعی")}: ${_money(buckets[i].flow.earnings)}\n'
                            '${_tr(context, "هزینه")}: ${_money(buckets[i].flow.expense)}',
                        child: SizedBox(
                            width: 78,
                            child: Padding(
                              padding: const EdgeInsets.all(5),
                              child: Column(children: [
                                Stack(children: [
                                  Row(
                                      mainAxisAlignment:
                                          MainAxisAlignment.center,
                                      children: [
                                        bar(buckets[i].flow.earnings, green),
                                        const SizedBox(width: 5),
                                        bar(buckets[i].flow.expense, red),
                                      ]),
                                  Positioned(
                                      top: positiveHeight - 0.5,
                                      left: 0,
                                      right: 0,
                                      child: Container(
                                          height: 1,
                                          color: Theme.of(context)
                                              .colorScheme
                                              .outline)),
                                ]),
                                const SizedBox(height: 6),
                                Text(
                                    _date(context, buckets[i].from,
                                        time: false),
                                    textAlign: TextAlign.center,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style:
                                        Theme.of(context).textTheme.labelSmall),
                              ]),
                            )),
                      ),
                    ),
                  )
              ]))),
      const SizedBox(height: 8),
      Text(_tr(context, 'برای جزئیات، یکی از ستون‌ها را انتخاب کنید.'),
          style: Theme.of(context).textTheme.bodySmall),
      const Divider(),
      Text(_rangeLabel(selected.from, selected.toExclusive),
          textDirection: TextDirection.ltr),
      _value('کل عایدی قطعی', selected.flow.earnings),
      _value('هزینه', selected.flow.expense, loss: true),
      _value('خالص پس از هزینه', selected.flow.net, strong: true),
    ]);
  }

  Widget _summary(LedgerAnalytics value) {
    final report = value.report;
    final range = _range();
    final categoryNames = {for (final c in value.categories) c.id: c.name};
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      _section(
          'خلاصهٔ مالی',
          [
            _value('درآمد مستقیم', report.income),
            _value('سود خرید قطعی', report.realizedMargin),
            _value('سود یا زیان تبدیل', report.realizedFx),
            if (report.fxFees != 0)
              _value('کارمزد تبدیل (در سود تبدیل لحاظ شده)', report.fxFees,
                  loss: true),
            const Divider(),
            _value('کل عایدی قطعی', report.realizedEarnings, strong: true),
            _value('هزینه', report.expense, loss: true),
            _value('خالص پس از هزینه', report.realizedNet, strong: true),
            const Divider(),
            _value('سود خرید مورد انتظار تا پایان دوره', report.expectedMargin),
            if (report.unrecoveredCancelledCost != 0)
              _value('هزینهٔ لغوشدهٔ بازیابی‌نشده',
                  report.unrecoveredCancelledCost,
                  loss: true),
          ],
          subtitle: _rangeLabel(range.from, range.to)),
      _trend(value),
      _section(
          'دورهٔ قبل',
          [
            _value('درآمد مستقیم', value.previousReport.income),
            _value('کل عایدی قطعی', value.previousReport.realizedEarnings),
            _value('هزینه', value.previousReport.expense, loss: true),
            _value('خالص پس از هزینه', value.previousReport.realizedNet,
                strong: true),
          ],
          subtitle: _rangeLabel(range.previousFrom, range.from)),
      if (value.categoryFlows.isNotEmpty)
        _section('تفکیک دسته‌بندی', [
          for (final category in value.categoryFlows) ...[
            Text(
                categoryNames[category.categoryId] ??
                    _tr(context, 'بدون دسته‌بندی'),
                style: Theme.of(context).textTheme.titleSmall),
            _value('کل عایدی قطعی', category.flow.earnings),
            _value('هزینه', category.flow.expense, loss: true),
            _value('خالص پس از هزینه', category.flow.net, strong: true),
            const Divider(),
          ],
        ]),
      if (value.positions case final position?)
        _section(
            _category == null
                ? 'موقعیت مالی فعلی'
                : 'موقعیت مالی فعلی (همهٔ دسته‌بندی‌ها)',
            [
              _value('موجودی حساب‌ها', position.owned),
              _value('طلب از دیگران', position.receivable),
              _value('بدهی به دیگران', position.payable, loss: true),
              const Divider(),
              _value('دارایی خالص', position.net, strong: true),
            ]),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final categories = _categories;
    return Scaffold(
      appBar: AppBar(title: Text(_tr(context, 'گزارش‌ها')), actions: [
        IconButton(
            tooltip: _tr(context, 'تلاش مجدد'),
            onPressed: _loading ? null : _load,
            icon: const Icon(Icons.refresh))
      ]),
      body: SafeArea(
          child: ListView(padding: const EdgeInsets.all(12), children: [
        DropdownButtonFormField<String>(
            key: const ValueKey('report-currency'),
            initialValue: _currency,
            isExpanded: true,
            decoration: InputDecoration(labelText: _tr(context, 'ارز گزارش')),
            items: [
              for (final c in widget.data.currencies)
                DropdownMenuItem(
                    value: c.code,
                    child: Text('${c.name} (${c.code})',
                        overflow: TextOverflow.ellipsis))
            ],
            onChanged: (v) {
              if (v != null) {
                setState(() => _currency = v);
                _load();
              }
            }),
        const SizedBox(height: 12),
        DropdownButtonFormField<int>(
            key: ValueKey('report-category-${_category ?? 0}'),
            initialValue: _category ?? 0,
            isExpanded: true,
            decoration:
                InputDecoration(labelText: _tr(context, 'دسته‌بندی گزارش')),
            items: [
              DropdownMenuItem(value: 0, child: Text(_tr(context, 'همه'))),
              for (final c in categories)
                DropdownMenuItem(
                    value: c.id,
                    child: Text(c.name, overflow: TextOverflow.ellipsis)),
            ],
            onChanged: (v) {
              if (v != null) {
                setState(() => _category = v == 0 ? null : v);
                _load();
              }
            }),
        const SizedBox(height: 12),
        Wrap(spacing: 8, runSpacing: 4, children: [
          for (final e in {
            'week': '۷ روز اخیر',
            'month': 'این ماه',
            'year': 'امسال',
            'custom': 'دورهٔ سفارشی'
          }.entries)
            ChoiceChip(
                label: Text(_tr(context, e.value)),
                selected: _period == e.key,
                onSelected: (_) => _choosePeriod(e.key))
        ]),
        const SizedBox(height: 8),
        if (_loading) const LinearProgressIndicator(),
        if (_error != null || _reportRangeError) ...[
          Text(
              _reportRangeError
                  ? _tr(context,
                      'مبلغ گزارش از محدودهٔ پشتیبانی‌شده خارج است. دوره یا دسته‌بندی دیگری را انتخاب کنید.')
                  : _error!,
              style: TextStyle(color: Theme.of(context).colorScheme.error)),
          OutlinedButton(
              onPressed: _load, child: Text(_tr(context, 'تلاش مجدد'))),
        ],
        if (_result case final value?) _summary(value),
      ])),
    );
  }
}
