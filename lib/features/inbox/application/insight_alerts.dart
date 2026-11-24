import 'package:auto_finance/features/analytics/data/recurring_bill_dao.dart';
import 'package:auto_finance/features/inbox/application/financial_insight_store.dart';
import 'package:auto_finance/features/inbox/domain/financial_insight.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

const insightAlertsChannel = MethodChannel('auto_finance/insight_alerts');

final insightAlertsEnabledProvider = FutureProvider<bool>((ref) async {
  try {
    return await insightAlertsChannel.invokeMethod<bool>('enabled') ?? false;
  } on MissingPluginException {
    return false;
  }
});

List<Map<String, Object>> insightAlertCandidates(InsightFeed feed) => [
  for (final row in feed.active)
    if (row.readAt == null &&
        (row.insight.kind == InsightKind.overBudget ||
            row.insight.kind == InsightKind.spendingSpike ||
            row.insight.kind == InsightKind.unusualTransaction))
      {
        'id': row.insight.id,
        'expiry': row.insight.expiresAt.millisecondsSinceEpoch,
      },
];

List<Map<String, Object>> recurringAlertCandidates(
  List<ConfirmedBill> bills,
  InsightFeed feed,
  DateTime now,
) {
  final today = DateTime(now.year, now.month, now.day);
  final weekStarts = <DateTime, DateTime>{};
  for (final bill in bills) {
    final due = bill.nextDue;
    final dueDay = DateTime(due.year, due.month, due.day);
    if (dueDay.isBefore(today)) continue;
    final monday = DateTime(due.year, due.month, due.day - due.weekday + 1);
    final morning = DateTime(due.year, due.month, due.day, 7);
    final previous = weekStarts[monday];
    if (previous == null || morning.isBefore(previous))
      weekStarts[monday] = morning;
  }
  final suppressed = {
    for (final row in [...feed.active, ...feed.history])
      if (row.readAt != null || row.dismissedAt != null) row.insight.id,
  };
  return [
    for (final entry in weekStarts.entries)
      if (!suppressed.contains('bills:${entry.key.toIso8601String()}'))
        {
          'id': 'bills:${entry.key.toIso8601String()}',
          'ready': entry.value.millisecondsSinceEpoch,
          'expiry': DateTime(
            entry.key.year,
            entry.key.month,
            entry.key.day + 7,
          ).millisecondsSinceEpoch,
        },
  ];
}
