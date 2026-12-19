import 'package:contacts_manager/core/network/connectivity_service.dart';
import 'package:contacts_manager/features/contacts/data/sync/sync_engine.dart';
import 'package:contacts_manager/features/contacts/domain/entities/contact.dart';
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

List<Contact> _buildContacts() => [
  Contact(
    id: 'r_1',
    remoteId: 1,
    firstName: 'Mina',
    lastName: 'Patel',
    email: 'mina@example.com',
    phone: '5551112222',
    company: 'Acme',
    city: 'Pune',
    updatedAt: DateTime(2026, 1, 2),
  ),
  Contact(
    id: 'r_2',
    remoteId: 2,
    firstName: 'Grace',
    lastName: 'Hopper',
    email: 'grace@navy.mil',
    phone: '5559998888',
    company: 'COBOL Labs',
    city: 'New York',
    updatedAt: DateTime(2026, 1, 2),
  ),
];

List<Contact> _filterContacts(List<Contact> contacts, String query) {
  final tokens = query
      .trim()
      .toLowerCase()
      .split(RegExp(r'\s+'))
      .where((token) => token.isNotEmpty);
  if (tokens.isEmpty) return contacts;
  return contacts.where((contact) {
    final haystack = [
      contact.firstName,
      contact.lastName,
      contact.email,
      contact.phone,
      contact.company,
      contact.city,
    ].join(' ').toLowerCase();
    return tokens.every(haystack.contains);
  }).toList();
}

Future<void> _pumpSearchScreen(
  WidgetTester tester, {
  required MockContactsRepository repository,
  required MockConnectivityService connectivityService,
  required MockSyncEngine syncEngine,
}) async {
  when(() => repository.watchContacts(any())).thenAnswer((invocation) {
    final query = invocation.positionalArguments.first as String;
    return Stream.value(_filterContacts(_buildContacts(), query));
  });
  when(() => repository.fetchNextPage()).thenAnswer((_) async => false);
  when(() => repository.searchRemote(any())).thenAnswer((_) async {});
  when(() => connectivityService.hasConnection).thenAnswer((_) async => true);
  when(() => syncEngine.triggerSync()).thenAnswer((_) async {});

  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        contactsRepositoryProvider.overrideWith((ref) => repository),
        connectivityServiceProvider.overrideWith((ref) => connectivityService),
        syncEngineProvider.overrideWith((ref) => syncEngine),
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

void main() {
  setUp(() {
    registerFallbackValue('');
  });

  testWidgets('filters contacts only after the 350ms debounce', (tester) async {
    final repository = MockContactsRepository();
    final connectivityService = MockConnectivityService();
    final syncEngine = MockSyncEngine();

    await _pumpSearchScreen(
      tester,
      repository: repository,
      connectivityService: connectivityService,
      syncEngine: syncEngine,
    );

    expect(find.text('Mina Patel'), findsOneWidget);
    expect(find.text('Grace Hopper'), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'mina');
    await tester.pump(const Duration(milliseconds: 200));

    expect(find.text('Mina Patel'), findsOneWidget);
    expect(find.text('Grace Hopper'), findsOneWidget);

    await tester.pump(const Duration(milliseconds: 200));
    await tester.pump();

    expect(find.text('Mina Patel'), findsOneWidget);
    expect(find.text('Grace Hopper'), findsNothing);
  });

  testWidgets('rapid typing applies only the final query once', (
    tester,
  ) async {
    final repository = MockContactsRepository();
    final connectivityService = MockConnectivityService();
    final syncEngine = MockSyncEngine();

    await _pumpSearchScreen(
      tester,
      repository: repository,
      connectivityService: connectivityService,
      syncEngine: syncEngine,
    );

    final field = find.byType(TextField);
    await tester.enterText(field, 'mi');
    await tester.pump(const Duration(milliseconds: 100));
    await tester.enterText(field, 'mina');
    await tester.pump(const Duration(milliseconds: 100));
    await tester.enterText(field, 'mina patel');
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump();

    verify(() => repository.searchRemote('mina patel')).called(1);
    verifyNever(() => repository.searchRemote('mi'));
    verifyNever(() => repository.searchRemote('mina'));
    expect(find.text('Mina Patel'), findsOneWidget);
    expect(find.text('Grace Hopper'), findsNothing);
  });

  testWidgets('clearing the field restores the full list', (tester) async {
    final repository = MockContactsRepository();
    final connectivityService = MockConnectivityService();
    final syncEngine = MockSyncEngine();

    await _pumpSearchScreen(
      tester,
      repository: repository,
      connectivityService: connectivityService,
      syncEngine: syncEngine,
    );

    await tester.enterText(find.byType(TextField), 'mina');
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump();
    expect(find.text('Grace Hopper'), findsNothing);

    await tester.tap(find.byIcon(Icons.clear));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump();

    expect(find.text('Mina Patel'), findsOneWidget);
    expect(find.text('Grace Hopper'), findsOneWidget);
  });

  testWidgets('a failing remote search does not break the local list', (
    tester,
  ) async {
    final repository = MockContactsRepository();
    final connectivityService = MockConnectivityService();
    final syncEngine = MockSyncEngine();

    await _pumpSearchScreen(
      tester,
      repository: repository,
      connectivityService: connectivityService,
      syncEngine: syncEngine,
    );
    when(() => repository.searchRemote(any())).thenAnswer(
      (_) async => throw StateError('network down'),
    );

    await tester.enterText(find.byType(TextField), 'mina');
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump();

    expect(tester.takeException(), isNull);
    expect(find.text('Mina Patel'), findsOneWidget);
    expect(find.text('Grace Hopper'), findsNothing);
  });

  testWidgets('cancels the debounce timer on dispose', (tester) async {
    final repository = MockContactsRepository();
    final connectivityService = MockConnectivityService();
    final syncEngine = MockSyncEngine();

    await _pumpSearchScreen(
      tester,
      repository: repository,
      connectivityService: connectivityService,
      syncEngine: syncEngine,
    );

    await tester.enterText(find.byType(TextField), 'mina');
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(milliseconds: 400));

    verifyNever(() => repository.searchRemote(any()));
    expect(tester.takeException(), isNull);
  });
}
