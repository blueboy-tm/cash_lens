part of 'ledger.dart';

/// Optional cost/charge metadata for one share of a funding operation.
/// Percentages are generic integer basis points: 500 is 5% of cost.
class PurchaseShare {
  const PurchaseShare(
      {required this.counterparty, required this.cost, required this.charge});

  factory PurchaseShare.percent({
    required AccountPosition counterparty,
    required int cost,
    required int basisPoints,
  }) {
    if (cost < 0 || basisPoints < -10000) {
      throw ArgumentError('Invalid purchase cost or percentage');
    }
    final margin = MinorUnits.roundedRatio(
        BigInt.from(cost) * BigInt.from(basisPoints), BigInt.from(10000));
    return PurchaseShare(
        counterparty: counterparty,
        cost: cost,
        charge: MinorUnits.sum([cost, margin]));
  }

  final AccountPosition counterparty;
  final int cost;
  final int charge;
}

class ObligationStatus {
  const ObligationStatus({
    required this.id,
    required this.operation,
    required this.purchaseLabel,
    required this.purchaseDate,
    required this.beneficiary,
    required this.currency,
    required this.cost,
    required this.charge,
    required this.outstanding,
    required this.paid,
    required this.realizedMargin,
    required this.cancelled,
    required this.corrected,
    required this.cancelledCost,
    required this.cancelledCharge,
    required this.refundedCost,
  });
  final int id;
  final int operation;
  final String purchaseLabel;
  final DateTime purchaseDate;
  final int beneficiary;
  final String currency;
  final int cost;
  final int charge;
  final int outstanding;

  /// Credit actually allocated to this share, not unrelated receipts.
  final int paid;
  final int realizedMargin;
  final bool cancelled;
  final bool corrected;
  final int cancelledCost;
  final int cancelledCharge;
  final int refundedCost;
  int get refundableCost => cancelledCost - refundedCost;
  int get remainingCost => cost - cancelledCost;
  int get remainingCharge => charge - cancelledCharge;
}

extension FinancialSettlements on FinancialLedger {
  int _dateOf(int op) => _db
      .select('SELECT effective_ms FROM operation WHERE id=?', [op])
      .single
      .values
      .single as int;

  void _notBefore(int op, int related) {
    if (_dateOf(op) < _dateOf(related)) {
      throw StateError('Operation predates a related event');
    }
  }

  int _marginCategory(int obligation) {
    return _db.select('''
      SELECT COALESCE(o.category_id,0) FROM obligation q JOIN operation o
      ON o.id=q.operation_id WHERE q.id=?
      ''', [obligation]).single.values.single as int;
  }

  void _profit(int operation, String currency, String kind, int amount,
      {int? category}) {
    if (amount == 0) return;
    MinorUnits.validate(amount);
    _db.execute('''
      INSERT INTO profit_event(operation_id,currency,kind,category_id,amount)
      VALUES (?,?,?,?,?)
      ''',
        [operation, currency, kind, category == 0 ? null : category, amount]);
  }

  int _newCredit(int op, _Bucket bucket, int amount) {
    _positive(amount);
    if (bucket.kind != AccountKind.counterparty) {
      throw StateError('Credit requires a counterparty position');
    }
    _db.execute(
        'INSERT INTO credit(operation_id,bucket_id,amount) VALUES (?,?,?)',
        [op, bucket.id, amount]);
    return _db.lastInsertRowId;
  }

  int _allocated(int obligation, {DateTime? toExclusive}) {
    final cutoff = toExclusive?.toUtc().millisecondsSinceEpoch;
    return _sumQuery('''
      SELECT a.amount FROM allocation a JOIN operation o ON o.id=a.operation_id
      LEFT JOIN operation r ON r.id=a.reversed_by
      WHERE a.obligation_id=? ${cutoff == null ? 'AND a.reversed_by IS NULL' : 'AND o.effective_ms < ? AND (r.id IS NULL OR r.effective_ms >= ?)'}
      ''', [
      obligation,
      if (cutoff != null) ...[cutoff, cutoff]
    ]);
  }

  int _activeMargin(int obligation, {DateTime? toExclusive}) {
    final cutoff = toExclusive?.toUtc().millisecondsSinceEpoch;
    return _sumQuery('''
      SELECT a.margin FROM allocation a JOIN operation o ON o.id=a.operation_id
      LEFT JOIN operation r ON r.id=a.reversed_by
      WHERE a.obligation_id=? ${cutoff == null ? 'AND a.reversed_by IS NULL' : 'AND o.effective_ms < ? AND (r.id IS NULL OR r.effective_ms >= ?)'}
      ''', [
      obligation,
      if (cutoff != null) ...[cutoff, cutoff]
    ]);
  }

  sqlite.Row _obligation(int id) {
    final rows = _db.select('SELECT * FROM obligation WHERE id=?', [id]);
    if (rows.isEmpty) throw ArgumentError('Unknown obligation');
    return rows.single;
  }

  (int, int) _cancelledAmounts(int obligation, {DateTime? toExclusive}) {
    final cutoff = toExclusive?.toUtc().millisecondsSinceEpoch;
    final rows = _db.select("""
      SELECT c.cost_minor,c.charge_minor FROM charge_cancellation c
      JOIN operation o ON o.id=c.operation_id WHERE c.obligation_id=?
      ${cutoff == null ? '' : 'AND o.effective_ms < ?'}
      """, [obligation, if (cutoff != null) cutoff]);
    return (
      MinorUnits.sum(rows.map((r) => r['cost_minor'] as int)),
      MinorUnits.sum(rows.map((r) => r['charge_minor'] as int))
    );
  }

  (int, int) _remainingChargeAmounts(sqlite.Row q) {
    final (cost, charge) = _cancelledAmounts(q['id'] as int);
    return (
      (q['cost_minor'] as int) - cost,
      (q['charge_minor'] as int) - charge
    );
  }

  int _creditRemaining(int credit) {
    final total = _db
        .select('SELECT amount FROM credit WHERE id=? AND reversed_by IS NULL',
            [credit])
        .single
        .values
        .single as int;
    final applied = _sumQuery(
        'SELECT amount FROM allocation WHERE credit_id=? AND reversed_by IS NULL',
        [credit]);
    final spent = _sumQuery(
        'SELECT amount FROM credit_use WHERE credit_id=? AND reversed_by IS NULL',
        [credit]);
    final remainder = MinorUnits.sum([total, -applied, -spent]);
    if (remainder < 0) throw StateError('Credit has been overallocated');
    return remainder;
  }

  List<sqlite.Row> _credits(_Bucket b, {int? atOperation}) => _db.select('''
    SELECT c.* FROM credit c JOIN operation o ON o.id=c.operation_id
    WHERE c.bucket_id=? AND c.reversed_by IS NULL ${atOperation != null ? 'AND o.effective_ms <= ?' : ''}
    ORDER BY o.effective_ms,c.id
    ''', [b.id, if (atOperation != null) _dateOf(atOperation)]);

  int _available(_Bucket b, {int? atOperation}) =>
      MinorUnits.sum(_credits(b, atOperation: atOperation)
          .map((c) => _creditRemaining(c['id'] as int)));

  int availableCredit(AccountPosition position) {
    _account(position.account);
    final cur = currency(position.currency).code;
    final buckets = _db.select(
        'SELECT id FROM bucket WHERE account_id=? AND currency=?',
        [position.account, cur]);
    return buckets.isEmpty
        ? 0
        : _available(_bucketById(buckets.single['id'] as int));
  }

  List<sqlite.Row> _open(_Bucket b, {int? atOperation}) => _db
      .select('''
    SELECT q.* FROM obligation q JOIN operation o ON o.id=q.operation_id
    WHERE q.bucket_id=? AND q.cancelled_by IS NULL AND q.corrected_by IS NULL
    ${atOperation != null ? 'AND o.effective_ms <= ?' : ''}
    ORDER BY o.effective_ms,q.id
    ''', [b.id, if (atOperation != null) _dateOf(atOperation)])
      .where((q) => _remainingChargeAmounts(q).$2 > _allocated(q['id'] as int))
      .toList();

  int _outstanding(_Bucket b) => MinorUnits.sum(_open(b)
      .map((q) => _remainingChargeAmounts(q).$2 - _allocated(q['id'] as int)));

  List<ObligationStatus> obligations(AccountPosition position) {
    _account(position.account);
    final cur = currency(position.currency).code;
    return List.unmodifiable(_db.select('''
      SELECT q.*,o.label AS purchase_label,o.effective_ms AS purchase_date
      FROM obligation q JOIN bucket b ON b.id=q.bucket_id
      JOIN operation o ON o.id=q.operation_id
      WHERE b.account_id=? AND b.currency=? ORDER BY o.effective_ms,q.id
      ''', [position.account, cur]).map((row) {
      final id = row['id'] as int;
      final cost = row['cost_minor'] as int;
      final charge = row['charge_minor'] as int;
      final cancelled = row['cancelled_by'] != null;
      final corrected = row['corrected_by'] != null;
      final (cancelledCost, cancelledCharge) = _cancelledAmounts(id);
      final activeCost = cost - cancelledCost,
          activeCharge = charge - cancelledCharge;
      final paid = _allocated(id);
      return ObligationStatus(
          id: id,
          operation: row['operation_id'] as int,
          purchaseLabel: row['purchase_label'] as String,
          purchaseDate: DateTime.fromMillisecondsSinceEpoch(
              row['purchase_date'] as int,
              isUtc: true),
          beneficiary: position.account,
          currency: cur,
          cost: cost,
          charge: charge,
          outstanding: cancelled || corrected ? 0 : activeCharge - paid,
          paid: paid,
          realizedMargin: cancelled || corrected
              ? 0
              : activeCharge == 0
                  ? -activeCost
                  : _activeMargin(id),
          cancelled: cancelled,
          corrected: corrected,
          cancelledCost: cancelledCost,
          cancelledCharge: cancelledCharge,
          refundedCost: _sumQuery(
              'SELECT amount FROM merchant_refund WHERE obligation_id=? AND reversed_by IS NULL',
              [id]));
    }));
  }

  void _allocate(int op, int credit, int obligation, int amount) {
    _positive(amount);
    final c = _db.select(
        'SELECT * FROM credit WHERE id=? AND reversed_by IS NULL',
        [credit]).single;
    final q = _obligation(obligation);
    if (c['bucket_id'] != q['bucket_id'] ||
        (q['cancelled_by'] != null || q['corrected_by'] != null)) {
      throw StateError(
          'Allocation requires the same active counterparty/currency');
    }
    _notBefore(op, c['operation_id'] as int);
    _notBefore(op, q['operation_id'] as int);
    _requireActiveBucket(_bucketById(q['bucket_id'] as int));
    for (final prior in _db.select("""
      SELECT operation_id,reversed_by FROM allocation WHERE obligation_id=? OR credit_id=?
      """, [obligation, credit])) {
      _notBefore(op, prior['operation_id'] as int);
      if (prior['reversed_by'] != null) {
        _notBefore(op, prior['reversed_by'] as int);
      }
    }
    for (final prior in _db.select(
        'SELECT operation_id,reversed_by FROM credit_use WHERE credit_id=?',
        [credit])) {
      _notBefore(op, prior['operation_id'] as int);
      if (prior['reversed_by'] != null) {
        _notBefore(op, prior['reversed_by'] as int);
      }
    }
    for (final prior in _db.select(
        'SELECT operation_id FROM charge_cancellation WHERE obligation_id=?',
        [obligation])) {
      _notBefore(op, prior['operation_id'] as int);
    }
    final (cost, charge) = _remainingChargeAmounts(q);
    final old = _allocated(obligation);
    if (amount > _creditRemaining(credit) || amount > charge - old) {
      throw StateError(
          'Allocation exceeds available credit or outstanding amount');
    }
    final totalMargin = MinorUnits.sum([charge, -cost]);
    final targetMargin =
        MinorUnits.proportional(totalMargin, old + amount, charge);
    final margin = MinorUnits.sum([targetMargin, -_activeMargin(obligation)]);
    _db.execute('''
      INSERT INTO allocation(operation_id,credit_id,obligation_id,amount,margin)
      VALUES (?,?,?,?,?)
      ''', [op, credit, obligation, amount, margin]);
    _profit(op, _bucketById(q['bucket_id'] as int).currency, 'margin', margin,
        category: _marginCategory(obligation));
  }

  void _useCredit(int op, int credit, int amount) {
    _positive(amount);
    final row = _db.select(
        'SELECT operation_id,bucket_id FROM credit WHERE id=?',
        [credit]).single;
    _notBefore(op, row['operation_id'] as int);
    _requireActiveBucket(_bucketById(row['bucket_id'] as int));
    for (final table in ['allocation', 'credit_use']) {
      for (final prior in _db.select(
          'SELECT operation_id,reversed_by FROM $table WHERE credit_id=?',
          [credit])) {
        _notBefore(op, prior['operation_id'] as int);
        if (prior['reversed_by'] != null) {
          _notBefore(op, prior['reversed_by'] as int);
        }
      }
    }
    if (amount > _creditRemaining(credit)) {
      throw StateError('Insufficient available credit');
    }
    _db.execute(
        'INSERT INTO credit_use(operation_id,credit_id,amount) VALUES (?,?,?)',
        [op, credit, amount]);
  }

  /// An actual incoming payment reduces a counterparty's position. Allocate
  /// indicated obligations first (or oldest by default); principal of any
  /// untracked receivable is then reduced, and excess remains available credit.
  void _handlePayment(
      int op, _Bucket source, int amount, Map<int, int>? requested) {
    if (source.kind != AccountKind.counterparty) {
      if (requested != null && requested.isNotEmpty) {
        throw ArgumentError('Payment allocation requires a counterparty');
      }
      return;
    }
    final priorUntracked = math.max(
        0,
        MinorUnits.sum([
          _balance(source),
          -_outstanding(source),
          _available(source),
        ]));
    final credit = _newCredit(op, source, amount);
    if (requested != null) {
      for (final entry in requested.entries) {
        _allocate(op, credit, entry.key, entry.value);
      }
    } else {
      for (final q in _open(source, atOperation: op)) {
        final left = _creditRemaining(credit);
        if (left == 0) break;
        final id = q['id'] as int;
        _allocate(op, credit, id,
            math.min(left, _remainingChargeAmounts(q).$2 - _allocated(id)));
      }
    }
    final principal = math.min(_creditRemaining(credit), priorUntracked);
    if (principal > 0) _useCredit(op, credit, principal);
  }

  /// Outgoing funds can return existing credit; they never count as income.
  void _consumeCredit(int op, _Bucket destination, int amount) {
    if (destination.kind != AccountKind.counterparty) return;
    var remaining = amount;
    for (final c in _credits(destination, atOperation: op)) {
      if (remaining == 0) break;
      final id = c['id'] as int;
      final use = math.min(remaining, _creditRemaining(id));
      if (use > 0) {
        _useCredit(op, id, use);
        remaining -= use;
      }
    }
  }

  void _allocateExistingCredit(int op, _Bucket b, int obligation) {
    final charge = _remainingChargeAmounts(_obligation(obligation)).$2;
    for (final c in _credits(b, atOperation: op)) {
      final outstanding = charge - _allocated(obligation);
      if (outstanding == 0) break;
      final id = c['id'] as int;
      final use = math.min(outstanding, _creditRemaining(id));
      if (use > 0) _allocate(op, id, obligation, use);
    }
  }

  int purchase({
    required String requestId,
    required AccountPosition funding,
    required int totalCost,
    required List<PurchaseShare> shares,
    required DateTime date,
    String label = '',
    int? category,
  }) =>
      _record(
          requestId: requestId,
          kind: 'charge',
          date: date,
          label: label,
          category: category,
          build: (op) {
            MinorUnits.validate(totalCost);
            if (totalCost < 0 ||
                shares.isEmpty ||
                MinorUnits.sum(shares.map((s) => s.cost)) != totalCost) {
              throw ArgumentError(
                  'Split share costs must reconcile to the withdrawal');
            }
            final bank = _bucket(funding);
            if (bank.kind != AccountKind.owned) {
              throw ArgumentError('Funding must be owned');
            }
            final lines = <_Line>[];
            if (totalCost > 0) {
              _consumeLots(op, bank, totalCost);
              lines.addAll([
                _Line.bucket(bank, -totalCost),
                _Line.internal(bank.currency, _Role.tradeCost, totalCost)
              ]);
            }
            for (final share in shares) {
              MinorUnits.validate(share.cost);
              MinorUnits.validate(share.charge);
              if (share.cost < 0 ||
                  share.charge < 0 ||
                  (share.cost == 0 && share.charge == 0)) {
                throw ArgumentError('Invalid cost or charge');
              }
              final person = _bucket(share.counterparty);
              if (person.kind != AccountKind.counterparty ||
                  person.currency != bank.currency) {
                throw ArgumentError(
                    'Each share needs a counterparty in the purchase currency');
              }
              _db.execute('''
        INSERT INTO obligation(operation_id,bucket_id,cost_bucket,cost_minor,charge_minor)
        VALUES (?,?,?,?,?)
        ''', [op, person.id, bank.id, share.cost, share.charge]);
              if (share.charge > 0) {
                lines.addAll([
                  _Line.bucket(person, share.charge),
                  _Line.internal(
                      person.currency, _Role.tradeCharge, -share.charge)
                ]);
                for (final open in _open(person, atOperation: op)) {
                  _allocateExistingCredit(op, person, open['id'] as int);
                }
              } else {
                _profit(op, person.currency, 'margin', -share.cost,
                    category: category);
              }
            }
            return lines;
          });

  /// Apply an existing credit to selected open obligations without recording
  /// a second cash movement.
  int allocateCredit({
    required String requestId,
    required AccountPosition counterparty,
    required Map<int, int> allocations,
    required DateTime date,
  }) =>
      _record(
          requestId: requestId,
          kind: 'allocate',
          date: date,
          label: 'Allocate credit',
          allowNoPostings: true,
          build: (op) {
            final b = _bucket(counterparty);
            if (b.kind != AccountKind.counterparty || allocations.isEmpty) {
              throw ArgumentError(
                  'Select obligations for an existing counterparty credit');
            }
            for (final entry in allocations.entries) {
              _positive(entry.value);
              var left = entry.value;
              for (final c in _credits(b, atOperation: op)) {
                final id = c['id'] as int;
                final use = math.min(left, _creditRemaining(id));
                if (use > 0) {
                  _allocate(op, id, entry.key, use);
                  left -= use;
                }
                if (left == 0) break;
              }
              if (left != 0) throw StateError('Insufficient existing credit');
            }
            return [];
          });

  /// A full or partial cancellation is a real event, not deletion of history.
  /// Release/reallocate credit so cumulative margins reflect the remaining
  /// charge exactly. Actual merchant repayments are separate cash operations.
  int cancelObligation({
    required String requestId,
    required int obligation,
    required DateTime date,
  }) {
    final (cost, charge) = _remainingChargeAmounts(_obligation(obligation));
    return cancelChargePortion(
        requestId: requestId,
        obligation: obligation,
        cost: cost,
        charge: charge,
        date: date);
  }

  int cancelChargePortion({
    required String requestId,
    required int obligation,
    required int cost,
    required int charge,
    required DateTime date,
  }) =>
      _record(
          requestId: requestId,
          kind: 'cancelCharge',
          date: date,
          label: 'Cancel charge',
          allowNoPostings: true,
          build: (op) {
            MinorUnits.validate(cost);
            MinorUnits.validate(charge);
            final q = _obligation(obligation);
            if (q['cancelled_by'] != null || q['corrected_by'] != null) {
              throw StateError('Charge already cancelled or corrected');
            }
            _notBefore(op, q['operation_id'] as int);
            final (oldCost, oldCharge) = _remainingChargeAmounts(q);
            if (cost < 0 ||
                charge < 0 ||
                cost > oldCost ||
                charge > oldCharge ||
                (cost == 0 && charge == 0)) {
              throw ArgumentError(
                  'Cancellation exceeds remaining cost or charge');
            }
            for (final earlier in _db.select(
                'SELECT operation_id FROM charge_cancellation WHERE obligation_id=?',
                [obligation])) {
              _notBefore(op, earlier['operation_id'] as int);
            }
            final b = _bucketById(q['bucket_id'] as int);
            _requireActiveBucket(b);
            _requireActiveBucket(_bucketById(q['cost_bucket'] as int));
            for (final prior in _db.select(
                'SELECT operation_id,reversed_by FROM allocation WHERE obligation_id=?',
                [obligation])) {
              _notBefore(op, prior['operation_id'] as int);
              if (prior['reversed_by'] != null) {
                _notBefore(op, prior['reversed_by'] as int);
              }
            }
            final category = _marginCategory(obligation);
            final released = <({int credit, int amount})>[];
            for (final row in _db.select(
                'SELECT * FROM allocation WHERE obligation_id=? AND reversed_by IS NULL ORDER BY id',
                [obligation])) {
              _notBefore(op, row['operation_id'] as int);
              _db.execute('UPDATE allocation SET reversed_by=? WHERE id=?',
                  [op, row['id']]);
              _profit(op, b.currency, 'margin', -(row['margin'] as int),
                  category: category);
              released.add((
                credit: row['credit_id'] as int,
                amount: row['amount'] as int
              ));
            }
            if (oldCharge == 0) {
              _profit(op, b.currency, 'margin', oldCost, category: category);
            }
            _db.execute(
                'INSERT INTO charge_cancellation(operation_id,obligation_id,cost_minor,charge_minor) VALUES (?,?,?,?)',
                [op, obligation, cost, charge]);
            final remainingCharge = oldCharge - charge,
                remainingCost = oldCost - cost;
            if (remainingCharge == 0 && remainingCost == 0) {
              _db.execute('UPDATE obligation SET cancelled_by=? WHERE id=?',
                  [op, obligation]);
            } else if (remainingCharge == 0) {
              _profit(op, b.currency, 'margin', -remainingCost,
                  category: category);
            } else {
              // Keep the original payment attribution up to the adjusted obligation
              // amount, leaving genuine overpayment as unapplied credit.
              for (final previous in released) {
                final left = remainingCharge - _allocated(obligation);
                if (left <= 0) break;
                _allocate(op, previous.credit, obligation,
                    math.min(left, previous.amount));
              }
            }
            return charge == 0
                ? []
                : [
                    _Line.bucket(b, -charge),
                    _Line.internal(b.currency, _Role.tradeCharge, charge)
                  ];
          });

  int refundMerchant({
    required String requestId,
    required int obligation,
    required AccountPosition receivedInto,
    required int amount,
    required DateTime date,
  }) =>
      _record(
          requestId: requestId,
          kind: 'merchantRefund',
          date: date,
          label: 'Merchant refund',
          build: (op) {
            _positive(amount);
            final q = _obligation(obligation);
            _requireActiveBucket(_bucketById(q['bucket_id'] as int));
            final (cancelledCost, _) = _cancelledAmounts(obligation);
            if (cancelledCost == 0) {
              throw StateError(
                  'Cancel a cost portion before recording its refund');
            }
            for (final cancellation in _db.select(
                'SELECT operation_id FROM charge_cancellation WHERE obligation_id=?',
                [obligation])) {
              _notBefore(op, cancellation['operation_id'] as int);
            }
            final bank = _bucket(receivedInto);
            final original = _bucketById(q['cost_bucket'] as int);
            if (bank.kind != AccountKind.owned ||
                bank.currency != original.currency) {
              throw ArgumentError(
                  'Refund needs an owned account in the original cost currency');
            }
            final recovered = _sumQuery(
                'SELECT amount FROM merchant_refund WHERE obligation_id=? AND reversed_by IS NULL',
                [obligation]);
            if (amount > cancelledCost - recovered) {
              throw StateError('Refund exceeds original cost');
            }
            _db.execute(
                'INSERT INTO merchant_refund(operation_id,obligation_id,amount) VALUES (?,?,?)',
                [op, obligation, amount]);
            return [
              _Line.bucket(bank, amount),
              _Line.internal(bank.currency, _Role.tradeCost, -amount)
            ];
          });

  int returnCredit({
    required String requestId,
    required AccountPosition funding,
    required AccountPosition counterparty,
    required int amount,
    required DateTime date,
  }) =>
      _record(
          requestId: requestId,
          kind: 'returnCredit',
          date: date,
          label: 'Return credit',
          build: (op) {
            _positive(amount);
            final bank = _bucket(funding), person = _bucket(counterparty);
            if (bank.kind != AccountKind.owned ||
                person.kind != AccountKind.counterparty ||
                bank.currency != person.currency ||
                amount > _available(person, atOperation: op) ||
                amount > math.max(0, -_balance(person))) {
              throw ArgumentError(
                  'Return must not exceed same-currency credit owed');
            }
            _consumeCredit(op, person, amount);
            _consumeLots(op, bank, amount);
            return [_Line.bucket(bank, -amount), _Line.bucket(person, amount)];
          });
}
