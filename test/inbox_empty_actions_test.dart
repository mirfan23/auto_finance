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
