import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaflow/categories.dart';
import 'package:pesaflow/main.dart';
import 'package:pesaflow/screens/transactions_tab.dart';
import 'package:pesaflow/screens/transaction_tile.dart';
import 'package:pesaflow/theme.dart';

TransactionItem item(String provider, String? category, String recipient, {DateTime? at, String type = 'Other'}) =>
    TransactionItem(
      id: 0,
      provider: provider,
      transactionType: type,
      amount: 100,
      fee: 0,
      recipient: recipient,
      category: 'General',
      userCategory: category,
      rawText: recipient,
      createdAt: at ?? DateTime(2026),
    );

void main() {
  final items = [
    item('M-Pesa', 'Food', 'Naivas'),
    item('M-Pesa', null, 'Jane'),
    item('KCB', 'Housing', 'Rent'),
    item('Equity Bank', null, 'Fuel'),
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
    await open(tester, category: 'Food');
    expect(find.text('1 transaction'), findsOneWidget);
    expect(find.text('Naivas'), findsOneWidget);
    await tester.tap(find.byTooltip('Show all categories'));
    await tester.pump();
    expect(find.text('4 transactions'), findsOneWidget);
  });

  testWidgets('shows the transactions in no category', (tester) async {
    await open(tester, category: noCategory);
    expect(find.text('No category'), findsOneWidget);
    expect(find.text('2 transactions'), findsOneWidget);
    expect(find.text('Jane'), findsOneWidget);
    expect(find.text('Fuel'), findsOneWidget);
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

  testWidgets('heads transactions with their dates, newest first', (tester) async {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day, 9);
    final dated = [
      item('M-Pesa', null, 'Old', at: DateTime(2024, 3, 5, 10)),
      item('M-Pesa', null, 'Lunch', at: today),
      item('M-Pesa', null, 'Salary', at: today.add(const Duration(hours: 1)), type: 'Received'),
      item('M-Pesa', null, 'Bus', at: today.subtract(const Duration(days: 1))),
    ];
    await tester.pumpWidget(MaterialApp(
      theme: buildTheme(),
      home: TransactionsTab(transactions: dated, onRefresh: () async {}, onDownloadExcel: () {}),
    ));

    final order = tester
        .widgetList<Text>(find.byType(Text))
        .map((t) => t.data)
        .where((t) => ['Today', 'Salary', 'Lunch', 'Yesterday', 'Bus', 'Tue, 5 Mar 2024', 'Old'].contains(t))
        .toList();
    expect(order, ['Today', 'Salary', 'Lunch', 'Yesterday', 'Bus', 'Tue, 5 Mar 2024', 'Old']);
    // Each heading shows that day's money in and out.
    expect(find.text('+KSh 100.00'), findsNWidgets(2)); // heading and row
    expect(find.text('-KSh 100.00'), findsNWidgets(6));
    // Rows show the time, since the heading shows the date.
    expect(tester.widget<TransactionListTile>(find.byType(TransactionListTile).first).showTime, isTrue);
  });

  testWidgets('filters by date, and the date filter can be cleared', (tester) async {
    final now = DateTime.now();
    final dated = [
      item('M-Pesa', null, 'Now', at: now),
      item('M-Pesa', null, 'Long ago', at: DateTime(2024, 3, 5)),
    ];
    await tester.pumpWidget(MaterialApp(
      theme: buildTheme(),
      home: TransactionsTab(transactions: dated, onRefresh: () async {}, onDownloadExcel: () {}),
    ));
    expect(find.text('2 transactions'), findsOneWidget);

    await tester.tap(find.text('Any date'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Last 7 days'));
    await tester.pumpAndSettle();
    expect(find.text('1 transaction'), findsOneWidget);
    expect(find.text('Now'), findsOneWidget);
    expect(find.text('Long ago'), findsNothing);
    expect(find.text('Last 7 days'), findsOneWidget);

    await tester.tap(find.byTooltip('Show all dates'));
    await tester.pump();
    expect(find.text('2 transactions'), findsOneWidget);
    expect(find.text('Any date'), findsOneWidget);
  });

  test('labels days and ranges', () {
    final now = DateTime(2026, 12, 13, 15);
    expect(dayLabel(DateTime(2026, 12, 13), now: now), 'Today');
    expect(dayLabel(DateTime(2026, 12, 12), now: now), 'Yesterday');
    expect(dayLabel(DateTime(2026, 12, 1), now: now), 'Tue, 1 Dec');
    expect(dayLabel(DateTime(2025, 12, 1), now: now), 'Mon, 1 Dec 2025');
    expect(rangeLabel(DateTimeRange(start: DateTime(2024, 1, 2), end: DateTime(2024, 1, 2))), '2 Jan 2024');
  });
}
