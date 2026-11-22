import 'package:drift/drift.dart';

class RecurringBills extends Table {
  TextColumn get id => text()();
  TextColumn get name => text()();
  TextColumn get walletId => text().nullable()();
  BoolColumn get monthly => boolean()();
  DateTimeColumn get firstDue => dateTime()();
  IntColumn get estimate => integer()();

  @override
  Set<Column> get primaryKey => {id};
}

class RecurringBillPayments extends Table {
  TextColumn get billId => text()();
  DateTimeColumn get due => dateTime()();
  TextColumn get transactionId => text().unique()();

  @override
  Set<Column> get primaryKey => {billId, due};
}
