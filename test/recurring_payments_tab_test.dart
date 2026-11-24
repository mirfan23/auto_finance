import 'package:auto_finance/data/local/database/app_database.dart';
import 'package:auto_finance/features/analytics/presentation/widgets/recurring_payments_tab.dart';
import 'package:auto_finance/features/transaction/application/providers/transaction_provider.dart';
import 'package:auto_finance/features/transaction/domain/entities/transaction.dart';
import 'package:auto_finance/features/transaction/domain/entities/transaction_categories.dart';
import 'package:auto_finance/features/transaction/domain/entities/transaction_type.dart';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:intl/intl.dart';

void main() {
  testWidgets('unconfirmed candidate moves to the confirmed week after saving', (
    tester,
  ) async {
    await initializeDateFormatting('id');
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [dbProvider.overrideWithValue(db)],
        child: MaterialApp(
          home: Scaffold(
            body: RecurringPaymentsTab(
              wallets: [],
              transactions: [
                for (var i = 1; i <= 3; i++)
                  Transaction(
                    id: 'internet-$i',
                    bank: 'Jago',
                    amount: 89000,
                    type: TransactionType.expense,
                    category: TransactionCategory.bills,
                    rawText: 'Internet (input manual)',
                    time: DateTime(today.year, today.month, today.day - i * 7),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(
      find.text('Belum ada tagihan terkonfirmasi yang jatuh tempo minggu ini.'),
      findsOneWidget,
    );
    expect(find.textContaining('Belum dikonfirmasi'), findsOneWidget);
    expect(
      find.textContaining(
        'Perkiraan ${DateFormat('d MMM yyyy', 'id').format(today)} · Rp89.000',
      ),
      findsOneWidget,
    );
    await tester.tap(find.text('Konfirmasi'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Konfirmasi'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Belum dikonfirmasi'), findsNothing);
    expect(find.textContaining('Terkonfirmasi · Mingguan'), findsOneWidget);
    expect(
      find.text('Belum ada tagihan terkonfirmasi yang jatuh tempo minggu ini.'),
      findsNothing,
    );
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 1));
  });
}
