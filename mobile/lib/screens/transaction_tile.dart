import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../categories.dart';
import '../main.dart';
import '../theme.dart';

/// One transaction in a list. Tapping it shows all its details.
class TransactionListTile extends StatelessWidget {
  final TransactionItem item;
  final CategoryActions? categoryActions;

  /// Shows the time instead of the date, for lists already headed by dates.
  final bool showTime;

  const TransactionListTile({super.key, required this.item, this.categoryActions, this.showTime = false});

  String get _amount => '${item.isIncome ? '+' : '-'}${money.format(item.amount)}';

  Color get _amountColor => item.isIncome ? Brand.green : Brand.ink;

  IconData get _icon => item.isIncome ? Icons.south_west_rounded : Icons.north_east_rounded;

  @override
  Widget build(BuildContext context) {
    final details = [
      if (item.userCategory != null) item.userCategory!,
      item.provider,
      showTime
          ? item.time ?? DateFormat('h:mm a').format(item.createdAt)
          : item.date ?? DateFormat('d/M/yy').format(item.createdAt),
    ].join(' • ');

    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Material(
        color: Colors.white,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(22),
          side: const BorderSide(color: Brand.line),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => _showDetails(context),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Row(
              children: [
                MintIcon(_icon, size: 44),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        item.recipient ?? item.sender ?? item.provider,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 15),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        details,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 12, color: Brand.muted),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 10),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      _amount,
                      style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14, color: _amountColor),
                    ),
                    if (item.fee > 0) ...[
                      const SizedBox(height: 3),
                      Text('Fee ${money.format(item.fee)}', style: const TextStyle(fontSize: 11, color: Brand.muted)),
                    ],
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _chooseCategory(BuildContext context) async {
    final actions = categoryActions!;
    final choice = await pickCategory(context, item, actions);
    if (choice == null || choice.single == item.userCategory || !context.mounted) return;
    Navigator.pop(context); // The details sheet, which still shows the old category
    actions.assign(item, choice.single);
    final category = choice.single;
    if (category == null) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Category removed')));
    } else {
      await offerRule(context, item, category, actions);
    }
  }

  void _showDetails(BuildContext context) {
    final rows = {
      'Type': item.transactionType,
      'Provider': item.provider,
      'Recipient': item.recipient,
      'Sender': item.sender,
      'Phone': item.phone,
      'Account no.': item.accountNumber,
      'Date': item.date == null ? null : '${item.date} ${item.time ?? ''}'.trim(),
      'Fee': money.format(item.fee),
      'Balance after': item.balance == null ? null : money.format(item.balance),
      'Transaction code': item.transactionId,
    };

    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
          child: Column(
            children: [
              MintIcon(_icon, size: 60),
              const SizedBox(height: 14),
              Text(
                _amount,
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 28, fontWeight: FontWeight.w700, color: _amountColor),
              ),
              const SizedBox(height: 10),
              if (categoryActions == null)
                Pill(item.userCategory ?? 'No category', background: Brand.mint, foreground: Brand.deep)
              else
                ActionChip(
                  avatar: Icon(
                    item.userCategory == null ? Icons.add_rounded : Icons.edit_outlined,
                    size: 16,
                    color: Brand.deep,
                  ),
                  label: Text(item.userCategory ?? 'Add category'),
                  tooltip: 'Change category',
                  backgroundColor: Brand.mint,
                  side: BorderSide.none,
                  shape: const StadiumBorder(),
                  labelStyle: const TextStyle(color: Brand.deep, fontWeight: FontWeight.w600),
                  onPressed: () => _chooseCategory(context),
                ),
              const SizedBox(height: 20),
              for (final MapEntry(:key, :value) in rows.entries)
                if (value != null && value.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(key, style: const TextStyle(color: Brand.muted)),
                        const SizedBox(width: 24),
                        Expanded(
                          child: Text(
                            value,
                            textAlign: TextAlign.end,
                            style: const TextStyle(fontWeight: FontWeight.w600),
                          ),
                        ),
                      ],
                    ),
                  ),
              const SizedBox(height: 16),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(color: Brand.field, borderRadius: BorderRadius.circular(20)),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('Original SMS', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
                    const SizedBox(height: 6),
                    Text(
                      item.rawText.isEmpty
                          ? 'Not available. The SMS stays on the phone that received it.'
                          : item.rawText,
                      style: const TextStyle(fontSize: 13, height: 1.45, color: Brand.muted),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
