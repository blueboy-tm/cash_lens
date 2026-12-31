import 'dart:ffi';
import 'dart:io';
import 'dart:isolate';
import 'dart:math';

import 'package:path/path.dart' as p;
import 'package:sqlite3/open.dart';
import 'package:sqlite3/sqlite3.dart' as sqlite;

import 'legacy_transition.dart';
import 'workspace_backup.dart';

class WorkspaceEntry {
  const WorkspaceEntry(
      {required this.id,
      required this.name,
      required this.directory,
      required this.initialized,
      required this.hasArchive,
      this.deletedAt,
      this.purgePending = false,
      this.purgeStarted = false});
  final String id, name, directory;
  final bool initialized, hasArchive;
  final DateTime? deletedAt;
  final bool purgePending, purgeStarted;
}

class WorkspaceCatalogState {
  const WorkspaceCatalogState(this.entries, this.activeId,
      {this.trashedEntries = const []});
  final List<WorkspaceEntry> entries;
  final List<WorkspaceEntry> trashedEntries;
  final String activeId;
  WorkspaceEntry get active =>
      entries.singleWhere((book) => book.id == activeId);
}

/// Only names, selected IDs, and trash status live in this SQLite catalog.
/// Existing v2 data stays in place as the default book. Other books receive
/// opaque, non-user-controlled independent directories.
class WorkspaceCatalog {
  WorkspaceCatalog(this.documents);
  final String documents;
  static const _appId = 1129072179;
  static const _version = 3;
  static const defaultId = 'default';

  Future<WorkspaceCatalogState> load() => _call('load');
  Future<WorkspaceCatalogState> create(String name) =>
      _call('create', name: name);
  Future<WorkspaceCatalogState> rename(String id, String name) =>
      _call('rename', id: id, name: name);
  Future<WorkspaceCatalogState> activate(String id) =>
      _call('activate', id: id);

  /// Recoverable deletion; the book directory is never moved or deleted.
  Future<WorkspaceCatalogState> moveToTrash(String id,
          {String fallbackName = 'دفتر جدید'}) =>
      _call('trash', id: id, name: fallbackName);
  Future<WorkspaceCatalogState> restoreFromTrash(String id) =>
      _call('restore', id: id);

  /// Irreversible removal of a previously trashed, non-active book. Callers
  /// must first obtain explicit confirmation. An interrupted purge keeps a
  /// durable recovery/retry marker instead of making a partially deleted
  /// directory look like a restorable ledger.
  Future<WorkspaceCatalogState> purgeFromTrash(String id) =>
      _call('purge', id: id);
  Future<WorkspaceCatalogState> importBackup(String name, String source,
          {String? archive}) =>
      _call('import', name: name, source: source, archive: archive);

  Future<WorkspaceCatalogState> _call(String command,
      {String? id, String? name, String? source, String? archive}) {
    final root = documents;
    return Isolate.run(
        () => _execute(root, command, id, name, source, archive));
  }

  static String _directory(String documents, String id) {
    if (id == defaultId) return p.join(documents, 'cash-lens-v2');
    if (!RegExp(r'^[0-9a-f]{32}$').hasMatch(id)) {
      throw StateError('Invalid book ID');
    }
    return p.join(documents, 'cash-lens-v2-books', id);
  }

  static String _name(String? value) {
    final result = value?.trim() ?? '';
    if (result.isEmpty || result.length > 80) {
      throw ArgumentError('Book name must contain 1 to 80 characters');
    }
    return result;
  }

  static String _unusedId(sqlite.Database db, String documents) {
    final random = Random.secure();
    late String id;
    do {
      id = List.generate(
              16, (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'))
          .join();
    } while (FileSystemEntity.typeSync(_directory(documents, id),
                followLinks: false) !=
            FileSystemEntityType.notFound ||
        db.select('SELECT id FROM book WHERE id=?', [id]).isNotEmpty);
    return id;
  }

  static String _unusedName(sqlite.Database db, String input) {
    var candidate = input;
    var index = 2;
    while (
        db.select('SELECT id FROM book WHERE name=?', [candidate]).isNotEmpty) {
      final suffix = ' ${index++}';
      candidate =
          input.substring(0, min(input.length, 80 - suffix.length)) + suffix;
    }
    return candidate;
  }

  static String _randomToken() {
    final random = Random.secure();
    return List.generate(
            16, (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'))
        .join();
  }

  static ({String original, String quarantine}) _purgePaths(
      String documents, String id, String token) {
    if (!RegExp(r'^[0-9a-f]{32}$').hasMatch(token)) {
      throw StateError('Invalid purge token');
    }
    // Refuse a linked documents directory or linked managed book parent.
    // Canonicalize once so symlink ancestors above documents do not become
    // part of subsequently generated removal paths.
    if (FileSystemEntity.typeSync(documents, followLinks: false) !=
        FileSystemEntityType.directory) {
      throw StateError('Unsafe workspace root');
    }
    final root = Directory(documents).resolveSymbolicLinksSync();
    final original = _directory(root, id);
    final parent = p.dirname(original);
    final type = FileSystemEntity.typeSync(parent, followLinks: false);
    if (type != FileSystemEntityType.notFound &&
        (type != FileSystemEntityType.directory ||
            !p.equals(Directory(parent).resolveSymbolicLinksSync(), parent))) {
      throw StateError('Unsafe workspace parent');
    }
    return (
      original: original,
      quarantine: p.join(parent, '.cash-lens-purge-$token')
    );
  }

  /// Return false for a nonexistent directory; refuse links, special files,
  /// non-directories, and any path that resolves outside itself. Directory
  /// enumeration never follows links. Recheck immediately before removal.
  static bool _safeTree(String path) {
    final type = FileSystemEntity.typeSync(path, followLinks: false);
    if (type == FileSystemEntityType.notFound) return false;
    if (type != FileSystemEntityType.directory ||
        !p.equals(Directory(path).resolveSymbolicLinksSync(), path)) {
      throw StateError('Unsafe workspace directory');
    }
    // Traverse one level at a time: validate each directory before descending,
    // including Windows junction/reparse paths that resolve to another folder.
    final pending = <Directory>[Directory(path)];
    while (pending.isNotEmpty) {
      final directory = pending.removeLast();
      if (FileSystemEntity.typeSync(directory.path, followLinks: false) !=
              FileSystemEntityType.directory ||
          !p.equals(directory.resolveSymbolicLinksSync(), directory.path)) {
        throw StateError('Unsafe nested workspace directory');
      }
      for (final entity in directory.listSync(followLinks: false)) {
        final childType =
            FileSystemEntity.typeSync(entity.path, followLinks: false);
        if (childType == FileSystemEntityType.directory) {
          pending.add(Directory(entity.path));
        } else if (childType != FileSystemEntityType.file ||
            !p.equals(
                File(entity.path).resolveSymbolicLinksSync(), entity.path)) {
          throw StateError(
              'Refusing to delete a workspace containing a symbolic link or special file');
        }
      }
    }
    return true;
  }

  static sqlite.Row _trashRow(sqlite.Database db, String? id) {
    final rows = db.select(
        'SELECT id,purge_token,purge_phase FROM book '
        'WHERE id=? AND deleted_at IS NOT NULL '
        'AND id != (SELECT book_id FROM selected WHERE id=1)',
        [id]);
    if (rows.isEmpty) throw StateError('Unknown or active book');
    return rows.single;
  }

  static void _resumeTransaction(sqlite.Database db) {
    db.execute('COMMIT');
    db.execute('BEGIN IMMEDIATE');
  }

  static void _purge(sqlite.Database db, String documents, String? id) {
    var row = _trashRow(db, id);
    final book = row['id'] as String;
    var token = row['purge_token'] as String?;
    if (token == null) {
      // Prepare a collision-free quarantine marker durably before the rename.
      // If path validation fails, no marker is committed and no data moves.
      do {
        token = _randomToken();
      } while (FileSystemEntity.typeSync(
                  _purgePaths(documents, book, token).quarantine,
                  followLinks: false) !=
              FileSystemEntityType.notFound ||
          db.select(
              'SELECT id FROM book WHERE purge_token=?', [token]).isNotEmpty);
      _safeTree(_purgePaths(documents, book, token).original);
      db.execute('UPDATE book SET purge_token=?,purge_phase=0 WHERE id=?',
          [token, book]);
      _resumeTransaction(db);
      row = _trashRow(db, book);
      if (row['purge_token'] != token) {
        throw StateError('Purge state changed; retry');
      }
    }

    final paths = _purgePaths(documents, book, token);
    if (row['purge_phase'] == 0) {
      final original = _safeTree(paths.original);
      final quarantine = _safeTree(paths.quarantine);
      if (original && quarantine) {
        throw StateError('Refusing to replace an existing purge quarantine');
      }
      if (original) {
        Directory(paths.original).renameSync(paths.quarantine);
      }
      // Crash before this commit: the original complete directory remains
      // recoverable from quarantine. Crash afterward: never restore potentially
      // partial data; retain the trash entry until cleanup is successful.
      db.execute('UPDATE book SET purge_phase=1 WHERE id=? AND purge_token=?',
          [book, token]);
      _resumeTransaction(db);
      row = _trashRow(db, book);
      if (row['purge_token'] != token || row['purge_phase'] != 1) {
        throw StateError('Purge state changed; retry');
      }
    }

    // Recompute and revalidate all paths after releasing/reacquiring the lock;
    // never touch an unexpected new original directory.
    final checked = _purgePaths(documents, book, token);
    if (_safeTree(checked.original)) {
      throw StateError(
          'Workspace directory unexpectedly exists; refusing to delete it');
    }
    if (_safeTree(checked.quarantine)) {
      Directory(checked.quarantine).deleteSync(recursive: true);
    }
    if (FileSystemEntity.typeSync(checked.quarantine, followLinks: false) !=
        FileSystemEntityType.notFound) {
      throw StateError('Workspace cleanup is incomplete; retry');
    }
    db.execute(
        'DELETE FROM book WHERE id=? AND deleted_at IS NOT NULL', [book]);
  }

  static void _restore(sqlite.Database db, String documents, String? id) {
    final row = _trashRow(db, id);
    final token = row['purge_token'] as String?;
    if (token != null) {
      if (row['purge_phase'] == 1) {
        throw StateError('Permanent deletion has started; retry cleanup');
      }
      // A crash after rename but before phase 1 still has a complete ledger.
      final paths = _purgePaths(documents, row['id'] as String, token);
      final original = _safeTree(paths.original);
      final quarantine = _safeTree(paths.quarantine);
      if (original && quarantine) {
        throw StateError('Refusing to overwrite a workspace while restoring');
      }
      if (quarantine) {
        Directory(paths.quarantine).renameSync(paths.original);
      }
    }
    db.execute(
        'UPDATE book SET deleted_at=NULL,purge_token=NULL,purge_phase=0 WHERE id=?',
        [id]);
  }

  static WorkspaceCatalogState _execute(String documents, String command,
      String? id, String? name, String? source, String? archive) {
    if (Platform.isLinux) {
      open.overrideFor(OperatingSystem.linux, () {
        try {
          return DynamicLibrary.open('libsqlite3.so');
        } on ArgumentError {
          return DynamicLibrary.open('libsqlite3.so.0');
        }
      });
    }
    Directory(documents).createSync(recursive: true);
    final db =
        sqlite.sqlite3.open(p.join(documents, 'cash-lens-v2-catalog.sqlite'));
    String? createdImport;
    bool committed = false;
    try {
      db.execute('PRAGMA busy_timeout=5000');
      db.execute('PRAGMA foreign_keys=ON');
      db.execute('BEGIN IMMEDIATE');
      final appId = db.select('PRAGMA application_id').single.values.single;
      final version = db.select('PRAGMA user_version').single.values.single;
      if (appId != _appId) {
        if (appId != 0 ||
            version != 0 ||
            db
                .select(
                    "SELECT name FROM sqlite_master WHERE name NOT LIKE 'sqlite_%'")
                .isNotEmpty) {
          throw StateError('Refusing to open an unrelated catalog file');
        }
        db.execute(
            'CREATE TABLE book(id TEXT PRIMARY KEY NOT NULL,name TEXT NOT NULL COLLATE NOCASE UNIQUE,deleted_at INTEGER CHECK(deleted_at IS NULL OR deleted_at>=0),purge_token TEXT,purge_phase INTEGER NOT NULL DEFAULT 0 CHECK(purge_phase IN(0,1)))');
        db.execute(
            'CREATE TABLE selected(id INTEGER PRIMARY KEY CHECK(id=1),book_id TEXT NOT NULL REFERENCES book(id))');
        db.execute(
            'INSERT INTO book(id,name) VALUES(?,?)', [defaultId, 'دفتر اصلی']);
        db.execute('INSERT INTO selected(id,book_id) VALUES(1,?)', [defaultId]);
        db.execute('PRAGMA application_id=$_appId');
        db.execute('PRAGMA user_version=$_version');
      } else if (version == 1 || version == 2) {
        // Additive catalog-only migration, leaving every existing identity,
        // selected book and ledger/archive path unchanged.
        if (version == 1) {
          db.execute('ALTER TABLE book ADD COLUMN deleted_at INTEGER '
              'CHECK(deleted_at IS NULL OR deleted_at>=0)');
        }
        db.execute('ALTER TABLE book ADD COLUMN purge_token TEXT');
        db.execute(
            'ALTER TABLE book ADD COLUMN purge_phase INTEGER NOT NULL DEFAULT 0 '
            'CHECK(purge_phase IN(0,1))');
        db.execute('PRAGMA user_version=$_version');
      } else if (version != _version) {
        throw StateError('Unsupported catalog version');
      }
      switch (command) {
        case 'load':
          break;
        case 'rename':
          if (db.select('SELECT id FROM book WHERE id=? AND deleted_at IS NULL',
              [id]).isEmpty) {
            throw StateError('Unknown book');
          }
          db.execute('UPDATE book SET name=? WHERE id=?', [_name(name), id]);
          break;
        case 'activate':
          if (db.select('SELECT id FROM book WHERE id=? AND deleted_at IS NULL',
              [id]).isEmpty) {
            throw StateError('Unknown book');
          }
          db.execute('UPDATE selected SET book_id=? WHERE id=1', [id]);
          break;
        case 'trash':
          if (db.select('SELECT id FROM book WHERE id=? AND deleted_at IS NULL',
              [id]).isEmpty) {
            throw StateError('Unknown or already trashed book');
          }
          final wasActive = db
                  .select('SELECT book_id FROM selected WHERE id=1')
                  .single['book_id'] ==
              id;
          db.execute('UPDATE book SET deleted_at=? WHERE id=?',
              [DateTime.now().millisecondsSinceEpoch, id]);
          if (wasActive) {
            final live = db.select(
                'SELECT id FROM book WHERE deleted_at IS NULL '
                'ORDER BY CASE WHEN id=? THEN 0 ELSE 1 END,name,id LIMIT 1',
                [defaultId]);
            final String nextId;
            if (live.isNotEmpty) {
              nextId = live.single['id'] as String;
            } else {
              // Keep the catalog usable even when its last visible book is
              // trashed. The new ID is distinct from every retained book.
              nextId = _unusedId(db, documents);
              final title = _unusedName(db, _name(name));
              db.execute(
                  'INSERT INTO book(id,name) VALUES(?,?)', [nextId, title]);
            }
            db.execute('UPDATE selected SET book_id=? WHERE id=1', [nextId]);
          }
          break;
        case 'restore':
          _restore(db, documents, id);
          break;
        case 'purge':
          _purge(db, documents, id);
          break;
        case 'create':
        case 'import':
          final title = _name(name);
          if (db
              .select('SELECT id FROM book WHERE name=?', [title]).isNotEmpty) {
            throw StateError('Book name already exists');
          }
          final newId = _unusedId(db, documents);
          final destination = _directory(documents, newId);
          // Restore and audit before adding to the catalog. A rejected/corrupt
          // backup neither creates a selectable entry nor switches active book.
          if (command == 'import') {
            WorkspaceBackup.restoreFresh(source!, destination,
                archive: archive);
            createdImport = destination;
          }
          db.execute('INSERT INTO book(id,name) VALUES(?,?)', [newId, title]);
          db.execute('UPDATE selected SET book_id=? WHERE id=1', [newId]);
          break;
        default:
          throw ArgumentError('Unknown catalog command');
      }
      final active = db
          .select('SELECT book_id FROM selected WHERE id=1')
          .single
          .values
          .single as String;
      final all = db.select(
          'SELECT id,name,deleted_at,purge_token,purge_phase FROM book '
          'ORDER BY deleted_at DESC, CASE WHEN id=? THEN 0 ELSE 1 END,name,id',
          [defaultId]).map((r) {
        final key = r['id'] as String;
        final dir = _directory(documents, key);
        final deletedAt = r['deleted_at'] as int?;
        return WorkspaceEntry(
            id: key,
            name: r['name'] as String,
            directory: dir,
            initialized:
                File(p.join(dir, LegacyTransition.ledgerName)).existsSync(),
            hasArchive:
                File(p.join(dir, LegacyTransition.archiveName)).existsSync(),
            deletedAt: deletedAt == null
                ? null
                : DateTime.fromMillisecondsSinceEpoch(deletedAt, isUtc: true),
            purgePending: r['purge_token'] != null,
            purgeStarted: r['purge_phase'] == 1);
      }).toList(growable: false);
      final entries =
          all.where((book) => book.deletedAt == null).toList(growable: false);
      final trashed =
          all.where((book) => book.deletedAt != null).toList(growable: false);
      if (!entries.any((e) => e.id == active)) {
        throw StateError('Catalog has no active book');
      }
      db.execute('COMMIT');
      committed = true;
      return WorkspaceCatalogState(entries, active, trashedEntries: trashed);
    } catch (_) {
      try {
        db.execute('ROLLBACK');
      } catch (_) {}
      // Only delete a newly generated directory we successfully created during
      // this failed import; never touch an existing workspace or source file.
      if (!committed &&
          createdImport != null &&
          Directory(createdImport).existsSync()) {
        Directory(createdImport).deleteSync(recursive: true);
      }
      rethrow;
    } finally {
      db.dispose();
    }
  }
}
