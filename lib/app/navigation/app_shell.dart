import 'package:auto_finance/features/notification/presentation/widgets/notification_access_intro.dart';
import 'package:auto_finance/app/navigation/bottomnav_provider.dart';
import 'package:auto_finance/features/analytics/presentation/pages/analytics_page.dart';
import 'package:auto_finance/features/dashboard/presentation/pages/copilot_ai_page.dart';
import 'package:auto_finance/features/transaction/presentation/pages/transaction_page.dart';
import 'package:auto_finance/features/wallet/presentation/pages/wallet_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class AppShell extends ConsumerStatefulWidget {
  const AppShell({super.key});

  @override
  ConsumerState<AppShell> createState() => _AppShellState();
}

class _AppShellState extends ConsumerState<AppShell> {
  final _visited = <AppTab>{};

  @override
  Widget build(BuildContext context) {
    final index = ref.watch(bottomNavIndexProvider);
    _visited.add(index);

    return Scaffold(
      body: NotificationAccessIntro(
        child: IndexedStack(
          index: index.index,
          children: [
            for (final tab in AppTab.values)
              if (_visited.contains(tab))
                TickerMode(
                  enabled: tab == index,
                  child: switch (tab) {
                    AppTab.transactions => const TransactionPage(),
                    AppTab.wallets => const WalletPage(),
                    AppTab.analytics => AnalyticsPage(active: tab == index),
                    AppTab.ai => const CopilotAiPage(),
                  },
                )
              else
                const SizedBox.shrink(),
          ],
        ),
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: index.index,
        onDestinationSelected: (value) {
          ref.read(bottomNavIndexProvider.notifier).state =
              AppTab.values[value];
        },
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.receipt_long_outlined),
            selectedIcon: Icon(Icons.receipt_long_rounded),
            label: 'Transaksi',
          ),
          NavigationDestination(
            icon: Icon(Icons.account_balance_wallet_outlined),
            selectedIcon: Icon(Icons.account_balance_wallet_rounded),
            label: 'Dompet',
          ),
          NavigationDestination(
            icon: Icon(Icons.insert_chart_outlined_rounded),
            selectedIcon: Icon(Icons.insert_chart_rounded),
            label: 'Analitik',
          ),
          NavigationDestination(
            icon: Icon(Icons.auto_awesome_outlined),
            selectedIcon: Icon(Icons.auto_awesome),
            label: 'AI',
          ),
        ],
      ),
    );
  }
}
