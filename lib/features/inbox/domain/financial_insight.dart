import 'dart:math' as math;

import 'package:auto_finance/features/analytics/data/recurring_bill_dao.dart';
import 'package:auto_finance/features/analytics/domain/cycle_transfer_candidate.dart';
import 'package:auto_finance/features/analytics/domain/payday_cycle.dart';
import 'package:auto_finance/features/transaction/domain/entities/transaction.dart';

enum InsightKind {
  overBudget,
  nearBudget,
  bills,
  smallSpending,
  spendingSpike,
  unusualTransaction,
}

typedef FinancialInsight = ({
  String id,
  InsightKind kind,
  DateTime expiresAt,
  int amount,
  int reference,
  String? transactionId,
});

const smallSpendingThreshold = 30000;

List<FinancialInsight> financialInsights({
  required DateTime now,
  required PaydaySettings settings,
  required List<Transaction> transactions,
  required List<ConfirmedBill> bills,
}) {
  final period = settings.currentPeriod(now);
  final recorded = transactions.where((row) => !row.time.isAfter(now)).toList();
  List<Transaction> expensesIn(PaydayPeriod range) {
    final projection = projectCycleTransfers(recorded, settings, period: range);
    return projection.rows
        .where(
          (row) =>
              row.amount > 0 &&
              projection.settings.flowFor(row) == CycleCashFlow.expense,
        )
        .toList();
  }

  final expenses = expensesIn(period);
  final spent = expenses.fold(0, (total, row) => total + row.amount);
  final budget = cycleLimitStatus(spent, settings.limit);
  final small = expenses
      .where((row) => row.amount > 0 && row.amount < smallSpendingThreshold)
      .toList();
  final weekStart = DateTime(now.year, now.month, now.day - now.weekday + 1);
  final due = bills.where((bill) => isDueThisWeek(bill.nextDue, now)).toList();
  final cycleKey = period.start.toIso8601String();
  final budgetInsight = (
    id: '${budget.name}:$cycleKey',
    kind: budget == CycleLimitStatus.exceeded
        ? InsightKind.overBudget
        : InsightKind.nearBudget,
    expiresAt: period.end,
    amount: spent,
    reference: settings.limit,
    transactionId: null,
  );
  final previous = settings.periodForMonth(
    DateTime(period.month.year, period.month.month - 1),
  );
  final previousExpenses = expensesIn(previous);
  final comparable = Duration(
    milliseconds: math.min(
      now.difference(period.start).inMilliseconds,
      previous.end.difference(previous.start).inMilliseconds,
    ),
  );
  final currentWindow = expenses.where(
    (row) => row.time.isBefore(period.start.add(comparable)),
  );
  final previousWindow = previousExpenses.where(
    (row) => row.time.isBefore(previous.start.add(comparable)),
  );
  final currentTotal = currentWindow.fold(
    0,
    (total, row) => total + row.amount,
  );
  final previousTotal = previousWindow.fold(
    0,
    (total, row) => total + row.amount,
  );
  final spike =
      comparable.inDays >= 3 &&
      currentWindow.length >= 3 &&
      previousWindow.length >= 3 &&
      currentTotal >= previousTotal * 1.5 &&
      currentTotal - previousTotal >= 50000;

  final earliest = DateTime(now.year, now.month, now.day - 90);
  final historical = [
    ...expenses,
    ...previousExpenses,
    for (var offset = 2; offset <= 4; offset++)
      ...expensesIn(
        settings.periodForMonth(
          DateTime(period.month.year, period.month.month - offset),
        ),
      ),
  ];
  final unusual = <FinancialInsight>[];
  for (final row in expenses) {
    final expires = DateTime(row.time.year, row.time.month, row.time.day + 7);
    if (!now.isBefore(expires)) continue;
    final amounts =
        historical
            .where(
              (other) =>
                  other.category == row.category &&
                  other.time.isBefore(row.time) &&
                  !other.time.isBefore(earliest),
            )
            .map((other) => other.amount)
            .toList()
          ..sort();
    if (amounts.length < 5) continue;
    final middle = amounts.length ~/ 2;
    final median = amounts.length.isOdd
        ? amounts[middle]
        : (amounts[middle - 1] + amounts[middle]) ~/ 2;
    if (row.amount < median * 3 || row.amount - median < 50000) continue;
    unusual.add((
      id: 'unusual:${row.id}',
      kind: InsightKind.unusualTransaction,
      expiresAt: expires,
      amount: row.amount,
      reference: median,
      transactionId: row.id,
    ));
  }
  unusual.sort((a, b) {
    final priority = (b.amount - b.reference).compareTo(a.amount - a.reference);
    return priority == 0 ? a.id.compareTo(b.id) : priority;
  });
  return [
    if (budget == CycleLimitStatus.exceeded) budgetInsight,
    if (spike)
      (
        id: 'spike:$cycleKey',
        kind: InsightKind.spendingSpike,
        expiresAt: period.end,
        amount: currentTotal,
        reference: previousTotal,
        transactionId: null,
      ),
    ...unusual,
    if (due.isNotEmpty)
      (
        id: 'bills:${weekStart.toIso8601String()}',
        kind: InsightKind.bills,
        expiresAt: DateTime(weekStart.year, weekStart.month, weekStart.day + 7),
        amount: due.fold(0, (total, bill) => total + bill.bill.estimate),
        reference: due.length,
        transactionId: null,
      ),
    if (budget == CycleLimitStatus.near) budgetInsight,
    if (small.length >= 3)
      (
        id: 'small:$cycleKey',
        kind: InsightKind.smallSpending,
        expiresAt: period.end,
        amount: small.fold(0, (total, row) => total + row.amount),
        reference: small.length,
        transactionId: null,
      ),
  ];
}
