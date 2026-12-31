// Developer-only workbench. It deliberately uses an in-memory ledger and
// never imports the v1 database or application router. Run with:
// flutter run -d linux -t tool/goal02_preview.dart
import 'package:cash_lens/logic/financial_core/ledger.dart';
import 'package:cash_lens/presentation/base/theme/cash_lens_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const Goal02PreviewApp());
}

class Goal02PreviewApp extends StatelessWidget {
  const Goal02PreviewApp({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(
      title: 'Cash Lens • Goal 02',
      debugShowCheckedModeBanner: false,
      locale: const Locale('fa'),
      supportedLocales: const [Locale('fa')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      theme: CashLensTheme.light(),
      home: const FinancialCoreWorkbench());
}

class FinancialCoreWorkbench extends StatefulWidget {
  const FinancialCoreWorkbench({super.key});
  @override
  State<FinancialCoreWorkbench> createState() => _WorkbenchState();
}

class _WorkbenchState extends State<FinancialCoreWorkbench> {
  late FinancialLedger _ledger;
  late AccountPosition _bank, _cash, _party, _holding;
  int _sequence = 0;
  String? _error;
  String _notice = 'دفتر آزمایشی آماده است.';
  final _opening = TextEditingController(text: '10000');
  final _cost = TextEditingController(text: '1000');
  final _charge = TextEditingController(text: '1050');
  final _paid = TextEditingController(text: '1050');
  final _received = TextEditingController(text: '6300000');
  final _bankSource = TextEditingController(text: '6300000');
  final _bankReceived = TextEditingController(text: '1070');
  final _cashSource = TextEditingController(text: '0');
  final _cashReceived = TextEditingController(text: '0');
  final _credit = TextEditingController(text: '1500');

  @override
  void initState() {
    super.initState();
    _newLedger(first: true);
  }

  @override
  void dispose() {
    _ledger.close();
    for (final controller in [
      _opening,
      _cost,
      _charge,
      _paid,
      _received,
      _bankSource,
      _bankReceived,
      _cashSource,
      _cashReceived,
      _credit,
    ]) {
      controller.dispose();
    }
    super.dispose();
  }

  DateTime get _date =>
      DateTime.utc(2026, 1, 1).add(Duration(seconds: _sequence));
  String get _request => 'preview-${++_sequence}';
  int _x(TextEditingController field) => _parse(field.text, 2);
  int _y(TextEditingController field) => _parse(field.text, 0);

  int _parse(String input, int exponent) {
    var value =
        input.replaceAll(',', '').replaceAll('٬', '').replaceAll('٫', '.');
    const persian = '۰۱۲۳۴۵۶۷۸۹', arabic = '٠١٢٣٤٥٦٧٨٩';
    for (var i = 0; i < 10; i++) {
      value = value.replaceAll(persian[i], '$i').replaceAll(arabic[i], '$i');
    }
    return MinorUnits.parse(value, exponent);
  }

  String _format(int minor, String code) {
    final spec = _ledger.currency(code);
    final magnitude = BigInt.from(minor).abs();
    final scale = BigInt.from(10).pow(spec.exponent);
    final whole = (magnitude ~/ scale).toString();
    final grouped =
        whole.replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (_) => ',');
    final fraction = spec.exponent == 0
        ? ''
        : '.${(magnitude % scale).toString().padLeft(spec.exponent, '0')}';
    return '${minor < 0 ? '-' : ''}$grouped$fraction';
  }

  void _newLedger({bool first = false}) {
    final next = FinancialLedger.memory();
    try {
      next.addCurrency(CurrencySpec(code: 'TRY', name: 'لیر', exponent: 2));
      next.addCurrency(CurrencySpec(code: 'TOMAN', name: 'تومان', exponent: 0));
      final bank = AccountPosition(
          next.createAccount('بانک نمونه', AccountKind.owned), 'TRY');
      final cash =
          AccountPosition(next.createAccount('نقد', AccountKind.owned), 'TRY');
      final party = AccountPosition(
          next.createAccount('طرف حساب نمونه', AccountKind.counterparty),
          'TRY');
      final holding = AccountPosition(
          next.createAccount('حساب واسط', AccountKind.counterparty,
              preferredCurrency: 'TOMAN'),
          'TOMAN');
      final opening = _x(_opening);
      if (opening != 0) {
        next.openPosition(
            requestId: 'preview-opening',
            position: bank,
            amount: opening,
            date: DateTime.utc(2026, 1, 1));
      }
      next.verifyIntegrity();
      if (!first) _ledger.close();
      _ledger = next;
      _bank = bank;
      _cash = cash;
      _party = party;
      _holding = holding;
      _sequence = 0;
    } catch (_) {
      next.close();
      rethrow;
    }
  }

  void _perform(String success, void Function() operation) {
    try {
      operation();
      _ledger.verifyIntegrity();
      setState(() {
        _error = null;
        _notice = success;
      });
    } catch (error) {
      setState(() {
        _error = 'ثبت انجام نشد: $error';
      });
    }
  }

  Widget _field(String label, TextEditingController controller, String key) =>
      SizedBox(
          width: 190,
          child: TextField(
            key: ValueKey(key),
            controller: controller,
            keyboardType: const TextInputType.numberWithOptions(
                decimal: true, signed: true),
            textDirection: TextDirection.ltr,
            decoration: InputDecoration(labelText: label),
          ));

  Widget _action(String label, String key, VoidCallback onPressed) =>
      FilledButton(
          key: ValueKey(key), onPressed: onPressed, child: Text(label));

  Widget _section(String title, String description, List<Widget> children) =>
      Container(
        decoration: CashLensTheme.card(),
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(title,
              style: Theme.of(context)
                  .textTheme
                  .titleMedium
                  ?.copyWith(fontWeight: FontWeight.w800)),
          const SizedBox(height: 4),
          Text(description,
              style: Theme.of(context)
                  .textTheme
                  .bodySmall
                  ?.copyWith(color: CashLensTheme.muted)),
          const SizedBox(height: 12),
          Wrap(
              spacing: 10,
              runSpacing: 10,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: children),
        ]),
      );

  Widget _metric(String label, int amount, String code, String key) =>
      Container(
        width: 195,
        padding: const EdgeInsets.all(14),
        decoration: CashLensTheme.card(),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(label, style: Theme.of(context).textTheme.bodySmall),
          const SizedBox(height: 7),
          FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                  key: ValueKey(key),
                  _format(amount, code),
                  textDirection: TextDirection.ltr,
                  style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                      fontWeight: FontWeight.w800,
                      color: amount < 0
                          ? CashLensTheme.negative
                          : CashLensTheme.positive))),
          Text(_ledger.currency(code).name),
        ]),
      );

  Future<void> _merchantRefund(ObligationStatus charge) async {
    final controller = TextEditingController(
        text: _format(charge.cancelledCost, 'TRY').replaceAll(',', ''));
    final confirmed = await showDialog<String>(
        context: context,
        builder: (context) => AlertDialog(
              title: const Text('مبلغ واقعی برگشت از فروشگاه'),
              content: TextField(
                  controller: controller,
                  key: const ValueKey('merchant-refund-input'),
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true)),
              actions: [
                TextButton(
                    onPressed: () => Navigator.pop(context),
                    child: const Text('لغو')),
                FilledButton(
                    key: const ValueKey('merchant-refund-confirm'),
                    onPressed: () => Navigator.pop(context, controller.text),
                    child: const Text('ثبت برگشت')),
              ],
            ));
    controller.dispose();
    if (!mounted || confirmed == null) return;
    _perform(
        'بازپرداخت واقعی فروشگاه ثبت شد.',
        () => _ledger.refundMerchant(
            requestId: _request,
            obligation: charge.id,
            receivedInto: _bank,
            amount: _parse(confirmed, 2),
            date: _date));
  }

  @override
  Widget build(BuildContext context) {
    final result = _ledger.report('TRY');
    final obligations = _ledger.obligations(_party);
    return Scaffold(
      appBar: AppBar(
          title: const Text('Cash Lens | آزمایش هستهٔ مالی جدید'),
          actions: [
            TextButton.icon(
                key: const ValueKey('audit'),
                onPressed: () => _perform(
                    'ممیزی مالی و SQLite موفق بود.', _ledger.verifyIntegrity),
                icon: const Icon(Icons.verified_outlined),
                label: const Text('ممیزی')),
            const SizedBox(width: 12),
          ]),
      body: Center(
          child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 1080),
              child: ListView(padding: const EdgeInsets.all(20), children: [
                Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                        color: CashLensTheme.tint,
                        borderRadius: BorderRadius.circular(14)),
                    child: const Text(
                        'محیط آزمایشی مستقل و قابل‌تغییر. هیچ اتصال به اطلاعات اصلی ندارد و با بستن پنجره پاک می‌شود. مقادیر پیشنهادی نمونه‌اند؛ خروجی‌ها از هسته محاسبه می‌شوند.')),
                const SizedBox(height: 16),
                Text('موجودی و سود',
                    style: Theme.of(context).textTheme.headlineSmall),
                const SizedBox(height: 10),
                Wrap(spacing: 10, runSpacing: 10, children: [
                  _metric(
                      'بانک', _ledger.balance(_bank), 'TRY', 'balance-bank'),
                  _metric('نقد', _ledger.balance(_cash), 'TRY', 'balance-cash'),
                  _metric('طرف حساب (منفی = اعتبار)', _ledger.balance(_party),
                      'TRY', 'balance-party'),
                  _metric('موجودی نزد واسط', _ledger.balance(_holding), 'TOMAN',
                      'balance-holding'),
                  _metric('سود مورد انتظار', result.expectedMargin, 'TRY',
                      'profit-expected'),
                  _metric('سود خرید قطعی', result.realizedMargin, 'TRY',
                      'profit-margin'),
                  _metric(
                      'سود خالص تبدیل', result.realizedFx, 'TRY', 'profit-fx'),
                  _metric('سود/زیان قطعی', result.realizedNet, 'TRY',
                      'profit-total'),
                  _metric(
                      'اعتبار استفاده‌نشده',
                      _ledger.availableCredit(_party),
                      'TRY',
                      'available-credit'),
                  _metric(
                      'هزینه لغوشدهٔ بازنگشته',
                      result.unrecoveredCancelledCost,
                      'TRY',
                      'unrecovered-cost'),
                ]),
                const SizedBox(height: 12),
                Text(_error ?? _notice,
                    key: const ValueKey('notice'),
                    style: TextStyle(
                        color: _error == null
                            ? CashLensTheme.positive
                            : CashLensTheme.negative,
                        fontWeight: FontWeight.w700)),
                const SizedBox(height: 16),
                _section(
                    '۱. موجودی اولیه', 'این عمل یک دفتر تازه و خالی می‌سازد.', [
                  _field('موجودی اولیه بانک (لیر)', _opening, 'opening-input'),
                  _action(
                      'شروع دوباره',
                      'reset',
                      () => _perform(
                          'دفتر آزمایشی از ابتدا ساخته شد.', _newLedger)),
                ]),
                const SizedBox(height: 10),
                _section('۲. ثبت خرید یا خدمت',
                    'یک خروج واقعی بانک، مبلغ فروش مستقل و سود خودکار.', [
                  _field('بهای خرید (لیر)', _cost, 'cost-input'),
                  _field('مبلغ توافقی (لیر)', _charge, 'charge-input'),
                  _action(
                      'ثبت خرید',
                      'purchase',
                      () => _perform(
                          'خرید و طلب ثبت شد.',
                          () => _ledger.purchase(
                              requestId: _request,
                              funding: _bank,
                              totalCost: _x(_cost),
                              shares: [
                                PurchaseShare(
                                    counterparty: _party,
                                    cost: _x(_cost),
                                    charge: _x(_charge))
                              ],
                              date: _date,
                              label: 'خرید نمونه'))),
                ]),
                const SizedBox(height: 10),
                _section(
                    '۳. دریافت از طرف حساب',
                    'قبل یا بعد از خرید قابل ثبت است. پرداخت مستقیم یا دوارزی را انتخاب کنید.',
                    [
                      _field('مبلغ تسویه یا اعتبار (لیر)', _paid, 'paid-input'),
                      _field('مبلغ واریزی به واسط (تومان)', _received,
                          'received-input'),
                      _action(
                          'دریافت از طریق واسط',
                          'receive-exchange',
                          () => _perform(
                              'پرداخت و نرخ توافقی ثبت شد.',
                              () => _ledger.exchange(
                                  requestId: _request,
                                  from: _party,
                                  to: _holding,
                                  sourceMinor: _x(_paid),
                                  destinationMinor: _y(_received),
                                  date: _date,
                                  label: 'پرداخت به حساب واسط'))),
                      _action(
                          'دریافت مستقیم به بانک',
                          'receive-direct',
                          () => _perform(
                              'دریافت مستقیم ثبت شد.',
                              () => _ledger.transfer(
                                  requestId: _request,
                                  from: _party,
                                  to: _bank,
                                  amount: _x(_paid),
                                  date: _date,
                                  label: 'پرداخت مستقیم'))),
                    ]),
                const SizedBox(height: 10),
                _section(
                    '۴. دریافت از حساب واسط',
                    'یک عملیات می‌تواند واریز به بانک و دریافت نقد را هم‌زمان ثبت کند. مبلغ واقعی هر سهم را وارد کنید.',
                    [
                      _field('سهم بانک (تومان)', _bankSource,
                          'settle-bank-source'),
                      _field('دریافتی بانک (لیر)', _bankReceived,
                          'settle-bank-received'),
                      _field(
                          'سهم نقد (تومان)', _cashSource, 'settle-cash-source'),
                      _field('دریافتی نقد (لیر)', _cashReceived,
                          'settle-cash-received'),
                      _action(
                          'ثبت تسویه واسط',
                          'settle',
                          () => _perform('تسویه و سود تبدیل ثبت شد.', () {
                                final bankSource = _y(_bankSource),
                                    bankReceived = _x(_bankReceived);
                                final cashSource = _y(_cashSource),
                                    cashReceived = _x(_cashReceived);
                                if ((bankSource == 0) != (bankReceived == 0) ||
                                    (cashSource == 0) != (cashReceived == 0)) {
                                  throw ArgumentError(
                                      'مبلغ مبدأ و مقصد هر سهم باید مشخص باشد.');
                                }
                                _ledger.exchangeSplit(
                                    requestId: _request,
                                    from: _holding,
                                    date: _date,
                                    label: 'تسویه حساب واسط',
                                    destinations: [
                                      if (bankSource != 0)
                                        ExchangeDestination(
                                            position: _bank,
                                            sourceMinor: bankSource,
                                            destinationMinor: bankReceived),
                                      if (cashSource != 0)
                                        ExchangeDestination(
                                            position: _cash,
                                            sourceMinor: cashSource,
                                            destinationMinor: cashReceived),
                                    ]);
                              })),
                    ]),
                const SizedBox(height: 10),
                _section(
                    'بازپرداخت اعتبار', 'اصل پول برگشتی درآمد یا هزینه نیست.', [
                  _field(
                      'مبلغ بازپرداخت (لیر)', _credit, 'return-credit-input'),
                  _action(
                      'پس دادن اعتبار',
                      'return-credit',
                      () => _perform(
                          'اعتبار با تراکنش واقعی بازگردانده شد.',
                          () => _ledger.returnCredit(
                              requestId: _request,
                              funding: _bank,
                              counterparty: _party,
                              amount: _x(_credit),
                              date: _date))),
                ]),
                const SizedBox(height: 18),
                Text('خریدها و وضعیت تسویه',
                    style: Theme.of(context).textTheme.titleLarge),
                if (obligations.isEmpty)
                  const Padding(
                      padding: EdgeInsets.all(12),
                      child: Text('هنوز خریدی ثبت نشده.')),
                for (final charge in obligations)
                  Card(
                      child: ListTile(
                    title: Text(
                        'خرید #${charge.id} • توافق: ${_format(charge.charge, 'TRY')} لیر'),
                    subtitle: Text(
                        'مانده طلب: ${_format(charge.outstanding, 'TRY')} | سود قطعی: ${_format(charge.realizedMargin, 'TRY')}${charge.cancelled ? ' | لغوشده' : ''}'),
                    trailing: Wrap(spacing: 8, children: [
                      if (!charge.cancelled && !charge.corrected)
                        TextButton(
                            key: ValueKey('cancel-${charge.id}'),
                            onPressed: () => _perform(
                                'خرید لغو شد؛ پرداخت‌ها به اعتبار برگشتند.',
                                () => _ledger.cancelObligation(
                                    requestId: _request,
                                    obligation: charge.id,
                                    date: _date)),
                            child: const Text('لغو خرید')),
                      if (charge.cancelledCost > 0)
                        TextButton(
                            key: ValueKey('merchant-refund-${charge.id}'),
                            onPressed: () => _merchantRefund(charge),
                            child: const Text('برگشت فروشگاه')),
                    ]),
                  )),
                const SizedBox(height: 18),
                Text('گردش واقعی بانک',
                    style: Theme.of(context).textTheme.titleLarge),
                for (final entry in _ledger.accountStatement(_bank))
                  Card(
                      child: ListTile(
                    title: Text(entry.label.isEmpty ? entry.kind : entry.label),
                    subtitle: Text('عملیات #${entry.operationId}'),
                    trailing: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Text('${_format(entry.amount, 'TRY')} لیر',
                              style:
                                  const TextStyle(fontWeight: FontWeight.w700)),
                          Text('مانده: ${_format(entry.balanceAfter, 'TRY')}'),
                        ]),
                  )),
                const SizedBox(height: 24),
              ]))),
    );
  }
}
