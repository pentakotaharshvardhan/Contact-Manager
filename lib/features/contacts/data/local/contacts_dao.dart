import 'package:drift/drift.dart';
import '../../domain/entities/sync_status.dart';
import 'app_database.dart';
import 'tables.dart';

part 'contacts_dao.g.dart';

@DriftAccessor(tables: [Contacts])
class ContactsDao extends DatabaseAccessor<AppDatabase>
    with _$ContactsDaoMixin {
  ContactsDao(super.db);

  Stream<List<ContactRow>> watchAll(String query) {
    final tokens = query
        .trim()
        .split(RegExp(r'\s+'))
        .where((token) => token.isNotEmpty)
        .toList();
    final stream = select(contacts)
      ..where((t) {
        Expression<bool> predicate = t.isDeleted.equals(false);
        for (final token in tokens) {
          final pattern = '%$token%';
          final match = t.firstName.like(pattern) |
              t.lastName.like(pattern) |
              t.email.like(pattern) |
              t.phone.like(pattern) |
              t.company.like(pattern) |
              t.city.like(pattern);
          predicate = predicate & match;
        }
        return predicate;
      })
      ..orderBy([
        (t) => OrderingTerm.asc(t.firstName),
        (t) => OrderingTerm.asc(t.lastName),
      ]);
    return stream.watch();
  }

  Stream<ContactRow?> watchById(String id) {
    return (select(contacts)..where((t) => t.id.equals(id))).watchSingleOrNull();
  }

  Future<ContactRow?> getById(String id) {
    return (select(contacts)..where((t) => t.id.equals(id))).getSingleOrNull();
  }

  Future<void> upsertFromServer(List<ContactRow> rows) {
    return transaction(() async {
      for (final row in rows) {
        final existing = await getById(row.id);
        if (existing != null &&
            (existing.syncStatus != SyncStatus.synced ||
                existing.isLocallyModified)) {
          continue;
        }
        await into(contacts).insertOnConflictUpdate(row.toCompanion(false));
      }
    });
  }

  Future<void> insertLocal(ContactRow row) {
    return into(contacts).insert(row.toCompanion(false));
  }

  Future<void> updateRow(ContactRow row) {
    return update(contacts).replace(row);
  }

  Future<void> markDeleted(String id, {required bool deleted}) {
    return (update(contacts)..where((t) => t.id.equals(id))).write(
      ContactsCompanion(isDeleted: Value(deleted)),
    );
  }

  Future<void> hardDelete(String id) {
    return (delete(contacts)..where((t) => t.id.equals(id))).go();
  }

  Future<int> countServerRows() async {
    final count = contacts.id.count();
    final query = selectOnly(contacts)
      ..addColumns([count])
      ..where(contacts.remoteId.isNotNull());
    final row = await query.getSingle();
    return row.read(count) ?? 0;
  }
}
