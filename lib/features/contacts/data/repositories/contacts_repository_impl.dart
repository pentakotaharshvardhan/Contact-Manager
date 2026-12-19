import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:uuid/uuid.dart';
import 'package:contacts_manager/config/app_config.dart';
import 'package:contacts_manager/core/network/connectivity_service.dart';
import 'package:contacts_manager/features/contacts/data/local/app_database.dart';
import 'package:contacts_manager/features/contacts/data/local/contacts_dao.dart';
import 'package:contacts_manager/features/contacts/data/local/sync_queue_dao.dart';
import 'package:contacts_manager/features/contacts/data/local/tables.dart';
import 'package:contacts_manager/features/contacts/data/mappers/contact_mapper.dart';
import 'package:contacts_manager/features/contacts/data/remote/contacts_remote_data_source.dart';
import 'package:contacts_manager/features/contacts/data/sync/sync_engine.dart';
import 'package:contacts_manager/features/contacts/domain/entities/contact.dart';
import 'package:contacts_manager/features/contacts/domain/entities/contact_draft.dart';
import 'package:contacts_manager/features/contacts/domain/entities/sync_status.dart';
import 'package:contacts_manager/features/contacts/domain/repositories/contacts_repository.dart';

class ContactsRepositoryImpl implements ContactsRepository {
  final ContactsDao _contactsDao;
  final SyncQueueDao _syncQueueDao;
  final ContactsRemoteDataSource _remoteDataSource;
  final ConnectivityService _connectivityService;
  final SyncEngine _syncEngine;

  ContactsRepositoryImpl({
    required ContactsDao contactsDao,
    required SyncQueueDao syncQueueDao,
    required ContactsRemoteDataSource remoteDataSource,
    required ConnectivityService connectivityService,
    required SyncEngine syncEngine,
  }) : _contactsDao = contactsDao,
       _syncQueueDao = syncQueueDao,
       _remoteDataSource = remoteDataSource,
       _connectivityService = connectivityService,
       _syncEngine = syncEngine;

  @override
  Stream<List<Contact>> watchContacts(String query) {
    return _contactsDao
        .watchAll(query)
        .map((rows) => rows.map((row) => row.toEntity()).toList());
  }

  @override
  Stream<Contact?> watchById(String id) {
    return _contactsDao.watchById(id).map((row) => row?.toEntity());
  }

  @override
  Future<bool> fetchNextPage() async {
    if (!await _connectivityService.hasConnection) return true;

    final serverCount = await _contactsDao.countServerRows();
    if (kDebugMode) {
      debugPrint('Fetching contacts page (skip: $serverCount)');
    }
    final page = await _remoteDataSource.getContacts(
      limit: AppConfig.pageSize,
      skip: serverCount,
    );
    if (kDebugMode) {
      debugPrint(
        'Fetched ${page.users.length} contacts (total: ${page.total})',
      );
      for (final user in page.users) {
        debugPrint(
          'Contact(id: ${user.id}, name: "${user.firstName} ${user.lastName}", '
          'email: "${user.email}")',
        );
      }
    }

    final rows = page.users
        .map(
          (user) => ContactRow(
            id: 'r_${user.id}',
            remoteId: user.id,
            firstName: user.firstName,
            lastName: user.lastName,
            email: user.email,
            phone: user.phone,
            avatarUrl: user.avatarUrl,
            company: user.company,
            city: user.city,
            bloodGroup: user.bloodGroup,
            syncStatus: SyncStatus.synced,
            isDeleted: false,
            updatedAt: DateTime.now(),
          ),
        )
        .toList();

    await _contactsDao.upsertFromServer(rows);
    if (kDebugMode) {
      debugPrint('Saved ${rows.length} fetched contacts to SQLite');
    }
    return serverCount + AppConfig.pageSize < page.total;
  }

  @override
  Future<void> refresh() async {
    if (!await _connectivityService.hasConnection) return;

    final page = await _remoteDataSource.getContacts(
      limit: AppConfig.pageSize,
      skip: 0,
    );

    final rows = page.users
        .map(
          (user) => ContactRow(
            id: 'r_${user.id}',
            remoteId: user.id,
            firstName: user.firstName,
            lastName: user.lastName,
            email: user.email,
            phone: user.phone,
            avatarUrl: user.avatarUrl,
            company: user.company,
            city: user.city,
            bloodGroup: user.bloodGroup,
            syncStatus: SyncStatus.synced,
            isDeleted: false,
            updatedAt: DateTime.now(),
          ),
        )
        .toList();

    await _contactsDao.upsertFromServer(rows);
  }

  @override
  Future<void> searchRemote(String query) async {
    if (!await _connectivityService.hasConnection || query.trim().isEmpty) {
      return;
    }
    final users = await _remoteDataSource.searchContacts(query.trim());

    final rows = users
        .map(
          (user) => ContactRow(
            id: 'r_${user.id}',
            remoteId: user.id,
            firstName: user.firstName,
            lastName: user.lastName,
            email: user.email,
            phone: user.phone,
            avatarUrl: user.avatarUrl,
            company: user.company,
            city: user.city,
            bloodGroup: user.bloodGroup,
            syncStatus: SyncStatus.synced,
            isDeleted: false,
            updatedAt: DateTime.now(),
          ),
        )
        .toList();

    await _contactsDao.upsertFromServer(rows);
  }

  @override
  Future<void> create(ContactDraft draft) async {
    final uuid = const Uuid().v4();
    final row = ContactRow(
      id: uuid,
      remoteId: null,
      firstName: draft.firstName,
      lastName: draft.lastName,
      email: draft.email,
      phone: draft.phone,
      avatarUrl: draft.avatarUrl,
      company: draft.company,
      city: draft.city,
      bloodGroup: draft.bloodGroup,
      syncStatus: SyncStatus.pending,
      isDeleted: false,
      updatedAt: DateTime.now(),
    );

    await _contactsDao.insertLocal(row);

    final payloadMap = {
      'firstName': row.firstName,
      'lastName': row.lastName,
      'email': row.email,
      'phone': row.phone,
      'image': row.avatarUrl,
      'company': {'name': row.company},
      'address': {'city': row.city},
      'bloodGroup': row.bloodGroup,
    };

    await _syncQueueDao.enqueue(
      SyncQueueCompanion.insert(
        contactId: uuid,
        operation: SyncOperation.create,
        payload: jsonEncode(payloadMap),
        nextRetryAt: DateTime.now(),
        status: QueueStatus.pending,
      ),
    );

    await _syncEngine.triggerSync();
  }

  @override
  Future<void> update(Contact contact) async {
    final row = contact.toRow().copyWith(
      syncStatus: contact.syncStatus == SyncStatus.synced
          ? SyncStatus.pending
          : contact.syncStatus,
      updatedAt: DateTime.now(),
    );

    await _contactsDao.updateRow(row);

    final payloadMap = {
      'firstName': row.firstName,
      'lastName': row.lastName,
      'email': row.email,
      'phone': row.phone,
      'image': row.avatarUrl,
      'company': {'name': row.company},
      'address': {'city': row.city},
      'bloodGroup': row.bloodGroup,
    };

    await _syncQueueDao.enqueue(
      SyncQueueCompanion.insert(
        contactId: contact.id,
        operation: SyncOperation.update,
        payload: jsonEncode(payloadMap),
        nextRetryAt: DateTime.now(),
        status: QueueStatus.pending,
      ),
    );

    await _syncEngine.triggerSync();
  }

  @override
  Future<void> delete(String id) async {
    final existing = await _contactsDao.getById(id);
    if (existing == null) return;

    if (existing.remoteId == null) {
      await _contactsDao.hardDelete(id);
      await _syncQueueDao.removeAllForContact(id);
    } else {
      await _contactsDao.markDeleted(id, deleted: true);
      await _contactsDao.updateRow(
        existing.copyWith(
          syncStatus: SyncStatus.pending,
          isDeleted: true,
          updatedAt: DateTime.now(),
        ),
      );
      await _syncQueueDao.enqueue(
        SyncQueueCompanion.insert(
          contactId: id,
          operation: SyncOperation.delete,
          payload: jsonEncode({'id': existing.remoteId}),
          nextRetryAt: DateTime.now(),
          status: QueueStatus.pending,
        ),
      );
    }

    await _syncEngine.triggerSync();
  }

  @override
  Future<void> retryFailed() async {
    await _syncQueueDao.resetFailed(DateTime.now());
    await _syncEngine.triggerSync();
  }
}
