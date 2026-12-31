import 'package:cash_lens/logic/account/bloc/account_bloc.dart';
import 'package:cash_lens/logic/backup/backup_restore.dart';
import 'package:cash_lens/logic/constants/database/database.dart';
import 'package:cash_lens/logic/dashboard/cubit/dashboard_cubit.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:intl/intl.dart';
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

  void getBackup() async {
    final dbFolder = await getApplicationDocumentsDirectory();
    SharePlus.instance.share(ShareParams(
      title: 'Cash Lens Backup',
      text: 'cash_lens_${DateFormat('y-M-d', 'en').format(DateTime.now())}',
      files: [XFile(p.join(dbFolder.path, 'cash_lens.sqlite'))],
    ));
  }

  Future<void> restoreBackup() async {
    if (_restoring) return;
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
          content: const Text('در صورت معتبر بودن بکاپ، اطلاعات فعلی با اطلاعات این فایل جایگزین می‌شوند. ادامه می‌دهید؟'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('لغو')),
            TextButton(onPressed: () => Navigator.pop(context, true), child: const Text('بازیابی')),
          ],
        ),
      );
      if (!mounted || confirmed != true) return;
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
          if (mounted) _notify('بکاپ بازیابی شد؛ برای به‌روزرسانی گزارش، صفحه را تازه کنید.');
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
      if (mounted) setState(() => _restoring = false);
    }
  }

  void _notify(String message) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('تنظیمات'),
      ),
      body: Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 10.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SizedBox(height: 10),
            Center(
              child: Column(
                children: [
                  Container(
                    width: 100,
                    height: 100,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(10),
                      image: const DecorationImage(
                        image: AssetImage('cash_lens.png'),
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  const Text(
                    'Cash Lens',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 10),
            TextButton(
              onPressed: getBackup,
              child: const Text('گرفتن فایل پشتیبانی'),
            ),
            const SizedBox(height: 5),
            TextButton(
              onPressed: _restoring ? null : restoreBackup,
              child: const Text('بازنشانی فایل پشتیبانی'),
            ),
            TextButton(
                onPressed: () {
                  showDialog(
                    context: context,
                    builder: (context) => const Dialog(
                      child: Padding(
                        padding: EdgeInsets.all(8),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text('طراحی و توسعه: ارشیا ایهامی'),
                            SizedBox(height: 10),
                            SelectableText('Github: blueboy-tm'),
                            SelectableText('Contact me: t.me/blueboy_tm'),
                          ],
                        ),
                      ),
                    ),
                  );
                },
                child: const Text('درباره')),
            const Spacer(),
            FutureBuilder(
              future: PackageInfo.fromPlatform(),
              builder: (context, snapshot) {
                return Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    const Text('نسخه'),
                    const SizedBox(width: 10),
                    Text(snapshot.data?.version ?? ''),
                  ],
                );
              },
            ),
            const SizedBox(height: 150),
          ],
        ),
      ),
    );
  }
}
