import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' show Client;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'secure_store.dart';

const minPasswordLength = 12;

/// Accounts with a phone number and password. The number works as a username: no SMS is sent.
class Auth {
  static bool _ready = false;
  static bool _signingUp = false;

  /// False if the app was built without a Supabase URL and key.
  static bool get isAvailable => _ready;

  static Future<void> init({
    String url = const String.fromEnvironment('SUPABASE_URL'),
    String key = const String.fromEnvironment('SUPABASE_PUBLISHABLE_KEY'),
    Client? httpClient,
  }) async {
    if (url.isEmpty || key.isEmpty) return;
    try {
      // Earlier versions kept the session here, unencrypted
      await (await SharedPreferences.getInstance()).remove('sb-${Uri.parse(url).host.split('.').first}-auth-token');
      await Supabase.initialize(
        url: url,
        publishableKey: key,
        httpClient: httpClient,
        authOptions: const FlutterAuthClientOptions(
          localStorage: SecureSessionStorage(),
          detectSessionInUri: false,
        ),
      );
      _ready = true;
    } catch (e) {
      debugPrint('Supabase is unavailable: ${e.runtimeType}');
    }
  }

  static GoTrueClient get _auth => Supabase.instance.client.auth;

  static Stream<AuthState> get changes => _ready ? _auth.onAuthStateChange : const Stream.empty();

  /// The account the app is unlocked for, or null.
  static String? get userId => _ready && !_signingUp ? _auth.currentUser?.id : null;

  static String get phone => '+${_auth.currentUser?.phone ?? ''}';

  static String get userName => (_auth.currentUser?.userMetadata?['user_name'] as String?) ?? '';

  static Future<void> signIn(String phone, String password) =>
      _auth.signInWithPassword(phone: phone, password: password);

  /// Creates an account. The user signs in to it afterwards. Supabase signs new accounts in
  /// by itself, so the app is kept locked until that is undone.
  static Future<void> signUp({required String userName, required String phone, required String password}) async {
    _signingUp = true;
    try {
      final response = await _auth.signUp(phone: phone, password: password, data: {'user_name': userName});
      // Supabase is waiting for an SMS code, which this app does not use
      if (response.session == null) throw const AuthException('Phone confirmations are on', code: 'phone_not_confirmed');
      await signOut();
    } finally {
      _signingUp = false;
    }
  }

  /// Always signs out on this phone, even if the server can't be reached.
  static Future<void> signOut() async {
    try {
      await _auth.signOut();
    } catch (e) {
      debugPrint('Server sign-out failed: ${e.runtimeType}');
    }
  }
}

/// Returns the number as +254712345678, or null if it is not valid.
/// Numbers without a country code are taken to be Kenyan.
String? normalizePhone(String input) {
  var number = input.replaceAll(RegExp(r'[\s()\-.]'), '');
  if (number.startsWith('00')) number = '+${number.substring(2)}';
  final kenyan = RegExp(r'^(?:\+?254)?0?([17]\d{8})$').firstMatch(number);
  if (kenyan != null) return '+254${kenyan.group(1)}';
  if (number.startsWith('+254')) return null;
  return RegExp(r'^\+[1-9]\d{7,14}$').hasMatch(number) ? number : null;
}

/// Returns why [password] can't be used, or null if it is fine. Length matters more than
/// symbols. The server also enforces its own rules.
String? passwordProblem(String password, String phone) {
  if (password.length < minPasswordLength) return 'Use at least $minPasswordLength characters.';
  // The server's password hashing ignores anything after 72 bytes
  if (utf8.encode(password).length > 72) return 'Use a shorter password (72 characters at most).';
  if (password.split('').toSet().length < 5) return 'This password is too easy to guess.';
  if (phone.length >= 9 && password.contains(phone.substring(phone.length - 9))) {
    return 'Do not use your phone number in your password.';
  }
  return null;
}

/// Explains why signing in or signing up failed.
String authErrorMessage(Object error) {
  if (error is AuthRetryableFetchException) return 'Could not reach the server. Check your internet connection.';
  final code = error is AuthException ? error.code : null;
  debugPrint('Sign-in step failed: ${code ?? error.runtimeType}');
  return switch (code) {
    'invalid_credentials' => 'Wrong phone number or password.',
    'user_already_exists' || 'phone_exists' => 'This phone number already has an account. Sign in instead.',
    'weak_password' => 'This password is too easy to guess, or is known from a data leak. Choose another.',
    'over_request_rate_limit' => 'Too many attempts. Wait a few minutes, then try again.',
    'phone_provider_disabled' || 'phone_not_confirmed' =>
      'Phone sign-in is not set up correctly in Supabase. See the README.',
    _ => 'Something went wrong. Please try again.',
  };
}
