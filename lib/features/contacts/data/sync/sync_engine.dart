import 'dart:async';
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

typedef RetryTimerFactory = Timer Function(
  Duration duration,
  void Function() callback,
);

class SyncEngine {
  final ContactsDao _contactsDao;
  final SyncQueueDao _syncQueueDao;
  final ContactsRemoteDataSource _remoteDataSource;
  final ConnectivityService _connectivityService;
  final DateTime Function() _now;
  final RetryTimerFactory _createTimer;

  bool _isSyncing = false;
  bool _disposed = false;
  Timer? _retryTimer;

  SyncEngine({
    required ContactsDao contactsDao,
    required SyncQueueDao syncQueueDao,
    required ContactsRemoteDataSource remoteDataSource,
    required ConnectivityService connectivityService,
    DateTime Function()? now,
    RetryTimerFactory? timerFactory,
  })  : _contactsDao = contactsDao,
        _syncQueueDao = syncQueueDao,
        _remoteDataSource = remoteDataSource,
        _connectivityService = connectivityService,
        _now = now ?? DateTime.now,
        _createTimer = timerFactory ?? Timer.new;

  void dispose() {
    _disposed = true;
    _retryTimer?.cancel();
    _retryTimer = null;
  }

  Future<void> triggerSync() async {
    if (_isSyncing || _disposed) return;
    _isSyncing = true;
    try {
      if (!await _connectivityService.hasConnection) return;

      while (!_disposed) {
        if (!await _connectivityService.hasConnection) break;

        final now = _now();
        final dueItem = await _syncQueueDao.nextDue(now);
        if (dueItem == null) {
          await _scheduleNextRetry();
          break;
        }

        await _compactQueueForContact(dueItem.contactId);

        final itemToProcess = await _syncQueueDao.nextDue(now);
        if (itemToProcess == null || itemToProcess.id != dueItem.id) {
          continue;
        }

        final shouldContinue = await _processItem(itemToProcess);
        if (!shouldContinue) break;
      }
    } finally {
      _isSyncing = false;
    }
  }

  Future<void> _scheduleNextRetry() async {
    if (_disposed) return;
    final nextRetryAt = await _syncQueueDao.nextPendingRetryAt();
    if (_disposed) return;

    _retryTimer?.cancel();
    _retryTimer = null;
    if (nextRetryAt == null) return;

    var delay = nextRetryAt.difference(_now());
    if (delay.isNegative) delay = Duration.zero;
    _retryTimer = _createTimer(delay, () {
      _retryTimer = null;
      triggerSync();
    });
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

  Future<bool> _processItem(SyncQueueRow item) async {
    try {
      final contact = await _contactsDao.getById(item.contactId);
      if (contact == null) {
        await _syncQueueDao.remove(item.id);
        return true;
      }

      final Map<String, dynamic> payloadMap = jsonDecode(item.payload);

      switch (item.operation) {
        case SyncOperation.create:
          final createdUser = await _remoteDataSource.createContact(payloadMap);
          await _contactsDao.transaction(() async {
            await _contactsDao.updateRow(contact.copyWith(
              remoteId: Value(createdUser.id),
              syncStatus: SyncStatus.synced,
            ));
            await _syncQueueDao.remove(item.id);
          });
          break;

        case SyncOperation.update:
          if (contact.remoteId == null) {
            throw const UnknownFailure('Contact has no remote id');
          }
          await _remoteDataSource.updateContact(contact.remoteId!, payloadMap);
          await _contactsDao.transaction(() async {
            await _contactsDao.updateRow(
              contact.copyWith(syncStatus: SyncStatus.synced),
            );
            await _syncQueueDao.remove(item.id);
          });
          break;

        case SyncOperation.delete:
          var hardDelete = contact.remoteId == null;
          if (contact.remoteId != null) {
            try {
              await _remoteDataSource.deleteContact(contact.remoteId!);
            } on ServerFailure catch (failure) {
              if (failure.statusCode == 404) {
                hardDelete = true;
              } else {
                rethrow;
              }
            }
          }
          await _contactsDao.transaction(() async {
            if (hardDelete) {
              await _contactsDao.hardDelete(item.contactId);
            } else {
              await _contactsDao.updateRow(
                contact.copyWith(
                  syncStatus: SyncStatus.synced,
                  isLocallyModified: true,
                  isDeleted: true,
                ),
              );
            }
            await _syncQueueDao.remove(item.id);
          });
          break;
      }
      return true;
    } on NetworkFailure {
      return false;
    } on TimeoutFailure {
      return false;
    } catch (e) {
      await _handleFailure(item, e.toString());
      return true;
    }
  }

  Future<void> _handleFailure(SyncQueueRow item, String error) async {
    const maxRetries = AppConfig.maxRetryAttempts;
    final attempt = item.retryCount + 1;
    if (attempt >= maxRetries) {
      await _contactsDao.transaction(() async {
        await _syncQueueDao.markFailed(
          item.id,
          retryCount: attempt,
          lastError: error,
        );
        final contact = await _contactsDao.getById(item.contactId);
        if (contact != null) {
          var updated = contact.copyWith(syncStatus: SyncStatus.failed);
          if (item.operation == SyncOperation.delete) {
            updated = updated.copyWith(isDeleted: false);
          }
          await _contactsDao.updateRow(updated);
        }
      });
    } else {
      final delaySeconds = 2 * (1 << (attempt - 1));
      final nextRetryAt = _now().add(Duration(seconds: delaySeconds));

      await _syncQueueDao.markRetry(
        item.id,
        retryCount: attempt,
        nextRetryAt: nextRetryAt,
        lastError: error,
      );
    }
  }
}
