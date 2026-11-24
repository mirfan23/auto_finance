import 'package:auto_finance/features/analytics/application/payday_settings_provider.dart';
import 'package:auto_finance/features/analytics/application/recurring_bill_provider.dart';
import 'package:auto_finance/features/dashboard/domain/safe_to_spend.dart';
import 'package:auto_finance/features/transaction/application/providers/transaction_provider.dart';
import 'package:auto_finance/features/wallet/application/providers/wallet_provider.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

final safeToSpendProvider = Provider.autoDispose<AsyncValue<SafeToSpend>>((
  ref,
) {
  final wallets = ref.watch(walletStreamProvider);
  final transactions = ref.watch(transactionStreamProvider);
  final bills = ref.watch(confirmedBillsProvider);
  final settings = ref.watch(paydaySettingsProvider);
  for (final source in [wallets, transactions, bills, settings]) {
    if (source.hasError) return AsyncError(source.error!, source.stackTrace!);
    if (!source.hasValue) return const AsyncLoading();
  }
  return AsyncData(
    forecastSafeToSpend(
      now: DateTime.now(),
      wallets: wallets.requireValue,
      transactions: transactions.requireValue,
      confirmedBills: bills.requireValue,
      settings: settings.requireValue,
    ),
  );
});
