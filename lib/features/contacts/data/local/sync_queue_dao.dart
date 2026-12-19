import 'package:drift/drift.dart';
import 'app_database.dart';
import 'tables.dart';

part 'sync_queue_dao.g.dart';

@DriftAccessor(tables: [SyncQueue])
class SyncQueueDao extends DatabaseAccessor<AppDatabase>
    with _$SyncQueueDaoMixin {
  SyncQueueDao(super.db);

  Future<int> enqueue(SyncQueueCompanion item) {
    return into(syncQueue).insert(item);
  }

  Future<List<SyncQueueRow>> forContact(String contactId) {
    return (select(syncQueue)
          ..where((t) => t.contactId.equals(contactId))
          ..orderBy([(t) => OrderingTerm.asc(t.id)]))
        .get();
  }

  Future<SyncQueueRow?> nextDue(DateTime now) async {
    final candidates = await (select(syncQueue)
          ..where((t) =>
              t.status.equalsValue(QueueStatus.pending) &
              t.nextRetryAt.isSmallerOrEqualValue(now))
          ..orderBy([(t) => OrderingTerm.asc(t.id)]))
        .get();

    for (final item in candidates) {
      final blocked = await (select(syncQueue)
            ..where((t) =>
                t.contactId.equals(item.contactId) &
                t.status.equalsValue(QueueStatus.failed) &
                t.id.isSmallerThanValue(item.id))
            ..limit(1))
          .getSingleOrNull();
      if (blocked == null) return item;
    }
    return null;
  }

  Future<DateTime?> nextPendingRetryAt() async {
    final items = await (select(syncQueue)
          ..where((t) => t.status.equalsValue(QueueStatus.pending))
          ..orderBy([(t) => OrderingTerm.asc(t.id)]))
        .get();

    DateTime? earliest;
    for (final item in items) {
      final blocked = await (select(syncQueue)
            ..where((t) =>
                t.contactId.equals(item.contactId) &
                t.status.equalsValue(QueueStatus.failed) &
                t.id.isSmallerThanValue(item.id))
            ..limit(1))
          .getSingleOrNull();
      if (blocked != null) continue;
      if (earliest == null || item.nextRetryAt.isBefore(earliest)) {
        earliest = item.nextRetryAt;
      }
    }
    return earliest;
  }

  Future<void> remove(int id) {
    return (delete(syncQueue)..where((t) => t.id.equals(id))).go();
  }

  Future<void> removeAllForContact(String contactId) {
    return (delete(syncQueue)..where((t) => t.contactId.equals(contactId)))
        .go();
  }

  Future<void> updatePayload(int id, String payload) {
    return (update(syncQueue)..where((t) => t.id.equals(id))).write(
      SyncQueueCompanion(payload: Value(payload)),
    );
  }

  Future<void> markRetry(
    int id, {
    required int retryCount,
    required DateTime nextRetryAt,
    String? lastError,
  }) {
    return (update(syncQueue)..where((t) => t.id.equals(id))).write(
      SyncQueueCompanion(
        retryCount: Value(retryCount),
        nextRetryAt: Value(nextRetryAt),
        lastError: Value(lastError),
        status: const Value(QueueStatus.pending),
      ),
    );
  }

  Future<void> markFailed(
    int id, {
    required int retryCount,
    String? lastError,
  }) {
    return (update(syncQueue)..where((t) => t.id.equals(id))).write(
      SyncQueueCompanion(
        retryCount: Value(retryCount),
        lastError: Value(lastError),
        status: const Value(QueueStatus.failed),
      ),
    );
  }

  Future<void> resetFailed(DateTime now) {
    return (update(syncQueue)
            ..where((t) => t.status.equalsValue(QueueStatus.failed)))
        .write(
      SyncQueueCompanion(
        status: const Value(QueueStatus.pending),
        retryCount: const Value(0),
        nextRetryAt: Value(now),
      ),
    );
  }

  Stream<int> watchPendingCount() => _watchCount(QueueStatus.pending);

  Stream<int> watchFailedCount() => _watchCount(QueueStatus.failed);

  Stream<bool> watchFailedDelete(String contactId) {
    final query = select(syncQueue)
      ..where(
        (t) =>
            t.contactId.equals(contactId) &
            t.operation.equalsValue(SyncOperation.delete) &
            t.status.equalsValue(QueueStatus.failed),
      );
    return query.watch().map((rows) => rows.isNotEmpty);
  }

  Future<void> removeFailedForContact(String contactId) {
    return (delete(syncQueue)
          ..where(
            (t) =>
                t.contactId.equals(contactId) &
                t.status.equalsValue(QueueStatus.failed),
          ))
        .go();
  }

  Stream<int> _watchCount(QueueStatus status) {
    final count = syncQueue.id.count();
    final query = selectOnly(syncQueue)
      ..addColumns([count])
      ..where(syncQueue.status.equalsValue(status));
    return query.watchSingle().map((row) => row.read(count) ?? 0);
  }
}
