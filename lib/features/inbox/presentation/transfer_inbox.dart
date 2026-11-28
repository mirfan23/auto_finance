import 'package:auto_finance/features/inbox/application/financial_insights_provider.dart';
import 'package:auto_finance/features/inbox/presentation/financial_insights_list.dart';
import 'package:auto_finance/features/notification/application/providers/notification_attention_provider.dart';
import 'dart:convert';

import 'package:auto_finance/features/analytics/application/cycle_transfer_review_provider.dart';
import 'package:auto_finance/features/analytics/domain/cycle_transfer_candidate.dart';
import 'package:auto_finance/features/inbox/application/transfer_decisions_provider.dart';
import 'package:auto_finance/features/transaction/application/providers/transaction_provider.dart';
import 'package:auto_finance/features/transaction/domain/entities/transaction.dart';
import 'package:auto_finance/features/wallet/application/providers/wallet_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:fx_helper/formatter_helper.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

class InboxButton extends ConsumerWidget {
  const InboxButton({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final count =
        ref.watch(cycleTransferCandidatesProvider).length +
        (ref.watch(actionableNotificationsProvider).valueOrNull?.length ?? 0);
    final label = count == 0
        ? 'Inbox · Tindakan dan informasi'
        : 'Inbox · $count perlu tindakan';
    void openInbox() => context.push('/inbox');
    return Semantics(
      button: true,
      label: label,
      onTap: openInbox,
      excludeSemantics: true,
      child: IconButton(
        tooltip: label,
        icon: Badge.count(
          count: count,
          isLabelVisible: count > 0,
          child: const Icon(Icons.inbox_outlined),
        ),
        onPressed: openInbox,
      ),
    );
  }
}

class _EmptyInboxActions extends ConsumerWidget {
  const _EmptyInboxActions();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final hasInsights =
        ref.watch(financialInsightsProvider).valueOrNull?.active.isNotEmpty == true;
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Text('Belum ada tindakan yang diperlukan.'),
          if (hasInsights)
            TextButton(
              onPressed: () => DefaultTabController.of(context).animateTo(1),
              child: const Text('Lihat Informasi'),
            ),
        ],
      ),
    );
  }
}

class TransferInboxPage extends ConsumerWidget {
  const TransferInboxPage({super.key, this.initialIndex = 0});

  final int initialIndex;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pending = ref.watch(cycleTransferCandidatesProvider);
    final history = ref.watch(transferDecisionsProvider);
    final notifications = ref.watch(actionableNotificationsProvider);
    final reviewItems = notifications.valueOrNull ?? const [];
    return DefaultTabController(
      key: ValueKey(initialIndex),
      length: 3,
      initialIndex: initialIndex,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Inbox'),
          bottom: const TabBar(
            tabs: [
              Tab(text: 'Perlu Tindakan'),
              Tab(text: 'Informasi'),
              Tab(text: 'Riwayat'),
            ],
          ),
        ),
        body: TabBarView(
          children: [
            if (pending.isEmpty &&
                reviewItems.isEmpty &&
                (history.isLoading || notifications.isLoading))
              const Center(child: CircularProgressIndicator())
            else if (pending.isEmpty &&
                reviewItems.isEmpty &&
                (history.hasError || notifications.hasError))
              const Center(child: Text('Saran belum bisa diperiksa.'))
            else if (pending.isEmpty && reviewItems.isEmpty)
              const _EmptyInboxActions()
            else
              ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  for (final notification in reviewItems)
                    Card(
                      child: ListTile(
                        leading: const Icon(
                          Icons.notifications_active_outlined,
                        ),
                        title: const Text('Tinjau notifikasi transaksi'),
                        subtitle: Text(
                          notification.title.isEmpty
                              ? notification.packageName
                              : notification.title,
                        ),
                        trailing: const Icon(Icons.chevron_right_rounded),
                        onTap: () => context.push(
                          '/notifications/action-required?id=${notification.id}',
                        ),
                      ),
                    ),
                  for (final pair in pending)
                    Card(
                      child: ListTile(
                        leading: const Icon(Icons.swap_horiz_rounded),
                        title: const Text('Tinjau transfer antar dompet'),
                        subtitle: Text(
                          '${pair.debit.bank} → ${pair.credit.bank} · '
                          '${FormatterHelper.formatRupiah(pair.debit.amount)}',
                        ),
                        trailing: const Icon(Icons.chevron_right_rounded),
                        onTap: () =>
                            context.push('/inbox/transfer', extra: pair),
                      ),
                    ),
                ],
              ),
            const FinancialInsightsList(),
            history.when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (_, _) =>
                  const Center(child: Text('Riwayat belum bisa dimuat.')),
              data: (rows) => ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  const Text('Keputusan transfer'),
                  if (rows.isEmpty)
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 12),
                      child: Text('Belum ada keputusan transfer.'),
                    ),
                  for (final row in rows)
                    Card(
                      child: ExpansionTile(
                        title: Text(
                          row.transferId == null
                              ? 'Saran ditolak'
                              : 'Transfer dikonfirmasi',
                        ),
                        subtitle: Text(
                          DateFormat(
                            'd MMM yyyy, HH:mm',
                            'id',
                          ).format(row.decidedAt),
                        ),
                        children: [
                          _TransferLeg(
                            transaction: Transaction.fromJson(
                              Map<String, dynamic>.from(
                                jsonDecode(row.debitSnapshot) as Map,
                              ),
                            ),
                            outgoing: true,
                          ),
                          _TransferLeg(
                            transaction: Transaction.fromJson(
                              Map<String, dynamic>.from(
                                jsonDecode(row.creditSnapshot) as Map,
                              ),
                            ),
                            outgoing: false,
                          ),
                        ],
                      ),
                    ),
                  const SizedBox(height: 16),
                  const Text('Riwayat insight'),
                  const FinancialInsightsList(history: true),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class TransferConfirmationPage extends ConsumerStatefulWidget {
  const TransferConfirmationPage({super.key, required this.pair});

  final CycleTransferCandidate? pair;

  @override
  ConsumerState<TransferConfirmationPage> createState() =>
      _TransferConfirmationPageState();
}

class _TransferConfirmationPageState
    extends ConsumerState<TransferConfirmationPage> {
  bool _saving = false;

  Future<void> _decide(
    CycleTransferCandidate pair, {
    required bool confirm,
  }) async {
    if (_saving) return;
    setState(() => _saving = true);
    try {
      if (!ref.read(cycleTransferCandidatesProvider).contains(pair)) {
        throw StateError('Saran sudah berubah. Buka kembali dari Inbox.');
      }
      if (confirm) {
        await ref
            .read(transactionActionProvider)
            .mergeReviewedTransfer(pair.debit, pair.credit);
      } else {
        await ref
            .read(transactionDaoProvider)
            .rejectReviewedTransfer(pair.debit, pair.credit);
      }
      if (mounted) context.pop();
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            error is StateError
                ? error.message.toString()
                : 'Keputusan belum bisa disimpan.',
          ),
        ),
      );
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final pair = widget.pair;
    return Scaffold(
      appBar: AppBar(title: const Text('Konfirmasi transfer')),
      body: pair == null
          ? const Center(
              child: Text('Saran tidak tersedia. Buka kembali dari Inbox.'),
            )
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Card(
                  child: _TransferLeg(transaction: pair.debit, outgoing: true),
                ),
                Card(
                  child: _TransferLeg(
                    transaction: pair.credit,
                    outgoing: false,
                  ),
                ),
                const SizedBox(height: 12),
                const Text(
                  'Nominal sama, dompet berbeda, dan waktunya berdekatan. Periksa kedua catatan sebelum mengonfirmasi.',
                ),
                const SizedBox(height: 8),
                const Text(
                  'Konfirmasi menampilkan satu transfer tanpa mengubah saldo. Kedua catatan sumber tetap tersedia di Riwayat Inbox.',
                ),
                const SizedBox(height: 16),
                FilledButton(
                  onPressed: _saving
                      ? null
                      : () => _decide(pair, confirm: true),
                  child: const Text('Konfirmasi transfer'),
                ),
                TextButton(
                  onPressed: _saving
                      ? null
                      : () => _decide(pair, confirm: false),
                  child: const Text('Tolak saran'),
                ),
              ],
            ),
    );
  }
}

class _TransferLeg extends ConsumerWidget {
  const _TransferLeg({required this.transaction, required this.outgoing});
  final Transaction transaction;
  final bool outgoing;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final wallets = ref.watch(walletStreamProvider).valueOrNull ?? const [];
    final walletId = outgoing ? transaction.fromWallet : transaction.toWallet;
    final wallet = wallets.where((wallet) => wallet.id == walletId).firstOrNull;
    return ListTile(
      leading: Icon(outgoing ? Icons.north_east : Icons.south_west),
      title: Text(
        '${outgoing ? 'Dari' : 'Ke'} ${wallet?.name ?? transaction.bank}',
      ),
      subtitle: Text(
        '${FormatterHelper.formatRupiah(transaction.amount)} · '
        '${DateFormat('d MMM yyyy, HH:mm:ss', 'id').format(transaction.time)}'
        '\n${transaction.rawText}',
      ),
    );
  }
}
