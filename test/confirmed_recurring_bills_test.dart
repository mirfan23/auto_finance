import 'dart:io';

import 'package:auto_finance/data/local/database/app_database.dart';
import 'package:auto_finance/features/analytics/data/recurring_bill_dao.dart';
import 'package:auto_finance/features/analytics/domain/recurring_payments.dart';
import 'package:auto_finance/features/wallet/data/dao/wallet_dao.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

RecurringPayment suggestion(String name, DateTime due, {bool monthly = true}) =>
    (
      name: name,
      walletId: 'jago',
      monthly: monthly,
      nextDate: due,
      estimate: 5000,
    );

Future<void> addTransaction(
  AppDatabase db,
  String id, {
  String type = 'expense',
}) => db
    .into(db.transactionsTable)
    .insert(
      TransactionsTableCompanion.insert(
        id: id,
        bank: 'Jago',
        amount: 5000,
        type: type,
        category: 'bills',
        rawText: 'Pembayaran internet',
        time: DateTime(2026, 1, 31),
      ),
    );

void main() {
  late AppDatabase db;
  late RecurringBillDao dao;

  setUp(() {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    dao = RecurringBillDao(db);
  });
  tearDown(() => db.close());

  test(
    'confirm is idempotent and linked expenses advance a monthly bill',
    () async {
      final first = DateTime(2026, 1, 31);
      final payment = suggestion('Internet', first);
      final id = recurringBillId(payment);
      final wallets = WalletDao(db);
      await wallets.insert(
        id: 'jago',
        name: 'Jago',
        bank: 'Jago',
        balance: 30000,
      );
      await dao.confirm(payment);
      await dao.confirm(suggestion('Internet', DateTime(2026, 2, 28)));
      await addTransaction(db, 'one');
      await addTransaction(db, 'two');
      await dao.linkPayment(billId: id, due: first, transactionId: 'one');
      final february = (await dao.watchAll().first).single;
      expect(february.nextDue, DateTime(2026, 2, 28));
      expect(february.lastPayment?.value, 'one');
      await dao.linkPayment(
        billId: id,
        due: february.nextDue,
        transactionId: 'two',
      );
      expect(
        (await dao.watchAll().first).single.nextDue,
        DateTime(2026, 3, 31),
      );
      expect((await wallets.getById('jago'))?.balance, 30000);
    },
  );

  test('rejects reused expenses, income and stale cycles', () async {
    final due = DateTime(2026, 11, 19);
    final first = suggestion('Internet', due);
    final second = suggestion('Ponsel', due);
    await dao.confirm(first);
    await dao.confirm(second);
    await addTransaction(db, 'expense');
    await addTransaction(db, 'income', type: 'income');
    await dao.linkPayment(
      billId: recurringBillId(first),
      due: due,
      transactionId: 'expense',
    );
    await expectLater(
      dao.linkPayment(
        billId: recurringBillId(second),
        due: due,
        transactionId: 'expense',
      ),
      throwsStateError,
    );
    await expectLater(
      dao.linkPayment(
        billId: recurringBillId(second),
        due: due,
        transactionId: 'income',
      ),
      throwsStateError,
    );
    await expectLater(
      dao.linkPayment(
        billId: recurringBillId(first),
        due: due,
        transactionId: 'income',
      ),
      throwsStateError,
    );
  });

  test(
    'deleting a linked transaction reopens the cycle and the link can be replaced',
    () async {
      final due = DateTime(2026, 11, 19);
      final payment = suggestion('Internet', due, monthly: false);
      final id = recurringBillId(payment);
      await dao.confirm(payment);
      await addTransaction(db, 'original');
      await dao.linkPayment(billId: id, due: due, transactionId: 'original');
      await db.delete(db.transactionsTable).go();
      expect((await dao.watchAll().first).single.nextDue, due);
      await addTransaction(db, 'replacement');
      await dao.linkPayment(billId: id, due: due, transactionId: 'replacement');
      expect(
        (await dao.watchAll().first).single.nextDue,
        DateTime(2026, 11, 26),
      );
      await dao.unlinkPayment(id, due);
      expect((await dao.watchAll().first).single.nextDue, due);
    },
  );

  test('weekly section uses Monday through Sunday', () {
    final thursday = DateTime(2026, 11, 19);
    expect(isDueThisWeek(DateTime(2026, 11, 16), thursday), isTrue);
    expect(isDueThisWeek(DateTime(2026, 11, 22), thursday), isTrue);
    expect(isDueThisWeek(DateTime(2026, 11, 23), thursday), isFalse);
    expect(isDueThisWeek(DateTime(2026, 11, 15), thursday), isFalse);
  });

  test('upgrade from 25 preserves existing transactions', () async {
    final dir = Directory.systemTemp.createTempSync('af-bill-migration');
    final file = File('${dir.path}/db.sqlite');
    try {
      final before = AppDatabase.forTesting(NativeDatabase(file));
      await addTransaction(before, 'existing');
      await before.customStatement('DROP TABLE recurring_bill_payments');
      await before.customStatement('DROP TABLE recurring_bills');
      await before.customStatement('PRAGMA user_version = 25');
      await before.close();

      final migrated = AppDatabase.forTesting(NativeDatabase(file));
      try {
        expect(
          (await migrated.select(migrated.transactionsTable).getSingle()).id,
          'existing',
        );
        final newDao = RecurringBillDao(migrated);
        await newDao.confirm(suggestion('Internet', DateTime(2026, 11, 19)));
        expect((await newDao.watchAll().first).single.bill.name, 'Internet');
      } finally {
        await migrated.close();
      }
    } finally {
      dir.deleteSync(recursive: true);
    }
  });
}
