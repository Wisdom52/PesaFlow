import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaflow/categories.dart';
import 'package:pesaflow/main.dart';
import 'package:pesaflow/rules.dart';
import 'package:pesaflow/screens/transaction_tile.dart';
import 'package:pesaflow/theme.dart';

TransactionItem parse(String text) => FinancialMessageParser.parse(text, sender: 'MPESA', date: DateTime(2026, 11, 3))!;

final toJane = parse(
    'SGH7K2L9QA Confirmed. Ksh1,500.00 sent to JANE WANJIKU 0712345678 on 3/11/26 at 2:15 PM. New M-PESA balance is Ksh4,200.50.');
final fromJaneMasked = parse(
    'SGH7K2L9QB Confirmed. You have received Ksh500.00 from Jane  Wanjiku 0712***678 on 4/11/26 at 9:00 AM. New M-PESA balance is Ksh4,700.50.');
final kplc = parse(
    'SGH7K2L9QC Confirmed. Ksh1,000.00 sent to KPLC PREPAID for account 54 321 678 on 5/11/26 at 8:00 AM. New M-PESA balance is Ksh3,700.50.');

CategoryRule rule(RuleKind kind, String value, String category) =>
    CategoryRule(kind: kind, value: value, category: category);

void main() {
  test('a name matches the recipient or sender, ignoring case and spaces', () {
    final byName = rule(RuleKind.name, 'jane wanjiku', 'Family');
    expect(byName.matches(toJane), isTrue);
    expect(byName.matches(fromJaneMasked), isTrue);
    expect(byName.matches(kplc), isFalse);
  });

  test('a phone number matches in any format, and partly hidden numbers', () {
    for (final value in ['0712345678', '+254 712 345 678', '712345678']) {
      final byPhone = rule(RuleKind.phone, value, 'Family');
      expect(byPhone.matches(toJane), isTrue, reason: value);
      expect(byPhone.matches(fromJaneMasked), isTrue, reason: value);
    }
    expect(rule(RuleKind.phone, '0712345679', 'Family').matches(toJane), isFalse);
    expect(rule(RuleKind.phone, '0799345678', 'Family').matches(fromJaneMasked), isFalse);
  });

  test('an account number matches with or without spaces', () {
    expect(kplc.accountNumber, isNotNull);
    expect(rule(RuleKind.account, '54321678', 'Electricity').matches(kplc), isTrue);
    expect(rule(RuleKind.account, '54321679', 'Electricity').matches(kplc), isFalse);
  });

  test('rules fill in empty categories only, and the most specific rule wins', () {
    final rules = [
      rule(RuleKind.name, 'JANE WANJIKU', 'Family'),
      rule(RuleKind.phone, '0712345678', 'Loans'),
      rule(RuleKind.name, 'KPLC PREPAID', 'Bills'),
      rule(RuleKind.account, '54321678', 'Electricity'),
    ];
    final chosen = toJane.withUserCategory('Gifts');
    final result = applyRules([chosen, fromJaneMasked, kplc], rules);
    expect([for (final tx in result) tx.userCategory], ['Gifts', 'Loans', 'Electricity']);
  });

  test('rules are checked and saved', () {
    expect(ruleValueProblem(RuleKind.phone, '0712***678'), isNotNull);
    expect(ruleValueProblem(RuleKind.phone, '12345'), isNotNull);
    expect(ruleValueProblem(RuleKind.name, ' '), isNotNull);
    expect(ruleValueProblem(RuleKind.phone, '0712 345 678'), isNull);
    final saved = CategoryRule.fromJson(jsonDecode(jsonEncode(rule(RuleKind.account, '123', 'Rent').toJson())));
    expect((saved.kind, saved.value, saved.category), (RuleKind.account, '123', 'Rent'));
    expect(rule(RuleKind.phone, '0712345678', 'A').key, rule(RuleKind.phone, '+254712345678', 'B').key);
  });

  testWidgets('choosing a category offers a rule for next time', (tester) async {
    tester.view.physicalSize = const Size(1200, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final rules = <CategoryRule>[];
    final actions = CategoryActions(
      names: () => ['Family'],
      count: (_) => 0,
      assign: (_, _) {},
      add: (_) => null,
      delete: (_) {},
      rules: () => rules,
      addRule: (r) {
        rules.add(r);
        return 2;
      },
      deleteRule: rules.remove,
    );
    await tester.pumpWidget(MaterialApp(
      theme: buildTheme(),
      home: Scaffold(body: TransactionListTile(item: toJane, categoryActions: actions)),
    ));

    await tester.tap(find.text('JANE WANJIKU'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Change category'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Family'));
    await tester.pumpAndSettle();

    expect(find.text('Do this automatically?'), findsOneWidget);
    expect(find.text('0712345678'), findsOneWidget);
    await tester.tap(find.text('JANE WANJIKU').last);
    await tester.pumpAndSettle();
    expect(rules.single.kind, RuleKind.name);
    expect(rules.single.category, 'Family');
    expect(find.text('Moved to Family. Rule added. 2 other transactions moved to Family.'), findsOneWidget);
  });
}
