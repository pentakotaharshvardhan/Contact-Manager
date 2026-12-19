import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:contacts_manager/core/theme/theme_provider.dart';
import 'package:contacts_manager/features/contacts/presentation/providers/contacts_providers.dart';
import 'package:contacts_manager/features/contacts/presentation/widgets/network_status_icon.dart';
import 'package:contacts_manager/features/contacts/presentation/widgets/theme_toggle_icon.dart';

class _ThemeTestApp extends ConsumerWidget {
  const _ThemeTestApp();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final themeMode = ref.watch(themeModeProvider);

    return MaterialApp(
      theme: ThemeData(brightness: Brightness.light),
      darkTheme: ThemeData(brightness: Brightness.dark),
      themeMode: themeMode,
      home: Scaffold(
        appBar: AppBar(
          actions: const [NetworkStatusIcon(), ThemeToggleIcon()],
        ),
      ),
    );
  }
}

void main() {
  testWidgets('theme toggle sits right of wifi icon and switches light/dark', (
    tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          connectivityStreamProvider.overrideWith(
            (ref) => Stream.value(true),
          ),
        ],
        child: const _ThemeTestApp(),
      ),
    );
    await tester.pump();

    expect(
      tester.widget<MaterialApp>(find.byType(MaterialApp)).themeMode,
      ThemeMode.light,
    );
    expect(find.byIcon(Icons.wifi), findsOneWidget);
    expect(find.byIcon(Icons.dark_mode_outlined), findsOneWidget);
    expect(
      tester.getCenter(find.byIcon(Icons.wifi)).dx,
      lessThan(tester.getCenter(find.byIcon(Icons.dark_mode_outlined)).dx),
    );

    await tester.tap(find.byTooltip('Switch to dark mode'));
    await tester.pumpAndSettle();

    expect(
      tester.widget<MaterialApp>(find.byType(MaterialApp)).themeMode,
      ThemeMode.dark,
    );
    expect(
      Theme.of(tester.element(find.byType(Scaffold))).brightness,
      Brightness.dark,
    );
    expect(find.byIcon(Icons.light_mode_outlined), findsOneWidget);

    await tester.tap(find.byTooltip('Switch to light mode'));
    await tester.pumpAndSettle();

    expect(
      tester.widget<MaterialApp>(find.byType(MaterialApp)).themeMode,
      ThemeMode.light,
    );
    expect(
      Theme.of(tester.element(find.byType(Scaffold))).brightness,
      Brightness.light,
    );
    expect(find.byIcon(Icons.dark_mode_outlined), findsOneWidget);
  });
}
