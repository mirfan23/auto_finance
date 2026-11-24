import 'package:auto_finance/features/analytics/presentation/pages/analytics_page.dart';
import 'package:auto_finance/features/transaction/application/providers/transaction_provider.dart';
import 'package:auto_finance/features/wallet/application/providers/wallet_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:shared_preferences/shared_preferences.dart';

Widget _analytics({bool openPayday = false, bool active = true}) =>
    ProviderScope(
      overrides: [
        transactionStreamProvider.overrideWith((ref) => Stream.value([])),
        walletStreamProvider.overrideWith((ref) => Stream.value([])),
      ],
      child: MaterialApp(
        home: AnalyticsPage(openPayday: openPayday, active: active),
      ),
    );

void main() {
  testWidgets('Aset shows current balance date and restores the past month', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    await initializeDateFormatting('id');
    await tester.pumpWidget(_analytics());
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Bulan sebelumnya'));
    await tester.pumpAndSettle();
    final monthLabel = tester
        .widget<Text>(
          find.byWidgetPredicate(
            (widget) =>
                widget is Text &&
                RegExp(r'^[A-Z][a-z]+ [0-9]{4}$').hasMatch(widget.data ?? ''),
          ),
        )
        .data!;
    final controller = tester.widget<TabBar>(find.byType(TabBar)).controller!;
    controller.animateTo(5);
    await tester.pumpAndSettle();
    expect(find.text('Saldo dompet saat ini'), findsOneWidget);
    expect(find.textContaining('Saldo tercatat per'), findsOneWidget);
    expect(find.byTooltip('Bulan sebelumnya'), findsNothing);
    controller.animateTo(0);
    await tester.pumpAndSettle();
    expect(find.text(monthLabel), findsOneWidget);
  });

  testWidgets('Analitik starts with Arus kas regardless of the previous tab', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({
      'analytics_last_tab': 'payday',
      'analytics_last_tab_payday_first': 'payday',
    });
    await initializeDateFormatting('id');
    await tester.pumpWidget(_analytics());
    await tester.pumpAndSettle();
    TabController controller() =>
        tester.widget<TabBar>(find.byType(TabBar)).controller!;
    expect(controller().index, 0);
    expect(
      (tester.widget<TabBar>(find.byType(TabBar)).tabs.first as Tab).text,
      'Arus kas',
    );
    await tester.tap(
      find.descendant(
        of: find.byType(TabBar),
        matching: find.text('Pemasukan'),
      ),
    );
    await tester.pumpAndSettle();
    expect(controller().index, 2);

    await tester.pumpWidget(_analytics(active: false));
    await tester.pumpAndSettle();
    expect(controller().index, 2);

    await tester.pumpWidget(_analytics());
    await tester.pumpAndSettle();
    expect(controller().index, 0);
  });

  testWidgets('The payday shortcut opens Siklus Gajian', (tester) async {
    SharedPreferences.setMockInitialValues({
      'analytics_last_tab_payday_first': 'expense',
    });
    await initializeDateFormatting('id');
    await tester.pumpWidget(_analytics(openPayday: true));
    await tester.pumpAndSettle();

    final tabs = tester.widget<TabBar>(find.byType(TabBar));
    expect((tabs.tabs[tabs.controller!.index] as Tab).text, 'Siklus Gajian');
  });
}
