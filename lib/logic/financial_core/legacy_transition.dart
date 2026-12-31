import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:sqlite3/sqlite3.dart' as sqlite;

import '../backup/backup_restore.dart';
import 'ledger.dart';

class LegacyAccountSummary {
  const LegacyAccountSummary(
      this.id, this.name, this.personal, this.total, this.transactionCount);
  final int id;
  final String name;
  final bool personal;

  /// Approximate v1 REAL total. Never used automatically as an opening amount.
  final String total;
  final int transactionCount;
}

class LegacyTransaction {
  const LegacyTransaction(
      this.id, this.title, this.description, this.amount, this.date);
  final int id;
  final String title, description, amount;
  final DateTime date;
}

class OpeningChoice {
  const OpeningChoice({
    required this.legacyId,
    required this.name,
    required this.kind,
    required this.currency,
    required this.amount,
  });
  final int legacyId;
  final String name, currency, amount;
  final AccountKind kind;
}

/// Reads a user-selected v1 backup without opening it in the v1 ORM or writing
/// to it. No automatic interpretation of personal flags, currencies or old
/// transaction relationships. The new history starts with reviewed positions.
abstract final class LegacyTransition {
  static const archiveName = 'legacy-readonly.sqlite';
  static const ledgerName = 'ledger.sqlite';

  static T _read<T>(String path, T Function(sqlite.Database) action) {
    if (!File(path).existsSync()) throw StateError('Legacy file not found');
    final db = sqlite.sqlite3.open(path, mode: sqlite.OpenMode.readOnly);
    try {
      db.execute('PRAGMA query_only = ON');
      db.execute('PRAGMA trusted_schema = OFF');
      db.execute('BEGIN');
      BackupRestore.validateLegacy(db, 1);
      return action(db);
    } finally {
      db.dispose();
    }
  }

  static List<LegacyAccountSummary> inspect(String path) => _read(
      path,
      (db) => db
          .select('''
SELECT a.id,a.title,a.personal,COALESCE(SUM(t.amount),0) total,COUNT(t.id) n
FROM account a LEFT JOIN txn t ON t.account=a.id GROUP BY a.id ORDER BY a.id
''')
          .map((r) => LegacyAccountSummary(r['id'] as int, r['title'] as String,
              r['personal'] == 1, r['total'].toString(), r['n'] as int))
          .toList());

  static List<LegacyTransaction> transactions(String path, int account,
      {int offset = 0, int limit = 50}) {
    if (offset < 0 || limit < 1 || limit > 100) {
      throw ArgumentError('Invalid archive page');
    }
    return _read(
        path,
        (db) => db
            .select('''
SELECT id,title,description,amount,date FROM txn WHERE account=?
ORDER BY date DESC,id DESC LIMIT ? OFFSET ?
''', [account, limit, offset])
            .map((r) => LegacyTransaction(
                r['id'] as int,
                r['title'] as String,
                r['description'] as String,
                r['amount'].toString(),
                DateTime.fromMillisecondsSinceEpoch((r['date'] as int) * 1000)))
            .toList());
  }

  /// Create both files in a private staging directory, validate the complete
  /// result, then publish the directory. Never overwrite a previous workspace.
  /// [reviewed] contains all old account IDs. Missing opening choices are
  /// explicit exclusions (archive only); their totals are never inferred.
  static void create({
    required String source,
    required String destination,
    required List<LegacyAccountSummary> reviewed,
    required List<CurrencySpec> currencies,
    required List<OpeningChoice> openings,
    required DateTime date,
  }) {
    final target = Directory(p.absolute(destination));
    if (FileSystemEntity.typeSync(target.path) !=
        FileSystemEntityType.notFound) {
      throw StateError('Destination workspace already exists');
    }
    if (currencies.isEmpty) throw ArgumentError('Choose a currency');
    final parent = target.parent;
    parent.createSync(recursive: true);
    final staging = parent.createTempSync('.cash-lens-transition-');
    try {
      final archive = p.join(staging.path, archiveName);
      // VACUUM INTO reads a consistent committed SQLite snapshot including WAL.
      // The source is opened read-only; the live file is never replaced.
      final db = sqlite.sqlite3.open(source, mode: sqlite.OpenMode.readOnly);
      try {
        db.execute('PRAGMA trusted_schema = OFF');
        BackupRestore.validateLegacy(db, 1);
        db.execute('VACUUM INTO ?', [archive]);
      } finally {
        db.dispose();
      }
      final actual = inspect(archive);
      bool same(LegacyAccountSummary a, LegacyAccountSummary b) =>
          a.id == b.id &&
          a.name == b.name &&
          a.personal == b.personal &&
          a.total == b.total &&
          a.transactionCount == b.transactionCount;
      if (reviewed.length != actual.length ||
          List.generate(actual.length, (i) => same(reviewed[i], actual[i]))
              .contains(false)) {
        throw StateError('Legacy accounts changed; review the snapshot again');
      }
      final ids = actual.map((x) => x.id).toSet();
      final seen = <int>{};
      final ledger = FinancialLedger.open(p.join(staging.path, ledgerName));
      try {
        for (final currency in currencies) {
          ledger.addCurrency(currency);
        }
        for (final choice in openings) {
          if (!ids.contains(choice.legacyId) || !seen.add(choice.legacyId)) {
            throw ArgumentError('Invalid or duplicate opening mapping');
          }
          final currency = ledger.currency(choice.currency);
          final amount = currency.parse(choice.amount);
          final id = ledger.createAccount(choice.name, choice.kind,
              preferredCurrency: currency.code);
          final pos = AccountPosition(id, currency.code);
          if (amount != 0) {
            ledger.openPosition(
                requestId: 'legacy-opening-${choice.legacyId}',
                position: pos,
                amount: amount,
                date: date);
          }
          if (ledger.balance(pos) != amount) {
            throw StateError('Opening reconciliation failed');
          }
        }
        ledger.verifyIntegrity();
      } finally {
        ledger.close();
      }
      // Avoid replacing any destination that appeared while staging.
      if (FileSystemEntity.typeSync(target.path) !=
          FileSystemEntityType.notFound) {
        throw StateError('Destination workspace already exists');
      }
      staging.renameSync(target.path);
    } finally {
      if (staging.existsSync()) staging.deleteSync(recursive: true);
    }
  }
}
