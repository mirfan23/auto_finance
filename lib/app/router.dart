import 'package:auto_finance/features/inbox/presentation/transfer_inbox.dart';
import 'package:auto_finance/features/analytics/domain/cycle_transfer_candidate.dart';
import 'package:auto_finance/features/dashboard/presentation/pages/dashboard_page.dart';
import 'package:auto_finance/features/settings/presentation/pages/settings_page.dart';
import 'package:auto_finance/features/analytics/presentation/pages/cycle_transfer_review_page.dart';
import 'package:auto_finance/features/analytics/presentation/pages/analytics_page.dart';
import 'package:auto_finance/features/analytics/presentation/pages/recurring_bills_page.dart';
import 'package:auto_finance/features/notification/domain/entities/received_notification.dart';
import 'package:auto_finance/features/transaction/presentation/pages/merchant_rules_page.dart';
import 'package:auto_finance/features/debug/presentation/pages/debug_transaction_page.dart';
import 'package:auto_finance/features/debug/presentation/pages/notification_page.dart';
import 'package:auto_finance/features/debug/presentation/pages/notification_test_page.dart';
import 'package:auto_finance/features/splash/presentation/pages/splash_page.dart';
import 'package:auto_finance/features/transaction/presentation/pages/transaction_detail_page.dart';
import 'package:auto_finance/features/transaction/presentation/pages/manual_transaction_page.dart';
import 'package:auto_finance/features/transaction/presentation/pages/transaction_page.dart';
import 'package:auto_finance/features/wallet/presentation/pages/wallet_page.dart';
import 'package:auto_finance/features/wallet/presentation/pages/wallet_detail_page.dart';
import 'package:auto_finance/features/notification/presentation/pages/notification_history_page.dart';
import 'package:auto_finance/features/local_ai/presentation/pages/local_ai_settings_page.dart';
import 'package:go_router/go_router.dart';
import 'package:auto_finance/app/navigation/app_shell.dart';

final appRouter = GoRouter(
  initialLocation: "/splash",
  routes: [
    GoRoute(path: "/", builder: (_, _) => const AppShell()),
    GoRoute(
      path: '/analytics/summary',
      builder: (_, _) => const DashboardPage(),
    ),
    GoRoute(path: "/splash", builder: (_, _) => const SplashPage()),
    GoRoute(
      path: '/analytics/recurring',
      builder: (_, _) => const RecurringBillsPage(),
    ),
    GoRoute(
      path: '/analytics/cycle-transfer-review',
      builder: (_, _) => const CycleTransferReviewPage(),
    ),
    GoRoute(
      path: '/analytics/cycle',
      builder: (_, _) => const AnalyticsPage(openPayday: true),
    ),
    GoRoute(path: '/transaction', builder: (_, _) => const TransactionPage()),
    GoRoute(
      path: '/transaction/manual',
      builder: (_, state) => ManualTransactionPage(
        showChat: state.uri.queryParameters['mode'] != 'manual',
        notification: state.extra is ReceivedNotification
            ? state.extra as ReceivedNotification
            : null,
      ),
    ),
    GoRoute(
      path: '/inbox',
      builder: (_, state) => TransferInboxPage(
        initialIndex: state.uri.queryParameters['tab'] == 'informasi' ? 1 : 0,
      ),
    ),
    GoRoute(
      path: '/inbox/transfer',
      builder: (_, state) => TransferConfirmationPage(
        pair: state.extra is CycleTransferCandidate
            ? state.extra as CycleTransferCandidate
            : null,
      ),
    ),
    GoRoute(path: '/settings', builder: (_, _) => const SettingsPage()),
    GoRoute(
      path: '/settings/merchant-rules',
      builder: (_, _) => const MerchantRulesPage(),
    ),
    GoRoute(path: '/wallet', builder: (_, _) => const WalletPage()),
    GoRoute(
      path: '/wallet/:id',
      builder: (_, state) =>
          WalletDetailPage(walletId: state.pathParameters['id']!),
    ),
    GoRoute(
      path: '/notifications/history',
      builder: (_, _) => const NotificationHistoryPage(),
    ),
    GoRoute(
      path: '/notifications/action-required',
      builder: (_, state) => NotificationHistoryPage(
        attentionOnly: true,
        focusNotificationId: int.tryParse(
          state.uri.queryParameters['id'] ?? '',
        ),
      ),
    ),
    GoRoute(
      path: '/settings/local-ai',
      builder: (_, _) => const LocalAiSettingsPage(),
    ),
    GoRoute(
      path: "/transaction/:id",
      builder: (context, state) {
        return TransactionDetailPage(
          transactionId: state.pathParameters["id"]!,
        );
      },
    ),

    // ==========================
    // Developer Routes
    // ==========================
    GoRoute(
      path: "/debug/notification",
      builder: (_, _) => const NotificationPage(),
    ),
    GoRoute(
      path: "/debug/parser",
      builder: (_, _) => const NotificationDebugPage(),
    ),
    GoRoute(
      path: "/debug/transaction",
      builder: (_, _) => const DebugTransactionPage(),
    ),
  ],
);
