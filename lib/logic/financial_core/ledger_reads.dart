part of 'ledger.dart';

class LedgerAccount {
  const LedgerAccount(
      {required this.id,
      required this.name,
      required this.kind,
      required this.archived,
      required this.balances,
      this.hasHistory = false,
      this.estimates = const {},
      this.defaultCurrency,
      this.categoryId});
  final int id;
  final String name;
  final AccountKind kind;
  final bool archived;
  final bool hasHistory;
  final Map<String, int> balances;
  final Map<String, BalanceEstimate> estimates;
  final String? defaultCurrency;
  final int? categoryId;
}

/// Indicative display only; never changes a posting or report.
class BalanceEstimate {
  const BalanceEstimate(
      {required this.currency,
      required this.minor,
      required this.date,
      required this.rate});
  final String currency;
  final int minor;
  final DateTime date;
  final ExactExchangeRate rate;
}

class PositionSummary {
  const PositionSummary(
      {required this.owned, required this.receivable, required this.payable});
  final int owned;
  final int receivable;
  final int payable;
  int get net => MinorUnits.sum([owned, receivable, -payable]);
}

class LedgerCategory {
  const LedgerCategory(this.id, this.name, this.archived);
  final int id;
  final String name;
  final bool archived;
}

class AllocationDetail {
  const AllocationDetail(
      {required this.id,
      required this.operation,
      required this.creditOperation,
      required this.obligation,
      required this.chargeOperation,
      required this.amount,
      required this.realizedMargin,
      required this.beneficiary,
      required this.currency,
      this.reversedBy});
  final int id;
  final int operation;
  final int creditOperation;
  final int obligation;
  final int chargeOperation;
  final int amount;
  final int realizedMargin;
  final int beneficiary;
  final String currency;
  final int? reversedBy;
}

/// Amounts recorded by this exact cancellation, not the current cumulative
/// state of the original purchase obligation.
class CancellationDetail {
  const CancellationDetail({
    required this.obligation,
    required this.cost,
    required this.charge,
  });
  final int obligation;
  final int cost;
  final int charge;
}

class OperationDetails {
  const OperationDetails(
      {required this.id,
      required this.kind,
      required this.label,
      this.description = '',
      required this.date,
      required this.postings,
      required this.charges,
      required this.allocations,
      required this.exchanges,
      this.cancellation,
      this.categoryId,
      this.reverses,
      this.reversedBy});
  final int id;
  final String kind;
  final String label;
  final String description;
  final DateTime date;
  final List<JournalPosting> postings;
  final List<ObligationStatus> charges;
  final List<AllocationDetail> allocations;
  final List<ExchangeDetails> exchanges;
  final CancellationDetail? cancellation;
  final int? categoryId;
  final int? reverses;
  final int? reversedBy;
}

class StatementEntry {
  const StatementEntry({
    required this.operationId,
    required this.kind,
    required this.label,
    required this.date,
    required this.amount,
    required this.balanceAfter,
    this.purchaseCost,
    this.categoryId,
    this.reversesOperation,
  });
  final int operationId;
  final String kind;
  final String label;
  final DateTime date;
  final int amount;
  final int balanceAfter;

  /// Original cost of this counterparty's own purchase shares, before margin.
  final int? purchaseCost;
  final int? categoryId;
  final int? reversesOperation;
}

// Both statement readers use the same projection, including linked operations
// with no monetary posting. The full reader remains the exact reference path.
const _statementEventsSql = '''
      WITH position_bucket AS (
        SELECT id FROM bucket WHERE account_id=? AND currency=?
      ), linked_events AS (
        SELECT a.operation_id AS operation_id
          FROM allocation a JOIN obligation q ON q.id=a.obligation_id
          WHERE q.bucket_id IN (SELECT id FROM position_bucket)
        UNION
        SELECT a.reversed_by AS operation_id
          FROM allocation a JOIN obligation q ON q.id=a.obligation_id
          WHERE q.bucket_id IN (SELECT id FROM position_bucket) AND a.reversed_by IS NOT NULL
        UNION
        SELECT c.operation_id
          FROM charge_cancellation c JOIN obligation q ON q.id=c.obligation_id
          WHERE q.bucket_id IN (SELECT id FROM position_bucket)
      )
      SELECT o.*,p.amount,p.id AS posting_order
        FROM posting p JOIN operation o ON o.id=p.operation_id
        WHERE p.bucket_id IN (SELECT id FROM position_bucket)
      UNION ALL
      SELECT o.*,0 AS amount,0 AS posting_order
        FROM linked_events e JOIN operation o ON o.id=e.operation_id
        WHERE NOT EXISTS (
          SELECT 1 FROM posting p WHERE p.operation_id=o.id
          AND p.bucket_id IN (SELECT id FROM position_bucket))
''';

/// Read projections for an eventual UI adapter. No user-facing screen is
/// switched to the new ledger until the legacy transition is designed.
extension FinancialLedgerReads on FinancialLedger {
  List<CurrencySpec> currencies() => List.unmodifiable(_db
      .select('SELECT * FROM currency ORDER BY code')
      .map((row) => CurrencySpec(
          code: row['code'] as String,
          name: row['name'] as String,
          exponent: row['exponent'] as int)));

  List<LedgerCategory> categories({bool includeArchived = false}) =>
      List.unmodifiable(_db
          .select(
              'SELECT * FROM category ${includeArchived ? '' : 'WHERE archived=0'} ORDER BY name,id')
          .map((row) => LedgerCategory(
              row['id'] as int, row['name'] as String, row['archived'] == 1)));

  void archiveCategory(int category) => _atomic(() {
        if (_db
            .select('SELECT id FROM category WHERE id=?', [category]).isEmpty) {
          throw ArgumentError('Unknown category');
        }
        _db.execute('UPDATE category SET archived=1 WHERE id=?', [category]);
      });

  List<LedgerAccount> accounts(
          {bool includeArchived = false, bool includeEstimates = false}) =>
      List.unmodifiable(_db
          .select(
              'SELECT * FROM ledger_account ${includeArchived ? '' : 'WHERE archived=0'} ORDER BY name,id')
          .map((row) {
        final id = row['id'] as int;
        final balances = <String, int>{};
        for (final b in _db.select(
            'SELECT currency FROM bucket WHERE account_id=? ORDER BY currency',
            [id])) {
          final code = b['currency'] as String;
          balances[code] = balance(AccountPosition(id, code));
        }
        return LedgerAccount(
            id: id,
            name: row['name'] as String,
            kind: AccountKind.values.byName(row['kind'] as String),
            archived: row['archived'] == 1,
            hasHistory: _hasAccountHistory(id),
            balances: Map.unmodifiable(balances),
            estimates: includeEstimates
                ? Map.unmodifiable({
                    for (final entry in balances.entries)
                      if (entry.value != 0 &&
                          defaultCurrency != null &&
                          entry.key != defaultCurrency)
                        if (_estimate(
                                id, entry.key, entry.value, defaultCurrency!)
                            case final v?)
                          entry.key: v
                  })
                : const {},
            defaultCurrency: row['default_currency'] as String?,
            categoryId: row['category_id'] as int?);
      }));

  /// Latest non-reversed direct exchange touching this account's actual
  /// currency bucket. No external rate or guessed cross-rate is used.
  BalanceEstimate? _estimate(
      int account, String source, int amount, String target) {
    final rows = _db.select("""
      SELECT o.effective_ms,
        CASE WHEN s.account_id=? AND s.currency=? THEN e.source_minor ELSE e.destination_minor END AS from_minor,
        CASE WHEN s.account_id=? AND s.currency=? THEN e.destination_minor ELSE e.source_minor END AS to_minor
      FROM exchange_leg e
      JOIN operation o ON o.id=e.operation_id
      JOIN bucket s ON s.id=e.source_bucket
      JOIN bucket d ON d.id=e.destination_bucket
      WHERE ((s.account_id=? AND s.currency=? AND d.currency=?) OR
             (d.account_id=? AND d.currency=? AND s.currency=?))
        AND NOT EXISTS(SELECT 1 FROM operation rev WHERE rev.reverses_id=o.id)
      ORDER BY o.effective_ms DESC,o.id DESC,e.id DESC LIMIT 1
      """, [
      account,
      source,
      account,
      source,
      account,
      source,
      target,
      account,
      source,
      target
    ]);
    if (rows.isEmpty) return null;
    final r = rows.single;
    final from = r['from_minor'] as int, to = r['to_minor'] as int;
    // An estimate must not prevent opening an otherwise valid financial diary.
    try {
      return BalanceEstimate(
          currency: target,
          minor: MinorUnits.roundedRatio(
              BigInt.from(amount) * BigInt.from(to), BigInt.from(from)),
          date: DateTime.fromMillisecondsSinceEpoch(r['effective_ms'] as int,
              isUtc: true),
          rate: ExactExchangeRate(
              source: currency(source),
              destination: currency(target),
              sourceMinor: from,
              destinationMinor: to));
    } on RangeError {
      return null;
    }
  }

  Map<String, PositionSummary> positions() {
    final owned = <String, List<int>>{},
        receivable = <String, List<int>>{},
        payable = <String, List<int>>{};
    for (final account in accounts(includeArchived: true)) {
      account.balances.forEach((code, amount) {
        if (account.kind == AccountKind.owned) {
          owned.putIfAbsent(code, () => []).add(amount);
        } else if (amount >= 0) {
          receivable.putIfAbsent(code, () => []).add(amount);
        } else {
          payable.putIfAbsent(code, () => []).add(-amount);
        }
      });
    }
    return Map.unmodifiable({
      for (final code in {...owned.keys, ...receivable.keys, ...payable.keys})
        code: PositionSummary(
            owned: MinorUnits.sum(owned[code] ?? []),
            receivable: MinorUnits.sum(receivable[code] ?? []),
            payable: MinorUnits.sum(payable[code] ?? []))
    });
  }

  /// Validate file integrity and financial invariants. Useful for future
  /// backup/restore and migration checks; never mutate a ledger during audit.
  void verifyIntegrity() {
    if (_db
            .select('PRAGMA integrity_check')
            .any((r) => r.values.single != 'ok') ||
        _db.select('PRAGMA foreign_key_check').isNotEmpty) {
      throw StateError('SQLite integrity or foreign key check failed');
    }
    final sums = <(int, String), BigInt>{};
    for (final p
        in _db.select('SELECT operation_id,currency,amount FROM posting')) {
      final key = (p['operation_id'] as int, p['currency'] as String);
      sums.update(key, (v) => v + BigInt.from(p['amount'] as int),
          ifAbsent: () => BigInt.from(p['amount'] as int));
    }
    if (sums.values.any((v) => v != BigInt.zero)) {
      throw StateError('Unbalanced operation');
    }
    _auditMetadata();
    for (final q in _db.select('SELECT * FROM obligation')) {
      final id = q['id'] as int;
      final (cost, charge) = _remainingChargeAmounts(q);
      final allocated = _allocated(id);
      if (cost < 0 ||
          charge < 0 ||
          allocated > charge ||
          ((q['cancelled_by'] != null || q['corrected_by'] != null) &&
              allocated != 0)) {
        throw StateError('Invalid obligation or allocation');
      }
      if (charge > 0 &&
          q['corrected_by'] == null &&
          q['cancelled_by'] == null &&
          _activeMargin(id) !=
              MinorUnits.proportional(
                  MinorUnits.sum([charge, -cost]), allocated, charge)) {
        throw StateError('Margin does not reconcile to the settlement portion');
      }
    }
    for (final c in _db.select('SELECT id,reversed_by FROM credit')) {
      if (c['reversed_by'] == null) {
        _creditRemaining(c['id'] as int);
      } else {
        for (final table in ['allocation', 'credit_use']) {
          if (_db.select(
              'SELECT id FROM $table WHERE credit_id=? AND reversed_by IS NULL',
              [c['id']]).isNotEmpty) {
            throw StateError('Reversed credit still has a consumer');
          }
        }
      }
    }
    if (_db.select("""
      SELECT a.id FROM allocation a JOIN credit c ON c.id=a.credit_id
      JOIN obligation q ON q.id=a.obligation_id
      WHERE a.reversed_by IS NULL AND c.bucket_id!=q.bucket_id
      """).isNotEmpty) {
      throw StateError('Cross-account allocation');
    }
    for (final b in _db.select('SELECT id FROM bucket')) {
      final bucket = _bucketById(b['id'] as int);
      _validateBucketPosition(bucket);
      accountStatement(AccountPosition(bucket.account, bucket.currency));
    }
  }

  /// Inspect the original operation, its visible and internal postings,
  /// related charges, later credit allocations and exact currency legs.
  OperationDetails operationDetails(int operation) {
    final rows = _db.select('SELECT * FROM operation WHERE id=?', [operation]);
    if (rows.isEmpty) throw ArgumentError('Unknown operation');
    final row = rows.single;
    final chargePositions = _db.select("""
      SELECT DISTINCT b.account_id,b.currency FROM obligation q JOIN bucket b ON b.id=q.bucket_id
      WHERE q.operation_id=? OR q.cancelled_by=? OR q.corrected_by=? OR q.id IN(
        SELECT obligation_id FROM charge_cancellation WHERE operation_id=?
      )
      """, [operation, operation, operation, operation]);
    final chargeIds = _db
        .select("""
      SELECT q.id FROM obligation q WHERE q.operation_id=? OR q.cancelled_by=? OR q.corrected_by=? OR q.id IN(
        SELECT obligation_id FROM charge_cancellation WHERE operation_id=?
      )
      """, [operation, operation, operation, operation])
        .map((r) => r['id'] as int)
        .toSet();
    final charges = <ObligationStatus>[];
    for (final p in chargePositions) {
      charges.addAll(obligations(
              AccountPosition(p['account_id'] as int, p['currency'] as String))
          .where((q) => chargeIds.contains(q.id)));
    }
    final allocations = _db
        .select("""
      SELECT a.*,c.operation_id AS credit_operation,q.operation_id AS charge_operation,
             b.account_id AS beneficiary,b.currency
      FROM allocation a JOIN credit c ON c.id=a.credit_id JOIN obligation q ON q.id=a.obligation_id
      JOIN bucket b ON b.id=q.bucket_id
      WHERE a.operation_id=? OR a.reversed_by=? OR c.operation_id=? OR q.operation_id=?
      ORDER BY a.id
      """, [operation, operation, operation, operation])
        .map((a) => AllocationDetail(
            id: a['id'] as int,
            operation: a['operation_id'] as int,
            creditOperation: a['credit_operation'] as int,
            obligation: a['obligation_id'] as int,
            chargeOperation: a['charge_operation'] as int,
            amount: a['amount'] as int,
            realizedMargin: a['margin'] as int,
            beneficiary: a['beneficiary'] as int,
            currency: a['currency'] as String,
            reversedBy: a['reversed_by'] as int?))
        .toList();
    final reversal =
        _db.select('SELECT id FROM operation WHERE reverses_id=?', [operation]);
    final cancellation = _db.select(
        'SELECT obligation_id,cost_minor,charge_minor FROM charge_cancellation WHERE operation_id=?',
        [operation]);
    return OperationDetails(
        id: operation,
        kind: row['kind'] as String,
        label: row['label'] as String,
        description: _db.select(
                'SELECT description FROM operation_description WHERE operation_id=?',
                [
                  operation
                ]).firstOrNull?['description'] as String? ??
            '',
        date: DateTime.fromMillisecondsSinceEpoch(row['effective_ms'] as int,
            isUtc: true),
        postings: postings(operation),
        charges: List.unmodifiable(charges),
        allocations: List.unmodifiable(allocations),
        exchanges: exchangeLegs(operation),
        cancellation: cancellation.isEmpty
            ? null
            : CancellationDetail(
                obligation: cancellation.single['obligation_id'] as int,
                cost: cancellation.single['cost_minor'] as int,
                charge: cancellation.single['charge_minor'] as int),
        categoryId: row['category_id'] as int?,
        reverses: row['reverses_id'] as int?,
        reversedBy: reversal.isEmpty ? null : reversal.single['id'] as int);
  }

  // One bounded query for the visible page, not a detail request per row.
  // The funding account has no matching beneficiary bucket: its debit is
  // already the cost. Do not use remaining costs after a later cancellation.
  Map<int, int> _statementPurchaseCosts(AccountPosition position, String code,
      {Iterable<int>? operationIds}) {
    final ids = operationIds?.toList();
    if (ids != null && ids.isEmpty) return const {};
    final filter = ids == null
        ? ''
        : ' AND q.operation_id IN (${List.filled(ids.length, '?').join(',')})';
    return {
      for (final row in _db.select('''
        SELECT q.operation_id, SUM(q.cost_minor) AS cost
        FROM obligation q JOIN bucket b ON b.id=q.bucket_id
        WHERE b.account_id=? AND b.currency=? $filter
        GROUP BY q.operation_id
      ''', [position.account, code, ...?ids]))
        row['operation_id'] as int: MinorUnits.validate(row['cost'] as int),
    };
  }

  /// Fetch only one page from SQLite, retaining the running balance of the
  /// entire chronological history even when a search hides earlier entries.
  /// On SQLite integer overflow, use the original BigInt aggregation path.
  ({List<StatementEntry> rows, int page, int pages, int count})
      accountStatementPage(AccountPosition position,
          {int page = 1,
          int pageSize = 50,
          bool Function(String kind, String label)? matches}) {
    if (pageSize < 1 || pageSize > 500) {
      throw ArgumentError.value(pageSize, 'pageSize');
    }
    final requested = math.max(1, page);
    _account(position.account);
    final code = currency(position.currency).code;
    if (matches != null) {
      _db.createFunction(
        functionName: 'statement_matches',
        argumentCount: const sqlite.AllowedArgumentCount(2),
        deterministic: true,
        function: (args) =>
            matches(args[0] as String, args[1] as String) ? 1 : 0,
      );
    }
    try {
      // The most common path is an unfiltered page. Count operations and
      // aggregate only the requested slice; the balance at its latest row
      // includes all earlier postings, not merely those on this page.
      if (matches == null) {
        final count = _db.select('''
          SELECT COUNT(DISTINCT id) AS total FROM ($_statementEventsSql)
        ''', [position.account, code]).single['total'] as int;
        if (count == 0) return (rows: [], page: 1, pages: 1, count: 0);
        final pages = (count + pageSize - 1) ~/ pageSize;
        final selected = requested.clamp(1, pages);
        final rows = _db.select('''
          SELECT id,kind,label,effective_ms,category_id,reverses_id,
            SUM(amount) AS amount FROM ($_statementEventsSql)
          GROUP BY id ORDER BY effective_ms DESC,id DESC LIMIT ? OFFSET ?
        ''', [position.account, code, pageSize, (selected - 1) * pageSize]);
        final latest = rows.first;
        var runningBalance = selected == 1
            ? balance(position)
            : MinorUnits.validate(_db.select('''
              SELECT COALESCE(SUM(p.amount),0) AS balance_after
              FROM posting p JOIN operation o ON o.id=p.operation_id
              JOIN bucket b ON b.id=p.bucket_id
              WHERE b.account_id=? AND b.currency=? AND
                (o.effective_ms < ? OR (o.effective_ms=? AND o.id<=?))
            ''', [
                position.account,
                code,
                latest['effective_ms'],
                latest['effective_ms'],
                latest['id']
              ]).single['balance_after'] as int);
        final costs = _statementPurchaseCosts(position, code,
            operationIds: rows
                .where((row) => row['kind'] == 'charge')
                .map((row) => row['id'] as int));
        final result = <StatementEntry>[];
        for (final row in rows) {
          final change = MinorUnits.validate(row['amount'] as int);
          result.add(StatementEntry(
              operationId: row['id'] as int,
              kind: row['kind'] as String,
              label: row['label'] as String,
              date: DateTime.fromMillisecondsSinceEpoch(
                  row['effective_ms'] as int,
                  isUtc: true),
              amount: change,
              balanceAfter: runningBalance,
              purchaseCost: costs[row['id'] as int],
              categoryId: row['category_id'] as int?,
              reversesOperation: row['reverses_id'] as int?));
          runningBalance = MinorUnits.sum([runningBalance, -change]);
        }
        return (
          rows: List.unmodifiable(result),
          page: selected,
          pages: pages,
          count: count
        );
      }
      final rows = _db.select('''
        WITH events AS ($_statementEventsSql),
        grouped AS (
          SELECT id,kind,label,effective_ms,category_id,reverses_id,
            SUM(amount) AS amount
          FROM events GROUP BY id
        ), running AS (
          SELECT *, SUM(amount) OVER (
            ORDER BY effective_ms,id ROWS UNBOUNDED PRECEDING
          ) AS balance_after FROM grouped
        ), bounded AS (
          SELECT *, MAX(ABS(amount)) OVER () AS max_delta,
            MAX(ABS(balance_after)) OVER () AS max_balance FROM running
        ), ranked AS (
          SELECT *, ROW_NUMBER() OVER (ORDER BY effective_ms DESC,id DESC)
            AS row_num, COUNT(*) OVER () AS total
          FROM bounded WHERE statement_matches(kind,label)=1
        ), paged AS (
          SELECT *, MIN(?, MAX(1,(total+?-1)/?)) AS selected_page
          FROM ranked
        )
        SELECT * FROM paged
        WHERE row_num>(selected_page-1)*? AND row_num<=selected_page*?
        ORDER BY row_num
      ''', [
        position.account,
        code,
        requested,
        pageSize,
        pageSize,
        pageSize,
        pageSize
      ]);
      if (rows.isEmpty) return (rows: [], page: 1, pages: 1, count: 0);
      MinorUnits.validate(rows.first['max_delta'] as int);
      MinorUnits.validate(rows.first['max_balance'] as int);
      final count = rows.first['total'] as int;
      final costs = _statementPurchaseCosts(position, code,
          operationIds: rows
              .where((row) => row['kind'] == 'charge')
              .map((row) => row['id'] as int));
      return (
        rows: List.unmodifiable(rows.map((row) => StatementEntry(
              operationId: row['id'] as int,
              kind: row['kind'] as String,
              label: row['label'] as String,
              date: DateTime.fromMillisecondsSinceEpoch(
                  row['effective_ms'] as int,
                  isUtc: true),
              amount: MinorUnits.validate(row['amount'] as int),
              balanceAfter: MinorUnits.validate(row['balance_after'] as int),
              purchaseCost: costs[row['id'] as int],
              categoryId: row['category_id'] as int?,
              reversesOperation: row['reverses_id'] as int?,
            ))),
        page: rows.first['selected_page'] as int,
        pages: (count + pageSize - 1) ~/ pageSize,
        count: count,
      );
    } on sqlite.SqliteException catch (error) {
      if (!error.message.contains('integer overflow')) rethrow;
      final rows = accountStatement(position)
          .where((r) => matches == null || matches(r.kind, r.label))
          .toList();
      final pages = math.max(1, (rows.length + pageSize - 1) ~/ pageSize);
      final selected = requested.clamp(1, pages);
      return (
        rows: rows.skip((selected - 1) * pageSize).take(pageSize).toList(),
        page: selected,
        pages: pages,
        count: rows.length,
      );
    }
  }

  /// One visible statement row per real operation in this account/currency,
  /// despite multiple postings (e.g. a split charge). Linked settlements
  /// without a posting on this position appear as zero-delta audit rows, not
  /// artificial postings. Date ranges preserve the preceding running balance.
  /// Ordering is effective date then operation ID.
  List<StatementEntry> accountStatement(AccountPosition position,
      {DateTime? from, DateTime? toExclusive, bool newestFirst = true}) {
    _account(position.account);
    final code = currency(position.currency).code;
    final rows = _db.select(
        '$_statementEventsSql ORDER BY effective_ms,id,posting_order',
        [position.account, code]);
    final fromMs = from?.toUtc().millisecondsSinceEpoch;
    final toMs = toExclusive?.toUtc().millisecondsSinceEpoch;
    final costs = _statementPurchaseCosts(position, code);
    final result = <StatementEntry>[];
    int balance = 0;
    sqlite.Row? pending;
    var delta = BigInt.zero;
    void finish() {
      final row = pending;
      if (row == null) return;
      final change = MinorUnits.checked(delta);
      balance = MinorUnits.sum([balance, change]);
      final ms = row['effective_ms'] as int;
      if ((fromMs == null || ms >= fromMs) && (toMs == null || ms < toMs)) {
        result.add(StatementEntry(
            operationId: row['id'] as int,
            kind: row['kind'] as String,
            label: row['label'] as String,
            date: DateTime.fromMillisecondsSinceEpoch(ms, isUtc: true),
            amount: change,
            balanceAfter: balance,
            purchaseCost: costs[row['id'] as int],
            categoryId: row['category_id'] as int?,
            reversesOperation: row['reverses_id'] as int?));
      }
    }

    for (final row in rows) {
      if (pending?['id'] != row['id']) {
        finish();
        pending = row;
        delta = BigInt.zero;
      }
      delta += BigInt.from(row['amount'] as int);
    }
    finish();
    return List.unmodifiable(newestFirst ? result.reversed : result);
  }
}
