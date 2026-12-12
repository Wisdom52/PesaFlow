import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaflow/main.dart';
import 'package:pesaflow/screens/transactions_tab.dart';
import 'package:pesaflow/theme.dart';

TransactionItem item(String provider, String category, String recipient) => TransactionItem(
      id: 0,
      provider: provider,
      transactionType: 'Other',
      amount: 100,
      fee: 0,
      recipient: recipient,
      category: category,
      rawText: recipient,
      createdAt: DateTime(2026),
    );

void main() {
  final items = [
    item('M-Pesa', 'Shopping', 'Naivas'),
    item('M-Pesa', 'Transfer', 'Jane'),
    item('KCB', 'Banking', 'Rent'),
    item('Equity Bank', 'Banking', 'Fuel'),
  ];

  Future<void> open(WidgetTester tester, {String? category, String? provider}) => tester.pumpWidget(MaterialApp(
        theme: buildTheme(),
        home: TransactionsTab(
          transactions: items,
          onRefresh: () async {},
          onDownloadExcel: () {},
          initialCategory: category,
          initialProvider: provider,
        ),
      ));

  testWidgets('opens filtered by category, which can be cleared', (tester) async {
    await open(tester, category: 'Shopping');
    expect(find.text('1 transaction'), findsOneWidget);
    expect(find.text('Naivas'), findsOneWidget);
    await tester.tap(find.byTooltip('Show all categories'));
    await tester.pump();
    expect(find.text('4 transactions'), findsOneWidget);
  });

  testWidgets('filters by one account, or by all banks', (tester) async {
    await open(tester, provider: 'KCB');
    expect(find.text('Rent'), findsOneWidget);
    expect(find.text('Fuel'), findsNothing);
    await tester.ensureVisible(find.text('Banks'));
    await tester.tap(find.text('Banks'));
    await tester.pump();
    expect(find.text('2 transactions'), findsOneWidget);
  });
}
