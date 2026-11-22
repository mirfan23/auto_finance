import 'package:auto_finance/features/analytics/presentation/pages/analytics_page.dart';
import 'package:auto_finance/features/transaction/application/providers/transaction_provider.dart';
import 'package:auto_finance/features/wallet/application/providers/wallet_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:shared_preferences/shared_preferences.dart';

Widget _analytics({bool openPayday = false}) => ProviderScope(
  overrides: [
    transactionStreamProvider.overrideWith((ref) => Stream.value([])),
    walletStreamProvider.overrideWith((ref) => Stream.value([])),
  ],
  child: MaterialApp(home: AnalyticsPage(openPayday: openPayday)),
);

void main() {
  testWidgets('Analitik starts with Arus kas and restores the last tab', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(_analytics());
    await tester.pumpAndSettle();
    TabController controller() =>
        tester.widget<TabBar>(find.byType(TabBar)).controller!;
    expect(controller().index, 0);
    await tester.tap(
      find.descendant(
        of: find.byType(TabBar),
        matching: find.text('Pemasukan'),
      ),
    );
    await tester.pumpAndSettle();
    expect(controller().index, 2);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpWidget(_analytics());
    await tester.pumpAndSettle();
    expect(controller().index, 2);
  });

  testWidgets('The payday shortcut opens Siklus Gajian', (tester) async {
    SharedPreferences.setMockInitialValues({'analytics_last_tab': 'expense'});
    await initializeDateFormatting('id');
    await tester.pumpWidget(_analytics(openPayday: true));
    await tester.pumpAndSettle();

    final tabs = tester.widget<TabBar>(find.byType(TabBar));
    expect((tabs.tabs[tabs.controller!.index] as Tab).text, 'Siklus Gajian');
  });
}
