import 'package:auto_finance/features/inbox/application/transfer_decisions_provider.dart';
import 'dart:convert';

import 'package:auto_finance/core/services/notification_db_service.dart';
import 'package:auto_finance/features/analytics/application/payday_settings_provider.dart';
import 'package:auto_finance/features/analytics/domain/cycle_transfer_candidate.dart';
import 'package:auto_finance/features/local_ai/data/services/local_ai_service.dart';
import 'package:auto_finance/features/notification/application/providers/notification_attention_provider.dart';
import 'package:auto_finance/features/notification/domain/entities/received_notification.dart';
import 'package:auto_finance/features/transaction/application/providers/transaction_provider.dart';
import 'package:auto_finance/features/transaction/domain/entities/transaction.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

enum CycleTransferVerdict {
  internal,
  unrelated,
  uncertain,
  unavailable,
  previouslyReviewed,
}

final cycleTransferCandidatesProvider =
    Provider.autoDispose<List<CycleTransferCandidate>>((ref) {
      final settings = ref.watch(paydaySettingsProvider).valueOrNull;
      final rows = ref.watch(transactionStreamProvider).valueOrNull;
      final decisions = ref.watch(transferDecisionsProvider).valueOrNull;
      if (settings == null || rows == null || decisions == null) return [];
      final decided = {
        for (final row in decisions) (row.debitId, row.creditId),
      };
      final today = DateTime.now();
      final active = settings
          .transactionsIn(settings.currentPeriod(today), rows)
          .where((row) => !row.time.isAfter(today))
          .toList();
      final byId = {for (final row in active) row.id: row};
      final valid = settings
          .withValidTransferPairs(rows)
          .copyWith(
            dismissedTransferCandidates: {
              ...settings.dismissedTransferCandidates,
              for (final row in decisions) '${row.debitId}|${row.creditId}',
            },
          );
      final candidates = [
        for (final entry in valid.transferPairs.entries)
          if (byId[entry.key] case final debit?)
            if (byId[entry.value] case final credit?)
              if (!settings.dismissedTransferCandidates.contains(
                cycleTransferKey((debit: debit, credit: credit)),
              ))
                (debit: debit, credit: credit),
        ...findCycleTransferCandidates(active, valid),
      ];
      return candidates
          .where((pair) => !decided.contains((pair.debit.id, pair.credit.id)))
          .toList();
    });

final _reviewCacheProvider = Provider(
  (ref) => <CycleTransferCandidate, Future<CycleTransferVerdict>>{},
);

final cycleTransferReviewsProvider =
    FutureProvider.autoDispose<
      List<({CycleTransferCandidate pair, CycleTransferVerdict verdict})>
    >((ref) async {
      final pairs = ref.watch(cycleTransferCandidatesProvider);
      final cache = ref.watch(_reviewCacheProvider);
      final known =
          ref.watch(paydaySettingsProvider).valueOrNull?.transferPairs ??
          const <String, String>{};
      var disposed = false;
      ref.onDispose(() => disposed = true);
      var ready = false;
      if (pairs.any((pair) => known[pair.debit.id] != pair.credit.id) &&
          LocalAiService.isSupported) {
        try {
          ready = (await LocalAiService.modelStatus())['downloaded'] == true;
        } on PlatformException {
          ready = false;
        } on MissingPluginException {
          ready = false;
        }
      }
      final reviews =
          <({CycleTransferCandidate pair, CycleTransferVerdict verdict})>[];
      for (final pair in pairs) {
        if (disposed) break;
        final verdict = known[pair.debit.id] == pair.credit.id
            ? CycleTransferVerdict.previouslyReviewed
            : ready
            ? await cache.putIfAbsent(pair, () => _reviewPair(pair))
            : CycleTransferVerdict.unavailable;
        if (verdict == CycleTransferVerdict.unavailable) cache.remove(pair);
        if (verdict != CycleTransferVerdict.unrelated) {
          reviews.add((pair: pair, verdict: verdict));
        }
      }
      return reviews;
    });

Future<CycleTransferVerdict> _reviewPair(CycleTransferCandidate pair) async {
  Future<String> message(Transaction transaction) async {
    final match = RegExp(r'^notification_(\d+)$').firstMatch(transaction.id);
    final id = int.tryParse(match?.group(1) ?? '');
    if (id != null) {
      try {
        final rows = await NotificationDbService.getNotificationsByIds([id]);
        for (final row in rows) {
          final original = ReceivedNotification.fromMap(row);
          if (findNotificationTransaction(original, [transaction]) != null) {
            return [
              original.title,
              original.text,
            ].where((part) => part.trim().isNotEmpty).join('\n');
          }
        }
      } on PlatformException {
        // The transaction still carries the original text used by its parser.
      } on MissingPluginException {
        // The archived notification is only available on Android.
      }
    }
    return transaction.rawText;
  }

  try {
    final output = await LocalAiService.reviewInternalTransfer(
      debitSource: pair.debit.bank,
      creditSource: pair.credit.bank,
      debitText: await message(pair.debit),
      creditText: await message(pair.credit),
    );
    final start = output.indexOf('{');
    final end = output.lastIndexOf('}');
    final json = end > start && start >= 0
        ? jsonDecode(output.substring(start, end + 1))
        : null;
    final verdict = switch (json is Map ? json['decision'] : null) {
      'internal' => CycleTransferVerdict.internal,
      'unrelated' => CycleTransferVerdict.unrelated,
      _ => CycleTransferVerdict.uncertain,
    };
    debugPrint('CYCLE TRANSFER AI: ${verdict.name}');
    return verdict;
  } on FormatException {
    return CycleTransferVerdict.uncertain;
  } on PlatformException {
    return CycleTransferVerdict.unavailable;
  } on MissingPluginException {
    return CycleTransferVerdict.unavailable;
  }
}
