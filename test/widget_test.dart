import 'package:flutter_test/flutter_test.dart';
import 'package:contacts_manager/app.dart';

void main() {
  testWidgets('App smoke test', (WidgetTester tester) async {
    await tester.pumpWidget(const App());
    expect(find.text('Contacts Manager'), findsOneWidget);
  });
}
