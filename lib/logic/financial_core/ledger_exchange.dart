part of 'ledger.dart';

class ExchangeDestination {
  const ExchangeDestination(
      {required this.position,
      required this.sourceMinor,
      required this.destinationMinor});
  final AccountPosition position;
  final int sourceMinor;
  final int destinationMinor;
}

/// Optional separately paid fee. It must be funded from an owned account so
/// counterparty obligations are not silently reclassified as fee payments.
class ExchangeFee {
  const ExchangeFee(this.position, this.amount);
  final AccountPosition position;
  final int amount;
}

class ExchangeDetails {
  const ExchangeDetails({
    required this.source,
    required this.destination,
    required this.sourceMinor,
    required this.destinationMinor,
    required this.rate,
  });
  final AccountPosition source;
  final AccountPosition destination;
  final int sourceMinor;
  final int destinationMinor;
  final ExactExchangeRate rate;
}

class _BasisPiece {
  const _BasisPiece(this.quantity, this.basisCurrency, this.basisMinor);
  final int quantity;
  final String? basisCurrency;
  final int basisMinor;
}

extension FinancialExchange on FinancialLedger {
  /// Historical basis is carried forward through same-currency transfers and
  /// through linked cross-currency exchanges. Consume known lots oldest first;
  /// do not invent profit for a quantity with no comparable historical basis.
  List<_BasisPiece> _consumeLots(int op, _Bucket source, int quantity) {
    var left = quantity;
    final pieces = <_BasisPiece>[];
    for (final lot in _db.select('''
      SELECT l.* FROM valuation_lot l JOIN operation o ON o.id=l.operation_id
      WHERE l.bucket_id=? AND l.reversed_by IS NULL AND o.effective_ms<=? ORDER BY o.effective_ms,l.id
      ''', [source.id, _dateOf(op)])) {
      if (left == 0) break;
      final id = lot['id'] as int;
      final whole = lot['quantity'] as int;
      final previouslyUsed = _sumQuery(
          'SELECT quantity FROM lot_use WHERE lot_id=? AND reversed_by IS NULL',
          [id]);
      final available = whole - previouslyUsed;
      if (available <= 0) continue;
      final take = math.min(available, left);
      final totalBasis = lot['basis_minor'] as int;
      final usedBasis = _sumQuery(
          'SELECT basis_minor FROM lot_use WHERE lot_id=? AND reversed_by IS NULL',
          [id]);
      final basis = MinorUnits.sum([
        MinorUnits.proportional(totalBasis, previouslyUsed + take, whole),
        -usedBasis,
      ]);
      _db.execute(
          'INSERT INTO lot_use(operation_id,lot_id,quantity,basis_minor) VALUES (?,?,?,?)',
          [op, id, take, basis]);
      pieces.add(_BasisPiece(take, lot['basis_currency'] as String, basis));
      left -= take;
    }
    if (left > 0) pieces.add(_BasisPiece(left, null, 0));
    return pieces;
  }

  int _positiveGrowth(_Bucket b, int incoming) {
    final before = _balance(b);
    final after = MinorUnits.sum([before, incoming]);
    return math.max(0, after) - math.max(0, before);
  }

  void _addLot(
      int op, _Bucket b, int quantity, String basisCurrency, int basisMinor) {
    if (quantity <= 0 || basisCurrency == b.currency) return;
    MinorUnits.validate(quantity);
    MinorUnits.validate(basisMinor);
    if (basisMinor < 0) throw StateError('Invalid historical basis');
    _db.execute('''
      INSERT INTO valuation_lot(operation_id,bucket_id,quantity,basis_currency,basis_minor)
      VALUES (?,?,?,?,?)
      ''', [op, b.id, quantity, basisCurrency, basisMinor]);
  }

  void _moveLots(int op, _Bucket a, _Bucket b, int amount) {
    final pieces = _consumeLots(op, a, amount);
    var remainingGrowth = _positiveGrowth(b, amount);
    for (final piece in pieces) {
      final carried = math.min(remainingGrowth, piece.quantity);
      final cur = piece.basisCurrency;
      if (cur != null && carried > 0) {
        _addLot(op, b, carried, cur,
            MinorUnits.proportional(piece.basisMinor, carried, piece.quantity));
      }
      remainingGrowth -= carried;
    }
  }

  int exchange({
    required String requestId,
    required AccountPosition from,
    required AccountPosition to,
    required int sourceMinor,
    required int destinationMinor,
    required DateTime date,
    String label = '',
    Map<int, int>? allocations,
    int? category,
    ExchangeFee? fee,
  }) =>
      exchangeSplit(
          requestId: requestId,
          from: from,
          destinations: [
            ExchangeDestination(
                position: to,
                sourceMinor: sourceMinor,
                destinationMinor: destinationMinor)
          ],
          date: date,
          label: label,
          allocations: allocations,
          category: category,
          fee: fee);

  /// A single source movement may settle into several accounts/currencies.
  /// The input amounts attributed to each destination must be supplied, so no
  /// rate is inferred from unrelated transfers or current market pricing.
  int exchangeSplit({
    required String requestId,
    required AccountPosition from,
    required List<ExchangeDestination> destinations,
    required DateTime date,
    String label = '',
    Map<int, int>? allocations,
    int? category,
    ExchangeFee? fee,
  }) =>
      _record(
          requestId: requestId,
          kind: 'exchange',
          date: date,
          label: label,
          category: category,
          build: (op) {
            if (destinations.isEmpty) {
              throw ArgumentError('Choose an exchange destination');
            }
            final a = _bucket(from);
            final targets = <(_Bucket, ExchangeDestination)>[];
            final seen = <int>{a.id};
            for (final destination in destinations) {
              _positive(destination.sourceMinor);
              _positive(destination.destinationMinor);
              final b = _bucket(destination.position);
              if (a.currency == b.currency || !seen.add(b.id)) {
                throw ArgumentError(
                    'Exchange destinations must be distinct and in another currency');
              }
              targets.add((b, destination));
            }
            final total =
                MinorUnits.sum(destinations.map((d) => d.sourceMinor));
            // Changing the currency of an existing receivable is not actual
            // payment of a purchase. Until linked re-denomination is supported,
            // permit agreements only on unallocated positive principal.
            final internalAgreement =
                targets.any((t) => t.$1.account == a.account);
            if (internalAgreement && a.kind == AccountKind.counterparty) {
              if (targets.any((t) => t.$1.account != a.account)) {
                throw StateError(
                    'Separate a rate agreement from actual payments');
              }
              if (_outstanding(a) > 0 ||
                  total > _balance(a) ||
                  _available(a) > 0) {
                throw StateError(
                    'Rate lock requires unallocated positive receivable; open purchases and advances must retain their original settlement link');
              }
              if (allocations != null && allocations.isNotEmpty) {
                throw StateError('Rate agreements do not settle purchases');
              }
            }
            _handlePayment(op, a, total, allocations);
            final lines = [_Line.bucket(a, -total)];
            for (final (b, d) in targets) {
              _db.execute("""
          INSERT INTO exchange_leg(operation_id,source_bucket,destination_bucket,source_minor,destination_minor)
          VALUES (?,?,?,?,?)
          """, [op, a.id, b.id, d.sourceMinor, d.destinationMinor]);
              _consumeCredit(op, b, d.destinationMinor);
              final pieces = _consumeLots(op, a, d.sourceMinor);
              var cumulative = 0, allocatedOutput = 0;
              var remainingGrowth = _positiveGrowth(b, d.destinationMinor);
              for (final piece in pieces) {
                cumulative += piece.quantity;
                final targetOutput = MinorUnits.proportional(
                    d.destinationMinor, cumulative, d.sourceMinor);
                final received = targetOutput - allocatedOutput;
                allocatedOutput = targetOutput;
                final carried = math.min(remainingGrowth, received);
                remainingGrowth -= carried;
                if (piece.basisCurrency == b.currency) {
                  _profit(op, b.currency, 'fx',
                      MinorUnits.sum([received, -piece.basisMinor]),
                      category: category);
                } else {
                  final basis = piece.basisCurrency ?? a.currency;
                  final value = piece.basisCurrency == null
                      ? piece.quantity
                      : piece.basisMinor;
                  if (received == 0 &&
                      value > 0 &&
                      b.kind == AccountKind.owned) {
                    throw StateError(
                        'Destination precision cannot preserve all historical basis');
                  }
                  if (carried > 0) {
                    _addLot(op, b, carried, basis,
                        MinorUnits.proportional(value, carried, received));
                  }
                }
              }
              lines.addAll([
                _Line.internal(a.currency, _Role.conversion, d.sourceMinor),
                _Line.bucket(b, d.destinationMinor),
                _Line.internal(
                    b.currency, _Role.conversion, -d.destinationMinor)
              ]);
            }
            if (fee != null) {
              _positive(fee.amount);
              final payer = _bucket(fee.position);
              if (payer.kind != AccountKind.owned) {
                throw ArgumentError(
                    'Exchange fee requires an owned payment account');
              }
              _consumeLots(op, payer, fee.amount);
              lines.addAll([
                _Line.bucket(payer, -fee.amount),
                _Line.internal(payer.currency, _Role.fxFee, fee.amount)
              ]);
            }
            return lines;
          });

  List<ExchangeDetails> exchangeLegs(int operation) =>
      List.unmodifiable(_db.select(
          'SELECT * FROM exchange_leg WHERE operation_id=? ORDER BY id',
          [operation]).map((row) {
        final a = _bucketById(row['source_bucket'] as int),
            b = _bucketById(row['destination_bucket'] as int);
        final sourceMinor = row['source_minor'] as int,
            destinationMinor = row['destination_minor'] as int;
        return ExchangeDetails(
            source: AccountPosition(a.account, a.currency),
            destination: AccountPosition(b.account, b.currency),
            sourceMinor: sourceMinor,
            destinationMinor: destinationMinor,
            rate: ExactExchangeRate(
                source: currency(a.currency),
                destination: currency(b.currency),
                sourceMinor: sourceMinor,
                destinationMinor: destinationMinor));
      }));

  ExchangeDetails exchangeDetails(int operation) {
    final legs = exchangeLegs(operation);
    if (legs.length != 1) {
      throw ArgumentError('Use exchangeLegs for multi-destination operations');
    }
    return legs.single;
  }

  /// Correct an erroneously recorded operation by reversing its complete
  /// ledger footprint, allocations, credit and FX basis and profit events.
  /// This is a correction of the record, not a real-world cancellation/refund.
  /// Dependent later operations must be corrected first, never silently edited.
  int reverseOperation({
    required String requestId,
    required int original,
    required DateTime date,
  }) {
    final originals =
        _db.select('SELECT * FROM operation WHERE id=?', [original]);
    if (originals.isEmpty) throw ArgumentError('Unknown operation');
    final kind = originals.single['kind'];
    final category = originals.single['category_id'] as int?;
    return _record(
        requestId: requestId,
        kind: 'reversal',
        date: date,
        label: 'Reversal',
        reverses: original,
        category: category,
        allowNoPostings: true,
        build: (op) {
          _notBefore(op, original);
          if (!const [
            'opening',
            'income',
            'expense',
            'transfer',
            'exchange',
            'charge',
            'allocate',
            'returnCredit',
            'merchantRefund'
          ].contains(kind)) {
            throw StateError('This linked event needs a dedicated correction');
          }

          for (final q in _db.select('''
            SELECT DISTINCT q.bucket_id,q.cost_bucket FROM obligation q
              WHERE q.operation_id=? OR q.id IN(SELECT obligation_id FROM allocation WHERE operation_id=?)
              OR q.id IN(SELECT obligation_id FROM merchant_refund WHERE operation_id=?)
            ''', [original, original, original])) {
            _requireActiveBucket(_bucketById(q['bucket_id'] as int));
            _requireActiveBucket(_bucketById(q['cost_bucket'] as int));
          }
          // Cancellation replaces prior allocations and adjusts their margin.
          // It is not an ordinary reversal: undoing the original allocation
          // (or removing its funding credit) would undo margin a second time
          // and invalidate the cancellation's historical attribution.
          if (_db.select("""
              SELECT 1 FROM allocation a
              JOIN operation c ON c.id=a.reversed_by AND c.kind='cancelCharge'
              JOIN credit cr ON cr.id=a.credit_id
              WHERE a.operation_id=? OR cr.operation_id=?
              LIMIT 1
              """, [original, original]).isNotEmpty) {
            throw StateError(
                'A cancellation superseded this allocation or credit');
          }

          // Credit created by the original cannot disappear under an active
          // allocation, repayment or consumer from a later operation.
          for (final credit in _db.select(
              'SELECT id FROM credit WHERE operation_id=?', [original])) {
            for (final table in ['allocation', 'credit_use']) {
              for (final dependent in _db.select(
                  'SELECT operation_id,reversed_by FROM $table WHERE credit_id=? AND operation_id!=?',
                  [credit['id'], original])) {
                if (dependent['reversed_by'] == null) {
                  throw StateError('Later credit use must be corrected first');
                }
                _notBefore(op, dependent['reversed_by'] as int);
              }
            }
          }

          for (final q in _db.select(
              'SELECT * FROM obligation WHERE operation_id=?', [original])) {
            if (q['cancelled_by'] != null ||
                q['corrected_by'] != null ||
                _db.select(
                    'SELECT operation_id FROM charge_cancellation WHERE obligation_id=?',
                    [q['id']]).isNotEmpty) {
              throw StateError(
                  'A cancelled or corrected charge cannot be corrected twice');
            }
            for (final dependent in _db.select(
                'SELECT operation_id,reversed_by FROM allocation WHERE obligation_id=? AND operation_id!=?',
                [q['id'], original])) {
              if (dependent['reversed_by'] == null) {
                throw StateError(
                    'Later payment allocation must be corrected first');
              }
              _notBefore(op, dependent['reversed_by'] as int);
            }
          }

          // Cumulative rounding depends on allocation/lot use order; reject
          // corrections beneath still-active later consumers.
          for (final a in _db.select(
              'SELECT * FROM allocation WHERE operation_id=? AND reversed_by IS NULL',
              [original])) {
            for (final dependent in _db.select(
                'SELECT operation_id,reversed_by FROM allocation WHERE obligation_id=? AND id>? AND operation_id!=?',
                [a['obligation_id'], a['id'], original])) {
              if (dependent['reversed_by'] == null) {
                throw StateError('Correct later allocations first');
              }
              _notBefore(op, dependent['reversed_by'] as int);
            }
          }
          for (final lot in _db.select(
              'SELECT id FROM valuation_lot WHERE operation_id=?',
              [original])) {
            for (final dependent in _db.select(
                'SELECT operation_id,reversed_by FROM lot_use WHERE lot_id=? AND operation_id!=?',
                [lot['id'], original])) {
              if (dependent['reversed_by'] == null) {
                throw StateError('Later exchange/transfer consumed this basis');
              }
              _notBefore(op, dependent['reversed_by'] as int);
            }
          }
          for (final use in _db.select(
              'SELECT * FROM lot_use WHERE operation_id=? AND reversed_by IS NULL',
              [original])) {
            for (final dependent in _db.select(
                'SELECT operation_id,reversed_by FROM lot_use WHERE lot_id=? AND id>? AND operation_id!=?',
                [use['lot_id'], use['id'], original])) {
              if (dependent['reversed_by'] == null) {
                throw StateError('Correct later valuation consumption first');
              }
              _notBefore(op, dependent['reversed_by'] as int);
            }
          }

          final lines = <_Line>[];
          for (final p in _db.select(
              'SELECT * FROM posting WHERE operation_id=?', [original])) {
            final bucketId = p['bucket_id'] as int?;
            final amount = -(p['amount'] as int);
            if (bucketId == null) {
              lines.add(_Line.internal(p['currency'] as String,
                  _Role.values.byName(p['internal_role'] as String), amount));
            } else {
              final b = _bucketById(bucketId);
              if (b.kind == AccountKind.counterparty) {
                // The split between ordinary principal and advance credit relies
                // on the position at recording. Later counterparty activity may
                // have used it even without an explicit allocation.
                final later = _db.select("""
              SELECT DISTINCT o.id,r.id AS reversal FROM posting p JOIN operation o
              ON o.id=p.operation_id LEFT JOIN operation r ON r.reverses_id=o.id
              WHERE p.bucket_id=? AND o.id>? AND o.id!=? AND o.kind!='reversal'
              """, [b.id, original, op]);
                for (final dependent in later) {
                  if (dependent['reversal'] == null) {
                    throw StateError(
                        'Correct later counterparty activity first');
                  }
                  _notBefore(op, dependent['reversal'] as int);
                }
              }
              lines.add(_Line.bucket(b, amount));
            }
          }
          // Reverse report events using their original classification.
          for (final p in _db.select(
              'SELECT * FROM profit_event WHERE operation_id=?', [original])) {
            _profit(op, p['currency'] as String, p['kind'] as String,
                -(p['amount'] as int),
                category: p['category_id'] as int?);
          }
          for (final table in [
            'credit',
            'allocation',
            'credit_use',
            'valuation_lot',
            'lot_use',
            'merchant_refund'
          ]) {
            _db.execute(
                'UPDATE $table SET reversed_by=? WHERE operation_id=? AND reversed_by IS NULL',
                [op, original]);
          }
          _db.execute(
              'UPDATE obligation SET corrected_by=? WHERE operation_id=?',
              [op, original]);
          return lines;
        });
  }

  int reverseSimpleOperation({
    required String requestId,
    required int original,
    required DateTime date,
  }) =>
      reverseOperation(requestId: requestId, original: original, date: date);
}
