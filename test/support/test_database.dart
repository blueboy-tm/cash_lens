import 'dart:ffi';
import 'dart:io';

import 'package:cash_lens/logic/constants/database/database.dart';
import 'package:drift/native.dart';
import 'package:sqlite3/open.dart';

/// Linux distributions normally ship the versioned SQLite runtime even when
/// an unversioned development symlink is not installed. Desktop application
/// builds continue to use their own normal SQLite loader.
void configureTestSqlite() {
  if (Platform.isLinux) {
    open.overrideFor(OperatingSystem.linux, () {
      try {
        return DynamicLibrary.open('libsqlite3.so');
      } on ArgumentError {
        return DynamicLibrary.open('libsqlite3.so.0');
      }
    });
  }
}

Database createTestDatabase() => Database.withExecutor(NativeDatabase.memory());
