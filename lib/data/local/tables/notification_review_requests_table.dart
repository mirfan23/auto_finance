import 'package:drift/drift.dart';

class NotificationReviewRequests extends Table {
  IntColumn get notificationId => integer()();
  TextColumn get payload => text()();

  @override
  Set<Column> get primaryKey => {notificationId};
}
