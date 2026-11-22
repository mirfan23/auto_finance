import 'dart:convert';
import 'dart:io';

import 'package:auto_finance/data/local/database/app_database.dart';
import 'package:auto_finance/features/notification/application/providers/notification_attention_provider.dart';
import 'package:auto_finance/features/notification/domain/entities/received_notification.dart';
import 'package:auto_finance/features/transaction/data/dao/transaction_dao.dart';
import 'package:auto_finance/features/transaction/domain/entities/transaction.dart';
import 'package:auto_finance/features/transaction/domain/entities/transaction_categories.dart';
import 'package:auto_finance/features/transaction/domain/entities/transaction_type.dart';
import 'package:auto_finance/features/wallet/data/dao/wallet_dao.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late AppDatabase db;
  late TransactionDao dao;
  late WalletDao wallets;
  final time = DateTime(2026, 11, 17, 7, 51);
  final debit = Transaction(
    id: 'notification_123',
    bank: 'Jago',
    fromWallet: 'source',
    amount: 350000,
    type: TransactionType.expense,
    category: TransactionCategory.other,
    rawText: 'Pesan keluar',
    time: time,
  );
  final credit = debit.copyWith(
    id: 'notification_124',
    bank: 'BCA',
    fromWallet: null,
    toWallet: 'destination',
    type: TransactionType.income,
    rawText: 'Pesan masuk',
    time: time.add(const Duration(seconds: 30)),
  );

  setUp(() async {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    dao = TransactionDao(db);
    wallets = WalletDao(db);
    await wallets.insert(
      id: 'source',
      name: 'Sumber',
      bank: 'Jago',
      balance: 400000,
    );
    await wallets.insert(
      id: 'destination',
      name: 'Tujuan',
      bank: 'BCA',
      balance: 650000,
    );
    await dao.insert(debit);
    await dao.insert(credit);
  });
  tearDown(() => db.close());

  Future<void> merge() =>
      dao.mergeReviewedTransfer(expectedDebit: debit, expectedCredit: credit);

  test(
    'merges both ledger rows without affecting either wallet and preserves source texts',
    () async {
      await merge();
      final row = (await dao.getAll()).single;
      expect(row.type, 'transfer');
      expect(row.amount, 350000);
      expect(row.fromWallet, 'source');
      expect(row.toWallet, 'destination');
      expect(row.rawText, contains(debit.rawText));
      expect(row.rawText, contains(credit.rawText));
      expect((await wallets.getById('source'))?.balance, 400000);
      expect((await wallets.getById('destination'))?.balance, 650000);
      expect(await dao.isNotificationInReviewedTransfer(123), isTrue);
      expect(await dao.isNotificationInReviewedTransfer(124), isTrue);
      expect(await dao.isNotificationInReviewedTransfer(12), isFalse);
      final decision = (await dao.watchTransferDecisions().first).single;
      expect(decision.transferId, row.id);
      expect(
        Transaction.fromJson(
          jsonDecode(decision.debitSnapshot) as Map<String, dynamic>,
        ),
        debit,
      );
      expect(
        Transaction.fromJson(
          jsonDecode(decision.creditSnapshot) as Map<String, dynamic>,
        ),
        credit,
      );
      await expectLater(merge(), throwsStateError);
      expect((await dao.getAll()).length, 1);
    },
  );

  test(
    'both stored notification messages map to the merged transfer',
    () async {
      await merge();
      final row = (await dao.getAll()).single;
      final transfer = Transaction(
        id: row.id,
        bank: row.bank,
        fromWallet: row.fromWallet,
        toWallet: row.toWallet,
        amount: row.amount,
        type: TransactionType.transfer,
        category: TransactionCategory.transfer,
        rawText: row.rawText,
        time: row.time,
      );
      for (final leg in [debit, credit]) {
        final original = ReceivedNotification(
          id: int.parse(leg.id.split('_').last),
          packageName: 'test',
          title: '',
          text: leg.rawText,
          timestamp: leg.time.millisecondsSinceEpoch,
          processed: true,
        );
        expect(findNotificationTransaction(original, [transfer]), transfer);
      }
    },
  );

  test(
    'a stale preview or a payment linked to a recurring bill cannot remove transactions',
    () async {
      await expectLater(
        dao.mergeReviewedTransfer(
          expectedDebit: debit.copyWith(amount: 1),
          expectedCredit: credit,
        ),
        throwsStateError,
      );
      await db
          .into(db.recurringBillPayments)
          .insert(
            RecurringBillPaymentsCompanion.insert(
              billId: 'internet',
              due: time,
              transactionId: debit.id,
            ),
          );
      await expectLater(merge(), throwsStateError);
      expect(
        (await dao.getAll()).map((row) => row.id),
        unorderedEquals([debit.id, credit.id]),
      );
      expect(
        (await db.select(db.recurringBillPayments).getSingle()).transactionId,
        debit.id,
      );
    },
  );
  test('rejection preserves both transactions and blocks replay', () async {
    await dao.rejectReviewedTransfer(debit, credit);
    final row = (await dao.watchTransferDecisions().first).single;
    expect(row.transferId, isNull);
    expect((await dao.getAll()).length, 2);
    expect((await wallets.getById('source'))?.balance, 400000);
    await expectLater(
      dao.rejectReviewedTransfer(debit, credit),
      throwsStateError,
    );
    await expectLater(merge(), throwsStateError);
    expect((await dao.watchTransferDecisions().first).length, 1);
  });

  test(
    'schema 26 upgrade preserves existing balance and transactions',
    () async {
      final dir = await Directory.systemTemp.createTemp(
        'auto_finance_migration_',
      );
      addTearDown(() => dir.delete(recursive: true));
      final file = File('${dir.path}/finance.db');
      final legacy = AppDatabase.forTesting(NativeDatabase(file));
      await WalletDao(
        legacy,
      ).insert(id: 'source', name: 'Sumber', bank: 'Jago', balance: 400000);
      await TransactionDao(legacy).insert(debit);
      await legacy.customStatement('DROP TABLE notification_review_requests');
      await legacy.customStatement('DROP TABLE transfer_review_decisions');
      await legacy.customStatement('PRAGMA user_version = 26');
      await legacy.close();

      final upgraded = AppDatabase.forTesting(NativeDatabase(file));
      addTearDown(upgraded.close);
      expect((await WalletDao(upgraded).getById('source'))?.balance, 400000);
      expect((await TransactionDao(upgraded).getAll()).single.id, debit.id);
      expect(
        await TransactionDao(upgraded).watchTransferDecisions().first,
        isEmpty,
      );
    },
  );
  test(
    'schema 27 upgrade keeps transfer decisions and adds review requests',
    () async {
      final dir = await Directory.systemTemp.createTemp(
        'auto_finance_review_migration_',
      );
      addTearDown(() => dir.delete(recursive: true));
      final file = File('${dir.path}/finance.db');
      final previous = AppDatabase.forTesting(NativeDatabase(file));
      final previousDao = TransactionDao(previous);
      await previousDao.insert(debit);
      await previousDao.insert(credit);
      await previousDao.rejectReviewedTransfer(debit, credit);
      await previous.customStatement('DROP TABLE notification_review_requests');
      await previous.customStatement('PRAGMA user_version = 27');
      await previous.close();

      final updated = AppDatabase.forTesting(NativeDatabase(file));
      addTearDown(updated.close);
      final updatedDao = TransactionDao(updated);
      expect(
        (await updatedDao.watchTransferDecisions().first).single.debitId,
        debit.id,
      );
      expect(await updatedDao.watchNotificationReviewRequests().first, isEmpty);
      expect((await updatedDao.getAll()).length, 2);
    },
  );
}
