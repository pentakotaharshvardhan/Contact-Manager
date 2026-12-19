import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:contacts_manager/features/contacts/data/local/app_database.dart';
import 'package:contacts_manager/features/contacts/data/local/tables.dart';

void main() {
  late AppDatabase db;

  setUp(() {
    db = AppDatabase(
      DatabaseConnection(
        NativeDatabase.memory(),
        closeStreamsSynchronously: true,
      ),
    );
  });

  tearDown(() async {
    await db.close();
  });

  SyncQueueCompanion buildItem({
    required String contactId,
    required DateTime nextRetryAt,
    QueueStatus status = QueueStatus.pending,
  }) {
    return SyncQueueCompanion.insert(
      contactId: contactId,
      operation: SyncOperation.create,
      payload: '{}',
      nextRetryAt: nextRetryAt,
      status: status,
    );
  }

  test('nextDue returns the oldest due pending item', () async {
    final now = DateTime(2024, 1, 1, 0, 0, 10);
    final first = await db.syncQueueDao.enqueue(
      buildItem(
        contactId: 'r_1',
        nextRetryAt: DateTime(2024, 1, 1, 0, 0, 5),
      ),
    );
    await db.syncQueueDao.enqueue(
      buildItem(
        contactId: 'r_2',
        nextRetryAt: DateTime(2024, 1, 1, 0, 0, 8),
      ),
    );

    final due = await db.syncQueueDao.nextDue(now);

    expect(due!.id, first);
  });

  test('nextDue skips an item blocked by an earlier failed item', () async {
    final now = DateTime(2024, 1, 1, 0, 0, 10);
    await db.syncQueueDao.enqueue(
      buildItem(
        contactId: 'r_1',
        nextRetryAt: DateTime(2024, 1, 1, 0, 0, 1),
        status: QueueStatus.failed,
      ),
    );
    await db.syncQueueDao.enqueue(
      buildItem(
        contactId: 'r_1',
        nextRetryAt: DateTime(2024, 1, 1, 0, 0, 2),
      ),
    );
    final other = await db.syncQueueDao.enqueue(
      buildItem(
        contactId: 'r_2',
        nextRetryAt: DateTime(2024, 1, 1, 0, 0, 3),
      ),
    );

    final due = await db.syncQueueDao.nextDue(now);

    expect(due!.id, other);
  });

  test('watchFailedDelete tracks failed delete items for a contact', () async {
    final values = <bool>[];
    final subscription =
        db.syncQueueDao.watchFailedDelete('r_1').listen(values.add);
    await pumpEventQueue();

    await db.syncQueueDao.enqueue(
      SyncQueueCompanion.insert(
        contactId: 'r_1',
        operation: SyncOperation.delete,
        payload: '{}',
        nextRetryAt: DateTime(2024, 1, 1),
        status: QueueStatus.failed,
      ),
    );
    await pumpEventQueue();
    await db.syncQueueDao.removeFailedForContact('r_1');
    await pumpEventQueue();

    expect(values, [false, true, false]);
    await subscription.cancel();
  });
}
