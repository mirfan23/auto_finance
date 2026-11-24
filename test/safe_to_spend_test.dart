import 'package:auto_finance/data/local/database/app_database.dart';
import 'package:auto_finance/features/analytics/data/recurring_bill_dao.dart';
import 'package:auto_finance/features/analytics/domain/payday_cycle.dart';
import 'package:auto_finance/features/dashboard/domain/safe_to_spend.dart';
import 'package:auto_finance/features/transaction/domain/entities/transaction.dart';
import 'package:auto_finance/features/transaction/domain/entities/transaction_categories.dart';
import 'package:auto_finance/features/transaction/domain/entities/transaction_type.dart';
import 'package:auto_finance/features/wallet/domain/entities/wallet.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final now = DateTime(2026, 11, 18, 15);
  final history = [
    for (var index = 0; index < 14; index++)
      Transaction(
        id: 'expense-$index',
        bank: 'Jago',
        fromWallet: 'jago',
        amount: 20000,
        type: TransactionType.expense,
        category: TransactionCategory.food,
        rawText: 'Belanja',
        time: DateTime(2026, 11, 4 + index),
      ),
  ];
  final bills = [
    ConfirmedBill(
      RecurringBill(
        id: 'a',
        name: 'Tagihan A',
        monthly: false,
        firstDue: DateTime(2026, 11, 3),
        estimate: 50000,
      ),
      {
        DateTime(2026, 11, 3): history.first.id,
        DateTime(2026, 11, 17): history.last.id,
      },
    ),
    ConfirmedBill(
      RecurringBill(
        id: 'b',
        name: 'Tanggal gajian',
        monthly: true,
        firstDue: DateTime(2026, 11, 25),
        estimate: 90000,
      ),
      {},
    ),
  ];
  const wallets = [
    Wallet(id: 'jago', name: 'Jago', bank: 'Jago', balance: 500000),
    Wallet(
      id: 'old',
      name: 'Lama',
      bank: 'Jago',
      balance: 900000,
      active: false,
    ),
  ];
  SafeToSpend run({
    List<Wallet> accounts = wallets,
    List<Transaction>? activity,
    int limit = 0,
    bool withBills = true,
  }) => forecastSafeToSpend(
    now: now,
    wallets: accounts,
    transactions: activity ?? history,
    confirmedBills: withBills ? bills : [],
    settings: PaydaySettings(limit: limit),
  );

  test(
    'reserves overdue and upcoming unpaid bills and removes paid bills from baseline',
    () {
      final forecast = run(
        activity: [
          ...history,
          history.last.copyWith(
            id: 'internal',
            type: TransactionType.transfer,
            category: TransactionCategory.transfer,
            amount: 600000,
            toWallet: 'other',
          ),
          history.last.copyWith(
            id: 'future',
            time: DateTime(2026, 11, 19),
            amount: 900000,
          ),
        ],
      );
      expect(forecast.payday, DateTime(2026, 11, 25));
      expect(forecast.daysLeft, 7);
      expect(forecast.historyDays, 14);
      expect(forecast.recordedBalance, 500000);
      expect(forecast.bills.map((bill) => bill.due), [
        DateTime(2026, 11, 10),
        DateTime(2026, 11, 24),
      ]);
      expect(forecast.billReserve, 100000);
      expect(forecast.dailySpending, 17143);
      expect(forecast.safeAmount, 279999);
    },
  );

  test(
    'respects budget and floors the safe amount without hiding forecast shortfall',
    () {
      expect(run(limit: 550000).safeAmount, 49999);
      final short = run(accounts: [wallets.first.copyWith(balance: 80000)]);
      expect(short.safeAmount, 0);
      expect(short.forecastBalance, -140001);
    },
  );

  test('withholds an amount on thin history or no active wallet', () {
    expect(
      run(activity: history.take(3).toList()).gap,
      ForecastGap.insufficientHistory,
    );
    expect(run(activity: []).safeAmount, isNull);
    expect(run(accounts: [wallets.last]).gap, ForecastGap.noActiveWallet);
  });

  test('allows a partial estimate when no bills are confirmed', () {
    final forecast = run(withBills: false);
    expect(forecast.hasConfirmedBills, isFalse);
    expect(forecast.billReserve, 0);
    expect(forecast.safeAmount, 360000);
  });

  test(
    'monthly overdue dates preserve the original day after a short month',
    () {
      final bill = ConfirmedBill(
        RecurringBill(
          id: 'month',
          name: 'Bulanan',
          monthly: true,
          firstDue: DateTime(2026, 1, 31),
          estimate: 100,
        ),
        {DateTime(2026, 2, 28): 'paid'},
      );
      expect(bill.unpaidDatesBefore(DateTime(2026, 4, 30)), [
        DateTime(2026, 1, 31),
        DateTime(2026, 3, 31),
      ]);
    },
  );
}
