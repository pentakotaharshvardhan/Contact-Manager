import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:contacts_manager/core/network/connectivity_service.dart';
import 'package:contacts_manager/features/contacts/data/local/app_database.dart';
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
}
