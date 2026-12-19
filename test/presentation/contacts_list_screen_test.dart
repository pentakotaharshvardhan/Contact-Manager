import 'dart:async';

import 'package:contacts_manager/core/error/failures.dart';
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
  Stream<bool>? connectivityStream,
  int pendingQueueCount = 0,
  int failedQueueCount = 0,
  double textScale = 1,
}) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        contactsRepositoryProvider.overrideWith((ref) => repository),
        connectivityServiceProvider.overrideWith((ref) => connectivityService),
        syncEngineProvider.overrideWith((ref) => syncEngine),
        contactsStreamProvider.overrideWith((ref) => contactsStream),
        connectivityStreamProvider.overrideWith(
          (ref) => connectivityStream ?? const Stream<bool>.empty(),
        ),
        pendingQueueCountProvider.overrideWith(
          (ref) => Stream.value(pendingQueueCount),
        ),
        failedQueueCountProvider.overrideWith(
          (ref) => Stream.value(failedQueueCount),
        ),
      ],
      child: MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
        home: const ContactsListScreen(),
      ),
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

  testWidgets('keeps offline contacts pending without showing failed status', (
    tester,
  ) async {
    final repository = MockContactsRepository();
    final connectivityService = MockConnectivityService();
    final syncEngine = MockSyncEngine();

    when(
      () => connectivityService.hasConnection,
    ).thenAnswer((_) async => false);
    when(() => syncEngine.triggerSync()).thenAnswer((_) async {});

    final pendingContact = _buildContact().copyWith(
      id: 'c_offline',
      syncStatus: SyncStatus.pending,
    );
    await _pumpContactsScreen(
      tester,
      repository: repository,
      connectivityService: connectivityService,
      syncEngine: syncEngine,
      contactsStream: Stream.value([pendingContact]),
      connectivityStream: Stream.value(false),
      pendingQueueCount: 1,
    );

    expect(find.text('Mina Patel'), findsOneWidget);
    expect(find.text('Pending'), findsOneWidget);
    expect(find.text('Failed'), findsNothing);
    expect(find.text('1 change waiting to sync'), findsOneWidget);
    expect(find.text('1 change failed to sync'), findsNothing);
    expect(
      find.text('Offline - saved changes stay on this device'),
      findsOneWidget,
    );
    verifyNever(() => repository.fetchNextPage());
  });

  testWidgets('connection drop mid-pagination keeps rows and retries cleanly', (
    tester,
  ) async {
    final repository = MockContactsRepository();
    final connectivityService = MockConnectivityService();
    final syncEngine = MockSyncEngine();

    when(() => connectivityService.hasConnection).thenAnswer((_) async => true);
    when(() => syncEngine.triggerSync()).thenAnswer((_) async {});
    var calls = 0;
    var allowSuccess = false;
    when(() => repository.fetchNextPage()).thenAnswer((_) async {
      calls++;
      if (calls == 1) return true;
      if (!allowSuccess) throw const NetworkFailure();
      return false;
    });

    final contacts = List.generate(
      10,
      (index) => _buildContact().copyWith(
        id: 'remote_$index',
        firstName: 'Contact $index',
      ),
    );
    await _pumpContactsScreen(
      tester,
      repository: repository,
      connectivityService: connectivityService,
      syncEngine: syncEngine,
      contactsStream: Stream.value(contacts),
    );
    expect(find.textContaining('Contact 0'), findsOneWidget);

    await tester.fling(find.byType(ListView), const Offset(0, -800), 1000);
    await tester.pumpAndSettle();

    expect(find.textContaining('Contact '), findsWidgets);
    expect(find.text('Could not load more contacts. Retry'), findsOneWidget);

    allowSuccess = true;
    await tester.tap(find.text('Could not load more contacts. Retry'));
    await tester.pumpAndSettle();

    expect(find.textContaining('Contact '), findsWidgets);
    expect(find.text('Could not load more contacts. Retry'), findsNothing);
    expect(calls, greaterThanOrEqualTo(3));
  });

  testWidgets(
    'long Unicode names do not overflow on small screens, rotation or large text',
    (tester) async {
      tester.view.physicalSize = const Size(320, 568);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final repository = MockContactsRepository();
      final connectivityService = MockConnectivityService();
      final syncEngine = MockSyncEngine();

      when(
        () => connectivityService.hasConnection,
      ).thenAnswer((_) async => true);
      when(() => repository.fetchNextPage()).thenAnswer((_) async => false);
      when(() => syncEngine.triggerSync()).thenAnswer((_) async {});

      final longName = '${'😀' * 50}${'张' * 150}';
      final contact = _buildContact().copyWith(
        id: 'c_unicode',
        firstName: longName,
        lastName: '',
        bloodGroup: 'AB+',
        syncStatus: SyncStatus.pending,
      );

      await _pumpContactsScreen(
        tester,
        repository: repository,
        connectivityService: connectivityService,
        syncEngine: syncEngine,
        contactsStream: Stream.value([contact]),
        textScale: 2.0,
      );

      expect(find.text('Pending'), findsOneWidget);
      final title = tester.widget<Text>(find.text(longName));
      expect(title.maxLines, 1);
      expect(title.overflow, TextOverflow.ellipsis);
      expect(find.text('AB+'), findsOneWidget);
      expect(tester.takeException(), isNull);

      tester.view.physicalSize = const Size(568, 320);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.text('Pending'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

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
