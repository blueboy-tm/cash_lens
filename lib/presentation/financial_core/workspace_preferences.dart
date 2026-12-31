import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:intl/intl.dart';
import 'package:path/path.dart' as p;

import 'workspace_translations_en.dart';
import 'workspace_translations_extra.dart';
import 'workspace_translations_ar.dart';
import 'workspace_translations_de.dart';
import 'workspace_translations_es.dart';
import 'workspace_translations_fr.dart';

/// Application display settings, intentionally separate from financial data,
/// the workspace catalogue, and exported/restored ledger files.
class WorkspacePreferences extends ChangeNotifier {
  WorkspacePreferences({String? documents})
      : _file = documents == null
            ? null
            : File(p.join(documents, 'cash-lens-v2-ui.json')) {
    initializeDateFormatting();
    final file = _file;
    try {
      if (file != null && file.existsSync()) {
        final value = jsonDecode(file.readAsStringSync()) as Map;
        if (languages.containsKey(value['language'])) {
          language = value['language'] as String;
        }
        if (dateLanguages.containsKey(value['dateLanguage'])) {
          dateLanguage = value['dateLanguage'] as String;
        }
        if (value['namedMonths'] is bool) {
          namedMonths = value['namedMonths'] as bool;
        }
        themeMode = ThemeMode.values
                .where((mode) => mode.name == value['theme'])
                .firstOrNull ??
            themeMode;
      }
    } on Object {
      // Invalid or unavailable display settings never prevent opening a ledger.
    }
  }

  final File? _file;
  String language = 'fa';
  String dateLanguage = 'fa';
  bool namedMonths = false;
  ThemeMode themeMode = ThemeMode.light;

  static const languages = {
    'fa': 'فارسی',
    'en': 'English',
    'tr': 'Türkçe',
    'ku': 'Kurdî (Kurmancî)',
    'ar': 'العربية',
    'de': 'Deutsch',
    'es': 'Español',
    'fr': 'Français',
  };
  static const dateLanguages = {
    'fa': 'فارسی',
    'en': 'English',
    'tr': 'Türkçe',
    'ar': 'العربية',
    'de': 'Deutsch',
    'es': 'Español',
    'fr': 'Français',
  };

  // Flutter's built-in pickers have no Kurmanji material locale; custom app
  // labels are still translated to Kurdish, and native controls use English.
  Locale get materialLocale => Locale(language == 'ku' ? 'en' : language);
  String translate(String key, [List<Object?> args = const []]) {
    final dictionary = switch (language) {
      'en' => workspaceEnglish,
      'tr' => workspaceTurkish,
      'ku' => workspaceKurmanji,
      'ar' => workspaceArabic,
      'de' => workspaceGerman,
      'es' => workspaceSpanish,
      'fr' => workspaceFrench,
      _ => const <String, String>{},
    };
    var result = dictionary[key] ?? key;
    // Replace placeholders once, so user text such as "{1}" is untouched.
    return result.replaceAllMapped(RegExp(r'\{(\d+)\}'), (match) {
      final index = int.parse(match.group(1)!);
      return index < args.length ? args[index].toString() : match.group(0)!;
    });
  }

  String date(DateTime value, {bool time = true}) {
    final d = value.toLocal();
    final pattern =
        '${namedMonths ? 'd MMMM yyyy' : 'yyyy-MM-dd'}${time ? ' HH:mm:ss' : ''}';
    return DateFormat(pattern, dateLanguage).format(d);
  }

  String time(DateTime value) =>
      DateFormat("HH:mm:ss", dateLanguage).format(value.toLocal());

  void update({
    String? language,
    String? dateLanguage,
    bool? namedMonths,
    ThemeMode? themeMode,
  }) {
    final old =
        (this.language, this.dateLanguage, this.namedMonths, this.themeMode);
    if (language != null && languages.containsKey(language)) {
      this.language = language;
    }
    if (dateLanguage != null && dateLanguages.containsKey(dateLanguage)) {
      this.dateLanguage = dateLanguage;
    }
    this.namedMonths = namedMonths ?? this.namedMonths;
    this.themeMode = themeMode ?? this.themeMode;
    final file = _file;
    try {
      if (file != null) {
        file.parent.createSync(recursive: true);
        final stage = File('${file.path}.tmp');
        try {
          stage.writeAsStringSync(
              jsonEncode({
                'language': this.language,
                'dateLanguage': this.dateLanguage,
                'namedMonths': this.namedMonths,
                'theme': this.themeMode.name,
              }),
              flush: true);
          stage.renameSync(file.path);
        } finally {
          if (stage.existsSync()) stage.deleteSync();
        }
      }
    } on Object {
      this.language = old.$1;
      this.dateLanguage = old.$2;
      this.namedMonths = old.$3;
      this.themeMode = old.$4;
      rethrow;
    }
    notifyListeners();
  }
}

class WorkspacePreferencesScope
    extends InheritedNotifier<WorkspacePreferences> {
  const WorkspacePreferencesScope({
    super.key,
    required WorkspacePreferences preferences,
    required super.child,
  }) : super(notifier: preferences);
  static WorkspacePreferences read(BuildContext context) => context
      .getInheritedWidgetOfExactType<WorkspacePreferencesScope>()!
      .notifier!;
  static WorkspacePreferences of(BuildContext context) => context
      .dependOnInheritedWidgetOfExactType<WorkspacePreferencesScope>()!
      .notifier!;
}
