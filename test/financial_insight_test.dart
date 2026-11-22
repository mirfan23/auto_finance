import 'package:auto_finance/features/inbox/application/financial_insight_store.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:auto_finance/features/analytics/domain/payday_cycle.dart';
import 'package:auto_finance/features/inbox/domain/financial_insight.dart';
import 'package:auto_finance/features/transaction/domain/entities/transaction.dart';
import 'package:auto_finance/features/transaction/domain/entities/transaction_categories.dart';
import 'package:auto_finance/features/transaction/domain/entities/transaction_type.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final now = DateTime(2026, 11, 22, 12);
  Transaction expense(int number, int amount) => Transaction(
    id: 'expense-$number',
    bank: 'BCA',
    fromWallet: 'bca',
    amount: amount,
    type: TransactionType.expense,
    category: TransactionCategory.food,
    rawText: 'Belanja $number',
    time: now.subtract(Duration(hours: number)),
  );

  test('uses real expenses for both cycle budget and small spending', () {
    final rows = financialInsights(
      now: now,
      settings: const PaydaySettings(limit: 25000),
      transactions: [
        expense(1, 5000),
        expense(2, 10000),
        expense(3, 12000),
        expense(
          4,
          20000,
        ).copyWith(type: TransactionType.transfer, toWallet: 'jago'),
        expense(5, 20000).copyWith(time: now.add(const Duration(days: 1))),
        expense(6, 20000).copyWith(time: DateTime(2026, 10, 24)),
      ],
      bills: [],
    );
    expect(rows.map((row) => row.kind), [
      InsightKind.overBudget,
      InsightKind.smallSpending,
    ]);
    expect(rows.first.amount, 27000);
    expect(rows.last.amount, 27000);
    expect(rows.last.reference, 3);
    expect(rows.last.expiresAt, DateTime(2026, 11, 25));
  });

  test('crossing the budget threshold creates a different occurrence', () {
    List<FinancialInsight> evaluate(int amount) => financialInsights(
      now: now,
      settings: const PaydaySettings(limit: 100000),
      transactions: [expense(1, amount)],
      bills: [],
    );
    expect(evaluate(79000), isEmpty);
    expect(evaluate(80000).single.kind, InsightKind.nearBudget);
    expect(evaluate(100001).single.kind, InsightKind.overBudget);
    expect(evaluate(80000).single.id, isNot(evaluate(100001).single.id));
  });
  test(
    'compares identical elapsed windows and uses earlier category history',
    () {
      final start = DateTime(2026, 10, 25);
      final prior = DateTime(2026, 9, 25);
      final transactions = [
        for (var n = 1; n <= 5; n++)
          expense(n, 10000).copyWith(time: prior.add(Duration(days: n))),
        expense(6, 500000).copyWith(time: DateTime(2026, 10, 24)),
        expense(7, 10000).copyWith(time: start.add(const Duration(days: 1))),
        expense(8, 10000).copyWith(time: start.add(const Duration(days: 2))),
        expense(
          9,
          100000,
        ).copyWith(time: now.subtract(const Duration(days: 1))),
      ];
      final insights = financialInsights(
        now: now,
        settings: const PaydaySettings(),
        transactions: transactions,
        bills: [],
      );
      final spike = insights.singleWhere(
        (row) => row.kind == InsightKind.spendingSpike,
      );
      expect(spike.reference, 50000);
      expect(spike.amount, 120000);
      final unusual = insights.singleWhere(
        (row) => row.kind == InsightKind.unusualTransaction,
      );
      expect(unusual.transactionId, 'expense-9');
      expect(unusual.reference, 10000);
      final insufficient = financialInsights(
        now: now,
        settings: const PaydaySettings(),
        transactions: [transactions.last],
        bills: [],
      );
      expect(insufficient, isEmpty);
    },
  );

  test(
    'read, dismissed and expired snapshots survive store recreation',
    () async {
      SharedPreferences.setMockInitialValues({});
      final expiry = now.add(const Duration(days: 1));
      FinancialInsight item(String id) => (
        id: id,
        kind: InsightKind.bills,
        expiresAt: expiry,
        amount: 1000,
        reference: 1,
        transactionId: null,
      );
      final store = FinancialInsightStore();
      expect(
        (await store.sync([
          item('a'),
          item('b'),
          item('a'),
        ], now)).active.length,
        2,
      );
      await store.mark('a', now);
      final reopened = FinancialInsightStore();
      final read = await reopened.sync([item('a'), item('b')], now);
      expect(read.active.first.readAt, now);
      await reopened.mark('a', now, dismiss: true);
      final updated = await store.sync([item('a'), item('b')], now);
      expect(updated.active.single.insight.id, 'b');
      expect(updated.history.single.dismissedAt, now);
      final expired = await FinancialInsightStore().sync([], expiry);
      expect(expired.active, isEmpty);
      expect(
        expired.history.singleWhere((row) => row.insight.id == 'b').inactiveAt,
        expiry,
      );
    },
  );
}
