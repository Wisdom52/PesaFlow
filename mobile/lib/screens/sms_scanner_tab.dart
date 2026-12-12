import 'package:flutter/material.dart';

import '../main.dart';
import '../theme.dart';

/// SMS reading controls, Excel export and adding a message by hand.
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
  final _controller = TextEditingController();
  String? _manualResult;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _addManually() {
    final text = _controller.text.trim();
    if (text.isEmpty) return;
    FocusScope.of(context).unfocus();

    final parsed = FinancialMessageParser.parse(text);
    final added = parsed != null && widget.onAdded(parsed);
    setState(() {
      if (parsed == null) {
        _manualResult = 'This does not look like a transaction message, so it was not added.';
        return;
      }
      _controller.clear();
      _manualResult = added
          ? 'Added: ${parsed.provider} ${parsed.transactionType}, ${money.format(parsed.amount)}'
          : 'This transaction is already saved.';
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('SMS scanner')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 10, 20, 16),
        children: [
          _statusCard(),
          const SizedBox(height: 16),
          BrandCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const _CardTitle(
                  Icons.table_view_outlined,
                  'Export to Excel',
                  'Saves all transactions to your Downloads folder.',
                ),
                const SizedBox(height: 16),
                OutlinedButton.icon(
                  onPressed: widget.onDownloadExcel,
                  icon: const Icon(Icons.file_download_outlined, size: 20),
                  label: const Text('Download spreadsheet'),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          BrandCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const _CardTitle(Icons.edit_note_rounded, 'Add a message', 'Paste a transaction SMS to save it.'),
                const SizedBox(height: 16),
                TextField(
                  controller: _controller,
                  minLines: 3,
                  maxLines: 6,
                  decoration: const InputDecoration(hintText: 'Paste the SMS here'),
                ),
                const SizedBox(height: 12),
                FilledButton(onPressed: _addManually, child: const Text('Add transaction')),
                if (_manualResult != null) ...[
                  const SizedBox(height: 12),
                  Text(_manualResult!, style: const TextStyle(fontWeight: FontWeight.w600)),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _statusCard() {
    final active = widget.isSmsPermissionActive;
    const soft = TextStyle(color: Color(0xCCFFFFFF), height: 1.4);

    return Container(
      padding: const EdgeInsets.all(22),
      decoration: BoxDecoration(gradient: Brand.gradient, borderRadius: BorderRadius.circular(28)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Expanded(
                child: Text(
                  'SMS reading',
                  style: TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w700),
                ),
              ),
              active
                  ? const Pill('On', background: Brand.lime, foreground: Brand.ink)
                  : const Pill('Off', background: Color(0x33FFFFFF)),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            active
                ? '${widget.transactionCount} ${widget.transactionCount == 1 ? 'transaction' : 'transactions'} saved. '
                    'Personal messages are ignored.'
                : 'Turn it on to find transactions in your messages. Personal messages are ignored.',
            style: soft,
          ),
          if (widget.scanStatus.isNotEmpty) ...[
            const SizedBox(height: 10),
            Text(widget.scanStatus, style: const TextStyle(color: Brand.lime, fontWeight: FontWeight.w600)),
          ],
          const SizedBox(height: 18),
          if (active)
            FilledButton.icon(
              onPressed: widget.isLoading ? null : widget.onScanSms,
              icon: const Icon(Icons.sync_rounded, size: 20),
              label: Text(widget.isLoading ? 'Scanning...' : 'Scan messages'),
              style: FilledButton.styleFrom(
                disabledBackgroundColor: const Color(0x99A5F44B),
                disabledForegroundColor: Brand.ink,
              ),
            )
          else
            FilledButton(onPressed: widget.onToggleSmsPermission, child: const Text('Turn on SMS reading')),
          if (active) ...[
            const SizedBox(height: 10),
            OutlinedButton(
              onPressed: widget.onToggleSmsPermission,
              style: OutlinedButton.styleFrom(
                foregroundColor: Colors.white,
                side: const BorderSide(color: Color(0x4DFFFFFF)),
              ),
              child: const Text('Turn off SMS reading'),
            ),
          ],
          const SizedBox(height: 4),
          TextButton(
            onPressed: NativeSmsService.openAppSettings,
            style: TextButton.styleFrom(foregroundColor: Colors.white),
            child: const Text('Open Android settings'),
          ),
        ],
      ),
    );
  }
}

class _CardTitle extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;

  const _CardTitle(this.icon, this.title, this.subtitle);

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        MintIcon(icon),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
              const SizedBox(height: 2),
              Text(subtitle, style: const TextStyle(fontSize: 13, color: Brand.muted)),
            ],
          ),
        ),
      ],
    );
  }
}
