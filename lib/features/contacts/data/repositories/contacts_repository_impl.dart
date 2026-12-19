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
import 'package:contacts_manager/features/contacts/data/sync/queue_compactor.dart';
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
            isLocallyModified: false,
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
            isLocallyModified: false,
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
            isLocallyModified: false,
            isDeleted: false,
            updatedAt: DateTime.now(),
          ),
        )
        .toList();

    await _contactsDao.upsertFromServer(rows);
  }

  static const QueueCompactor _queueCompactor = QueueCompactor();

  @override
  Future<void> create(ContactDraft draft) async {
    final now = DateTime.now();
    final row = ContactRow(
      id: const Uuid().v4(),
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
      isLocallyModified: true,
      isDeleted: false,
      updatedAt: now,
    );

    await _contactsDao.transaction(() async {
      await _contactsDao.insertLocal(row);
      await _applyQueueMutation(
        contactId: row.id,
        operation: SyncOperation.create,
        payload: _payloadFor(row),
        contactSynced: false,
        nextRetryAt: now,
      );
    });

    await _syncEngine.triggerSync();
  }

  @override
  Future<void> update(Contact contact) async {
    final now = DateTime.now();
    final row = contact.toRow().copyWith(
      syncStatus: contact.syncStatus == SyncStatus.synced
          ? SyncStatus.pending
          : contact.syncStatus,
      isLocallyModified: true,
      updatedAt: now,
    );

    await _contactsDao.transaction(() async {
      await _contactsDao.updateRow(row);
      await _applyQueueMutation(
        contactId: contact.id,
        operation: SyncOperation.update,
        payload: _payloadFor(row),
        contactSynced: row.remoteId != null,
        nextRetryAt: now,
      );
    });

    await _syncEngine.triggerSync();
  }

  @override
  Future<void> delete(String id) async {
    await _contactsDao.transaction(() async {
      final existing = await _contactsDao.getById(id);
      if (existing == null) return;

      final now = DateTime.now();
      final isSynced = existing.remoteId != null;

      if (!isSynced) {
        await _applyQueueMutation(
          contactId: id,
          operation: SyncOperation.delete,
          payload: '{}',
          contactSynced: false,
          nextRetryAt: now,
        );
        await _contactsDao.hardDelete(id);
      } else {
        await _contactsDao.markDeleted(id, deleted: true);
        await _contactsDao.updateRow(
          existing.copyWith(
            syncStatus: SyncStatus.pending,
            isLocallyModified: true,
            isDeleted: true,
            updatedAt: now,
          ),
        );
        await _applyQueueMutation(
          contactId: id,
          operation: SyncOperation.delete,
          payload: jsonEncode({'id': existing.remoteId}),
          contactSynced: true,
          nextRetryAt: now,
        );
      }
    });

    await _syncEngine.triggerSync();
  }

  @override
  Future<void> keepContact(String id) async {
    await _contactsDao.transaction(() async {
      final existing = await _contactsDao.getById(id);
      if (existing == null) return;
      await _syncQueueDao.removeFailedForContact(id);
      await _contactsDao.updateRow(
        existing.copyWith(
          isDeleted: false,
          syncStatus: SyncStatus.synced,
        ),
      );
    });
  }

  @override
  Future<void> retryFailed() async {
    await _syncQueueDao.resetFailed(DateTime.now());
    await _syncEngine.triggerSync();
  }

  String _payloadFor(ContactRow row) {
    return jsonEncode({
      'firstName': row.firstName,
      'lastName': row.lastName,
      'email': row.email,
      'phone': row.phone,
      'image': row.avatarUrl,
      'company': {'name': row.company},
      'address': {'city': row.city},
      'bloodGroup': row.bloodGroup,
    });
  }

  Future<void> _applyQueueMutation({
    required String contactId,
    required SyncOperation operation,
    required String payload,
    required bool contactSynced,
    required DateTime nextRetryAt,
  }) async {
    final items = await _syncQueueDao.forContact(contactId);
    final existing = items
        .map(
          (row) => QueueEntry(
            id: row.id,
            operation: QueueOp.values.byName(row.operation.name),
            payload: row.payload,
          ),
        )
        .toList();

    final compacted = _queueCompactor.compact(
      existing: existing,
      operation: QueueOp.values.byName(operation.name),
      payload: payload,
      contactSynced: contactSynced,
    );

    final keptIds =
        compacted.where((entry) => entry.id != null).map((e) => e.id!).toSet();
    for (final item in items) {
      if (!keptIds.contains(item.id)) {
        await _syncQueueDao.remove(item.id);
      }
    }

    for (final entry in compacted) {
      if (entry.id == null) {
        await _syncQueueDao.enqueue(
          SyncQueueCompanion.insert(
            contactId: contactId,
            operation: SyncOperation.values.byName(entry.operation.name),
            payload: entry.payload,
            nextRetryAt: nextRetryAt,
            status: QueueStatus.pending,
          ),
        );
      } else {
        final original = existing.firstWhere((e) => e.id == entry.id);
        if (original.payload != entry.payload) {
          await _syncQueueDao.updatePayload(entry.id!, entry.payload);
        }
      }
    }
  }
}
