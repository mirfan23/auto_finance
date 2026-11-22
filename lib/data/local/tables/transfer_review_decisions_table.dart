import 'package:drift/drift.dart';

class TransferReviewDecisions extends Table {
  TextColumn get debitId => text()();
  TextColumn get creditId => text()();
  TextColumn get debitSnapshot => text()();
  TextColumn get creditSnapshot => text()();
  TextColumn get transferId => text().nullable()();
  DateTimeColumn get decidedAt => dateTime()();

  @override
  Set<Column> get primaryKey => {debitId, creditId};
}
