import 'package:auto_finance/core/services/notification_db_service.dart';
import 'package:auto_finance/core/services/notification_permission_service.dart';
import 'package:auto_finance/features/local_ai/data/services/local_ai_service.dart';
import 'package:auto_finance/features/notification/application/providers/notification_stream_provider.dart'
    hide transactionDaoProvider;
import 'package:auto_finance/features/notification/domain/entities/received_notification.dart';
import 'package:auto_finance/features/transaction/application/providers/transaction_provider.dart';
import 'package:auto_finance/features/transaction/domain/entities/transaction.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class NotificationAttentionCounts {
  const NotificationAttentionCounts({
    required this.processing,
    required this.needsConfirmation,
    required this.linked,
    required this.lastReceived,
    required this.pendingNotifications,
  });

  final int processing;
  final int needsConfirmation;
  final int linked;
  final DateTime? lastReceived;
  final List<ReceivedNotification> pendingNotifications;

  int get total => processing + needsConfirmation;
}

final notificationAccessProvider = FutureProvider.autoDispose<bool?>(
  (ref) => NotificationPermissionService.readAccess(),
);

final ignoredNotificationTextsProvider =
    StreamProvider.autoDispose<Set<String>>(
      (ref) =>
          ref.watch(transactionDaoProvider).watchIgnoredNotificationTexts(),
    );

String notificationReviewText(ReceivedNotification notification) =>
    notification.text.trim().isEmpty ? notification.title : notification.text;

final notificationReviewRequestsProvider =
    StreamProvider.autoDispose<List<ReceivedNotification>>((ref) {
      return ref
          .watch(transactionDaoProvider)
          .watchNotificationReviewRequests()
          .map(
            (rows) =>
                rows.map(ReceivedNotification.fromMap).toList()
                  ..sort((a, b) => b.timestamp.compareTo(a.timestamp)),
          );
    });

final actionableNotificationsProvider =
    FutureProvider.autoDispose<List<ReceivedNotification>>((ref) async {
      final requests = ref.watch(notificationReviewRequestsProvider.future);
      final transactions = ref.watch(transactionStreamProvider.future);
      final ignored = ref.watch(ignoredNotificationTextsProvider.future);
      final dao = ref.watch(transactionDaoProvider);
      final saved = await transactions;
      final ignoredTexts = await ignored;
      return (await requests)
          .where(
            (item) =>
                !dao.matchesIgnoredNotification(
                  notificationReviewText(item),
                  ignoredTexts,
                ) &&
                findNotificationTransaction(item, saved) == null,
          )
          .toList();
    });

final notificationAttentionCountsProvider = notificationSummaryProvider(false);
final pendingNotificationCountsProvider = notificationSummaryProvider(true);

final notificationSummaryProvider = FutureProvider.autoDispose
    .family<NotificationAttentionCounts, bool>((ref, pendingOnly) async {
      ref.listen(notificationStreamProvider, (_, _) => ref.invalidateSelf());

      final reviewsFuture = ref.watch(actionableNotificationsProvider.future);
      final transactionsFuture = ref.watch(transactionStreamProvider.future);
      final ignoredFuture = ref.watch(ignoredNotificationTextsProvider.future);
      final dao = ref.watch(transactionDaoProvider);
      final transactions = await transactionsFuture;
      final ignored = await ignoredFuture;
      final aiPackages = (await LocalAiService.selectedSourceWallets()).keys
          .toList();

      var offset = 0;
      var processing = 0;
      final pendingNotifications = <ReceivedNotification>[];
      final reviewIds = (await reviewsFuture).map((item) => item.id).toSet();
      var linked = 0;
      DateTime? lastReceived;
      const batchSize = 200;

      while (true) {
        final batch = await NotificationDbService.getRelevantNotifications(
          aiPackages: aiPackages,
          pendingOnly: pendingOnly,
          offset: offset,
          limit: batchSize,
        );
        if (batch.isEmpty) break;

        for (final item in batch) {
          final notification = ReceivedNotification.fromMap(item);
          if (lastReceived == null || notification.time.isAfter(lastReceived)) {
            lastReceived = notification.time;
          }
          if (findNotificationTransaction(notification, transactions) != null) {
            linked++;
            continue;
          }

          if (dao.matchesIgnoredNotification(
            notificationReviewText(notification),
            ignored,
          )) {
            continue;
          }
          if (!notification.processed && !reviewIds.contains(notification.id)) {
            processing++;
            if (pendingOnly) pendingNotifications.add(notification);
          }
        }

        offset += batch.length;
        if (batch.length < batchSize) break;
      }

      return NotificationAttentionCounts(
        processing: processing,
        pendingNotifications: List.unmodifiable(pendingNotifications),
        needsConfirmation: reviewIds.length,
        linked: linked,
        lastReceived: lastReceived,
      );
    });

Transaction? findNotificationTransaction(
  ReceivedNotification notification,
  List<Transaction> transactions,
) {
  Transaction? closest;
  var closestDifference = const Duration(days: 36500);

  final reference = 'notification_${notification.id}';
  for (final transaction in transactions) {
    final id = transaction.id;
    final notificationText = notification.text.trim().isEmpty
        ? notification.title.trim()
        : notification.text.trim();
    if (notificationText.isEmpty ||
        !transaction.rawText.contains(notificationText)) {
      continue;
    }

    if (id == reference &&
        transaction.rawText.endsWith('\n$reviewedNotificationMarker')) {
      return transaction;
    }

    final reviewedTransfer = id.startsWith('transfer_reviewed_');
    final isTransfer =
        reviewedTransfer || id.startsWith('transfer_notification_');
    if (id == reference ||
        (isTransfer &&
            (id.startsWith('transfer_${reference}_') ||
                id.startsWith('transfer_reviewed_${reference}_') ||
                id.endsWith('_$reference')))) {
      final maxDifference = isTransfer
          ? const Duration(minutes: 2)
          : const Duration(seconds: 6);
      if (transaction.time.difference(notification.time).abs() <=
          maxDifference) {
        return transaction;
      }
    }

    // Older records can use a hash or legacy ID instead of the Room ID.
    if (reviewedTransfer ||
        transaction.rawText.endsWith('(input manual)') ||
        RegExp(
          r'^notification_\d+$|^transfer_notification_\d+_notification_\d+$',
        ).hasMatch(id)) {
      continue;
    }
    final maxDifference = transaction.rawText.trim() == notificationText
        ? const Duration(seconds: 6)
        : const Duration(minutes: 2);
    final difference = transaction.time.difference(notification.time).abs();
    if (difference <= maxDifference && difference < closestDifference) {
      closest = transaction;
      closestDifference = difference;
    }
  }
  return closest;
}
