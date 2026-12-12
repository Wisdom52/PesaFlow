import 'package:flutter_test/flutter_test.dart';

import 'package:pesaflow/main.dart';

void main() {
  testWidgets('shows no data when sign-in is not set up', (WidgetTester tester) async {
    await tester.pumpWidget(const PesaFlowApp());
    expect(find.textContaining('Sign-in is not available'), findsOneWidget);
    expect(find.byType(MainNavigationScreen), findsNothing);
  });
}
