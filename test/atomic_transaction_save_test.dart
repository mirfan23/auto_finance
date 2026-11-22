import 'package:auto_finance/data/local/database/app_database.dart';
import 'package:auto_finance/features/transaction/data/dao/transaction_dao.dart';
import 'package:auto_finance/features/transaction/domain/entities/transaction.dart';
import 'package:auto_finance/features/transaction/domain/entities/transaction_categories.dart';
import 'package:auto_finance/features/transaction/domain/entities/transaction_type.dart';
import 'package:auto_finance/features/transaction/domain/usecases/save_transaction_usecase.dart';
import 'package:auto_finance/features/wallet/data/dao/wallet_dao.dart';
import 'package:auto_finance/features/wallet/domain/usecases/apply_transaction_usecase.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late AppDatabase db;
  late WalletDao wallets;
  late TransactionDao transactions;
  late SaveTransactionUseCase saver;
  final expense = Transaction(
    id: 'expense-1',
    bank: 'BCA',
    fromWallet: 'bca',
    amount: 10000,
    type: TransactionType.expense,
    rawText: 'Beli makan (input manual)',
    category: TransactionCategory.food,
    time: DateTime(2026, 11, 22),
  );

  setUp(() {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    wallets = WalletDao(db);
    transactions = TransactionDao(db);
    saver = SaveTransactionUseCase(
      transactionDao: transactions,
      applyTransaction: ApplyTransactionUseCase(wallets),
    );
  });

  tearDown(() => db.close());

  test(
    'wallet failure rolls back the row and the original ID can be retried',
    () async {
      // Applying a balance to this nonexistent wallet throws after the insert.
      await expectLater(saver.saveSingle(expense), throwsStateError);
      expect(await transactions.exists(expense.id), false);

      await wallets.insert(
        id: 'bca',
        name: 'BCA',
        bank: 'BCA',
        balance: 100000,
      );
      await saver.saveSingle(expense);
      await saver.saveSingle(expense);
      expect(await transactions.exists(expense.id), true);
      expect((await wallets.getById('bca'))?.balance, 90000);
    },
  );

  test(
    'concurrent saves both apply their wallet deltas exactly once',
    () async {
      await wallets.insert(
        id: 'bca',
        name: 'BCA',
        bank: 'BCA',
        balance: 100000,
      );
      final income = expense.copyWith(
        id: 'income-1',
        rawText: 'Pemasukan (input manual)',
        type: TransactionType.income,
        amount: 25000,
        fromWallet: null,
        toWallet: 'bca',
      );
      await Future.wait([
        saver.saveSingle(expense),
        saver.saveSingle(income),
        saver.saveSingle(expense),
      ]);
      expect((await transactions.getAll()).length, 2);
      expect((await wallets.getById('bca'))?.balance, 115000);
    },
  );
  test('identical amounts on different wallets are independent', () async {
    await wallets.insert(id: 'bca', name: 'BCA', bank: 'BCA', balance: 100000);
    await wallets.insert(
      id: 'bca-other',
      name: 'BCA lainnya',
      bank: 'BCA',
      balance: 100000,
    );
    await saver.saveSingle(expense);
    await saver.saveSingle(
      expense.copyWith(id: 'other', fromWallet: 'bca-other'),
    );
    await saver.saveSingle(expense.copyWith(id: 'same-wallet-duplicate'));
    expect((await wallets.getById('bca'))?.balance, 90000);
    expect((await wallets.getById('bca-other'))?.balance, 90000);
    expect((await transactions.getAll()).length, 2);
  });
}
