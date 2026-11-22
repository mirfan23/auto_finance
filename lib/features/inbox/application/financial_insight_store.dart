import 'dart:convert';

import 'package:auto_finance/features/inbox/domain/financial_insight.dart';
import 'package:shared_preferences/shared_preferences.dart';

typedef InsightEntry = ({
  FinancialInsight insight,
  DateTime firstSeenAt,
  DateTime? readAt,
  DateTime? dismissedAt,
  DateTime? inactiveAt,
});

typedef InsightFeed = ({List<InsightEntry> active, List<InsightEntry> history});

class FinancialInsightStore {
  static const _key = 'financial_insight_history_v1';
  Future<void> _queue = Future.value();

  Future<T> _serialize<T>(Future<T> Function() run) {
    final work = _queue.then((_) => run());
    _queue = work.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    return work;
  }

  Future<InsightFeed> sync(List<FinancialInsight> insights, DateTime now) =>
      _serialize(() async {
        final prefs = await SharedPreferences.getInstance();
        final records = _read(prefs);
        final current = {for (final insight in insights) insight.id: insight};
        for (final insight in current.values) {
          final prior = records[insight.id];
          final legacyDismissed = prefs.containsKey(
            'dismissed_financial_insight:${insight.id}',
          );
          records[insight.id] = (
            insight: insight,
            firstSeenAt: prior?.firstSeenAt ?? now,
            readAt: prior?.readAt,
            dismissedAt: prior?.dismissedAt ?? (legacyDismissed ? now : null),
            inactiveAt: null,
          );
        }
        for (final record in records.values.toList()) {
          if (!current.containsKey(record.insight.id) &&
              record.inactiveAt == null) {
            records[record.insight.id] = (
              insight: record.insight,
              firstSeenAt: record.firstSeenAt,
              readAt: record.readAt,
              dismissedAt: record.dismissedAt,
              inactiveAt: now.isBefore(record.insight.expiresAt)
                  ? now
                  : record.insight.expiresAt,
            );
          }
        }
        await _write(prefs, records.values);
        final active = [
          for (final insight in current.values)
            if (records[insight.id] case final record?
                when record.dismissedAt == null)
              record,
        ];
        final history =
            records.values
                .where(
                  (row) => row.dismissedAt != null || row.inactiveAt != null,
                )
                .toList()
              ..sort(
                (a, b) => (b.dismissedAt ?? b.inactiveAt!).compareTo(
                  a.dismissedAt ?? a.inactiveAt!,
                ),
              );
        return (active: active, history: history);
      });

  Future<void> mark(String id, DateTime now, {bool dismiss = false}) =>
      _serialize(() async {
        final prefs = await SharedPreferences.getInstance();
        final records = _read(prefs);
        final prior = records[id];
        if (prior == null) return;
        records[id] = (
          insight: prior.insight,
          firstSeenAt: prior.firstSeenAt,
          readAt: prior.readAt ?? now,
          dismissedAt: prior.dismissedAt ?? (dismiss ? now : null),
          inactiveAt: prior.inactiveAt,
        );
        await _write(prefs, records.values);
      });

  Map<String, InsightEntry> _read(SharedPreferences prefs) {
    final raw = prefs.getString(_key);
    if (raw == null) return {};
    final records = <String, InsightEntry>{};
    DateTime? date(Object? value) =>
        value is String ? DateTime.tryParse(value) : null;
    for (final row in jsonDecode(raw) as List) {
      final values = row as Map<String, dynamic>;
      final id = values['id'] as String;
      records[id] = (
        insight: (
          id: id,
          kind: InsightKind.values.byName(values['kind'] as String),
          expiresAt: date(values['expiresAt'])!,
          amount: values['amount'] as int,
          reference: values['reference'] as int,
          transactionId: values['transactionId'] as String?,
        ),
        firstSeenAt: date(values['firstSeenAt'])!,
        readAt: date(values['readAt']),
        dismissedAt: date(values['dismissedAt']),
        inactiveAt: date(values['inactiveAt']),
      );
    }
    return records;
  }

  Future<void> _write(
    SharedPreferences prefs,
    Iterable<InsightEntry> records,
  ) async {
    final payload = jsonEncode([
      for (final record in records)
        {
          'id': record.insight.id,
          'kind': record.insight.kind.name,
          'expiresAt': record.insight.expiresAt.toIso8601String(),
          'amount': record.insight.amount,
          'reference': record.insight.reference,
          'transactionId': record.insight.transactionId,
          'firstSeenAt': record.firstSeenAt.toIso8601String(),
          'readAt': record.readAt?.toIso8601String(),
          'dismissedAt': record.dismissedAt?.toIso8601String(),
          'inactiveAt': record.inactiveAt?.toIso8601String(),
        },
    ]);
    if (prefs.getString(_key) == payload) return;
    if (!await prefs.setString(_key, payload))
      throw StateError('Insight belum bisa disimpan.');
  }
}
