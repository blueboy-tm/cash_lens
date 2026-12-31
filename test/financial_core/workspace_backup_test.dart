import 'dart:io';
import 'package:cash_lens/logic/financial_core/ledger.dart';
import 'package:cash_lens/logic/financial_core/workspace_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

void main() {
  test(
      'worker backup can restore verified exact positions into a new workspace only',
      () async {
    final temp = Directory.systemTemp.createTempSync('cashlens-v2-backup-');
    try {
      final repo = WorkspaceRepository(p.join(temp.path, 'v2'));
      await repo.call<void>('initialize',
          {'currency': CurrencySpec(code: 'USD', name: 'Dollar', exponent: 2)});
      final id = await repo.call<int>('account',
          {'name': 'Wallet', 'kind': AccountKind.owned, 'currency': 'USD'});
      await repo.call<int>('opening', {
        'requestId': 'opening',
        'account': id,
        'currency': 'USD',
        'amount': '-12.34'
      });
      final file = p.join(temp.path, 'backup.sqlite');
      final original = File(repo.ledgerPath).readAsBytesSync();
      await repo.call<void>('export', {'destination': file});
      expect(File(repo.ledgerPath).readAsBytesSync(), original);
      await expectLater(
          repo.call<void>('export', {'destination': repo.ledgerPath}),
          throwsA(isA<StateError>()));
      final restore = WorkspaceRepository(p.join(temp.path, 'restore'));
      await restore.call<void>('restoreFresh', {'source': file});
      expect(
          (await restore.call<LedgerSnapshot>('snapshot'))
              .positions['USD']!
              .owned,
          -1234);
      await restore.call<void>('audit');
      await expectLater(restore.call<void>('restoreFresh', {'source': file}),
          throwsA(isA<StateError>()));
      final bad = File(p.join(temp.path, 'bad.sqlite'))
        ..writeAsStringSync('not a database');
      final failed = WorkspaceRepository(p.join(temp.path, 'failed'));
      await expectLater(failed.call<void>('restoreFresh', {'source': bad.path}),
          throwsA(anything));
      expect(failed.exists, false);
      expect(File(repo.ledgerPath).readAsBytesSync(), original);
    } finally {
      temp.deleteSync(recursive: true);
    }
  });
}
