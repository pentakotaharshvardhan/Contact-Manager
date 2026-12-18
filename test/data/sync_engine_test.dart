import 'dart:convert';
import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:contacts_manager/core/network/connectivity_service.dart';
import 'package:contacts_manager/features/contacts/data/local/app_database.dart';
import 'package:contacts_manager/features/contacts/data/local/tables.dart';
import 'package:contacts_manager/features/contacts/data/models/user_dto.dart';
import 'package:contacts_manager/features/contacts/data/remote/contacts_remote_data_source.dart';
import 'package:contacts_manager/features/contacts/data/sync/sync_engine.dart';
import 'package:contacts_manager/features/contacts/domain/entities/sync_status.dart';

class MockRemoteDataSource extends Mock implements ContactsRemoteDataSource {}

class MockConnectivityService extends Mock implements ConnectivityService {}

void main() {
  late AppDatabase db;
  late MockRemoteDataSource remoteDataSource;
  late MockConnectivityService connectivityService;
  late SyncEngine syncEngine;

  setUp(() {
    db = AppDatabase(
      DatabaseConnection(
        NativeDatabase.memory(),
        closeStreamsSynchronously: true,
      ),
    );
    remoteDataSource = MockRemoteDataSource();
    connectivityService = MockConnectivityService();
    syncEngine = SyncEngine(
      contactsDao: db.contactsDao,
      syncQueueDao: db.syncQueueDao,
      remoteDataSource: remoteDataSource,
      connectivityService: connectivityService,
    );

    when(() => connectivityService.hasConnection).thenAnswer((_) async => true);
  });

  tearDown(() async {
    await db.close();
  });

  ContactRow buildContactRow(String id,
      {int? remoteId, String firstName = 'John'}) {
    return ContactRow(
      id: id,
      remoteId: remoteId,
      firstName: firstName,
      lastName: 'Doe',
      email: 'john@example.com',
      phone: '123456',
      avatarUrl: '',
      company: 'Acme',
      city: 'NYC',
      bloodGroup: 'A+',
      syncStatus: SyncStatus.pending,
      isDeleted: false,
      updatedAt: DateTime.now(),
    );
  }

  test(
      'SyncEngine multi-update compaction accumulates all field changes into final payload',
      () async {
    final contactId = 'c_1';
    await db.contactsDao
        .insertLocal(buildContactRow(contactId, remoteId: 10, firstName: 'John'));

    // Update 1: changes firstName
    await db.syncQueueDao.enqueue(
      SyncQueueCompanion.insert(
        contactId: contactId,
        operation: SyncOperation.update,
        payload: jsonEncode(
            {'firstName': 'Johnny', 'phone': '123456', 'city': 'NYC'}),
        nextRetryAt: DateTime.now(),
        status: QueueStatus.pending,
      ),
    );

    // Update 2: changes phone
    await db.syncQueueDao.enqueue(
      SyncQueueCompanion.insert(
        contactId: contactId,
        operation: SyncOperation.update,
        payload: jsonEncode(
            {'firstName': 'Johnny', 'phone': '999999', 'city': 'NYC'}),
        nextRetryAt: DateTime.now(),
        status: QueueStatus.pending,
      ),
    );

    // Update 3: changes city
    await db.syncQueueDao.enqueue(
      SyncQueueCompanion.insert(
        contactId: contactId,
        operation: SyncOperation.update,
        payload: jsonEncode({
          'firstName': 'Johnny',
          'phone': '999999',
          'city': 'Los Angeles'
        }),
        nextRetryAt: DateTime.now(),
        status: QueueStatus.pending,
      ),
    );

    when(() => remoteDataSource.updateContact(10, any())).thenAnswer(
        (_) async => UserDto(
              id: 10,
              firstName: 'Johnny',
              lastName: 'Doe',
              email: 'john@example.com',
              phone: '999999',
              avatarUrl: '',
              company: 'Acme',
              city: 'Los Angeles',
              bloodGroup: 'A+',
            ));

    await syncEngine.triggerSync();

    verify(() => remoteDataSource.updateContact(
          10,
          any(
            that: predicate<Map<String, dynamic>>((map) =>
                map['firstName'] == 'Johnny' &&
                map['phone'] == '999999' &&
                map['city'] == 'Los Angeles'),
          ),
        )).called(1);

    final pendingQueue = await db.syncQueueDao.forContact(contactId);
    expect(pendingQueue, isEmpty);
  });
}
