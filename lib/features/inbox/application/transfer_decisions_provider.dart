import 'package:auto_finance/data/local/database/app_database.dart';
import 'package:auto_finance/features/transaction/application/providers/transaction_provider.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

final transferDecisionsProvider =
    StreamProvider.autoDispose<List<TransferReviewDecision>>(
      (ref) => ref.watch(transactionDaoProvider).watchTransferDecisions(),
    );
