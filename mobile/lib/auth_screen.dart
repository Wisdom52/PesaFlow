import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'auth.dart';
import 'main.dart';
import 'theme.dart';

/// Shows the app only while someone is signed in, and starts it afresh for each account.
class AuthGate extends StatefulWidget {
  const AuthGate({super.key});

  @override
  State<AuthGate> createState() => _AuthGateState();
}

class _AuthGateState extends State<AuthGate> {
  StreamSubscription<void>? _changes;
  String? _userId = Auth.userId;

  @override
  void initState() {
    super.initState();
    _changes = Auth.changes.listen((_) => _update(), onError: (_) {});
  }

  @override
  void dispose() {
    _changes?.cancel();
    super.dispose();
  }

  void _update() {
    if (!mounted || Auth.userId == _userId) return;
    // Close anything still open on top, such as transaction details
    Navigator.of(context).popUntil((route) => route.isFirst);
    setState(() => _userId = Auth.userId);
  }

  @override
  Widget build(BuildContext context) {
    final userId = _userId;
    if (userId != null) return MainNavigationScreen(key: ValueKey(userId), userId: userId);
    if (Auth.isAvailable) return const AuthScreen();
    return const Scaffold(
      body: Center(
        child: Padding(
          padding: EdgeInsets.all(32),
          child: Text(
            'Sign-in is not available. This build has no working Supabase settings. See the README.',
            textAlign: TextAlign.center,
          ),
        ),
      ),
    );
  }
}

/// Sign in with a phone number and password, or sign up for an account.
class AuthScreen extends StatefulWidget {
  const AuthScreen({super.key});

  @override
  State<AuthScreen> createState() => _AuthScreenState();
}

class _AuthScreenState extends State<AuthScreen> {
  final _userName = TextEditingController();
  final _phone = TextEditingController();
  final _password = TextEditingController();
  final _confirmPassword = TextEditingController();
  bool _isSignUp = false;
  bool _busy = false;
  bool _showPassword = false;
  String? _message;

  @override
  void dispose() {
    _userName.dispose();
    _phone.dispose();
    _password.dispose();
    _confirmPassword.dispose();
    super.dispose();
  }

  void _switchMode({String? message}) {
    _password.clear();
    _confirmPassword.clear();
    setState(() {
      _isSignUp = !_isSignUp;
      _message = message;
    });
  }

  /// Returns what is wrong with the form, or null if it is fine.
  String? _problem(String? phone) {
    if (_isSignUp && _userName.text.trim().isEmpty) return 'Enter your user name.';
    if (phone == null) return 'Enter a valid phone number, such as 0712 345 678.';
    if (!_isSignUp) return _password.text.isEmpty ? 'Enter your password.' : null;
    if (_password.text != _confirmPassword.text) return 'The passwords do not match.';
    return passwordProblem(_password.text, phone);
  }

  Future<void> _submit() async {
    final phone = normalizePhone(_phone.text);
    final problem = _problem(phone);
    if (problem != null) return setState(() => _message = problem);

    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _message = null;
    });
    String? message;
    try {
      if (_isSignUp) {
        await Auth.signUp(userName: _userName.text.trim(), phone: phone!, password: _password.text);
        TextInput.finishAutofillContext();
        if (!mounted) return;
        _switchMode(message: 'Account created. Sign in with your phone number and password.');
        message = _message;
      } else {
        await Auth.signIn(phone!, _password.text);
        TextInput.finishAutofillContext();
      }
    } catch (e) {
      message = authErrorMessage(e);
    }
    if (!mounted) return;
    setState(() {
      _busy = false;
      _message = message;
    });
  }

  Widget _passwordField(String key, String label, TextEditingController controller, {String? helper, bool last = true}) {
    return TextField(
      key: Key(key),
      controller: controller,
      obscureText: !_showPassword,
      enableSuggestions: false,
      autocorrect: false,
      autofillHints: [_isSignUp ? AutofillHints.newPassword : AutofillHints.password],
      textInputAction: last ? TextInputAction.done : TextInputAction.next,
      onSubmitted: last ? (_) => _busy ? null : _submit() : null,
      decoration: InputDecoration(
        labelText: label,
        helperText: helper,
        helperMaxLines: 2,
        suffixIcon: IconButton(
          tooltip: _showPassword ? 'Hide password' : 'Show password',
          icon: Icon(_showPassword ? Icons.visibility_off : Icons.visibility),
          onPressed: () => setState(() => _showPassword = !_showPassword),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        backgroundColor: Brand.deep,
        body: DecoratedBox(
          decoration: const BoxDecoration(gradient: Brand.gradient),
          child: Column(
            children: [
              SafeArea(
                bottom: false,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(28, 36, 28, 32),
                  child: Row(
                    children: [
                      Container(
                        width: 52,
                        height: 52,
                        decoration: const BoxDecoration(color: Brand.lime, shape: BoxShape.circle),
                        child: const Icon(Icons.swap_vert_rounded, color: Brand.deep, size: 28),
                      ),
                      const SizedBox(width: 14),
                      const Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'PesaFlow',
                              style: TextStyle(color: Colors.white, fontSize: 24, fontWeight: FontWeight.w700),
                            ),
                            Text('Your mobile money, in one place', style: TextStyle(color: Color(0xCCFFFFFF))),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              Expanded(
                child: Material(
                  color: Colors.white,
                  clipBehavior: Clip.antiAlias,
                  borderRadius: const BorderRadius.vertical(top: Radius.circular(36)),
                  child: SafeArea(
                    top: false,
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.fromLTRB(24, 32, 24, 24),
                      child: AutofillGroup(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Text(
                              _isSignUp ? 'Create your account' : 'Welcome back',
                              style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w700),
                            ),
                            const SizedBox(height: 24),
                            if (_isSignUp) ...[
                              TextField(
                                key: const Key('userName'),
                                controller: _userName,
                                maxLength: 50,
                                textCapitalization: TextCapitalization.words,
                                textInputAction: TextInputAction.next,
                                autofillHints: const [AutofillHints.name],
                                decoration: const InputDecoration(
                                  labelText: 'User name',
                                  counterText: '',
                                ),
                              ),
                              const SizedBox(height: 12),
                            ],
                            TextField(
                              key: const Key('phone'),
                              controller: _phone,
                              keyboardType: TextInputType.phone,
                              textInputAction: TextInputAction.next,
                              autofillHints: const [AutofillHints.telephoneNumber],
                              decoration: const InputDecoration(
                                labelText: 'Phone number',
                                hintText: '0712 345 678',
                              ),
                            ),
                            const SizedBox(height: 12),
                            _passwordField(
                              'password',
                              'Password',
                              _password,
                              helper: _isSignUp ? 'At least $minPasswordLength characters. A few random words work well.' : null,
                              last: !_isSignUp,
                            ),
                            if (_isSignUp) ...[
                              const SizedBox(height: 12),
                              _passwordField('confirmPassword', 'Confirm password', _confirmPassword),
                              const SizedBox(height: 12),
                              const Text(
                                'Amounts, names, phone numbers, balances and dates from your transactions are backed up to your '
                                'account. The SMS messages themselves stay on this phone.',
                                style: TextStyle(fontSize: 12, color: Brand.muted),
                              ),
                            ],
                            if (_message != null) ...[
                              const SizedBox(height: 16),
                              Text(_message!, style: const TextStyle(fontWeight: FontWeight.w600)),
                            ],
                            const SizedBox(height: 20),
                            FilledButton(
                              key: const Key('submit'),
                              onPressed: _busy ? null : _submit,
                              child: Text(_busy ? 'Please wait...' : (_isSignUp ? 'Sign up' : 'Sign in')),
                            ),
                            TextButton(
                              key: const Key('switchMode'),
                              onPressed: _busy ? null : () => _switchMode(),
                              child: Text(_isSignUp ? 'Already have an account? Sign in' : 'No account? Sign up'),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
