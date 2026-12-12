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
import 'cloud_sync.dart';
import 'excel_export.dart';
import 'secure_store.dart';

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
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF00897B),
          primary: const Color(0xFF00897B),
          secondary: const Color(0xFF1E88E5),
          surface: const Color(0xFFF8F9FA),
        ),
        useMaterial3: true,
        fontFamily: 'Roboto',
        cardTheme: CardThemeData(
          elevation: 1,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          color: Colors.white,
        ),
      ),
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
  final String category;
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
}

/// Adds [other] to [preferred], newest first. Where both hold the same transaction,
/// the one in [preferred] is kept. Items in [other] whose SMS is in [rereadTexts] are
/// dropped, because [preferred] holds a newer reading of that SMS.
List<TransactionItem> mergeTransactions(
  List<TransactionItem> preferred,
  List<TransactionItem> other, {
  Set<String> rereadTexts = const {},
}) {
  final merged = {for (final item in preferred) item.dedupeKey: item};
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
    if (mayReadInbox) saved = await _moveOldTransactions(saved);
    if (!mounted) return;

    setState(() {
      _isSmsPermissionActive = granted;
      _transactions = saved;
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
        );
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
        backgroundColor: success ? const Color(0xFF004D40) : Colors.redAccent,
      ));
    } catch (err) {
      messenger.showSnackBar(
        SnackBar(content: Text('Export error: $err'), backgroundColor: Colors.redAccent),
      );
    }
  }

  /// Returns false if the transaction is already in the list.
  bool _onManualAdded(TransactionItem item) {
    if (_transactions.any((tx) => tx.dedupeKey == item.dedupeKey)) return false;
    setState(() {
      _transactions.insert(0, item);
    });
    SecureStore.saveTransactions(widget.userId, _transactions);
    _syncToCloud();
    return true;
  }

  @override
  Widget build(BuildContext context) {
    final screens = [
      DashboardTab(
        transactions: _transactions,
        isSmsPermissionActive: _isSmsPermissionActive,
        onToggleSmsPermission: _toggleSmsPermission,
        onScanSms: _scanDeviceSms,
        onDownloadExcel: _downloadExcelDocument,
        onOpenAccount: _openAccount,
        isLoading: _isLoading,
      ),
      TransactionsTab(
        transactions: _transactions,
        onRefresh: _scanDeviceSms,
        onDownloadExcel: _downloadExcelDocument,
      ),
      AccountsTab(transactions: _transactions),
      SmsScannerTab(
        isSmsPermissionActive: _isSmsPermissionActive,
        onToggleSmsPermission: _toggleSmsPermission,
        onScanSms: _scanDeviceSms,
        onDownloadExcel: _downloadExcelDocument,
        scanStatus: _scanStatus,
        isLoading: _isLoading,
        onAdded: _onManualAdded,
        transactionCount: _transactions.length,
      ),
    ];

    return Scaffold(
      appBar: _isLoading
          ? PreferredSize(
              preferredSize: const Size.fromHeight(4),
              child: const LinearProgressIndicator(color: Color(0xFF00897B)),
            )
          : null,
      body: screens[_currentIndex],
      bottomNavigationBar: NavigationBar(
        selectedIndex: _currentIndex,
        onDestinationSelected: (index) => setState(() => _currentIndex = index),
        indicatorColor: const Color(0xFFE0F2F1),
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.dashboard_outlined),
            selectedIcon: Icon(Icons.dashboard, color: Color(0xFF00897B)),
            label: 'Dashboard',
          ),
          NavigationDestination(
            icon: Icon(Icons.receipt_long_outlined),
            selectedIcon: Icon(Icons.receipt_long, color: Color(0xFF00897B)),
            label: 'Transactions',
          ),
          NavigationDestination(
            icon: Icon(Icons.account_balance_wallet_outlined),
            selectedIcon: Icon(Icons.account_balance_wallet, color: Color(0xFF00897B)),
            label: 'Accounts',
          ),
          NavigationDestination(
            icon: Icon(Icons.sms_outlined),
            selectedIcon: Icon(Icons.sms, color: Color(0xFF00897B)),
            label: 'SMS Scanner',
          ),
        ],
      ),
    );
  }
}

// -------------------------------------------------------------
// TAB 1: DASHBOARD
// -------------------------------------------------------------
class DashboardTab extends StatelessWidget {
  final List<TransactionItem> transactions;
  final bool isSmsPermissionActive;
  final VoidCallback onToggleSmsPermission;
  final VoidCallback onScanSms;
  final VoidCallback onDownloadExcel;
  final VoidCallback onOpenAccount;
  final bool isLoading;

  const DashboardTab({
    super.key,
    required this.transactions,
    required this.isSmsPermissionActive,
    required this.onToggleSmsPermission,
    required this.onScanSms,
    required this.onDownloadExcel,
    required this.onOpenAccount,
    required this.isLoading,
  });

  @override
  Widget build(BuildContext context) {
    final currency = NumberFormat.currency(symbol: 'KSh ', decimalDigits: 2);

    double totalReceived = 0;
    double totalSent = 0;

    for (var tx in transactions) {
      if (tx.isIncome) {
        totalReceived += tx.amount;
      } else {
        totalSent += (tx.amount + tx.fee);
      }
    }

    final double netFlow = totalReceived - totalSent;

    return Scaffold(
      appBar: AppBar(
        title: const Row(
          children: [
            Text('Pesa', style: TextStyle(fontWeight: FontWeight.bold, color: Color(0xFF00897B))),
            Text('Flow', style: TextStyle(fontWeight: FontWeight.bold)),
          ],
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.account_circle_outlined),
            tooltip: 'Account',
            onPressed: onOpenAccount,
          ),
          IconButton(
            icon: const Icon(Icons.table_view_outlined),
            tooltip: 'Download Excel',
            onPressed: onDownloadExcel,
          ),
          IconButton(
            icon: const Icon(Icons.sync),
            tooltip: 'Refresh SMS',
            onPressed: isLoading ? null : onScanSms,
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: () async => onScanSms(),
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            // Permission Banner if inactive
            if (!isSmsPermissionActive)
              Card(
                color: const Color(0xFFFFF3E0),
                margin: const EdgeInsets.only(bottom: 16),
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: const [
                          Icon(Icons.info_outline, color: Color(0xFFE65100)),
                          SizedBox(width: 8),
                          Text('SMS Reading is Inactive', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                        ],
                      ),
                      const SizedBox(height: 6),
                      const Text(
                        'Enable SMS reading to automatically extract transactions from your mobile money messages.',
                        style: TextStyle(fontSize: 13, color: Colors.black87),
                      ),
                      const SizedBox(height: 12),
                      FilledButton.icon(
                        onPressed: onToggleSmsPermission,
                        icon: const Icon(Icons.play_circle_filled),
                        label: const Text('Enable SMS Reading'),
                        style: FilledButton.styleFrom(backgroundColor: const Color(0xFF00897B)),
                      ),
                    ],
                  ),
                ),
              ),

            // Net Flow Hero Card
            Card(
              color: const Color(0xFF004D40),
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('Total Net Flow', style: TextStyle(color: Colors.white70, fontSize: 13)),
                    const SizedBox(height: 8),
                    Text(
                      currency.format(netFlow),
                      style: const TextStyle(color: Colors.white, fontSize: 26, fontWeight: FontWeight.bold),
                    ),
                    const SizedBox(height: 16),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.15),
                            borderRadius: BorderRadius.circular(20),
                          ),
                          child: Text(
                            '${transactions.length} Transactions',
                            style: const TextStyle(color: Colors.white, fontSize: 12),
                          ),
                        ),
                        InkWell(
                          onTap: onDownloadExcel,
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                            decoration: BoxDecoration(
                              color: const Color(0xFF2E7D32),
                              borderRadius: BorderRadius.circular(20),
                            ),
                            child: Row(
                              children: const [
                                Icon(Icons.download, color: Colors.white, size: 14),
                                SizedBox(width: 4),
                                Text('Excel (.xlsx)', style: TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.bold)),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 16),

            // In & Out Cards
            Row(
              children: [
                Expanded(
                  child: Card(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: const [
                              Icon(Icons.arrow_downward, color: Colors.green, size: 18),
                              SizedBox(width: 4),
                              Text('Received', style: TextStyle(fontSize: 13, color: Colors.grey)),
                            ],
                          ),
                          const SizedBox(height: 8),
                          Text(
                            currency.format(totalReceived),
                            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: Colors.green),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Card(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: const [
                              Icon(Icons.arrow_upward, color: Colors.redAccent, size: 18),
                              SizedBox(width: 4),
                              Text('Sent / Spent', style: TextStyle(fontSize: 13, color: Colors.grey)),
                            ],
                          ),
                          const SizedBox(height: 8),
                          Text(
                            currency.format(totalSent),
                            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: Colors.redAccent),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 20),

            // Recent Transactions Section Header
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Text(
                  'Extracted Transactions',
                  style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
                ),
                if (transactions.isNotEmpty)
                  TextButton.icon(
                    onPressed: onDownloadExcel,
                    icon: const Icon(Icons.download, size: 16),
                    label: const Text('Excel'),
                  ),
              ],
            ),
            const SizedBox(height: 10),
            if (transactions.isEmpty)
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(32),
                  child: Column(
                    children: [
                      const Icon(Icons.inbox_outlined, size: 48, color: Colors.grey),
                      const SizedBox(height: 12),
                      const Text(
                        'No transactions extracted yet',
                        style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                      ),
                      const SizedBox(height: 6),
                      const Text(
                        'Tap below to read incoming M-Pesa, Airtel, or Bank SMS directly from your device.',
                        textAlign: TextAlign.center,
                        style: TextStyle(color: Colors.grey, fontSize: 13),
                      ),
                      const SizedBox(height: 16),
                      FilledButton.icon(
                        onPressed: onScanSms,
                        icon: const Icon(Icons.sync),
                        label: const Text('Scan Inbox Now'),
                        style: FilledButton.styleFrom(backgroundColor: const Color(0xFF00897B)),
                      ),
                    ],
                  ),
                ),
              )
            else
              ...transactions.take(10).map((tx) => TransactionListTile(item: tx)),
          ],
        ),
      ),
    );
  }
}

// -------------------------------------------------------------
// TAB 2: TRANSACTIONS LIST & FILTER
// -------------------------------------------------------------
class TransactionsTab extends StatefulWidget {
  final List<TransactionItem> transactions;
  final Future<void> Function() onRefresh;
  final VoidCallback onDownloadExcel;

  const TransactionsTab({
    super.key,
    required this.transactions,
    required this.onRefresh,
    required this.onDownloadExcel,
  });

  @override
  State<TransactionsTab> createState() => _TransactionsTabState();
}

class _TransactionsTabState extends State<TransactionsTab> {
  String _searchQuery = '';
  String _selectedProvider = 'All';

  @override
  Widget build(BuildContext context) {
    final filtered = widget.transactions.where((tx) {
      final matchesSearch = _searchQuery.isEmpty ||
          (tx.recipient?.toLowerCase().contains(_searchQuery.toLowerCase()) ?? false) ||
          (tx.sender?.toLowerCase().contains(_searchQuery.toLowerCase()) ?? false) ||
          (tx.transactionId?.toLowerCase().contains(_searchQuery.toLowerCase()) ?? false) ||
          tx.rawText.toLowerCase().contains(_searchQuery.toLowerCase());

      final matchesProvider = _selectedProvider == 'All' ||
          tx.provider.toLowerCase().contains(_selectedProvider.toLowerCase());

      return matchesSearch && matchesProvider;
    }).toList();

    return Scaffold(
      appBar: AppBar(
        title: Text('Transactions (${widget.transactions.length})', style: const TextStyle(fontWeight: FontWeight.bold)),
        actions: [
          IconButton(
            icon: const Icon(Icons.table_view_outlined),
            tooltip: 'Download Excel',
            onPressed: widget.onDownloadExcel,
          ),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: TextField(
              decoration: InputDecoration(
                hintText: 'Search name, reference, phone...',
                prefixIcon: const Icon(Icons.search),
                contentPadding: const EdgeInsets.symmetric(vertical: 0, horizontal: 16),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: BorderSide.none,
                ),
                filled: true,
                fillColor: Colors.white,
              ),
              onChanged: (val) => setState(() => _searchQuery = val),
            ),
          ),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              children: ['All', 'M-Pesa', 'Airtel Money', 'Bank'].map((provider) {
                final isSelected = _selectedProvider == provider;
                return Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: FilterChip(
                    label: Text(provider),
                    selected: isSelected,
                    onSelected: (_) => setState(() => _selectedProvider = provider),
                    selectedColor: const Color(0xFFE0F2F1),
                    labelStyle: TextStyle(
                      color: isSelected ? const Color(0xFF00897B) : Colors.black87,
                      fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
                    ),
                  ),
                );
              }).toList(),
            ),
          ),
          const SizedBox(height: 8),
          Expanded(
            child: RefreshIndicator(
              onRefresh: widget.onRefresh,
              child: filtered.isEmpty
                  ? const Center(child: Text('No transactions found'))
                  : ListView.builder(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      itemCount: filtered.length,
                      itemBuilder: (context, index) {
                        return TransactionListTile(item: filtered[index]);
                      },
                    ),
            ),
          ),
        ],
      ),
    );
  }
}

// -------------------------------------------------------------
// TAB 3: ACCOUNTS OVERVIEW
// -------------------------------------------------------------
class AccountsTab extends StatelessWidget {
  final List<TransactionItem> transactions;

  const AccountsTab({super.key, required this.transactions});

  @override
  Widget build(BuildContext context) {
    final currency = NumberFormat.currency(symbol: 'KSh ', decimalDigits: 2);

    final Map<String, List<TransactionItem>> grouped = {};
    for (var tx in transactions) {
      grouped.putIfAbsent(tx.provider, () => []).add(tx);
    }

    return Scaffold(
      appBar: AppBar(
        title: const Text('Accounts & Providers', style: TextStyle(fontWeight: FontWeight.bold)),
      ),
      body: grouped.isEmpty
          ? const Center(
              child: Padding(
                padding: EdgeInsets.all(32),
                child: Text('No accounts detected yet. Scan your SMS inbox to discover accounts.'),
              ),
            )
          : ListView(
              padding: const EdgeInsets.all(16),
              children: grouped.entries.map((entry) {
                final providerName = entry.key;
                final txs = entry.value;

                double totalIn = 0;
                double totalOut = 0;
                double? latestBalance;

                for (var tx in txs) {
                  latestBalance ??= tx.balance;
                  if (tx.isIncome) {
                    totalIn += tx.amount;
                  } else {
                    totalOut += (tx.amount + tx.fee);
                  }
                }

                final Color badgeColor = providerName.contains('M-Pesa')
                    ? const Color(0xFF2E7D32)
                    : providerName.contains('Airtel')
                        ? const Color(0xFFD32F2F)
                        : const Color(0xFF1565C0);

                return Card(
                  margin: const EdgeInsets.only(bottom: 16),
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Row(
                              children: [
                                CircleAvatar(
                                  backgroundColor: badgeColor.withValues(alpha: 0.12),
                                  child: Icon(Icons.account_balance, color: badgeColor),
                                ),
                                const SizedBox(width: 12),
                                Text(providerName, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
                              ],
                            ),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                              decoration: BoxDecoration(
                                color: Colors.grey.shade100,
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: Text('${txs.length} txs', style: const TextStyle(fontSize: 12)),
                            ),
                          ],
                        ),
                        const Divider(height: 24),
                        if (latestBalance != null) ...[
                          const Text('Latest Balance', style: TextStyle(color: Colors.grey, fontSize: 12)),
                          const SizedBox(height: 2),
                          Text(
                            currency.format(latestBalance),
                            style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold, color: Color(0xFF004D40)),
                          ),
                          const SizedBox(height: 12),
                        ],
                        Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  const Text('Total In', style: TextStyle(color: Colors.grey, fontSize: 11)),
                                  Text(currency.format(totalIn), style: const TextStyle(fontWeight: FontWeight.w600, color: Colors.green)),
                                ],
                              ),
                            ),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  const Text('Total Out', style: TextStyle(color: Colors.grey, fontSize: 11)),
                                  Text(currency.format(totalOut), style: const TextStyle(fontWeight: FontWeight.w600, color: Colors.redAccent)),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                );
              }).toList(),
            ),
    );
  }
}

// -------------------------------------------------------------
// TAB 4: SMS SCANNER, PERMISSION CONTROL & EXCEL DOWNLOAD
// -------------------------------------------------------------
class SmsScannerTab extends StatefulWidget {
  final bool isSmsPermissionActive;
  final VoidCallback onToggleSmsPermission;
  final VoidCallback onScanSms;
  final VoidCallback onDownloadExcel;
  final String scanStatus;
  final bool isLoading;
  final bool Function(TransactionItem) onAdded;
  final int transactionCount;

  const SmsScannerTab({
    super.key,
    required this.isSmsPermissionActive,
    required this.onToggleSmsPermission,
    required this.onScanSms,
    required this.onDownloadExcel,
    required this.scanStatus,
    required this.isLoading,
    required this.onAdded,
    required this.transactionCount,
  });

  @override
  State<SmsScannerTab> createState() => _SmsScannerTabState();
}

class _SmsScannerTabState extends State<SmsScannerTab> {
  final TextEditingController _controller = TextEditingController();
  bool _isProcessing = false;
  String? _manualResult;

  void _extractManualText() {
    final text = _controller.text.trim();
    if (text.isEmpty) return;

    setState(() => _isProcessing = true);
    final parsed = FinancialMessageParser.parse(text);
    setState(() => _isProcessing = false);

    if (parsed != null) {
      final added = widget.onAdded(parsed);
      setState(() {
        _manualResult = added
            ? 'Extracted: ${parsed.provider} ${parsed.transactionType} of KSh ${parsed.amount}'
            : 'Already saved, so it was not added again.';
        _controller.clear();
      });
    } else {
      setState(() {
        _manualResult = 'Message was filtered out: does not meet financial criteria.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('SMS Scanner & Controls', style: TextStyle(fontWeight: FontWeight.bold)),
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          // 1. Device SMS Permission & Control Card
          Card(
            color: widget.isSmsPermissionActive ? const Color(0xFFE0F2F1) : const Color(0xFFFFEBEE),
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(
                        widget.isSmsPermissionActive ? Icons.phonelink_ring : Icons.phonelink_erase,
                        color: widget.isSmsPermissionActive ? const Color(0xFF00897B) : const Color(0xFFC62828),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        widget.isSmsPermissionActive ? 'SMS Reading Active' : 'SMS Reading Stopped',
                        style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Text(
                    widget.isSmsPermissionActive
                        ? 'Status: Connected to inbox\nExtracted Transactions: ${widget.transactionCount}'
                        : 'Status: Paused / Inactive\nSMS inbox reading is currently disabled.',
                    style: const TextStyle(fontSize: 13, color: Colors.black87),
                  ),
                  const SizedBox(height: 16),

                  // Toggle Button: "Stop SMS Reading" vs "Enable SMS Reading"
                  Row(
                    children: [
                      Expanded(
                        child: FilledButton.icon(
                          onPressed: widget.onToggleSmsPermission,
                          icon: Icon(
                            widget.isSmsPermissionActive ? Icons.stop_circle_outlined : Icons.play_circle_filled,
                          ),
                          label: Text(
                            widget.isSmsPermissionActive ? 'Stop SMS Reading' : 'Enable SMS Reading',
                          ),
                          style: FilledButton.styleFrom(
                            backgroundColor: widget.isSmsPermissionActive ? const Color(0xFFC62828) : const Color(0xFF00897B),
                            padding: const EdgeInsets.symmetric(vertical: 12),
                          ),
                        ),
                      ),
                    ],
                  ),

                  // Secondary action when active: Scan inbox
                  if (widget.isSmsPermissionActive) ...[
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: widget.isLoading ? null : widget.onScanSms,
                            icon: widget.isLoading
                                ? const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2))
                                : const Icon(Icons.sync),
                            label: Text(widget.isLoading ? 'Scanning...' : 'Scan Device SMS Inbox'),
                          ),
                        ),
                      ],
                    ),
                  ],

                  const SizedBox(height: 10),
                  // App Settings link
                  InkWell(
                    onTap: () => NativeSmsService.openAppSettings(),
                    child: const Text(
                      'Manage Android system permissions in Device Settings →',
                      style: TextStyle(color: Color(0xFF00796B), fontSize: 12, decoration: TextDecoration.underline),
                    ),
                  ),

                  if (widget.scanStatus.isNotEmpty) ...[
                    const SizedBox(height: 10),
                    Text(
                      widget.scanStatus,
                      style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Color(0xFF004D40)),
                    ),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),

          // 2. Download Excel Document Card
          Card(
            color: const Color(0xFFE8F5E9),
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: const [
                      Icon(Icons.table_view, color: Color(0xFF2E7D32), size: 28),
                      SizedBox(width: 10),
                      Text('Download Excel Document', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                    ],
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    'Export all extracted transactions into an Excel (.xlsx) file with detailed fields (ID, Provider, Amount, Fee, Balance, Recipient, Date, Time).',
                    style: TextStyle(fontSize: 13, color: Colors.black87),
                  ),
                  const SizedBox(height: 16),
                  FilledButton.icon(
                    onPressed: widget.onDownloadExcel,
                    icon: const Icon(Icons.file_download),
                    label: const Text('Download Excel (.xlsx)'),
                    style: FilledButton.styleFrom(
                      backgroundColor: const Color(0xFF2E7D32),
                      padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 16),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),

          // 3. Manual SMS Input Card
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('Manual SMS Input (Optional)', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
                  const SizedBox(height: 8),
                  TextField(
                    controller: _controller,
                    maxLines: 4,
                    decoration: InputDecoration(
                      hintText: 'Paste a specific SMS here to parse and save...',
                      filled: true,
                      fillColor: Colors.grey.shade50,
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: BorderSide.none),
                    ),
                  ),
                  const SizedBox(height: 12),
                  FilledButton.icon(
                    onPressed: _isProcessing ? null : _extractManualText,
                    icon: const Icon(Icons.bolt),
                    label: const Text('Parse SMS'),
                    style: FilledButton.styleFrom(backgroundColor: const Color(0xFF00897B)),
                  ),
                  if (_manualResult != null) ...[
                    const SizedBox(height: 10),
                    Text(_manualResult!, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// -------------------------------------------------------------
// REUSABLE TRANSACTION TILE & MODAL
// -------------------------------------------------------------
class TransactionListTile extends StatelessWidget {
  final TransactionItem item;

  const TransactionListTile({super.key, required this.item});

  @override
  Widget build(BuildContext context) {
    final currency = NumberFormat.currency(symbol: 'KSh ', decimalDigits: 2);
    final party = item.recipient ?? item.sender ?? item.provider;

    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: ListTile(
        onTap: () => _showDetailsModal(context),
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
        leading: CircleAvatar(
          backgroundColor: item.isIncome ? const Color(0xFFE8F5E9) : const Color(0xFFFFEBEE),
          child: Icon(
            item.isIncome ? Icons.arrow_downward : Icons.arrow_upward,
            color: item.isIncome ? Colors.green : Colors.redAccent,
          ),
        ),
        title: Text(party, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
        subtitle: Text(
          '${item.provider} • ${item.transactionType}${item.date != null ? " • ${item.date}" : ""}',
          style: const TextStyle(fontSize: 12, color: Colors.grey),
        ),
        trailing: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Text(
              '${item.isIncome ? "+" : "-"}${currency.format(item.amount)}',
              style: TextStyle(
                fontWeight: FontWeight.bold,
                fontSize: 14,
                color: item.isIncome ? Colors.green : Colors.black87,
              ),
            ),
            if (item.fee > 0)
              Text('Fee: KSh ${item.fee}', style: const TextStyle(fontSize: 11, color: Colors.grey)),
          ],
        ),
      ),
    );
  }

  void _showDetailsModal(BuildContext context) {
    showModalBottomSheet(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (context) {
        return Padding(
          padding: const EdgeInsets.all(20),
          child: ListView(
            shrinkWrap: true,
            children: [
              Text(
                '${item.provider} - ${item.transactionType}',
                style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 12),
              _detailRow('Transaction Code', item.transactionId ?? 'N/A'),
              _detailRow('Amount', 'KSh ${item.amount}'),
              _detailRow('Fee', 'KSh ${item.fee}'),
              if (item.balance != null) _detailRow('New Balance', 'KSh ${item.balance}'),
              if (item.recipient != null) _detailRow('Recipient', item.recipient!),
              if (item.sender != null) _detailRow('Sender', item.sender!),
              if (item.phone != null) _detailRow('Phone', item.phone!),
              if (item.accountNumber != null) _detailRow('Account No', item.accountNumber!),
              if (item.date != null) _detailRow('Date / Time', '${item.date} ${item.time ?? ""}'),
              const Divider(height: 24),
              const Text('Original SMS Message:', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
              const SizedBox(height: 6),
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: Colors.grey.shade100,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  item.rawText.isEmpty ? 'Not available. The SMS stays on the phone that received it.' : item.rawText,
                  style: const TextStyle(fontSize: 12, color: Colors.black87),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _detailRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(label, style: const TextStyle(color: Colors.grey, fontSize: 13)),
          Text(value, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
        ],
      ),
    );
  }
}
