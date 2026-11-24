import 'dart:math' as math;

import 'package:auto_finance/features/analytics/data/recurring_bill_dao.dart';
import 'package:auto_finance/features/analytics/domain/cycle_transfer_candidate.dart';
import 'package:auto_finance/features/analytics/domain/payday_cycle.dart';
import 'package:auto_finance/features/transaction/domain/entities/transaction.dart';
import 'package:auto_finance/features/wallet/domain/entities/wallet.dart';

enum ForecastGap { noActiveWallet, insufficientHistory, invalidBillEstimate }

typedef ScheduledBillReserve = ({String name, DateTime due, int amount});

class SafeToSpend {
  const SafeToSpend({
    required this.payday,
    required this.daysLeft,
    required this.recordedBalance,
    required this.walletNames,
    required this.dailySpending,
    required this.historyDays,
    required this.bills,
    required this.hasConfirmedBills,
    required this.cycleBudgetRemaining,
    required this.gap,
  });

  final DateTime payday;
  final int daysLeft;
  final int recordedBalance;
  final List<String> walletNames;
  final int dailySpending;
  final int historyDays;
  final List<ScheduledBillReserve> bills;
  final bool hasConfirmedBills;
  final int? cycleBudgetRemaining;
  final ForecastGap? gap;

  int get billReserve => bills.fold(0, (sum, bill) => sum + bill.amount);
  int get spendingReserve => dailySpending * daysLeft;
  int get forecastBalance => recordedBalance - billReserve - spendingReserve;
  int? get safeAmount {
    if (gap != null) return null;
    final budget = cycleBudgetRemaining;
    final available = budget == null
        ? forecastBalance
        : math.min(forecastBalance, budget - billReserve - spendingReserve);
    return math.max(0, available);
  }
}

DateTime _date(DateTime day) => DateTime(day.year, day.month, day.day);

int _daysBetween(DateTime from, DateTime to) => DateTime.utc(
  to.year,
  to.month,
  to.day,
).difference(DateTime.utc(from.year, from.month, from.day)).inDays;

SafeToSpend forecastSafeToSpend({
  required DateTime now,
  required List<Wallet> wallets,
  required List<Transaction> transactions,
  required List<ConfirmedBill> confirmedBills,
  required PaydaySettings settings,
}) {
  final today = _date(now);
  final cycle = settings.currentPeriod(now);
  final payday = _date(cycle.end);
  final daysLeft = math.max(0, _daysBetween(today, payday));

  final active = wallets.where((wallet) => wallet.active).toList();
  final recordedBalance = active.fold(0, (sum, wallet) => sum + wallet.balance);
  final posted = transactions.where((row) => !row.time.isAfter(now)).toList();
  final paidTransactions = {
    for (final bill in confirmedBills) ...bill.paid.values,
  };
  final windowStart = DateTime(today.year, today.month, today.day - 28);
  final history = projectCycleTransfers(
    posted,
    settings,
    period: (month: cycle.month, start: windowStart, end: today),
  );
  final completedDays = history.rows;
  final firstRecorded = completedDays.lastOrNull?.time;
  final historyDays = firstRecorded == null
      ? 0
      : _daysBetween(firstRecorded, today);
  final regularExpenses = completedDays.where(
    (row) =>
        !paidTransactions.contains(row.id) &&
        history.settings.flowFor(row) == CycleCashFlow.expense,
  );
  final spent = regularExpenses.fold(0, (sum, row) => sum + row.amount);
  final spendingDays = regularExpenses
      .map((row) => _date(row.time))
      .toSet()
      .length;
  final dailySpending = historyDays == 0
      ? 0
      : (spent + historyDays - 1) ~/ historyDays;

  final dueBills = <ScheduledBillReserve>[
    for (final bill in confirmedBills)
      for (final due in bill.unpaidDatesBefore(payday))
        (
          name: bill.bill.name,
          due: due,
          amount: math.max(0, bill.bill.estimate),
        ),
  ]..sort((a, b) => a.due.compareTo(b.due));

  final projectedCycle = projectCycleTransfers(posted, settings, period: cycle);
  final cycleSpent = projectedCycle.settings.totalOf(
    projectedCycle.rows,
    CycleCashFlow.expense,
  );
  return SafeToSpend(
    payday: payday,
    daysLeft: daysLeft,
    recordedBalance: recordedBalance,
    walletNames: active.map((wallet) => wallet.name).toList(growable: false),
    dailySpending: dailySpending,
    historyDays: historyDays,
    bills: dueBills,
    hasConfirmedBills: confirmedBills.isNotEmpty,
    cycleBudgetRemaining: settings.limit > 0
        ? settings.limit - cycleSpent
        : null,
    gap: active.isEmpty
        ? ForecastGap.noActiveWallet
        : confirmedBills.any(
            (bill) => bill.bill.estimate <= 0 && bill.nextDue.isBefore(payday),
          )
        ? ForecastGap.invalidBillEstimate
        : historyDays < 14 || spendingDays < 7
        ? ForecastGap.insufficientHistory
        : null,
  );
}
