import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:pesaflow/auth.dart';
import 'package:pesaflow/main.dart';
import 'package:pesaflow/secure_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

const passphrase = 'maize lantern river';
const smsText =
    'SGH7K2L9QA Confirmed. Ksh1,500.00 sent to JANE WANJIKU 0712345678 on 3/11/26 at 2:15 PM. New M-PESA balance is Ksh4,200.50.';

/// A stand-in for Supabase with Confirm phone off: accounts by phone number, and no saved transactions.
class FakeServer {
  final Map<String, String> passwords = {};
  final Map<String, dynamic> userData = {};
  final List<String> calls = [];

  Map<String, dynamic> _user(String phone) => {
        'id': 'user-$phone',
        'aud': 'authenticated',
        'role': 'authenticated',
        'phone': phone,
        'app_metadata': <String, dynamic>{},
        'user_metadata': userData[phone] ?? <String, dynamic>{},
        'created_at': '2026-01-01T00:00:00Z',
      };

  http.Response _json(Object body, [int status = 200]) =>
      http.Response(jsonEncode(body), status, headers: {'content-type': 'application/json'});

  http.Response _error(String code, [int status = 400]) => _json({'code': code, 'error_code': code, 'msg': code}, status);

  http.Response _session(String phone) {
    final expires = DateTime.now().add(const Duration(hours: 1)).millisecondsSinceEpoch ~/ 1000;
    String part(Object value) => base64Url.encode(utf8.encode(jsonEncode(value))).replaceAll('=', '');
    return _json({
      'access_token': '${part({'alg': 'HS256', 'typ': 'JWT'})}.${part({'sub': 'user-$phone', 'exp': expires})}.c2ln',
      'token_type': 'bearer',
      'expires_in': 3600,
      'refresh_token': 'refresh-$phone',
      'user': _user(phone),
    });
  }

  Future<http.Response> handle(http.Request request) async {
    final path = request.url.path;
    calls.add(path);
    if (path.startsWith('/rest/')) return http.Response('[]', 200, headers: {'content-type': 'application/json'}, request: request);
    final body = request.body.isEmpty ? <String, dynamic>{} : jsonDecode(request.body) as Map<String, dynamic>;
    final phone = ((body['phone'] ?? '') as String).replaceAll('+', '');
    switch (path) {
      case '/auth/v1/signup':
        if (passwords.containsKey(phone)) return _error('user_already_exists', 422);
        passwords[phone] = body['password'] as String;
        userData[phone] = body['data'];
        return _session(phone);
      case '/auth/v1/token':
        return passwords[phone] == body['password'] ? _session(phone) : _error('invalid_credentials');
      case '/auth/v1/logout':
        return http.Response('', 204);
    }
    return _json({});
  }
}

void main() {
  test('phone numbers are stored in one form', () {
    for (final input in ['0712345678', '0712 345 678', '712345678', '254712345678', '+254 712-345-678', '00254712345678']) {
      expect(normalizePhone(input), '+254712345678', reason: input);
    }
    expect(normalizePhone('0110123456'), '+254110123456');
    expect(normalizePhone('+256 772 123456'), '+256772123456');
    for (final input in ['', '12345', '0812345678', '+25471234567', 'abc', '+0712345678']) {
      expect(normalizePhone(input), isNull, reason: input);
    }
  });

  test('weak passwords are refused', () {
    const phone = '+254712345678';
    for (final password in ['short', 'aaaaaaaaaaaaaa', 'my0712345678pass', 'x1y2z3' * 13]) {
      expect(passwordProblem(password, phone), isNotNull, reason: password);
    }
    expect(passwordProblem(passphrase, phone), isNull);
  });

  group('app', () {
    final server = FakeServer();
    var smsReads = 0;
    final inbox = [
      {'address': 'MPESA', 'body': smsText, 'date': DateTime(2026, 11, 3, 14, 15).millisecondsSinceEpoch},
    ];

    setUpAll(() async {
      TestWidgetsFlutterBinding.ensureInitialized();
      FlutterSecureStorage.setMockInitialValues({});
      SharedPreferences.setMockInitialValues({});
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('com.pesaflow/sms'),
        (call) async {
          if (call.method == 'readSms') smsReads++;
          return switch (call.method) {
            'readSms' => inbox,
            'loadTransactions' => '[]',
            _ => true,
          };
        },
      );
      await Auth.init(url: 'https://test.supabase.co', key: 'test', httpClient: MockClient(server.handle));
    });

    Future<void> settle(WidgetTester tester) async {
      for (var i = 0; i < 10; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
        await tester.pump(const Duration(milliseconds: 400));
      }
    }

    Future<void> submit(WidgetTester tester, Map<String, String> fields) async {
      for (final field in fields.entries) {
        await tester.enterText(find.byKey(Key(field.key)), field.value);
      }
      await tester.ensureVisible(find.byKey(const Key('submit')));
      await tester.tap(find.byKey(const Key('submit')));
      await settle(tester);
    }

    Future<void> tapText(WidgetTester tester, String text) async {
      await tester.ensureVisible(find.text(text));
      await tester.tap(find.text(text));
      await settle(tester);
    }

    Future<void> signUp(WidgetTester tester, String userName, String phone, String password) async {
      await tapText(tester, 'No account? Sign up');
      await submit(tester, {
        'userName': userName,
        'phone': phone,
        'password': password,
        'confirmPassword': password,
      });
    }

    final app = find.byType(MainNavigationScreen);

    Future<void> signOut(WidgetTester tester) async {
      await tester.tap(find.byTooltip('Account'));
      await settle(tester);
      await tapText(tester, 'Sign out');
    }

    testWidgets('accounts are locked behind sign-in and kept apart', (tester) async {
      tester.view.physicalSize = const Size(1200, 2400);
      tester.view.devicePixelRatio = 1; // Wide, because the test font is
      addTearDown(tester.view.reset);
      await tester.pumpWidget(const PesaFlowApp());
      await settle(tester);
      expect(app, findsNothing);

      // Sign up: the form is checked first, then the new account must sign in
      await signUp(tester, '', '0712345678', passphrase);
      expect(find.text('Enter your user name.'), findsOneWidget);
      await submit(tester, {'userName': 'Amina', 'confirmPassword': 'something else'});
      expect(find.text('The passwords do not match.'), findsOneWidget);
      expect(server.calls, isEmpty);
      expect(app, findsNothing);
      await submit(tester, {'confirmPassword': passphrase});
      expect(find.textContaining('Account created.'), findsOneWidget);
      expect(app, findsNothing);
      expect(smsReads, 0); // The app never opened, not even for a moment
      await submit(tester, {'password': passphrase}); // The phone number is already filled in
      expect(app, findsOneWidget);
      expect(find.text('JANE WANJIKU'), findsOneWidget);
      await tester.tap(find.byTooltip('Account'));
      await settle(tester);
      expect(find.text('Amina'), findsOneWidget);
      expect(find.text('+254712345678'), findsOneWidget);
      await tester.pageBack();
      await settle(tester);

      // Signing out closes everything, including the Account screen on top
      await signOut(tester);
      expect(app, findsNothing);
      expect(find.text('JANE WANJIKU'), findsNothing);
      expect(find.byKey(const Key('phone')), findsOneWidget);

      // A second account on the same phone sees nothing of the first, and can't scan its inbox
      await signUp(tester, 'Brian', '0722000000', 'quiet copper window');
      expect(app, findsNothing);
      await submit(tester, {'password': 'quiet copper window'});
      expect(app, findsOneWidget);
      expect(find.text('JANE WANJIKU'), findsNothing);
      await tester.tap(find.byTooltip('Refresh SMS'));
      await settle(tester);
      expect(find.textContaining('linked to another PesaFlow account'), findsOneWidget);
      expect(find.text('JANE WANJIKU'), findsNothing);
      expect(await tester.runAsync(() => SecureStore.loadTransactions('user-254722000000')), isEmpty);
      await signOut(tester);

      // Wrong password, then the right one
      await submit(tester, {'phone': '0712345678', 'password': 'wrong password'});
      expect(find.text('Wrong phone number or password.'), findsOneWidget);
      expect(app, findsNothing);
      await submit(tester, {'password': passphrase});
      expect(find.text('JANE WANJIKU'), findsOneWidget);
      await signOut(tester);

      // A number can only be registered once
      await signUp(tester, 'Someone else', '+254 712 345 678', 'another long password');
      expect(find.text('This phone number already has an account. Sign in instead.'), findsOneWidget);
      expect(app, findsNothing);
      expect(server.passwords['254712345678'], passphrase);

      // No SMS code is ever requested
      expect(server.calls.where((path) => path.contains('otp') || path.contains('verify')), isEmpty);
      await tester.pumpWidget(const SizedBox());
    });
  });
}
