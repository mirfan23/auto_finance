import 'package:flutter_riverpod/flutter_riverpod.dart';

enum AppTab { transactions, wallets, analytics, ai }

final bottomNavIndexProvider = StateProvider<AppTab>(
  (ref) => AppTab.transactions,
);
