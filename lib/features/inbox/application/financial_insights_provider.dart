import 'dart:async';

import 'package:auto_finance/features/analytics/application/payday_settings_provider.dart';
import 'package:auto_finance/features/analytics/application/recurring_bill_provider.dart';
import 'package:auto_finance/features/inbox/domain/financial_insight.dart';
import 'package:auto_finance/features/transaction/application/providers/transaction_provider.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:auto_finance/features/inbox/application/financial_insight_store.dart';

final financialInsightStoreProvider = Provider(
  (ref) => FinancialInsightStore(),
);

final financialInsightsProvider = FutureProvider.autoDispose<InsightFeed>((
  ref,
) async {
  final settings = ref.watch(paydaySettingsProvider.future);
  final transactions = ref.watch(transactionStreamProvider.future);
  final bills = ref.watch(confirmedBillsProvider.future);
  final now = DateTime.now();
  final nextDay = DateTime(now.year, now.month, now.day + 1);
  final timer = Timer(nextDay.difference(now), ref.invalidateSelf);
  ref.onDispose(timer.cancel);
  final store = ref.watch(financialInsightStoreProvider);
  final insights = financialInsights(
    now: now,
    settings: await settings,
    transactions: await transactions,
    bills: await bills,
  );
  if (timer.isActive) return store.sync(insights, now);
  return (active: <InsightEntry>[], history: <InsightEntry>[]);
});
