import 'package:auto_finance/data/local/database/app_database.dart';
import 'package:auto_finance/features/analytics/data/dao/monthly_budget_dao.dart';
import 'package:auto_finance/features/analytics/presentation/widgets/monthly_budget_section.dart';
import 'package:auto_finance/features/transaction/application/providers/transaction_provider.dart';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

void main() {
  testWidgets('editing a budget saves and closes without a controller error', (
    tester,
  ) async {
    await initializeDateFormatting('id');
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    final dao = MonthlyBudgetDao(db);
    await dao.save(category: 'food', monthlyLimit: 100000);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [dbProvider.overrideWithValue(db)],
        child: MaterialApp(
          home: Scaffold(
            body: MonthlyBudgetSection(
              month: DateTime(2026, 11),
              transactions: [],
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Kelola anggaran'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Ubah batas'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField), '175000');
    await tester.tap(find.text('Sertakan di anggaran mingguan'));
    await tester.tap(find.widgetWithText(FilledButton, 'Simpan'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    final saved = (await dao.getAll()).single;
    expect(saved.monthlyLimit, 175000);
    expect(saved.includeInWeeklyBudget, isTrue);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 1));
  });
}
