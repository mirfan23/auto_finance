import 'package:auto_finance/features/analytics/domain/recurring_payments.dart';
import 'package:auto_finance/features/transaction/domain/entities/transaction.dart';
import 'package:auto_finance/features/transaction/domain/entities/transaction_categories.dart';
import 'package:auto_finance/features/transaction/domain/entities/transaction_type.dart';
import 'package:flutter_test/flutter_test.dart';

Transaction payment(DateTime date, int amount, {String wallet = 'jago'}) =>
    Transaction(
      id: '${date.toIso8601String()}-$wallet-$amount',
      bank: 'Jago',
      fromWallet: wallet,
      amount: amount,
      type: TransactionType.expense,
      category: TransactionCategory.bills,
      rawText: 'Langganan internet (input manual)',
      time: date,
    );

void main() {
  test('estimates monthly dates at month end and uses the median amount', () {
    final result = findRecurringPayments([
      payment(DateTime(2026, 1, 31), 100000),
      payment(DateTime(2026, 2, 28), 110000),
      payment(DateTime(2026, 3, 31), 150000),
    ], DateTime(2026, 4, 3)).single;
    expect(result.nextDate, DateTime(2026, 4, 30));
    expect(result.estimate, 110000);
    expect(result.monthly, isTrue);
  });

  test('requires three distinct dates from the same wallet', () {
    final result = findRecurringPayments([
      payment(DateTime(2026, 10, 1), 10000),
      payment(DateTime(2026, 10, 8), 10000),
      payment(DateTime(2026, 10, 8), 12000),
      payment(DateTime(2026, 10, 15), 10000, wallet: 'other'),
    ], DateTime(2026, 10, 18));
    expect(result, isEmpty);
  });

  test('shows a weekly pattern and drops it after a missed cycle', () {
    final payments = [
      payment(DateTime(2026, 10, 1), 10000),
      payment(DateTime(2026, 10, 8), 10000),
      payment(DateTime(2026, 10, 15), 10000),
    ];
    expect(
      findRecurringPayments(payments, DateTime(2026, 10, 18)).single.nextDate,
      DateTime(2026, 10, 22),
    );
    expect(findRecurringPayments(payments, DateTime(2026, 10, 30)), isEmpty);
  });
}
