import 'dart:io';

import 'package:cash_lens/logic/account/bloc/account_bloc.dart';
import 'package:cash_lens/logic/backup/backup_restore.dart';
import 'package:cash_lens/logic/backup/backup_export.dart';
import 'package:cash_lens/logic/constants/database/database.dart';
import 'package:cash_lens/logic/dashboard/cubit/dashboard_cubit.dart';
import 'package:cash_lens/presentation/base/theme/cash_lens_theme.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:path/path.dart' as p;

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  bool _restoring = false;
  bool _applyingBackup = false;
  bool _exporting = false;

  Future<void> getBackup() async {
    if (_restoring || _exporting) return;
    setState(() => _exporting = true);
    try {
      final timestamp = DateTime.now()
          .toIso8601String()
          .split('.')
          .first
          .replaceAll('T', '_')
          .replaceAll(':', '-');
      final name = 'cash_lens_$timestamp';
      if (Platform.isLinux || Platform.isWindows || Platform.isMacOS) {
        final destination = await FilePicker.platform.saveFile(
          dialogTitle: 'ذخیره فایل پشتیبان',
          fileName: '$name.sqlite',
          type: FileType.custom,
          allowedExtensions: ['sqlite'],
          lockParentWindow: true,
        );
        if (!mounted || destination == null) return;
        final dbFolder = await getApplicationDocumentsDirectory();
        await BackupExport.save(
          Database.instance,
          destination: destination,
          activePath: p.join(dbFolder.path, 'cash_lens.sqlite'),
        );
        if (mounted) _notify('فایل پشتیبان با موفقیت ذخیره شد.');
      } else {
        final dbFolder = await getApplicationDocumentsDirectory();
        final temp = await getTemporaryDirectory();
        final stage = await temp.createTemp('cash-lens-share-');
        final snapshot = p.join(stage.path, '$name.sqlite');
        await BackupExport.save(Database.instance,
            destination: snapshot,
            activePath: p.join(dbFolder.path, 'cash_lens.sqlite'));
        if (!mounted) return;
        final box = context.findRenderObject() as RenderBox?;
        await SharePlus.instance.share(ShareParams(
            title: 'Cash Lens Backup',
            text: name,
            files: [XFile(snapshot)],
            sharePositionOrigin: box == null
                ? null
                : box.localToGlobal(Offset.zero) & box.size));
      }
    } catch (_) {
      if (mounted) _notify('ذخیره فایل پشتیبان انجام نشد. دوباره تلاش کنید.');
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  Future<void> restoreBackup() async {
    if (_restoring || _exporting) return;
    setState(() => _restoring = true);
    var restored = false;
    try {
      final result = await FilePicker.platform.pickFiles();
      if (!mounted || result == null || result.files.isEmpty) return;
      final path = result.files.single.path;
      if (path == null) throw const FormatException('No backup file path');
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('بازیابی فایل پشتیبان'),
          content: const Text(
              'در صورت معتبر بودن بکاپ، اطلاعات فعلی با اطلاعات این فایل جایگزین می‌شوند. ادامه می‌دهید؟'),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('لغو')),
            TextButton(
                onPressed: () => Navigator.pop(context, true),
                child: const Text('بازیابی')),
          ],
        ),
      );
      if (!mounted || confirmed != true) return;
      setState(() => _applyingBackup = true);
      final accountBloc = context.read<AccountBloc>();
      final dashboard = context.read<DashboardCubit>();
      await BackupRestore.restore(Database.instance, path);
      restored = true;
      if (!accountBloc.isClosed) accountBloc.add(AccountListEvent());
      if (!dashboard.isClosed) {
        // The restore already committed. Refresh failure must not be reported
        // as a failed restore.
        try {
          await dashboard.reload();
        } catch (_) {
          if (mounted) {
            _notify(
                'بکاپ بازیابی شد؛ برای به‌روزرسانی گزارش، صفحه را تازه کنید.');
          }
          return;
        }
      }
      if (mounted) _notify('فایل پشتیبان با موفقیت بازیابی شد.');
    } catch (_) {
      if (mounted) {
        _notify(restored
            ? 'بکاپ بازیابی شد؛ برای به‌روزرسانی گزارش، صفحه را تازه کنید.'
            : 'بازیابی انجام نشد؛ اطلاعات فعلی حفظ شدند.');
      }
    } finally {
      if (mounted) {
        setState(() {
          _restoring = false;
          _applyingBackup = false;
        });
      }
    }
  }

  void _notify(String message) {
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  void _showAbout() {
    showDialog<void>(
        context: context,
        builder: (context) => const AlertDialog(
              title: Text('درباره Cash Lens'),
              content: Column(mainAxisSize: MainAxisSize.min, children: [
                Text('طراحی و توسعه: ارشیا ایهامی'),
                SizedBox(height: 10),
                SelectableText('Github: blueboy-tm'),
                SelectableText('Contact me: t.me/blueboy_tm')
              ]),
            ));
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(title: const Text('تنظیمات')),
      body: Center(
          child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 760),
              child: ListView(
                  padding: const EdgeInsets.fromLTRB(20, 10, 20, 24),
                  children: [
                    Container(
                        decoration: CashLensTheme.card(radius: 22),
                        padding: const EdgeInsets.all(18),
                        child: Row(children: [
                          Container(
                              width: 64,
                              height: 64,
                              decoration: BoxDecoration(
                                  borderRadius: BorderRadius.circular(16),
                                  image: const DecorationImage(
                                      image: AssetImage('cash_lens.png')))),
                          const SizedBox(width: 14),
                          Expanded(
                              child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                Text('Cash Lens',
                                    textDirection: TextDirection.ltr,
                                    style: text.titleLarge?.copyWith(
                                        fontWeight: FontWeight.w800)),
                                const SizedBox(height: 4),
                                FutureBuilder(
                                    future: PackageInfo.fromPlatform(),
                                    builder: (context, snapshot) => Text(
                                        'نسخه ${snapshot.data?.version ?? ''}',
                                        style: text.bodySmall?.copyWith(
                                            color: CashLensTheme.muted)))
                              ]))
                        ])),
                    const SizedBox(height: 24),
                    Text('اطلاعات و پشتیبان',
                        style: text.titleMedium
                            ?.copyWith(fontWeight: FontWeight.w800)),
                    const SizedBox(height: 10),
                    Material(
                        color: Colors.white,
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(20),
                            side:
                                const BorderSide(color: CashLensTheme.outline)),
                        clipBehavior: Clip.antiAlias,
                        child: Column(children: [
                          ListTile(
                              leading: const Icon(Icons.download_outlined,
                                  color: CashLensTheme.accent),
                              title: const Text('گرفتن فایل پشتیبانی'),
                              subtitle: const Text('ذخیره نسخه‌ای از اطلاعات'),
                              trailing: _exporting
                                  ? const SizedBox(
                                      width: 22,
                                      height: 22,
                                      child: CircularProgressIndicator(
                                          strokeWidth: 2))
                                  : const Icon(Icons.chevron_right),
                              onTap:
                                  _restoring || _exporting ? null : getBackup),
                          const Divider(height: 1, indent: 16, endIndent: 16),
                          ListTile(
                              leading: const Icon(Icons.restore_rounded,
                                  color: CashLensTheme.accent),
                              title: const Text('بازنشانی فایل پشتیبانی'),
                              subtitle:
                                  const Text('بازیابی با بررسی اعتبار فایل'),
                              trailing: _applyingBackup
                                  ? const SizedBox(
                                      width: 22,
                                      height: 22,
                                      child: CircularProgressIndicator(
                                          strokeWidth: 2))
                                  : const Icon(Icons.chevron_right),
                              onTap: _restoring || _exporting
                                  ? null
                                  : restoreBackup),
                        ])),
                    const SizedBox(height: 24),
                    Text('برنامه',
                        style: text.titleMedium
                            ?.copyWith(fontWeight: FontWeight.w800)),
                    const SizedBox(height: 10),
                    Material(
                        color: Colors.white,
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(20),
                            side:
                                const BorderSide(color: CashLensTheme.outline)),
                        clipBehavior: Clip.antiAlias,
                        child: ListTile(
                            leading: const Icon(Icons.info_outline,
                                color: CashLensTheme.accent),
                            title: const Text('درباره'),
                            trailing: const Icon(Icons.chevron_right),
                            onTap: _showAbout)),
                  ]))),
    );
  }
}
