import 'package:auto_finance/data/local/database/app_database.dart';
import 'package:auto_finance/features/transaction/application/providers/finalize_pending_provider.dart';
import 'package:auto_finance/features/transaction/application/providers/transaction_provider.dart';
import 'package:auto_finance/features/transaction/domain/entities/transaction.dart';
import 'package:auto_finance/features/transaction/domain/entities/transaction_categories.dart';
import 'package:auto_finance/features/transaction/domain/entities/transaction_type.dart';
import 'package:auto_finance/features/wallet/data/dao/wallet_dao.dart';
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const receipt =
      'Kamu baru aja bayar Rp65.001 ke McDonald&#x27;s Indonesia pake Jago.';
  const debit =
      'Kamu telah melakukan transaksi sebesar Rp65.001 melalui GoPay. Butuh bantuan? Silakan Tanya Jago di 1500 746.';
  late AppDatabase db;
  late ProviderContainer container;
  late WalletDao wallets;
  DateTime time(int index) =>
      DateTime.now().subtract(Duration(seconds: [240, 221, 198][index]));

  setUp(() {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    container = ProviderContainer(
      overrides: [dbProvider.overrideWithValue(db)],
    );
    wallets = WalletDao(db);
  });
  tearDown(() async {
    container.dispose();
    await db.close();
  });

  for (final order in [
    [0, 1, 2],
    [2, 0, 1],
  ]) {
    test('one Jago expense for notification order $order', () async {
      await wallets.insert(
        id: 'jago',
        name: 'Jago',
        bank: 'Jago',
        balance: 100000,
      );
      await wallets.insert(
        id: 'gopay',
        name: 'GoPay',
        bank: 'GoPay',
        balance: 100000,
      );
      final action = container.read(transactionActionProvider);
      for (final index in order) {
        await action.handle({
          'id': index + 1,
          'packageName': index == 2
              ? 'com.jago.digitalBanking'
              : 'com.gojek.app',
          'text': index == 2 ? debit : receipt,
          'timestamp': time(index).millisecondsSinceEpoch,
        });
        await container.read(finalizePendingProvider).execute();
      }

      final row =
          (await container.read(transactionDaoProvider).getAll()).single;
      expect(row.amount, 65001);
      expect(row.bank, 'Jago');
      expect(row.fromWallet, 'jago');
      expect(row.type, 'expense');
      expect(row.category, 'food');
      expect(row.rawText, startsWith(receipt));
      expect(row.rawText, contains(debit));
      expect((await wallets.getById('jago'))?.balance, 34999);
      expect((await wallets.getById('gopay'))?.balance, 100000);
    });
  }

  test('legacy repair reverses only the two GoPay balance effects', () async {
    await wallets.insert(
      id: 'jago',
      name: 'Jago',
      bank: 'Jago',
      balance: 34999,
    );
    await wallets.insert(
      id: 'gopay',
      name: 'GoPay',
      bank: 'GoPay',
      balance: 69998,
    );
    final dao = container.read(transactionDaoProvider);
    for (final index in [0, 1, 2]) {
      final bankDebit = index == 2;
      await dao.insert(
        Transaction(
          id: 'notification_$index',
          bank: bankDebit ? 'Jago' : 'GoPay',
          fromWallet: bankDebit ? 'jago' : 'gopay',
          amount: 65001,
          type: TransactionType.expense,
          category: bankDebit
              ? TransactionCategory.other
              : TransactionCategory.food,
          rawText: bankDebit ? debit : receipt,
          time: time(index),
        ),
      );
    }
    expect(await dao.reconcileLegacyGoPayJagoTriples(), 2);
    expect(await dao.reconcileLegacyGoPayJagoTriples(), 0);
    final row = (await dao.getAll()).single;
    expect(row.id, 'notification_2');
    expect(row.category, 'food');
    expect(row.rawText, startsWith(receipt));
    expect(row.rawText, contains(debit));
    expect((await wallets.getById('jago'))?.balance, 34999);
    expect((await wallets.getById('gopay'))?.balance, 200000);
  });
}
