import 'package:auto_finance/data/local/database/app_database.dart';
import 'package:auto_finance/features/notification/application/providers/notification_attention_provider.dart';
import 'package:auto_finance/features/transaction/application/providers/transaction_provider.dart';
import 'package:auto_finance/features/transaction/domain/usecases/transaction_action_result.dart';
import 'package:auto_finance/features/transaction/domain/usecases/transaction_pipeline_usecase.dart';
import 'package:auto_finance/features/wallet/data/dao/wallet_dao.dart';
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'only an explicitly ambiguous notification opens an Inbox action',
    () async {
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(db.close);
      final container = ProviderContainer(
        overrides: [
          dbProvider.overrideWithValue(db),
          pipelineProvider.overrideWith(
            (ref) =>
                TransactionPipelineUseCase(verifyJago: (_, _) async => null),
          ),
        ],
      );
      addTearDown(container.dispose);
      final watches = container.listen(
        actionableNotificationsProvider,
        (_, _) {},
      );
      addTearDown(watches.close);
      final wallets = WalletDao(db);
      await wallets.insert(
        id: 'jago',
        name: 'Jago',
        bank: 'Jago',
        balance: 100000,
      );
      final action = container.read(transactionActionProvider);
      final dao = container.read(transactionDaoProvider);
      Map<String, dynamic> event(int id, String text) => {
        'id': id,
        'packageName': 'com.jago.digitalBanking',
        'title': 'Jago',
        'text': text,
        'timestamp': DateTime.now().millisecondsSinceEpoch,
      };
      const ambiguous = 'Tagihan Rp5000 dan cashback';

      expect(
        await action.handle(
          event(
            100,
            'Bayar tagihan pake Jago Syariah buat dapetin BONUS Rp5000',
          ),
        ),
        TransactionActionResult.notTransaction,
      );
      expect(
        await action.handle(event(101, 'Pembayaran berhasil Rp6000.')),
        TransactionActionResult.waitingPair,
      );
      final review = event(102, ambiguous);
      expect(
        await action.handle(review),
        TransactionActionResult.waitingReview,
      );
      expect(
        await action.handle(review),
        TransactionActionResult.waitingReview,
      );

      List<int>? ids;
      for (var i = 0; i < 20; i++) {
        ids = (await container.read(
          actionableNotificationsProvider.future,
        )).map((row) => row.id).toList();
        if (ids.length == 1) break;
        await Future<void>.delayed(Duration.zero);
      }
      expect(ids, [102]);
      expect(
        (await dao.watchNotificationReviewRequests().first).single['id'],
        102,
      );
      expect((await wallets.getById('jago'))?.balance, 100000);

      await action.withNotificationLock(
        102,
        () => dao.dismissNotification('notification_102', ambiguous),
      );
      expect(await dao.watchNotificationReviewRequests().first, isEmpty);
      expect(
        await action.handle(review),
        TransactionActionResult.notTransaction,
      );
      expect((await wallets.getById('jago'))?.balance, 100000);
    },
  );
}
