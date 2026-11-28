import 'package:auto_finance/features/notification/domain/entities/received_notification.dart';
import 'package:auto_finance/features/inbox/application/financial_insight_store.dart';
import 'package:auto_finance/features/analytics/application/cycle_transfer_review_provider.dart';
import 'package:auto_finance/features/inbox/application/financial_insights_provider.dart';
import 'package:auto_finance/features/inbox/application/transfer_decisions_provider.dart';
import 'package:auto_finance/features/inbox/domain/financial_insight.dart';
import 'package:auto_finance/features/inbox/presentation/transfer_inbox.dart';
import 'package:auto_finance/features/notification/application/providers/notification_attention_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('Inbox badge exposes its action and count together', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          cycleTransferCandidatesProvider.overrideWith((ref) => []),
          actionableNotificationsProvider.overrideWith(
            (ref) async => [
              ReceivedNotification.fromMap({
                'id': 968411,
                'packageName': 'com.jago.digitalBanking',
                'title': 'Notifikasi uji',
                'text': 'Perlu ditinjau',
                'timestamp': 0,
              }),
            ],
          ),
        ],
        child: const MaterialApp(home: Scaffold(body: InboxButton())),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel('Inbox · 1 perlu tindakan'), findsOneWidget);
    expect(find.bySemanticsLabel('1'), findsNothing);
    semantics.dispose();
  });

  testWidgets('empty actions can open active information', (tester) async {
    final day = DateTime(2026, 11, 24);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          cycleTransferCandidatesProvider.overrideWith((ref) => []),
          actionableNotificationsProvider.overrideWith((ref) async => []),
          transferDecisionsProvider.overrideWith((ref) => Stream.value([])),
          financialInsightsProvider.overrideWith(
            (ref) async => (
              active: <InsightEntry>[
                (
                  insight: (
                    id: 'small-spending',
                    kind: InsightKind.smallSpending,
                    expiresAt: day.add(const Duration(days: 1)),
                    amount: 25000,
                    reference: 4,
                    transactionId: null,
                  ),
                  firstSeenAt: day,
                  readAt: null,
                  dismissedAt: null,
                  inactiveAt: null,
                ),
              ],
              history: <InsightEntry>[],
            ),
          ),
        ],
        child: const MaterialApp(home: TransferInboxPage()),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Belum ada tindakan yang diperlukan.'), findsOneWidget);
    await tester.tap(find.text('Lihat Informasi'));
    await tester.pumpAndSettle();
    final tabs = tester.element(find.byType(TabBar));
    expect(DefaultTabController.of(tabs).index, 1);
  });
}
