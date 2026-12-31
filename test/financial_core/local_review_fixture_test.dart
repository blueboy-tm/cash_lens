import 'dart:io';
import 'package:cash_lens/logic/financial_core/ledger.dart';
import 'package:flutter_test/flutter_test.dart';
import '../support/test_database.dart';

void main() {
  configureTestSqlite();
  final path = Platform.environment['CASHLENS_AUDIT_FIXTURE'];
  test('current isolated test ledger passes enhanced metadata audit', () {
    final ledger = FinancialLedger.open(path!);
    try {
      ledger.verifyBackupSchema();
      ledger.verifyIntegrity();
    } finally {
      ledger.close();
    }
  }, skip: path == null);
}
