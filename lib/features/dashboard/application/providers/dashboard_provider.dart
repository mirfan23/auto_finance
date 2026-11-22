import 'package:auto_finance/features/analytics/application/payday_settings_provider.dart';
import 'package:auto_finance/features/analytics/domain/cycle_transfer_candidate.dart';
import 'package:auto_finance/features/analytics/domain/payday_cycle.dart';
import 'package:auto_finance/features/dashboard/domain/entities/dashboard_summary.dart';
import 'package:auto_finance/features/transaction/application/providers/transaction_provider.dart';
import 'package:auto_finance/features/wallet/application/providers/wallet_provider.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

final dashboardProvider = Provider<AsyncValue<DashboardSummary>>((ref) {
  final wallets = ref.watch(walletStreamProvider);
  final transactions = ref.watch(transactionStreamProvider);
  final settings = ref.watch(paydaySettingsProvider);
  for (final source in [wallets, transactions, settings]) {
    if (source.hasError && !source.hasValue) {
      return AsyncError(source.error!, source.stackTrace!);
    }
    if (!source.hasValue) return const AsyncLoading();
  }

  final now = DateTime.now();
  final rows = transactions.requireValue;
  final config = settings.requireValue;
  final period = config.currentPeriod(now);
  final cycle = projectCycleTransfers(rows, config, period: period);
  final recent = rows.where((row) => !row.time.isAfter(now)).toList()
    ..sort((a, b) => b.time.compareTo(a.time));

  return AsyncData(
    DashboardSummary(
      totalBalance: wallets.requireValue
          .where((wallet) => wallet.active)
          .fold(0, (sum, wallet) => sum + wallet.balance),
      totalIncome: cycle.settings.totalOf(cycle.rows, CycleCashFlow.income),
      totalExpense: cycle.settings.totalOf(cycle.rows, CycleCashFlow.expense),
      cycleLimit: config.limit,
      period: period,
      recentTransactions: recent.take(5).toList(),
    ),
  );
});
