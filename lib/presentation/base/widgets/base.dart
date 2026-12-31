import 'package:cash_lens/logic/account/bloc/account_bloc.dart';
import 'package:cash_lens/logic/dashboard/cubit/dashboard_cubit.dart';
import 'package:cash_lens/presentation/account/screens/account_list.dart';
import 'package:cash_lens/presentation/dashboard/screens/dashboard.dart';
import 'package:cash_lens/presentation/settings/screens/settings.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

class BaseScreen extends StatefulWidget {
  const BaseScreen({super.key});

  @override
  State<BaseScreen> createState() => _BaseScreenState();
}

class _BaseScreenState extends State<BaseScreen> {
  final pageController = PageController();
  int page = 0;

  @override
  void initState() {
    super.initState();
    context.read<AccountBloc>().add(AccountListEvent());
    context.read<DashboardCubit>().reload();
  }

  @override
  void dispose() {
    pageController.dispose();
    super.dispose();
  }

  void _navigate(int index) {
    if (index == page || !pageController.hasClients) return;
    pageController.animateToPage(index,
        duration: const Duration(milliseconds: 260),
        curve: Curves.easeOutCubic);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: PageView(
        controller: pageController,
        onPageChanged: (index) {
          setState(() => page = index);
          if (index == 0) context.read<DashboardCubit>().reload();
        },
        children: [
          DashboardScreen(
              active: page == 0,
              onShowAccounts: () => _navigate(1),
              onSettings: () => _navigate(2)),
          AccountListScreen(active: page == 1),
          const SettingsScreen(),
        ],
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: page,
        onDestinationSelected: _navigate,
        destinations: const [
          NavigationDestination(
              icon: Icon(Icons.dashboard_outlined),
              selectedIcon: Icon(Icons.dashboard_rounded),
              label: 'داشبورد'),
          NavigationDestination(
              icon: Icon(Icons.account_balance_wallet_outlined),
              selectedIcon: Icon(Icons.account_balance_wallet_rounded),
              label: 'حساب‌ها'),
          NavigationDestination(
              icon: Icon(Icons.settings_outlined),
              selectedIcon: Icon(Icons.settings_rounded),
              label: 'تنظیمات'),
        ],
      ),
    );
  }
}
