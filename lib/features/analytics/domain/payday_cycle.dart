import 'package:auto_finance/features/transaction/domain/usecases/transfer/transfer_pairing_usecase.dart';
import 'dart:math' as math;

import 'package:auto_finance/core/helpers/jago_notification_helper.dart';
import 'package:auto_finance/features/transaction/domain/entities/transaction.dart';
import 'package:auto_finance/features/transaction/domain/entities/transaction_categories.dart';
import 'package:auto_finance/features/transaction/domain/entities/transaction_type.dart';

enum CycleCashFlow { income, expense, internal, review }

typedef PaydayPeriod = ({DateTime month, DateTime start, DateTime end});

class PaydaySettings {
  const PaydaySettings({
    this.payday = 25,
    this.limit = 0,
    this.startOverrides = const {},
    this.cashFlowOverrides = const {},
    this.transferPairs = const {},
    this.dismissedTransferCandidates = const {},
  });

  final int payday;
  final int limit;
  final Map<String, DateTime> startOverrides;
  final Map<String, CycleCashFlow> cashFlowOverrides;
  final Map<String, String> transferPairs;
  final Set<String> dismissedTransferCandidates;

  PaydaySettings copyWith({
    int? payday,
    int? limit,
    Map<String, DateTime>? startOverrides,
    Map<String, CycleCashFlow>? cashFlowOverrides,
    Map<String, String>? transferPairs,
    Set<String>? dismissedTransferCandidates,
  }) => PaydaySettings(
    payday: payday ?? this.payday,
    limit: limit ?? this.limit,
    startOverrides: startOverrides ?? this.startOverrides,
    cashFlowOverrides: cashFlowOverrides ?? this.cashFlowOverrides,
    transferPairs: transferPairs ?? this.transferPairs,
    dismissedTransferCandidates:
        dismissedTransferCandidates ?? this.dismissedTransferCandidates,
  );

  static String monthKey(DateTime month) => '${month.year}-${month.month}';

  DateTime scheduledStart(DateTime month) => DateTime(
    month.year,
    month.month,
    math.min(payday, DateTime(month.year, month.month + 1, 0).day),
  );

  DateTime _start(DateTime month) =>
      startOverrides[monthKey(month)] ?? scheduledStart(month);

  PaydayPeriod periodForMonth(DateTime month) => (
    month: DateTime(month.year, month.month),
    start: _start(month),
    end: _start(DateTime(month.year, month.month + 1)),
  );

  PaydayPeriod currentPeriod(DateTime now) {
    var period = periodForMonth(DateTime(now.year, now.month));
    while (now.isBefore(period.start)) {
      period = periodForMonth(
        DateTime(period.month.year, period.month.month - 1),
      );
    }
    while (!now.isBefore(period.end)) {
      period = periodForMonth(
        DateTime(period.month.year, period.month.month + 1),
      );
    }
    return period;
  }

  PaydaySettings withValidTransferPairs(Iterable<Transaction> rows) {
    if (transferPairs.isEmpty) return this;
    final byId = {for (final row in rows) row.id: row};
    final valid = <String, String>{};
    for (final pair in transferPairs.entries) {
      final debit = byId[pair.key];
      final credit = byId[pair.value];
      if (debit != null &&
          credit != null &&
          debit.type == TransactionType.expense &&
          credit.type == TransactionType.income &&
          debit.amount == credit.amount &&
          debit.fromWallet != null &&
          credit.toWallet != null &&
          debit.fromWallet != credit.toWallet &&
          debit.time.difference(credit.time).abs() <=
              TransferPairingUseCase.pairingWindow) {
        valid[pair.key] = pair.value;
      }
    }
    return copyWith(transferPairs: valid);
  }

  CycleCashFlow flowFor(Transaction transaction) {
    if (transferPairs.containsKey(transaction.id) ||
        transferPairs.containsValue(transaction.id)) {
      return CycleCashFlow.internal;
    }
    final manual = cashFlowOverrides[transaction.id];
    if (manual != null) return manual;
    final from = transaction.fromWallet;
    final to = transaction.toWallet;
    if ((from != null && from.isNotEmpty && to != null && to.isNotEmpty) ||
        (transaction.bank.toLowerCase().contains('jago') &&
            JagoNotificationHelper.isPocketMovement(transaction.rawText))) {
      return CycleCashFlow.internal;
    }
    if (transaction.type == TransactionType.transfer ||
        transaction.category == TransactionCategory.transfer ||
        transaction.category == TransactionCategory.topup) {
      return CycleCashFlow.review;
    }
    return transaction.type == TransactionType.income
        ? CycleCashFlow.income
        : CycleCashFlow.expense;
  }

  List<Transaction> transactionsIn(
    PaydayPeriod period,
    Iterable<Transaction> rows,
  ) =>
      rows
          .where(
            (row) =>
                !row.time.isBefore(period.start) &&
                row.time.isBefore(period.end),
          )
          .toList()
        ..sort((a, b) => b.time.compareTo(a.time));

  int totalOf(Iterable<Transaction> periodRows, CycleCashFlow flow) =>
      periodRows
          .where((row) => flowFor(row) == flow)
          .fold(0, (total, row) => total + row.amount);
}

enum CycleLimitStatus { normal, near, exceeded }

CycleLimitStatus cycleLimitStatus(int expense, int limit) {
  if (limit <= 0) return CycleLimitStatus.normal;
  if (expense > limit) return CycleLimitStatus.exceeded;
  return expense >= limit - limit ~/ 5
      ? CycleLimitStatus.near
      : CycleLimitStatus.normal;
}
