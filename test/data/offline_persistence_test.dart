import 'dart:io';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:path/path.dart' as p;
import 'package:contacts_manager/core/network/connectivity_service.dart';
import 'package:contacts_manager/features/contacts/data/local/app_database.dart';
import 'package:contacts_manager/features/contacts/data/mappers/contact_mapper.dart';
import 'package:contacts_manager/features/contacts/data/models/user_dto.dart';
import 'package:contacts_manager/features/contacts/data/remote/contacts_remote_data_source.dart';
import 'package:contacts_manager/features/contacts/data/repositories/contacts_repository_impl.dart';
import 'package:contacts_manager/features/contacts/data/sync/sync_engine.dart';
import 'package:contacts_manager/features/contacts/domain/entities/contact_draft.dart';
import 'package:contacts_manager/features/contacts/domain/entities/sync_status.dart';

class MockRemoteDataSource extends Mock implements ContactsRemoteDataSource {}

class MockConnectivityService extends Mock implements ConnectivityService {}

void main() {
  late Directory tempDir;
  late File dbFile;
  late MockRemoteDataSource remoteDataSource;
  late MockConnectivityService connectivityService;
  late bool online;
  AppDatabase? activeDb;

  const serverUsers = [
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
    UserDto(
      id: 2,
      firstName: 'Grace',
      lastName: 'Hopper',
      email: 'grace@example.com',
      phone: '5559876543',
      avatarUrl: '',
      company: 'Navy',
      city: 'Arlington',
      bloodGroup: '',
    ),
  ];

  setUp(() {
    registerFallbackValue(<String, dynamic>{});
    tempDir = Directory.systemTemp.createTempSync('contacts_manager_test_');
    dbFile = File(p.join(tempDir.path, 'contacts.sqlite'));
    remoteDataSource = MockRemoteDataSource();
    connectivityService = MockConnectivityService();
    online = true;

    when(
      () => connectivityService.hasConnection,
    ).thenAnswer((_) async => online);
    when(() => remoteDataSource.getContacts(limit: 20, skip: 0)).thenAnswer(
      (_) async => const ContactsPage(users: serverUsers, total: 2),
    );
    when(() => remoteDataSource.createContact(any())).thenAnswer(
      (_) async => const UserDto(
        id: 99,
        firstName: 'New',
        lastName: 'Contact',
        email: 'new@example.com',
        phone: '1112223333',
        avatarUrl: '',
        company: '',
        city: '',
        bloodGroup: '',
      ),
    );
    when(() => remoteDataSource.updateContact(any(), any())).thenAnswer(
      (_) async => serverUsers.first,
    );
    when(() => remoteDataSource.deleteContact(any())).thenAnswer((_) async => true);
  });

  tearDown(() async {
    await activeDb?.close();
    activeDb = null;
    if (tempDir.existsSync()) {
      tempDir.deleteSync(recursive: true);
    }
  });

  Future<
    ({
      AppDatabase db,
      SyncEngine engine,
      ContactsRepositoryImpl repository,
    })
  >
  openLayers() async {
    final db = AppDatabase(
      DatabaseConnection(
        NativeDatabase(dbFile),
        closeStreamsSynchronously: true,
      ),
    );
    activeDb = db;
    final engine = SyncEngine(
      contactsDao: db.contactsDao,
      syncQueueDao: db.syncQueueDao,
      remoteDataSource: remoteDataSource,
      connectivityService: connectivityService,
    );
    final repository = ContactsRepositoryImpl(
      contactsDao: db.contactsDao,
      syncQueueDao: db.syncQueueDao,
      remoteDataSource: remoteDataSource,
      connectivityService: connectivityService,
      syncEngine: engine,
    );
    return (db: db, engine: engine, repository: repository);
  }

  test(
    'offline edits, deletes and creates survive reload, sync and server refresh',
    () async {
      var layers = await openLayers();
      await layers.repository.fetchNextPage();
      expect(
        (await layers.repository.watchContacts('').first)
            .map((contact) => contact.id),
        ['r_1', 'r_2'],
      );

      online = false;
      final ada = await layers.db.contactsDao.getById('r_1');
      await layers.repository.update(
        ada!.toEntity().copyWith(firstName: 'Edited'),
      );
      await layers.repository.delete('r_2');
      await layers.repository.create(
        const ContactDraft(
          firstName: 'New',
          lastName: 'Contact',
          email: 'new@example.com',
          phone: '1112223333',
        ),
      );

      layers.engine.dispose();
      await layers.db.close();
      activeDb = null;
      layers = await openLayers();

      var contacts = await layers.repository.watchContacts('').first;
      expect(contacts.map((contact) => contact.firstName), ['Edited', 'New']);
      expect(
        contacts.firstWhere((contact) => contact.id == 'r_1').syncStatus,
        SyncStatus.pending,
      );
      final pending = await layers.db.syncQueueDao.forContact('r_1');
      expect(pending.single.operation.name, 'update');
      verifyNever(() => remoteDataSource.updateContact(any(), any()));
      verifyNever(() => remoteDataSource.deleteContact(any()));
      verifyNever(() => remoteDataSource.createContact(any()));

      online = true;
      await layers.engine.triggerSync();
      await layers.repository.refresh();

      verify(() => remoteDataSource.updateContact(1, any())).called(1);
      verify(() => remoteDataSource.deleteContact(2)).called(1);
      verify(() => remoteDataSource.createContact(any())).called(1);

      contacts = await layers.repository.watchContacts('').first;
      expect(contacts.map((contact) => contact.firstName).toSet(), {
        'Edited',
        'New',
      });
      expect(
        contacts.firstWhere((contact) => contact.id == 'r_1').syncStatus,
        SyncStatus.synced,
      );
      final createdRows = await layers.db.contactsDao.watchAll('').first;
      expect(
        createdRows.where((row) => row.id == 'r_1').single.firstName,
        'Edited',
      );
      expect(
        createdRows.any((row) => row.id == 'r_2' && !row.isDeleted),
        isFalse,
      );
      expect(createdRows.any((row) => row.remoteId == 99), isTrue);

      layers.engine.dispose();
      await layers.db.close();
      activeDb = null;
      layers = await openLayers();
      await layers.repository.refresh();

      contacts = await layers.repository.watchContacts('').first;
      expect(
        contacts.map((contact) => contact.firstName),
        containsAll(<String>['Edited', 'New']),
      );
      expect(contacts.any((contact) => contact.id == 'r_2'), isFalse);
      expect(contacts, hasLength(2));

      layers.engine.dispose();
      await layers.db.close();
      activeDb = null;
    },
  );
}
