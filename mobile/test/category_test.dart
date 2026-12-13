import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaflow/categories.dart';
import 'package:pesaflow/cloud_sync.dart';
import 'package:pesaflow/main.dart';
import 'package:pesaflow/screens/transaction_tile.dart';
import 'package:pesaflow/theme.dart';

const payment =
    'SGH7K2L9QA Confirmed. Ksh1,500.00 sent to JANE WANJIKU 0712345678 on 3/11/26 at 2:15 PM. New M-PESA balance is Ksh4,200.50.';
const noId = 'You have received Ksh250.00 from JOHN DOE on 4/11/26 at 9:00 AM. New M-PESA balance is Ksh4,450.50.';

TransactionItem parse(String text) => FinancialMessageParser.parse(text, sender: 'MPESA', date: DateTime(2026, 11, 3))!;

TransactionItem restore(TransactionItem item) =>
    CloudSync.fromRow(jsonDecode(jsonEncode(CloudSync.toRow(item))) as Map<String, dynamic>);

void main() {
  test('new transactions have no category', () {
    expect(parse(payment).userCategory, isNull);
    expect(parse(noId).userCategory, isNull);
  });

  test('a category changes the label, not whether money came in', () {
    final item = parse(noId).withUserCategory('Rent');
    expect(item.userCategory, 'Rent');
    expect(item.isIncome, isTrue);
    expect(item.dedupeKey, parse(noId).dedupeKey);
    expect(item.withUserCategory(null).userCategory, isNull);
  });

  test('a category survives phone storage and the cloud', () {
    final item = parse(payment).withUserCategory('Rent');
    expect(TransactionItem.fromJson(jsonDecode(jsonEncode(item.toJson()))).userCategory, 'Rent');
    expect(CloudSync.toRow(item)['user_category'], 'Rent');
    expect(restore(item).userCategory, 'Rent');
  });

  test('scanning the inbox again keeps categories', () {
    final saved = [parse(payment).withUserCategory('Rent'), restore(parse(noId).withUserCategory('Salary'))];
    final merged = mergeTransactions(
      [parse(payment), parse(noId)],
      saved,
      rereadTexts: {payment, noId},
      keepCategories: true,
    );
    expect({for (final tx in merged) tx.rawText: tx.userCategory}, {payment: 'Rent', noId: 'Salary'});
  });

  test('a new reading of an SMS keeps its category even if its key changed', () {
    final old = TransactionItem.fromJson({...parse(payment).toJson(), 'transaction_type': 'Other', 'user_category': 'Rent'});
    expect(old.dedupeKey, isNot(parse(payment).dedupeKey));
    final merged = mergeTransactions([parse(payment)], [old], rereadTexts: {payment}, keepCategories: true);
    expect(merged.single.userCategory, 'Rent');
  });

  test('syncing does not undo a category removed on this phone', () {
    final local = [parse(payment)];
    final cloud = [restore(parse(payment).withUserCategory('Rent'))];
    expect(mergeTransactions(local, cloud).single.userCategory, isNull);
  });

  test('category names are checked', () {
    expect(categoryNameProblem('', []), isNotNull);
    expect(categoryNameProblem('x' * 31, []), isNotNull);
    expect(categoryNameProblem('rent', ['Rent']), 'You already have this category.');
    expect(categoryNameProblem('School fees', ['Rent']), isNull);
  });

  testWidgets('creating a category and putting a transaction in it', (tester) async {
    tester.view.physicalSize = const Size(1200, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    var item = parse(payment);
    final names = <String>[];
    final actions = CategoryActions(
      names: () => names,
      count: (_) => 0,
      assign: (tx, category) => item = tx.withUserCategory(category),
      add: (name) {
        final problem = categoryNameProblem(name, names);
        if (problem == null) names.add(name);
        return problem;
      },
      delete: names.remove,
      rules: () => [],
      addRule: (_) => 0,
      deleteRule: (_) {},
    );

    await tester.pumpWidget(MaterialApp(
      theme: buildTheme(),
      home: Scaffold(body: TransactionListTile(item: item, categoryActions: actions)),
    ));

    Future<void> openPicker() async {
      await tester.tap(find.text('JANE WANJIKU'));
      await tester.pumpAndSettle();
      expect(find.text(item.userCategory ?? 'Add category'), findsOneWidget);
      await tester.tap(find.byTooltip('Change category'));
      await tester.pumpAndSettle();
    }

    // Create a category from the picker; the transaction goes straight into it
    await openPicker();
    expect(find.text('No category'), findsOneWidget);
    await tester.tap(find.text('New category'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('categoryName')), 'Rent');
    await tester.tap(find.byKey(const Key('saveCategory')));
    await tester.pumpAndSettle();
    expect(names, ['Rent']);
    expect(item.userCategory, 'Rent');
    expect(find.text('Do this automatically?'), findsOneWidget);
    await tester.tap(find.text('No, just this one'));
    await tester.pumpAndSettle();
    expect(find.text('Moved to Rent'), findsOneWidget);

    // A duplicate name is refused
    await tester.pumpWidget(MaterialApp(
      theme: buildTheme(),
      home: Scaffold(body: TransactionListTile(item: item, categoryActions: actions)),
    ));
    await openPicker();
    await tester.tap(find.text('New category'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('categoryName')), 'rent');
    await tester.tap(find.byKey(const Key('saveCategory')));
    await tester.pumpAndSettle();
    expect(find.text('You already have this category.'), findsOneWidget);
    expect(names, ['Rent']);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();

    // Taking it out of the category
    await tester.tap(find.text('No category'));
    await tester.pumpAndSettle();
    expect(item.userCategory, isNull);
  });
}
