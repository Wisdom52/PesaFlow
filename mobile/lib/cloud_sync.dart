import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'main.dart';

/// Backs up transactions to Supabase for a signed-in user.
/// Without a Supabase config or a sign-in, the app works on the phone only.
class CloudSync {
  static const _url = String.fromEnvironment('SUPABASE_URL');
  static const _key = String.fromEnvironment('SUPABASE_PUBLISHABLE_KEY');
  static const _pageSize = 500;

  static bool _ready = false;

  /// False if the app was built without a Supabase URL and key.
  static bool get isAvailable => _ready;

  static Future<void> init() async {
    if (_url.isEmpty || _key.isEmpty) return;
    try {
      await Supabase.initialize(url: _url, publishableKey: _key);
      _ready = true;
    } catch (e) {
      debugPrint('Supabase is unavailable: $e');
    }
  }

  static SupabaseClient get _client => Supabase.instance.client;

  static User? get user => _ready ? _client.auth.currentUser : null;

  static Stream<AuthState> get authChanges => _ready ? _client.auth.onAuthStateChange : const Stream.empty();

  static Future<void> signIn(String email, String password) =>
      _client.auth.signInWithPassword(email: email, password: password);

  /// Returns false if the user must confirm their email before signing in.
  static Future<bool> signUp(String email, String password) async {
    final response = await _client.auth.signUp(email: email, password: password);
    return response.session != null;
  }

  static Future<void> signOut() => _client.auth.signOut();

  /// Uploads this phone's transactions, then returns everything saved for the user.
  static Future<List<TransactionItem>> sync(List<TransactionItem> items) async {
    final userId = user!.id;
    final table = _client.from('transactions');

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
      final page = await table.select().order('dedupe_key').range(saved.length, saved.length + _pageSize - 1);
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
