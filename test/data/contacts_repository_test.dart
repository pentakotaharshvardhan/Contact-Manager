import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:contacts_manager/core/network/connectivity_service.dart';
import 'package:contacts_manager/features/contacts/data/local/app_database.dart';
import 'package:contacts_manager/features/contacts/data/models/user_dto.dart';
import 'package:contacts_manager/features/contacts/data/remote/contacts_remote_data_source.dart';
import 'package:contacts_manager/features/contacts/data/repositories/contacts_repository_impl.dart';
import 'package:contacts_manager/features/contacts/data/sync/sync_engine.dart';
import 'package:contacts_manager/features/contacts/domain/entities/contact_draft.dart';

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

  test('searchRemote does nothing when offline', () async {
    when(
      () => connectivityService.hasConnection,
    ).thenAnswer((_) async => false);

    await repository.searchRemote('ada');

    verifyNever(() => remoteDataSource.searchContacts(any()));
    expect(await db.contactsDao.watchAll('').first, isEmpty);
  });

  test('searchRemote upserts matching users when online', () async {
    when(
      () => connectivityService.hasConnection,
    ).thenAnswer((_) async => true);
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
    when(
      () => connectivityService.hasConnection,
    ).thenAnswer((_) async => true);

    await repository.searchRemote('   ');

    verifyNever(() => remoteDataSource.searchContacts(any()));
  });
}
