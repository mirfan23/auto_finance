import 'package:auto_finance/features/transaction/presentation/widgets/transaction_item.dart';
import 'package:auto_finance/features/analytics/application/recurring_bill_provider.dart';
import 'package:auto_finance/features/dashboard/application/providers/dashboard_provider.dart';
import 'package:auto_finance/features/dashboard/presentation/pages/dashboard_page.dart';
import 'package:auto_finance/features/transaction/application/providers/transaction_provider.dart';
import 'package:auto_finance/features/transaction/domain/entities/transaction.dart';
import 'package:auto_finance/features/transaction/domain/entities/transaction_categories.dart';
import 'package:auto_finance/features/transaction/domain/entities/transaction_type.dart';
import 'package:auto_finance/features/wallet/application/providers/wallet_provider.dart';
import 'package:auto_finance/features/wallet/domain/entities/wallet.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets(
    'Beranda totals exclude internal transfers and show no invented spend limit',
    (tester) async {
      SharedPreferences.setMockInitialValues({'hide_money_values': true});
      await initializeDateFormatting('id');
      final now = DateTime.now();
      final expense = Transaction(
        id: 'test-expense',
        bank: 'BCA',
        fromWallet: 'bca',
        amount: 23456,
        type: TransactionType.expense,
        category: TransactionCategory.food,
        rawText: 'Belanja',
        time: now,
      );
      final transfer = expense.copyWith(
        id: 'test-transfer',
        toWallet: 'jago',
        type: TransactionType.transfer,
        amount: 90000,
        category: TransactionCategory.transfer,
      );
      final income = expense.copyWith(
        id: 'test-income',
        fromWallet: null,
        toWallet: 'bca',
        type: TransactionType.income,
        amount: 70000,
        category: TransactionCategory.salary,
      );
      final container = ProviderContainer(
        overrides: [
          transactionStreamProvider.overrideWith(
            (ref) => Stream.value([expense, transfer, income]),
          ),
          walletStreamProvider.overrideWith(
            (ref) => Stream.value(const [
              Wallet(id: 'bca', name: 'BCA', bank: 'BCA', balance: 100000),
              Wallet(id: 'jago', name: 'Jago', bank: 'Jago', balance: 30000),
              Wallet(
                id: 'old',
                name: 'Lama',
                bank: 'BCA',
                balance: 5000,
                active: false,
              ),
            ]),
          ),
          confirmedBillsProvider.overrideWith((ref) => Stream.value([])),
        ],
      );
      addTearDown(container.dispose);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(home: DashboardPage()),
        ),
      );
      await tester.pumpAndSettle();

      final summary = container.read(dashboardProvider).requireValue;
      expect(summary.totalBalance, 130000);
      expect(summary.totalIncome, 70000);
      expect(summary.totalExpense, 23456);
      expect(find.text('Ringkasan keuangan'), findsOneWidget);
      final homeScroll = find.byType(Scrollable).first;
      await tester.scrollUntilVisible(
        find.text('Estimasi belanja tambahan sampai gajian'),
        300,
        scrollable: homeScroll,
      );
      expect(find.textContaining('minimal 14 hari'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('Transaksi terbaru'),
        300,
        scrollable: homeScroll,
      );
      expect(
        tester
            .widget<TransactionItem>(find.byType(TransactionItem).first)
            .showAmount,
        false,
      );
      expect(find.textContaining('23.456'), findsNothing);
    },
  );
}
