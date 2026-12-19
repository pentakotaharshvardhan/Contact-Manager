import 'package:drift/drift.dart';
import '../../domain/entities/sync_status.dart';
import 'contacts_dao.dart';
import 'sync_queue_dao.dart';
import 'tables.dart';

part 'app_database.g.dart';

@DriftDatabase(
  tables: [Contacts, SyncQueue],
  daos: [ContactsDao, SyncQueueDao],
)
class AppDatabase extends _$AppDatabase {
  AppDatabase(super.e);

  @override
  int get schemaVersion => 2;

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onCreate: (m) => m.createAll(),
    onUpgrade: (m, from, to) async {
      if (from < 2) {
        await m.addColumn(contacts, contacts.isLocallyModified);
      }
    },
  );
}
