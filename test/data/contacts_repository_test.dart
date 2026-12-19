import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:contacts_manager/core/error/failures.dart';
import 'package:contacts_manager/core/network/connectivity_service.dart';
import 'package:contacts_manager/features/contacts/data/local/app_database.dart';
import 'package:contacts_manager/features/contacts/data/local/tables.dart';
import 'package:contacts_manager/features/contacts/data/mappers/contact_mapper.dart';
import 'package:contacts_manager/features/contacts/data/models/user_dto.dart';
import 'package:contacts_manager/features/contacts/data/remote/contacts_remote_data_source.dart';
import 'package:contacts_manager/features/contacts/data/repositories/contacts_repository_impl.dart';
import 'package:contacts_manager/features/contacts/data/sync/sync_engine.dart';
import 'package:contacts_manager/features/contacts/domain/entities/contact_draft.dart';
import 'package:contacts_manager/features/contacts/domain/entities/sync_status.dart';

class MockRemoteDataSource extends Mock implements ContactsRemoteDataSource {}

class MockConnectivityService extends Mock implements ConnectivityService {}

class MockSyncEngine extends Mock implements SyncEngine {}

void main() {
  late AppDatabase db;
  late MockRemoteDataSource remoteDataSource;
  late MockConnectivityService connectivityService;
  late MockSyncEngine syncEngine;
  late ContactsRepositoryImpl repository;

  setUp(() {
    registerFallbackValue('');
    db = AppDatabase(
      DatabaseConnection(
        NativeDatabase.memory(),
        closeStreamsSynchronously: true,
      ),
    );
    remoteDataSource = MockRemoteDataSource();
    connectivityService = MockConnectivityService();
    syncEngine = MockSyncEngine();

    when(() => syncEngine.triggerSync()).thenAnswer((_) async {});

    repository = ContactsRepositoryImpl(
      contactsDao: db.contactsDao,
      syncQueueDao: db.syncQueueDao,
      remoteDataSource: remoteDataSource,
      connectivityService: connectivityService,
      syncEngine: syncEngine,
    );
  });

  tearDown(() async {
    await db.close();
  });

  test('create inserts local contact and enqueues sync operation', () async {
    const draft = ContactDraft(
      firstName: 'Alice',
      lastName: 'Smith',
      email: 'alice@example.com',
      phone: '123456789',
    );

    await repository.create(draft);

    final contacts = await db.contactsDao.watchAll('').first;
    expect(contacts.length, 1);
    expect(contacts.first.firstName, 'Alice');

    verify(() => syncEngine.triggerSync()).called(1);
  });

  test(
    'fetchNextPage stores contacts and emits them from the local stream',
    () async {
      when(
        () => connectivityService.hasConnection,
      ).thenAnswer((_) async => true);
      when(() => remoteDataSource.getContacts(limit: 20, skip: 0)).thenAnswer(
        (_) async => const ContactsPage(
          users: [
            UserDto(
              id: 42,
              firstName: 'Ada',
              lastName: 'Lovelace',
              email: 'ada@example.com',
              phone: '1234567890',
              avatarUrl: '',
              company: 'Analytical Engines',
              city: 'London',
              bloodGroup: '',
            ),
          ],
          total: 1,
        ),
      );

      final hasMore = await repository.fetchNextPage();
      final contacts = await repository.watchContacts('').first;

      expect(hasMore, isFalse);
      expect(contacts, hasLength(1));
      expect(contacts.single.fullName, 'Ada Lovelace');
      expect(contacts.single.remoteId, 42);
    },
  );

  test(
    'failed next page keeps stored rows and retries with the same skip',
    () async {
      when(
        () => connectivityService.hasConnection,
      ).thenAnswer((_) async => true);
      when(() => remoteDataSource.getContacts(limit: 20, skip: 0)).thenAnswer(
        (_) async => const ContactsPage(
          users: [
            UserDto(
              id: 1,
              firstName: 'Ada',
              lastName: 'Lovelace',
              email: 'ada@example.com',
              phone: '1234567890',
              avatarUrl: '',
              company: 'Analytical Engines',
              city: 'London',
              bloodGroup: '',
            ),
          ],
          total: 40,
        ),
      );
      var nextPageAttempts = 0;
      when(() => remoteDataSource.getContacts(limit: 20, skip: 1)).thenAnswer((
        _,
      ) async {
        nextPageAttempts++;
        if (nextPageAttempts == 1) throw const NetworkFailure();
        return const ContactsPage(
          users: [
            UserDto(
              id: 2,
              firstName: 'Grace',
              lastName: 'Hopper',
              email: 'grace@example.com',
              phone: '1234567890',
              avatarUrl: '',
              company: 'Navy',
              city: 'Arlington',
              bloodGroup: '',
            ),
          ],
          total: 40,
        );
      });

      expect(await repository.fetchNextPage(), isTrue);
      expect(await db.contactsDao.countServerRows(), 1);

      await expectLater(
        repository.fetchNextPage(),
        throwsA(isA<NetworkFailure>()),
      );

      expect(await db.contactsDao.countServerRows(), 1);
      expect(await db.contactsDao.watchAll('').first, hasLength(1));

      expect(await repository.fetchNextPage(), isTrue);
      expect(await db.contactsDao.countServerRows(), 2);
      expect(await db.contactsDao.watchAll('').first, hasLength(2));
      verify(() => remoteDataSource.getContacts(limit: 20, skip: 1)).called(2);
    },
  );

  test('searchRemote does nothing when offline', () async {
    when(
      () => connectivityService.hasConnection,
    ).thenAnswer((_) async => false);

    await repository.searchRemote('ada');

    verifyNever(() => remoteDataSource.searchContacts(any()));
    expect(await db.contactsDao.watchAll('').first, isEmpty);
  });

  test('searchRemote upserts matching users when online', () async {
    when(() => connectivityService.hasConnection).thenAnswer((_) async => true);
    when(() => remoteDataSource.searchContacts('ada')).thenAnswer(
      (_) async => const [
        UserDto(
          id: 7,
          firstName: 'Ada',
          lastName: 'Lovelace',
          email: 'ada@example.com',
          phone: '1234567890',
          avatarUrl: '',
          company: 'Analytical Engines',
          city: 'London',
          bloodGroup: '',
        ),
      ],
    );

    await repository.searchRemote('ada');

    final contacts = await repository.watchContacts('ada').first;
    expect(contacts, hasLength(1));
    expect(contacts.single.remoteId, 7);
    expect(contacts.single.fullName, 'Ada Lovelace');
  });

  test('searchRemote ignores an empty query', () async {
    when(() => connectivityService.hasConnection).thenAnswer((_) async => true);

    await repository.searchRemote('   ');

    verifyNever(() => remoteDataSource.searchContacts(any()));
  });

  test('create then edit compacts into one create with latest data', () async {
    await repository.create(
      const ContactDraft(
        firstName: 'Alice',
        lastName: 'Smith',
        email: 'alice@example.com',
        phone: '123456789',
      ),
    );
    final created = (await db.contactsDao.watchAll('').first).single;

    await repository.update(
      created.toEntity().copyWith(firstName: 'Alicia', city: 'Paris'),
    );

    final queue = await db.syncQueueDao.forContact(created.id);
    expect(queue, hasLength(1));
    expect(queue.single.operation, SyncOperation.create);
    final payload = jsonDecode(queue.single.payload) as Map<String, dynamic>;
    expect(payload['firstName'], 'Alicia');
    expect((payload['address'] as Map<String, dynamic>)['city'], 'Paris');
    final stored = await db.contactsDao.getById(created.id);
    expect(stored!.firstName, 'Alicia');
  });

  test('create then delete leaves an empty queue and no row', () async {
    await repository.create(
      const ContactDraft(
        firstName: 'Alice',
        lastName: 'Smith',
        email: 'alice@example.com',
        phone: '123456789',
      ),
    );
    final created = (await db.contactsDao.watchAll('').first).single;

    await repository.delete(created.id);

    expect(await db.contactsDao.getById(created.id), equals(null));
    expect(await db.syncQueueDao.forContact(created.id), isEmpty);
  });

  test('update then delete compacts into one delete', () async {
    final row = ContactRow(
      id: 'r_42',
      remoteId: 42,
      firstName: 'Grace',
      lastName: 'Hopper',
      email: 'grace@example.com',
      phone: '5559876543',
      avatarUrl: '',
      company: 'Navy',
      city: 'Arlington',
      bloodGroup: '',
      syncStatus: SyncStatus.synced,
      isLocallyModified: true,
      isDeleted: false,
      updatedAt: DateTime(2024, 1, 1),
    );
    await db.contactsDao.insertLocal(row);

    await repository.update(row.toEntity().copyWith(firstName: 'Admiral'));
    await repository.delete(row.id);

    final queue = await db.syncQueueDao.forContact(row.id);
    expect(queue, hasLength(1));
    expect(queue.single.operation, SyncOperation.delete);
    final payload = jsonDecode(queue.single.payload) as Map<String, dynamic>;
    expect(payload['id'], 42);
    final stored = await db.contactsDao.getById(row.id);
    expect(stored!.isDeleted, isTrue);
  });

  test('create, edit and delete offline leaves the queue empty', () async {
    when(
      () => connectivityService.hasConnection,
    ).thenAnswer((_) async => false);

    await repository.create(
      const ContactDraft(
        firstName: 'Alice',
        lastName: 'Smith',
        email: 'alice@example.com',
        phone: '1234567890',
      ),
    );
    final created = (await db.contactsDao.watchAll('').first).single;

    await repository.update(
      created.toEntity().copyWith(firstName: 'Alicia', city: 'Paris'),
    );
    await repository.delete(created.id);

    expect(await db.contactsDao.getById(created.id), equals(null));
    expect(await db.syncQueueDao.forContact(created.id), isEmpty);
    expect(await db.syncQueueDao.nextPendingRetryAt(), equals(null));
    verifyNever(() => remoteDataSource.createContact(any()));
    verifyNever(() => remoteDataSource.updateContact(any(), any()));
    verifyNever(() => remoteDataSource.deleteContact(any()));
  });

  test(
    'keepContact removes failed delete and restores synced status',
    () async {
      final row = ContactRow(
        id: 'r_7',
        remoteId: 7,
        firstName: 'Grace',
        lastName: 'Hopper',
        email: 'grace@example.com',
        phone: '5559876543',
        avatarUrl: '',
        company: 'Navy',
        city: 'Arlington',
        bloodGroup: '',
        syncStatus: SyncStatus.failed,
        isLocallyModified: true,
        isDeleted: false,
        updatedAt: DateTime(2024, 1, 1),
      );
      await db.contactsDao.insertLocal(row);
      await db.syncQueueDao.enqueue(
        SyncQueueCompanion.insert(
          contactId: 'r_7',
          operation: SyncOperation.delete,
          payload: jsonEncode({'id': 7}),
          retryCount: const Value(5),
          nextRetryAt: DateTime(2024, 1, 1),
          status: QueueStatus.failed,
        ),
      );

      await repository.keepContact('r_7');

      expect(await db.syncQueueDao.forContact('r_7'), isEmpty);
      final stored = await db.contactsDao.getById('r_7');
      expect(stored!.isDeleted, isFalse);
      expect(stored.syncStatus, SyncStatus.synced);
    },
  );
}
