import 'dart:io';

import 'package:cash_lens/logic/financial_core/ledger.dart';
import 'package:cash_lens/logic/financial_core/workspace_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

void main() {
  late Directory temp;
  late WorkspaceRepository repo;
  setUp(() {
    temp = Directory.systemTemp.createTempSync('cashlens-workspace-');
    repo = WorkspaceRepository(p.join(temp.path, 'v2'));
  });
  tearDown(() => temp.deleteSync(recursive: true));

  test('worker persists generic settlement and exact 70-unit profit', () async {
    await repo.call<void>('initialize',
        {'currency': CurrencySpec(code: 'TRY', name: 'Lira', exponent: 2)});
    await repo.call<void>('currency',
        {'value': CurrencySpec(code: 'TOMAN', name: 'Toman', exponent: 0)});
    final bank = await repo.call<int>('account',
        {'name': 'Bank', 'kind': AccountKind.owned, 'currency': 'TRY'});
    final person = await repo.call<int>('account', {
      'name': 'Person',
      'kind': AccountKind.counterparty,
      'currency': 'TRY'
    });
    final holding = await repo.call<int>('account', {
      'name': 'Holding',
      'kind': AccountKind.counterparty,
      'currency': 'TOMAN'
    });
    await repo.call<int>('opening', {
      'requestId': 'o',
      'account': bank,
      'currency': 'TRY',
      'amount': '10000'
    });
    await repo.call<int>('purchase', {
      'requestId': 'p',
      'account': bank,
      'currency': 'TRY',
      'amount': '1000',
      'shares': [(account: person, cost: '1000', charge: '1050')]
    });
    await repo.call<int>('exchange', {
      'requestId': 'x1',
      'account': person,
      'currency': 'TRY',
      'targets': [
        (
          account: holding,
          currency: 'TOMAN',
          source: '1050',
          destination: '6300000'
        )
      ]
    });
    await repo.call<int>('exchange', {
      'requestId': 'x2',
      'account': holding,
      'currency': 'TOMAN',
      'targets': [
        (account: bank, currency: 'TRY', source: '6300000', destination: '1070')
      ]
    });
    final reopened = WorkspaceRepository(repo.directory);
    final snapshot = await reopened.call<LedgerSnapshot>('snapshot');
    expect(snapshot.positions['TRY']!.owned, 1007000);
    expect(snapshot.positions['TRY']!.receivable, 0);
    expect(snapshot.positions['TOMAN']!.receivable, 0);
    expect(snapshot.reports['TRY']!.realizedMargin, 5000);
    expect(snapshot.reports['TRY']!.realizedFx, 2000);
    expect(snapshot.reports['TRY']!.realizedNet, 7000);
    await reopened.call<void>('audit');
    final statement = await reopened
        .call<({List<StatementEntry> rows, int page, int pages, int count})>(
            'statement', {'account': bank, 'currency': 'TRY', 'page': 1});
    expect(statement.count, 3);
    expect(statement.rows.first.balanceAfter, 1007000);
    final localized = await reopened
        .call<({List<StatementEntry> rows, int page, int pages, int count})>(
            'statement', {
      'account': bank,
      'currency': 'TRY',
      'page': 1,
      'search': 'تبدیل ارز'
    });
    expect(localized.count, 1);
    expect(localized.rows.single.kind, 'exchange');
    final turkish = await reopened
        .call<({List<StatementEntry> rows, int page, int pages, int count})>(
            'statement', {
      'account': bank,
      'currency': 'TRY',
      'page': 1,
      'search': 'döviz dönüşümü',
      'localizedKinds': <String, String>{'exchange': 'Döviz dönüşümü'}
    });
    expect(turkish.count, 1);
    expect(turkish.rows.single.kind, 'exchange');
  });
  test('serializes overlapping commands and survives rejected command',
      () async {
    await repo.call<void>('initialize',
        {'currency': CurrencySpec(code: 'USD', name: 'Dollar', exponent: 2)});
    final id = await repo.call<int>('account',
        {'name': 'Cash', 'kind': AccountKind.owned, 'currency': 'USD'});
    Map<String, Object?> args(String request, String amount) => {
          'requestId': request,
          'account': id,
          'currency': 'USD',
          'amount': amount
        };
    final failing = repo.call<int>('income', args('invalid', '1.001'));
    final accepted = repo.call<int>('income', args('valid', '12.34'));
    await expectLater(failing, throwsA(isA<FormatException>()));
    await accepted;
    expect(
        (await repo.call<LedgerSnapshot>('snapshot')).positions['USD']!.owned,
        1234);
  });
  test('localized decimal input rejects malformed grouping', () {
    expect(normalizeLedgerAmount('۱٬۲۳۴٫۵۶'), '1234.56');
    expect(() => normalizeLedgerAmount('1,5'), throwsFormatException);
  });
}
