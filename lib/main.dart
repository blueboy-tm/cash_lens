import 'package:cash_lens/logic/account/bloc/account_bloc.dart';
import 'package:cash_lens/logic/financial_core/workspace_catalog.dart';
import 'package:cash_lens/presentation/financial_core/workspace_app.dart';
import 'package:path_provider/path_provider.dart';
import 'dart:io';
import 'package:sqlite3_flutter_libs/sqlite3_flutter_libs.dart';
import 'package:cash_lens/logic/constants/database/database.dart';
import 'package:cash_lens/logic/constants/router/router.dart';
import 'package:cash_lens/logic/dashboard/cubit/dashboard_cubit.dart';
import 'package:cash_lens/logic/transaction/bloc/transaction_bloc.dart';
import 'package:cash_lens/presentation/base/theme/cash_lens_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:intl/intl.dart' as intl;

Future<void> main(List<String> arguments) async {
  intl.Intl.defaultLocale = 'fa';
  WidgetsFlutterBinding.ensureInitialized();
  // Version 2 starts in the independent workspace by default. The legacy
  // ledger remains untouched and can still be opened explicitly on desktop
  // or in a build with CASH_LENS_V2=false.
  if (!arguments.contains('--ledger-v1') &&
      (const bool.fromEnvironment('CASH_LENS_V2', defaultValue: true) ||
          arguments.contains('--ledger-v2'))) {
    if (Platform.isAndroid) {
      await applyWorkaroundToOpenSqlite3OnOldAndroidVersions();
    }
    final directory = await getApplicationDocumentsDirectory();
    runApp(LedgerCatalogApp(catalog: WorkspaceCatalog(directory.path)));
    return;
  }
  Database.initialize();
  runApp(
    MultiBlocProvider(
      providers: [
        BlocProvider(create: (context) => AccountBloc()),
        BlocProvider(create: (context) => TransactionBloc()),
        BlocProvider(create: (context) => DashboardCubit()),
      ],
      child: const App(),
    ),
  );
}

class App extends StatelessWidget {
  const App({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp.router(
      title: 'Cash Lens',
      debugShowCheckedModeBanner: false,
      routerConfig: router,
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      locale: const Locale('fa'),
      supportedLocales: const [
        Locale('fa'),
        Locale('tr'),
      ],
      theme: CashLensTheme.light(),
    );
  }
}
