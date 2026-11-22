import 'package:auto_finance/features/analytics/data/recurring_bill_dao.dart';
import 'package:auto_finance/features/transaction/application/providers/transaction_provider.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

final recurringBillDaoProvider = Provider(
  (ref) => RecurringBillDao(ref.watch(dbProvider)),
);
final confirmedBillsProvider = StreamProvider.autoDispose<List<ConfirmedBill>>(
  (ref) => ref.watch(recurringBillDaoProvider).watchAll(),
);
