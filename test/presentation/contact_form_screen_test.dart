import 'dart:async';

import 'package:contacts_manager/features/contacts/domain/entities/contact_draft.dart';
import 'package:contacts_manager/features/contacts/domain/repositories/contacts_repository.dart';
import 'package:contacts_manager/features/contacts/presentation/providers/contacts_providers.dart';
import 'package:contacts_manager/features/contacts/presentation/screens/contact_form_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:mocktail/mocktail.dart';

class MockContactsRepository extends Mock implements ContactsRepository {}

Future<void> _pumpForm(
  WidgetTester tester, {
  required MockContactsRepository repository,
  double textScale = 1,
}) async {
  final router = GoRouter(
    initialLocation: '/contact/new',
    routes: [
      GoRoute(
        path: '/',
        builder: (context, state) => const Scaffold(body: Text('Home')),
      ),
      GoRoute(
        path: '/contact/new',
        builder: (context, state) => const ContactFormScreen(),
      ),
    ],
  );

  await tester.pumpWidget(
    ProviderScope(
      overrides: [contactsRepositoryProvider.overrideWith((ref) => repository)],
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
  await tester.pumpAndSettle();
}

Future<void> _tapSave(WidgetTester tester) async {
  final saveButton = find.text('Save Contact');
  await tester.ensureVisible(saveButton);
  await tester.tap(saveButton);
}

void main() {
  setUpAll(() {
    registerFallbackValue(const ContactDraft());
  });

  testWidgets('shows validation messages and does not save an invalid form', (
    tester,
  ) async {
    final repository = MockContactsRepository();
    when(() => repository.create(any())).thenAnswer((_) async {});

    await _pumpForm(tester, repository: repository);

    await _tapSave(tester);
    await tester.pump();

    expect(find.text('Name is required'), findsOneWidget);
    expect(find.text('Email is required'), findsOneWidget);
    expect(find.text('Phone number is required'), findsOneWidget);
    verifyNever(() => repository.create(any()));

    await tester.enterText(
      find.widgetWithText(TextFormField, 'Email *'),
      'not-an-email',
    );
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Phone *'),
      '12345',
    );
    await _tapSave(tester);
    await tester.pump();

    expect(find.text('Name is required'), findsOneWidget);
    expect(find.text('Enter a valid email'), findsOneWidget);
    expect(find.text('Enter a valid phone number'), findsOneWidget);
    verifyNever(() => repository.create(any()));
  });

  testWidgets('double-tapping Save submits one create request', (tester) async {
    final repository = MockContactsRepository();
    final gate = Completer<void>();
    var createCalls = 0;
    when(() => repository.create(any())).thenAnswer((_) async {
      createCalls++;
      await gate.future;
    });

    await _pumpForm(tester, repository: repository);

    final longName = '${'😀' * 50}${'张' * 150}';
    await tester.enterText(
      find.widgetWithText(TextFormField, 'First Name *'),
      longName,
    );
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Email *'),
      'ada@example.com',
    );
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Phone *'),
      '+1 (555) 123-4567',
    );

    final saveButton = find.text('Save Contact');
    await tester.ensureVisible(saveButton);
    await tester.tap(saveButton);
    await tester.tap(saveButton);
    await tester.pump();

    expect(createCalls, 1);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(find.text('Save Contact'), findsNothing);

    gate.complete();
    await tester.pumpAndSettle();

    expect(createCalls, 1);
    expect(find.text('Home'), findsOneWidget);
    final draft = verify(() => repository.create(captureAny())).captured.single;
    expect((draft as ContactDraft).firstName, longName);
    expect(draft.email, 'ada@example.com');
    expect(draft.phone, '+1 (555) 123-4567');
  });

  testWidgets('form fits small rotated screens at large text scale', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final repository = MockContactsRepository();
    when(() => repository.create(any())).thenAnswer((_) async {});

    await _pumpForm(tester, repository: repository, textScale: 2.0);

    expect(tester.takeException(), isNull);
    final saveButton = find.text('Save Contact');
    await tester.ensureVisible(saveButton);
    expect(saveButton, findsOneWidget);
    expect(tester.takeException(), isNull);

    tester.view.physicalSize = const Size(568, 320);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(saveButton, findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
