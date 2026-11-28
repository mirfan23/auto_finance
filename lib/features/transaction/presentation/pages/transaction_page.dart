import 'package:auto_finance/features/transaction/presentation/pages/manual_transaction_page.dart';
import 'package:auto_finance/features/inbox/presentation/transfer_inbox.dart';
import 'package:auto_finance/features/analytics/domain/cycle_transfer_candidate.dart';
import 'package:auto_finance/features/analytics/application/cycle_transfer_review_provider.dart';
import 'package:auto_finance/features/analytics/application/payday_settings_provider.dart';
import 'package:auto_finance/features/analytics/domain/payday_cycle.dart';
import 'package:auto_finance/features/transaction/application/providers/transaction_provider.dart';
import 'package:fx_helper/formatter_helper.dart';
import 'package:auto_finance/features/analytics/application/recurring_bill_provider.dart';
import 'package:auto_finance/features/analytics/data/recurring_bill_dao.dart';
import 'package:auto_finance/features/notification/application/providers/notification_sync_provider.dart';
import 'package:auto_finance/features/notification/application/providers/notification_attention_provider.dart';
import 'package:auto_finance/features/notification/presentation/widgets/notification_attention_shortcut.dart';
import 'package:auto_finance/features/transaction/application/providers/transaction_filter_provider.dart';
import 'package:auto_finance/features/transaction/application/providers/transaction_filter_state_provider.dart';
import 'package:auto_finance/features/transaction/presentation/widgets/empty_transaction.dart';
import 'package:auto_finance/features/transaction/presentation/widgets/transaction_list.dart';
import 'package:auto_finance/features/transaction/presentation/widgets/transaction_search_bar.dart';
import 'package:auto_finance/features/transaction/presentation/widgets/weekly_budget_section.dart';
import 'package:auto_finance/features/transaction/presentation/widgets/transaction_week_selector.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

class TransactionPage extends ConsumerStatefulWidget {
  const TransactionPage({super.key});

  @override
  ConsumerState<TransactionPage> createState() => _TransactionPageState();
}

class _TransactionPageState extends ConsumerState<TransactionPage> {
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(
      onResume: () {
        ref.invalidate(notificationAccessProvider);
        ref.invalidate(notificationSummaryProvider);
      },
    );
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final access = ref.watch(notificationAccessProvider);
    final counts = ref.watch(pendingNotificationCountsProvider);
    final accessDisabled = !access.hasError && access.valueOrNull == false;
    final pending = counts.hasError ? 0 : counts.valueOrNull?.processing ?? 0;
    final showAttention = pending > 0;
    final transactions = ref.watch(filteredTransactionProvider);
    final selectedWeekStart = ref.watch(transactionWeekStartProvider);
    final today = DateTime.now();
    final cycleSettings = ref.watch(paydaySettingsProvider).valueOrNull;
    final allTransactions = cycleSettings != null && cycleSettings.limit > 0
        ? ref.watch(transactionStreamProvider).valueOrNull
        : null;
    final cycleProjection = allTransactions == null || cycleSettings == null
        ? null
        : projectCycleTransfers(
            allTransactions,
            cycleSettings,
            period: cycleSettings.currentPeriod(today),
          );
    final spent =
        cycleProjection?.settings.totalOf(
          cycleProjection.rows,
          CycleCashFlow.expense,
        ) ??
        0;
    final limit = cycleSettings?.limit ?? 0;
    final cycleAlert = cycleLimitStatus(spent, limit);
    final transferReviewCount =
        ref.watch(cycleTransferReviewsProvider).valueOrNull?.length ?? 0;
    final dueCount =
        ref
            .watch(confirmedBillsProvider)
            .valueOrNull
            ?.where((entry) => isDueThisWeek(entry.nextDue, today))
            .length ??
        0;
    final currentWeekStart = DateTime(
      today.year,
      today.month,
      today.day,
    ).subtract(Duration(days: today.weekday - DateTime.monday));
    final weekTitle = selectedWeekStart == currentWeekStart
        ? 'Transaksi minggu ini'
        : 'Transaksi minggu terpilih';

    return Scaffold(
      appBar: AppBar(
        title: const Text('Transaksi'),
        actions: [
          const InboxButton(),
          Semantics(
            label: 'Tinjau notifikasi',
            button: true,
            excludeSemantics: true,
            onTap: () => context.push('/notifications/action-required'),
            child: IconButton(
              icon: const Icon(Icons.notifications_outlined),
              tooltip: 'Tinjau notifikasi',
              onPressed: () => context.push('/notifications/action-required'),
            ),
          ),
          IconButton(
            tooltip: 'Setelan',
            icon: const Icon(Icons.settings_outlined),
            onPressed: () => context.push('/settings'),
          ),
        ],
      ),
      body: transactions.when(
        loading: () => const Center(child: CircularProgressIndicator()),

        error: (e, _) => Center(child: Text(e.toString())),

        data: (list) {
          return RefreshIndicator(
            onRefresh: () async {
              await ref.read(notificationSyncProvider).sync();
              ref.invalidate(notificationSummaryProvider);
              ref.invalidate(notificationAccessProvider);
            },
            child: CustomScrollView(
              physics: const AlwaysScrollableScrollPhysics(),
              slivers: [
                if (showAttention)
                  SliverToBoxAdapter(
                    child: NotificationAttentionShortcut(
                      accessDisabled: accessDisabled,
                      pending: pending,
                    ),
                  ),
                if (transferReviewCount > 0)
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: TextButton.icon(
                          onPressed: () =>
                              context.push('/analytics/cycle-transfer-review'),
                          icon: const Icon(Icons.swap_horiz, size: 18),
                          label: Text(
                            'Pratinjau transfer internal ($transferReviewCount)',
                          ),
                        ),
                      ),
                    ),
                  ),
                if (cycleAlert != CycleLimitStatus.normal)
                  SliverToBoxAdapter(
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        child: TextButton.icon(
                          onPressed: () => context.push('/analytics/cycle'),
                          icon: const Icon(
                            Icons.account_balance_wallet_outlined,
                            size: 18,
                          ),
                          label: Text(switch (cycleAlert) {
                            CycleLimitStatus.exceeded =>
                              'Belanja siklus melebihi batas ${FormatterHelper.formatRupiah(spent - limit)}',
                            _ when spent == limit =>
                              'Batas belanja siklus tercapai',
                            _ =>
                              '${(spent * 100 / limit).floor()}% batas belanja siklus terpakai',
                          }),
                        ),
                      ),
                    ),
                  ),
                const SliverToBoxAdapter(child: WeeklyBudgetSection()),
                const SliverToBoxAdapter(child: TransactionWeekSelector()),
                if (dueCount > 0)
                  SliverToBoxAdapter(
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        child: TextButton.icon(
                          onPressed: () => context.push('/analytics/recurring'),
                          icon: const Icon(Icons.event_outlined, size: 18),
                          label: Text(
                            '$dueCount tagihan jatuh tempo minggu ini',
                          ),
                        ),
                      ),
                    ),
                  ),
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.only(right: 16),
                    child: Row(
                      children: [
                        const Expanded(child: HomeTransactionChat()),
                        IconButton.outlined(
                          tooltip: 'Tambah manual',
                          onPressed: () =>
                              context.push('/transaction/manual?mode=manual'),
                          icon: const Icon(Icons.edit_note_rounded),
                        ),
                      ],
                    ),
                  ),
                ),
                const SliverToBoxAdapter(
                  key: ValueKey('transaction-search'),
                  child: TransactionSearchBar(),
                ),
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(20, 10, 20, 8),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            weekTitle,
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                        ),
                        Text(
                          '${list.length} transaksi',
                          style: Theme.of(context).textTheme.bodyMedium,
                        ),
                      ],
                    ),
                  ),
                ),
                if (list.isEmpty)
                  const SliverFillRemaining(
                    hasScrollBody: false,
                    child: EmptyTransaction(),
                  )
                else
                  TransactionList(transactions: list),
              ],
            ),
          );
        },
      ),
    );
  }
}
