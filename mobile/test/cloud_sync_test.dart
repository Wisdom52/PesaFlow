import 'dart:convert';

import 'package:excel/excel.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaflow/cloud_sync.dart';
import 'package:pesaflow/excel_export.dart';
import 'package:pesaflow/main.dart';

const payment =
    'SGH7K2L9QA Confirmed. Ksh1,500.00 sent to JANE WANJIKU 0712345678 on 3/11/26 at 2:15 PM. New M-PESA balance is Ksh4,200.50.';
const noId = 'You have received Ksh250.00 from JOHN DOE on 4/11/26 at 9:00 AM. New M-PESA balance is Ksh4,450.50.';

TransactionItem parse(String text, {DateTime? date}) =>
    FinancialMessageParser.parse(text, sender: 'MPESA', date: date ?? DateTime(2026, 11, 3, 14, 15))!;

/// What comes back after uploading an item
TransactionItem restore(TransactionItem item) =>
    CloudSync.fromRow(jsonDecode(jsonEncode(CloudSync.toRow(item))) as Map<String, dynamic>);

void main() {
  test('the SMS text is never uploaded, not even inside the key', () {
    for (final text in [payment, noId]) {
      final item = parse(text);
      final uploaded = jsonEncode(CloudSync.toRow(item));
      expect(uploaded, isNot(contains('New M-PESA balance')));
      expect(uploaded, isNot(contains('raw_text')));
    }
    expect(parse(noId).transactionId, isNull);
  });

  test('an item survives the trip to the cloud and through phone storage', () {
    for (final text in [payment, noId]) {
      final item = parse(text);
      final restored = TransactionItem.fromJson(restore(item).toJson());
      expect(restored.dedupeKey, item.dedupeKey);
      expect(restored.createdAt, item.createdAt);
      expect(restored.amount, item.amount);
      expect(restored.balance, item.balance);
      expect(restored.rawText, isEmpty);
    }
  });

  test('merging keeps one copy, prefers the one with the SMS, newest first', () {
    final older = parse(payment);
    final newer = parse(noId, date: DateTime(2026, 11, 4));
    final merged = mergeTransactions([older], [restore(older), restore(newer)]);
    expect(merged.map((e) => e.dedupeKey), [newer.dedupeKey, older.dedupeKey]);
    expect(merged.last.rawText, payment);
  });

  test('a new reading of an SMS replaces the old one', () {
    final old = TransactionItem.fromJson({...parse(payment).toJson(), 'transaction_type': 'Other'});
    final merged = mergeTransactions([parse(payment)], [old], rereadTexts: {payment});
    expect(merged.single.transactionType, 'Send Money');
  });

  test('exports a readable Excel file', () {
    final sheet = Excel.decodeBytes(buildExcel([parse(payment)])).tables['Transactions']!;
    expect(sheet.rows.length, 2);
    expect(sheet.rows[1][0]!.value.toString(), 'SGH7K2L9QA');
    expect(double.parse(sheet.rows[1][3]!.value.toString()), 1500);
    expect(sheet.rows[1].last!.value.toString(), payment);
  });
}
