import 'package:auto_finance/features/analytics/presentation/widgets/recurring_payments_tab.dart';
import 'package:auto_finance/features/transaction/application/providers/transaction_provider.dart';
import 'package:auto_finance/features/wallet/application/providers/wallet_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class RecurringBillsPage extends ConsumerWidget {
  const RecurringBillsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final transactions = ref.watch(transactionStreamProvider);
    final wallets = ref.watch(walletStreamProvider).valueOrNull ?? [];
    return Scaffold(
      appBar: AppBar(title: const Text('Tagihan berulang')),
      body: transactions.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (_, _) =>
            const Center(child: Text('Transaksi belum bisa dimuat.')),
        data: (rows) =>
            RecurringPaymentsTab(transactions: rows, wallets: wallets),
      ),
    );
  }
}
