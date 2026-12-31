import 'dart:io';
import 'package:cash_lens/logic/financial_core/ledger.dart';
import 'package:cash_lens/logic/financial_core/workspace_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqlite3/sqlite3.dart' as sqlite;
import '../support/test_database.dart';

void main() {
  configureTestSqlite();
  test('backup metadata tampering fails import without publishing new ledger',
      () async {
    final root = Directory.systemTemp.createTempSync('cash-lens-tamper-');
    try {
      final original = WorkspaceRepository(p.join(root.path, 'original'));
      await original.call<void>('initialize',
          {'currency': CurrencySpec(code: 'X', name: 'X', exponent: 0)});
      await original.call<void>('currency',
          {'value': CurrencySpec(code: 'Y', name: 'Y', exponent: 0)});
      final bank = await original.call<int>('account',
          {'name': 'Bank', 'kind': AccountKind.owned, 'currency': 'X'});
      final person = await original.call<int>('account', {
        'name': 'Person',
        'kind': AccountKind.counterparty,
        'currency': 'X'
      });
      final holder = await original.call<int>('account', {
        'name': 'Holding',
        'kind': AccountKind.counterparty,
        'currency': 'Y'
      });
      await original.call<int>('purchase', {
        'requestId': 'p',
        'account': bank,
        'currency': 'X',
        'amount': '90',
        'shares': [(account: person, cost: '90', charge: '100')]
      });
      await original.call<int>('exchange', {
        'requestId': 'x',
        'account': person,
        'currency': 'X',
        'targets': [
          (account: holder, currency: 'Y', source: '100', destination: '200')
        ]
      });
      final backup = p.join(root.path, 'backup.sqlite');
      await original.call<void>('export', {'destination': backup});
      for (final (name, sql) in [
        ('step1', 'UPDATE exchange_leg SET destination_minor=300'),
        ('step2', "UPDATE profit_event SET amount=20 WHERE kind='margin'"),
        ('step3', 'CREATE TABLE rogue(id INTEGER)'),
      ]) {
        final fake = p.join(root.path, '$name.sqlite');
        File(backup).copySync(fake);
        final raw = sqlite.sqlite3.open(fake);
        raw.execute(sql);
        raw.dispose();
        final destination = WorkspaceRepository(p.join(root.path, name));
        await expectLater(
            destination.call<void>('restoreFresh', {'source': fake}),
            throwsA(anything));
        expect(destination.exists, false);
      }
      final good = WorkspaceRepository(p.join(root.path, 'good'));
      await good.call<void>('restoreFresh', {'source': backup});
      expect(
          (await good.call<LedgerSnapshot>('snapshot'))
              .reports['X']!
              .realizedMargin,
          10);
      expect(
          (await original.call<LedgerSnapshot>('snapshot'))
              .reports['X']!
              .realizedMargin,
          10);
    } finally {
      root.deleteSync(recursive: true);
    }
  });
}
