import 'dart:math' as math;

import 'package:sqlite3/sqlite3.dart' as sqlite;

import 'ledger_schema.dart';
import 'money.dart';

export 'money.dart';

part 'ledger_settlement.dart';
part 'ledger_exchange.dart';
part 'ledger_reads.dart';
part 'ledger_audit.dart';
part 'ledger_reporting.dart';

enum AccountKind { owned, counterparty }

enum _Role {
  opening,
  income,
  expense,
  conversion,
  tradeCost,
  tradeCharge,
  fxFee
}

class AccountPosition {
  const AccountPosition(this.account, this.currency);
  final int account;
  final String currency;
}

class TransferDestination {
  const TransferDestination(this.position, this.amount);
  final AccountPosition position;
  final int amount;
}

class JournalPosting {
  const JournalPosting({
    required this.currency,
    required this.amount,
    this.account,
    this.internalRole,
  });
  final String currency;
  final int amount;
  final int? account;
  final String? internalRole;
}

class FinancialReport {
  const FinancialReport({
    required this.income,
    required this.expense,
    required this.expectedMargin,
    required this.realizedMargin,
    required this.realizedFx,
    required this.unrecoveredCancelledCost,
    required this.tradeCost,
    required this.tradeCharge,
    required this.fxFees,
  });
  final int income;
  final int expense;
  final int expectedMargin;
  final int realizedMargin;
  final int realizedFx;
  final int unrecoveredCancelledCost;
  final int tradeCost;
  final int tradeCharge;
  final int fxFees;

  /// Direct receipts plus realized trade/FX result, before ordinary expenses.
  /// Expected margin, transfers and opening balances are deliberately excluded.
  int get realizedEarnings =>
      MinorUnits.sum([income, realizedMargin, realizedFx]);

  int get realizedNet => MinorUnits.sum([
        income,
        -expense,
        realizedMargin,
        realizedFx,
      ]);
}

class _Bucket {
  const _Bucket(this.id, this.account, this.currency, this.kind);
  final int id;
  final int account;
  final String currency;
  final AccountKind kind;
}

class _Line {
  _Line.bucket(_Bucket bucket, this.amount)
      : currency = bucket.currency,
        bucketId = bucket.id,
        role = null;
  _Line.internal(this.currency, this.role, this.amount) : bucketId = null;

  final String currency;
  final int amount;
  final int? bucketId;
  final _Role? role;
}

/// Standalone SQLite ledger. The existing v1 application never opens this
/// class. Only an empty database or a database with our application ID is
/// accepted. All public mutations run as a single synchronous SQLite transaction.
class FinancialLedger {
  FinancialLedger._(this._db) {
    _initialize();
  }

  factory FinancialLedger.memory() =>
      FinancialLedger._(sqlite.sqlite3.openInMemory());

  factory FinancialLedger.open(String path) {
    final connection = sqlite.sqlite3.open(path);
    try {
      return FinancialLedger._(connection);
    } catch (_) {
      connection.dispose();
      rethrow;
    }
  }

  /// Test-only fault injection and custom connection ownership: caller must not
  /// use this connection concurrently; ledger closes it on [close].
  factory FinancialLedger.withConnection(sqlite.Database connection) =>
      FinancialLedger._(connection);

  final sqlite.Database _db;
  bool _closed = false;

  void close() {
    if (_closed) return;
    _closed = true;
    _db.dispose();
  }

  void _initialize() {
    _db.execute('PRAGMA trusted_schema=OFF');
    final appId = _db.select('PRAGMA application_id').single.values.single;
    final version = _db.select('PRAGMA user_version').single.values.single;
    if (appId != financialApplicationId) {
      final objects = _db.select(
          "SELECT name FROM sqlite_master WHERE name NOT LIKE 'sqlite_%'");
      if (appId != 0 || version != 0 || objects.isNotEmpty) {
        throw StateError('Refusing to open a non-ledger database');
      }
      _db.execute('PRAGMA foreign_keys = ON');
      _atomic(() {
        for (final statement in financialSchema) {
          _db.execute(statement);
        }
        _db.execute('PRAGMA application_id = $financialApplicationId');
        _db.execute('PRAGMA user_version = $financialSchemaVersion');
      });
    } else if (version == priorFinancialSchemaVersion) {
      _db.execute('PRAGMA foreign_keys = ON');
      _atomic(() {
        // Check the complete old schema inside the migration transaction.
        verifyBackupSchema(priorVersion: true);
        _db.execute(operationDescriptionSchema);
        _db.execute('PRAGMA user_version = $financialSchemaVersion');
      });
    } else if (version != financialSchemaVersion) {
      throw StateError('Unsupported financial ledger schema');
    }
    _db.execute('PRAGMA foreign_keys = ON');
  }

  T _atomic<T>(T Function() action) {
    if (_closed) throw StateError('Ledger is closed');
    _db.execute('BEGIN IMMEDIATE');
    try {
      final result = action();
      _db.execute('COMMIT');
      return result;
    } catch (_) {
      _db.execute('ROLLBACK');
      rethrow;
    }
  }

  /// Change human-readable metadata only. The financial event remains immutable.
  void editOperationMetadata(int operation,
          {required String title, required String description}) =>
      _atomic(() {
        if (_db.select(
            'SELECT id FROM operation WHERE id=?', [operation]).isEmpty) {
          throw ArgumentError('Unknown operation');
        }
        _db.execute('UPDATE operation SET label=? WHERE id=?',
            [title.trim(), operation]);
        final note = description.trim();
        if (note.isEmpty) {
          _db.execute('DELETE FROM operation_description WHERE operation_id=?',
              [operation]);
        } else {
          _db.execute(
              'INSERT INTO operation_description(operation_id,description) VALUES(?,?) '
              'ON CONFLICT(operation_id) DO UPDATE SET description=excluded.description',
              [operation, note]);
        }
      });

  static String _requiredText(String value) {
    final result = value.trim();
    if (result.isEmpty) {
      throw ArgumentError('An identifier or name is required');
    }
    return result;
  }

  void addCurrency(CurrencySpec currency) => _atomic(() {
        _db.execute('INSERT INTO currency(code,name,exponent) VALUES (?,?,?)',
            [currency.code, currency.name.trim(), currency.exponent]);
        _db.execute(
            'UPDATE ledger_config SET default_currency=? WHERE id=1 AND default_currency IS NULL',
            [currency.code]);
      });

  CurrencySpec currency(String code) {
    final row = _db.select(
        'SELECT * FROM currency WHERE code = ?', [code.trim().toUpperCase()]);
    if (row.isEmpty) throw ArgumentError('Unknown currency');
    return CurrencySpec(
        code: row.single['code'] as String,
        name: row.single['name'] as String,
        exponent: row.single['exponent'] as int);
  }

  String? get defaultCurrency => _db
      .select('SELECT default_currency FROM ledger_config WHERE id=1')
      .single
      .values
      .single as String?;

  void setDefaultCurrency(String code) => _atomic(() {
        _db.execute('UPDATE ledger_config SET default_currency=? WHERE id=1',
            [currency(code).code]);
      });

  int createAccount(String name, AccountKind kind,
          {String? preferredCurrency, int? category}) =>
      _atomic(() {
        final code = preferredCurrency == null
            ? defaultCurrency
            : currency(preferredCurrency).code;
        if (category != null &&
            _db.select('SELECT id FROM category WHERE id=? AND archived=0',
                [category]).isEmpty) {
          throw ArgumentError('Unknown or archived category');
        }
        _db.execute(
            'INSERT INTO ledger_account(name,kind,default_currency,category_id) VALUES (?,?,?,?)',
            [_requiredText(name), kind.name, code, category]);
        final id = _db.lastInsertRowId;
        if (code != null) _bucket(AccountPosition(id, code));
        return id;
      });

  AccountPosition position(int account, {String? currencyCode}) {
    final row = _account(account);
    final code =
        currencyCode ?? row['default_currency'] as String? ?? defaultCurrency;
    if (code == null) throw StateError('Choose a default currency first');
    return AccountPosition(account, currency(code).code);
  }

  void updateAccount(int account,
          {required String name,
          String? preferredCurrency,
          int? category,
          AccountKind? kind}) =>
      _atomic(() {
        final old = _account(account);
        if (kind != null &&
            kind.name != old['kind'] &&
            _hasAccountHistory(account)) {
          throw StateError(
              'Account type cannot change after financial activity');
        }
        if (category != null &&
            _db.select('SELECT id FROM category WHERE id=? AND archived=0',
                [category]).isEmpty) {
          throw ArgumentError('Unknown or archived category');
        }
        final code =
            preferredCurrency == null ? null : currency(preferredCurrency).code;
        _db.execute(
            'UPDATE ledger_account SET name=?, default_currency=COALESCE(?,default_currency),category_id=?,kind=COALESCE(?,kind) WHERE id=?',
            [_requiredText(name), code, category, kind?.name, account]);
      });

  /// Include zero-cost obligations and reversed history, not just nonzero
  /// balances. Every reference to a bucket is protected.
  bool _hasAccountHistory(int account) {
    _account(account);
    return _db.select("""
      SELECT 1 FROM bucket b WHERE b.account_id=? AND (
        EXISTS(SELECT 1 FROM posting p WHERE p.bucket_id=b.id) OR
        EXISTS(SELECT 1 FROM exchange_leg e WHERE e.source_bucket=b.id OR e.destination_bucket=b.id) OR
        EXISTS(SELECT 1 FROM obligation o WHERE o.bucket_id=b.id OR o.cost_bucket=b.id) OR
        EXISTS(SELECT 1 FROM credit c WHERE c.bucket_id=b.id) OR
        EXISTS(SELECT 1 FROM valuation_lot v WHERE v.bucket_id=b.id)) LIMIT 1
      """, [account]).isNotEmpty;
  }

  void deleteUnusedAccount(int account) => _atomic(() {
        if (_hasAccountHistory(account)) {
          throw StateError(
              'Accounts with history must be archived, not deleted');
        }
        _db.execute('DELETE FROM bucket WHERE account_id=?', [account]);
        _db.execute('DELETE FROM ledger_account WHERE id=?', [account]);
      });

  void restoreAccount(int account) => _atomic(() {
        _account(account);
        _db.execute(
            'UPDATE ledger_account SET archived=0 WHERE id=?', [account]);
      });

  int createCategory(String name) => _atomic(() {
        _db.execute(
            'INSERT INTO category(name) VALUES (?)', [_requiredText(name)]);
        return _db.lastInsertRowId;
      });

  void archiveAccount(int account) => _atomic(() {
        _account(account);
        _db.execute(
            'UPDATE ledger_account SET archived=1 WHERE id=?', [account]);
      });

  sqlite.Row _account(int account) {
    final rows =
        _db.select('SELECT * FROM ledger_account WHERE id=?', [account]);
    if (rows.isEmpty) throw ArgumentError('Unknown account');
    return rows.single;
  }

  _Bucket _bucket(AccountPosition position, {bool allowArchived = false}) {
    final account = _account(position.account);
    if (!allowArchived && account['archived'] == 1) {
      throw StateError('Archived account');
    }
    final code = currency(position.currency).code;
    _db.execute(
        'INSERT OR IGNORE INTO bucket(account_id,currency) VALUES (?,?)',
        [position.account, code]);
    final id = _db.select(
        'SELECT id FROM bucket WHERE account_id=? AND currency=?',
        [position.account, code]).single['id'] as int;
    return _Bucket(id, position.account, code,
        AccountKind.values.byName(account['kind'] as String));
  }

  _Bucket _bucketById(int id) {
    final row = _db.select('''
      SELECT b.*, a.kind FROM bucket b
      JOIN ledger_account a ON a.id=b.account_id WHERE b.id=?
      ''', [id]).single;
    return _Bucket(id, row['account_id'] as int, row['currency'] as String,
        AccountKind.values.byName(row['kind'] as String));
  }

  int _sumQuery(String sql, [List<Object?> args = const []]) =>
      MinorUnits.sum(_db.select(sql, args).map((r) => r.values.single as int));

  int _balance(_Bucket bucket) {
    try {
      final value = _db
          .select(
              'SELECT COALESCE(SUM(amount),0) FROM posting WHERE bucket_id=?',
              [bucket.id])
          .single
          .values
          .single as int;
      return MinorUnits.validate(value);
    } on sqlite.SqliteException catch (error) {
      if (!error.message.contains('integer overflow')) rethrow;
      return _sumQuery(
          'SELECT amount FROM posting WHERE bucket_id=?', [bucket.id]);
    }
  }

  int balance(AccountPosition position) {
    _account(position.account);
    final code = currency(position.currency).code;
    final rows = _db.select(
        'SELECT id FROM bucket WHERE account_id=? AND currency=?',
        [position.account, code]);
    return rows.isEmpty ? 0 : _balance(_bucketById(rows.single['id'] as int));
  }

  Map<String, int> ownedBalances() {
    final totals = <String, BigInt>{};
    for (final row in _db.select('''
      SELECT p.currency,p.amount FROM posting p
      JOIN bucket b ON b.id=p.bucket_id
      JOIN ledger_account a ON a.id=b.account_id WHERE a.kind='owned'
      ''')) {
      final code = row['currency'] as String;
      totals.update(code, (v) => v + BigInt.from(row['amount'] as int),
          ifAbsent: () => BigInt.from(row['amount'] as int));
    }
    return Map.unmodifiable(
        totals.map((k, v) => MapEntry(k, MinorUnits.checked(v))));
  }

  int get operationCount =>
      _db.select('SELECT COUNT(*) FROM operation').single.values.single as int;

  List<JournalPosting> postings(int operation) => List.unmodifiable(
        _db.select('''
      SELECT p.*,b.account_id FROM posting p LEFT JOIN bucket b ON b.id=p.bucket_id
      WHERE p.operation_id=? ORDER BY p.id
      ''', [operation]).map((row) => JournalPosting(
              currency: row['currency'] as String,
              amount: row['amount'] as int,
              account: row['account_id'] as int?,
              internalRole: row['internal_role'] as String?,
            )),
      );

  int _record({
    required String requestId,
    required String kind,
    required DateTime date,
    required String label,
    int? category,
    int? reverses,
    bool allowNoPostings = false,
    required List<_Line> Function(int operation) build,
  }) =>
      _atomic(() {
        if (category != null &&
            _db.select(
                'SELECT id FROM category WHERE id=? ${reverses == null ? 'AND archived=0' : ''}',
                [category]).isEmpty) {
          throw ArgumentError('Unknown or archived category');
        }
        _db.execute('''
      INSERT INTO operation(request_id,kind,effective_ms,label,category_id,reverses_id)
      VALUES (?,?,?,?,?,?)
      ''', [
          _requiredText(requestId),
          kind,
          date.toUtc().millisecondsSinceEpoch,
          label.trim(),
          category,
          reverses
        ]);
        final id = _db.lastInsertRowId;
        final lines = build(id);
        if (lines.isEmpty && !allowNoPostings) {
          throw StateError('Operation must contain postings');
        }
        final totals = <String, BigInt>{};
        final bucketChanges = <int, BigInt>{};
        for (final line in lines) {
          MinorUnits.validate(line.amount);
          if (line.amount == 0) throw StateError('Zero posting');
          totals.update(line.currency, (v) => v + BigInt.from(line.amount),
              ifAbsent: () => BigInt.from(line.amount));
          if (line.bucketId case final id?) {
            bucketChanges.update(id, (v) => v + BigInt.from(line.amount),
                ifAbsent: () => BigInt.from(line.amount));
          }
        }
        if (totals.values.any((v) => v != BigInt.zero)) {
          throw StateError('Operation is not balanced per currency');
        }
        for (final entry in bucketChanges.entries) {
          MinorUnits.checked(entry.value);
          final bucket = _bucketById(entry.key);
          _requireActiveBucket(bucket);
          MinorUnits.checked(BigInt.from(_balance(bucket)) + entry.value);
        }
        // Plain owned-account entries can be backdated. The first core
        // refuses backdating through later settlement/basis activity rather
        // than allocating current credit or cost basis to an earlier event.
        for (final bucketId in bucketChanges.keys) {
          final b = _bucketById(bucketId);
          final later = _db.select("""
            SELECT p.id FROM posting p JOIN operation o ON o.id=p.operation_id
            WHERE p.bucket_id=? AND o.effective_ms>? LIMIT 1
            """, [bucketId, date.toUtc().millisecondsSinceEpoch]).isNotEmpty;
          if (!later) continue;
          final valuation = _db.select(
                  'SELECT id FROM valuation_lot WHERE bucket_id=? LIMIT 1',
                  [bucketId]).isNotEmpty ||
              _db.select("""
              SELECT id FROM exchange_leg WHERE source_bucket=? OR destination_bucket=? LIMIT 1
              """, [bucketId, bucketId]).isNotEmpty;
          if (b.kind == AccountKind.counterparty || valuation) {
            throw StateError(
                'Backdating across later settlement or valuation activity requires a reviewed correction');
          }
        }
        for (final line in lines) {
          _db.execute('''
        INSERT INTO posting(operation_id,bucket_id,internal_role,currency,amount)
        VALUES (?,?,?,?,?)
        ''', [id, line.bucketId, line.role?.name, line.currency, line.amount]);
        }
        // A backdated insertion can alter intermediate balances even when
        // its final current balance fits. Validate that timeline before commit.
        for (final bucketId in bucketChanges.keys) {
          if (_db.select("""
              SELECT p.id FROM posting p JOIN operation o ON o.id=p.operation_id
              WHERE p.bucket_id=? AND o.effective_ms>? LIMIT 1
              """,
              [bucketId, date.toUtc().millisecondsSinceEpoch]).isNotEmpty) {
            final b = _bucketById(bucketId);
            accountStatement(AccountPosition(b.account, b.currency));
          }
        }
        // Prevent a balanced journal write from leaving invalid historical basis
        // or an unreadable statement/aggregate. All metadata and postings roll
        // back together if a correction would strand a lot.
        for (final bucketId in bucketChanges.keys) {
          final b = _bucketById(bucketId);
          _validateBucketPosition(b);
        }
        for (final summary in positions().values) {
          summary.net;
        }
        return id;
      });

  void _requireActiveBucket(_Bucket bucket) {
    if (_account(bucket.account)['archived'] == 1) {
      throw StateError(
          'Restore archived accounts before changing linked operations');
    }
  }

  void _validateBucketPosition(_Bucket bucket) {
    final current = _balance(bucket);
    if (bucket.kind == AccountKind.counterparty &&
        BigInt.from(current) -
                BigInt.from(_outstanding(bucket)) +
                BigInt.from(_available(bucket)) <
            BigInt.zero) {
      throw StateError('Unattributed counterparty credit');
    }
    var remaining = BigInt.zero;
    for (final lot in _db
        .select('SELECT * FROM valuation_lot WHERE bucket_id=?', [bucket.id])) {
      final id = lot['id'] as int;
      final quantity = lot['quantity'] as int,
          basis = lot['basis_minor'] as int;
      final used = _sumQuery(
          'SELECT quantity FROM lot_use WHERE lot_id=? AND reversed_by IS NULL',
          [id]);
      final usedBasis = _sumQuery(
          'SELECT basis_minor FROM lot_use WHERE lot_id=? AND reversed_by IS NULL',
          [id]);
      if (used > quantity ||
          usedBasis > basis ||
          (lot['reversed_by'] != null && used != 0)) {
        throw StateError('Invalid valuation lot consumption');
      }
      if (lot['reversed_by'] == null) remaining += BigInt.from(quantity - used);
    }
    if (remaining > BigInt.from(math.max(0, current))) {
      throw StateError(
          'Valuation exceeds position; correct dependent events first');
    }
  }

  void _positive(int amount) {
    MinorUnits.validate(amount);
    if (amount <= 0) throw ArgumentError('A positive amount is required');
  }

  int openPosition({
    required String requestId,
    required AccountPosition position,
    required int amount,
    required DateTime date,
  }) =>
      _record(
          requestId: requestId,
          kind: 'opening',
          date: date,
          label: 'Opening position',
          build: (op) {
            MinorUnits.validate(amount);
            if (amount == 0) {
              throw ArgumentError('Opening position cannot be zero');
            }
            final b = _bucket(position);
            if (_db.select('SELECT id FROM posting WHERE bucket_id=? LIMIT 1',
                [b.id]).isNotEmpty) {
              throw StateError('Opening must precede activity');
            }
            if (b.kind == AccountKind.counterparty && amount < 0) {
              _newCredit(op, b, -amount);
            }
            return [
              _Line.bucket(b, amount),
              _Line.internal(b.currency, _Role.opening, -amount)
            ];
          });

  int income({
    required String requestId,
    required AccountPosition position,
    required int amount,
    required DateTime date,
    String label = '',
    int? category,
  }) =>
      _record(
          requestId: requestId,
          kind: 'income',
          date: date,
          label: label,
          category: category,
          build: (op) {
            _positive(amount);
            final b = _bucket(position);
            if (b.kind != AccountKind.owned) {
              throw ArgumentError('Income needs an owned account');
            }
            return [
              _Line.bucket(b, amount),
              _Line.internal(b.currency, _Role.income, -amount)
            ];
          });

  int expense({
    required String requestId,
    required AccountPosition position,
    required int amount,
    required DateTime date,
    String label = '',
    int? category,
  }) =>
      _record(
          requestId: requestId,
          kind: 'expense',
          date: date,
          label: label,
          category: category,
          build: (op) {
            _positive(amount);
            final b = _bucket(position);
            if (b.kind != AccountKind.owned) {
              throw ArgumentError('Expense needs an owned account');
            }
            _consumeLots(op, b, amount);
            return [
              _Line.bucket(b, -amount),
              _Line.internal(b.currency, _Role.expense, amount)
            ];
          });

  int transfer({
    required String requestId,
    required AccountPosition from,
    required AccountPosition to,
    required int amount,
    required DateTime date,
    String label = '',
    Map<int, int>? allocations,
  }) =>
      transferSplit(
          requestId: requestId,
          from: from,
          destinations: [TransferDestination(to, amount)],
          date: date,
          label: label,
          allocations: allocations);

  /// Multi-destination settlement is one operation and one source withdrawal.
  int transferSplit({
    required String requestId,
    required AccountPosition from,
    required List<TransferDestination> destinations,
    required DateTime date,
    String label = '',
    Map<int, int>? allocations,
  }) =>
      _record(
          requestId: requestId,
          kind: 'transfer',
          date: date,
          label: label,
          build: (op) {
            if (destinations.isEmpty) {
              throw ArgumentError('Choose a destination');
            }
            final a = _bucket(from);
            final seen = <int>{a.id};
            final targets = <(_Bucket, int)>[];
            for (final destination in destinations) {
              _positive(destination.amount);
              final b = _bucket(destination.position);
              if (a.currency != b.currency || !seen.add(b.id)) {
                throw ArgumentError(
                    'Transfer needs distinct same-currency destinations');
              }
              targets.add((b, destination.amount));
            }
            final total = MinorUnits.sum(targets.map((t) => t.$2));
            _handlePayment(op, a, total, allocations);
            final lines = [_Line.bucket(a, -total)];
            for (final (b, amount) in targets) {
              _consumeCredit(op, b, amount);
              _moveLots(op, a, b, amount);
              lines.add(_Line.bucket(b, amount));
            }
            return lines;
          });

  FinancialReport report(String code,
      {DateTime? from, DateTime? toExclusive, int? category}) {
    final cur = currency(code).code;
    String range(String alias) =>
        '${from != null ? ' AND $alias.effective_ms >= ?' : ''}'
        '${toExclusive != null ? ' AND $alias.effective_ms < ?' : ''}'
        '${category != null ? ' AND $alias.category_id = ?' : ''}';
    List<Object?> args(String role) => [
          cur,
          role,
          if (from != null) from.toUtc().millisecondsSinceEpoch,
          if (toExclusive != null) toExclusive.toUtc().millisecondsSinceEpoch,
          if (category != null) category,
        ];
    int internal(String role) => _sumQuery('''
      SELECT p.amount FROM posting p JOIN operation o ON o.id=p.operation_id
      WHERE p.currency=? AND p.internal_role=? ${range('o')}
      ''', args(role));
    int profit(String kind) => _sumQuery('''
      SELECT p.amount FROM profit_event p JOIN operation o ON o.id=p.operation_id
      WHERE p.currency=? AND p.kind=? ${range('o').replaceAll('o.category_id', 'p.category_id')}
      ''', args(kind));
    // Expected outstanding margin and unrecovered costs are current positions,
    // not flows. When a historical cutoff is requested, evaluate as of that
    // cutoff rather than using today's allocations or cancellations.
    final obligations = _db.select('''
      SELECT q.*,o.effective_ms,o.category_id FROM obligation q
      JOIN bucket b ON b.id=q.bucket_id JOIN operation o ON o.id=q.operation_id
      WHERE b.currency=? ${toExclusive != null ? 'AND o.effective_ms < ?' : ''}
      ${category != null ? 'AND o.category_id=?' : ''}
      ''', [
      cur,
      if (toExclusive != null) toExclusive.toUtc().millisecondsSinceEpoch,
      if (category != null) category
    ]);
    final expected = <int>[], unrecovered = <int>[];
    for (final q in obligations) {
      final id = q['id'] as int;
      final corrected = q['corrected_by'] as int?;
      if (corrected != null &&
          (toExclusive == null ||
              (_db
                      .select('SELECT effective_ms FROM operation WHERE id=?',
                          [corrected])
                      .single
                      .values
                      .single as int) <
                  toExclusive.toUtc().millisecondsSinceEpoch)) {
        continue;
      }
      final (cancelledCost, cancelledCharge) =
          _cancelledAmounts(id, toExclusive: toExclusive);
      final cost = (q['cost_minor'] as int) - cancelledCost;
      final charge = (q['charge_minor'] as int) - cancelledCharge;
      if (cancelledCost > 0) {
        final recovered = _sumQuery("""
          SELECT r.amount FROM merchant_refund r JOIN operation o ON o.id=r.operation_id
          LEFT JOIN operation rev ON rev.id=r.reversed_by
          WHERE r.obligation_id=? ${toExclusive != null ? 'AND o.effective_ms < ? AND (rev.id IS NULL OR rev.effective_ms >= ?)' : 'AND r.reversed_by IS NULL'}
          """, [
          id,
          if (toExclusive != null) ...[
            toExclusive.toUtc().millisecondsSinceEpoch,
            toExclusive.toUtc().millisecondsSinceEpoch
          ]
        ]);
        unrecovered.add(cancelledCost - recovered);
      }
      if (charge > 0) {
        expected.add(MinorUnits.sum(
            [charge, -cost, -_activeMargin(id, toExclusive: toExclusive)]));
      }
    }
    return FinancialReport(
        income: -internal('income'),
        expense: internal('expense'),
        expectedMargin: MinorUnits.sum(expected),
        realizedMargin: profit('margin'),
        realizedFx: MinorUnits.sum([profit('fx'), -internal('fxFee')]),
        unrecoveredCancelledCost: MinorUnits.sum(unrecovered),
        tradeCost: internal('tradeCost'),
        tradeCharge: -internal('tradeCharge'),
        fxFees: internal('fxFee'));
  }
}
