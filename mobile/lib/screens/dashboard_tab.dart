import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../main.dart';
import '../theme.dart';
import 'transaction_tile.dart';

class DashboardTab extends StatelessWidget {
  final String userName;
  final List<TransactionItem> transactions;
  final bool isSmsPermissionActive;
  final VoidCallback onToggleSmsPermission;
  final Future<void> Function() onScanSms;
  final VoidCallback onDownloadExcel;
  final VoidCallback onOpenAccount;
  final VoidCallback onSeeAll;
  final ValueChanged<String> onOpenCategory;
  final bool isLoading;

  const DashboardTab({
    super.key,
    required this.userName,
    required this.transactions,
    required this.isSmsPermissionActive,
    required this.onToggleSmsPermission,
    required this.onScanSms,
    required this.onDownloadExcel,
    required this.onOpenAccount,
    required this.onSeeAll,
    required this.onOpenCategory,
    required this.isLoading,
  });

  @override
  Widget build(BuildContext context) {
    double received = 0;
    double spent = 0;
    double fees = 0;
    for (final tx in transactions) {
      if (tx.isIncome) {
        received += tx.amount;
      } else {
        spent += tx.amount + tx.fee;
        fees += tx.fee;
      }
    }

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        body: RefreshIndicator(
          onRefresh: onScanSms,
          child: ListView(
            padding: EdgeInsets.zero,
            children: [
              Stack(
                children: [
                  // Ends behind the categories card, so the card overlaps the green
                  const Positioned.fill(
                    bottom: 150,
                    child: DecoratedBox(decoration: BoxDecoration(gradient: Brand.gradient)),
                  ),
                  Column(
                    children: [
                      _header(context, received - spent),
                      Padding(padding: const EdgeInsets.symmetric(horizontal: 20), child: _categories()),
                    ],
                  ),
                ],
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (!isSmsPermissionActive) ...[_smsOffCard(), const SizedBox(height: 16)],
                    _flowCard(received, spent, fees),
                    const SizedBox(height: 24),
                    Row(
                      children: [
                        const Expanded(
                          child: Text(
                            'Recent transactions',
                            style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
                          ),
                        ),
                        if (transactions.isNotEmpty) TextButton(onPressed: onSeeAll, child: const Text('See all')),
                      ],
                    ),
                    const SizedBox(height: 8),
                    if (transactions.isEmpty)
                      const BrandCard(
                        child: Column(
                          children: [
                            MintIcon(Icons.inbox_outlined, size: 56),
                            SizedBox(height: 14),
                            Text('No transactions yet', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
                            SizedBox(height: 6),
                            Text(
                              'Tap Scan SMS to find M-Pesa, Airtel Money and bank messages on this phone.',
                              textAlign: TextAlign.center,
                              style: TextStyle(color: Brand.muted),
                            ),
                          ],
                        ),
                      )
                    else
                      for (final tx in transactions.take(10)) TransactionListTile(item: tx),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _header(BuildContext context, double netFlow) {
    final hour = DateTime.now().hour;
    final greeting = hour < 12 ? 'Good morning' : (hour < 17 ? 'Good afternoon' : 'Good evening');
    const soft = TextStyle(color: Color(0xCCFFFFFF), fontSize: 13);

    return Padding(
      padding: EdgeInsets.fromLTRB(24, MediaQuery.paddingOf(context).top + 20, 24, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(greeting, style: soft),
                    const SizedBox(height: 2),
                    Text(
                      userName.isEmpty ? 'PesaFlow' : userName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w600),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              RoundButton(icon: Icons.person_outline_rounded, tooltip: 'Account', onPressed: onOpenAccount, onDark: true),
            ],
          ),
          const SizedBox(height: 26),
          const Text('Net flow', style: soft),
          const SizedBox(height: 4),
          Row(
            children: [
              Expanded(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(
                    money.format(netFlow),
                    style: const TextStyle(color: Colors.white, fontSize: 36, fontWeight: FontWeight.w700),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Pill(
                transactions.length == 1 ? '1 record' : '${transactions.length} records',
                background: const Color(0x26FFFFFF),
              ),
            ],
          ),
          const SizedBox(height: 22),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: onDownloadExcel,
                  icon: const Icon(Icons.file_download_outlined, size: 20),
                  label: const Text('Export'),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: Colors.white,
                    backgroundColor: const Color(0x1FFFFFFF),
                    side: const BorderSide(color: Color(0x33FFFFFF)),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: FilledButton.icon(
                  onPressed: isLoading ? null : onScanSms,
                  icon: const Icon(Icons.sync_rounded, size: 20),
                  label: Text(isLoading ? 'Scanning...' : 'Scan SMS'),
                  style: FilledButton.styleFrom(
                    disabledBackgroundColor: const Color(0x99A5F44B),
                    disabledForegroundColor: Brand.ink,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _categories() {
    final entries = categories.entries.toList();
    Widget row(int start) => Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final MapEntry(key: name, value: (label, icon)) in entries.skip(start).take(4))
              Expanded(
                child: InkWell(
                  borderRadius: BorderRadius.circular(16),
                  onTap: () => onOpenCategory(name),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    child: Column(
                      children: [
                        MintIcon(icon, size: 54),
                        const SizedBox(height: 8),
                        Text(
                          label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w500),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        );

    return Material(
      color: Colors.transparent,
      child: BrandCard(
        padding: const EdgeInsets.fromLTRB(12, 18, 12, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Padding(
              padding: EdgeInsets.only(left: 8, bottom: 10),
              child: Text('Categories', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
            ),
            Material(
              color: Colors.transparent,
              child: Column(children: [row(0), const SizedBox(height: 6), row(4)]),
            ),
          ],
        ),
      ),
    );
  }

  Widget _flowCard(double received, double spent, double fees) {
    return BrandCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('Money in and out', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(child: Figure(label: 'Received', value: money.format(received), dot: Brand.lime)),
              const SizedBox(width: 12),
              Expanded(child: Figure(label: 'Spent', value: money.format(spent), dot: Brand.track)),
            ],
          ),
          const SizedBox(height: 16),
          SplitBar(moneyIn: received, moneyOut: spent),
          const SizedBox(height: 16),
          Row(
            children: [
              const Expanded(
                child: Text('Fees, included in spent', style: TextStyle(fontSize: 12, color: Brand.muted)),
              ),
              Pill(money.format(fees)),
            ],
          ),
        ],
      ),
    );
  }

  Widget _smsOffCard() {
    return BrandCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Row(
            children: [
              MintIcon(Icons.sms_outlined, size: 44),
              SizedBox(width: 14),
              Expanded(
                child: Text('SMS reading is off', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
              ),
            ],
          ),
          const SizedBox(height: 12),
          const Text(
            'Turn it on to pick up transactions from your mobile money messages.',
            style: TextStyle(color: Brand.muted),
          ),
          const SizedBox(height: 14),
          SizedBox(
            width: double.infinity,
            child: FilledButton(onPressed: onToggleSmsPermission, child: const Text('Turn on SMS reading')),
          ),
        ],
      ),
    );
  }
}
