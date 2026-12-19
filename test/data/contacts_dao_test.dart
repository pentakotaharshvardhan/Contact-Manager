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
    String lastName = 'Lovelace',
    String email = 'ada@example.com',
    String phone = '1234567890',
    String company = '',
    String city = '',
  }) {
    return ContactRow(
      id: id,
      remoteId: null,
      firstName: firstName,
      lastName: lastName,
      email: email,
      phone: phone,
      avatarUrl: '',
      company: company,
      city: city,
      bloodGroup: '',
      syncStatus: status,
      isLocallyModified: false,
      isDeleted: false,
      updatedAt: DateTime(2024, 1, 1),
    );
  }

  Future<List<ContactRow>> search(String query) {
    return db.contactsDao.watchAll(query).first;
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

  test('search matches email, phone, company and city', () async {
    await db.contactsDao.insertLocal(
      buildRow(
        'r_1',
        firstName: 'Grace',
        lastName: 'Hopper',
        email: 'grace@navy.mil',
        phone: '5559876543',
        company: 'COBOL Labs',
        city: 'New York',
      ),
    );

    expect((await search('grace@navy.mil')).single.id, 'r_1');
    expect((await search('555987')).single.id, 'r_1');
    expect((await search('cobol')).single.id, 'r_1');
    expect((await search('new york')).single.id, 'r_1');
  });

  test('search is case-insensitive', () async {
    await db.contactsDao.insertLocal(buildRow('r_1'));

    expect((await search('ADA')).single.id, 'r_1');
    expect((await search('lovelace')).single.id, 'r_1');
  });

  test('search supports multi-word queries across first and last name', () async {
    await db.contactsDao.insertLocal(
      buildRow('r_1', firstName: 'Mina', lastName: 'Patel'),
    );
    await db.contactsDao.insertLocal(
      buildRow('r_2', firstName: 'Grace', lastName: 'Hopper'),
    );

    expect((await search('mina patel')).single.id, 'r_1');
    expect((await search('patel mina')).single.id, 'r_1');
  });

  test('search excludes soft-deleted rows', () async {
    await db.contactsDao.insertLocal(buildRow('r_1'));
    await db.contactsDao.markDeleted('r_1', deleted: true);

    expect(await search('Ada'), isEmpty);
  });

  test('search returns empty when nothing matches', () async {
    await db.contactsDao.insertLocal(buildRow('r_1'));

    expect(await search('zzzz'), isEmpty);
  });
}
