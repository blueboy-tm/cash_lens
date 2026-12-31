import 'dart:math';
import 'dart:io';
import 'package:path_provider/path_provider.dart';
import 'package:path/path.dart' as p;
import 'package:share_plus/share_plus.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import 'package:cash_lens/logic/financial_core/ledger.dart';
import 'package:cash_lens/logic/financial_core/ledger_labels.dart';
import 'package:cash_lens/logic/financial_core/legacy_transition.dart';
import 'package:cash_lens/logic/financial_core/workspace_repository.dart';
import 'package:cash_lens/logic/financial_core/workspace_catalog.dart';
import 'package:cash_lens/presentation/base/theme/cash_lens_theme.dart';
import 'package:cash_lens/presentation/base/widgets/desktop_refresh_button.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'ledger_amount_formatter.dart';
import 'workspace_preferences.dart';
import 'workspace_window_appearance.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

part 'workspace_forms.dart';
part 'workspace_reports.dart';

String _tr(BuildContext context, String key, [List<Object?> args = const []]) =>
    WorkspacePreferencesScope.of(context).translate(key, args);
String _date(BuildContext context, DateTime value, {bool time = true}) =>
    WorkspacePreferencesScope.of(context).date(value, time: time);

const _workspaceLocales = [
  Locale('fa'),
  Locale('en'),
  Locale('tr'),
  Locale('ar'),
  Locale('de'),
  Locale('es'),
  Locale('fr'),
];

ThemeData _workspaceTheme({required bool dark}) {
  final base = dark ? CashLensTheme.dark() : CashLensTheme.light();
  return base.copyWith(
    cardTheme: CardThemeData(
        clipBehavior: Clip.antiAlias,
        color: base.colorScheme.surface,
        elevation: 0,
        shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
            side: BorderSide(color: base.colorScheme.outlineVariant))),
    floatingActionButtonTheme: FloatingActionButtonThemeData(
        backgroundColor: base.colorScheme.primary,
        foregroundColor: base.colorScheme.onPrimary,
        elevation: 0,
        focusElevation: 0,
        hoverElevation: 0,
        highlightElevation: 0),
  );
}

void _saveDisplaySetting(BuildContext context, VoidCallback update) {
  try {
    update();
  } catch (e) {
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(e.toString())));
  }
}

Widget _displaySettings(BuildContext context, {bool enabled = true}) {
  final prefs = WorkspacePreferencesScope.of(context);
  Widget options<T>(String label, T selected, Map<T, String> values,
          ValueChanged<T> changed) =>
      Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: DropdownButtonFormField<T>(
            key: ValueKey(label),
            isExpanded: true,
            initialValue: selected,
            decoration: InputDecoration(labelText: _tr(context, label)),
            items: [
              for (final item in values.entries)
                DropdownMenuItem(
                    value: item.key,
                    child: Text(item.value, overflow: TextOverflow.ellipsis))
            ],
            onChanged: !enabled
                ? null
                : (v) {
                    if (v != null) {
                      _saveDisplaySetting(context, () => changed(v));
                    }
                  },
          ));
  return Card(
      child: Padding(
          padding: const EdgeInsets.all(12),
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            options(
                'زبان برنامه',
                prefs.language,
                WorkspacePreferences.languages,
                (v) => prefs.update(language: v)),
            options(
                'تم برنامه',
                prefs.themeMode,
                {
                  ThemeMode.light: _tr(context, 'روشن'),
                  ThemeMode.dark: _tr(context, 'تاریک'),
                  ThemeMode.system: _tr(context, 'سیستم'),
                },
                (v) => prefs.update(themeMode: v)),
            Text(_tr(context, 'تاریخ و زمان'),
                style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 12),
            options(
                'زبان نمایش تاریخ',
                prefs.dateLanguage,
                WorkspacePreferences.dateLanguages,
                (v) => prefs.update(dateLanguage: v)),
            options(
                'قالب تاریخ',
                prefs.namedMonths,
                {
                  false: _tr(context, 'عددی'),
                  true: _tr(context, 'نام ماه'),
                },
                (v) => prefs.update(namedMonths: v)),
            Text(_date(context, DateTime.now()), textAlign: TextAlign.center),
          ])));
}

/// Owns the selected repository. Changing the active book replaces its
/// navigation stack and view state, preventing stale forms from writing into
/// the newly selected workspace.
class LedgerCatalogApp extends StatefulWidget {
  const LedgerCatalogApp({super.key, required this.catalog, this.pickBackup});
  final WorkspaceCatalog catalog;
  final Future<String?> Function(String title)? pickBackup;
  @override
  State<LedgerCatalogApp> createState() => _LedgerCatalogAppState();
}

class _LedgerCatalogAppState extends State<LedgerCatalogApp> {
  late final WorkspacePreferences preferences =
      WorkspacePreferences(documents: widget.catalog.documents);
  @override
  void dispose() {
    preferences.dispose();
    super.dispose();
  }

  WorkspaceCatalogState? state;
  String? error;
  bool loading = false;
  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    if (loading) return;
    setState(() {
      loading = true;
      error = null;
    });
    try {
      final next = await widget.catalog.load();
      if (mounted) setState(() => state = next);
    } catch (e) {
      if (mounted) setState(() => error = e.toString());
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  Future<void> _manage(BuildContext context) async {
    final current = state;
    if (current == null) return;
    final result = await Navigator.of(context).push<WorkspaceCatalogState>(
        MaterialPageRoute(
            builder: (_) => _WorkspaceCatalogScreen(
                catalog: widget.catalog,
                initial: current,
                pickBackup: widget.pickBackup)));
    if (!mounted) return;
    if (result != null) {
      setState(() => state = result);
    } else {
      await _load(); // name-only edits were saved even if the user used Back.
    }
  }

  @override
  Widget build(BuildContext context) {
    final active = state?.active;
    if (active == null) {
      return MaterialApp(
          title: 'Cash Lens',
          locale: preferences.materialLocale,
          supportedLocales: _workspaceLocales,
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          theme: _workspaceTheme(dark: false),
          darkTheme: _workspaceTheme(dark: true),
          themeMode: preferences.themeMode,
          builder: (_, child) => WorkspaceWindowAppearance(child: child!),
          home: Scaffold(
              body: Center(
                  child: loading
                      ? const CircularProgressIndicator()
                      : Column(mainAxisSize: MainAxisSize.min, children: [
                          Text(error ??
                              preferences.translate("دفترها باز نشدند")),
                          FilledButton(
                              onPressed: _load,
                              child: Text(preferences.translate("تلاش مجدد"))),
                        ]))));
    }
    final legacy = p.join(widget.catalog.documents, 'cash_lens.sqlite');
    return LedgerWorkspaceApp(
        key: ValueKey(active.id),
        legacySource: File(legacy).existsSync() ? legacy : null,
        repository: WorkspaceRepository(active.directory),
        workspaceName: active.name,
        preferences: preferences,
        onManage: _manage);
  }
}

class _WorkspaceCatalogScreen extends StatefulWidget {
  const _WorkspaceCatalogScreen(
      {required this.catalog, required this.initial, this.pickBackup});
  final WorkspaceCatalog catalog;
  final WorkspaceCatalogState initial;
  final Future<String?> Function(String title)? pickBackup;
  @override
  State<_WorkspaceCatalogScreen> createState() =>
      _WorkspaceCatalogScreenState();
}

class _WorkspaceCatalogScreenState extends State<_WorkspaceCatalogScreen> {
  late WorkspaceCatalogState state = widget.initial;
  bool busy = false;
  String? error;
  Future<void> _apply(Future<WorkspaceCatalogState> Function() action,
      {bool leave = false, bool refreshOnError = false}) async {
    if (busy) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final result = await action();
      if (!mounted) return;
      setState(() => state = result);
      if (leave) Navigator.pop(context, result);
    } catch (e) {
      if (mounted && refreshOnError) {
        try {
          final latest = await widget.catalog.load();
          if (mounted) setState(() => state = latest);
        } catch (_) {
          // Preserve the original actionable error if reloading also fails.
        }
      }
      if (mounted) setState(() => error = e.toString());
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<String?> _pick(String title) async {
    if (widget.pickBackup != null) return widget.pickBackup!(title);
    return (await FilePicker.platform.pickFiles(dialogTitle: title))
        ?.files
        .single
        .path;
  }

  Future<void> _create() async {
    final name = await showDialog<String>(
        context: context,
        builder: (_) => _NameDialog(title: _tr(context, "نام دفتر جدید")));
    if (name != null && mounted) {
      await _apply(() => widget.catalog.create(name), leave: true);
    }
  }

  Future<void> _rename(WorkspaceEntry entry) async {
    final name = await showDialog<String>(
        context: context,
        builder: (_) => _NameDialog(
            title: _tr(context, "ویرایش نام دفتر"), initial: entry.name));
    if (name != null && mounted) {
      await _apply(() => widget.catalog.rename(entry.id, name));
    }
  }

  Future<void> _trash(WorkspaceEntry book) async {
    if (busy) return;
    final wasActive = book.id == state.activeId;
    final ok = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
              title: Text(_tr(dialogContext, 'حذف دفتر')),
              content: SingleChildScrollView(
                  child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(_tr(
                      dialogContext,
                      'دفتر «{0}» به سطل زباله منتقل می‌شود. هیچ حساب، تراکنش یا فایل پشتیبانی پاک نمی‌شود؛ هر زمان می‌توانید دفتر را بازگردانید.',
                      [book.name])),
                  if (wasActive) ...[
                    const SizedBox(height: 12),
                    Text(_tr(dialogContext,
                        'چون این دفتر فعال است، دفتر دیگری باز می‌شود. اگر دفتر دیگری باقی نماند، یک دفتر خالی جدید ساخته می‌شود.')),
                  ],
                ],
              )),
              actions: [
                TextButton(
                    onPressed: () => Navigator.pop(dialogContext, false),
                    child: Text(_tr(dialogContext, 'انصراف'))),
                FilledButton(
                    style: FilledButton.styleFrom(
                        backgroundColor:
                            Theme.of(dialogContext).colorScheme.error,
                        foregroundColor:
                            Theme.of(dialogContext).colorScheme.onError),
                    onPressed: () => Navigator.pop(dialogContext, true),
                    child: Text(_tr(dialogContext, 'انتقال به سطل زباله'))),
              ],
            ));
    if (ok != true || !mounted) return;
    final fallback = _tr(context, 'دفتر جدید');
    // Do not leave the old repository accessible if it was just trashed.
    await _apply(
        () => widget.catalog.moveToTrash(book.id, fallbackName: fallback),
        leave: wasActive);
  }

  Future<void> _restore(WorkspaceEntry book) =>
      _apply(() => widget.catalog.restoreFromTrash(book.id));

  Future<void> _purge(WorkspaceEntry book) async {
    if (busy) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (_) => _PermanentPurgeDialog(bookName: book.name),
    );
    if (confirmed != true || !mounted) return;
    await _apply(() => widget.catalog.purgeFromTrash(book.id),
        refreshOnError: true);
  }

  Future<void> _import() async {
    if (busy) return;
    final source = await _pick(_tr(context, "انتخاب فایل پشتیبان دفتر"));
    if (source == null || !mounted) return;
    final name = await showDialog<String>(
        context: context,
        builder: (_) =>
            _NameDialog(title: _tr(context, "نام دفتر بازیابی‌شده")));
    if (name == null || !mounted) return;
    final withArchive = await showDialog<bool>(
        context: context,
        builder: (_) => AlertDialog(
                title: Text(_tr(context, "وارد کردن آرشیو قدیمی")),
                content: Text(_tr(context,
                    "اگر فایل پشتیبان آرشیو جداگانه دارید، می‌توانید آن را هم به همین دفتر تازه وارد کنید. دفترهای موجود دست‌نخورده می‌مانند.")),
                actions: [
                  TextButton(
                      onPressed: () => Navigator.pop(context),
                      child: Text(_tr(context, "انصراف"))),
                  TextButton(
                      onPressed: () => Navigator.pop(context, false),
                      child: Text(_tr(context, "بدون آرشیو"))),
                  FilledButton(
                      onPressed: () => Navigator.pop(context, true),
                      child: Text(_tr(context, "انتخاب آرشیو"))),
                ]));
    if (withArchive == null || !mounted) return;
    String? archive;
    if (withArchive) {
      archive = await _pick(_tr(context, "انتخاب فایل پشتیبان آرشیو"));
      if (archive == null || !mounted) return;
    }
    await _apply(
        () => widget.catalog.importBackup(name, source, archive: archive),
        leave: true);
  }

  @override
  Widget build(BuildContext context) => PopScope(
      canPop: !busy,
      child: Scaffold(
          appBar: AppBar(
              title: Text(_tr(context, "مدیریت دفترها")),
              leading: IconButton(
                  tooltip: _tr(context, "بازگشت"),
                  icon: const Icon(Icons.arrow_back),
                  onPressed:
                      busy ? null : () => Navigator.pop(context, state))),
          body: ListView(padding: const EdgeInsets.all(16), children: [
            Text(_tr(context,
                "هر دفتر حساب‌ها، ارزها، تراکنش‌ها و گزارش‌های مستقل خودش را دارد.")),
            const SizedBox(height: 12),
            FilledButton.icon(
                onPressed: busy ? null : _create,
                icon: const Icon(Icons.add),
                label: Text(_tr(context, "ساخت دفتر جدید"))),
            const SizedBox(height: 8),
            OutlinedButton.icon(
                onPressed: busy ? null : _import,
                icon: const Icon(Icons.file_upload_outlined),
                label: Text(_tr(context, "وارد کردن بکاپ به دفتر جدید"))),
            const SizedBox(height: 16),
            if (busy) const LinearProgressIndicator(),
            if (error != null)
              Text(error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error)),
            Text(_tr(context, 'دفترهای فعال'),
                style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 8),
            for (final book in state.entries)
              Card(
                  child: Column(children: [
                ListTile(
                  leading: Icon(book.id == state.activeId
                      ? Icons.check_circle
                      : Icons.menu_book_outlined),
                  title: Text(book.name),
                  subtitle: Text(
                      '${book.id == state.activeId ? _tr(context, "دفتر فعال • ") : ''}${book.initialized ? _tr(context, "آماده") : _tr(context, "هنوز راه‌اندازی نشده")}'),
                  onTap: busy
                      ? null
                      : () => _apply(() => widget.catalog.activate(book.id),
                          leave: true),
                ),
                Padding(
                  padding: const EdgeInsetsDirectional.only(end: 8, bottom: 4),
                  child:
                      Row(mainAxisAlignment: MainAxisAlignment.end, children: [
                    IconButton(
                        tooltip: _tr(context, "ویرایش نام دفتر"),
                        icon: const Icon(Icons.edit_outlined),
                        onPressed: busy ? null : () => _rename(book)),
                    IconButton(
                        tooltip: _tr(context, 'حذف دفتر'),
                        icon: const Icon(Icons.delete_outline),
                        color: Theme.of(context).colorScheme.error,
                        onPressed: busy ? null : () => _trash(book)),
                  ]),
                ),
              ])),
            const SizedBox(height: 24),
            Text(_tr(context, 'سطل زبالهٔ دفترها'),
                style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 8),
            Text(_tr(context,
                'دفترهای حذف‌شده در اینجا قابل بازگردانی‌اند و نام آن‌ها محفوظ می‌ماند.')),
            const SizedBox(height: 8),
            if (state.trashedEntries.isEmpty)
              Text(_tr(context, 'سطل زباله خالی است.')),
            for (final book in state.trashedEntries)
              Card(
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                    ListTile(
                      leading: const Icon(Icons.delete_outline),
                      title: Text(book.name),
                      subtitle: Text(_tr(context, 'حذف‌شده در {0}',
                          [_date(context, book.deletedAt!)])),
                    ),
                    if (book.purgePending)
                      Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 16),
                          child: Text(_tr(
                              context,
                              book.purgeStarted
                                  ? 'حذف دائمی ناتمام است؛ برای تکمیل دوباره تلاش کنید.'
                                  : 'حذف دائمی در مرحلهٔ آماده‌سازی متوقف شده است؛ می‌توانید دفتر را بازگردانید یا حذف را دوباره انجام دهید.'))),
                    Padding(
                        padding:
                            const EdgeInsetsDirectional.only(end: 8, bottom: 4),
                        child: Row(
                            mainAxisAlignment: MainAxisAlignment.end,
                            children: [
                              IconButton(
                                  tooltip: _tr(context, 'بازگردانی دفتر'),
                                  icon: const Icon(Icons.restore),
                                  onPressed: busy || book.purgeStarted
                                      ? null
                                      : () => _restore(book)),
                              IconButton(
                                  tooltip: _tr(context, 'حذف دائمی دفتر'),
                                  icon:
                                      const Icon(Icons.delete_forever_outlined),
                                  color: Theme.of(context).colorScheme.error,
                                  onPressed: busy ? null : () => _purge(book)),
                            ])),
                  ])),
          ])));
}

class _PermanentPurgeDialog extends StatefulWidget {
  const _PermanentPurgeDialog({required this.bookName});
  final String bookName;
  @override
  State<_PermanentPurgeDialog> createState() => _PermanentPurgeDialogState();
}

class _PermanentPurgeDialogState extends State<_PermanentPurgeDialog> {
  final TextEditingController typed = TextEditingController();
  @override
  void dispose() {
    typed.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
          title: Text(_tr(context, 'حذف دائمی دفتر')),
          content: SingleChildScrollView(
              child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(_tr(
                  context,
                  'دفتر «{0}» و تمام حساب‌ها، تراکنش‌ها و آرشیو داخل آن برای همیشه حذف می‌شوند. این کار قابل بازگشت نیست. فایل‌های پشتیبان خارج از پوشهٔ دفتر دست‌نخورده می‌مانند.',
                  [widget.bookName])),
              const SizedBox(height: 12),
              Text(_tr(context, 'برای تأیید، نام دقیق دفتر را وارد کنید.')),
              const SizedBox(height: 8),
              SelectableText(widget.bookName,
                  style: Theme.of(context).textTheme.titleMedium),
              const SizedBox(height: 8),
              TextField(
                  controller: typed,
                  autocorrect: false,
                  enableSuggestions: false,
                  decoration:
                      InputDecoration(labelText: _tr(context, 'نام دقیق دفتر')),
                  onChanged: (_) => setState(() {})),
            ],
          )),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: Text(_tr(context, 'انصراف'))),
            FilledButton(
                style: FilledButton.styleFrom(
                    backgroundColor: Theme.of(context).colorScheme.error,
                    foregroundColor: Theme.of(context).colorScheme.onError),
                onPressed: typed.text == widget.bookName
                    ? () => Navigator.pop(context, true)
                    : null,
                child: Text(_tr(context, 'حذف دائمی'))),
          ]);
}

/// Sign is always from the owner's perspective: positive counterparty
/// balance is receivable; negative means money owed to that person.
Color _balanceColor(BuildContext context, int amount) {
  final theme = Theme.of(context);
  final dark = theme.brightness == Brightness.dark;
  return amount == 0
      ? theme.colorScheme.onSurfaceVariant
      : amount > 0
          ? (dark ? const Color(0xff83d8b4) : CashLensTheme.positive)
          : (dark ? const Color(0xffffaaa5) : CashLensTheme.negative);
}

String _balanceLabel(BuildContext context, AccountKind kind, int amount) =>
    kind == AccountKind.counterparty
        ? (amount == 0
            ? _tr(context, "تسویه‌شده")
            : amount > 0
                ? _tr(context, "طلب من")
                : _tr(context, "بدهی من"))
        : (amount < 0 ? _tr(context, "کسری موجودی") : _tr(context, "موجودی"));
Widget _amountLine(BuildContext context, String label, String value,
    {Color? color, bool strong = false, bool compact = false}) {
  final theme = Theme.of(context);
  final baseStyle = compact ? theme.textTheme.bodySmall : null;
  return Padding(
      padding: EdgeInsets.symmetric(vertical: compact ? 2 : 4),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Expanded(
            child: Text(label,
                style: (baseStyle ?? const TextStyle())
                    .copyWith(color: theme.colorScheme.onSurfaceVariant))),
        const SizedBox(width: 10),
        Flexible(
            child: Align(
                alignment: AlignmentDirectional.centerEnd,
                child: Text(value,
                    textDirection: TextDirection.ltr,
                    style: (baseStyle ?? const TextStyle()).copyWith(
                        color: color ?? theme.colorScheme.onSurface,
                        fontWeight:
                            strong ? FontWeight.w700 : FontWeight.w500)))),
      ]));
}

class LedgerWorkspaceApp extends StatefulWidget {
  const LedgerWorkspaceApp(
      {super.key,
      required this.repository,
      this.workspaceName = 'دفتر جدید',
      this.onManage,
      this.legacySource,
      this.preferences});
  final WorkspaceRepository repository;
  final String workspaceName;
  final Future<void> Function(BuildContext)? onManage;
  final WorkspacePreferences? preferences;
  final String? legacySource;

  @override
  State<LedgerWorkspaceApp> createState() => _LedgerWorkspaceAppState();
}

class _LedgerWorkspaceAppState extends State<LedgerWorkspaceApp> {
  late final WorkspacePreferences preferences =
      widget.preferences ?? WorkspacePreferences();
  @override
  void dispose() {
    if (widget.preferences == null) preferences.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => WorkspacePreferencesScope(
        preferences: preferences,
        child: ListenableBuilder(
            listenable: preferences,
            builder: (context, _) => MaterialApp(
                  title: 'Cash Lens',
                  debugShowCheckedModeBanner: false,
                  theme: _workspaceTheme(dark: false),
                  darkTheme: _workspaceTheme(dark: true),
                  themeMode: preferences.themeMode,
                  builder: (_, child) =>
                      WorkspaceWindowAppearance(child: child!),
                  locale: preferences.materialLocale,
                  supportedLocales: _workspaceLocales,
                  localizationsDelegates: GlobalMaterialLocalizations.delegates,
                  home: WorkspaceHome(
                      repository: widget.repository,
                      workspaceName: widget.workspaceName,
                      legacySource: widget.legacySource,
                      onManage: widget.onManage),
                )),
      );
}

class WorkspaceHome extends StatefulWidget {
  const WorkspaceHome(
      {super.key,
      required this.repository,
      this.workspaceName = 'دفتر جدید',
      this.legacySource,
      this.onManage});
  final WorkspaceRepository repository;
  final String workspaceName;
  final Future<void> Function(BuildContext)? onManage;
  final String? legacySource;
  @override
  State<WorkspaceHome> createState() => _WorkspaceHomeState();
}

class _WorkspaceHomeState extends State<WorkspaceHome> {
  LedgerSnapshot? _data;
  bool _busy = false;
  String? _error;
  int _tab = 0;
  String _period = 'all';
  WorkspaceRepository get repo => widget.repository;
  @override
  void initState() {
    super.initState();
    if (repo.exists) _refresh();
  }

  Future<void> _run(Future<void> Function() action) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await action();
      if (repo.exists) {
        final now = DateTime.now();
        final from = switch (_period) {
          'year' => DateTime(now.year),
          'month' => DateTime(now.year, now.month),
          'day' => DateTime(now.year, now.month, now.day),
          _ => null
        };
        final to = switch (_period) {
          'year' => DateTime(now.year + 1),
          'month' => DateTime(now.year, now.month + 1),
          'day' => DateTime(now.year, now.month, now.day + 1),
          _ => null
        };
        final snapshot = await repo.call<LedgerSnapshot>(
            'snapshot', {'from': from, 'toExclusive': to});
        if (mounted) setState(() => _data = snapshot);
      }
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _refresh() => _run(() async {});
  Future<void> _addCurrency({bool first = false}) async {
    final currency = await showDialog<CurrencySpec>(
        context: context, builder: (_) => const _CurrencyDialog());
    if (currency == null || !mounted) return;
    await _run(() async {
      await repo.call<void>(first ? 'initialize' : 'currency',
          {first ? 'currency' : 'value': currency});
    });
  }

  Future<void> _migrate([String? existingSource]) async {
    final path = existingSource ??
        (await FilePicker.platform.pickFiles(
                dialogTitle: _tr(context, "انتخاب نسخهٔ پشتیبان قدیمی"),
                type: FileType.any))
            ?.files
            .single
            .path;
    if (path == null || !mounted) return;
    await _run(() async {
      final accounts = await repo
          .call<List<LegacyAccountSummary>>('inspectLegacy', {'source': path});
      if (!mounted) return;
      final plan = await Navigator.of(context).push<_MigrationPlan>(
          MaterialPageRoute(
              builder: (_) => _MigrationScreen(accounts: accounts)));
      if (plan == null) return;
      await repo.call<void>('migrate', {
        'source': path,
        'reviewed': accounts,
        'currencies': plan.currencies,
        'openings': plan.openings,
        'date': plan.date,
      });
    });
  }

  Future<void> _restoreFresh() async {
    final selected = await FilePicker.platform
        .pickFiles(dialogTitle: _tr(context, "انتخاب بکاپ دفتر جدید"));
    final source = selected?.files.single.path;
    if (source == null || !mounted) return;
    final also = await showDialog<bool>(
        context: context,
        builder: (_) => AlertDialog(
              title: Text(_tr(context, "آرشیو قدیمی")),
              content: Text(_tr(context,
                  "اگر جداگانه از آرشیو قدیمی بکاپ گرفته‌اید، می‌توانید آن را هم اضافه کنید.")),
              actions: [
                TextButton(
                    onPressed: () => Navigator.pop(context, false),
                    child: Text(_tr(context, "بدون آرشیو"))),
                FilledButton(
                    onPressed: () => Navigator.pop(context, true),
                    child: Text(_tr(context, "انتخاب آرشیو")))
              ],
            ));
    if (also == null || !mounted) return;
    String? archive;
    if (also) {
      archive = (await FilePicker.platform
              .pickFiles(dialogTitle: _tr(context, "انتخاب بکاپ آرشیو")))
          ?.files
          .single
          .path;
      if (archive == null) return;
    }
    await _run(() async {
      await repo
          .call<void>('restoreFresh', {'source': source, 'archive': archive});
    });
  }

  Future<void> _export({bool legacy = false}) async {
    final name =
        'cash-lens-${legacy ? 'archive' : 'v2'}-${DateTime.now().millisecondsSinceEpoch}.sqlite';
    if (Platform.isAndroid || Platform.isIOS) {
      final directory = await getTemporaryDirectory();
      final stage = await directory.createTemp('cash-lens-export-');
      final target = p.join(stage.path, name);
      await _run(() async {
        await repo
            .call<void>('export', {'destination': target, 'legacy': legacy});
        if (mounted) {
          final box = context.findRenderObject() as RenderBox?;
          await SharePlus.instance.share(ShareParams(
              files: [XFile(target)],
              sharePositionOrigin: box == null
                  ? null
                  : box.localToGlobal(Offset.zero) & box.size));
        }
      });
      return;
    }
    final destination = await FilePicker.platform.saveFile(
        dialogTitle: _tr(context, "ذخیرهٔ فایل پشتیبان"), fileName: name);
    if (destination == null) return;
    await _run(() async {
      await repo
          .call<void>('export', {'destination': destination, 'legacy': legacy});
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(_tr(context, "فایل پشتیبان ذخیره شد"))));
      }
    });
  }

  Future<void> _account([LedgerAccount? existing]) async {
    final data = _data;
    if (data == null) return;
    final result = await showDialog<Map<String, Object?>>(
        context: context,
        builder: (_) => _AccountDialog(data: data, existing: existing));
    if (result == null) return;
    await _run(() async {
      if (existing == null) {
        await repo.call<int>('account', result);
      } else {
        await repo
            .call<void>('renameAccount', {...result, 'account': existing.id});
      }
    });
  }

  Future<void> _accountAction(LedgerAccount account, String action) async {
    if (action == 'edit') {
      await _account(account);
      return;
    }
    if (action == 'restore') {
      await _run(() async {
        await repo.call<void>('restoreAccount', {'account': account.id});
      });
      return;
    }
    final archive = action == 'archive';
    final ok = await showDialog<bool>(
        context: context,
        builder: (_) => AlertDialog(
              title: Text(archive
                  ? _tr(context, "بایگانی حساب")
                  : _tr(context, "حذف حساب")),
              content: Text(archive
                  ? _tr(
                      context,
                      "حساب «{0}» به آرشیو منتقل می‌شود. تاریخچه و مانده‌ها محفوظ می‌مانند و هر زمان قابل بازگردانی است.",
                      [
                          account.name
                        ])
                  : _tr(context, "حساب «{0}» که تراکنشی ندارد حذف شود؟",
                      [account.name])),
              actions: [
                TextButton(
                    onPressed: () => Navigator.pop(context, false),
                    child: Text(_tr(context, "انصراف"))),
                FilledButton(
                    onPressed: () => Navigator.pop(context, true),
                    child: Text(archive
                        ? _tr(context, "بایگانی")
                        : _tr(context, "حذف"))),
              ],
            ));
    if (ok != true || !mounted) return;
    await _run(() async {
      await repo.call<void>(archive ? 'archiveAccount' : 'deleteAccount',
          {'account': account.id});
    });
  }

  Future<void> _operation({LedgerAccount? account}) async {
    final data = _data;
    if (data == null) return;
    final changed = await Navigator.of(context).push<bool>(MaterialPageRoute(
        builder: (_) =>
            _OperationScreen(data: data, repository: repo, initial: account)));
    if (changed == true && mounted) await _refresh();
  }

  Future<void> _category() async {
    final name = await showDialog<String>(
        context: context,
        builder: (_) => _NameDialog(title: _tr(context, "دسته‌بندی جدید")));
    if (name != null) {
      await _run(() async {
        await repo.call<int>('category', {'name': name});
      });
    }
  }

  Future<void> _statement(LedgerAccount account) async {
    final action = await Navigator.of(context).push<String>(MaterialPageRoute(
        builder: (_) => _StatementScreen(
            repository: repo, data: _data!, account: account)));
    if (!mounted) return;
    await _refresh();
    if (action != null && mounted && _data != null) {
      final current = [..._data!.accounts, ..._data!.archivedAccounts]
          .where((a) => a.id == account.id)
          .firstOrNull;
      if (current != null) {
        await _accountAction(current,
            action == 'delete' && current.hasHistory ? 'archive' : action);
      }
    }
  }

  String _money(int value, String code) => formatLedgerAmount(
      value, _data!.currencies.firstWhere((c) => c.code == code));
  Widget _value(String label, String value, {Color? color}) => Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 5),
      child: _amountLine(context, label, value, color: color, strong: true));
  List<Widget> _dashboard() {
    final d = _data!;
    if (d.accounts.isEmpty && d.archivedAccounts.isEmpty) {
      return [
        const SizedBox(height: 30),
        Icon(Icons.account_balance_wallet_outlined,
            size: 72, color: Theme.of(context).colorScheme.primary),
        Center(child: Text(_tr(context, "هنوز حسابی وجود ندارد"))),
        const SizedBox(height: 16),
        FilledButton.icon(
            onPressed: _busy ? null : _account,
            icon: const Icon(Icons.add),
            label: Text(_tr(context, "افزودن اولین حساب"))),
      ];
    }
    return [
      Text(_tr(context, "خلاصهٔ مالی"),
          style: Theme.of(context).textTheme.headlineSmall),
      Wrap(spacing: 8, children: [
        for (final choice in {
          'all': _tr(context, "همه"),
          'year': _tr(context, "امسال"),
          'month': _tr(context, "این ماه"),
          'day': _tr(context, "امروز")
        }.entries)
          ChoiceChip(
              label: Text(choice.value),
              selected: _period == choice.key,
              onSelected: _busy
                  ? null
                  : (_) {
                      setState(() => _period = choice.key);
                      _refresh();
                    }),
      ]),
      const SizedBox(height: 12),
      FilledButton.icon(
          onPressed: _busy
              ? null
              : d.accounts.isEmpty
                  ? _account
                  : () => _operation(),
          icon: const Icon(Icons.add),
          label: Text(d.accounts.isEmpty
              ? _tr(context, "افزودن حساب")
              : _tr(context, "ثبت تراکنش"))),
      const SizedBox(height: 8),
      OutlinedButton.icon(
          onPressed: _busy
              ? null
              : () => Navigator.of(context).push<void>(MaterialPageRoute(
                  builder: (_) => _ReportsScreen(repository: repo, data: d))),
          icon: const Icon(Icons.bar_chart),
          label: Text(_tr(context, 'گزارش‌ها'))),
      const SizedBox(height: 12),
      for (final c in [
        ...d.currencies.where((c) => c.code == d.defaultCurrency),
        ...d.currencies.where((c) => c.code != d.defaultCurrency)
      ])
        Card(
            child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
              ListTile(title: Text(c.name), subtitle: Text(c.code)),
              _value(_tr(context, "موجودی حساب‌ها"),
                  _money(d.positions[c.code]?.owned ?? 0, c.code)),
              if (d.positions[c.code]?.receivable != 0 &&
                  d.positions[c.code]?.receivable != null)
                _value(_tr(context, "طلب از دیگران"),
                    _money(d.positions[c.code]!.receivable, c.code),
                    color: _balanceColor(context, 1)),
              if (d.positions[c.code]?.payable != 0 &&
                  d.positions[c.code]?.payable != null)
                _value(_tr(context, "بدهی به دیگران"),
                    _money(d.positions[c.code]!.payable, c.code),
                    color: _balanceColor(context, -1)),
              const Divider(),
              if (d.reports[c.code] case final report?) ...[
                _value(
                    _tr(context, "درآمد مستقیم"), _money(report.income, c.code),
                    color: _balanceColor(context, report.income)),
                if (report.expectedMargin != 0 ||
                    report.realizedMargin != 0) ...[
                  _value(_tr(context, "سود خرید مورد انتظار"),
                      _money(report.expectedMargin, c.code)),
                  _value(_tr(context, "سود خرید قطعی"),
                      _money(report.realizedMargin, c.code),
                      color: _balanceColor(context, report.realizedMargin)),
                ],
                if (report.realizedFx != 0)
                  _value(_tr(context, "سود یا زیان تبدیل"),
                      _money(report.realizedFx, c.code),
                      color: _balanceColor(context, report.realizedFx)),
                const Divider(),
                _value(_tr(context, "کل عایدی قطعی"),
                    _money(report.realizedEarnings, c.code),
                    color: _balanceColor(context, report.realizedEarnings)),
                _value(_tr(context, "هزینه"), _money(report.expense, c.code),
                    color: _balanceColor(context, -report.expense)),
                _value(_tr(context, "خالص پس از هزینه"),
                    _money(report.realizedNet, c.code),
                    color: _balanceColor(context, report.realizedNet)),
              ] else
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: Text(
                    _tr(context,
                        'مبلغ گزارش از محدودهٔ پشتیبانی‌شده خارج است. دوره یا دسته‌بندی دیگری را انتخاب کنید.'),
                    style:
                        TextStyle(color: Theme.of(context).colorScheme.error),
                  ),
                ),
            ])),
      const SizedBox(height: 12),
      OutlinedButton(
          onPressed: () => setState(() => _tab = 1),
          child: Text(_tr(context, "مشاهدهٔ حساب‌ها"))),
    ];
  }

  Future<void> _reorderAccounts() async {
    final accounts = _data?.accounts;
    if (_busy || accounts == null || accounts.length < 2) return;
    final order = await Navigator.of(context).push<List<int>>(
      MaterialPageRoute(
          builder: (_) => _AccountOrderScreen(accounts: accounts)),
    );
    if (order == null || !mounted) return;
    await _run(() => repo.call<void>('reorderAccounts', {'accounts': order}));
  }

  List<Widget> _accounts() => [
        FilledButton.icon(
            onPressed: _busy ? null : _account,
            icon: const Icon(Icons.add),
            label: Text(_tr(context, "افزودن حساب"))),
        if (_data!.accounts.length > 1) ...[
          const SizedBox(height: 8),
          OutlinedButton.icon(
              onPressed: _busy ? null : _reorderAccounts,
              icon: const Icon(Icons.sort),
              label: Text(_tr(context, 'مرتب‌سازی حساب‌ها'))),
        ],
        for (final a in _data!.accounts)
          Card(
            key: ValueKey('account-card-${a.id}'),
            child: InkWell(
              onTap: _busy ? null : () => _statement(a),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  ListTile(
                    leading: Icon(a.kind == AccountKind.owned
                        ? Icons.account_balance_wallet_outlined
                        : Icons.person_outline),
                    title: Text(a.name),
                    subtitle: Text(a.kind == AccountKind.owned
                        ? _tr(context, "حساب خودم")
                        : _tr(context, "طرف‌حساب")),
                    contentPadding:
                        const EdgeInsetsDirectional.fromSTEB(16, 4, 4, 0),
                    trailing: PopupMenuButton<String>(
                      tooltip: _tr(context, "مدیریت حساب"),
                      enabled: !_busy,
                      onSelected: (action) => _accountAction(a, action),
                      itemBuilder: (_) => [
                        PopupMenuItem(
                            value: 'edit',
                            child: Text(_tr(context, "ویرایش حساب"))),
                        if (a.hasHistory)
                          PopupMenuItem(
                              value: 'archive',
                              child: Text(_tr(context, "بایگانی حساب")))
                        else
                          PopupMenuItem(
                              value: 'delete',
                              child: Text(_tr(context, "حذف حساب"))),
                      ],
                    ),
                  ),
                  Padding(
                    padding:
                        const EdgeInsetsDirectional.fromSTEB(16, 4, 16, 12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        for (final balance in a.balances.entries)
                          _amountLine(
                              context,
                              _balanceLabel(context, a.kind, balance.value),
                              _money(balance.value, balance.key),
                              color: _balanceColor(context, balance.value),
                              strong: true),
                        for (final e in a.estimates.entries)
                          Text(
                              _tr(context, "معادل تقریبی: {0}",
                                  [_money(e.value.minor, e.value.currency)]),
                              style: Theme.of(context)
                                  .textTheme
                                  .bodySmall
                                  ?.copyWith(
                                      color: Theme.of(context)
                                          .colorScheme
                                          .onSurfaceVariant)),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        if (_data!.accounts.isEmpty)
          Center(child: Text(_tr(context, "حسابی پیدا نشد"))),
        if (_data!.archivedAccounts.isNotEmpty)
          ExpansionTile(
            title: Text(_tr(context, "حساب‌های بایگانی‌شده")),
            children: [
              for (final a in _data!.archivedAccounts)
                ListTile(
                    title: Text(a.name),
                    subtitle: Text(_tr(context, "تاریخچه محفوظ است")),
                    onTap: () => _statement(a),
                    trailing: TextButton(
                        onPressed:
                            _busy ? null : () => _accountAction(a, 'restore'),
                        child: Text(_tr(context, "بازگردانی"))))
            ],
          ),
      ];

  Future<void> _about() async {
    // The packaged version is authoritative; the v2 release version also
    // covers previews and widget tests without an installed platform plugin.
    var version = '2.0.1';
    try {
      final info = await PackageInfo.fromPlatform();
      if (info.version.isNotEmpty) version = info.version;
    } catch (_) {}
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (dialogContext) {
        Future<void> openLink(String url) async {
          try {
            if (await launchUrl(Uri.parse(url),
                mode: LaunchMode.externalApplication)) {
              return;
            }
          } catch (_) {}
          if (mounted && dialogContext.mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(content: Text(_tr(context, 'پیوند باز نشد.'))));
          }
        }

        return AlertDialog(
          scrollable: true,
          title: Text(_tr(dialogContext, 'دربارهٔ برنامه')),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.account_balance_wallet_outlined, size: 48),
              const SizedBox(height: 12),
              Text('Cash Lens',
                  style: Theme.of(dialogContext).textTheme.titleLarge),
              const SizedBox(height: 8),
              Text(_tr(dialogContext, 'نسخه: {0}', [version])),
              const SizedBox(height: 16),
              Text(_tr(dialogContext, 'طراحی و توسعه: ارشیا ایهامی'),
                  textAlign: TextAlign.center),
              const SizedBox(height: 8),
              for (final url in const [
                'https://github.com/blueboy-tm',
                'https://t.me/blueboy_tm'
              ])
                TextButton(
                  onPressed: () => openLink(url),
                  child: Text(url, textDirection: TextDirection.ltr),
                ),
            ],
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(dialogContext),
                child: Text(_tr(dialogContext, 'بستن'))),
          ],
        );
      },
    );
  }

  List<Widget> _settings() => [
        _displaySettings(context, enabled: !_busy),
        const SizedBox(height: 12),
        if (widget.onManage != null) ...[
          Text(_tr(context, "دفتر مالی"),
              style: Theme.of(context).textTheme.titleLarge),
          Card(
              child: ListTile(
                  leading: const Icon(Icons.menu_book_outlined),
                  title: Text(widget.workspaceName),
                  subtitle:
                      Text(_tr(context, "مدیریت دفترها و وارد کردن بکاپ")),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: _busy ? null : () => widget.onManage!(context))),
          const SizedBox(height: 12),
        ],
        Text(_tr(context, "ارزها"),
            style: Theme.of(context).textTheme.titleLarge),
        for (final c in _data!.currencies)
          Card(
              child: ListTile(
                  title: Text(c.name),
                  subtitle: Text('${c.code} • ${c.exponent}'),
                  trailing: c.code == _data!.defaultCurrency
                      ? const Icon(Icons.check_circle)
                      : null,
                  onTap: _busy
                      ? null
                      : () => _run(() async {
                            await repo.call<void>(
                                'defaultCurrency', {'currency': c.code});
                          }))),
        OutlinedButton.icon(
            onPressed: _busy ? null : () => _addCurrency(),
            icon: const Icon(Icons.add),
            label: Text(_tr(context, "افزودن ارز"))),
        const SizedBox(height: 12),
        Text(_tr(context, "دسته‌بندی‌ها"),
            style: Theme.of(context).textTheme.titleLarge),
        for (final c in _data!.categories) ListTile(title: Text(c.name)),
        OutlinedButton.icon(
            onPressed: _busy ? null : _category,
            icon: const Icon(Icons.add),
            label: Text(_tr(context, "افزودن دسته‌بندی"))),
        const SizedBox(height: 12),
        if (repo.hasArchive) ...[
          OutlinedButton.icon(
              onPressed: _busy
                  ? null
                  : () => Navigator.of(context).push(MaterialPageRoute(
                      builder: (_) => _ArchiveScreen(repository: repo))),
              icon: const Icon(Icons.archive_outlined),
              label: Text(_tr(context, "آرشیو قدیمی (فقط خواندنی)"))),
          const SizedBox(height: 8),
        ],
        OutlinedButton.icon(
            onPressed: _busy ? null : () => _export(),
            icon: const Icon(Icons.save_alt),
            label: Text(_tr(context, "گرفتن فایل پشتیبان دفتر"))),
        const SizedBox(height: 8),
        if (repo.hasArchive) ...[
          OutlinedButton.icon(
              onPressed: _busy ? null : () => _export(legacy: true),
              icon: const Icon(Icons.archive_outlined),
              label: Text(_tr(context, "گرفتن فایل پشتیبان آرشیو"))),
          const SizedBox(height: 8),
        ],
        OutlinedButton.icon(
            onPressed: _busy
                ? null
                : () => _run(() async {
                      await repo.call<void>('audit');
                      if (mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                            content:
                                Text(_tr(context, "سلامت دفتر تأیید شد"))));
                      }
                    }),
            icon: const Icon(Icons.verified_outlined),
            label: Text(_tr(context, "بررسی سلامت دفتر"))),
        const SizedBox(height: 8),
        OutlinedButton.icon(
            onPressed: _busy ? null : _about,
            icon: const Icon(Icons.info_outline),
            label: Text(_tr(context, 'دربارهٔ برنامه'))),
      ];

  @override
  Widget build(BuildContext context) {
    final data = _data;
    return Scaffold(
      appBar: AppBar(
          title: Text('Cash Lens • ${widget.workspaceName}',
              maxLines: 1, overflow: TextOverflow.ellipsis),
          actions: [
            if (widget.onManage != null)
              IconButton(
                  tooltip: _tr(context, "مدیریت دفترها"),
                  icon: const Icon(Icons.menu_book_outlined),
                  onPressed: _busy ? null : () => widget.onManage!(context)),
            if (data != null)
              DesktopRefreshButton(
                  onRefresh: _refresh,
                  tooltip: _tr(context, 'تازه‌سازی (F5)'),
                  failureMessage:
                      _tr(context, 'تازه‌سازی انجام نشد. دوباره تلاش کنید.'))
          ]),
      bottomNavigationBar: data == null
          ? null
          : NavigationBar(
              selectedIndex: _tab,
              onDestinationSelected: (i) => setState(() => _tab = i),
              destinations: [
                  NavigationDestination(
                      icon: const Icon(Icons.dashboard_outlined),
                      label: _tr(context, "داشبورد")),
                  NavigationDestination(
                      icon: const Icon(Icons.account_balance_wallet_outlined),
                      label: _tr(context, "حساب‌ها")),
                  NavigationDestination(
                      icon: const Icon(Icons.settings_outlined),
                      label: _tr(context, "تنظیمات")),
                ]),
      body: SafeArea(
          child: Column(children: [
        if (_busy) const LinearProgressIndicator(),
        if (_error != null)
          Padding(
              padding: const EdgeInsets.all(12),
              child: Text(_error!,
                  style:
                      TextStyle(color: Theme.of(context).colorScheme.error))),
        Expanded(
            child: RefreshIndicator(
                onRefresh: _refresh,
                child: ListView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: const EdgeInsets.all(20),
                  children: data == null
                      ? [
                          Icon(Icons.account_balance_wallet_outlined,
                              size: 80,
                              color: Theme.of(context).colorScheme.primary),
                          const SizedBox(height: 20),
                          Center(child: Text(_tr(context, "دفتر مالی جدید"))),
                          Padding(
                              padding: const EdgeInsets.symmetric(vertical: 20),
                              child: Text(_tr(context,
                                  "دفتر جدید مستقل است. فایل قبلی تغییر نمی‌کند. از صفر شروع کنید یا یک نسخهٔ پشتیبان را فقط برای آرشیو و مانده‌های تأییدشده انتخاب کنید."))),
                          FilledButton(
                              onPressed: _busy || repo.exists
                                  ? null
                                  : () => _addCurrency(first: true),
                              child: Text(_tr(context, "شروع دفتر جدید"))),
                          if (widget.legacySource != null)
                            OutlinedButton(
                                onPressed: _busy || repo.exists
                                    ? null
                                    : () => _migrate(widget.legacySource),
                                child: Text(_tr(context,
                                    'بازبینی و وارد کردن اطلاعات نسخهٔ قدیمی موجود'))),
                          OutlinedButton(
                              onPressed: _busy || repo.exists ? null : _migrate,
                              child:
                                  Text(_tr(context, "انتقال از نسخهٔ قدیمی"))),
                          OutlinedButton(
                              onPressed:
                                  _busy || repo.exists ? null : _restoreFresh,
                              child:
                                  Text(_tr(context, "بازیابی بکاپ دفتر جدید"))),
                          if (repo.exists)
                            OutlinedButton(
                                onPressed: _busy ? null : _refresh,
                                child: Text(_tr(context, "تلاش مجدد"))),
                          const SizedBox(height: 12),
                          _displaySettings(context, enabled: !_busy),
                        ]
                      : switch (_tab) {
                          0 => _dashboard(),
                          1 => _accounts(),
                          _ => _settings()
                        },
                ))),
      ])),
    );
  }
}

class _AccountOrderScreen extends StatefulWidget {
  const _AccountOrderScreen({required this.accounts});
  final List<LedgerAccount> accounts;

  @override
  State<_AccountOrderScreen> createState() => _AccountOrderScreenState();
}

class _AccountOrderScreenState extends State<_AccountOrderScreen> {
  late final List<LedgerAccount> _accounts = [...widget.accounts];

  void _move(int from, int to) {
    if (from == to || to < 0 || to >= _accounts.length) return;
    setState(() => _accounts.insert(to, _accounts.removeAt(from)));
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(_tr(context, 'مرتب‌سازی حساب‌ها'))),
        body: SafeArea(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                child: Text(_tr(context,
                    'حساب‌ها را بکشید یا با دکمه‌های بالا و پایین جابه‌جا کنید.')),
              ),
              Expanded(
                child: ReorderableListView.builder(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  buildDefaultDragHandles: false,
                  itemCount: _accounts.length,
                  onReorderItem: _move,
                  itemBuilder: (context, index) {
                    final account = _accounts[index];
                    final mobile = const [
                      TargetPlatform.android,
                      TargetPlatform.iOS
                    ].contains(Theme.of(context).platform);
                    const dragIcon = Padding(
                      padding: EdgeInsets.all(12),
                      child: Icon(Icons.drag_handle),
                    );
                    return Card(
                      key: ValueKey('reorder-account-${account.id}'),
                      child: ListTile(
                        contentPadding:
                            const EdgeInsets.symmetric(horizontal: 4),
                        leading: mobile
                            ? ReorderableDelayedDragStartListener(
                                key: ValueKey('drag-account-${account.id}'),
                                index: index,
                                child: dragIcon)
                            : ReorderableDragStartListener(
                                key: ValueKey('drag-account-${account.id}'),
                                index: index,
                                child: dragIcon),
                        title: Text(account.name),
                        subtitle: Text(account.kind == AccountKind.owned
                            ? _tr(context, 'حساب خودم')
                            : _tr(context, 'طرف‌حساب')),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            IconButton(
                              key: ValueKey('move-up-${account.id}'),
                              tooltip: _tr(context, 'بالا بردن'),
                              onPressed: index == 0
                                  ? null
                                  : () => _move(index, index - 1),
                              icon: const Icon(Icons.keyboard_arrow_up),
                            ),
                            IconButton(
                              key: ValueKey('move-down-${account.id}'),
                              tooltip: _tr(context, 'پایین بردن'),
                              onPressed: index == _accounts.length - 1
                                  ? null
                                  : () => _move(index, index + 1),
                              icon: const Icon(Icons.keyboard_arrow_down),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ),
              Padding(
                padding: const EdgeInsets.all(16),
                child: FilledButton(
                  onPressed: () => Navigator.of(context)
                      .pop(_accounts.map((account) => account.id).toList()),
                  child: Text(_tr(context, 'ذخیرهٔ ترتیب')),
                ),
              ),
            ],
          ),
        ),
      );
}

class _StatementScreen extends StatefulWidget {
  const _StatementScreen(
      {required this.repository, required this.data, required this.account});
  final WorkspaceRepository repository;
  final LedgerSnapshot data;
  final LedgerAccount account;
  @override
  State<_StatementScreen> createState() => _StatementScreenState();
}

typedef _Page = ({List<StatementEntry> rows, int page, int pages, int count});

class _StatementScreenState extends State<_StatementScreen> {
  late String _currency;
  _Page? _result;
  LedgerAccount? _overview;
  String? _error;
  bool _busy = false;
  String _search = '';
  int _generation = 0;
  @override
  void initState() {
    super.initState();
    _currency = widget.account.defaultCurrency ?? widget.data.defaultCurrency!;
    _overview = widget.account;
    _load(1);
  }

  Future<void> _load(int page) async {
    if (!mounted) return;
    final generation = ++_generation;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final result = await widget.repository.call<_Page>('statement', {
        'account': widget.account.id,
        'currency': _currency,
        'page': page,
        'search': _search,
        'localizedKinds': {
          for (final kind in const [
            'opening',
            'income',
            'expense',
            'transfer',
            'exchange',
            'charge',
            'cancelCharge',
            'merchantRefund',
            'returnCredit',
            'creditReturn',
            'reversal',
            'allocate'
          ])
            kind: WorkspacePreferencesScope.read(context)
                .translate(ledgerKindLabel(kind)),
        },
      });
      final overview = await widget.repository.call<LedgerAccount>(
          'accountOverview', {'account': widget.account.id});
      if (mounted && generation == _generation) {
        setState(() {
          _result = result;
          _overview = overview;
        });
      }
    } catch (e) {
      if (mounted && generation == _generation) {
        setState(() => _error = e.toString());
      }
    } finally {
      if (mounted && generation == _generation) setState(() => _busy = false);
    }
  }

  CurrencySpec get _spec =>
      widget.data.currencies.firstWhere((c) => c.code == _currency);
  Future<void> _add() async {
    final changed = await Navigator.of(context).push<bool>(MaterialPageRoute(
        builder: (_) => _OperationScreen(
            data: widget.data,
            repository: widget.repository,
            initial: widget.account,
            initialCurrency: _currency)));
    if (changed == true && mounted) await _load(1);
  }

  Future<void> _details(StatementEntry entry) async {
    try {
      final details = await widget.repository
          .call<OperationDetails>('details', {'operation': entry.operationId});
      if (!mounted) return;
      final changed = await Navigator.of(context).push<bool>(MaterialPageRoute(
          builder: (_) => _DetailScreen(
              data: widget.data,
              repository: widget.repository,
              currency: _currency,
              readOnly: widget.account.archived,
              details: details)));
      if (changed == true) await _load(1);
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    }
  }

  Widget _balanceSummary() {
    final theme = Theme.of(context);
    final amount = _overview?.balances[_currency] ?? 0;
    final estimate = _overview?.estimates[_currency];
    return Card(
      key: const ValueKey('statement-balance-summary'),
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 16,
              runSpacing: 8,
              children: [
                Text(
                  _balanceLabel(context, widget.account.kind, amount),
                  style: theme.textTheme.titleMedium?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
                Text(
                  formatLedgerAmount(amount, _spec),
                  textDirection: TextDirection.ltr,
                  style: theme.textTheme.titleLarge?.copyWith(
                    color: _balanceColor(context, amount),
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
            if (estimate != null) ...[
              const SizedBox(height: 12),
              DecoratedBox(
                decoration: BoxDecoration(
                  color: theme.colorScheme.surfaceContainerHigh,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(_tr(context,
                          "معادل تقریبی بر اساس آخرین تبدیل این حساب: {0}", [
                        formatLedgerAmount(
                          estimate.minor,
                          widget.data.currencies.firstWhere(
                            (c) => c.code == estimate.currency,
                          ),
                        ),
                      ])),
                      const SizedBox(height: 4),
                      Text(
                        _tr(context, "نرخ تاریخی، نه ماندهٔ ارزی واقعی • {0}",
                            [_date(context, estimate.date)]),
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
      appBar: AppBar(title: Text(widget.account.name), actions: [
        DesktopRefreshButton(
            onRefresh: () => _load(_result?.page ?? 1),
            tooltip: _tr(context, 'تازه‌سازی (F5)'),
            failureMessage:
                _tr(context, 'تازه‌سازی انجام نشد. دوباره تلاش کنید.')),
        PopupMenuButton<String>(
            tooltip: _tr(context, "مدیریت حساب"),
            enabled: !_busy,
            onSelected: (action) => Navigator.pop(context, action),
            itemBuilder: (_) => [
                  if (widget.account.archived)
                    PopupMenuItem(
                        value: 'restore',
                        child: Text(_tr(context, "بازگردانی حساب")))
                  else ...[
                    PopupMenuItem(
                        value: 'edit',
                        child: Text(_tr(context, "ویرایش حساب"))),
                    if (widget.account.hasHistory || (_result?.count ?? 0) > 0)
                      PopupMenuItem(
                          value: 'archive',
                          child: Text(_tr(context, "بایگانی حساب")))
                    else
                      PopupMenuItem(
                          value: 'delete',
                          child: Text(_tr(context, "حذف حساب"))),
                  ],
                ]),
      ]),
      floatingActionButton: widget.account.archived
          ? null
          : FloatingActionButton.extended(
              onPressed: _busy ? null : _add,
              icon: const Icon(Icons.add),
              label: Text(_tr(context, "ثبت تراکنش"))),
      body: RefreshIndicator(
          onRefresh: () => _load(_result?.page ?? 1),
          child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(12, 12, 12, 100),
              children: [
                Padding(
                    padding: EdgeInsets.zero,
                    child: Column(children: [
                      if (widget.data.currencies.length > 1)
                        DropdownButtonFormField<String>(
                            isExpanded: true,
                            initialValue: _currency,
                            decoration:
                                InputDecoration(labelText: _tr(context, "ارز")),
                            items: [
                              for (final c in widget.data.currencies)
                                DropdownMenuItem(
                                    value: c.code, child: Text(c.name))
                            ],
                            onChanged: (value) {
                              if (value != null) {
                                setState(() {
                                  _currency = value;
                                  _result = null;
                                });
                                _load(1);
                              }
                            }),
                      const SizedBox(height: 8),
                      _balanceSummary(),
                      const SizedBox(height: 8),
                      TextField(
                          decoration: InputDecoration(
                              prefixIcon: const Icon(Icons.search),
                              hintText: _tr(context, "جست‌وجوی تراکنش‌ها")),
                          onChanged: (v) {
                            _search = v;
                            _load(1);
                          }),
                    ])),
                if (_busy) const LinearProgressIndicator(),
                if (_error != null) Text(_error!),
                if (_result != null)
                  Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                    IconButton(
                        onPressed: _busy || _result!.page <= 1
                            ? null
                            : () => _load(_result!.page - 1),
                        icon: const Icon(Icons.chevron_left)),
                    Text('${_result!.page} / ${_result!.pages}',
                        textDirection: TextDirection.ltr),
                    IconButton(
                        onPressed: _busy || _result!.page >= _result!.pages
                            ? null
                            : () => _load(_result!.page + 1),
                        icon: const Icon(Icons.chevron_right)),
                  ]),
                if (!_busy && (_result?.rows.isEmpty ?? true))
                  Padding(
                      padding: const EdgeInsets.all(24),
                      child: Center(
                          child: Text(_tr(context, "تراکنشی پیدا نشد")))),
                for (final entry in _result?.rows ?? <StatementEntry>[])
                  Card(
                      child: ListTile(
                    contentPadding:
                        const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                    title: Text(_displayLabel(context, entry.kind, entry.label),
                        style: const TextStyle(fontWeight: FontWeight.w600)),
                    subtitle: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          const SizedBox(height: 4),
                          Text(
                              '${_kindLabel(context, entry.kind)} • ${_date(context, entry.date)}'),
                          const SizedBox(height: 6),
                          _amountLine(context, _tr(context, "مبلغ تراکنش"),
                              formatLedgerAmount(entry.amount, _spec),
                              color: _balanceColor(context, entry.amount),
                              strong: true),
                          if (entry.purchaseCost != null &&
                              entry.purchaseCost != entry.amount)
                            _amountLine(context, _tr(context, "بهای خرید"),
                                formatLedgerAmount(entry.purchaseCost!, _spec),
                                color: Theme.of(context)
                                    .colorScheme
                                    .onSurfaceVariant,
                                compact: true),
                          _amountLine(
                              context,
                              _balanceLabel(context, widget.account.kind,
                                  entry.balanceAfter),
                              formatLedgerAmount(entry.balanceAfter, _spec),
                              color:
                                  _balanceColor(context, entry.balanceAfter)),
                        ]),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: _busy ? null : () => _details(entry),
                  )),
              ])));
}

String _kindLabel(BuildContext context, String value) =>
    _tr(context, ledgerKindLabel(value));
String _displayLabel(BuildContext context, String kind, String label) {
  final display = ledgerDisplayLabel(kind, label);
  return label.isNotEmpty && display == label ? label : _tr(context, display);
}

class _ArchiveScreen extends StatefulWidget {
  const _ArchiveScreen({required this.repository});
  final WorkspaceRepository repository;
  @override
  State<_ArchiveScreen> createState() => _ArchiveScreenState();
}

class _ArchiveScreenState extends State<_ArchiveScreen> {
  late final Future<List<LegacyAccountSummary>> accounts =
      widget.repository.call('archiveAccounts');
  @override
  Widget build(BuildContext context) => Scaffold(
      appBar: AppBar(title: Text(_tr(context, "آرشیو قدیمی • فقط خواندنی"))),
      body: FutureBuilder<List<LegacyAccountSummary>>(
          future: accounts,
          builder: (context, snapshot) {
            if (snapshot.hasError) {
              return Center(child: Text(snapshot.error.toString()));
            }
            if (!snapshot.hasData) {
              return const Center(child: CircularProgressIndicator());
            }
            return ListView(children: [
              for (final a in snapshot.data!)
                ListTile(
                    title: Text(a.name),
                    subtitle: Text(_tr(context, "{0} تراکنش • {1} (واحد قدیمی)",
                        [a.transactionCount, a.total])),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => Navigator.of(context).push(MaterialPageRoute(
                        builder: (_) => _ArchiveEntries(
                            repository: widget.repository, account: a)))),
            ]);
          }));
}

class _ArchiveEntries extends StatefulWidget {
  const _ArchiveEntries({required this.repository, required this.account});
  final WorkspaceRepository repository;
  final LegacyAccountSummary account;
  @override
  State<_ArchiveEntries> createState() => _ArchiveEntriesState();
}

class _ArchiveEntriesState extends State<_ArchiveEntries> {
  int page = 0;
  @override
  Widget build(BuildContext context) => Scaffold(
      appBar: AppBar(title: Text(widget.account.name)),
      body: Column(children: [
        Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          IconButton(
              onPressed: page > 0 ? () => setState(() => page--) : null,
              icon: const Icon(Icons.chevron_left)),
          Text('${page + 1}'),
          IconButton(
              onPressed: (page + 1) * 50 < widget.account.transactionCount
                  ? () => setState(() => page++)
                  : null,
              icon: const Icon(Icons.chevron_right)),
        ]),
        Expanded(
            child: FutureBuilder<List<LegacyTransaction>>(
                future: widget.repository.call('archiveTransactions',
                    {'account': widget.account.id, 'offset': page * 50}),
                builder: (context, snapshot) {
                  if (snapshot.hasError) {
                    return Center(child: Text(snapshot.error.toString()));
                  }
                  if (!snapshot.hasData) {
                    return const Center(child: CircularProgressIndicator());
                  }
                  return ListView(children: [
                    for (final t in snapshot.data!)
                      ListTile(
                          title: Text(t.title),
                          subtitle: Text(
                              '${t.description} • ${_date(context, t.date)}'),
                          trailing:
                              Text(t.amount, textDirection: TextDirection.ltr))
                  ]);
                })),
      ]));
}
