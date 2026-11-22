import 'dart:math' as math;

import 'package:auto_finance/core/helpers/merchant_name_helper.dart';
import 'package:auto_finance/features/transaction/domain/entities/transaction.dart';
import 'package:auto_finance/features/transaction/domain/entities/transaction_type.dart';

typedef RecurringPayment = ({
  String name,
  String? walletId,
  bool monthly,
  DateTime nextDate,
  int estimate,
});

List<RecurringPayment> findRecurringPayments(
  Iterable<Transaction> transactions,
  DateTime now,
) {
  final groups = <(String, String?), List<(String, Transaction)>>{};
  for (final transaction in transactions) {
    if (transaction.type != TransactionType.expense ||
        transaction.amount <= 0 ||
        transaction.time.isAfter(now)) {
      continue;
    }
    final original = transaction.rawText.split('\n').first.trim();
    final manualMarker = original.indexOf(' (input manual');
    final name = manualMarker >= 0
        ? original.substring(0, manualMarker)
        : MerchantNameHelper.suggest(original);
    if (name == null) continue;
    final key = MerchantNameHelper.normalize(name);
    if (key.length < 4) continue;
    groups.putIfAbsent((key, transaction.fromWallet), () => []).add((
      name,
      transaction,
    ));
  }

  final today = DateTime(now.year, now.month, now.day);
  final results = <RecurringPayment>[];
  for (final group in groups.values) {
    group.sort((a, b) => b.$2.time.compareTo(a.$2.time));
    final dates = <DateTime>{};
    final latest = group
        .where((item) => dates.add(_day(item.$2.time)))
        .take(3)
        .toList();
    if (latest.length < 3) continue;

    final lastDate = _day(latest[0].$2.time);
    final middleDate = _day(latest[1].$2.time);
    final firstDate = _day(latest[2].$2.time);
    final weekly =
        _near(_daysBetween(lastDate, middleDate), 7, 1) &&
        _near(_daysBetween(middleDate, firstDate), 7, 1);
    final monthly =
        _near(_daysBetween(lastDate, _nextMonth(middleDate)), 0, 3) &&
        _near(_daysBetween(middleDate, _nextMonth(firstDate)), 0, 3);
    if (!weekly && !monthly) continue;

    final nextDate = monthly
        ? _nextMonth(lastDate)
        : DateTime(lastDate.year, lastDate.month, lastDate.day + 7);
    final overdueLimit = monthly
        ? _nextMonth(nextDate)
        : DateTime(nextDate.year, nextDate.month, nextDate.day + 7);
    if (today.isAfter(overdueLimit)) continue;
    final amounts = latest.map((item) => item.$2.amount).toList()..sort();
    results.add((
      name: latest[0].$1,
      walletId: latest[0].$2.fromWallet,
      monthly: monthly,
      nextDate: nextDate,
      estimate: amounts[1],
    ));
  }
  return results..sort((a, b) => a.nextDate.compareTo(b.nextDate));
}

DateTime _day(DateTime date) => DateTime(date.year, date.month, date.day);

int _daysBetween(DateTime a, DateTime b) => DateTime.utc(
  a.year,
  a.month,
  a.day,
).difference(DateTime.utc(b.year, b.month, b.day)).inDays;

bool _near(int value, int expected, int tolerance) =>
    (value - expected).abs() <= tolerance;

DateTime _nextMonth(DateTime day) => DateTime(
  day.year,
  day.month + 1,
  math.min(day.day, DateTime(day.year, day.month + 2, 0).day),
);
