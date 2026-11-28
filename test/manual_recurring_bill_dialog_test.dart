import 'package:auto_finance/data/local/database/app_database.dart';
import 'package:auto_finance/features/analytics/presentation/widgets/manual_recurring_bill_dialog.dart';
import 'package:auto_finance/features/transaction/application/providers/transaction_provider.dart';
import 'package:auto_finance/features/transaction/domain/entities/transaction.dart';
import 'package:auto_finance/features/transaction/domain/entities/transaction_categories.dart';
import 'package:auto_finance/features/transaction/domain/entities/transaction_type.dart';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

void main() {
  testWidgets('creates a named schedule without modifying the source expense', (
    tester,
  ) async {
    await initializeDateFormatting('id');
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    final container = ProviderContainer(
      overrides: [dbProvider.overrideWithValue(db)],
    );
    addTearDown(container.dispose);
    final now = DateTime.now();
    final trx = Transaction(
      id: 'notification_1',
      bank: 'BCA',
      fromWallet: 'bca-main',
      amount: 1700000,
      type: TransactionType.expense,
      category: TransactionCategory.transfer,
      rawText: 'You spent IDR 1,700,000.00 at Account Transfer',
      time: now,
    );
    await container.read(transactionDaoProvider).insert(trx);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) {
                return TextButton(
                  onPressed: () => showDialog<bool>(
                    context: context,
                    builder: (_) => ManualRecurringBillDialog(transaction: trx),
                  ),
                  child: const Text('Buka jadwal'),
                );
              },
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Buka jadwal'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Simpan jadwal'));
    await tester.pumpAndSettle();
    expect(find.text('Masukkan nama pembayaran.'), findsOneWidget);
    await tester.enterText(find.byType(TextFormField).first, 'Sewa kos');
    await tester.tap(find.text('Simpan jadwal'));
    await tester.pumpAndSettle();
    expect(find.text('Simpan jadwal'), findsNothing);
    final entry = (await db.select(db.recurringBills).get()).single;
    expect(entry.name, 'Sewa kos');
    expect(entry.walletId, 'bca-main');
    expect(entry.estimate, 1700000);
    expect(entry.monthly, isTrue);
    expect(await db.select(db.recurringBillPayments).get(), isEmpty);
    expect(
      (await container.read(transactionDaoProvider).getAll()).single.rawText,
      trx.rawText,
    );

    await tester.tap(find.text('Buka jadwal'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField).first, 'Sewa kos');
    await tester.tap(find.text('Simpan jadwal'));
    await tester.pumpAndSettle();
    expect(find.textContaining('sudah ada'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 1));
  });
}
