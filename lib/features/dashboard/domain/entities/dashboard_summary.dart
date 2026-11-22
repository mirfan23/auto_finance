import 'package:auto_finance/features/analytics/domain/payday_cycle.dart';
import 'package:auto_finance/features/transaction/domain/entities/transaction.dart';

class DashboardSummary {
  const DashboardSummary({
    required this.totalBalance,
    required this.totalIncome,
    required this.totalExpense,
    required this.cycleLimit,
    required this.period,
    required this.recentTransactions,
  });

  final int totalBalance;
  final int totalIncome;
  final int totalExpense;
  final int cycleLimit;
  final PaydayPeriod period;
  final List<Transaction> recentTransactions;
}
