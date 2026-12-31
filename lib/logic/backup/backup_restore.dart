import 'package:cash_lens/logic/constants/database/database.dart';
import 'package:sqlite3/sqlite3.dart' as sqlite;

/// Restores the existing schema without replacing the active SQLite file.
/// Legacy archive/migration is a separate feature; this accepts schema v1.
class BackupRestore {
  static final Set<Database> _active = {};
  static const _accountColumns = {
    'id': 'INTEGER',
    'title': 'TEXT',
    'description': 'TEXT',
    'created_date': 'INTEGER',
    'personal': 'INTEGER',
  };
  static const _txnColumns = {
    'id': 'INTEGER',
    'title': 'TEXT',
    'account': 'INTEGER',
    'amount': 'REAL',
    'balance': 'REAL',
    'description': 'TEXT',
    'date': 'INTEGER',
  };

  static Future<void> restore(Database target, String path) async {
    if (!_active.add(target)) {
      throw StateError('A backup restore is already in progress');
    }
    sqlite.Database? source;
    try {
      source = sqlite.sqlite3.open(path, mode: sqlite.OpenMode.readOnly);
      // Keep a consistent read snapshot even if the chosen file changes.
      source.execute('PRAGMA query_only = ON');
      source.execute('PRAGMA trusted_schema = OFF');
      source.execute('BEGIN');
      validateLegacy(source, target.schemaVersion);
      final sequences = source.select(
        "SELECT name, seq FROM sqlite_sequence WHERE name IN ('account', 'txn')",
      );
      final names = <String>{};
      for (final row in sequences) {
        if (row['name'] is! String ||
            !names.add(row['name'] as String) ||
            row['seq'] is! int ||
            (row['seq'] as int) < 0) {
          throw const FormatException('Invalid sequence in backup');
        }
      }
      final validatedSource = source;
      // All deletes, inserts and sequence changes belong to the same
      // transaction. An I/O, constraint, or insertion error rolls them back.
      await target.transaction(() async {
        await target.delete(target.txn).go();
        await target.delete(target.account).go();
        await target.customStatement(
          "DELETE FROM sqlite_sequence WHERE name IN ('account', 'txn')",
        );
        for (final row in sequences) {
          await target.customStatement(
            'INSERT INTO sqlite_sequence(name, seq) VALUES (?, ?)',
            [row['name'], row['seq']],
          );
        }
        await _copyRows(
          target,
          validatedSource,
          'account',
          _accountColumns.keys,
        );
        await _copyRows(target, validatedSource, 'txn', _txnColumns.keys);
      });
    } finally {
      try {
        source?.dispose();
      } finally {
        _active.remove(target);
      }
    }
  }

  static void validateLegacy(sqlite.Database db, int expectedVersion) {
    final version = db.select('PRAGMA user_version').single['user_version'];
    if (version != expectedVersion) {
      throw const FormatException('Unsupported backup schema version');
    }
    final tables = db.select(
      "SELECT name, sql FROM sqlite_master WHERE type = 'table' AND name NOT LIKE 'sqlite_%'",
    );
    final names = tables.map((row) => row['name']).toSet();
    if (names.length != 2 ||
        !names.containsAll(['account', 'txn']) ||
        tables.any(
          (row) => !(row['sql'] as String).trimLeft().toUpperCase().startsWith(
                'CREATE TABLE',
              ),
        )) {
      throw const FormatException('Unexpected backup tables');
    }
    _validateColumns(db, 'account', _accountColumns);
    _validateColumns(db, 'txn', _txnColumns);
    final integrity = db.select('PRAGMA integrity_check');
    if (integrity.length != 1 || integrity.single.values.single != 'ok') {
      throw const FormatException('Corrupt backup database');
    }
    if (db.select('PRAGMA foreign_key_check').isNotEmpty ||
        db
            .select(
              'SELECT 1 FROM txn t LEFT JOIN account a ON t.account = a.id WHERE a.id IS NULL LIMIT 1',
            )
            .isNotEmpty) {
      throw const FormatException('Backup contains invalid references');
    }
    if (db.select(
          '''SELECT 1 FROM account WHERE
          typeof(id) != 'integer' OR typeof(title) != 'text' OR
          typeof(description) != 'text' OR typeof(created_date) != 'integer' OR
          typeof(personal) != 'integer' OR personal NOT IN (0, 1) LIMIT 1''',
        ).isNotEmpty ||
        db.select(
          '''SELECT 1 FROM txn WHERE
          typeof(id) != 'integer' OR typeof(title) != 'text' OR
          typeof(account) != 'integer' OR typeof(description) != 'text' OR
          typeof(date) != 'integer' OR typeof(amount) NOT IN ('integer', 'real') OR
          typeof(balance) NOT IN ('integer', 'real') OR
          abs(amount) > 1.7976931348623157e308 OR abs(balance) > 1.7976931348623157e308 LIMIT 1''',
        ).isNotEmpty) {
      throw const FormatException('Backup contains invalid financial data');
    }
  }

  static void _validateColumns(
    sqlite.Database db,
    String table,
    Map<String, String> expected,
  ) {
    // The table and column identifiers below come only from our constants.
    final info = db.select('PRAGMA table_info($table)');
    if (info.length != expected.length ||
        info.any((row) {
          return expected[row['name']] != row['type'] ||
              row['notnull'] != 1 ||
              (row['name'] == 'id' ? row['pk'] != 1 : row['pk'] != 0);
        })) {
      throw const FormatException('Unexpected backup columns');
    }
  }

  static Future<void> _copyRows(
    Database target,
    sqlite.Database source,
    String table,
    Iterable<String> columns,
  ) async {
    final fields = columns.join(', ');
    final placeholders = List.filled(columns.length, '?').join(', ');
    final statement = source.prepare('SELECT $fields FROM $table ORDER BY id');
    try {
      final cursor = statement.selectCursor();
      final rows = <List<Object?>>[];
      while (cursor.moveNext()) {
        rows.add(columns.map((field) => cursor.current[field]).toList());
        if (rows.length >= 500) {
          await _insertBatch(target, table, fields, placeholders, rows);
          rows.clear();
        }
      }
      if (rows.isNotEmpty) {
        await _insertBatch(target, table, fields, placeholders, rows);
      }
    } finally {
      statement.dispose();
    }
  }

  static Future<void> _insertBatch(
    Database target,
    String table,
    String fields,
    String placeholders,
    List<List<Object?>> rows,
  ) {
    return target.batch((batch) {
      for (final row in rows) {
        batch.customStatement(
          'INSERT INTO $table ($fields) VALUES ($placeholders)',
          row,
        );
      }
    });
  }
}
