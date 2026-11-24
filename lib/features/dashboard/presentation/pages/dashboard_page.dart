import 'package:auto_finance/features/analytics/application/payday_settings_provider.dart';
import 'package:auto_finance/core/providers/money_visibility_provider.dart';
import 'package:auto_finance/features/analytics/application/cycle_transfer_review_provider.dart';
import 'package:auto_finance/features/analytics/application/recurring_bill_provider.dart';
import 'package:auto_finance/features/analytics/domain/payday_cycle.dart';
import 'package:auto_finance/features/analytics/data/recurring_bill_dao.dart';
import 'package:auto_finance/features/dashboard/application/providers/dashboard_provider.dart';
import 'package:auto_finance/features/dashboard/application/providers/safe_to_spend_provider.dart';
import 'package:auto_finance/features/dashboard/domain/entities/dashboard_summary.dart';
import 'package:auto_finance/features/dashboard/presentation/widgets/dashboard_balance_card.dart';
import 'package:auto_finance/features/dashboard/presentation/widgets/safe_to_spend_card.dart';
import 'package:auto_finance/features/dashboard/presentation/widgets/dashboard_recent_transaction_section.dart';
import 'package:auto_finance/features/notification/application/providers/notification_sync_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:fx_helper/formatter_helper.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

class DashboardPage extends ConsumerWidget {
  const DashboardPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final summary = ref.watch(dashboardProvider);

    return Scaffold(
      appBar: AppBar(title: const Text('Ringkasan keuangan')),
      body: summary.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (_, _) => Center(
          child: TextButton(
            onPressed: () => ref.invalidate(dashboardProvider),
            child: const Text('Ringkasan belum bisa dimuat. Coba lagi'),
          ),
        ),
        data: (data) => RefreshIndicator(
          onRefresh: () async {
            await ref.read(notificationSyncProvider).sync();
            ref.invalidate(dashboardProvider);
            ref.invalidate(safeToSpendProvider);

          },
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.only(bottom: 24),
            children: [
              DashboardBalanceCard(
                totalAsset: data.totalBalance,
                totalIncome: data.totalIncome,
                totalExpense: data.totalExpense,
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 10),
                child: Text(
                  'Siklus gajian · ${DateFormat('d MMM', 'id').format(data.period.start)}–${DateFormat('d MMM yyyy', 'id').format(data.period.end.subtract(const Duration(days: 1)))}',
                  style: Theme.of(context).textTheme.bodyMedium,
                ),
              ),
              _PriorityInsight(summary: data),
              const SafeToSpendCard(),
              _CycleBudget(summary: data),
              DashboardRecentTransactionSection(
                transactions: data.recentTransactions,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PriorityInsight extends ConsumerWidget {
  const _PriorityInsight({required this.summary});

  final DashboardSummary summary;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final status = cycleLimitStatus(summary.totalExpense, summary.cycleLimit);
    final reviewed = ref
        .watch(paydaySettingsProvider)
        .valueOrNull
        ?.transferPairs;
    final reviews = ref
        .watch(cycleTransferCandidatesProvider)
        .where((pair) => reviewed?[pair.debit.id] != pair.credit.id)
        .length;
    final today = DateTime.now();
    final bills =
        ref
            .watch(confirmedBillsProvider)
            .valueOrNull
            ?.where((entry) => isDueThisWeek(entry.nextDue, today))
            .length ??
        0;
    final (icon, title, detail, route) = switch (status) {
      CycleLimitStatus.exceeded => (
        Icons.warning_amber_rounded,
        'Batas siklus terlampaui',
        'Lihat pengeluaran yang masuk dalam siklus gajian ini.',
        '/analytics/cycle',
      ),
      CycleLimitStatus.near => (
        Icons.speed_rounded,
        'Pengeluaran mendekati batas',
        'Periksa anggaran sebelum menambah pengeluaran.',
        '/analytics/cycle',
      ),
      _ when reviews > 0 => (
        Icons.swap_horiz_rounded,
        'Transfer perlu ditinjau',
        '$reviews pasangan transaksi mungkin merupakan perpindahan antar dompet.',
        '/analytics/cycle-transfer-review',
      ),
      _ when bills > 0 => (
        Icons.event_outlined,
        'Tagihan minggu ini',
        '$bills tagihan berulang terjadwal minggu ini.',
        '/analytics/recurring',
      ),
      _ => (
        Icons.show_chart_rounded,
        'Siklus gajian',
        'Lihat rincian pemasukan, pengeluaran, dan transfer.',
        '/analytics/cycle',
      ),
    };
    return _HomeCard(icon: icon, title: title, detail: detail, route: route);
  }
}

class _CycleBudget extends ConsumerWidget {
  const _CycleBudget({required this.summary});

  final DashboardSummary summary;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final hidden = ref.watch(hideMoneyValuesProvider);
    final limit = summary.cycleLimit;
    final spent = summary.totalExpense;
    return _HomeCard(
      icon: Icons.pie_chart_outline_rounded,
      title: 'Anggaran siklus',
      detail: limit <= 0
          ? 'Atur batas pengeluaran untuk siklus gajian.'
          : hidden
          ? 'Nominal disembunyikan'
          : '${FormatterHelper.formatRupiah(spent)} dari ${FormatterHelper.formatRupiah(limit)}',
      route: '/analytics/cycle',
      progress: limit > 0 && !hidden ? (spent / limit).clamp(0.0, 1.0) : null,
    );
  }
}

class _HomeCard extends StatelessWidget {
  const _HomeCard({
    required this.icon,
    required this.title,
    required this.detail,
    this.route,
    this.progress,
  });

  final IconData icon;
  final String title;
  final String detail;
  final String? route;
  final double? progress;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
    child: Card(
      child: Column(
        children: [
          ListTile(
            leading: Icon(icon, color: Theme.of(context).colorScheme.primary),
            title: Text(title),
            subtitle: Text(detail),
            trailing: route == null
                ? null
                : const Icon(Icons.chevron_right_rounded),
            onTap: route == null ? null : () => context.push(route!),
          ),
          if (progress case final value?)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
              child: LinearProgressIndicator(
                value: value,
                borderRadius: BorderRadius.circular(8),
              ),
            ),
        ],
      ),
    ),
  );
}
