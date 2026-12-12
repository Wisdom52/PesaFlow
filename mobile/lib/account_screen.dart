import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'cloud_sync.dart';

/// Sign-in and cloud backup.
class AccountScreen extends StatefulWidget {
  final ValueListenable<String> syncStatus;
  final Future<void> Function() onSync;

  const AccountScreen({super.key, required this.syncStatus, required this.onSync});

  @override
  State<AccountScreen> createState() => _AccountScreenState();
}

class _AccountScreenState extends State<AccountScreen> {
  final _email = TextEditingController();
  final _password = TextEditingController();
  bool _busy = false;
  String? _message;

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  /// Runs [action], then shows the message it returns, or why it failed.
  Future<void> _run(Future<String?> Function() action) async {
    setState(() {
      _busy = true;
      _message = null;
    });
    String? message;
    try {
      message = await action();
    } on AuthRetryableFetchException {
      message = 'Could not reach the server. Check your internet connection.';
    } on AuthException catch (e) {
      message = e.message;
    } catch (_) {
      message = 'Something went wrong. Please try again.';
    }
    if (!mounted) return;
    setState(() {
      _busy = false;
      _message = message;
    });
  }

  Future<void> _submit({required bool isNew}) {
    final email = _email.text.trim();
    final password = _password.text;
    return _run(() async {
      if (email.isEmpty || password.isEmpty) return 'Enter your email and password.';
      if (isNew) {
        if (!await CloudSync.signUp(email, password)) {
          return 'Check your email for a confirmation link, then sign in here.';
        }
      } else {
        await CloudSync.signIn(email, password);
      }
      _password.clear();
      return null;
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Cloud Backup', style: TextStyle(fontWeight: FontWeight.bold))),
      body: StreamBuilder(
        stream: CloudSync.authChanges,
        builder: (context, _) {
          final user = CloudSync.user;
          return ListView(
            padding: const EdgeInsets.all(20),
            children: [
              if (!CloudSync.isAvailable)
                const Text('Cloud backup is not set up in this build. Your transactions are saved on this phone only.')
              else if (user == null)
                ..._signedOut()
              else
                ..._signedIn(user),
              if (_message != null) ...[
                const SizedBox(height: 16),
                Text(_message!, style: const TextStyle(fontWeight: FontWeight.w600)),
              ],
            ],
          );
        },
      ),
    );
  }

  List<Widget> _signedOut() => [
        const Text(
          'Sign in to back up your transactions and restore them on another phone. '
          'Amounts, names, phone numbers, balances and dates are uploaded. The SMS messages themselves stay on this phone.',
        ),
        const SizedBox(height: 20),
        AutofillGroup(
          child: Column(
            children: [
              TextField(
                controller: _email,
                keyboardType: TextInputType.emailAddress,
                autocorrect: false,
                autofillHints: const [AutofillHints.email],
                decoration: const InputDecoration(labelText: 'Email', border: OutlineInputBorder()),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _password,
                obscureText: true,
                autofillHints: const [AutofillHints.password],
                decoration: const InputDecoration(labelText: 'Password', border: OutlineInputBorder()),
              ),
            ],
          ),
        ),
        const SizedBox(height: 20),
        FilledButton(onPressed: _busy ? null : () => _submit(isNew: false), child: const Text('Sign in')),
        const SizedBox(height: 8),
        OutlinedButton(onPressed: _busy ? null : () => _submit(isNew: true), child: const Text('Create account')),
      ];

  List<Widget> _signedIn(User user) => [
        Text('Signed in as ${user.email}', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
        const SizedBox(height: 8),
        ValueListenableBuilder(valueListenable: widget.syncStatus, builder: (_, status, _) => Text(status)),
        const SizedBox(height: 20),
        FilledButton.icon(
          onPressed: _busy
              ? null
              : () => _run(() async {
                    await widget.onSync();
                    return null;
                  }),
          icon: const Icon(Icons.cloud_sync),
          label: const Text('Sync now'),
        ),
        const SizedBox(height: 8),
        OutlinedButton(
          onPressed: _busy
              ? null
              : () => _run(() async {
                    await CloudSync.signOut();
                    return null;
                  }),
          child: const Text('Sign out'),
        ),
      ];
}
