import 'dart:async';
import 'dart:convert';
import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show PostgrestException;

import 'account_screen.dart';
import 'auth.dart';
import 'auth_screen.dart';
import 'categories.dart';
import 'cloud_sync.dart';
import 'excel_export.dart';
import 'rules.dart';
import 'screens/accounts_tab.dart';
import 'screens/dashboard_tab.dart';
import 'screens/sms_scanner_tab.dart';
import 'screens/transactions_tab.dart';
import 'secure_store.dart';
import 'theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Auth.init();
  runApp(const PesaFlowApp());
}

class PesaFlowApp extends StatelessWidget {
  const PesaFlowApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'PesaFlow',
      debugShowCheckedModeBanner: false,
      theme: buildTheme(),
      home: const AuthGate(),
    );
  }
}

// -------------------------------------------------------------
// NATIVE METHOD CHANNEL FOR REAL DEVICE SMS & DOWNLOADS
// -------------------------------------------------------------
class NativeSmsService {
  static const MethodChannel _channel = MethodChannel('com.pesaflow/sms');

  static Future<bool> hasPermission() async {
    try {
      final res = await _channel.invokeMethod<bool>('hasSmsPermission');
      return res ?? false;
    } catch (_) {
      return false;
    }
  }

  static Future<bool> requestPermission() async {
    try {
      final res = await _channel.invokeMethod<bool>('requestSmsPermission');
      return res ?? false;
    } catch (_) {
      return false;
    }
  }

  static Future<bool> openAppSettings() async {
    try {
      final res = await _channel.invokeMethod<bool>('openAppSettings');
      return res ?? false;
    } catch (_) {
      return false;
    }
  }

  static Future<List<Map<String, dynamic>>> readSmsMessages({int limit = 500}) async {
    try {
      final res = await _channel.invokeMethod<List<dynamic>>('readSms', {'limit': limit});
      if (res == null) return [];
      return res.map((e) => Map<String, dynamic>.from(e as Map)).toList();
    } catch (_) {
      return [];
    }
  }

  static Future<bool> saveAndOpenExcel(Uint8List bytes, {String? filename}) async {
    try {
      final res = await _channel.invokeMethod<bool>('saveAndOpenExcel', {
        'bytes': bytes,
        'filename': filename ?? 'pesaflow_transactions.xlsx',
      });
      return res ?? false;
    } catch (_) {
      return false;
    }
  }

  /// Transactions saved by versions without accounts, where they were not encrypted.
  static Future<List<TransactionItem>> loadOldTransactions() async {
    try {
      final res = await _channel.invokeMethod<String>('loadTransactions');
      if (res == null || res.isEmpty || res == '[]') return [];
      final List<dynamic> decoded = jsonDecode(res);
      return decoded.map((e) => TransactionItem.fromJson(Map<String, dynamic>.from(e))).toList();
    } catch (_) {
      return [];
    }
  }

  static Future<void> clearOldTransactions() => _channel.invokeMethod('saveTransactions', {'data': '[]'});
}

// -------------------------------------------------------------
// 3-LAYER FINANCIAL MESSAGE FILTER & PARSER ENGINE
// -------------------------------------------------------------
class FinancialMessageParser {
  static const List<String> approvedSenders = [
    'MPESA', 'M-PESA', 'SAFARICOM',
    'AIRTEL', 'AIRTELMONEY', 'AIRTEL MONEY',
    'KCB', 'EQUITY', 'EQUITYBANK', 'COOP', 'CO-OP', 'NCBA',
    'ABSA', 'STANBIC', 'SCB', 'STANCHARTERED', 'FAMILYBANK', 'POSTBANK'
  ];

  static const List<String> financialKeywords = [
    'sent', 'received', 'paid', 'withdrawn', 'withdraw', 'deposit', 'deposited',
    'bought', 'airtime', 'transaction cost', 'new m-pesa balance', 'balance is',
    'balance:', 'debited', 'credited', 'confirmed', 'trans id', 'kplc', 'paybill'
  ];

  static bool isFinancialMessage(String text, String sender) {
    if (text.trim().isEmpty) return false;

    final cleanSender = sender.toUpperCase().replaceAll(RegExp(r'[^A-Z0-9]'), '');
    bool senderApproved = false;
    if (cleanSender.isNotEmpty) {
      senderApproved = approvedSenders.any((app) => cleanSender.contains(app.replaceAll(RegExp(r'[^A-Z0-9]'), '')));
    }

    final lower = text.toLowerCase();
    final hasKeyword = financialKeywords.any((kw) => lower.contains(kw));
    if (!hasKeyword) return false;

    final hasAmount = RegExp(r'(?:Ksh|KES|UGX|TZS|\$|USD)\.?\s*[\d,]+(?:\.\d{1,2})?', caseSensitive: false).hasMatch(text);
    if (!hasAmount) return false;

    if (!senderApproved) {
      final looksLikeMpesa = lower.contains('confirmed.') || lower.contains('m-pesa') || lower.contains('balance is');
      if (!looksLikeMpesa) return false;
    }

    return true;
  }

  static double _cleanAmount(String? str) {
    if (str == null) return 0.0;
    final cleaned = str.replaceAll(',', '').trim();
    return double.tryParse(cleaned) ?? 0.0;
  }

  /// Splits 'JANE WANJIKU 0712345678' into name and phone. Masked numbers (0712***678) count as phones.
  static (String, String?) _splitNameAndPhone(String party) {
    final trimmed = party.trim();
    final match = RegExp(r'(0[17][\dXx*]{8}|\+?254\d{9})$').firstMatch(trimmed);
    if (match == null) return (trimmed, null);
    return (trimmed.substring(0, match.start).trim(), match.group(1));
  }

  /// Recognises Safaricom's own wording, so an M-Pesa payment to a bank or to Airtel
  /// is not mistaken for a message from that bank or from Airtel.
  static bool _isMpesaMessage(String text) =>
      RegExp(r'^\s*[A-Z0-9]{8,12}\s+[Cc][Oo][Nn][Ff][Ii][Rr][Mm][Ee][Dd]').hasMatch(text) ||
      RegExp(r'new\s+m-pesa\s+balance', caseSensitive: false).hasMatch(text);

  static TransactionItem? parse(String text, {String? sender, DateTime? date}) {
    if (!isFinancialMessage(text, sender ?? '')) return null;

    final lower = text.toLowerCase();
    final lowerSender = (sender ?? '').toLowerCase();

    if (_isMpesaMessage(text)) {
      return _parseMpesa(text, date);
    } else if (lower.contains('airtel') || lowerSender.contains('airtel') || text.startsWith('Trans ID: AM')) {
      return _parseAirtel(text, date);
    } else if (lower.contains('kcb') || lower.contains('equity') || lower.contains('coop') || lower.contains('a/c')) {
      return _parseBank(text, sender, date);
    } else {
      return _parseMpesa(text, date);
    }
  }

  static TransactionItem _parseMpesa(String text, DateTime? fallbackDate) {
    // Normally "SGH7K2L9QP Confirmed". Otherwise require both letters and digits,
    // so ordinary words and phone numbers are never mistaken for an ID.
    final idMatch = RegExp(r'\b([A-Z0-9]{8,12})\s+[Cc][Oo][Nn][Ff][Ii][Rr][Mm][Ee][Dd]').firstMatch(text) ??
        RegExp(r'\b(?=[A-Z]*\d)(?=\d*[A-Z])([A-Z0-9]{8,12})\b').firstMatch(text);
    final String? txId = idMatch?.group(1);

    double? balance;
    final balMatch = RegExp(r'(?:New\s+M-PESA\s+balance\s+is|balance\s+is)\s+(?:Ksh|KES)\.?\s*([\d,]+\.?\d*)', caseSensitive: false).firstMatch(text);
    if (balMatch != null) balance = _cleanAmount(balMatch.group(1));

    double fee = 0.0;
    final feeMatch = RegExp(r'Transaction\s+cost(?:[,\s]+)?(?:Ksh|KES)\.?\s*([\d,]+\.?\d*)', caseSensitive: false).firstMatch(text);
    if (feeMatch != null) fee = _cleanAmount(feeMatch.group(1));

    String? dateStr;
    String? timeStr;
    final dtMatch = RegExp(r'on\s+(\d{1,2}[\/\.-]\d{1,2}[\/\.-]\d{2,4})\s+at\s+(\d{1,2}:\d{2}(?:\s*[APap][Mm])?)').firstMatch(text);
    if (dtMatch != null) {
      dateStr = dtMatch.group(1);
      timeStr = dtMatch.group(2)?.trim();
    }

    // Paybill ("Ksh1,000.00 sent to KPLC PREPAID for account 12345 on ...").
    // Checked before Send Money because both start with "sent to".
    final paybillMatch = RegExp(r'(?:Ksh|KES)\.?\s*([\d,]+\.?\d*)\s+(?:sent|paid)\s+to\s+(.+?)\s+for\s+account(?:\s+(.+?))?\s+on\s+\d', caseSensitive: false).firstMatch(text);
    if (paybillMatch != null) {
      return TransactionItem(
        id: DateTime.now().microsecondsSinceEpoch,
        transactionId: txId,
        provider: 'M-Pesa',
        transactionType: 'Paybill',
        amount: _cleanAmount(paybillMatch.group(1)),
        fee: fee,
        balance: balance,
        recipient: paybillMatch.group(2)?.trim(),
        accountNumber: paybillMatch.group(3)?.trim(),
        category: 'Bills & Utilities',
        date: dateStr,
        time: timeStr,
        rawText: text,
        createdAt: fallbackDate ?? DateTime.now(),
      );
    }

    // Send Money ("Ksh1,500.00 sent to JANE 0712345678 on ...", or "sent Ksh1,500.00 to JANE on ...")
    final sendMatch = RegExp(r'(?:Ksh|KES)\.?\s*([\d,]+\.?\d*)\s+sent\s+to\s+(.+?)\s+on\s+\d', caseSensitive: false).firstMatch(text) ??
        RegExp(r'sent\s+(?:Ksh|KES)\.?\s*([\d,]+\.?\d*)\s+to\s+(.+?)\s+on\s+\d', caseSensitive: false).firstMatch(text);
    if (sendMatch != null) {
      final (recipient, phone) = _splitNameAndPhone(sendMatch.group(2)!);
      return TransactionItem(
        id: DateTime.now().microsecondsSinceEpoch,
        transactionId: txId,
        provider: 'M-Pesa',
        transactionType: 'Send Money',
        amount: _cleanAmount(sendMatch.group(1)),
        fee: fee,
        balance: balance,
        recipient: recipient,
        phone: phone,
        category: 'Transfer',
        date: dateStr,
        time: timeStr,
        rawText: text,
        createdAt: fallbackDate ?? DateTime.now(),
      );
    }

    // Receive Money
    final recvMatch = RegExp(r'received\s+(?:Ksh|KES)\.?\s*([\d,]+\.?\d*)\s+from\s+(.+?)\s+on\s+\d', caseSensitive: false).firstMatch(text);
    if (recvMatch != null) {
      final (sender, phone) = _splitNameAndPhone(recvMatch.group(2)!);
      return TransactionItem(
        id: DateTime.now().microsecondsSinceEpoch,
        transactionId: txId,
        provider: 'M-Pesa',
        transactionType: 'Receive Money',
        amount: _cleanAmount(recvMatch.group(1)),
        fee: fee,
        balance: balance,
        sender: sender,
        phone: phone,
        category: 'Income',
        date: dateStr,
        time: timeStr,
        rawText: text,
        createdAt: fallbackDate ?? DateTime.now(),
      );
    }

    // Buy Goods / Till
    final buyMatch = RegExp(r'(?:Ksh|KES)\.?\s*([\d,]+\.?\d*)\s+paid\s+to\s+(.+?)\.?\s+on\s+\d', caseSensitive: false).firstMatch(text);
    if (buyMatch != null) {
      return TransactionItem(
        id: DateTime.now().microsecondsSinceEpoch,
        transactionId: txId,
        provider: 'M-Pesa',
        transactionType: 'Buy Goods',
        amount: _cleanAmount(buyMatch.group(1)),
        fee: fee,
        balance: balance,
        recipient: buyMatch.group(2)?.trim().replaceAll(RegExp(r'\.+$'), ''),
        category: 'Shopping',
        date: dateStr,
        time: timeStr,
        rawText: text,
        createdAt: fallbackDate ?? DateTime.now(),
      );
    }

    // Withdrawal
    final withdrawMatch = RegExp(r'(?:Withdraw|withdrawn)\s+(?:Ksh|KES)\.?\s*([\d,]+\.?\d*)\s+from\s+([A-Za-z0-9\s\-_]+?)(?:\s+on|\s+New)', caseSensitive: false).firstMatch(text);
    if (withdrawMatch != null) {
      return TransactionItem(
        id: DateTime.now().microsecondsSinceEpoch,
        transactionId: txId,
        provider: 'M-Pesa',
        transactionType: 'Withdrawal',
        amount: _cleanAmount(withdrawMatch.group(1)),
        fee: fee,
        balance: balance,
        recipient: withdrawMatch.group(2)?.trim(),
        category: 'Cash Withdrawal',
        date: dateStr,
        time: timeStr,
        rawText: text,
        createdAt: fallbackDate ?? DateTime.now(),
      );
    }

    // Airtime
    final airtimeMatch = RegExp(r'(?:bought|purchased)\s+(?:Ksh|KES)\.?\s*([\d,]+\.?\d*)\s+of\s+airtime\s+on', caseSensitive: false).firstMatch(text);
    if (airtimeMatch != null) {
      return TransactionItem(
        id: DateTime.now().microsecondsSinceEpoch,
        transactionId: txId,
        provider: 'M-Pesa',
        transactionType: 'Airtime',
        amount: _cleanAmount(airtimeMatch.group(1)),
        fee: fee,
        balance: balance,
        recipient: 'Safaricom Airtime',
        category: 'Airtime & Data',
        date: dateStr,
        time: timeStr,
        rawText: text,
        createdAt: fallbackDate ?? DateTime.now(),
      );
    }

    final anyAmt = RegExp(r'(?:Ksh|KES)\.?\s*([\d,]+\.?\d*)', caseSensitive: false).firstMatch(text);
    return TransactionItem(
      id: DateTime.now().microsecondsSinceEpoch,
      transactionId: txId,
      provider: 'M-Pesa',
      transactionType: 'Other',
      amount: anyAmt != null ? _cleanAmount(anyAmt.group(1)) : 0.0,
      fee: fee,
      balance: balance,
      category: 'General',
      date: dateStr,
      time: timeStr,
      rawText: text,
      createdAt: fallbackDate ?? DateTime.now(),
    );
  }

  static TransactionItem _parseAirtel(String text, DateTime? fallbackDate) {
    String? txId;
    final idMatch = RegExp(r'(?:Trans ID:|Txn ID:|ID:)\s*([A-Za-z0-9\.]+)', caseSensitive: false).firstMatch(text);
    if (idMatch != null) txId = idMatch.group(1)?.replaceAll(RegExp(r'\.+$'), '');

    double? balance;
    final balMatch = RegExp(r'balance\s*(?:is|:)?\s*(?:Ksh|KES)\.?\s*([\d,]+\.?\d*)', caseSensitive: false).firstMatch(text);
    if (balMatch != null) balance = _cleanAmount(balMatch.group(1));

    double fee = 0.0;
    final feeMatch = RegExp(r'fee\s*(?:is|:)?\s*(?:Ksh|KES)\.?\s*([\d,]+\.?\d*)', caseSensitive: false).firstMatch(text);
    if (feeMatch != null) fee = _cleanAmount(feeMatch.group(1));

    final anyAmt = RegExp(r'(?:Ksh|KES)\.?\s*([\d,]+\.?\d*)', caseSensitive: false).firstMatch(text);
    final amt = anyAmt != null ? _cleanAmount(anyAmt.group(1)) : 0.0;
    final isReceived = text.toLowerCase().contains('received');

    return TransactionItem(
      id: DateTime.now().microsecondsSinceEpoch,
      transactionId: txId,
      provider: 'Airtel Money',
      transactionType: isReceived ? 'Receive Money' : 'Send Money',
      amount: amt,
      fee: fee,
      balance: balance,
      category: isReceived ? 'Income' : 'Transfer',
      rawText: text,
      createdAt: fallbackDate ?? DateTime.now(),
    );
  }

  static TransactionItem _parseBank(String text, String? sender, DateTime? fallbackDate) {
    String provider = 'Bank';
    final upper = '${text.toUpperCase()} ${(sender ?? '').toUpperCase()}';
    if (upper.contains('KCB')) provider = 'KCB';
    if (upper.contains('EQUITY')) provider = 'Equity Bank';
    if (upper.contains('COOP') || upper.contains('CO-OP')) provider = 'Co-op Bank';
    if (upper.contains('NCBA')) provider = 'NCBA';

    String? ac;
    final acMatch = RegExp(r'A\/C\s*([xX0-9]+)', caseSensitive: false).firstMatch(text);
    if (acMatch != null) ac = acMatch.group(1);

    String? ref;
    final refMatch = RegExp(r'(?:Ref|Txn|Ref No)[:\s]+([A-Za-z0-9]+)', caseSensitive: false).firstMatch(text);
    if (refMatch != null) ref = refMatch.group(1);

    double? balance;
    final balMatch = RegExp(r'(?:Available\s+Balance|Balance)[:\s]+(?:KES|Ksh)\.?\s*([\d,]+\.?\d*)', caseSensitive: false).firstMatch(text);
    if (balMatch != null) balance = _cleanAmount(balMatch.group(1));

    final isCredit = text.toLowerCase().contains('credited');
    final anyAmt = RegExp(r'(?:debited|credited)\s+(?:by|with)?\s*(?:KES|Ksh)\.?\s*([\d,]+\.?\d*)', caseSensitive: false).firstMatch(text) ??
        RegExp(r'(?:KES|Ksh)\.?\s*([\d,]+\.?\d*)', caseSensitive: false).firstMatch(text);

    final amt = anyAmt != null ? _cleanAmount(anyAmt.group(1)) : 0.0;

    return TransactionItem(
      id: DateTime.now().microsecondsSinceEpoch,
      transactionId: ref,
      provider: provider,
      transactionType: isCredit ? 'Bank Credit' : 'Bank Debit',
      amount: amt,
      fee: 0.0,
      balance: balance,
      accountNumber: ac,
      category: isCredit ? 'Income' : 'Banking',
      rawText: text,
      createdAt: fallbackDate ?? DateTime.now(),
    );
  }
}

// -------------------------------------------------------------
// TRANSACTION MODEL
// -------------------------------------------------------------
class TransactionItem {
  final int id;
  final String? transactionId;
  final String provider;
  final String transactionType;
  final double amount;
  final double fee;
  final double? balance;
  final String? recipient;
  final String? sender;
  final String? phone;
  final String? accountNumber;
  /// Set by the parser and never shown: it only decides whether money came in.
  final String category;

  /// The category the user put this in, or null
  final String? userCategory;
  final String? date;
  final String? time;
  /// Empty if the item was restored from the cloud, which never holds the SMS text.
  final String rawText;
  final DateTime createdAt;

  /// The item's [dedupeKey] in the cloud. Only set on items restored from there.
  final String? cloudKey;

  TransactionItem({
    required this.id,
    this.transactionId,
    required this.provider,
    required this.transactionType,
    required this.amount,
    required this.fee,
    this.balance,
    this.recipient,
    this.sender,
    this.phone,
    this.accountNumber,
    required this.category,
    this.userCategory,
    this.date,
    this.time,
    required this.rawText,
    required this.createdAt,
    this.cloudKey,
  });

  factory TransactionItem.fromJson(Map<String, dynamic> json) {
    return TransactionItem(
      id: json['id'] ?? 0,
      transactionId: json['transaction_id'],
      provider: json['provider'] ?? 'M-Pesa',
      transactionType: json['transaction_type'] ?? 'Other',
      amount: (json['amount'] as num?)?.toDouble() ?? 0.0,
      fee: (json['fee'] as num?)?.toDouble() ?? 0.0,
      balance: (json['balance'] as num?)?.toDouble(),
      recipient: json['recipient'],
      sender: json['sender'],
      phone: json['phone'],
      accountNumber: json['account_number'],
      category: json['category'] ?? 'General',
      userCategory: json['user_category'],
      date: json['date_str'] ?? json['date'],
      time: json['time_str'] ?? json['time'],
      rawText: json['raw_text'] ?? '',
      createdAt: json['created_at'] != null
          ? DateTime.tryParse(json['created_at']) ?? DateTime.now()
          : DateTime.now(),
      cloudKey: json['cloud_key'],
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'transaction_id': transactionId,
      'provider': provider,
      'transaction_type': transactionType,
      'amount': amount,
      'fee': fee,
      'balance': balance,
      'recipient': recipient,
      'sender': sender,
      'phone': phone,
      'account_number': accountNumber,
      'category': category,
      'user_category': userCategory,
      'date_str': date,
      'time_str': time,
      'raw_text': rawText,
      'created_at': createdAt.toIso8601String(),
      'cloud_key': cloudKey,
    };
  }

  /// Two items with the same key are the same transaction. Type and amount are part of
  /// the key because M-Pesa can reuse a payment's ID in a separate notice about it
  /// (e.g. a Fuliza charge). Without an ID, the SMS text is hashed, because this key is
  /// uploaded and the text must stay on the phone.
  late final String dedupeKey = cloudKey ??
      (transactionId != null
          ? '$provider|$transactionId|$transactionType|$amount'
          : 'sms|${sha256.convert(utf8.encode(rawText.trim()))}');

  bool get isIncome =>
      transactionType.toLowerCase().contains('receive') ||
      transactionType.toLowerCase().contains('credit') ||
      category.toLowerCase() == 'income';

  /// A copy in the category the user chose, or in none if [chosen] is null.
  TransactionItem withUserCategory(String? chosen) => TransactionItem.fromJson({...toJson(), 'user_category': chosen});
}

/// Adds [other] to [preferred], newest first. Where both hold the same transaction,
/// the one in [preferred] is kept. Items in [other] whose SMS is in [rereadTexts] are
/// dropped, because [preferred] holds a newer reading of that SMS.
///
/// With [keepCategories], categories chosen in [other] move to the matching items in
/// [preferred]. Use it when [preferred] was just read from the inbox, so has no choices yet.
List<TransactionItem> mergeTransactions(
  List<TransactionItem> preferred,
  List<TransactionItem> other, {
  Set<String> rereadTexts = const {},
  bool keepCategories = false,
}) {
  final chosen = <String, String>{
    if (keepCategories)
      for (final item in other)
        if (item.userCategory != null) ...{
          item.dedupeKey: item.userCategory!,
          if (item.rawText.isNotEmpty) item.rawText.trim(): item.userCategory!,
        },
  };
  final merged = {
    for (final item in preferred)
      item.dedupeKey: switch (chosen[item.dedupeKey] ?? chosen[item.rawText.trim()]) {
        final category? when item.userCategory == null => item.withUserCategory(category),
        _ => item,
      },
  };
  for (final item in other) {
    if (!rereadTexts.contains(item.rawText.trim())) merged.putIfAbsent(item.dedupeKey, () => item);
  }
  return merged.values.toList()..sort((a, b) => b.createdAt.compareTo(a.createdAt));
}

// -------------------------------------------------------------
// MAIN NAVIGATION & APP STATE
// -------------------------------------------------------------
class MainNavigationScreen extends StatefulWidget {
  /// The signed-in account. Everything shown and saved here belongs to it.
  final String userId;

  const MainNavigationScreen({super.key, required this.userId});

  @override
  State<MainNavigationScreen> createState() => _MainNavigationScreenState();
}

class _MainNavigationScreenState extends State<MainNavigationScreen> {
  int _currentIndex = 0;
  String? _categoryFilter;
  List<String> _savedCategories = [];
  List<CategoryRule> _rules = [];
  late final CategoryActions _categoryActions = CategoryActions(
    names: () => _categoryNames,
    count: (category) => _transactions.where((tx) => tx.userCategory == category).length,
    assign: _setCategory,
    add: _addCategory,
    delete: _deleteCategory,
    rules: () => _rules,
    addRule: _addRule,
    deleteRule: (rule) {
      setState(() => _rules = _rules.where((r) => r != rule).toList());
      SecureStore.saveRules(widget.userId, _rules);
    },
  );
  String? _providerFilter;
  List<TransactionItem> _transactions = [];
  bool _isLoading = false;
  bool _isSmsPermissionActive = false;
  String _scanStatus = '';
  final ValueNotifier<String> _syncStatus = ValueNotifier('');
  Future<void> _lastSync = Future.value();

  @override
  void initState() {
    super.initState();
    _checkPermissionAndInit();
  }

  @override
  void dispose() {
    _syncStatus.dispose();
    super.dispose();
  }

  Future<void> _checkPermissionAndInit() async {
    final mayReadInbox = await _mayReadInbox();
    final granted = mayReadInbox && await NativeSmsService.hasPermission();
    var saved = await SecureStore.loadTransactions(widget.userId);
    final savedCategories = await SecureStore.loadCategories(widget.userId);
    final rules = await SecureStore.loadRules(widget.userId);
    if (mayReadInbox) saved = await _moveOldTransactions(saved);
    if (!mounted) return;

    setState(() {
      _isSmsPermissionActive = granted;
      _transactions = saved;
      _savedCategories = savedCategories;
      _rules = rules;
    });

    if (granted && _transactions.isEmpty) {
      _scanDeviceSms();
    } else {
      _syncToCloud();
    }
  }

  /// This phone's inbox holds one person's messages, so only one account may read it.
  Future<bool> _mayReadInbox() async {
    try {
      final owner = await SecureStore.inboxOwner();
      return owner == null || owner == widget.userId;
    } catch (_) {
      return false;
    }
  }

  /// Moves what was saved before accounts existed into the account that reads this phone's
  /// inbox, where it came from. Items without SMS text belonged to an earlier cloud account.
  Future<List<TransactionItem>> _moveOldTransactions(List<TransactionItem> saved) async {
    final old = (await NativeSmsService.loadOldTransactions()).where((tx) => tx.rawText.isNotEmpty).toList();
    if (old.isEmpty) return saved;
    final merged = mergeTransactions(saved, old);
    await SecureStore.setInboxOwner(widget.userId);
    await SecureStore.saveTransactions(widget.userId, merged);
    if ((await SecureStore.loadTransactions(widget.userId)).length == merged.length) {
      await NativeSmsService.clearOldTransactions();
    }
    return merged;
  }

  // Toggle SMS Reading Permission / Active State
  Future<void> _toggleSmsPermission() async {
    if (_isSmsPermissionActive) {
      // User wants to STOP SMS reading
      setState(() {
        _isSmsPermissionActive = false;
        _scanStatus = 'SMS Reading stopped by user.';
      });

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: const Text('SMS reading stopped. Tap "App Settings" to revoke system permission if desired.'),
          action: SnackBarAction(
            label: 'App Settings',
            onPressed: () => NativeSmsService.openAppSettings(),
          ),
          duration: const Duration(seconds: 5),
        ),
      );
    } else {
      // User wants to ENABLE / REQUEST SMS reading
      if (!await _mayReadInbox()) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text(
              "This phone's SMS messages are linked to another PesaFlow account. "
              'That account can unlink them on its Account screen.',
            ),
          ));
        }
        return;
      }
      final systemGranted = await NativeSmsService.hasPermission();
      if (!systemGranted) {
        final requested = await NativeSmsService.requestPermission();
        if (!requested) {
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: const Text('Please allow SMS permission in Android Settings.'),
                action: SnackBarAction(
                  label: 'Settings',
                  onPressed: () => NativeSmsService.openAppSettings(),
                ),
              ),
            );
          }
          return;
        }
      }
      if (!mounted) return;

      setState(() {
        _isSmsPermissionActive = true;
        _scanStatus = 'SMS Reading active.';
      });

      _scanDeviceSms();
    }
  }

  Future<void> _scanDeviceSms() async {
    if (!_isSmsPermissionActive) {
      // Starts a scan itself once reading is enabled
      await _toggleSmsPermission();
      return;
    }
    if (!await _mayReadInbox() || !mounted) return;

    setState(() {
      _isLoading = true;
      _scanStatus = 'Reading SMS inbox...';
    });

    try {
      await SecureStore.setInboxOwner(widget.userId);
      final rawMessages = await NativeSmsService.readSmsMessages(limit: 500);
      if (!mounted) return;

      setState(() {
        _scanStatus = 'Processing ${rawMessages.length} messages...';
      });

      final List<TransactionItem> extracted = [];

      for (var msg in rawMessages) {
        final body = (msg['body'] ?? '') as String;
        final sender = (msg['address'] ?? '') as String;
        final timestamp = (msg['date'] as num?)?.toInt() ?? 0;
        final msgDate = timestamp > 0 ? DateTime.fromMillisecondsSinceEpoch(timestamp) : DateTime.now();

        final parsed = FinancialMessageParser.parse(body, sender: sender, date: msgDate);
        if (parsed != null) extracted.add(parsed);
      }

      // Keep saved items that are no longer in the inbox, were added by hand, or came from the cloud
      setState(() {
        _transactions = mergeTransactions(
          extracted,
          _transactions,
          rereadTexts: {for (final msg in rawMessages) ((msg['body'] ?? '') as String).trim()}..remove(''),
          keepCategories: true,
        );
        _transactions = applyRules(_transactions, _rules);
        _scanStatus = 'Scan complete! ${_transactions.length} transactions saved.';
      });

      // Save locally on device
      await SecureStore.saveTransactions(widget.userId, _transactions);

      unawaited(_syncToCloud());
    } catch (e) {
      if (mounted) setState(() => _scanStatus = 'Scan error: $e');
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  /// Syncs run one after another, so none works from an outdated list.
  Future<void> _syncToCloud() => _lastSync = _lastSync.then((_) => _runSync());

  Future<void> _runSync() async {
    if (!mounted || Auth.userId != widget.userId) return;
    _syncStatus.value = 'Syncing...';
    try {
      final cloudItems = await CloudSync.sync(widget.userId, _transactions);
      // Signed out, or changed account, while syncing
      if (!mounted || Auth.userId != widget.userId) return;
      setState(() => _transactions = mergeTransactions(_transactions, cloudItems));
      await SecureStore.saveTransactions(widget.userId, _transactions);
      _syncStatus.value =
          '${cloudItems.length} transactions backed up at ${DateFormat('HH:mm').format(DateTime.now())}.';
    } catch (e) {
      debugPrint('Cloud sync failed: ${e is PostgrestException ? '${e.code} ${e.message}' : e.runtimeType}');
      if (mounted) _syncStatus.value = 'Backup failed. Your transactions are still saved on this phone.';
    }
  }

  Future<void> _openAccount() async {
    final ownsInbox = await _mayReadInbox() && await SecureStore.inboxOwner() != null;
    if (!mounted) return;
    await Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => AccountScreen(
        syncStatus: _syncStatus,
        onSync: _syncToCloud,
        onUnlinkSms: ownsInbox ? _unlinkSms : null,
      ),
    ));
  }

  Future<void> _unlinkSms() async {
    await SecureStore.setInboxOwner(null);
    if (!mounted) return;
    setState(() {
      _isSmsPermissionActive = false;
      _scanStatus = "This phone's SMS messages are no longer linked to your account.";
    });
  }

  // Build the spreadsheet on the phone, save it to Downloads and open it
  Future<void> _downloadExcelDocument() async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      final filename = 'pesaflow_transactions_${DateFormat('yyyyMMdd_HHmm').format(DateTime.now())}.xlsx';
      final success = await NativeSmsService.saveAndOpenExcel(buildExcel(_transactions), filename: filename);
      messenger.showSnackBar(SnackBar(
        content: Text(success ? 'Saved to Downloads/$filename' : 'Could not save the spreadsheet.'),
        backgroundColor: success ? Brand.green : Brand.danger,
      ));
    } catch (err) {
      messenger.showSnackBar(
        SnackBar(content: Text('Export error: $err'), backgroundColor: Brand.danger),
      );
    }
  }

  /// Returns false if the transaction is already in the list.
  void _setCategory(TransactionItem item, String? category) {
    final updated = item.withUserCategory(category);
    setState(() => _transactions = [for (final tx in _transactions) tx.dedupeKey == item.dedupeKey ? updated : tx]);
    SecureStore.saveTransactions(widget.userId, _transactions);
    _syncToCloud();
  }

  /// Categories the user made, including any only known from transactions synced from another phone
  List<String> get _categoryNames => {
        ..._savedCategories,
        for (final tx in _transactions)
          if (tx.userCategory != null) tx.userCategory!,
      }.toList()
        ..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));

  String? _addCategory(String name) {
    final problem = categoryNameProblem(name, _categoryNames);
    if (problem != null) return problem;
    setState(() => _savedCategories = [..._savedCategories, name]);
    SecureStore.saveCategories(widget.userId, _savedCategories);
    return null;
  }

  /// Deletes the category only. Its transactions are kept, with no category.
  void _deleteCategory(String category) {
    setState(() {
      _savedCategories = _savedCategories.where((c) => c != category).toList();
      _rules = _rules.where((rule) => rule.category != category).toList();
      _transactions = [
        for (final tx in _transactions) tx.userCategory == category ? tx.withUserCategory(null) : tx,
      ];
      if (_categoryFilter == category) _categoryFilter = null;
    });
    SecureStore.saveCategories(widget.userId, _savedCategories);
    SecureStore.saveRules(widget.userId, _rules);
    SecureStore.saveTransactions(widget.userId, _transactions);
    _syncToCloud();
  }

  int _addRule(CategoryRule rule) {
    final before = _transactions;
    setState(() {
      _rules = [for (final r in _rules) if (r.key != rule.key) r, rule];
      _transactions = applyRules(_transactions, [rule]);
    });
    SecureStore.saveRules(widget.userId, _rules);
    var moved = 0;
    for (var i = 0; i < before.length; i++) {
      if (before[i].userCategory != _transactions[i].userCategory) moved++;
    }
    if (moved > 0) {
      SecureStore.saveTransactions(widget.userId, _transactions);
      _syncToCloud();
    }
    return moved;
  }

  void _showTransactions({String? category, String? provider}) => setState(() {
        _categoryFilter = category;
        _providerFilter = provider;
        _currentIndex = 1;
      });

  @override
  Widget build(BuildContext context) {
    final screens = [
      DashboardTab(
        userName: Auth.userName,
        transactions: _transactions,
        isSmsPermissionActive: _isSmsPermissionActive,
        onToggleSmsPermission: _toggleSmsPermission,
        onScanSms: _scanDeviceSms,
        onDownloadExcel: _downloadExcelDocument,
        onOpenAccount: _openAccount,
        onSeeAll: _showTransactions,
        onOpenCategory: (category) => _showTransactions(category: category),
        categoryActions: _categoryActions,
        isLoading: _isLoading,
      ),
      TransactionsTab(
        transactions: _transactions,
        onRefresh: _scanDeviceSms,
        onDownloadExcel: _downloadExcelDocument,
        initialCategory: _categoryFilter,
        categoryActions: _categoryActions,
        initialProvider: _providerFilter,
      ),
      AccountsTab(
        transactions: _transactions,
        onOpenProvider: (provider) => _showTransactions(provider: provider),
      ),
      SmsScannerTab(
        isSmsPermissionActive: _isSmsPermissionActive,
        onToggleSmsPermission: _toggleSmsPermission,
        onScanSms: _scanDeviceSms,
        onDownloadExcel: _downloadExcelDocument,
        scanStatus: _scanStatus,
        isLoading: _isLoading,
        transactionCount: _transactions.length,
      ),
    ];

    return Scaffold(
      body: screens[_currentIndex],
      bottomNavigationBar: SafeArea(
        child: Container(
          height: 68,
          margin: const EdgeInsets.fromLTRB(20, 8, 20, 12),
          decoration: const ShapeDecoration(gradient: Brand.gradient, shape: StadiumBorder()),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: [
              _navButton(0, Icons.home_outlined, 'Dashboard'),
              _navButton(1, Icons.receipt_long_outlined, 'Transactions'),
              _navButton(2, Icons.account_balance_wallet_outlined, 'Accounts'),
              _navButton(3, Icons.sms_outlined, 'SMS scanner'),
            ],
          ),
        ),
      ),
    );
  }

  Widget _navButton(int index, IconData icon, String label) {
    final selected = index == _currentIndex;
    return Semantics(
      selected: selected,
      child: IconButton(
        icon: Icon(icon, size: 24),
        tooltip: label,
        onPressed: () => setState(() {
          _categoryFilter = null;
          _providerFilter = null;
          _currentIndex = index;
        }),
        style: IconButton.styleFrom(
          fixedSize: const Size.square(50),
          foregroundColor: selected ? Brand.lime : Colors.white,
          backgroundColor: selected ? const Color(0x2EFFFFFF) : Colors.transparent,
        ),
      ),
    );
  }
}
