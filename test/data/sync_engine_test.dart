import 'dart:async';
import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:contacts_manager/core/error/failures.dart';
import 'package:contacts_manager/core/network/connectivity_service.dart';
import 'package:contacts_manager/features/contacts/data/local/app_database.dart';
import 'package:contacts_manager/features/contacts/data/local/tables.dart';
import 'package:contacts_manager/features/contacts/data/models/user_dto.dart';
import 'package:contacts_manager/features/contacts/data/remote/contacts_remote_data_source.dart';
import 'package:contacts_manager/features/contacts/data/sync/sync_engine.dart';
import 'package:contacts_manager/features/contacts/domain/entities/sync_status.dart';

class MockRemoteDataSource extends Mock implements ContactsRemoteDataSource {}

class MockConnectivityService extends Mock implements ConnectivityService {}

class FakeTimer implements Timer {
  final Duration duration;
  final void Function() _callback;
  bool _active = true;

  FakeTimer(this.duration, this._callback);

  void fire() {
    if (!_active) return;
    _active = false;
    _callback();
  }

  @override
  void cancel() => _active = false;

  @override
  bool get isActive => _active;

  @override
  int get tick => 0;
}

class FakeTimerFactory {
  final List<FakeTimer> timers = [];

  Timer create(Duration duration, void Function() callback) {
    final timer = FakeTimer(duration, callback);
    timers.add(timer);
    return timer;
  }
}

Future<void> _waitFor(Future<bool> Function() condition) async {
  for (var i = 0; i < 500; i++) {
    if (await condition()) return;
    await Future<void>.delayed(Duration.zero);
  }
  fail('Timed out waiting for condition');
}

void main() {
  late AppDatabase db;
  late MockRemoteDataSource remoteDataSource;
  late MockConnectivityService connectivityService;
  late SyncEngine syncEngine;
  late DateTime currentTime;

  setUp(() {
    currentTime = DateTime(2024, 1, 1, 12);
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
      now: () => currentTime,
    );

    when(() => connectivityService.hasConnection).thenAnswer((_) async => true);
  });

  tearDown(() async {
    syncEngine.dispose();
    await db.close();
  });

  ContactRow buildContactRow(
    String id, {
    int? remoteId,
    String firstName = 'John',
    SyncStatus status = SyncStatus.pending,
    bool isDeleted = false,
  }) {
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
      syncStatus: status,
      isLocallyModified: true,
      isDeleted: isDeleted,
      updatedAt: DateTime(2024, 1, 1),
    );
  }

  UserDto buildUser({int id = 10, String firstName = 'John'}) {
    return UserDto(
      id: id,
      firstName: firstName,
      lastName: 'Doe',
      email: 'john@example.com',
      phone: '123456',
      avatarUrl: '',
      company: 'Acme',
      city: 'NYC',
      bloodGroup: 'A+',
    );
  }

  Future<int> enqueueItem({
    required String contactId,
    required SyncOperation operation,
    String payload = '{}',
    int retryCount = 0,
    DateTime? nextRetryAt,
    QueueStatus status = QueueStatus.pending,
  }) {
    return db.syncQueueDao.enqueue(
      SyncQueueCompanion.insert(
        contactId: contactId,
        operation: operation,
        payload: payload,
        retryCount: Value(retryCount),
        nextRetryAt: nextRetryAt ?? currentTime,
        status: status,
      ),
    );
  }

  test(
    'SyncEngine multi-update compaction accumulates all field changes into final payload',
    () async {
      final contactId = 'c_1';
      await db.contactsDao.insertLocal(
        buildContactRow(contactId, remoteId: 10, firstName: 'John'),
      );

      await enqueueItem(
        contactId: contactId,
        operation: SyncOperation.update,
        payload: jsonEncode({
          'firstName': 'Johnny',
          'phone': '123456',
          'city': 'NYC',
        }),
      );
      await enqueueItem(
        contactId: contactId,
        operation: SyncOperation.update,
        payload: jsonEncode({
          'firstName': 'Johnny',
          'phone': '999999',
          'city': 'NYC',
        }),
      );
      await enqueueItem(
        contactId: contactId,
        operation: SyncOperation.update,
        payload: jsonEncode({
          'firstName': 'Johnny',
          'phone': '999999',
          'city': 'Los Angeles',
        }),
      );

      when(
        () => remoteDataSource.updateContact(10, any()),
      ).thenAnswer((_) async => buildUser(firstName: 'Johnny'));

      await syncEngine.triggerSync();

      verify(
        () => remoteDataSource.updateContact(
          10,
          any(
            that: predicate<Map<String, dynamic>>(
              (map) =>
                  map['firstName'] == 'Johnny' &&
                  map['phone'] == '999999' &&
                  map['city'] == 'Los Angeles',
            ),
          ),
        ),
      ).called(1);

      final pendingQueue = await db.syncQueueDao.forContact(contactId);
      expect(pendingQueue, isEmpty);
    },
  );

  test('success clears the queue and stores the remote id', () async {
    await db.contactsDao.insertLocal(buildContactRow('local_1'));
    await enqueueItem(
      contactId: 'local_1',
      operation: SyncOperation.create,
      payload: jsonEncode({'firstName': 'John'}),
    );
    when(
      () => remoteDataSource.createContact(any()),
    ).thenAnswer((_) async => buildUser(id: 99));

    await syncEngine.triggerSync();

    final row = await db.contactsDao.getById('local_1');
    expect(row!.remoteId, 99);
    expect(row.syncStatus, SyncStatus.synced);
    expect(await db.syncQueueDao.forContact('local_1'), isEmpty);
  });

  test('failure schedules backoff of 2, 4, 8 and 16 seconds', () async {
    for (var attempt = 1; attempt <= 4; attempt++) {
      final id = 'c_$attempt';
      await db.contactsDao.insertLocal(buildContactRow(id, remoteId: attempt));
      await enqueueItem(
        contactId: id,
        operation: SyncOperation.update,
        retryCount: attempt - 1,
      );
    }
    when(
      () => remoteDataSource.updateContact(any(), any()),
    ).thenThrow(const ServerFailure(500));

    await syncEngine.triggerSync();

    for (var attempt = 1; attempt <= 4; attempt++) {
      final item = (await db.syncQueueDao.forContact('c_$attempt')).single;
      expect(item.retryCount, attempt);
      expect(item.status, QueueStatus.pending);
      expect(
        item.nextRetryAt,
        currentTime.add(Duration(seconds: 2 * (1 << (attempt - 1)))),
      );
    }
  });

  test(
    'scheduled retry timers convert pending to failed after five attempts',
    () async {
      final factory = FakeTimerFactory();
      final engine = SyncEngine(
        contactsDao: db.contactsDao,
        syncQueueDao: db.syncQueueDao,
        remoteDataSource: remoteDataSource,
        connectivityService: connectivityService,
        now: () => currentTime,
        timerFactory: factory.create,
      );
      addTearDown(engine.dispose);

      await db.contactsDao.insertLocal(buildContactRow('c_1', remoteId: 10));
      await enqueueItem(contactId: 'c_1', operation: SyncOperation.update);
      when(
        () => remoteDataSource.updateContact(any(), any()),
      ).thenThrow(const ServerFailure(500));

      await engine.triggerSync();
      expect(factory.timers, hasLength(1));
      expect(factory.timers.first.duration, const Duration(seconds: 2));
      var item = (await db.syncQueueDao.forContact('c_1')).single;
      expect(item.status, QueueStatus.pending);
      expect(item.retryCount, 1);
      expect(
        (await db.contactsDao.getById('c_1'))!.syncStatus,
        SyncStatus.pending,
      );

      for (var i = 0; i < 4; i++) {
        final timer = factory.timers[i];
        currentTime = currentTime.add(timer.duration);
        timer.fire();
        if (i < 3) {
          await _waitFor(() async => factory.timers.length > i + 1);
          item = (await db.syncQueueDao.forContact('c_1')).single;
          expect(item.status, QueueStatus.pending);
          expect(item.retryCount, i + 2);
          expect(
            (await db.contactsDao.getById('c_1'))!.syncStatus,
            SyncStatus.pending,
          );
        } else {
          await _waitFor(
            () async =>
                (await db.syncQueueDao.forContact('c_1')).single.status ==
                QueueStatus.failed,
          );
        }
      }

      expect(factory.timers.map((timer) => timer.duration).toList(), const [
        Duration(seconds: 2),
        Duration(seconds: 4),
        Duration(seconds: 8),
        Duration(seconds: 16),
      ]);
      expect(factory.timers, hasLength(4));
      item = (await db.syncQueueDao.forContact('c_1')).single;
      expect(item.status, QueueStatus.failed);
      expect(item.retryCount, 5);
      final row = await db.contactsDao.getById('c_1');
      expect(row!.syncStatus, SyncStatus.failed);
      verify(() => remoteDataSource.updateContact(10, any())).called(5);
    },
  );

  test('the fifth failure marks the item and contact as failed', () async {
    await db.contactsDao.insertLocal(buildContactRow('c_1', remoteId: 10));
    await enqueueItem(
      contactId: 'c_1',
      operation: SyncOperation.update,
      retryCount: 4,
    );
    when(
      () => remoteDataSource.updateContact(any(), any()),
    ).thenThrow(const ServerFailure(500));

    await syncEngine.triggerSync();

    final item = (await db.syncQueueDao.forContact('c_1')).single;
    expect(item.status, QueueStatus.failed);
    expect(item.retryCount, 5);
    final row = await db.contactsDao.getById('c_1');
    expect(row!.syncStatus, SyncStatus.failed);
  });

  test('offline engine makes no remote calls', () async {
    when(
      () => connectivityService.hasConnection,
    ).thenAnswer((_) async => false);
    await db.contactsDao.insertLocal(buildContactRow('c_1', remoteId: 10));
    await enqueueItem(contactId: 'c_1', operation: SyncOperation.update);

    await syncEngine.triggerSync();

    verifyNever(() => remoteDataSource.updateContact(any(), any()));
    final item = (await db.syncQueueDao.forContact('c_1')).single;
    expect(item.status, QueueStatus.pending);
    expect(item.retryCount, 0);
    expect(item.nextRetryAt, currentTime);
    final row = await db.contactsDao.getById('c_1');
    expect(row!.syncStatus, SyncStatus.pending);
  });

  test('network error stops the loop without spending retries', () async {
    await db.contactsDao.insertLocal(buildContactRow('c_1', remoteId: 11));
    await db.contactsDao.insertLocal(buildContactRow('c_2', remoteId: 12));
    await enqueueItem(contactId: 'c_1', operation: SyncOperation.update);
    await enqueueItem(contactId: 'c_2', operation: SyncOperation.update);
    when(
      () => remoteDataSource.updateContact(11, any()),
    ).thenThrow(const NetworkFailure());

    await syncEngine.triggerSync();

    verify(() => remoteDataSource.updateContact(11, any())).called(1);
    verifyNever(() => remoteDataSource.updateContact(12, any()));
    final item = (await db.syncQueueDao.forContact('c_1')).single;
    expect(item.retryCount, 0);
    expect(item.status, QueueStatus.pending);
    expect(item.nextRetryAt, currentTime);
  });

  test('connection drop mid-sync leaves remaining items pending', () async {
    await db.contactsDao.insertLocal(buildContactRow('c_1', remoteId: 11));
    await db.contactsDao.insertLocal(buildContactRow('c_2', remoteId: 12));
    await enqueueItem(contactId: 'c_1', operation: SyncOperation.update);
    await enqueueItem(contactId: 'c_2', operation: SyncOperation.update);

    var connectionChecks = 0;
    when(() => connectivityService.hasConnection).thenAnswer((_) async {
      connectionChecks++;
      return connectionChecks <= 2;
    });
    when(
      () => remoteDataSource.updateContact(11, any()),
    ).thenAnswer((_) async => buildUser(id: 11));

    await syncEngine.triggerSync();

    verify(() => remoteDataSource.updateContact(11, any())).called(1);
    verifyNever(() => remoteDataSource.updateContact(12, any()));
    expect(await db.syncQueueDao.forContact('c_1'), isEmpty);
    expect(
      (await db.contactsDao.getById('c_1'))!.syncStatus,
      SyncStatus.synced,
    );
    final pending = (await db.syncQueueDao.forContact('c_2')).single;
    expect(pending.status, QueueStatus.pending);
    expect(pending.retryCount, 0);
    expect(pending.nextRetryAt, currentTime);
    expect(
      (await db.contactsDao.getById('c_2'))!.syncStatus,
      SyncStatus.pending,
    );
  });

  test('failed delete makes the contact reappear with failed status', () async {
    await db.contactsDao.insertLocal(
      buildContactRow(
        'r_7',
        remoteId: 7,
        status: SyncStatus.pending,
        isDeleted: true,
      ),
    );
    await enqueueItem(
      contactId: 'r_7',
      operation: SyncOperation.delete,
      payload: jsonEncode({'id': 7}),
      retryCount: 4,
    );
    when(
      () => remoteDataSource.deleteContact(7),
    ).thenThrow(const ServerFailure(500));

    await syncEngine.triggerSync();

    final row = await db.contactsDao.getById('r_7');
    expect(row!.isDeleted, isFalse);
    expect(row.syncStatus, SyncStatus.failed);
    final item = (await db.syncQueueDao.forContact('r_7')).single;
    expect(item.status, QueueStatus.failed);
  });

  test('two concurrent sync calls hit the remote only once', () async {
    await db.contactsDao.insertLocal(buildContactRow('c_1', remoteId: 10));
    await enqueueItem(contactId: 'c_1', operation: SyncOperation.update);
    final completer = Completer<UserDto>();
    when(
      () => remoteDataSource.updateContact(10, any()),
    ).thenAnswer((_) => completer.future);

    final first = syncEngine.triggerSync();
    final second = syncEngine.triggerSync();
    completer.complete(buildUser());
    await Future.wait([first, second]);

    verify(() => remoteDataSource.updateContact(10, any())).called(1);
    expect(await db.syncQueueDao.forContact('c_1'), isEmpty);
  });

  test('delete 404 counts as success', () async {
    await db.contactsDao.insertLocal(buildContactRow('r_7', remoteId: 7));
    await enqueueItem(
      contactId: 'r_7',
      operation: SyncOperation.delete,
      payload: jsonEncode({'id': 7}),
    );
    when(
      () => remoteDataSource.deleteContact(7),
    ).thenThrow(const ServerFailure(404));

    await syncEngine.triggerSync();

    expect(await db.contactsDao.getById('r_7'), equals(null));
    expect(await db.syncQueueDao.forContact('r_7'), isEmpty);
  });
}
