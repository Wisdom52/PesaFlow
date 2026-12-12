import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'auth.dart';
import 'theme.dart';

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
      appBar: AppBar(title: const Text('Account')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 10, 20, 24),
        children: [
          Container(
            padding: const EdgeInsets.all(22),
            decoration: BoxDecoration(gradient: Brand.gradient, borderRadius: BorderRadius.circular(28)),
            child: Row(
              children: [
                Container(
                  width: 56,
                  height: 56,
                  alignment: Alignment.center,
                  decoration: const BoxDecoration(color: Brand.lime, shape: BoxShape.circle),
                  child: Text(
                    _userName.isEmpty ? '?' : _userName.characters.first.toUpperCase(),
                    style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w700, color: Brand.deep),
                  ),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _userName,
                        style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w700),
                      ),
                      const SizedBox(height: 2),
                      Text(_phone, style: const TextStyle(color: Color(0xCCFFFFFF))),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          BrandCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text('Backup', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                const SizedBox(height: 6),
                ValueListenableBuilder(
                  valueListenable: widget.syncStatus,
                  builder: (_, status, _) => Text(status, style: const TextStyle(color: Brand.muted)),
                ),
                const SizedBox(height: 16),
                FilledButton.icon(
                  onPressed: _busy ? null : () => _run(widget.onSync),
                  icon: const Icon(Icons.cloud_sync_outlined, size: 20),
                  label: const Text('Sync now'),
                ),
              ],
            ),
          ),
          if (_smsLinked) ...[
            const SizedBox(height: 16),
            BrandCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Text("This phone's SMS", style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                  const SizedBox(height: 6),
                  const Text(
                    "Only this account can read this phone's SMS messages in PesaFlow. "
                    'Unlink it if another account should read them instead.',
                    style: TextStyle(color: Brand.muted, height: 1.4),
                  ),
                  const SizedBox(height: 16),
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
              ),
            ),
          ],
          const SizedBox(height: 16),
          OutlinedButton.icon(
            onPressed: _busy ? null : () => _run(Auth.signOut),
            icon: const Icon(Icons.logout_rounded, size: 20),
            label: const Text('Sign out'),
            style: OutlinedButton.styleFrom(foregroundColor: Brand.danger),
          ),
        ],
      ),
    );
  }
}
