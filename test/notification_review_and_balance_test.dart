import 'package:auto_finance/data/local/database/app_database.dart';
import 'package:auto_finance/features/transaction/data/dao/merchant_category_rule_dao.dart';
import 'package:auto_finance/features/transaction/data/dao/transaction_dao.dart';
import 'package:auto_finance/features/transaction/domain/entities/transaction.dart';
import 'package:auto_finance/features/transaction/domain/entities/transaction_categories.dart';
import 'package:auto_finance/features/transaction/domain/entities/transaction_type.dart';
import 'package:auto_finance/features/wallet/data/dao/wallet_dao.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late AppDatabase db;
  late WalletDao wallets;
  late TransactionDao transactions;
  const original = 'Bayar Rp5000 ke FamilyMart';
  final candidate = Transaction(
    id: 'notification_42',
    bank: 'Jago',
    fromWallet: 'jago',
    amount: 5000,
    type: TransactionType.expense,
    category: TransactionCategory.other,
    rawText: '$original\n$reviewedNotificationMarker',
    time: DateTime(2026, 11, 19),
  );

  setUp(() async {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    wallets = WalletDao(db);
    transactions = TransactionDao(db);
    await wallets.insert(
      id: 'jago',
      name: 'Jago',
      bank: 'Jago',
      balance: 50000,
    );
  });

  tearDown(() => db.close());

  test('confirmed notification affects balance once across retries', () async {
    await transactions.saveReviewedNotification(
      candidate,
      originalText: original,
    );
    await expectLater(
      transactions.saveReviewedNotification(candidate, originalText: original),
      throwsStateError,
    );
    expect(await transactions.hasReviewedNotification(candidate.id), isTrue);
    expect((await wallets.getById('jago'))?.balance, 45000);
  });

  test('dismissed notification cannot subsequently be saved', () async {
    await transactions.dismissNotification(candidate.id, original);
    expect(await transactions.isIgnoredNotification(original), isTrue);
    await expectLater(
      transactions.saveReviewedNotification(candidate, originalText: original),
      throwsStateError,
    );
    expect(await transactions.exists(candidate.id), isFalse);
    expect((await wallets.getById('jago'))?.balance, 50000);
  });

  test(
    'merchant edit changes matching category without changing balance',
    () async {
      await transactions.saveReviewedNotification(
        candidate,
        originalText: original,
      );
      final rules = MerchantCategoryRuleDao(db);
      await rules.saveAndApplyRule(
        merchantName: 'FamilyMart',
        category: TransactionCategory.shopping,
      );
      await rules.saveAndApplyRule(
        merchantName: 'FamilyMart',
        category: TransactionCategory.food,
      );
      expect(await rules.categoryForText(original), TransactionCategory.food);
      expect(
        (await db.select(db.transactionsTable).getSingle()).category,
        'food',
      );
      expect((await wallets.getById('jago'))?.balance, 45000);
    },
  );

  test(
    'reconciliation rejects a stale balance and records a confirmed difference',
    () async {
      Future<bool> adjust(int expected) => wallets.adjustBalance(
        walletId: 'jago',
        walletName: 'Jago',
        newBalance: 55000,
        expectedBalance: expected,
        note: 'Uji',
      );
      await expectLater(adjust(40000), throwsStateError);
      expect(await wallets.getBalanceAdjustments('jago'), isEmpty);
      expect(await adjust(50000), isTrue);
      final adjustment = (await wallets.getBalanceAdjustments('jago')).single;
      expect(adjustment.newBalance - adjustment.previousBalance, 5000);
    },
  );
}
