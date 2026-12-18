import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:contacts_manager/features/contacts/data/local/app_database.dart';
import 'package:contacts_manager/features/contacts/domain/entities/sync_status.dart';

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

  ContactRow buildRow(
    String id, {
    SyncStatus status = SyncStatus.synced,
    String firstName = 'Ada',
  }) {
    return ContactRow(
      id: id,
      remoteId: null,
      firstName: firstName,
      lastName: 'Lovelace',
      email: 'ada@example.com',
      phone: '1234567890',
      avatarUrl: '',
      company: '',
      city: '',
      bloodGroup: '',
      syncStatus: status,
      isDeleted: false,
      updatedAt: DateTime(2024, 1, 1),
    );
  }

  test('watchAll emits on insert', () async {
    final expectation = expectLater(
      db.contactsDao.watchAll('').map((rows) => rows.length),
      emitsInOrder([0, 1]),
    );
    await pumpEventQueue();

    await db.contactsDao.insertLocal(buildRow('r_1'));

    await expectation;
  });

  test('upsertFromServer does not overwrite a pending row', () async {
    await db.contactsDao.insertLocal(
      buildRow('r_1', status: SyncStatus.pending, firstName: 'Local'),
    );

    await db.contactsDao.upsertFromServer([
      buildRow('r_1', status: SyncStatus.synced, firstName: 'Server'),
    ]);

    final stored = await db.contactsDao.getById('r_1');
    expect(stored!.firstName, 'Local');
  });
}
