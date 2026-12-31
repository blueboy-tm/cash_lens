import 'package:cash_lens/presentation/financial_core/workspace_translations_en.dart';
import 'package:cash_lens/presentation/financial_core/workspace_translations_extra.dart';
import 'package:cash_lens/presentation/financial_core/workspace_translations_ar.dart';
import 'package:cash_lens/presentation/financial_core/workspace_translations_de.dart';
import 'package:cash_lens/presentation/financial_core/workspace_translations_es.dart';
import 'package:cash_lens/presentation/financial_core/workspace_translations_fr.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
      'translated workspace labels cover the same keys and preserve placeholders',
      () {
    final placeholder = RegExp(r'\{\d+\}');
    List<String> tokens(String value) =>
        placeholder.allMatches(value).map((m) => m.group(0)!).toList()..sort();
    for (final dictionary in [
      workspaceEnglish,
      workspaceTurkish,
      workspaceKurmanji,
      workspaceArabic,
      workspaceGerman,
      workspaceSpanish,
      workspaceFrench,
    ]) {
      expect(dictionary.keys.toSet(), workspaceEnglish.keys.toSet());
      for (final entry in dictionary.entries) {
        expect(entry.value.trim(), isNotEmpty, reason: entry.key);
        expect(tokens(entry.value), tokens(entry.key), reason: entry.key);
      }
    }
  });
}
