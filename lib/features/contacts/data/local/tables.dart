import 'package:drift/drift.dart';
import '../../domain/entities/sync_status.dart';

enum SyncOperation { create, update, delete }

enum QueueStatus { pending, failed }

@DataClassName('ContactRow')
class Contacts extends Table {
  TextColumn get id => text()();
  IntColumn get remoteId => integer().nullable()();
  TextColumn get firstName => text()();
  TextColumn get lastName => text()();
  TextColumn get email => text()();
  TextColumn get phone => text()();
  TextColumn get avatarUrl => text()();
  TextColumn get company => text()();
  TextColumn get city => text()();
  TextColumn get bloodGroup => text()();
  TextColumn get syncStatus => textEnum<SyncStatus>()();
  BoolColumn get isLocallyModified =>
      boolean().withDefault(const Constant(false))();
  BoolColumn get isDeleted => boolean().withDefault(const Constant(false))();
  DateTimeColumn get updatedAt => dateTime()();

  @override
  Set<Column> get primaryKey => {id};
}

@DataClassName('SyncQueueRow')
class SyncQueue extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get contactId => text()();
  TextColumn get operation => textEnum<SyncOperation>()();
  TextColumn get payload => text()();
  IntColumn get retryCount => integer().withDefault(const Constant(0))();
  DateTimeColumn get nextRetryAt => dateTime()();
  TextColumn get lastError => text().nullable()();
  TextColumn get status => textEnum<QueueStatus>()();
}
