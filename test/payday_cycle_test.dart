import 'package:auto_finance/features/analytics/domain/payday_cycle.dart';
import 'package:auto_finance/features/transaction/domain/entities/transaction.dart';
import 'package:auto_finance/features/transaction/domain/entities/transaction_categories.dart';
import 'package:auto_finance/features/transaction/domain/entities/transaction_type.dart';
import 'package:flutter_test/flutter_test.dart';

Transaction entry(
  String id,
  DateTime date,
  TransactionType type,
  int amount, {
  String? from,
  String? to,
  TransactionCategory category = TransactionCategory.other,
  String text = '',
}) => Transaction(
  id: id,
  time: date,
  type: type,
  amount: amount,
  fromWallet: from,
  toWallet: to,
  category: category,
  rawText: text,
  bank: 'Jago',
);

void main() {
  test('salary and expenses stay in the same 25–24 cycle across years', () {
    const settings = PaydaySettings();
    final period = settings.currentPeriod(DateTime(2027, 1, 9));
    final rows = settings.transactionsIn(period, [
      entry(
        'salary',
        DateTime(2026, 12, 25),
        TransactionType.income,
        5000000,
        to: 'jago',
      ),
      entry(
        'purchase',
        DateTime(2027, 1, 24, 23, 59),
        TransactionType.expense,
        3000000,
        from: 'jago',
      ),
      entry(
        'next',
        DateTime(2027, 1, 25),
        TransactionType.expense,
        50000,
        from: 'jago',
      ),
    ]);
    expect(period.start, DateTime(2026, 12, 25));
    expect(period.end, DateTime(2027, 1, 25));
    expect(settings.totalOf(rows, CycleCashFlow.income), 5000000);
    expect(settings.totalOf(rows, CycleCashFlow.expense), 3000000);
  });

  test('a corrected payday changes both adjacent periods without overlap', () {
    final settings = PaydaySettings(
      startOverrides: {'2026-12': DateTime(2026, 12, 23)},
    );
    expect(
      settings.currentPeriod(DateTime(2026, 12, 22, 23)).end,
      DateTime(2026, 12, 23),
    );
    expect(
      settings.currentPeriod(DateTime(2026, 12, 23)).start,
      DateTime(2026, 12, 23),
    );
    expect(
      const PaydaySettings(payday: 31).scheduledStart(DateTime(2027, 2)),
      DateTime(2027, 2, 28),
    );
  });

  test('wallet movements and unresolved transfers do not inflate spending', () {
    final date = DateTime(2026, 11, 26);
    final rows = [
      entry(
        'pair',
        date,
        TransactionType.expense,
        1000000,
        from: 'jago',
        to: 'cash',
      ),
      entry(
        'pocket',
        date,
        TransactionType.income,
        50000,
        to: 'jago',
        text: 'Memindahkan uang dari kantong utama ke kantong tabungan',
      ),
      entry(
        'topup',
        date,
        TransactionType.income,
        100000,
        to: 'shopee',
        category: TransactionCategory.topup,
      ),
      entry('external', date, TransactionType.transfer, 200000, from: 'jago'),
      entry('food', date, TransactionType.expense, 25000, from: 'jago'),
    ];
    const settings = PaydaySettings(
      cashFlowOverrides: {'external': CycleCashFlow.expense},
    );
    expect(settings.totalOf(rows, CycleCashFlow.internal), 1050000);
    expect(settings.totalOf(rows, CycleCashFlow.review), 100000);
    expect(settings.totalOf(rows, CycleCashFlow.expense), 225000);
    expect(settings.totalOf(rows, CycleCashFlow.income), 0);
  });

  test('limit uses 80 percent threshold and distinguishes exceeded', () {
    expect(cycleLimitStatus(2399999, 3000000), CycleLimitStatus.normal);
    expect(cycleLimitStatus(2400000, 3000000), CycleLimitStatus.near);
    expect(cycleLimitStatus(3000000, 3000000), CycleLimitStatus.near);
    expect(cycleLimitStatus(3000001, 3000000), CycleLimitStatus.exceeded);
    expect(cycleLimitStatus(3000001, 0), CycleLimitStatus.normal);
  });
}
