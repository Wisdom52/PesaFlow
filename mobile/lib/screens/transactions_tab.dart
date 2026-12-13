import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../categories.dart';
import '../main.dart';
import '../theme.dart';
import 'transaction_tile.dart';

/// All transactions, newest first under date headings, with search and filters.
class TransactionsTab extends StatefulWidget {
  final List<TransactionItem> transactions;
  final Future<void> Function() onRefresh;
  final VoidCallback onDownloadExcel;

  /// Filters to start with, when opened from a category or an account.
  /// [noCategory] shows transactions that are in no category.
  final String? initialCategory;
  final String? initialProvider;
  final CategoryActions? categoryActions;

  const TransactionsTab({
    super.key,
    required this.transactions,
    required this.onRefresh,
    required this.onDownloadExcel,
    this.initialCategory,
    this.initialProvider,
    this.categoryActions,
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

  /// Shown days, both ends included. Null shows every date.
  DateTimeRange? _dates;
  String? _datesLabel;

  bool _matches(TransactionItem tx) {
    final query = _search.trim().toLowerCase();
    final matchesSearch =
        query.isEmpty ||
        [
          tx.recipient,
          tx.sender,
          tx.phone,
          tx.transactionId,
          tx.rawText,
        ].any((field) => field?.toLowerCase().contains(query) ?? false);
    final matchesProvider = switch (_provider) {
      _all => true,
      _banks => !_mobileMoney.contains(tx.provider),
      final provider => tx.provider == provider,
    };
    final day = dayOf(tx.createdAt);
    final matchesDates = _dates == null || !(day.isBefore(_dates!.start) || day.isAfter(_dates!.end));
    return matchesSearch &&
        matchesProvider &&
        matchesDates &&
        (_category == null || (tx.userCategory ?? noCategory) == _category);
  }

  Future<void> _chooseDates() async {
    final today = dayOf(DateTime.now());
    final thisMonth = DateTime(today.year, today.month);
    final presets = <String, DateTimeRange>{
      'Today': DateTimeRange(start: today, end: today),
      'Yesterday': DateTimeRange(
        start: today.subtract(const Duration(days: 1)),
        end: today.subtract(const Duration(days: 1)),
      ),
      'Last 7 days': DateTimeRange(start: today.subtract(const Duration(days: 6)), end: today),
      'This month': DateTimeRange(start: thisMonth, end: today),
      'Last month': DateTimeRange(
        start: DateTime(today.year, today.month - 1),
        end: thisMonth.subtract(const Duration(days: 1)),
      ),
    };

    final choice = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (sheet) => SafeArea(
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Padding(
                padding: EdgeInsets.fromLTRB(24, 0, 24, 8),
                child: Text('Show transactions from', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
              ),
              for (final label in [...presets.keys, 'Choose dates'])
                ListTile(
                  contentPadding: const EdgeInsets.symmetric(horizontal: 24),
                  leading: Icon(
                    label == 'Choose dates' ? Icons.date_range_rounded : Icons.calendar_today_rounded,
                    color: Brand.green,
                  ),
                  title: Text(label, style: const TextStyle(fontWeight: FontWeight.w600)),
                  trailing: label == _datesLabel ? const Icon(Icons.check_rounded, color: Brand.green) : null,
                  onTap: () => Navigator.pop(sheet, label),
                ),
              const SizedBox(height: 8),
            ],
          ),
        ),
      ),
    );
    if (choice == null || !mounted) return;

    var range = presets[choice];
    var label = choice;
    if (range == null) {
      final dates = widget.transactions.map((tx) => dayOf(tx.createdAt));
      final first = dates.fold(today, (a, b) => b.isBefore(a) ? b : a);
      final picked = await showDateRangePicker(
        context: context,
        firstDate: DateTime(first.year - 1),
        lastDate: today,
        initialDateRange: _dates,
        helpText: 'Show transactions from',
        saveText: 'Show',
      );
      if (picked == null || !mounted) return;
      range = DateTimeRange(start: dayOf(picked.start), end: dayOf(picked.end));
      label = rangeLabel(range);
    }
    setState(() {
      _dates = range;
      _datesLabel = label;
    });
  }

  @override
  Widget build(BuildContext context) {
    final shown = widget.transactions.where(_matches).toList()..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    // Each day's heading, followed by that day's transactions.
    final rows = <Object>[];
    final byDay = <DateTime, List<TransactionItem>>{};
    for (final tx in shown) {
      final day = dayOf(tx.createdAt);
      if (!byDay.containsKey(day)) rows.add(day);
      (byDay[day] ??= []).add(tx);
      rows.add(tx);
    }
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
                _dates == null
                    ? ActionChip(
                        avatar: const Icon(Icons.calendar_month_rounded, size: 18, color: Brand.ink),
                        label: const Text('Any date'),
                        tooltip: 'Filter by date',
                        backgroundColor: Colors.white,
                        shape: const StadiumBorder(),
                        side: const BorderSide(color: Brand.line),
                        labelStyle: const TextStyle(color: Brand.ink, fontWeight: FontWeight.w600),
                        onPressed: _chooseDates,
                      )
                    : InputChip(
                        avatar: const Icon(Icons.calendar_month_rounded, size: 18, color: Brand.ink),
                        label: Text(_datesLabel!),
                        tooltip: 'Change dates',
                        backgroundColor: Brand.lime,
                        shape: const StadiumBorder(),
                        side: BorderSide.none,
                        labelStyle: const TextStyle(color: Brand.ink, fontWeight: FontWeight.w600),
                        deleteIcon: const Icon(Icons.close_rounded, size: 18, color: Brand.ink),
                        deleteButtonTooltipMessage: 'Show all dates',
                        onPressed: _chooseDates,
                        onDeleted: () => setState(() => _dates = _datesLabel = null),
                      ),
                if (_category != null)
                  InputChip(
                    label: Text(_category == noCategory ? 'No category' : _category!),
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
                itemCount: shown.isEmpty ? 1 : rows.length,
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
                    : switch (rows[index]) {
                        final DateTime day => _DayHeader(day: day, items: byDay[day]!, first: index == 0),
                        final row => TransactionListTile(
                          item: row as TransactionItem,
                          categoryActions: widget.categoryActions,
                          showTime: true,
                        ),
                      },
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// The date at the start of [time]'s day.
DateTime dayOf(DateTime time) => DateTime(time.year, time.month, time.day);

/// "Today", "Yesterday", or the date, with the year only when it is not this year.
String dayLabel(DateTime day, {DateTime? now}) {
  final today = dayOf(now ?? DateTime.now());
  if (day == today) return 'Today';
  if (day == today.subtract(const Duration(days: 1))) return 'Yesterday';
  return DateFormat(day.year == today.year ? 'EEE, d MMM' : 'EEE, d MMM yyyy').format(day);
}

/// A short name for a chosen date range, such as "3 Dec – 10 Dec".
String rangeLabel(DateTimeRange range) {
  String short(DateTime d) => DateFormat(d.year == DateTime.now().year ? 'd MMM' : 'd MMM yyyy').format(d);
  return range.start == range.end ? short(range.start) : '${short(range.start)} – ${short(range.end)}';
}

/// A date above that day's transactions, with the money in and out that day.
class _DayHeader extends StatelessWidget {
  final DateTime day;
  final List<TransactionItem> items;
  final bool first;

  const _DayHeader({required this.day, required this.items, required this.first});

  @override
  Widget build(BuildContext context) {
    final received = items.where((tx) => tx.isIncome).fold(0.0, (sum, tx) => sum + tx.amount);
    final spent = items.where((tx) => !tx.isIncome).fold(0.0, (sum, tx) => sum + tx.amount);
    return Padding(
      padding: EdgeInsets.fromLTRB(4, first ? 4 : 12, 4, 10),
      child: Row(
        children: [
          Expanded(
            child: Text(dayLabel(day), style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
          ),
          if (received > 0)
            Text(
              '+${money.format(received)}',
              style: const TextStyle(color: Brand.green, fontSize: 13, fontWeight: FontWeight.w600),
            ),
          if (received > 0 && spent > 0) const SizedBox(width: 10),
          if (spent > 0)
            Text(
              '-${money.format(spent)}',
              style: const TextStyle(color: Brand.muted, fontSize: 13, fontWeight: FontWeight.w600),
            ),
        ],
      ),
    );
  }
}
