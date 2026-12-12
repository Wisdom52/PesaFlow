import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'auth.dart';

/// The signed-in account: backup status, this phone's SMS link and sign-out.
class AccountScreen extends StatefulWidget {
  final ValueListenable<String> syncStatus;
  final Future<void> Function() onSync;

  /// Null if this account does not read the phone's SMS inbox.
  final Future<void> Function()? onUnlinkSms;

  const AccountScreen({super.key, required this.syncStatus, required this.onSync, this.onUnlinkSms});

  @override
  State<AccountScreen> createState() => _AccountScreenState();
}

class _AccountScreenState extends State<AccountScreen> {
  final String _userName = Auth.userName;
  final String _phone = Auth.phone;
  late bool _smsLinked = widget.onUnlinkSms != null;
  bool _busy = false;

  Future<void> _run(Future<void> Function() action) async {
    setState(() => _busy = true);
    try {
      await action();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Account', style: TextStyle(fontWeight: FontWeight.bold))),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Text(_userName, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
          Text(_phone),
          const SizedBox(height: 8),
          ValueListenableBuilder(valueListenable: widget.syncStatus, builder: (_, status, _) => Text(status)),
          const SizedBox(height: 20),
          FilledButton.icon(
            onPressed: _busy ? null : () => _run(widget.onSync),
            icon: const Icon(Icons.cloud_sync),
            label: const Text('Sync now'),
          ),
          const SizedBox(height: 8),
          OutlinedButton(onPressed: _busy ? null : () => _run(Auth.signOut), child: const Text('Sign out')),
          if (_smsLinked) ...[
            const Divider(height: 40),
            const Text(
              "Only this account can read this phone's SMS messages in PesaFlow. "
              'Unlink it if another account should read them instead.',
            ),
            const SizedBox(height: 8),
            OutlinedButton(
              onPressed: _busy
                  ? null
                  : () => _run(() async {
                        await widget.onUnlinkSms!();
                        _smsLinked = false;
                      }),
              child: const Text("Unlink this phone's SMS"),
            ),
          ],
        ],
      ),
    );
  }
}
