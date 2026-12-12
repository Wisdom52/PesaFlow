import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:pesaflow/main.dart';

void main() {
  final samples = jsonDecode(File('test/samples/mpesa_messages.json').readAsStringSync()) as Map<String, dynamic>;

  for (final sample in samples['financial'] as List) {
    test('parses ${sample['name']}', () {
      final item = FinancialMessageParser.parse(sample['text'] as String, sender: 'MPESA');
      expect(item, isNotNull);
      final json = item!.toJson();
      final expected = sample['expected'] as Map<String, dynamic>;
      expect({for (final key in expected.keys) key: json[key]}, expected);
    });
  }

  for (final text in samples['not_financial'] as List) {
    test('rejects "$text"', () {
      expect(FinancialMessageParser.parse(text as String, sender: 'MPESA'), isNull);
    });
  }

  test('the same SMS has the same key, a notice sharing its ID does not', () {
    const payment =
        'SGH7K2L9QA Confirmed. Ksh1,500.00 sent to JANE WANJIKU 0712345678 on 3/11/26 at 2:15 PM. New M-PESA balance is Ksh4,200.50.';
    const notice = 'SGH7K2L9QA Confirmed. Fuliza M-PESA amount is Ksh 100.00. Interest charged Ksh 1.00.';
    String key(String text) => FinancialMessageParser.parse(text, sender: 'MPESA')!.dedupeKey;
    expect(key(payment), key(payment));
    expect(key(payment), isNot(key(notice)));
  });
}
