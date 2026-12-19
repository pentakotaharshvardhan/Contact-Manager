import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:contacts_manager/features/contacts/presentation/providers/contacts_providers.dart';
import 'package:contacts_manager/features/contacts/presentation/widgets/avatar_widget.dart';

void main() {
  const onePixelPngBase64 =
      'data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNkYAAAAAYAAjCB0C8AAAAASUVORK5CYII=';

  testWidgets('displays capital initials from first and last name when empty', (
    tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          connectivityStreamProvider.overrideWith((ref) => Stream.value(true)),
        ],
        child: const MaterialApp(
          home: Scaffold(
            body: AvatarWidget(
              avatarUrl: '',
              firstName: 'john',
              lastName: 'doe',
            ),
          ),
        ),
      ),
    );

    expect(find.text('JD'), findsOneWidget);
  });

  testWidgets(
    'uses the first Unicode character for emoji and non-Latin names',
    (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            connectivityStreamProvider.overrideWith(
              (ref) => Stream.value(true),
            ),
          ],
          child: const MaterialApp(
            home: Scaffold(
              body: AvatarWidget(
                avatarUrl: '',
                firstName: '😀张',
                lastName: '李',
              ),
            ),
          ),
        ),
      );

      expect(find.text('😀李'), findsOneWidget);
    },
  );

  testWidgets('renders MemoryImage when avatarUrl is a Base64 data URI', (
    tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          connectivityStreamProvider.overrideWith((ref) => Stream.value(false)),
        ],
        child: const MaterialApp(
          home: Scaffold(
            body: AvatarWidget(
              avatarUrl: onePixelPngBase64,
              firstName: 'Ada',
              lastName: 'Lovelace',
            ),
          ),
        ),
      ),
    );

    final image = tester.widget<Image>(find.byType(Image));
    expect(image.image, isA<MemoryImage>());
  });

  testWidgets(
    'shows initials when offline for HTTP URL and switches to Image.network when online',
    (tester) async {
      final controller = StreamController<bool>();
      addTearDown(controller.close);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            connectivityStreamProvider.overrideWith((ref) => controller.stream),
          ],
          child: const MaterialApp(
            home: Scaffold(
              body: AvatarWidget(
                avatarUrl: 'https://dummyjson.com/icon/emilys/128',
                firstName: 'Emily',
                lastName: 'Johnson',
              ),
            ),
          ),
        ),
      );

      controller.add(false);
      await tester.pump(Duration.zero);
      await tester.pump();
      expect(find.text('EJ'), findsOneWidget);
      expect(find.byType(Image), findsNothing);

      controller.add(true);
      await tester.pump(Duration.zero);
      await tester.pump();
      expect(find.byType(Image), findsOneWidget);
    },
  );
}
