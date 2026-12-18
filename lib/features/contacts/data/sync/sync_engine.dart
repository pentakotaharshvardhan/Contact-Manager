import 'dart:convert';
import 'package:drift/drift.dart';
import 'package:contacts_manager/config/app_config.dart';
import 'package:contacts_manager/core/error/failures.dart';
import 'package:contacts_manager/core/network/connectivity_service.dart';
import 'package:contacts_manager/features/contacts/data/local/app_database.dart';
import 'package:contacts_manager/features/contacts/data/local/contacts_dao.dart';
import 'package:contacts_manager/features/contacts/data/local/sync_queue_dao.dart';
import 'package:contacts_manager/features/contacts/data/local/tables.dart';
import 'package:contacts_manager/features/contacts/data/remote/contacts_remote_data_source.dart';
import 'package:contacts_manager/features/contacts/domain/entities/sync_status.dart';

class SyncEngine {
  final ContactsDao _contactsDao;
  final SyncQueueDao _syncQueueDao;
  final ContactsRemoteDataSource _remoteDataSource;
  final ConnectivityService _connectivityService;

  bool _isSyncing = false;

  SyncEngine({
    required ContactsDao contactsDao,
    required SyncQueueDao syncQueueDao,
    required ContactsRemoteDataSource remoteDataSource,
    required ConnectivityService connectivityService,
  })  : _contactsDao = contactsDao,
        _syncQueueDao = syncQueueDao,
        _remoteDataSource = remoteDataSource,
        _connectivityService = connectivityService;

  Future<void> triggerSync() async {
    if (_isSyncing) return;
    if (!await _connectivityService.hasConnection) return;

    _isSyncing = true;
    try {
      while (true) {
        if (!await _connectivityService.hasConnection) break;

        final now = DateTime.now();
        final dueItem = await _syncQueueDao.nextDue(now);
        if (dueItem == null) break;

        await _compactQueueForContact(dueItem.contactId);

        final itemToProcess = await _syncQueueDao.nextDue(now);
        if (itemToProcess == null || itemToProcess.id != dueItem.id) {
          continue;
        }

        await _processItem(itemToProcess);
      }
    } finally {
      _isSyncing = false;
    }
  }

  Future<void> _compactQueueForContact(String contactId) async {
    final items = await _syncQueueDao.forContact(contactId);
    if (items.isEmpty) return;

    final hasCreate = items.any((i) => i.operation == SyncOperation.create);
    final hasDelete = items.any((i) => i.operation == SyncOperation.delete);

    if (hasCreate && hasDelete) {
      final contact = await _contactsDao.getById(contactId);
      if (contact != null && contact.remoteId == null) {
        await _contactsDao.hardDelete(contactId);
      }
      await _syncQueueDao.removeAllForContact(contactId);
      return;
    }

    if (hasCreate) {
      final createItem =
          items.firstWhere((i) => i.operation == SyncOperation.create);
      final updates =
          items.where((i) => i.operation == SyncOperation.update).toList();
      if (updates.isNotEmpty) {
        final latestUpdate = updates.last;
        await _syncQueueDao.updatePayload(createItem.id, latestUpdate.payload);
        for (final u in updates) {
          await _syncQueueDao.remove(u.id);
        }
      }
      return;
    }

    final updates =
        items.where((i) => i.operation == SyncOperation.update).toList();
    if (updates.length > 1) {
      for (int i = 0; i < updates.length - 1; i++) {
        await _syncQueueDao.remove(updates[i].id);
      }
    }

    if (hasDelete && updates.isNotEmpty) {
      for (final u in updates) {
        await _syncQueueDao.remove(u.id);
      }
    }
  }

  Future<void> _processItem(SyncQueueRow item) async {
    try {
      final contact = await _contactsDao.getById(item.contactId);
      if (contact == null) {
        await _syncQueueDao.remove(item.id);
        return;
      }

      final Map<String, dynamic> payloadMap = jsonDecode(item.payload);

      switch (item.operation) {
        case SyncOperation.create:
          final createdUser = await _remoteDataSource.createContact(payloadMap);
          await _contactsDao.updateRow(contact.copyWith(
            remoteId: Value(createdUser.id),
            syncStatus: SyncStatus.synced,
          ));
          await _syncQueueDao.remove(item.id);
          break;

        case SyncOperation.update:
          if (contact.remoteId == null) {
            return;
          }
          await _remoteDataSource.updateContact(contact.remoteId!, payloadMap);
          await _contactsDao.updateRow(
              contact.copyWith(syncStatus: SyncStatus.synced));
          await _syncQueueDao.remove(item.id);
          break;

        case SyncOperation.delete:
          if (contact.remoteId != null) {
            try {
              await _remoteDataSource.deleteContact(contact.remoteId!);
            } catch (e) {
              if (e is ServerFailure && e.statusCode == 404) {
                // Treat 404 as success on delete
              } else {
                rethrow;
              }
            }
          }
          await _contactsDao.hardDelete(item.contactId);
          await _syncQueueDao.remove(item.id);
          break;
      }
    } catch (e) {
      await _handleFailure(item, e.toString());
    }
  }

  Future<void> _handleFailure(SyncQueueRow item, String error) async {
    const maxRetries = AppConfig.maxRetryAttempts;
    if (item.retryCount + 1 >= maxRetries) {
      await _syncQueueDao.markFailed(
        item.id,
        retryCount: item.retryCount + 1,
        lastError: error,
      );
      final contact = await _contactsDao.getById(item.contactId);
      if (contact != null) {
        await _contactsDao.updateRow(
            contact.copyWith(syncStatus: SyncStatus.failed));
      }
    } else {
      final attempt = item.retryCount + 1;
      final delaySeconds = 2 * (1 << (attempt - 1));
      final nextRetryAt = DateTime.now().add(Duration(seconds: delaySeconds));

      await _syncQueueDao.markRetry(
        item.id,
        retryCount: attempt,
        nextRetryAt: nextRetryAt,
        lastError: error,
      );
    }
  }
}
