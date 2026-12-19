import 'dart:async';

import 'package:contacts_manager/core/network/connectivity_service.dart';
import 'package:contacts_manager/features/contacts/data/sync/sync_engine.dart';
import 'package:contacts_manager/features/contacts/domain/entities/contact.dart';
import 'package:contacts_manager/features/contacts/domain/entities/sync_status.dart';
import 'package:contacts_manager/features/contacts/domain/repositories/contacts_repository.dart';
import 'package:contacts_manager/features/contacts/presentation/providers/contacts_providers.dart';
import 'package:contacts_manager/features/contacts/presentation/screens/contacts_list_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

class MockContactsRepository extends Mock implements ContactsRepository {}

class MockConnectivityService extends Mock implements ConnectivityService {}

class MockSyncEngine extends Mock implements SyncEngine {}

Future<void> _pumpContactsScreen(
  WidgetTester tester, {
  required MockContactsRepository repository,
  required MockConnectivityService connectivityService,
  required MockSyncEngine syncEngine,
  required Stream<List<Contact>> contactsStream,
}) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        contactsRepositoryProvider.overrideWith((ref) => repository),
        connectivityServiceProvider.overrideWith((ref) => connectivityService),
        syncEngineProvider.overrideWith((ref) => syncEngine),
        contactsStreamProvider.overrideWith((ref) => contactsStream),
        connectivityStreamProvider.overrideWith(
          (ref) => const Stream<bool>.empty(),
        ),
        pendingQueueCountProvider.overrideWith((ref) => Stream.value(0)),
        failedQueueCountProvider.overrideWith((ref) => Stream.value(0)),
      ],
      child: const MaterialApp(home: ContactsListScreen()),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 100));
}

Contact _buildContact() {
  return Contact(
    id: 'remote_42',
    remoteId: 42,
    firstName: 'Mina',
    lastName: 'Patel',
    email: 'mina@example.com',
    phone: '',
    updatedAt: DateTime(2026),
    syncStatus: SyncStatus.synced,
  );
}

void main() {
  testWidgets('renders contacts emitted by the contacts stream', (
    tester,
  ) async {
    final repository = MockContactsRepository();
    final connectivityService = MockConnectivityService();
    final syncEngine = MockSyncEngine();

    when(() => connectivityService.hasConnection).thenAnswer((_) async => true);
    when(() => repository.fetchNextPage()).thenAnswer((_) async => false);
    when(() => syncEngine.triggerSync()).thenAnswer((_) async {});

    await _pumpContactsScreen(
      tester,
      repository: repository,
      connectivityService: connectivityService,
      syncEngine: syncEngine,
      contactsStream: Stream.value([_buildContact()]),
    );

    expect(find.text('Mina Patel'), findsOneWidget);
    expect(find.text('mina@example.com'), findsOneWidget);
    expect(find.text('Synced'), findsOneWidget);
  });

  testWidgets('shows pending and failed sync status as text on tiles', (
    tester,
  ) async {
    final repository = MockContactsRepository();
    final connectivityService = MockConnectivityService();
    final syncEngine = MockSyncEngine();

    when(() => connectivityService.hasConnection).thenAnswer((_) async => true);
    when(() => repository.fetchNextPage()).thenAnswer((_) async => false);
    when(() => syncEngine.triggerSync()).thenAnswer((_) async {});

    final base = _buildContact();
    await _pumpContactsScreen(
      tester,
      repository: repository,
      connectivityService: connectivityService,
      syncEngine: syncEngine,
      contactsStream: Stream.value([
        base.copyWith(id: 'c_1', syncStatus: SyncStatus.pending),
        base.copyWith(id: 'c_2', syncStatus: SyncStatus.failed),
      ]),
    );

    expect(find.text('Pending'), findsOneWidget);
    expect(find.text('Failed'), findsOneWidget);
  });

  testWidgets('keeps cached contacts visible after a page load fails', (
    tester,
  ) async {
    final repository = MockContactsRepository();
    final connectivityService = MockConnectivityService();
    final syncEngine = MockSyncEngine();

    when(() => connectivityService.hasConnection).thenAnswer((_) async => true);
    when(
      () => repository.fetchNextPage(),
    ).thenThrow(StateError('remote page failed'));
    when(() => syncEngine.triggerSync()).thenAnswer((_) async {});

    await _pumpContactsScreen(
      tester,
      repository: repository,
      connectivityService: connectivityService,
      syncEngine: syncEngine,
      contactsStream: Stream.value([_buildContact()]),
    );

    expect(find.text('Mina Patel'), findsOneWidget);
    expect(find.text('Could not load more contacts. Retry'), findsOneWidget);
    expect(find.text('Could not load contacts.'), findsNothing);
  });

  testWidgets(
    'shows offline state without fetching on a fresh offline launch',
    (tester) async {
      final repository = MockContactsRepository();
      final connectivityService = MockConnectivityService();
      final syncEngine = MockSyncEngine();

      when(
        () => connectivityService.hasConnection,
      ).thenAnswer((_) async => false);
      when(() => syncEngine.triggerSync()).thenAnswer((_) async {});

      await _pumpContactsScreen(
        tester,
        repository: repository,
        connectivityService: connectivityService,
        syncEngine: syncEngine,
        contactsStream: Stream.value(const <Contact>[]),
      );

      expect(
        find.text('You are offline. Contacts will appear when connected.'),
        findsOneWidget,
      );
      verifyNever(() => repository.fetchNextPage());
    },
  );

  testWidgets('shows the empty state after an empty page loads successfully', (
    tester,
  ) async {
    final repository = MockContactsRepository();
    final connectivityService = MockConnectivityService();
    final syncEngine = MockSyncEngine();

    when(() => connectivityService.hasConnection).thenAnswer((_) async => true);
    when(() => repository.fetchNextPage()).thenAnswer((_) async => false);
    when(() => syncEngine.triggerSync()).thenAnswer((_) async {});

    await _pumpContactsScreen(
      tester,
      repository: repository,
      connectivityService: connectivityService,
      syncEngine: syncEngine,
      contactsStream: Stream.value(const <Contact>[]),
    );

    expect(find.text('No contacts found'), findsOneWidget);
  });

  testWidgets('shows a retry action when the first page fails without cache', (
    tester,
  ) async {
    final repository = MockContactsRepository();
    final connectivityService = MockConnectivityService();
    final syncEngine = MockSyncEngine();

    when(() => connectivityService.hasConnection).thenAnswer((_) async => true);
    when(
      () => repository.fetchNextPage(),
    ).thenThrow(StateError('remote page failed'));
    when(() => syncEngine.triggerSync()).thenAnswer((_) async {});

    await _pumpContactsScreen(
      tester,
      repository: repository,
      connectivityService: connectivityService,
      syncEngine: syncEngine,
      contactsStream: Stream.value(const <Contact>[]),
    );

    expect(find.text('Could not load contacts.'), findsOneWidget);
    expect(find.text('Retry'), findsOneWidget);
  });

  testWidgets('stops showing the spinner when initial loading times out', (
    tester,
  ) async {
    final repository = MockContactsRepository();
    final connectivityService = MockConnectivityService();
    final syncEngine = MockSyncEngine();
    final connectionCheck = Completer<bool>();

    when(
      () => connectivityService.hasConnection,
    ).thenAnswer((_) => connectionCheck.future);
    when(() => syncEngine.triggerSync()).thenAnswer((_) async {});

    await _pumpContactsScreen(
      tester,
      repository: repository,
      connectivityService: connectivityService,
      syncEngine: syncEngine,
      contactsStream: Stream.value(const <Contact>[]),
    );
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    await tester.pump(const Duration(seconds: 10));

    expect(
      find.text('Loading contacts is taking longer than expected.'),
      findsOneWidget,
    );
    expect(find.byType(CircularProgressIndicator), findsNothing);
  });

  testWidgets('handles stream errors with asynchronous-gap stack traces', (
    tester,
  ) async {
    final repository = MockContactsRepository();
    final connectivityService = MockConnectivityService();
    final syncEngine = MockSyncEngine();

    when(() => connectivityService.hasConnection).thenAnswer((_) async => true);
    when(() => repository.fetchNextPage()).thenAnswer((_) async => false);
    when(() => syncEngine.triggerSync()).thenAnswer((_) async {});

    await _pumpContactsScreen(
      tester,
      repository: repository,
      connectivityService: connectivityService,
      syncEngine: syncEngine,
      contactsStream: Stream<List<Contact>>.error(
        StateError('database failure'),
        StackTrace.fromString(
          '===== asynchronous gap ===========================',
        ),
      ),
    );

    expect(find.text('Could not load saved contacts.'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
