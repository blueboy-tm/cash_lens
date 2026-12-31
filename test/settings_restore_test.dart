import 'dart:io';
import 'dart:typed_data';

import 'package:cash_lens/logic/account/bloc/account_bloc.dart';
import 'package:cash_lens/logic/constants/database/database.dart';
import 'package:cash_lens/logic/dashboard/cubit/dashboard_cubit.dart';
import 'package:cash_lens/presentation/settings/screens/settings.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';

import 'support/test_database.dart';

class ExportPicker extends FilePicker {
  ExportPicker({this.fail = false});
  final bool fail;
  String? suggestedName;
  @override
  Future<String?> saveFile({
    String? dialogTitle,
    String? fileName,
    String? initialDirectory,
    FileType type = FileType.any,
    List<String>? allowedExtensions,
    Uint8List? bytes,
    bool lockParentWindow = false,
  }) async {
    suggestedName = fileName;
    if (fail) throw const FileSystemException('fixture failure');
    return null;
  }
}

class FixturePicker extends FilePicker {
  FixturePicker(this.file);
  final File file;
  @override
  Future<FilePickerResult?> pickFiles({
    String? dialogTitle,
    String? initialDirectory,
    FileType type = FileType.any,
    List<String>? allowedExtensions,
    Function(FilePickerStatus)? onFileLoading,
    bool allowCompression = true,
    int compressionQuality = 30,
    bool allowMultiple = false,
    bool withData = false,
    bool withReadStream = false,
    bool lockParentWindow = false,
    bool readSequential = false,
  }) async =>
      FilePickerResult([
        PlatformFile(
          path: file.path,
          name: 'invalid.sqlite',
          size: file.lengthSync(),
        ),
      ]);
}

void main() {
  setUpAll(() {
    configureTestSqlite();
    PackageInfo.setMockInitialValues(
      appName: 'Cash Lens',
      packageName: 'fixture',
      version: '1.0.0',
      buildNumber: '1',
      buildSignature: '',
    );
  });
  late Directory fixture;
  late Database db;
  late int account;
  setUp(() async {
    fixture = await Directory.systemTemp.createTemp('cash-lens-settings-test-');
    final file = await File('${fixture.path}/invalid.sqlite')
        .writeAsString('NOT A DATABASE');
    FilePicker.platform = FixturePicker(file);
    db = createTestDatabase();
    Database.instance = db;
    account = await db.addAccount(title: 'Existing account', description: '');
    await db.addTransaction(
      title: 'Existing entry',
      account: account,
      amount: 42,
      description: '',
    );
  });
  tearDown(() async {
    await db.close();
    await fixture.delete(recursive: true);
  });

  Future<void> openRestore(WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: MultiBlocProvider(
          providers: [
            BlocProvider(create: (_) => AccountBloc()),
            BlocProvider(create: (_) => DashboardCubit()),
          ],
          child: const SettingsScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('بازنشانی فایل پشتیبانی'));
    await tester.pumpAndSettle();
    expect(find.text('بازیابی فایل پشتیبان'), findsOneWidget);
  }

  testWidgets('cancel confirmation retains existing records', (tester) async {
    await openRestore(tester);
    await tester.tap(find.text('لغو'));
    await tester.pumpAndSettle();
    expect(find.text('بازیابی فایل پشتیبان'), findsNothing);
    final amount = await tester.runAsync(
      () => db.transactionSum(account: account),
    );
    expect(amount, 42);
  });

  testWidgets('invalid backup shows an error and preserves existing data', (
    tester,
  ) async {
    await openRestore(tester);
    await tester.tap(find.text('بازیابی'));
    await tester.pumpAndSettle();
    expect(
      find.text('بازیابی انجام نشد؛ اطلاعات فعلی حفظ شدند.'),
      findsOneWidget,
    );
    final amount = await tester.runAsync(
      () => db.transactionSum(account: account),
    );
    expect(amount, 42);
  });

  testWidgets(
      'desktop backup opens save picker and cancellation changes nothing',
      (tester) async {
    final picker = ExportPicker();
    FilePicker.platform = picker;
    await tester.pumpWidget(const MaterialApp(home: SettingsScreen()));
    await tester.pumpAndSettle();
    await tester.tap(find.text('گرفتن فایل پشتیبانی'));
    await tester.pumpAndSettle();
    expect(picker.suggestedName, endsWith('.sqlite'));
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(find.byType(SnackBar), findsNothing);
    expect(
        await tester.runAsync(() => db.transactionSum(account: account)), 42);
  });

  testWidgets('desktop save picker errors are shown instead of crashing',
      (tester) async {
    final picker = ExportPicker(fail: true);
    FilePicker.platform = picker;
    await tester.pumpWidget(const MaterialApp(home: SettingsScreen()));
    await tester.pumpAndSettle();
    await tester.tap(find.text('گرفتن فایل پشتیبانی'));
    await tester.pumpAndSettle();
    expect(picker.suggestedName, endsWith('.sqlite'));
    expect(find.text('ذخیره فایل پشتیبان انجام نشد. دوباره تلاش کنید.'),
        findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
