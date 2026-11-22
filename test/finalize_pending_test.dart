import 'package:auto_finance/data/local/database/app_database.dart';
import 'package:auto_finance/features/transaction/data/dao/merchant_category_rule_dao.dart';
import 'package:auto_finance/features/transaction/data/dao/pending_transaction_dao.dart';
import 'package:auto_finance/features/transaction/data/dao/transaction_dao.dart';
import 'package:auto_finance/features/transaction/domain/entities/transaction.dart';
import 'package:auto_finance/features/transaction/domain/entities/transaction_categories.dart';
import 'package:auto_finance/features/transaction/domain/entities/transaction_type.dart';
import 'package:auto_finance/features/transaction/domain/usecases/finalize_pending_usecase.dart';
import 'package:auto_finance/features/transaction/domain/usecases/save_transaction_usecase.dart';
import 'package:auto_finance/features/wallet/data/dao/wallet_dao.dart';
import 'package:auto_finance/features/wallet/domain/usecases/apply_transaction_usecase.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

class _PendingDao extends PendingTransactionDao {
  _PendingDao(super.db);

  bool failOnDelete = false;

  @override
  Future<void> delete(String id) async {
    await super.delete(id);
    if (failOnDelete) throw StateError('Simulated deletion failure');
  }
}

void main() {
  late AppDatabase db;
  late WalletDao wallets;
  late _PendingDao pending;
  late SaveTransactionUseCase saver;
  late FinalizePendingUseCase finalizer;

  final now = DateTime(2026, 11, 22, 10);
  final debit = Transaction(
    id: 'notification_1',
    bank: 'BCA',
    fromWallet: 'bca',
    amount: 10000,
    type: TransactionType.expense,
    category: TransactionCategory.food,
    rawText: 'Bayar Rp10.000',
    time: now.subtract(FinalizePendingUseCase.timeout),
  );

  setUp(() async {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    wallets = WalletDao(db);
    pending = _PendingDao(db);
    saver = SaveTransactionUseCase(
      transactionDao: TransactionDao(db),
      applyTransaction: ApplyTransactionUseCase(wallets),
    );
    finalizer = FinalizePendingUseCase(
      pendingDao: pending,
      saveTransaction: saver,
      merchantRules: MerchantCategoryRuleDao(db),
      now: () => now,
    );
    await wallets.insert(id: 'bca', name: 'BCA', bank: 'BCA', balance: 100000);
    await wallets.insert(
      id: 'jago',
      name: 'Jago',
      bank: 'Jago',
      balance: 50000,
    );
  });

  tearDown(() => db.close());

  test(
    'overlapping calls finalize once and respect the pairing deadline',
    () async {
      final young = debit.copyWith(
        id: 'young',
        time: now.subtract(const Duration(seconds: 59)),
        amount: 20000,
      );
      await pending.insert(debit);
      await pending.insert(young);
      final results = await Future.wait([
        finalizer.execute(),
        finalizer.execute(),
      ]);
      expect(results, [
        [debit.id],
        isEmpty,
      ]);
      expect((await pending.getPending()).map((row) => row.id), [young.id]);
      expect((await saver.transactionDao.getAll()).map((row) => row.id), [
        debit.id,
      ]);
      expect((await wallets.getById('bca'))!.balance, 90000);
    },
  );

  test(
    'a failure clearing pending rolls back the transaction and wallet',
    () async {
      await pending.insert(debit);
      pending.failOnDelete = true;
      expect(await finalizer.execute(), isEmpty);
      expect(await pending.getPendingById(debit.id), debit);
      expect(await saver.transactionDao.getAll(), isEmpty);
      expect((await wallets.getById('bca'))!.balance, 100000);
      pending.failOnDelete = false;
      expect(await finalizer.execute(), [debit.id]);
      expect(await pending.getPending(), isEmpty);
      expect((await wallets.getById('bca'))!.balance, 90000);
    },
  );

  test(
    'a previously committed transfer does not recreate its pending legs',
    () async {
      final credit = debit.copyWith(
        id: 'notification_2',
        bank: 'Jago',
        fromWallet: null,
        toWallet: 'jago',
        type: TransactionType.income,
        rawText: 'Terima Rp10.000',
      );
      await pending.insert(debit);
      await pending.insert(credit);
      await saver.saveTransfer(debit: debit, credit: credit);
      expect(await finalizer.execute(), unorderedEquals([debit.id, credit.id]));
      expect(await pending.getPending(), isEmpty);
      expect((await saver.transactionDao.getAll()).single.type, 'transfer');
      expect((await wallets.getById('bca'))!.balance, 90000);
      expect((await wallets.getById('jago'))!.balance, 60000);
    },
  );
}
