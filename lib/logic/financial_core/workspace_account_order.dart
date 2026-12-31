import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import 'ledger.dart';

/// Per-book presentation preference, separate from financial transactions.
/// Invalid or missing settings fall back to the existing ledger order.
abstract final class WorkspaceAccountOrder {
  static const fileName = 'account-order.json';

  static List<int> _read(String workspace) {
    final path = p.join(workspace, fileName);
    try {
      if (FileSystemEntity.typeSync(path, followLinks: false) !=
          FileSystemEntityType.file) {
        return const [];
      }
      final file = File(path);
      if (file.lengthSync() > 1024 * 1024) return const [];
      final value = jsonDecode(file.readAsStringSync());
      if (value is! List || value.any((id) => id is! int)) return const [];
      return List<int>.from(value).toSet().toList();
    } on Object {
      return const [];
    }
  }

  static List<LedgerAccount> apply(
      String workspace, List<LedgerAccount> accounts) {
    final items = {for (final account in accounts) account.id: account};
    return [
      for (final id in _read(workspace))
        if (items.containsKey(id)) items.remove(id)!,
      ...items.values,
    ];
  }

  static void _write(String workspace, List<int> ids) {
    final target = p.join(workspace, fileName);
    final kind = FileSystemEntity.typeSync(target, followLinks: false);
    if (kind != FileSystemEntityType.notFound &&
        kind != FileSystemEntityType.file) {
      throw StateError('Account order file is not a regular file');
    }
    final stage = Directory(workspace).createTempSync('.account-order-');
    try {
      final file = File(p.join(stage.path, fileName));
      file.writeAsStringSync(jsonEncode(ids), flush: true);
      file.renameSync(target);
    } finally {
      stage.deleteSync(recursive: true);
    }
  }

  /// Require every currently active account exactly once: a stale or malformed
  /// request must not hide accounts. Archived accounts remain recoverable.
  static void reorder(
      String workspace, List<LedgerAccount> all, List<int> ids) {
    final active = all.where((a) => !a.archived).map((a) => a.id).toSet();
    if (ids.length != active.length ||
        ids.toSet().length != ids.length ||
        !active.containsAll(ids)) {
      throw ArgumentError('Account list changed; refresh and try again');
    }
    final archived = apply(workspace, all.where((a) => a.archived).toList());
    _write(workspace, [...ids, ...archived.map((a) => a.id)]);
  }

  /// Once manual ordering is enabled, a new account always appends, even when
  /// SQLite reuses the identity of a previously deleted empty account.
  static void appendNew(String workspace, int id) {
    final order = _read(workspace);
    if (order.isEmpty) return;
    try {
      _write(workspace, [...order.where((value) => value != id), id]);
    } on Object {
      // An optional display preference must never make a committed financial
      // account creation look like a failed operation.
    }
  }

  static void forget(String workspace, int id) {
    final order = _read(workspace);
    if (!order.contains(id)) return;
    try {
      _write(workspace, order.where((value) => value != id).toList());
    } on Object {
      // The ledger deletion already committed; do not report a false failure.
    }
  }
}
