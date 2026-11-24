import 'package:auto_finance/data/local/database/app_database.dart';
import 'package:auto_finance/features/analytics/data/recurring_bill_dao.dart';
import 'package:auto_finance/features/inbox/application/financial_insight_store.dart';
import 'package:auto_finance/features/inbox/application/insight_alerts.dart';
import 'package:auto_finance/features/inbox/domain/financial_insight.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('Android receives only unread priority IDs and expiration dates', () {
    final now = DateTime(2026, 11, 22);
    final expiry = now.add(const Duration(days: 1));
    InsightEntry entry(InsightKind kind, {bool read = false}) => (
      insight: (
        id: kind.name,
        kind: kind,
        amount: 123456,
        reference: 100,
        transactionId: 'private-id',
        expiresAt: expiry,
      ),
      firstSeenAt: now,
      readAt: read ? now : null,
      dismissedAt: null,
      inactiveAt: null,
    );
    final payload = insightAlertCandidates((
      active: [
        entry(InsightKind.overBudget),
        entry(InsightKind.bills),
        entry(InsightKind.spendingSpike),
        entry(InsightKind.unusualTransaction, read: true),
        entry(InsightKind.smallSpending),
      ],
      history: [entry(InsightKind.unusualTransaction)],
    ));
    expect(payload, [
      {'id': 'overBudget', 'expiry': expiry.millisecondsSinceEpoch},
      {'id': 'spendingSpike', 'expiry': expiry.millisecondsSinceEpoch},
    ]);
  });
  test(
    'schedules the first confirmed bill of each week and skips read weeks',
    () {
      final now = DateTime(2026, 11, 22, 18);
      ConfirmedBill bill(String id, DateTime date) => ConfirmedBill(
        RecurringBill(
          id: id,
          name: id,
          monthly: false,
          firstDue: date,
          estimate: 1000,
        ),
        const {},
      );
      final bills = [
        bill('past', DateTime(2026, 11, 21)),
        bill('later', DateTime(2026, 11, 26)),
        bill('first', DateTime(2026, 11, 24)),
        bill('next-week', DateTime(2026, 12, 1)),
      ];
      final candidates = recurringAlertCandidates(bills, (
        active: [],
        history: [],
      ), now);
      expect(candidates, [
        {
          'id': 'bills:2026-11-23T00:00:00.000',
          'ready': DateTime(2026, 11, 24, 7).millisecondsSinceEpoch,
          'expiry': DateTime(2026, 11, 30).millisecondsSinceEpoch,
        },
        {
          'id': 'bills:2026-11-30T00:00:00.000',
          'ready': DateTime(2026, 12, 1, 7).millisecondsSinceEpoch,
          'expiry': DateTime(2026, 12, 7).millisecondsSinceEpoch,
        },
      ]);
      final read = (
        insight: (
          id: candidates.first['id'] as String,
          kind: InsightKind.bills,
          expiresAt: DateTime(2026, 11, 30),
          amount: 1000,
          reference: 1,
          transactionId: null,
        ),
        firstSeenAt: now,
        readAt: now,
        dismissedAt: null,
        inactiveAt: null,
      );
      expect(
        recurringAlertCandidates(bills, (active: [read], history: []), now),
        [candidates.last],
      );
    },
  );
}
