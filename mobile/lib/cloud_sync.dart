import 'dart:math';

import 'package:supabase_flutter/supabase_flutter.dart';

import 'main.dart';

/// Backs up an account's transactions to Supabase. Row Level Security on the server
/// makes sure that no account can read or change another's rows.
class CloudSync {
  static const _pageSize = 500;

  /// Uploads this phone's transactions, then returns everything saved for the user.
  static Future<List<TransactionItem>> sync(String userId, List<TransactionItem> items) async {
    final table = Supabase.instance.client.from('transactions');

    // Items without SMS text came from the cloud, so they are already there.
    // Keyed, because one upsert may not contain the same key twice.
    final rows = {
      for (final item in items)
        if (item.rawText.isNotEmpty) item.dedupeKey: {'user_id': userId, ...toRow(item)},
    }.values.toList();
    for (var i = 0; i < rows.length; i += _pageSize) {
      await table.upsert(rows.sublist(i, min(i + _pageSize, rows.length)), onConflict: 'user_id,dedupe_key');
    }

    final saved = <TransactionItem>[];
    while (true) {
      final page = await table
          .select()
          .eq('user_id', userId)
          .order('dedupe_key')
          .range(saved.length, saved.length + _pageSize - 1);
      saved.addAll(page.map(fromRow));
      if (page.length < _pageSize) return saved;
    }
  }

  /// The SMS text is left out on purpose: it never leaves the phone.
  static Map<String, dynamic> toRow(TransactionItem item) => {
        'dedupe_key': item.dedupeKey,
        'transaction_id': item.transactionId,
        'provider': item.provider,
        'transaction_type': item.transactionType,
        'amount': item.amount,
        'fee': item.fee,
        'balance': item.balance,
        'recipient': item.recipient,
        'sender': item.sender,
        'phone': item.phone,
        'account_number': item.accountNumber,
        'category': item.category,
        'user_category': item.userCategory,
        'date_str': item.date,
        'time_str': item.time,
        'occurred_at': item.createdAt.toUtc().toIso8601String(),
      };

  static TransactionItem fromRow(Map<String, dynamic> row) {
    final occurredAt = DateTime.parse(row['occurred_at'] as String).toLocal();
    return TransactionItem.fromJson({
      ...row,
      'id': occurredAt.microsecondsSinceEpoch,
      'cloud_key': row['dedupe_key'],
      'created_at': occurredAt.toIso8601String(),
    });
  }
}
