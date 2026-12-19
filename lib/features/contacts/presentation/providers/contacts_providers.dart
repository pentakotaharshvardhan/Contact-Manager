import 'dart:io';
import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'package:contacts_manager/core/network/connectivity_service.dart';
import 'package:contacts_manager/core/network/http_helper.dart';
import 'package:contacts_manager/features/contacts/data/local/app_database.dart';
import 'package:contacts_manager/features/contacts/data/local/contacts_dao.dart';
import 'package:contacts_manager/features/contacts/data/local/sync_queue_dao.dart';
import 'package:contacts_manager/features/contacts/data/remote/contacts_remote_data_source.dart';
import 'package:contacts_manager/features/contacts/data/repositories/contacts_repository_impl.dart';
import 'package:contacts_manager/features/contacts/data/sync/sync_engine.dart';
import 'package:contacts_manager/features/contacts/domain/entities/contact.dart';
import 'package:contacts_manager/features/contacts/domain/repositories/contacts_repository.dart';

final databaseProvider = Provider<AppDatabase>((ref) {
  final db = AppDatabase(
    DatabaseConnection(
      LazyDatabase(() async {
        final dbFolder = await getApplicationDocumentsDirectory();
        final file = File(p.join(dbFolder.path, 'contacts.sqlite'));
        return NativeDatabase.createInBackground(file);
      }),
      closeStreamsSynchronously: true,
    ),
  );
  ref.onDispose(() => db.close());
  return db;
});

final contactsDaoProvider = Provider<ContactsDao>((ref) {
  return ref.watch(databaseProvider).contactsDao;
});

final syncQueueDaoProvider = Provider<SyncQueueDao>((ref) {
  return ref.watch(databaseProvider).syncQueueDao;
});

final httpHelperProvider = Provider<HttpHelper>((ref) {
  return HttpHelper();
});

final connectivityServiceProvider = Provider<ConnectivityService>((ref) {
  return ConnectivityService();
});

final contactsRemoteDataSourceProvider =
    Provider<ContactsRemoteDataSource>((ref) {
  return ContactsRemoteDataSource(
    httpHelper: ref.watch(httpHelperProvider),
  );
});

final syncEngineProvider = Provider<SyncEngine>((ref) {
  final engine = SyncEngine(
    contactsDao: ref.watch(contactsDaoProvider),
    syncQueueDao: ref.watch(syncQueueDaoProvider),
    remoteDataSource: ref.watch(contactsRemoteDataSourceProvider),
    connectivityService: ref.watch(connectivityServiceProvider),
  );
  ref.onDispose(engine.dispose);
  return engine;
});

final contactsRepositoryProvider = Provider<ContactsRepository>((ref) {
  return ContactsRepositoryImpl(
    contactsDao: ref.watch(contactsDaoProvider),
    syncQueueDao: ref.watch(syncQueueDaoProvider),
    remoteDataSource: ref.watch(contactsRemoteDataSourceProvider),
    connectivityService: ref.watch(connectivityServiceProvider),
    syncEngine: ref.watch(syncEngineProvider),
  );
});

class SearchNotifier extends Notifier<String> {
  @override
  String build() => '';

  void updateQuery(String query) {
    state = query;
  }
}

final searchQueryProvider =
    NotifierProvider<SearchNotifier, String>(SearchNotifier.new);

final contactsStreamProvider =
    StreamProvider.autoDispose<List<Contact>>((ref) {
  final query = ref.watch(searchQueryProvider);
  final repo = ref.watch(contactsRepositoryProvider);
  return repo.watchContacts(query);
});

final contactDetailStreamProvider =
    StreamProvider.autoDispose.family<Contact?, String>((ref, id) {
  final repo = ref.watch(contactsRepositoryProvider);
  return repo.watchById(id);
});

final pendingQueueCountProvider = StreamProvider.autoDispose<int>((ref) {
  final dao = ref.watch(syncQueueDaoProvider);
  return dao.watchPendingCount();
});

final failedQueueCountProvider = StreamProvider.autoDispose<int>((ref) {
  final dao = ref.watch(syncQueueDaoProvider);
  return dao.watchFailedCount();
});

final failedDeleteProvider =
    StreamProvider.autoDispose.family<bool, String>((ref, contactId) {
  final dao = ref.watch(syncQueueDaoProvider);
  return dao.watchFailedDelete(contactId);
});

final connectivityStreamProvider = StreamProvider.autoDispose<bool>((ref) {
  final service = ref.watch(connectivityServiceProvider);
  return service.onConnectivityChanged;
});
