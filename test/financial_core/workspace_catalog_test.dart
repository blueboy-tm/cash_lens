import 'dart:io';

import 'package:cash_lens/logic/financial_core/ledger.dart';
import 'package:cash_lens/logic/financial_core/workspace_catalog.dart';
import 'package:cash_lens/logic/financial_core/workspace_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

void main() {
  test(
      'existing workspace is registered in place; rename, switch and import are isolated',
      () async {
    final root = Directory.systemTemp.createTempSync('cashlens-catalog-');
    try {
      final old = WorkspaceRepository(p.join(root.path, 'cash-lens-v2'));
      await old.call<void>('initialize',
          {'currency': CurrencySpec(code: 'TRY', name: 'Lira', exponent: 2)});
      final bank = await old.call<int>('account',
          {'name': 'Bank', 'kind': AccountKind.owned, 'currency': 'TRY'});
      await old.call<int>('opening', {
        'account': bank,
        'currency': 'TRY',
        'amount': '10000',
        'requestId': 'opening'
      });
      final original = File(old.ledgerPath).readAsBytesSync();
      final catalog = WorkspaceCatalog(root.path);
      var state = await catalog.load();
      expect(state.active.directory, old.directory);
      expect(state.active.initialized, true);
      expect(File(old.ledgerPath).readAsBytesSync(), original);
      state = await catalog.rename(state.activeId, 'Personal');
      expect(state.active.name, 'Personal');
      expect(state.active.directory, old.directory);
      state = await catalog.create('Business');
      final otherId = state.activeId;
      final other = WorkspaceRepository(state.active.directory);
      expect(other.exists, false);
      await other.call<void>('initialize',
          {'currency': CurrencySpec(code: 'USD', name: 'Dollar', exponent: 2)});
      expect(
          (await other.call<LedgerSnapshot>('snapshot')).currencies.single.code,
          'USD');
      state = await WorkspaceCatalog(root.path).load();
      expect(state.activeId, otherId);
      state = await catalog.activate(WorkspaceCatalog.defaultId);
      expect(state.active.name, 'Personal');
      expect(
          (await old.call<LedgerSnapshot>('snapshot')).positions['TRY']!.owned,
          1000000);
      final backup = p.join(root.path, 'backup.sqlite');
      await old.call<void>('export', {'destination': backup});
      state = await catalog.importBackup('Recovered', backup);
      final imported = WorkspaceRepository(state.active.directory);
      expect(imported.directory, isNot(old.directory));
      expect(
          (await imported.call<LedgerSnapshot>('snapshot'))
              .positions['TRY']!
              .owned,
          1000000);
      await imported.call<int>('expense', {
        'account': bank,
        'currency': 'TRY',
        'amount': '100',
        'requestId': 'expense'
      });
      expect(
          (await imported.call<LedgerSnapshot>('snapshot'))
              .positions['TRY']!
              .owned,
          990000);
      expect(
          (await old.call<LedgerSnapshot>('snapshot')).positions['TRY']!.owned,
          1000000);
      expect(File(old.ledgerPath).readAsBytesSync(), original);
      final before = await catalog.load();
      final bad = File(p.join(root.path, 'bad.sqlite'))
        ..writeAsStringSync('invalid');
      await expectLater(
          catalog.importBackup('Invalid', bad.path), throwsA(anything));
      await expectLater(catalog.create('Personal'), throwsStateError);
      final after = await catalog.load();
      expect(after.activeId, before.activeId);
      expect(after.entries.map((e) => e.name).toSet(),
          {'Personal', 'Business', 'Recovered'});
    } finally {
      root.deleteSync(recursive: true);
    }
  });
}
