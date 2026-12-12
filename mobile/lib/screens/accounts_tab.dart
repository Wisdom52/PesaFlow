import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../main.dart';
import '../theme.dart';

/// One card for each mobile money or bank account found in the messages.
class AccountsTab extends StatelessWidget {
  /// Newest first
  final List<TransactionItem> transactions;
  final ValueChanged<String> onOpenProvider;

  const AccountsTab({super.key, required this.transactions, required this.onOpenProvider});

  @override
  Widget build(BuildContext context) {
    final byProvider = <String, List<TransactionItem>>{};
    for (final tx in transactions) {
      byProvider.putIfAbsent(tx.provider, () => []).add(tx);
    }

    return Scaffold(
      appBar: AppBar(title: const Text('Accounts')),
      body: byProvider.isEmpty
          ? const Center(
              child: Padding(
                padding: EdgeInsets.all(32),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    MintIcon(Icons.account_balance_wallet_outlined, size: 56),
                    SizedBox(height: 14),
                    Text('No accounts yet', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
                    SizedBox(height: 6),
                    Text(
                      'Scan your SMS messages to find your accounts.',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: Brand.muted),
                    ),
                  ],
                ),
              ),
            )
          : ListView(
              padding: const EdgeInsets.fromLTRB(20, 10, 20, 8),
              children: [
                for (final MapEntry(key: provider, value: items) in byProvider.entries)
                  Padding(padding: const EdgeInsets.only(bottom: 16), child: _card(provider, items)),
              ],
            ),
    );
  }

  Widget _card(String provider, List<TransactionItem> items) {
    double moneyIn = 0;
    double moneyOut = 0;
    double fees = 0;
    double? balance;
    for (final tx in items) {
      balance ??= tx.balance;
      if (tx.isIncome) {
        moneyIn += tx.amount;
      } else {
        moneyOut += tx.amount + tx.fee;
        fees += tx.fee;
      }
    }
    final isMobileMoney = provider == 'M-Pesa' || provider == 'Airtel Money';

    return BrandCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              MintIcon(isMobileMoney ? Icons.phone_android_rounded : Icons.account_balance_outlined),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(provider, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
                    const SizedBox(height: 2),
                    Text(
                      '${items.length} ${items.length == 1 ? 'transaction' : 'transactions'} • '
                      '${isMobileMoney ? 'Mobile money' : 'Bank'}',
                      style: const TextStyle(fontSize: 12, color: Brand.muted),
                    ),
                  ],
                ),
              ),
              RoundButton(
                icon: Icons.north_east_rounded,
                tooltip: 'Show $provider transactions',
                onPressed: () => onOpenProvider(provider),
              ),
            ],
          ),
          const SizedBox(height: 18),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 12,
            children: [
              Expanded(child: Figure(label: 'Balance', value: balance == null ? 'Unknown' : money.format(balance))),
              Expanded(child: Figure(label: 'In', value: money.format(moneyIn), dot: Brand.lime)),
              Expanded(child: Figure(label: 'Out', value: money.format(moneyOut), dot: Brand.track)),
            ],
          ),
          const SizedBox(height: 16),
          SplitBar(moneyIn: moneyIn, moneyOut: moneyOut),
          const SizedBox(height: 16),
          Row(
            children: [
              const Text('Fees', style: TextStyle(fontSize: 12, color: Brand.muted)),
              const SizedBox(width: 8),
              Pill(money.format(fees)),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Since ${DateFormat('d MMM yyyy').format(items.last.createdAt)}',
                  textAlign: TextAlign.end,
                  style: const TextStyle(fontSize: 12, color: Brand.muted),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
