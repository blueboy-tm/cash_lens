part of 'ledger.dart';

extension FinancialLedgerAudit on FinancialLedger {
  /// Verify that a backup has the precise known v1 ledger schema, not an
  /// attacker-supplied table, view or trigger with matching application ID.
  void verifyBackupSchema({bool priorVersion = false}) {
    final fresh = FinancialLedger.memory();
    try {
      List<({String name, String type, String sql})> schema(
              sqlite.Database db) =>
          db
              .select(
                  "SELECT name,type,sql FROM sqlite_master WHERE name NOT LIKE 'sqlite_%' ORDER BY type,name")
              .map((r) => (
                    name: r['name'] as String,
                    type: r['type'] as String,
                    sql: (r['sql'] as String)
                        .replaceAll(RegExp(r'\s+'), ' ')
                        .trim()
                  ))
              .toList();
      final a = schema(_db);
      final b = schema(fresh._db)
          .where(
              (entry) => !priorVersion || entry.name != 'operation_description')
          .toList();
      if (a.length != b.length ||
          List.generate(a.length, (i) => a[i] == b[i]).contains(false)) {
        throw const FormatException('Unexpected financial backup schema');
      }
    } finally {
      fresh.close();
    }
  }

  void _auditMetadata() {
    // Complete per-operation margin and FX events are reconstructed from the
    // journal's linked allocation, cancellation, exchange and valuation rows.
    final expected = <(int, String, String, int?), BigInt>{};
    void profit(
        int op, String currency, String kind, int? category, int amount) {
      if (amount == 0) return;
      final key = (op, currency, kind, category == 0 ? null : category);
      expected.update(key, (n) => n + BigInt.from(amount),
          ifAbsent: () => BigInt.from(amount));
    }

    int? categoryOf(int op) => _db.select(
        'SELECT category_id FROM operation WHERE id=?',
        [op]).single['category_id'] as int?;
    for (final a in _db.select('''
      SELECT a.*,b.currency,q.operation_id AS charge_operation FROM allocation a
      JOIN obligation q ON q.id=a.obligation_id JOIN bucket b ON b.id=q.bucket_id
      ''')) {
      final currency = a['currency'] as String,
          category = categoryOf(a['charge_operation'] as int);
      final amount = a['margin'] as int;
      profit(a['operation_id'] as int, currency, 'margin', category, amount);
      if (a['reversed_by'] case final int rev) {
        profit(rev, currency, 'margin', category, -amount);
      }
    }
    for (final q in _db.select(
        'SELECT q.*,b.currency FROM obligation q JOIN bucket b ON b.id=q.bucket_id')) {
      var cost = q['cost_minor'] as int, charge = q['charge_minor'] as int;
      final currency = q['currency'] as String,
          op = q['operation_id'] as int,
          category = categoryOf(q['operation_id'] as int);
      if (charge == 0) profit(op, currency, 'margin', category, -cost);
      for (final c in _db.select('''
        SELECT c.* FROM charge_cancellation c JOIN operation o ON o.id=c.operation_id
        WHERE c.obligation_id=? ORDER BY o.effective_ms,o.id
        ''', [q['id']])) {
        final event = c['operation_id'] as int;
        if (charge == 0) profit(event, currency, 'margin', category, cost);
        cost -= c['cost_minor'] as int;
        charge -= c['charge_minor'] as int;
        if (charge == 0) profit(event, currency, 'margin', category, -cost);
      }
      if (q['corrected_by'] case final int rev) {
        if (charge == 0) profit(rev, currency, 'margin', category, cost);
      }
    }

    if (_db
        .select(
            "SELECT e.id FROM exchange_leg e JOIN operation o ON o.id=e.operation_id WHERE o.kind!='exchange' LIMIT 1")
        .isNotEmpty) {
      throw StateError('Exchange metadata attached to another operation');
    }
    for (final operation in _db
        .select("SELECT id,category_id FROM operation WHERE kind='exchange'")) {
      final op = operation['id'] as int,
          category = operation['category_id'] as int?;
      final legs = _db.select(
          'SELECT * FROM exchange_leg WHERE operation_id=? ORDER BY id', [op]);
      if (legs.isEmpty) throw StateError('Exchange missing its legs');
      final sourceId = legs.first['source_bucket'] as int;
      final source = _bucketById(sourceId);
      final expectedBuckets = <int, BigInt>{}, actualBuckets = <int, BigInt>{};
      final expectedInternal = <String, BigInt>{},
          actualInternal = <String, BigInt>{};
      void add<K>(Map<K, BigInt> m, K k, int n) => m
          .update(k, (v) => v + BigInt.from(n), ifAbsent: () => BigInt.from(n));
      final targets = <int>{};
      // Uses created by exchange legs are recorded in leg order; fee uses
      // follow the legs. Unpriced portions have no lot_use and no gain.
      final uses = _db.select('''
        SELECT u.*,l.basis_currency FROM lot_use u JOIN valuation_lot l ON l.id=u.lot_id
        WHERE u.operation_id=? AND l.bucket_id=? ORDER BY u.id
        ''', [op, sourceId]);
      var useIndex = 0;
      final gains = <String, BigInt>{};
      for (final e in legs) {
        final destinationId = e['destination_bucket'] as int;
        final destination = _bucketById(destinationId);
        final src = e['source_minor'] as int,
            dst = e['destination_minor'] as int;
        if (e['source_bucket'] != sourceId ||
            source.currency == destination.currency ||
            !targets.add(destinationId) ||
            src <= 0 ||
            dst <= 0) {
          throw StateError('Invalid exchange legs');
        }
        add(expectedBuckets, sourceId, -src);
        add(expectedBuckets, destinationId, dst);
        add(expectedInternal, source.currency, src);
        add(expectedInternal, destination.currency, -dst);
        var cumulative = 0, allocated = 0;
        while (useIndex < uses.length && cumulative < src) {
          final u = uses[useIndex];
          final quantity = u['quantity'] as int;
          if (quantity > src - cumulative) break;
          cumulative += quantity;
          final received =
              MinorUnits.proportional(dst, cumulative, src) - allocated;
          allocated += received;
          if (u['basis_currency'] == destination.currency) {
            final gain = MinorUnits.sum([received, -(u['basis_minor'] as int)]);
            add(gains, destination.currency, gain);
          }
          useIndex++;
        }
      }
      String? feeCurrency;
      int fee = 0;
      for (final p
          in _db.select('SELECT * FROM posting WHERE operation_id=?', [op])) {
        if (p['bucket_id'] case final int b) {
          add(actualBuckets, b, p['amount'] as int);
        } else if (p['internal_role'] == 'conversion') {
          add(actualInternal, p['currency'] as String, p['amount'] as int);
        } else if (p['internal_role'] == 'fxFee' &&
            feeCurrency == null &&
            (p['amount'] as int) > 0) {
          feeCurrency = p['currency'] as String;
          fee = p['amount'] as int;
        } else {
          throw StateError('Unexpected exchange posting');
        }
      }
      for (final code in {...expectedInternal.keys, ...actualInternal.keys}) {
        if ((expectedInternal[code] ?? BigInt.zero) !=
            (actualInternal[code] ?? BigInt.zero)) {
          throw StateError('Exchange amounts disagree with internal postings');
        }
      }
      var feeFound = false;
      for (final id in {...expectedBuckets.keys, ...actualBuckets.keys}) {
        final difference = (actualBuckets[id] ?? BigInt.zero) -
            (expectedBuckets[id] ?? BigInt.zero);
        if (difference == BigInt.zero) continue;
        final bucket = _bucketById(id);
        if (feeFound ||
            feeCurrency != bucket.currency ||
            bucket.kind != AccountKind.owned ||
            difference != -BigInt.from(fee)) {
          throw StateError(
              'Exchange legs disagree with visible account postings');
        }
        feeFound = true;
      }
      if (feeCurrency != null && !feeFound) {
        throw StateError('Missing exchange fee withdrawal');
      }
      final reversal = _db.select(
          'SELECT id FROM operation WHERE reverses_id=?', [op]).firstOrNull;
      for (final g in gains.entries) {
        final value = MinorUnits.checked(g.value);
        profit(op, g.key, 'fx', category, value);
        if (reversal != null) {
          profit(reversal['id'] as int, g.key, 'fx', category, -value);
        }
      }
    }
    final actual = <(int, String, String, int?), BigInt>{};
    for (final row in _db.select('SELECT * FROM profit_event')) {
      final key = (
        row['operation_id'] as int,
        row['currency'] as String,
        row['kind'] as String,
        row['category_id'] as int?
      );
      actual.update(key, (n) => n + BigInt.from(row['amount'] as int),
          ifAbsent: () => BigInt.from(row['amount'] as int));
    }
    for (final k in {...expected.keys, ...actual.keys}) {
      if ((actual[k] ?? BigInt.zero) != (expected[k] ?? BigInt.zero)) {
        throw StateError(
            'Profit events do not reconcile to recorded allocation and valuation history');
      }
    }
  }
}
