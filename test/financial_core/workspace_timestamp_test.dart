import 'dart:io';

import 'package:cash_lens/logic/financial_core/ledger.dart';
import 'package:cash_lens/logic/financial_core/workspace_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

void main() {
  test('exact time survives statement order, reopen and backup restore',
      () async {
    final root = Directory.systemTemp.createTempSync('cashlens-time-');
    try {
      final repo = WorkspaceRepository(p.join(root.path, 'original'));
      await repo.call<void>('initialize', {
        'currency': CurrencySpec(code: 'TRY', name: 'Lira', exponent: 2),
      });
      final bank = await repo.call<int>('account', {
        'name': 'Bank',
        'kind': AccountKind.owned,
        'currency': 'TRY',
      });
      final earlier = DateTime.utc(2026, 7, 4, 7, 14, 52, 123);
      final later = DateTime.utc(2026, 7, 4, 19, 41, 21, 456);
      Future<int> record(String id, DateTime date) => repo.call<int>('income', {
            'requestId': id,
            'account': bank,
            'currency': 'TRY',
            'amount': '5',
            'date': date,
          });
      final lateId = await record('later', later);
      final earlyId = await record('earlier', earlier);
      final backup = p.join(root.path, 'backup.sqlite');
      await repo.call<void>('export', {'destination': backup});
      final restored = WorkspaceRepository(p.join(root.path, 'restored'));
      await restored.call<void>('restoreFresh', {'source': backup});
      for (final ledger in [WorkspaceRepository(repo.directory), restored]) {
        final statement = await ledger.call<
            ({
              List<StatementEntry> rows,
              int page,
              int pages,
              int count
            })>('statement', {'account': bank, 'currency': 'TRY'});
        expect(statement.rows.map((r) => r.operationId), [lateId, earlyId]);
        expect(statement.rows.map((r) => r.date), [later, earlier]);
        final details = await ledger
            .call<OperationDetails>('details', {'operation': earlyId});
        expect(details.date, earlier);
        final range = await ledger.call<LedgerSnapshot>('snapshot', {
          'from': DateTime.utc(2026, 7, 4, 12),
          'toExclusive': DateTime.utc(2026, 7, 5)
        });
        expect(range.reports['TRY']!.income, 500);
        await ledger.call<void>('audit');
      }
    } finally {
      root.deleteSync(recursive: true);
    }
  });
}
