import 'package:auto_finance/features/notification/application/providers/notification_attention_provider.dart';
import 'package:auto_finance/features/notification/domain/entities/received_notification.dart';
import 'dart:async';
import 'package:auto_finance/features/analytics/application/payday_settings_provider.dart';
import 'package:auto_finance/features/transaction/application/providers/transaction_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:auto_finance/data/local/database/app_database.dart';
import 'package:auto_finance/features/analytics/application/cycle_transfer_review_provider.dart';
import 'package:auto_finance/features/inbox/application/transfer_decisions_provider.dart';
import 'package:auto_finance/features/inbox/presentation/transfer_inbox.dart';
import 'package:auto_finance/features/transaction/domain/entities/transaction.dart';
import 'package:auto_finance/features/transaction/domain/entities/transaction_categories.dart';
import 'package:auto_finance/features/transaction/domain/entities/transaction_type.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

void main() {
  testWidgets(
    'badge counts actionable pairs and stays unchanged after viewing Inbox',
    (tester) async {
      final debit = Transaction(
        id: 'out',
        bank: 'BCA',
        amount: 10000,
        fromWallet: 'wallet-a',
        type: TransactionType.expense,
        category: TransactionCategory.other,
        rawText: 'Uang keluar',
        time: DateTime(2026, 11, 22),
      );
      final credit = debit.copyWith(
        id: 'in',
        bank: 'Jago',
        fromWallet: null,
        toWallet: 'wallet-b',
        type: TransactionType.income,
      );
      final router = GoRouter(
        routes: [
          GoRoute(
            path: '/',
            builder: (_, _) => const Scaffold(body: InboxButton()),
          ),
          GoRoute(path: '/inbox', builder: (_, _) => const TransferInboxPage()),
        ],
      );
      addTearDown(router.dispose);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            actionableNotificationsProvider.overrideWith(
              (ref) async => const [
                ReceivedNotification(
                  id: 43,
                  packageName: 'jago',
                  title: 'Periksa',
                  text: 'Ambigu',
                  timestamp: 1795040713000,
                  processed: false,
                ),
              ],
            ),
            cycleTransferCandidatesProvider.overrideWith(
              (ref) => [(debit: debit, credit: credit)],
            ),
            transferDecisionsProvider.overrideWith(
              (ref) => Stream.value(const <TransferReviewDecision>[]),
            ),
          ],
          child: MaterialApp.router(routerConfig: router),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byTooltip('Inbox · 2 perlu tindakan'), findsOneWidget);
      await tester.tap(find.byType(InboxButton));
      await tester.pumpAndSettle();
      expect(find.text('Tinjau transfer antar dompet'), findsOneWidget);
      expect(find.text('Tinjau notifikasi transaksi'), findsOneWidget);
      expect(find.text('Belum ada informasi baru.'), findsNothing);
      router.pop();
      await tester.pumpAndSettle();
      expect(find.byTooltip('Inbox · 2 perlu tindakan'), findsOneWidget);
    },
  );
  test(
    'a persisted rejection removes the pair from the shared count',
    () async {
      SharedPreferences.setMockInitialValues({});
      final now = DateTime.now();
      final debit = Transaction(
        id: 'out',
        bank: 'BCA',
        amount: 10000,
        fromWallet: 'wallet-a',
        type: TransactionType.expense,
        category: TransactionCategory.other,
        rawText: 'Uang keluar',
        time: now,
      );
      final credit = debit.copyWith(
        id: 'in',
        bank: 'Jago',
        fromWallet: null,
        toWallet: 'wallet-b',
        type: TransactionType.income,
      );
      final history = StreamController<List<TransferReviewDecision>>();
      final container = ProviderContainer(
        overrides: [
          transactionStreamProvider.overrideWith(
            (ref) => Stream.value([debit, credit]),
          ),
          transferDecisionsProvider.overrideWith((ref) => history.stream),
        ],
      );
      addTearDown(() async {
        container.dispose();
        await history.close();
      });
      container.listen(cycleTransferCandidatesProvider, (_, _) {});
      await container.read(paydaySettingsProvider.future);
      await container.read(transactionStreamProvider.future);
      history.add([]);
      await container.read(transferDecisionsProvider.future);
      expect(container.read(cycleTransferCandidatesProvider), hasLength(1));
      history.add([
        TransferReviewDecision(
          debitId: debit.id,
          creditId: credit.id,
          debitSnapshot: '',
          creditSnapshot: '',
          transferId: null,
          decidedAt: now,
        ),
      ]);
      await Future<void>.delayed(Duration.zero);
      expect(container.read(cycleTransferCandidatesProvider), isEmpty);
    },
  );
}
