import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:contacts_manager/features/contacts/domain/repositories/contacts_repository.dart';
import 'package:contacts_manager/features/contacts/presentation/providers/contacts_providers.dart';
import 'package:contacts_manager/features/contacts/presentation/widgets/sync_status_banner.dart';

class MockContactsRepository extends Mock implements ContactsRepository {}

void main() {
  Future<void> pumpBanner(
    WidgetTester tester, {
    required int pendingCount,
    required int failedCount,
    ContactsRepository? repository,
  }) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          pendingQueueCountProvider.overrideWith(
            (ref) => Stream.value(pendingCount),
          ),
          failedQueueCountProvider.overrideWith(
            (ref) => Stream.value(failedCount),
          ),
          if (repository != null)
            contactsRepositoryProvider.overrideWith((ref) => repository),
        ],
        child: const MaterialApp(
          home: Scaffold(body: SyncStatusBanner()),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
  }

  testWidgets('shows a neutral banner for pending queue items', (
    tester,
  ) async {
    await pumpBanner(tester, pendingCount: 2, failedCount: 0);

    expect(find.text('2 changes waiting to sync'), findsOneWidget);
    expect(find.text('Retry'), findsNothing);
  });

  testWidgets('shows a red failed banner and retries all failed items', (
    tester,
  ) async {
    final repository = MockContactsRepository();
    when(() => repository.retryFailed()).thenAnswer((_) async {});

    await pumpBanner(
      tester,
      pendingCount: 0,
      failedCount: 1,
      repository: repository,
    );

    expect(find.text('1 change failed to sync'), findsOneWidget);
    await tester.tap(find.text('Retry'));
    await tester.pump();

    verify(() => repository.retryFailed()).called(1);
  });

  testWidgets('shows both banners when pending and failed items exist', (
    tester,
  ) async {
    await pumpBanner(tester, pendingCount: 1, failedCount: 2);

    expect(find.text('1 change waiting to sync'), findsOneWidget);
    expect(find.text('2 changes failed to sync'), findsOneWidget);
  });
}
