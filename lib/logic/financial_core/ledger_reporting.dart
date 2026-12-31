part of 'ledger.dart';

enum ReportGrouping { day, month, year }

/// Flow-only values; gross earnings include realized trade and FX result.
/// Expected margin and balances are positions, not additive period flows.
class ReportFlow {
  const ReportFlow({
    required this.income,
    required this.expense,
    required this.margin,
    required this.fx,
    required this.fees,
  });
  final int income, expense, margin, fx, fees;
  int get earnings => MinorUnits.sum([income, margin, fx]);
  int get net => MinorUnits.sum([income, margin, fx, -expense]);
}

class ReportBucket {
  const ReportBucket(this.from, this.toExclusive, this.flow);
  final DateTime from, toExclusive;
  final ReportFlow flow;
}

class ReportCategoryFlow {
  const ReportCategoryFlow(this.categoryId, this.flow);
  final int? categoryId;
  final ReportFlow flow;
}

class LedgerAnalytics {
  const LedgerAnalytics({
    required this.report,
    required this.previousReport,
    required this.positions,
    required this.categories,
    required this.buckets,
    required this.categoryFlows,
    required this.grouping,
  });
  final FinancialReport report, previousReport;
  final PositionSummary? positions;
  final List<LedgerCategory> categories;
  final List<ReportBucket> buckets;
  final List<ReportCategoryFlow> categoryFlows;
  final ReportGrouping grouping;
}

class _Flow {
  BigInt income = BigInt.zero,
      expense = BigInt.zero,
      margin = BigInt.zero,
      fx = BigInt.zero,
      fees = BigInt.zero;

  void add(String kind, int value) {
    final amount = BigInt.from(value);
    switch (kind) {
      case 'income':
        income -= amount;
        break;
      case 'expense':
        expense += amount;
        break;
      case 'margin':
        margin += amount;
        break;
      case 'fx':
        fx += amount;
        break;
      case 'fxFee':
        fees += amount;
        fx -= amount;
        break;
      default:
        throw StateError('Unsupported report flow');
    }
  }

  ReportFlow freeze() => ReportFlow(
      income: MinorUnits.checked(income),
      expense: MinorUnits.checked(expense),
      margin: MinorUnits.checked(margin),
      fx: MinorUnits.checked(fx),
      fees: MinorUnits.checked(fees));
}

extension LedgerReporting on FinancialLedger {
  /// Read-only historical flows for a single currency; report and charts
  /// reconcile to the same exact monetary values, including corrections.
  /// Local calendar buckets use the selected period boundaries, never
  /// implicit conversions or unpriced totals.
  LedgerAnalytics analytics(String code,
      {required DateTime from,
      required DateTime toExclusive,
      required DateTime previousFrom,
      required DateTime previousToExclusive,
      int? category}) {
    final cur = currency(code).code;
    if (!from.isBefore(toExclusive) ||
        !previousFrom.isBefore(previousToExclusive) ||
        previousToExclusive.isAfter(from)) {
      throw ArgumentError('Invalid report or comparison range');
    }
    final categoryList = categories(includeArchived: true);
    if (category != null && !categoryList.any((c) => c.id == category)) {
      throw ArgumentError('Unknown report category');
    }
    // Limit graph complexity while retaining all exact values. Long periods
    // use years rather than rendering hundreds of daily/monthly bars.
    final start = from.toLocal();
    final end = toExclusive.toLocal();
    final months = (end.year - start.year) * 12 + end.month - start.month;
    final grouping = end.difference(start).inDays <= 62
        ? ReportGrouping.day
        : months <= 36
            ? ReportGrouping.month
            : ReportGrouping.year;
    DateTime key(DateTime value) {
      final local = value.toLocal();
      return switch (grouping) {
        ReportGrouping.day => DateTime(local.year, local.month, local.day),
        ReportGrouping.month => DateTime(local.year, local.month),
        ReportGrouping.year => DateTime(local.year),
      };
    }

    DateTime next(DateTime value) => switch (grouping) {
          ReportGrouping.day =>
            DateTime(value.year, value.month, value.day + 1),
          ReportGrouping.month => DateTime(value.year, value.month + 1),
          ReportGrouping.year => DateTime(value.year + 1),
        };
    final flows = <DateTime, _Flow>{};
    for (var period = key(start); period.isBefore(end); period = next(period)) {
      flows[period] = _Flow();
      if (flows.length > 250) {
        throw ArgumentError('Report interval is too long');
      }
    }
    String filter(String categoryColumn) =>
        category == null ? '' : 'AND $categoryColumn=?';
    List<Object?> args() => [
          cur,
          from.toUtc().millisecondsSinceEpoch,
          toExclusive.toUtc().millisecondsSinceEpoch,
          if (category != null) category,
        ];
    final categoryTotals = <int?, _Flow>{};
    // Do not SQL-SUM integer money: bounded exact arithmetic is performed
    // with BigInt so mixed corrections cannot overflow intermediate sums.
    final rows = _db.select('''
      SELECT o.effective_ms AS ms,o.category_id AS category,
        p.internal_role AS kind,p.amount AS amount
      FROM posting p JOIN operation o ON o.id=p.operation_id
      WHERE p.currency=? AND o.effective_ms>=? AND o.effective_ms<?
        AND p.internal_role IN ('income','expense','fxFee')
        ${filter('o.category_id')}
      UNION ALL
      SELECT o.effective_ms AS ms,p.category_id AS category,
        p.kind AS kind,p.amount AS amount
      FROM profit_event p JOIN operation o ON o.id=p.operation_id
      WHERE p.currency=? AND o.effective_ms>=? AND o.effective_ms<?
        ${filter('p.category_id')}
      ''', [...args(), ...args()]);
    for (final row in rows) {
      final date =
          DateTime.fromMillisecondsSinceEpoch(row['ms'] as int, isUtc: true);
      final kind = row['kind'] as String;
      final amount = row['amount'] as int;
      flows[key(date)]!.add(kind, amount);
      categoryTotals
          .putIfAbsent(row['category'] as int?, _Flow.new)
          .add(kind, amount);
    }
    final buckets = [
      for (final entry in flows.entries)
        ReportBucket(
            entry.key.isBefore(start) ? start : entry.key,
            next(entry.key).isAfter(end) ? end : next(entry.key),
            entry.value.freeze())
    ];
    final totals =
        report(cur, from: from, toExclusive: toExclusive, category: category);
    // Keep trend and direct report semantics synchronized. A reporting
    // regression must fail visibly instead of displaying inconsistent totals.
    if (MinorUnits.sum(buckets.map((b) => b.flow.income)) != totals.income ||
        MinorUnits.sum(buckets.map((b) => b.flow.expense)) != totals.expense ||
        MinorUnits.sum(buckets.map((b) => b.flow.margin)) !=
            totals.realizedMargin ||
        MinorUnits.sum(buckets.map((b) => b.flow.fx)) != totals.realizedFx ||
        MinorUnits.sum(buckets.map((b) => b.flow.fees)) != totals.fxFees) {
      throw StateError('Report flows do not reconcile');
    }
    final analytics = LedgerAnalytics(
      report: totals,
      previousReport: report(cur,
          from: previousFrom,
          toExclusive: previousToExclusive,
          category: category),
      positions: positions()[cur],
      categories: categoryList,
      buckets: buckets,
      categoryFlows: [
        for (final entry in categoryTotals.entries)
          ReportCategoryFlow(entry.key, entry.value.freeze())
      ],
      grouping: grouping,
    );
    // Report fields may each fit the permitted money range while combined
    // earnings, net flows, or net assets overflow. Force every derived value
    // consumed by the report screen to be checked in the ledger worker, not
    // lazily during Flutter's widget build.
    for (final summary in [analytics.report, analytics.previousReport]) {
      MinorUnits.validate(summary.realizedEarnings);
      MinorUnits.validate(summary.realizedNet);
    }
    for (final flow in [
      ...analytics.buckets.map((bucket) => bucket.flow),
      ...analytics.categoryFlows.map((category) => category.flow),
    ]) {
      MinorUnits.validate(flow.earnings);
      MinorUnits.validate(flow.net);
    }
    if (analytics.positions case final position?) {
      MinorUnits.validate(position.net);
    }
    return analytics;
  }
}
