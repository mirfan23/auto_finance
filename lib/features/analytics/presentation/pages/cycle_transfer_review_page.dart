import 'package:auto_finance/features/transaction/application/providers/transaction_provider.dart';
import 'package:auto_finance/core/helpers/bank_helper.dart';
import 'package:auto_finance/features/analytics/application/cycle_transfer_review_provider.dart';
import 'package:auto_finance/features/analytics/application/payday_settings_provider.dart';
import 'package:auto_finance/features/analytics/domain/cycle_transfer_candidate.dart';
import 'package:auto_finance/features/transaction/domain/entities/transaction.dart';
import 'package:auto_finance/features/wallet/application/providers/wallet_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:fx_helper/formatter_helper.dart';
import 'package:intl/intl.dart';

class CycleTransferReviewPage extends ConsumerWidget {
  const CycleTransferReviewPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final wallets = ref.watch(walletStreamProvider).valueOrNull ?? const [];
    final walletNames = {for (final wallet in wallets) wallet.id: wallet.name};
    final reviews = ref.watch(cycleTransferReviewsProvider);
    final candidates = ref.watch(cycleTransferCandidatesProvider);
    final date = DateFormat('d MMM yyyy, HH:mm:ss', 'id');

    Widget leg(Transaction value, String label, String? walletId) => ListTile(
      contentPadding: EdgeInsets.zero,
      title: Text(
        '$label ${walletNames[walletId] ?? BankHelper.title(value.bank)}',
      ),
      subtitle: Text('${date.format(value.time)}\n${value.rawText}'),
    );

    return Scaffold(
      appBar: AppBar(title: const Text('Pratinjau transfer internal')),
      body: reviews.when(
        loading: () => Center(
          child: candidates.isEmpty
              ? const CircularProgressIndicator()
              : const Text('AI lokal sedang memeriksa kandidat transfer…'),
        ),
        error: (_, _) => Center(
          child: TextButton(
            onPressed: () => ref.invalidate(cycleTransferReviewsProvider),
            child: const Text('Pemeriksaan belum bisa dimuat. Coba lagi'),
          ),
        ),
        data: (rows) => rows.isEmpty
            ? const Center(child: Text('Belum ada kandidat transfer internal.'))
            : ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  for (final entry in rows)
                    Card(
                      margin: const EdgeInsets.only(bottom: 10),
                      child: Padding(
                        padding: const EdgeInsets.all(14),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              FormatterHelper.formatRupiah(
                                entry.pair.debit.amount,
                              ),
                              style: Theme.of(context).textTheme.titleMedium,
                            ),
                            Text(switch (entry.verdict) {
                              CycleTransferVerdict.previouslyReviewed =>
                                'Sudah sesuai di Siklus Gajian. Bisa digabung di daftar Transaksi.',
                              CycleTransferVerdict.internal =>
                                'AI menduga ini transfer internal.',
                              CycleTransferVerdict.unavailable =>
                                'AI tidak tersedia. Periksa kedua transaksi.',
                              _ => 'AI belum yakin. Periksa kedua transaksi.',
                            }),
                            leg(
                              entry.pair.debit,
                              'Dari',
                              entry.pair.debit.fromWallet,
                            ),
                            leg(
                              entry.pair.credit,
                              'Ke',
                              entry.pair.credit.toWallet,
                            ),
                            Wrap(
                              spacing: 8,
                              children: [
                                TextButton(
                                  onPressed: () => _apply(
                                    context,
                                    ref,
                                    entry.pair,
                                    accept: false,
                                  ),
                                  child: const Text('Abaikan saran'),
                                ),
                                FilledButton(
                                  onPressed: () => _apply(
                                    context,
                                    ref,
                                    entry.pair,
                                    accept: true,
                                  ),
                                  child: const Text('Gabungkan transaksi'),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
      ),
    );
  }

  Future<void> _apply(
    BuildContext context,
    WidgetRef ref,
    CycleTransferCandidate pair, {
    required bool accept,
  }) async {
    if (accept) {
      final approved = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Gabungkan jadi satu transfer?'),
          content: const Text(
            'Dua catatan akan digabung di daftar Transaksi. Saldo kedua dompet tetap sama dan kedua pesan tersimpan di detail transfer.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Batal'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Gabungkan'),
            ),
          ],
        ),
      );
      if (!context.mounted || approved != true) return;
    }
    if (!ref.read(cycleTransferCandidatesProvider).contains(pair)) return;
    try {
      if (accept) {
        await ref
            .read(transactionActionProvider)
            .mergeReviewedTransfer(pair.debit, pair.credit);
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Dua catatan digabung menjadi satu transfer.'),
            ),
          );
        }
      } else {
        await ref
            .read(paydaySettingsProvider.notifier)
            .save(
              (settings) => settings.copyWith(
                dismissedTransferCandidates: {
                  ...settings.dismissedTransferCandidates,
                  cycleTransferKey(pair),
                },
              ),
            );
      }
    } catch (error) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              error is StateError
                  ? error.message.toString()
                  : 'Keputusan belum bisa disimpan.',
            ),
          ),
        );
      }
    }
  }
}
