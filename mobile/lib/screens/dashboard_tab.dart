import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../categories.dart';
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
  final CategoryActions categoryActions;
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
    required this.categoryActions,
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
                      Padding(padding: const EdgeInsets.symmetric(horizontal: 20), child: _categories(context)),
                    ],
                  ),
                ],
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (!isSmsPermissionActive) ...[_turnOnSmsButton(), const SizedBox(height: 16)],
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
                      for (final tx in transactions.take(10)) TransactionListTile(item: tx, categoryActions: categoryActions),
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

  Widget _categories(BuildContext context) {
    final uncategorized = transactions.where((tx) => tx.userCategory == null).length;
    Widget tile(Widget avatar, String label, String? count, VoidCallback onTap) => InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Column(
              children: [
                avatar,
                const SizedBox(height: 8),
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w500),
                ),
                Text(count ?? '', style: const TextStyle(fontSize: 11, color: Brand.muted)),
              ],
            ),
          ),
        );

    final tiles = [
      tile(const CategoryAvatar(null, size: 54), 'No category', '$uncategorized', () => onOpenCategory(noCategory)),
      for (final category in categoryActions.names())
        tile(CategoryAvatar(category, size: 54), category, '${categoryActions.count(category)}',
            () => onOpenCategory(category)),
      tile(const MintIcon(Icons.add_rounded, size: 54), 'New', null, () => createCategory(context, categoryActions)),
    ];

    return Material(
      color: Colors.transparent,
      child: BrandCard(
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Expanded(
                  child: Padding(
                    padding: EdgeInsets.only(left: 8),
                    child: Text('Categories', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                  ),
                ),
                TextButton(onPressed: () => manageCategories(context, categoryActions), child: const Text('Edit')),
              ],
            ),
            for (var start = 0; start < tiles.length; start += 4)
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (var i = start; i < start + 4; i++) Expanded(child: i < tiles.length ? tiles[i] : const SizedBox()),
                ],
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

  Widget _turnOnSmsButton() {
    return SizedBox(
      width: double.infinity,
      child: FilledButton.icon(
        onPressed: onToggleSmsPermission,
        icon: const Icon(Icons.sms_outlined, size: 20),
        label: const Text('Turn on SMS reading'),
      ),
    );
  }
}
