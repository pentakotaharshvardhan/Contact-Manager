import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:mocktail/mocktail.dart';
import 'package:contacts_manager/features/contacts/domain/entities/contact.dart';
import 'package:contacts_manager/features/contacts/domain/entities/sync_status.dart';
import 'package:contacts_manager/features/contacts/domain/repositories/contacts_repository.dart';
import 'package:contacts_manager/features/contacts/presentation/providers/contacts_providers.dart';
import 'package:contacts_manager/features/contacts/presentation/screens/contact_detail_screen.dart';

class MockContactsRepository extends Mock implements ContactsRepository {}

Contact buildFailedContact() {
  return Contact(
    id: 'r_7',
    remoteId: 7,
    firstName: 'Grace',
    lastName: 'Hopper',
    email: 'grace@example.com',
    phone: '1234567890',
    syncStatus: SyncStatus.failed,
    isDeleted: false,
    updatedAt: DateTime(2024, 1, 1),
  );
}

Future<void> pumpDetail(
  WidgetTester tester, {
  required Contact contact,
  required bool failedDelete,
  required ContactsRepository repository,
  double textScale = 1,
}) async {
  final router = GoRouter(
    initialLocation: '/contact/${contact.id}',
    routes: [
      GoRoute(
        path: '/',
        builder: (context, state) => const Scaffold(body: Text('Home')),
      ),
      GoRoute(
        path: '/contact/:id',
        builder: (context, state) =>
            ContactDetailScreen(contactId: state.pathParameters['id']!),
      ),
    ],
  );

  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        contactsRepositoryProvider.overrideWith((ref) => repository),
        contactDetailStreamProvider.overrideWith(
          (ref, id) => Stream.value(contact),
        ),
        failedDeleteProvider.overrideWith(
          (ref, id) => Stream.value(failedDelete),
        ),
        connectivityStreamProvider.overrideWith(
          (ref) => const Stream<bool>.empty(),
        ),
      ],
      child: MaterialApp.router(
        routerConfig: router,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
      ),
    ),
  );
  await tester.pump();
  await tester.pump();
}

void main() {
  testWidgets(
    'failed delete shows Delete failed, Retry delete and Keep contact',
    (tester) async {
      final repository = MockContactsRepository();
      when(() => repository.keepContact('r_7')).thenAnswer((_) async {});
      when(() => repository.retryFailed()).thenAnswer((_) async {});

      await pumpDetail(
        tester,
        contact: buildFailedContact(),
        failedDelete: true,
        repository: repository,
      );

      expect(find.text('Delete failed'), findsOneWidget);
      expect(find.text('Retry delete'), findsOneWidget);
      expect(find.text('Keep contact'), findsOneWidget);
      expect(find.text('Failed'), findsOneWidget);

      await tester.tap(find.text('Keep contact'));
      await tester.pump();

      verify(() => repository.keepContact('r_7')).called(1);
    },
  );

  testWidgets('Retry delete resets failed items through retryFailed', (
    tester,
  ) async {
    final repository = MockContactsRepository();
    when(() => repository.retryFailed()).thenAnswer((_) async {});

    await pumpDetail(
      tester,
      contact: buildFailedContact(),
      failedDelete: true,
      repository: repository,
    );

    await tester.tap(find.text('Retry delete'));
    await tester.pump();

    verify(() => repository.retryFailed()).called(1);
  });

  testWidgets(
    'long Unicode names and failed-delete actions fit small rotated screens',
    (tester) async {
      tester.view.physicalSize = const Size(320, 568);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final repository = MockContactsRepository();
      final longName = '${'😀' * 50}${'张' * 150}';
      final contact = buildFailedContact().copyWith(
        firstName: longName,
        lastName: '',
        bloodGroup: 'AB+',
      );

      await pumpDetail(
        tester,
        contact: contact,
        failedDelete: true,
        repository: repository,
        textScale: 2.0,
      );

      expect(find.text(longName), findsOneWidget);
      expect(find.text('Delete failed'), findsOneWidget);
      expect(find.text('Retry delete'), findsOneWidget);
      expect(find.text('Keep contact'), findsOneWidget);
      expect(tester.takeException(), isNull);

      tester.view.physicalSize = const Size(568, 320);
      await tester.pump();
      await tester.pump();

      expect(find.text('Delete failed'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('delete asks for confirmation and respects cancel', (
    tester,
  ) async {
    final repository = MockContactsRepository();
    when(() => repository.delete('r_7')).thenAnswer((_) async {});

    await pumpDetail(
      tester,
      contact: buildFailedContact(),
      failedDelete: false,
      repository: repository,
    );

    final deleteButton = find.text('Delete');
    await tester.ensureVisible(deleteButton);
    await tester.tap(deleteButton);
    await tester.pumpAndSettle();

    expect(find.text('Delete Contact'), findsOneWidget);
    expect(
      find.text('Are you sure you want to delete Grace Hopper?'),
      findsOneWidget,
    );
    verifyNever(() => repository.delete('r_7'));

    await tester.tap(find.widgetWithText(TextButton, 'Cancel'));
    await tester.pumpAndSettle();

    expect(find.text('Delete Contact'), findsNothing);
    verifyNever(() => repository.delete('r_7'));

    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.widgetWithText(TextButton, 'Delete'),
      ),
    );
    await tester.pumpAndSettle();

    verify(() => repository.delete('r_7')).called(1);
    expect(find.text('Home'), findsOneWidget);
  });

  testWidgets('non-delete failure shows sync failure without Keep contact', (
    tester,
  ) async {
    final repository = MockContactsRepository();
    when(() => repository.retryFailed()).thenAnswer((_) async {});

    await pumpDetail(
      tester,
      contact: buildFailedContact(),
      failedDelete: false,
      repository: repository,
    );

    expect(find.text('Sync failed'), findsOneWidget);
    expect(find.text('Retry Sync'), findsOneWidget);
    expect(find.text('Delete failed'), findsNothing);
    expect(find.text('Keep contact'), findsNothing);
  });
}
