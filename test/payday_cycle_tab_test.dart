import 'package:auto_finance/features/wallet/application/providers/wallet_provider.dart';
import 'package:auto_finance/features/analytics/presentation/widgets/payday_cycle_tab.dart';
import 'package:auto_finance/features/transaction/domain/entities/transaction.dart';
import 'package:auto_finance/features/transaction/domain/entities/transaction_categories.dart';
import 'package:auto_finance/features/transaction/domain/entities/transaction_type.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('shows the amount over the saved spending limit', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await initializeDateFormatting('id');
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          walletStreamProvider.overrideWith((ref) => Stream.value([])),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: PaydayCycleTab(
              transactions: [
                Transaction(
                  id: 'expense',
                  bank: 'Jago',
                  fromWallet: 'jago',
                  amount: 50000,
                  type: TransactionType.expense,
                  category: TransactionCategory.food,
                  rawText: 'Belanja',
                  time: DateTime.now(),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Rincian pemasukan, pengeluaran, dan transfer'));
    await tester.pumpAndSettle();
    expect(find.text('Tanggal'), findsOneWidget);
    expect(find.text('Pemasukan'), findsOneWidget);
    expect(find.text('Pengeluaran'), findsOneWidget);
    expect(find.text('Transfer'), findsOneWidget);
    expect(find.textContaining('Dari '), findsOneWidget);
    await tester.tap(find.text('Atur'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField).at(1), '40000');
    await tester.tap(find.text('Simpan'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Melebihi batas'), findsOneWidget);
    expect(find.textContaining('125% terpakai'), findsOneWidget);
    final prefs = await SharedPreferences.getInstance();
    expect(
      prefs.getString('payday_cycle_settings_v1'),
      contains('"limit":40000'),
    );
  });
  testWidgets(
    'small purchases use the active cycle and exclude transfers and the threshold',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      await initializeDateFormatting('id');
      final now = DateTime.now();
      final expense = Transaction(
        id: 'small',
        bank: 'Jago',
        fromWallet: 'jago',
        amount: 20000,
        type: TransactionType.expense,
        category: TransactionCategory.food,
        rawText: 'Belanja',
        time: now,
      );
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            home: Scaffold(
              body: PaydayCycleTab(
                transactions: [
                  expense,
                  expense.copyWith(id: 'threshold', amount: 30000),
                  expense.copyWith(
                    id: 'transfer',
                    amount: 10000,
                    toWallet: 'other',
                    type: TransactionType.transfer,
                  ),
                  expense.copyWith(
                    id: 'old',
                    amount: 2000,
                    time: DateTime(now.year, now.month - 2, 1),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final card = find.widgetWithText(ListTile, 'Belanja kecil yang menumpuk');
      expect(card, findsOneWidget);
      expect(
        find.descendant(
          of: card,
          matching: find.textContaining('20.000 · 1 transaksi'),
        ),
        findsOneWidget,
      );
      await tester.tap(card);
      await tester.pumpAndSettle();
      expect(find.textContaining('1 transaksi di bawah'), findsOneWidget);
    },
  );
}
