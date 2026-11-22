import 'package:auto_finance/features/transaction/application/providers/transaction_filter_state_provider.dart';
import 'package:auto_finance/features/transaction/domain/entities/transaction_filter.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class TransactionFilterBar extends ConsumerWidget {
  const TransactionFilterBar({super.key, this.compact = false});

  final bool compact;

  static const _labels = {
    TransactionFilter.all: 'Semua',
    TransactionFilter.income: 'Masuk',
    TransactionFilter.expense: 'Keluar',
    TransactionFilter.transfer: 'Transfer',
  };

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final selected = ref.watch(transactionFilterProvider);

    void select(TransactionFilter filter) {
      ref.read(transactionFilterProvider.notifier).state = filter;
    }

    if (compact) {
      return PopupMenuButton<TransactionFilter>(
        tooltip: 'Filter transaksi',
        requestFocus: false,
        icon: Badge(
          isLabelVisible: selected != TransactionFilter.all,
          child: const Icon(Icons.tune),
        ),
        onSelected: select,
        itemBuilder: (context) => [
          for (final entry in _labels.entries)
            CheckedPopupMenuItem(
              value: entry.key,
              checked: selected == entry.key,
              child: Text(entry.value),
            ),
        ],
      );
    }

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        spacing: 8,
        children: [
          for (final entry in _labels.entries)
            ChoiceChip(
              label: Text(entry.value),
              selected: selected == entry.key,
              showCheckmark: false,
              onSelected: (_) => select(entry.key),
            ),
        ],
      ),
    );
  }
}
