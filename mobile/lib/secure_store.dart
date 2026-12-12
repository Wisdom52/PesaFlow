import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show LocalStorage;

import 'main.dart';

/// Encrypted storage on the phone. Every account has its own transactions.
class SecureStore {
  static const _storage = FlutterSecureStorage();
  static const _inboxOwner = 'sms_inbox_owner';

  static String _transactionsKey(String userId) => 'transactions_$userId';

  static Future<List<TransactionItem>> loadTransactions(String userId) async {
    try {
      final saved = await _storage.read(key: _transactionsKey(userId));
      if (saved == null) return [];
      return (jsonDecode(saved) as List)
          .map((e) => TransactionItem.fromJson(Map<String, dynamic>.from(e as Map)))
          .toList();
    } catch (e) {
      debugPrint('Could not read saved transactions: ${e.runtimeType}');
      return [];
    }
  }

  static Future<void> saveTransactions(String userId, List<TransactionItem> items) async {
    try {
      await _storage.write(key: _transactionsKey(userId), value: jsonEncode([for (final e in items) e.toJson()]));
    } catch (e) {
      debugPrint('Could not save transactions: ${e.runtimeType}');
    }
  }

  /// The one account that may read this phone's SMS inbox, or null if none has yet.
  static Future<String?> inboxOwner() => _storage.read(key: _inboxOwner);

  static Future<void> setInboxOwner(String? userId) => _storage.write(key: _inboxOwner, value: userId);
}

/// Keeps the Supabase session encrypted. The default keeps it as plain text.
class SecureSessionStorage extends LocalStorage {
  const SecureSessionStorage();

  static const _storage = FlutterSecureStorage();
  static const _key = 'supabase_session';

  @override
  Future<void> initialize() async {}

  @override
  Future<String?> accessToken() => _storage.read(key: _key);

  @override
  Future<bool> hasAccessToken() async => await accessToken() != null;

  @override
  Future<void> persistSession(String persistSessionString) => _storage.write(key: _key, value: persistSessionString);

  @override
  Future<void> removePersistedSession() => _storage.delete(key: _key);
}
