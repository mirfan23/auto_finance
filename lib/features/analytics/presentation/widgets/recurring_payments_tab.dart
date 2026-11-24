import 'package:auto_finance/features/analytics/application/recurring_bill_provider.dart';
import 'package:auto_finance/features/analytics/data/recurring_bill_dao.dart';
import 'package:auto_finance/features/analytics/domain/recurring_payments.dart';
import 'package:auto_finance/features/transaction/domain/entities/transaction.dart';
import 'package:auto_finance/features/transaction/domain/entities/transaction_type.dart';
import 'package:auto_finance/features/wallet/domain/entities/wallet.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:fx_helper/formatter_helper.dart';
import 'package:intl/intl.dart';

class RecurringPaymentsTab extends ConsumerWidget {
  const RecurringPaymentsTab({
    super.key,
    required this.transactions,
    required this.wallets,
  });

  final List<Transaction> transactions;
  final List<Wallet> wallets;

  String _date(DateTime value) => DateFormat('d MMM yyyy', 'id').format(value);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return ref
        .watch(confirmedBillsProvider)
        .when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (_, _) => Center(
            child: TextButton(
              onPressed: () => ref.invalidate(confirmedBillsProvider),
              child: const Text('Tagihan belum bisa dimuat. Coba lagi'),
            ),
          ),
          data: (bills) => _buildList(context, ref, bills),
        );
  }

  Widget _buildList(
    BuildContext context,
    WidgetRef ref,
    List<ConfirmedBill> bills,
  ) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final confirmed = bills.map((entry) => entry.bill.id).toSet();
    final used = bills.expand((entry) => entry.paid.values).toSet();
    final suggestions = findRecurringPayments(
      transactions,
      now,
    ).where((payment) => !confirmed.contains(recurringBillId(payment)));
    final walletNames = {for (final wallet in wallets) wallet.id: wallet.name};
    final dueThisWeek = bills
        .where((entry) => isDueThisWeek(entry.nextDue, now))
        .toList();
    final otherBills = bills.where(
      (entry) => !isDueThisWeek(entry.nextDue, now),
    );

    Widget heading(String title) => Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Text(title, style: Theme.of(context).textTheme.titleMedium),
    );

    Widget billCard(ConfirmedBill entry) {
      final bill = entry.bill;
      final due = entry.nextDue;
      final last = entry.lastPayment;
      return Card(
        margin: const EdgeInsets.only(bottom: 8),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      bill.name,
                      style: Theme.of(context).textTheme.titleSmall,
                    ),
                  ),
                  Text(FormatterHelper.formatRupiah(bill.estimate)),
                ],
              ),
              Text(
                [
                  'Terkonfirmasi',
                  bill.monthly ? 'Bulanan' : 'Mingguan',
                  ?walletNames[bill.walletId],
                  '${due.isBefore(today) ? 'Lewat jatuh tempo' : 'Jatuh tempo'} ${_date(due)}',
                ].join(' · '),
              ),
              if (last != null) Text('Sudah dibayar untuk ${_date(last.key)}'),
              Wrap(
                spacing: 8,
                children: [
                  TextButton(
                    onPressed: () =>
                        _pickPayment(context, ref, entry, used, walletNames),
                    child: const Text('Tandai sudah dibayar'),
                  ),
                  if (last != null)
                    TextButton(
                      onPressed: () => _perform(
                        context,
                        () => ref
                            .read(recurringBillDaoProvider)
                            .unlinkPayment(bill.id, last.key),
                        'Tautan pembayaran dilepas.',
                      ),
                      child: const Text('Lepas pembayaran terakhir'),
                    ),
                ],
              ),
            ],
          ),
        ),
      );
    }

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
      children: [
        heading('Tagihan terkonfirmasi minggu ini'),
        if (dueThisWeek.isEmpty)
          const Text(
            'Belum ada tagihan terkonfirmasi yang jatuh tempo minggu ini.',
          ),
        ...dueThisWeek.map(billCard),
        if (otherBills.isNotEmpty) ...[
          const SizedBox(height: 16),
          heading('Tagihan terkonfirmasi'),
          ...otherBills.map(billCard),
        ],
        const SizedBox(height: 16),
        heading('Perkiraan pembayaran'),
        if (suggestions.isEmpty)
          const Text('Belum ada pola pembayaran baru yang cukup konsisten.'),
        for (final payment in suggestions)
          Card(
            margin: const EdgeInsets.only(bottom: 8),
            child: ListTile(
              leading: const Icon(Icons.event_repeat_outlined),
              title: Text(payment.name),
              subtitle: Text(
                [
                  'Belum dikonfirmasi',
                  [
                    payment.monthly ? 'Bulanan' : 'Mingguan',
                    ?walletNames[payment.walletId],
                  ].join(' · '),
                  'Perkiraan ${_date(payment.nextDate)} · ${FormatterHelper.formatRupiah(payment.estimate)}',
                ].join('\n'),
              ),
              trailing: TextButton(
                onPressed: () => _confirm(context, ref, payment),
                child: const Text('Konfirmasi'),
              ),
            ),
          ),
      ],
    );
  }

  Future<void> _confirm(
    BuildContext context,
    WidgetRef ref,
    RecurringPayment payment,
  ) async {
    final accepted = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Konfirmasi tagihan?'),
        content: Text(
          '${payment.name} · ${payment.monthly ? 'Bulanan' : 'Mingguan'}\n'
          'Jatuh tempo ${_date(payment.nextDate)}\n'
          'Perkiraan ${FormatterHelper.formatRupiah(payment.estimate)}',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Batal'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Konfirmasi'),
          ),
        ],
      ),
    );
    if (!context.mounted || accepted != true) return;
    await _perform(
      context,
      () => ref.read(recurringBillDaoProvider).confirm(payment),
      'Tagihan dikonfirmasi.',
    );
  }

  Future<void> _pickPayment(
    BuildContext context,
    WidgetRef ref,
    ConfirmedBill entry,
    Set<String> used,
    Map<String, String> walletNames,
  ) async {
    final due = entry.nextDue;
    final available = transactions
        .where(
          (row) =>
              row.type == TransactionType.expense && !used.contains(row.id),
        )
        .toList();
    int rank(Transaction row) =>
        (row.time.difference(due).inHours.abs() ~/ 24) * 4 +
        (row.fromWallet == entry.bill.walletId ? 0 : 2) +
        (row.amount == entry.bill.estimate ? 0 : 1);
    available.sort((a, b) => rank(a).compareTo(rank(b)));
    var query = '';
    final selected = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (context) => FractionallySizedBox(
        heightFactor: .82,
        child: StatefulBuilder(
          builder: (context, setState) {
            final rows = available
                .where(
                  (row) =>
                      '${row.rawText} ${row.amount} ${walletNames[row.fromWallet] ?? ''}'
                          .toLowerCase()
                          .contains(query),
                )
                .toList();
            return Padding(
              padding: EdgeInsets.fromLTRB(
                16,
                16,
                16,
                MediaQuery.viewInsetsOf(context).bottom,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'Pilih transaksi pembayaran',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  Text('${entry.bill.name} · ${_date(due)}'),
                  const SizedBox(height: 8),
                  TextField(
                    decoration: const InputDecoration(
                      prefixIcon: Icon(Icons.search),
                      hintText: 'Cari transaksi pengeluaran',
                    ),
                    onChanged: (value) =>
                        setState(() => query = value.trim().toLowerCase()),
                  ),
                  Expanded(
                    child: rows.isEmpty
                        ? const Center(
                            child: Text(
                              'Tidak ada transaksi pengeluaran yang cocok.',
                            ),
                          )
                        : ListView.builder(
                            itemCount: rows.length,
                            itemBuilder: (context, index) {
                              final transaction = rows[index];
                              final label = transaction.rawText
                                  .split('\n')
                                  .first
                                  .trim();
                              return ListTile(
                                title: Text(
                                  label.isEmpty ? transaction.bank : label,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                subtitle: Text(
                                  '${_date(transaction.time)} · ${walletNames[transaction.fromWallet] ?? transaction.bank}',
                                ),
                                trailing: Text(
                                  FormatterHelper.formatRupiah(
                                    transaction.amount,
                                  ),
                                ),
                                onTap: () =>
                                    Navigator.pop(context, transaction.id),
                              );
                            },
                          ),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
    if (!context.mounted || selected == null) return;
    await _perform(
      context,
      () => ref
          .read(recurringBillDaoProvider)
          .linkPayment(
            billId: entry.bill.id,
            due: due,
            transactionId: selected,
          ),
      'Pembayaran dikaitkan.',
    );
  }

  Future<void> _perform(
    BuildContext context,
    Future<void> Function() action,
    String success,
  ) async {
    String message;
    try {
      await action();
      message = success;
    } on StateError catch (error) {
      message = error.message.toString();
    } catch (_) {
      message = 'Perubahan tagihan belum bisa disimpan.';
    }
    if (context.mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(message)));
    }
  }
}
