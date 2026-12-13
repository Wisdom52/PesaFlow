import 'dart:typed_data';

import 'package:excel/excel.dart';

import 'main.dart';

/// Builds an .xlsx file on the phone, so exporting works offline.
Uint8List buildExcel(List<TransactionItem> items) {
  final workbook = Excel.createExcel();
  workbook.rename(workbook.getDefaultSheet()!, 'Transactions');
  final sheet = workbook['Transactions'];

  CellValue? text(String? value) => value == null || value.isEmpty ? null : TextCellValue(value);

  sheet.appendRow([
    for (final heading in const [
      'Transaction ID', 'Provider', 'Type', 'Amount (KSh)', 'Fee (KSh)', 'Balance (KSh)', 'Recipient',
      'Sender', 'Phone', 'Account / Ref', 'Category', 'Date', 'Time', 'Original SMS',
    ])
      TextCellValue(heading),
  ]);
  for (final item in items) {
    sheet.appendRow([
      text(item.transactionId),
      text(item.provider),
      text(item.transactionType),
      DoubleCellValue(item.amount),
      DoubleCellValue(item.fee),
      item.balance == null ? null : DoubleCellValue(item.balance!),
      text(item.recipient),
      text(item.sender),
      text(item.phone),
      text(item.accountNumber),
      text(item.userCategory),
      text(item.date),
      text(item.time),
      text(item.rawText),
    ]);
  }
  return Uint8List.fromList(workbook.encode()!);
}
