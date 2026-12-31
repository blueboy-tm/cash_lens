import 'dart:io';
import 'dart:ffi';
import 'dart:isolate';
import 'dart:math' as math;

import 'package:path/path.dart' as p;
import 'package:sqlite3/open.dart';

import 'ledger.dart';
import 'ledger_labels.dart';
import 'legacy_transition.dart';
import 'workspace_backup.dart';
import 'workspace_account_order.dart';

class LedgerSnapshot {
  const LedgerSnapshot(this.currencies, this.accounts, this.categories,
      this.positions, this.reports, this.defaultCurrency,
      {this.archivedAccounts = const []});
  final List<CurrencySpec> currencies;
  final List<LedgerAccount> accounts;
  final List<LedgerAccount> archivedAccounts;
  final List<LedgerCategory> categories;
  final Map<String, PositionSummary> positions;
  final Map<String, FinancialReport> reports;
  final String? defaultCurrency;
}

/// Async file-backed adapter. Every SQLite operation owns its connection on
/// a worker isolate. UI code never holds a SQLite object. Calls from one
/// repository are serialized even when the caller starts overlapping requests.
class WorkspaceRepository {
  WorkspaceRepository(this.directory);
  final String directory;
  Future<void> _tail = Future.value();
  String get ledgerPath => p.join(directory, LegacyTransition.ledgerName);
  String get archivePath => p.join(directory, LegacyTransition.archiveName);
  bool get exists => File(ledgerPath).existsSync();
  bool get hasArchive => File(archivePath).existsSync();

  Future<T> _enqueue<T>(Future<T> Function() action) {
    final result = _tail.then((_) => action());
    _tail = result.then<void>((_) {}, onError: (Object _, StackTrace __) {});
    return result;
  }

  Future<T> call<T>(String command, [Map<String, Object?> args = const {}]) {
    final path = directory;
    return _enqueue(() => _onWorker<T>(path, command, args));
  }

  static Future<T> _onWorker<T>(
          String path, String command, Map<String, Object?> args) =>
      Isolate.run(() => _execute(path, command, args) as T);

  static Object? _execute(
      String workspace, String command, Map<String, Object?> a) {
    // The worker has its own sqlite loader. Linux may only have the
    // versioned runtime installed (no development symlink).
    if (Platform.isLinux) {
      open.overrideFor(OperatingSystem.linux, () {
        try {
          return DynamicLibrary.open('libsqlite3.so');
        } on ArgumentError {
          return DynamicLibrary.open('libsqlite3.so.0');
        }
      });
    }
    final path = p.join(workspace, LegacyTransition.ledgerName);
    final archive = p.join(workspace, LegacyTransition.archiveName);
    if (command == 'export') {
      final legacy = a['legacy'] == true;
      WorkspaceBackup.export(
          legacy ? archive : path, a['destination'] as String,
          legacy: legacy);
      return null;
    }
    if (command == 'restoreFresh') {
      WorkspaceBackup.restoreFresh(a['source'] as String, workspace,
          archive: a['archive'] as String?);
      return null;
    }
    if (command == 'inspectLegacy') {
      return LegacyTransition.inspect(a['source'] as String);
    }
    if (command == 'archiveAccounts') return LegacyTransition.inspect(archive);
    if (command == 'archiveTransactions') {
      return LegacyTransition.transactions(archive, a['account'] as int,
          offset: a['offset'] as int? ?? 0);
    }
    if (command == 'migrate') {
      LegacyTransition.create(
          source: a['source'] as String,
          destination: workspace,
          reviewed: a['reviewed'] as List<LegacyAccountSummary>,
          currencies: a['currencies'] as List<CurrencySpec>,
          openings: a['openings'] as List<OpeningChoice>,
          date: a['date'] as DateTime);
      return null;
    }
    if (command == 'initialize') {
      final destination = Directory(workspace);
      if (FileSystemEntity.typeSync(workspace) !=
          FileSystemEntityType.notFound) {
        throw StateError('Workspace already exists');
      }
      destination.parent.createSync(recursive: true);
      final staged = destination.parent.createTempSync('.cash-lens-new-');
      try {
        final ledger = FinancialLedger.open(
            p.join(staged.path, LegacyTransition.ledgerName));
        try {
          ledger.addCurrency(a['currency'] as CurrencySpec);
          ledger.verifyIntegrity();
        } finally {
          ledger.close();
        }
        if (FileSystemEntity.typeSync(workspace) !=
            FileSystemEntityType.notFound) {
          throw StateError('Workspace already exists');
        }
        staged.renameSync(workspace);
      } finally {
        if (staged.existsSync()) staged.deleteSync(recursive: true);
      }
      return null;
    }
    if (!File(path).existsSync()) throw StateError('Workspace not initialized');
    final l = FinancialLedger.open(path);
    AccountPosition position(String field, [String? currencyField]) =>
        AccountPosition(
            a[field] as int, a[currencyField ?? 'currency'] as String);
    int minor(String field, [String currencyField = 'currency']) =>
        l.currency(a[currencyField] as String).parse(a[field] as String);
    final date = a['date'] as DateTime? ?? DateTime.now();
    // Generated outside this worker by the caller for mutations; retries must
    // deliberately use the same request identifier.
    String id() => a['requestId'] as String;
    final label = a['label'] as String? ?? '';
    final category = a['category'] as int?;
    try {
      switch (command) {
        case 'snapshot':
          final currencies = l.currencies();
          return LedgerSnapshot(
              currencies,
              WorkspaceAccountOrder.apply(
                  workspace, l.accounts(includeEstimates: true)),
              l.categories(),
              l.positions(),
              {
                for (final c in currencies)
                  c.code: l.report(c.code,
                      from: a['from'] as DateTime?,
                      toExclusive: a['toExclusive'] as DateTime?)
              },
              l.defaultCurrency,
              archivedAccounts: l
                  .accounts(includeArchived: true, includeEstimates: true)
                  .where((a) => a.archived)
                  .toList());
        case 'accountOverview':
          return l
              .accounts(includeArchived: true, includeEstimates: true)
              .singleWhere((x) => x.id == a['account']);
        case 'currency':
          l.addCurrency(a['value'] as CurrencySpec);
          return null;
        case 'defaultCurrency':
          l.setDefaultCurrency(a['currency'] as String);
          return null;
        case 'account':
          final newId = l.createAccount(
              a['name'] as String, a['kind'] as AccountKind,
              preferredCurrency: a['currency'] as String?, category: category);
          WorkspaceAccountOrder.appendNew(workspace, newId);
          return newId;
        case 'reorderAccounts':
          WorkspaceAccountOrder.reorder(workspace,
              l.accounts(includeArchived: true), a['accounts'] as List<int>);
          return null;
        case 'renameAccount':
          l.updateAccount(a['account'] as int,
              name: a['name'] as String,
              preferredCurrency: a['currency'] as String?,
              category: category,
              kind: a['kind'] as AccountKind?);
          return null;
        case 'deleteAccount':
          final deletedId = a['account'] as int;
          l.deleteUnusedAccount(deletedId);
          WorkspaceAccountOrder.forget(workspace, deletedId);
          return null;
        case 'archiveAccount':
          l.archiveAccount(a['account'] as int);
          return null;
        case 'restoreAccount':
          l.restoreAccount(a['account'] as int);
          return null;
        case 'category':
          return l.createCategory(a['name'] as String);
        case 'opening':
          return l.openPosition(
              requestId: id(),
              position: position('account'),
              amount: minor('amount'),
              date: date);
        case 'income':
          return l.income(
              requestId: id(),
              position: position('account'),
              amount: minor('amount'),
              label: label,
              date: date,
              category: category);
        case 'expense':
          return l.expense(
              requestId: id(),
              position: position('account'),
              amount: minor('amount'),
              label: label,
              date: date,
              category: category);
        case 'transfer':
          final targets = a['targets'] as List<({int account, String amount})>;
          final code = a['currency'] as String;
          return l.transferSplit(
              requestId: id(),
              from: position('account'),
              destinations: [
                for (final t in targets)
                  TransferDestination(AccountPosition(t.account, code),
                      l.currency(code).parse(t.amount))
              ],
              label: label,
              date: date,
              allocations: a['allocations'] as Map<int, int>?);
        case 'exchange':
          final targets = a['targets'] as List<
              ({
                int account,
                String currency,
                String source,
                String destination
              })>;
          final code = a['currency'] as String;
          return l.exchangeSplit(
              requestId: id(),
              from: position('account'),
              destinations: [
                for (final t in targets)
                  ExchangeDestination(
                      position: AccountPosition(t.account, t.currency),
                      sourceMinor: l.currency(code).parse(t.source),
                      destinationMinor:
                          l.currency(t.currency).parse(t.destination))
              ],
              label: label,
              date: date,
              category: category,
              allocations: a['allocations'] as Map<int, int>?);
        case 'purchase':
          final shares =
              a['shares'] as List<({int account, String cost, String charge})>;
          final code = a['currency'] as String;
          return l.purchase(
              requestId: id(),
              funding: position('account'),
              totalCost: minor('amount'),
              shares: [
                for (final s in shares)
                  PurchaseShare(
                      counterparty: AccountPosition(s.account, code),
                      cost: l.currency(code).parse(s.cost),
                      charge: l.currency(code).parse(s.charge))
              ],
              label: label,
              date: date,
              category: category);
        case 'cancel':
          return l.cancelObligation(
              requestId: id(), obligation: a['obligation'] as int, date: date);
        case 'partialCancel':
          return l.cancelChargePortion(
              requestId: id(),
              obligation: a['obligation'] as int,
              cost: minor('cost'),
              charge: minor('charge'),
              date: date);
        case 'refund':
          return l.refundMerchant(
              requestId: id(),
              obligation: a['obligation'] as int,
              receivedInto: position('account'),
              amount: minor('amount'),
              date: date);
        case 'creditReturn':
          return l.returnCredit(
              requestId: id(),
              funding: position('account'),
              counterparty: position('counterparty'),
              amount: minor('amount'),
              date: date);
        case 'reverse':
          return l.reverseOperation(
              requestId: id(), original: a['operation'] as int, date: date);
        case 'statement':
          final query = (a['search'] as String? ?? '').trim().toLowerCase();
          final localizedKinds =
              (a['localizedKinds'] as Map<String, String>?) ?? const {};
          final rows = l
              .accountStatement(position('account'))
              .where((r) =>
                  query.isEmpty ||
                  r.label.toLowerCase().contains(query) ||
                  r.kind.toLowerCase().contains(query) ||
                  (localizedKinds[r.kind] ?? '')
                      .toLowerCase()
                      .contains(query) ||
                  ledgerDisplayLabel(r.kind, r.label)
                      .toLowerCase()
                      .contains(query) ||
                  ledgerKindLabel(r.kind).toLowerCase().contains(query))
              .toList();
          final pages = math.max(1, (rows.length + 49) ~/ 50);
          final page = (a['page'] as int? ?? 1).clamp(1, pages);
          return (
            rows: rows.skip((page - 1) * 50).take(50).toList(),
            page: page,
            pages: pages,
            count: rows.length
          );
        case 'obligations':
          return l.obligations(position('account'));
        case 'details':
          return l.operationDetails(a['operation'] as int);
        case 'audit':
          l.verifyIntegrity();
          return null;
      }
      throw ArgumentError('Unknown workspace command');
    } finally {
      l.close();
    }
  }
}

// For decimal text inputs, normalize localized digits and the decimal/group
// separators; the exact parser still rejects excess fractional precision.
String normalizeLedgerAmount(String value) {
  var result = value.trim().replaceAll('٬', ',').replaceAll('٫', '.');
  const persian = '۰۱۲۳۴۵۶۷۸۹', arabic = '٠١٢٣٤٥٦٧٨٩';
  for (var i = 0; i < 10; i++) {
    result = result.replaceAll(persian[i], '$i').replaceAll(arabic[i], '$i');
  }
  if (result.contains(',')) {
    if (!RegExp(r'^[+-]?[0-9]{1,3}(,[0-9]{3})+(\.[0-9]+)?$').hasMatch(result)) {
      throw const FormatException('Invalid digit grouping');
    }
    result = result.replaceAll(',', '');
  }
  return result;
}

String formatLedgerAmount(int amount, CurrencySpec currency) {
  final magnitude = BigInt.from(amount).abs();
  final scale = BigInt.from(10).pow(currency.exponent);
  final whole = (magnitude ~/ scale)
      .toString()
      .replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (_) => ',');
  final fraction = currency.exponent == 0
      ? ''
      : '.${(magnitude % scale).toString().padLeft(currency.exponent, '0')}';
  return '${amount < 0 ? '-' : ''}$whole$fraction ${currency.code}';
}
