import 'dart:async';

import 'package:auto_finance/features/analytics/application/cycle_transfer_review_provider.dart';
import 'package:auto_finance/features/dashboard/presentation/pages/copilot_ai_page.dart';
import 'package:auto_finance/features/notification/application/providers/notification_attention_provider.dart';
import 'package:auto_finance/features/transaction/application/providers/transaction_provider.dart';
import 'package:auto_finance/features/transaction/domain/entities/transaction.dart';
import 'package:auto_finance/features/transaction/domain/entities/transaction_categories.dart';
import 'package:auto_finance/features/transaction/domain/entities/transaction_type.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets(
    'Copilot rejects unrelated requests before reading transactions and shows sourced suggestions',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      await initializeDateFormatting('id');
      var ledgerReads = 0;
      final ledgerReady = Completer<void>();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            cycleTransferCandidatesProvider.overrideWith((ref) => []),
            actionableNotificationsProvider.overrideWith((ref) async => []),
            transactionStreamProvider.overrideWith((ref) async* {
              ledgerReads++;
              await ledgerReady.future;
              yield [
                Transaction(
                  id: 'shopping-1',
                  bank: 'Jago',
                  amount: 130000,
                  type: TransactionType.expense,
                  category: TransactionCategory.shopping,
                  rawText: 'Belanja',
                  time: DateTime.now(),
                ),
              ];
            }),
          ],
          child: const MaterialApp(home: CopilotAiPage()),
        ),
      );

      Future<void> ask(String question, {bool waitForReply = true}) async {
        final composer = find.byWidgetPredicate(
          (widget) =>
              widget is TextField &&
              widget.decoration?.hintText ==
                  'Tanya pengeluaran, arus kas, estimasi belanja…',
        );
        await tester.enterText(composer, question);
        await tester.pump();

        await tester.tap(find.byTooltip('Kirim pertanyaan'));
        await tester.pump();
        if (waitForReply) await tester.pumpAndSettle();
      }

      await ask('Besok cuaca gimana?');
      expect(find.textContaining('Copilot hanya menjawab'), findsOneWidget);
      await ask('Buatkan puisi tentang pengeluaranku');
      expect(
        find.textContaining('belum bisa dijawab dari cakupan Copilot'),
        findsOneWidget,
      );
      expect(ledgerReads, 0);

      final loading = find.byWidgetPredicate(
        (widget) =>
            widget is Semantics &&
            widget.properties.label == 'Sedang menyiapkan jawaban',
      );
      await ask(
        'Menurutmu apa yang harus dikurangi dan pengeluaranku?',
        waitForReply: false,
      );
      await tester.pump(const Duration(milliseconds: 250));
      expect(loading, findsOneWidget);
      expect(find.byType(LinearProgressIndicator), findsNothing);
      ledgerReady.complete();
      await tester.pumpAndSettle();
      expect(loading, findsNothing);
      expect(find.text('Yang bisa ditinjau untuk berhemat'), findsOneWidget);
      expect(find.text('Belanja lainnya · Rp130.000'), findsOneWidget);
      final scroll = tester.state<ScrollableState>(
        find.byType(Scrollable).first,
      );
      scroll.position.jumpTo(0);
      await tester.pump();
      await tester.tap(
        find.byWidgetPredicate(
          (widget) =>
              widget is TextField &&
              widget.decoration?.hintText ==
                  'Tanya pengeluaran, arus kas, estimasi belanja…',
        ),
      );
      await tester.pumpAndSettle();
      tester.view.viewInsets = const FakeViewPadding(bottom: 180);
      addTearDown(tester.view.resetViewInsets);
      await tester.pumpAndSettle();
      expect(scroll.position.maxScrollExtent, greaterThan(0));
      tester.view.viewInsets = const FakeViewPadding(bottom: 240);
      await tester.pumpAndSettle();
      expect(scroll.position.extentAfter, closeTo(0, 0.01));
      await tester.tap(find.text('Lihat transaksi (1)'));
      await tester.pumpAndSettle();
      expect(find.text('Belanja lainnya'), findsOneWidget);
      expect(ledgerReads, 1);
      Navigator.of(tester.element(find.text('Belanja lainnya'))).pop();
      await tester.pumpAndSettle();
      await ask('Berapa pengeluaran bulan ini?');
      final compare = find.text('Bandingkan dengan bulan lalu');
      await tester.ensureVisible(compare);
      await tester.tap(compare);
      await tester.pumpAndSettle();
      expect(find.text('Bandingkan dengan bulan lalu'), findsWidgets);
      expect(find.textContaining('· bulan berjalan'), findsOneWidget);
      expect(find.textContaining('· bulan penuh'), findsOneWidget);
      expect(find.textContaining('Selisih · Rp130.000'), findsOneWidget);
      expect(
        find.textContaining('lebih tinggi dari bulan penuh sebelumnya'),
        findsOneWidget,
      );
    },
  );
}
