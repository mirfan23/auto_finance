import 'dart:convert';
import 'dart:math' as math;

import 'package:auto_finance/core/helpers/merchant_name_helper.dart';
import 'package:auto_finance/data/local/database/app_database.dart';
import 'package:auto_finance/features/analytics/domain/recurring_payments.dart';
import 'package:drift/drift.dart';

String recurringBillId(RecurringPayment payment) => jsonEncode([
  MerchantNameHelper.normalize(payment.name),
  payment.walletId,
  payment.monthly,
]);

class ConfirmedBill {
  const ConfirmedBill(this.bill, this.paid);

  final RecurringBill bill;
  final Map<DateTime, String> paid;

  DateTime _dueAt(int cycle) {
    final anchor = bill.firstDue;
    if (cycle == 0) return anchor;
    if (!bill.monthly) {
      return DateTime(anchor.year, anchor.month, anchor.day + cycle * 7);
    }
    final month = DateTime(anchor.year, anchor.month + cycle);
    final lastDay = DateTime(month.year, month.month + 1, 0).day;
    return DateTime(month.year, month.month, math.min(anchor.day, lastDay));
  }

  DateTime get nextDue {
    var cycle = 0;
    while (paid.containsKey(_dueAt(cycle))) {
      cycle++;
    }
    return _dueAt(cycle);
  }

  Iterable<DateTime> unpaidDatesBefore(DateTime end) sync* {
    for (var cycle = 0; ; cycle++) {
      final due = _dueAt(cycle);
      if (!due.isBefore(end)) return;
      if (!paid.containsKey(due)) yield due;
    }
  }

  MapEntry<DateTime, String>? get lastPayment =>
      paid.entries.fold<MapEntry<DateTime, String>?>(
        null,
        (last, entry) =>
            last == null || entry.key.isAfter(last.key) ? entry : last,
      );
}

bool isDueThisWeek(DateTime due, DateTime now) {
  final monday = DateTime(now.year, now.month, now.day - now.weekday + 1);
  final nextMonday = DateTime(monday.year, monday.month, monday.day + 7);
  return !due.isBefore(monday) && due.isBefore(nextMonday);
}

class RecurringBillDao {
  const RecurringBillDao(this.db);

  final AppDatabase db;

  JoinedSelectStatement<HasResultSet, dynamic> _withPayments() {
    final bills = db.recurringBills;
    final payments = db.recurringBillPayments;
    final transactions = db.transactionsTable;
    return db.select(bills).join([
      leftOuterJoin(payments, payments.billId.equalsExp(bills.id)),
      leftOuterJoin(
        transactions,
        transactions.id.equalsExp(payments.transactionId) &
            transactions.type.equals('expense'),
      ),
    ]);
  }

  List<ConfirmedBill> _read(List<TypedResult> rows) {
    final result = <String, ConfirmedBill>{};
    for (final row in rows) {
      final bill = row.readTable(db.recurringBills);
      final entry = result.putIfAbsent(bill.id, () => ConfirmedBill(bill, {}));
      final payment = row.readTableOrNull(db.recurringBillPayments);
      final linked = row.readTableOrNull(db.transactionsTable);
      if (payment != null && linked != null) {
        entry.paid[payment.due] = payment.transactionId;
      }
    }
    return result.values.toList()
      ..sort((a, b) => a.nextDue.compareTo(b.nextDue));
  }

  Stream<List<ConfirmedBill>> watchAll() => _withPayments().watch().map(_read);

  Future<void> confirm(RecurringPayment payment) async {
    await create(payment);
  }

  Future<bool> create(RecurringPayment payment) async {
    final due = payment.nextDate;
    final inserted = await db
        .into(db.recurringBills)
        .insertReturningOrNull(
          RecurringBillsCompanion.insert(
            id: recurringBillId(payment),
            name: payment.name,
            walletId: Value(payment.walletId),
            monthly: payment.monthly,
            firstDue: DateTime(due.year, due.month, due.day),
            estimate: payment.estimate,
          ),
          mode: InsertMode.insertOrIgnore,
        );
    return inserted != null;
  }

  Future<void> linkPayment({
    required String billId,
    required DateTime due,
    required String transactionId,
  }) => db.transaction(() async {
    final bills = _read(
      await (_withPayments()..where(db.recurringBills.id.equals(billId))).get(),
    );
    if (bills.isEmpty || bills.single.nextDue != due) {
      throw StateError(
        'Periode tagihan sudah berubah. Buka kembali daftar transaksi.',
      );
    }
    final transaction =
        await (db.select(db.transactionsTable)..where(
              (table) =>
                  table.id.equals(transactionId) & table.type.equals('expense'),
            ))
            .getSingleOrNull();
    if (transaction == null)
      throw StateError('Transaksi pengeluaran tidak ditemukan.');
    final existing =
        await (db.select(db.recurringBillPayments)
              ..where((table) => table.transactionId.equals(transactionId)))
            .getSingleOrNull();
    if (existing != null)
      throw StateError('Transaksi sudah dikaitkan ke tagihan.');
    await db
        .into(db.recurringBillPayments)
        .insertOnConflictUpdate(
          RecurringBillPaymentsCompanion.insert(
            billId: billId,
            due: due,
            transactionId: transactionId,
          ),
        );
  });

  Future<void> unlinkPayment(String billId, DateTime due) async {
    await (db.delete(db.recurringBillPayments)..where(
          (table) => table.billId.equals(billId) & table.due.equals(due),
        ))
        .go();
  }
}
