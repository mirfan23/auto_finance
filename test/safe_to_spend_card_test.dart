import 'package:auto_finance/features/dashboard/application/providers/safe_to_spend_provider.dart';
import 'package:auto_finance/features/dashboard/domain/safe_to_spend.dart';
import 'package:auto_finance/features/dashboard/presentation/widgets/safe_to_spend_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('zero estimate shows the shortfall before details are opened', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    await initializeDateFormatting('id');
    final forecast = SafeToSpend(
      payday: DateTime(2026, 11, 25),
      daysLeft: 1,
      recordedBalance: 262411,
      walletNames: ['Jago', 'Tabungan'],
      dailySpending: 265617,
      historyDays: 28,
      bills: [],
      hasConfirmedBills: false,
      cycleBudgetRemaining: null,
      gap: null,
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [safeToSpendProvider.overrideWithValue(AsyncData(forecast))],
        child: const MaterialApp(home: Scaffold(body: SafeToSpendCard())),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Rp0'), findsOneWidget);
    expect(find.textContaining('25 Nov 2026'), findsOneWidget);
    expect(
      find.text(
        'Saldo diperkirakan kurang Rp3.206 untuk menutup cadangan sampai gajian.',
      ),
      findsOneWidget,
    );
    expect(
      find.text('Belum ada tagihan berulang yang dikonfirmasi.'),
      findsOneWidget,
    );
    await tester.tap(find.text(SafeToSpendCard.title));
    await tester.pumpAndSettle();
    expect(
      find.text('Dompet aktif yang dihitung · Jago, Tabungan'),
      findsOneWidget,
    );
    expect(find.text('Rp262.411'), findsOneWidget);
    expect(find.text('Rp265.617'), findsWidgets);
  });
}
