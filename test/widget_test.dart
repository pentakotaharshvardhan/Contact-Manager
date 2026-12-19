import 'package:flutter_test/flutter_test.dart';
import 'package:contacts_manager/app.dart';

void main() {
  testWidgets('App smoke test', (WidgetTester tester) async {
    await tester.pumpWidget(const App());
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('Contacts'), findsOneWidget);
  });
}
