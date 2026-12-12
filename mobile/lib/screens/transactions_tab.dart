import 'package:flutter/material.dart';

import '../main.dart';
import '../theme.dart';
import 'transaction_tile.dart';

/// All transactions, with search and filters.
class TransactionsTab extends StatefulWidget {
  final List<TransactionItem> transactions;
  final Future<void> Function() onRefresh;
  final VoidCallback onDownloadExcel;

  /// Filters to start with, when opened from a category or an account
  final String? initialCategory;
  final String? initialProvider;

  const TransactionsTab({
    super.key,
    required this.transactions,
    required this.onRefresh,
    required this.onDownloadExcel,
    this.initialCategory,
    this.initialProvider,
  });

  @override
  State<TransactionsTab> createState() => _TransactionsTabState();
}

class _TransactionsTabState extends State<TransactionsTab> {
  static const _all = 'All';
  static const _banks = 'Banks';
  static const _mobileMoney = ['M-Pesa', 'Airtel Money'];

  String _search = '';
  late String _provider = widget.initialProvider ?? _all;
  late String? _category = widget.initialCategory;

  bool _matches(TransactionItem tx) {
    final query = _search.trim().toLowerCase();
    final matchesSearch = query.isEmpty ||
        [tx.recipient, tx.sender, tx.phone, tx.transactionId, tx.rawText]
            .any((field) => field?.toLowerCase().contains(query) ?? false);
    final matchesProvider = switch (_provider) {
      _all => true,
      _banks => !_mobileMoney.contains(tx.provider),
      final provider => tx.provider == provider,
    };
    return matchesSearch && matchesProvider && (_category == null || tx.category == _category);
  }

  @override
  Widget build(BuildContext context) {
    final shown = widget.transactions.where(_matches).toList();
    final providers = {_all, ..._mobileMoney, _banks, _provider};

    return Scaffold(
      appBar: AppBar(
        title: const Text('Transactions'),
        actions: [
          RoundButton(
            icon: Icons.file_download_outlined,
            tooltip: 'Export to Excel',
            onPressed: widget.onDownloadExcel,
          ),
          const SizedBox(width: 20),
        ],
      ),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 10, 20, 12),
            child: TextField(
              decoration: const InputDecoration(
                hintText: 'Search name, phone or code',
                prefixIcon: Icon(Icons.search_rounded, color: Brand.muted),
              ),
              onChanged: (value) => setState(() => _search = value),
            ),
          ),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: Row(
              spacing: 8,
              children: [
                if (_category != null)
                  InputChip(
                    label: Text(categories[_category]?.$1 ?? _category!),
                    backgroundColor: Brand.lime,
                    shape: const StadiumBorder(),
                    side: BorderSide.none,
                    labelStyle: const TextStyle(color: Brand.ink, fontWeight: FontWeight.w600),
                    deleteIcon: const Icon(Icons.close_rounded, size: 18, color: Brand.ink),
                    deleteButtonTooltipMessage: 'Show all categories',
                    onDeleted: () => setState(() => _category = null),
                  ),
                for (final provider in providers)
                  ChoiceChip(
                    label: Text(provider),
                    selected: provider == _provider,
                    showCheckmark: false,
                    backgroundColor: Colors.white,
                    selectedColor: Brand.ink,
                    shape: const StadiumBorder(),
                    side: BorderSide(color: provider == _provider ? Brand.ink : Brand.line),
                    labelStyle: TextStyle(
                      color: provider == _provider ? Colors.white : Brand.ink,
                      fontWeight: FontWeight.w600,
                    ),
                    onSelected: (_) => setState(() => _provider = provider),
                  ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 8),
            child: Text(
              shown.length == 1 ? '1 transaction' : '${shown.length} transactions',
              style: const TextStyle(color: Brand.muted, fontSize: 13),
            ),
          ),
          Expanded(
            child: RefreshIndicator(
              onRefresh: widget.onRefresh,
              child: ListView.builder(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
                itemCount: shown.isEmpty ? 1 : shown.length,
                itemBuilder: (_, index) => shown.isEmpty
                    ? const Padding(
                        padding: EdgeInsets.only(top: 64),
                        child: Column(
                          children: [
                            MintIcon(Icons.search_off_rounded, size: 56),
                            SizedBox(height: 14),
                            Text('No transactions found', style: TextStyle(fontWeight: FontWeight.w600)),
                          ],
                        ),
                      )
                    : TransactionListTile(item: shown[index]),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
