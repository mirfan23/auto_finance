import 'package:auto_finance/features/transaction/domain/entities/transaction_type.dart';
import 'package:auto_finance/features/analytics/presentation/widgets/manual_recurring_bill_dialog.dart';
import 'package:auto_finance/features/transaction/domain/entities/transaction_categories.dart';
import 'package:auto_finance/core/services/notification_db_service.dart';
import 'package:auto_finance/features/notification/domain/entities/received_notification.dart';
import 'package:auto_finance/features/notification/application/providers/notification_attention_provider.dart';
import 'package:auto_finance/core/helpers/category_helper.dart';
import 'package:auto_finance/features/transaction/domain/entities/transaction.dart';
import 'package:auto_finance/features/transaction/application/providers/transaction_provider.dart';
import 'package:auto_finance/features/transaction/presentation/widgets/edit_transaction_sheet.dart';
import 'package:auto_finance/features/wallet/application/providers/wallet_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:fx_helper/formatter_helper.dart';
import 'package:intl/intl.dart';

final _originalNotificationsProvider = FutureProvider.autoDispose
    .family<List<ReceivedNotification>, String>((ref, transactionId) async {
      final ids = RegExp(r'(?:^|_)notification_([0-9]+)(?=_|$)')
          .allMatches(transactionId)
          .map((match) => int.tryParse(match.group(1)!))
          .whereType<int>()
          .toList();
      final rows = await NotificationDbService.getNotificationsByIds(ids);
      return rows.map(ReceivedNotification.fromMap).toList();
    });

class TransactionDetailPage extends ConsumerWidget {
  final String transactionId;

  const TransactionDetailPage({super.key, required this.transactionId});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final trx = ref.watch(transactionDetailProvider(transactionId));

    return Scaffold(
      appBar: AppBar(title: const Text("Detail Transaksi")),
      body: trx.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text(e.toString())),
        data: (transaction) {
          if (transaction == null) {
            return const Center(child: Text("Transaksi tidak ditemukan"));
          }
          final isReviewedTransfer = transaction.id.startsWith(
            'transfer_reviewed_',
          );
          final hasArchivedNotification = RegExp(
            r'(?:^|_)notification_\d+(?=_|$)',
          ).hasMatch(transaction.id);
          final isNotificationTransaction =
              transaction.id.startsWith('notification_') ||
              transaction.id.startsWith('transfer_notification_');

          return ListView(
            padding: const EdgeInsets.all(20),
            children: [
              CircleAvatar(
                radius: 36,
                backgroundColor: CategoryHelper.color(
                  transaction.category,
                ).withValues(alpha: .15),
                child: Icon(
                  CategoryHelper.icon(transaction.category),
                  size: 36,
                  color: CategoryHelper.color(transaction.category),
                ),
              ),

              const SizedBox(height: 20),

              Center(
                child: Text(
                  FormatterHelper.formatRupiah(transaction.amount),
                  style: const TextStyle(
                    fontSize: 28,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),

              const SizedBox(height: 16),

              OutlinedButton.icon(
                onPressed: () => _editTransaction(context, ref, transaction),
                icon: const Icon(Icons.edit_outlined),
                label: const Text('Edit transaksi'),
              ),

              if (transaction.type == TransactionType.expense &&
                  transaction.toWallet == null &&
                  transaction.amount > 0) ...[
                const SizedBox(height: 10),
                OutlinedButton.icon(
                  onPressed: () => _createRecurringBill(context, transaction),
                  icon: const Icon(Icons.event_repeat_outlined),
                  label: const Text('Jadikan pembayaran berulang'),
                ),
              ],

              if (!isReviewedTransfer &&
                  !isNotificationTransaction &&
                  (transaction.rawText.endsWith('(input manual)') ||
                      (transaction.rawText.endsWith(')') &&
                          transaction.rawText.contains(
                            ' (input manual AI: ',
                          )))) ...[
                const SizedBox(height: 10),
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: Theme.of(context).colorScheme.error,
                  ),
                  onPressed: () =>
                      _deleteManualTransaction(context, ref, transaction),
                  icon: const Icon(Icons.delete_outline_rounded),
                  label: const Text('Hapus transaksi manual'),
                ),
              ],

              if (isNotificationTransaction) ...[
                const SizedBox(height: 10),
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: Theme.of(context).colorScheme.error,
                  ),
                  onPressed: () =>
                      _markNotTransaction(context, ref, transaction),
                  icon: const Icon(Icons.not_interested_outlined),
                  label: const Text('Bukan transaksi'),
                ),
              ],

              const SizedBox(height: 24),

              _item(
                "Kategori",
                transaction.category == TransactionCategory.other
                    ? '${CategoryHelper.title(transaction.category)} · Perlu ditinjau'
                    : CategoryHelper.title(transaction.category),
              ),

              _item("Bank", transaction.bank),

              _item(
                "Tanggal",
                DateFormat("dd MMMM yyyy HH:mm", "id").format(transaction.time),
              ),

              _item("Tipe", transaction.type.name),

              if (transaction.fromWallet != null)
                _item("Dari Wallet", transaction.fromWallet!),

              if (transaction.toWallet != null)
                _item("Ke Wallet", transaction.toWallet!),

              const SizedBox(height: 24),

              if (isNotificationTransaction ||
                  (isReviewedTransfer && hasArchivedNotification))
                _OriginalNotificationSection(transaction: transaction)
              else if (transaction.rawText.trim().isNotEmpty)
                _MessageCard(
                  label: 'Catatan transaksi',
                  text: transaction.rawText,
                ),
            ],
          );
        },
      ),
    );
  }

  Future<void> _createRecurringBill(
    BuildContext context,
    Transaction transaction,
  ) async {
    final saved = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => ManualRecurringBillDialog(transaction: transaction),
    );
    if (saved == true && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Jadwal tersimpan di Analitik → Berulang.')),
      );
    }
  }

  Future<void> _editTransaction(
    BuildContext context,
    WidgetRef ref,
    Transaction transaction,
  ) async {
    try {
      final wallets = await ref.read(walletStreamProvider.future);
      if (!context.mounted) return;
      final saved = await showModalBottomSheet<bool>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        backgroundColor: Colors.transparent,
        builder: (_) =>
            EditTransactionSheet(transaction: transaction, wallets: wallets),
      );
      if (saved == true) {
        ref.invalidate(transactionDetailProvider(transaction.id));
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Transaksi diperbarui.')),
          );
        }
      }
    } catch (error) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Transaksi belum bisa diedit: $error')),
        );
      }
    }
  }

  Future<void> _deleteManualTransaction(
    BuildContext context,
    WidgetRef ref,
    Transaction transaction,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Hapus transaksi manual?'),
        content: const Text(
          'Transaksi ini akan dihapus dan saldo dompet akan disesuaikan untuk membatalkan dampaknya.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Batal'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(dialogContext).colorScheme.error,
            ),
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Hapus'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;

    try {
      await ref.read(transactionDaoProvider).delete(transaction.id);
      if (context.mounted) Navigator.of(context).pop();
    } catch (error) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Transaksi belum bisa dihapus: $error')),
        );
      }
    }
  }

  Future<void> _markNotTransaction(
    BuildContext context,
    WidgetRef ref,
    Transaction transaction,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Tandai bukan transaksi?'),
        content: const Text(
          'Catatan ini akan dihapus dan saldo dompet disesuaikan. Notifikasi dengan pesan yang sama akan diabaikan jika diterima lagi.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Batal'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(dialogContext).colorScheme.error,
            ),
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Tandai bukan transaksi'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;

    try {
      final removed = await ref
          .read(transactionDaoProvider)
          .markNotTransaction(transaction.id);
      if (removed && context.mounted) Navigator.of(context).pop();
    } catch (error) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Transaksi belum bisa dihapus: $error')),
        );
      }
    }
  }

  Widget _item(String title, String value) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(
        children: [
          SizedBox(
            width: 110,
            child: Text(title, style: const TextStyle(color: Colors.grey)),
          ),
          Expanded(child: Text(value, textAlign: TextAlign.end)),
        ],
      ),
    );
  }
}

class _OriginalNotificationSection extends ConsumerWidget {
  const _OriginalNotificationSection({required this.transaction});

  final Transaction transaction;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final originals = ref.watch(_originalNotificationsProvider(transaction.id));
    final fallback = _MessageCard(
      label: 'Teks tersimpan di transaksi',
      text: transaction.rawText.trim().isEmpty
          ? 'Teks notifikasi tidak tersedia.'
          : transaction.rawText,
    );
    return originals.when(
      loading: () => const LinearProgressIndicator(),
      error: (_, _) => fallback,
      data: (messages) {
        final verified = messages
            .where(
              (message) =>
                  findNotificationTransaction(message, [transaction]) != null,
            )
            .toList();
        if (verified.isEmpty) return fallback;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Notifikasi asli',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 8),
            for (final message in verified)
              _MessageCard(
                label: message.title.isEmpty
                    ? message.packageName
                    : message.title,
                text: message.text.isEmpty
                    ? 'Tidak ada isi pesan.'
                    : message.text,
              ),
            if (transaction.id.startsWith('transfer_') && verified.length < 2)
              fallback,
          ],
        );
      },
    );
  }
}

class _MessageCard extends StatelessWidget {
  const _MessageCard({required this.label, required this.text});

  final String label;
  final String text;

  @override
  Widget build(BuildContext context) => Card(
    margin: const EdgeInsets.only(bottom: 8),
    child: Padding(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(label, style: Theme.of(context).textTheme.titleSmall),
          const SizedBox(height: 6),
          SelectableText(text, style: const TextStyle(height: 1.5)),
        ],
      ),
    ),
  );
}
