import 'package:flutter/material.dart';

import 'main.dart';
import 'rules.dart';
import 'theme.dart';

/// Filter value for transactions the user has not put in a category
const noCategory = '';

const maxCategoryLength = 30;

/// The user's own categories, and what can be done with them.
/// The functions read the app's current state, so open sheets stay up to date.
class CategoryActions {
  /// Sorted by name
  final List<String> Function() names;
  final int Function(String category) count;
  final void Function(TransactionItem item, String? category) assign;

  /// Returns what is wrong with the name, or null once the category is added
  final String? Function(String name) add;
  /// Also deletes the category's rules
  final void Function(String category) delete;

  final List<CategoryRule> Function() rules;

  /// Adds [rule], replacing one that matches the same transactions, and applies it to
  /// transactions with no category. Returns how many it put in a category.
  final int Function(CategoryRule rule) addRule;
  final void Function(CategoryRule rule) deleteRule;

  const CategoryActions({
    required this.names,
    required this.count,
    required this.assign,
    required this.add,
    required this.delete,
    required this.rules,
    required this.addRule,
    required this.deleteRule,
  });
}

/// Returns what is wrong with [name], or null if it can be a new category.
String? categoryNameProblem(String name, Iterable<String> existing) {
  if (name.isEmpty) return 'Enter a name.';
  if (name.length > maxCategoryLength) return 'Use $maxCategoryLength characters at most.';
  if (existing.any((c) => c.toLowerCase() == name.toLowerCase())) return 'You already have this category.';
  return null;
}

/// A category's first letter in a circle
class CategoryAvatar extends StatelessWidget {
  final String? category;
  final double size;

  const CategoryAvatar(this.category, {super.key, this.size = 48});

  @override
  Widget build(BuildContext context) {
    final name = category;
    if (name == null || name.isEmpty) return MintIcon(Icons.label_off_outlined, size: size);
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: const BoxDecoration(color: Brand.mint, shape: BoxShape.circle),
      child: Text(
        name.characters.first.toUpperCase(),
        style: TextStyle(fontSize: size * 0.4, fontWeight: FontWeight.w700, color: Brand.deep),
      ),
    );
  }
}

/// Asks for a new category's name and adds it. Returns the name, or null if cancelled.
Future<String?> createCategory(BuildContext context, CategoryActions actions) =>
    showDialog<String>(context: context, builder: (_) => _NewCategoryDialog(actions));

class _NewCategoryDialog extends StatefulWidget {
  final CategoryActions actions;

  const _NewCategoryDialog(this.actions);

  @override
  State<_NewCategoryDialog> createState() => _NewCategoryDialogState();
}

class _NewCategoryDialogState extends State<_NewCategoryDialog> {
  // Owned here, so it lives until the dialog has finished closing
  final _name = TextEditingController();
  String? _problem;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _save() {
    final name = _name.text.trim();
    final problem = widget.actions.add(name);
    if (problem == null) {
      Navigator.pop(context, name);
    } else {
      setState(() => _problem = problem);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: Colors.white,
      surfaceTintColor: Colors.transparent,
      title: const Text('New category'),
      content: TextField(
        key: const Key('categoryName'),
        controller: _name,
        autofocus: true,
        maxLength: maxCategoryLength,
        textCapitalization: TextCapitalization.sentences,
        onSubmitted: (_) => _save(),
        decoration: InputDecoration(hintText: 'For example, Rent or Food', errorText: _problem),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        FilledButton(key: const Key('saveCategory'), onPressed: _save, child: const Text('Add')),
      ],
    );
  }
}

/// Lets the user put [item] in a category. Returns the choice in a list, so that
/// "no category" can be told apart from closing the sheet, which returns null.
Future<List<String?>?> pickCategory(BuildContext context, TransactionItem item, CategoryActions actions) {
  return showModalBottomSheet<List<String?>>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (context) {
      Widget option(String? category, String title) {
        final selected = item.userCategory == category;
        return ListTile(
          leading: CategoryAvatar(category, size: 40),
          title: Text(title, style: const TextStyle(fontWeight: FontWeight.w600)),
          trailing: selected ? const Icon(Icons.check_rounded, color: Brand.green) : null,
          onTap: () => Navigator.pop(context, [category]),
        );
      }

      return SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.only(bottom: 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Padding(
                padding: EdgeInsets.fromLTRB(24, 0, 24, 8),
                child: Text('Category', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700)),
              ),
              option(null, 'No category'),
              for (final category in actions.names()) option(category, category),
              ListTile(
                leading: const MintIcon(Icons.add_rounded, size: 40),
                title: const Text('New category', style: TextStyle(fontWeight: FontWeight.w600, color: Brand.green)),
                onTap: () async {
                  final name = await createCategory(context, actions);
                  if (name != null && context.mounted) Navigator.pop(context, [name]);
                },
              ),
            ],
          ),
        ),
      );
    },
  );
}

/// Add and delete categories
Future<void> manageCategories(BuildContext context, CategoryActions actions) {
  return showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (context) => StatefulBuilder(
      builder: (context, setState) {
        Future<void> delete(String category) async {
          final count = actions.count(category);
          final confirmed = await showDialog<bool>(
            context: context,
            builder: (context) => AlertDialog(
              backgroundColor: Colors.white,
              surfaceTintColor: Colors.transparent,
              title: Text('Delete $category?'),
              content: Text(
                '${count == 0 ? 'No transactions are in this category.' : 'Its ${count == 1 ? 'transaction' : '$count transactions'} will have no category.'}'
                '${actions.rules().any((rule) => rule.category == category) ? ' Its rules are deleted too.' : ''}'
                ' No transactions are deleted.',
              ),
              actions: [
                TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
                TextButton(
                  onPressed: () => Navigator.pop(context, true),
                  style: TextButton.styleFrom(foregroundColor: Brand.danger),
                  child: const Text('Delete'),
                ),
              ],
            ),
          );
          if (confirmed ?? false) {
            actions.delete(category);
            setState(() {});
          }
        }

        final names = actions.names();
        return SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.only(bottom: 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Padding(
                  padding: EdgeInsets.fromLTRB(24, 0, 24, 8),
                  child: Text('Your categories', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700)),
                ),
                if (names.isEmpty)
                  const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 24, vertical: 8),
                    child: Text(
                      'You have no categories yet. Add some, then put transactions in them from their details.',
                      style: TextStyle(color: Brand.muted),
                    ),
                  ),
                for (final category in names)
                  ListTile(
                    leading: CategoryAvatar(category, size: 40),
                    title: Text(category, style: const TextStyle(fontWeight: FontWeight.w600)),
                    subtitle: Text(_countText(actions.count(category))),
                    trailing: IconButton(
                      icon: const Icon(Icons.delete_outline_rounded),
                      tooltip: 'Delete $category',
                      onPressed: () => delete(category),
                    ),
                  ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(24, 12, 24, 0),
                  child: FilledButton.icon(
                    onPressed: () async {
                      await createCategory(context, actions);
                      setState(() {});
                    },
                    icon: const Icon(Icons.add_rounded, size: 20),
                    label: const Text('New category'),
                  ),
                ),
                const Padding(
                  padding: EdgeInsets.fromLTRB(24, 28, 24, 4),
                  child: Text('Automatic rules', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700)),
                ),
                const Padding(
                  padding: EdgeInsets.fromLTRB(24, 0, 24, 8),
                  child: Text(
                    'New transactions that match a rule go straight into its category. '
                    'Categories you choose yourself are never changed.',
                    style: TextStyle(color: Brand.muted),
                  ),
                ),
                for (final rule in actions.rules())
                  ListTile(
                    leading: const MintIcon(Icons.bolt_rounded, size: 40),
                    title: Text(rule.value, style: const TextStyle(fontWeight: FontWeight.w600)),
                    subtitle: Text('${rule.kind.label} → ${rule.category}'),
                    trailing: IconButton(
                      icon: const Icon(Icons.delete_outline_rounded),
                      tooltip: 'Delete rule for ${rule.value}',
                      onPressed: () {
                        actions.deleteRule(rule);
                        setState(() {});
                      },
                    ),
                  ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(24, 8, 24, 0),
                  child: OutlinedButton.icon(
                    onPressed: names.isEmpty
                        ? null
                        : () async {
                            await showDialog<void>(context: context, builder: (_) => _NewRuleDialog(actions));
                            setState(() {});
                          },
                    icon: const Icon(Icons.bolt_rounded, size: 20),
                    label: Text(names.isEmpty ? 'Add a category first' : 'New rule'),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    ),
  );
}

String _countText(int count) => count == 1 ? '1 transaction' : '$count transactions';

String _movedText(int count, String category) =>
    count == 0 ? '' : ' ${count == 1 ? '1 other transaction' : '$count other transactions'} moved to $category.';

/// After [item] was put in [category], offers to do the same for future transactions like it.
Future<void> offerRule(BuildContext context, TransactionItem item, String category, CategoryActions actions) async {
  final name = item.recipient ?? item.sender;
  final options = [
    if (name != null && name.isNotEmpty) CategoryRule(kind: RuleKind.name, value: name, category: category),
    // A partly hidden number can still match, but is not useful as a rule
    if (item.phone != null && ruleValueProblem(RuleKind.phone, item.phone!) == null)
      CategoryRule(kind: RuleKind.phone, value: item.phone!, category: category),
    if (item.accountNumber != null && item.accountNumber!.isNotEmpty)
      CategoryRule(kind: RuleKind.account, value: item.accountNumber!, category: category),
  ];
  void moved() => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Moved to $category')));
  if (options.isEmpty) return moved();

  final rule = await showModalBottomSheet<CategoryRule>(
    context: context,
    showDragHandle: true,
    useSafeArea: true,
    builder: (context) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Padding(
            padding: EdgeInsets.fromLTRB(24, 0, 24, 4),
            child: Text('Do this automatically?', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700)),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
            child: Text('Put transactions in $category from now on when they have:',
                style: const TextStyle(color: Brand.muted)),
          ),
          for (final option in options)
            ListTile(
              leading: const MintIcon(Icons.bolt_rounded, size: 40),
              title: Text(option.value, style: const TextStyle(fontWeight: FontWeight.w600)),
              subtitle: Text(option.kind.label),
              onTap: () => Navigator.pop(context, option),
            ),
          ListTile(
            leading: const MintIcon(Icons.close_rounded, size: 40),
            title: const Text('No, just this one', style: TextStyle(fontWeight: FontWeight.w600)),
            onTap: () => Navigator.pop(context),
          ),
          const SizedBox(height: 8),
        ],
      ),
    ),
  );
  if (!context.mounted) return;
  if (rule == null) return moved();
  final count = actions.addRule(rule);
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(content: Text('Moved to $category. Rule added.${_movedText(count, category)}')),
  );
}

class _NewRuleDialog extends StatefulWidget {
  final CategoryActions actions;

  const _NewRuleDialog(this.actions);

  @override
  State<_NewRuleDialog> createState() => _NewRuleDialogState();
}

class _NewRuleDialogState extends State<_NewRuleDialog> {
  final _value = TextEditingController();
  RuleKind _kind = RuleKind.name;
  late String _category = widget.actions.names().first;
  String? _problem;

  @override
  void dispose() {
    _value.dispose();
    super.dispose();
  }

  void _save() {
    final value = _value.text.trim();
    final problem = ruleValueProblem(_kind, value);
    if (problem != null) return setState(() => _problem = problem);
    final moved = widget.actions.addRule(CategoryRule(kind: _kind, value: value, category: _category));
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('Rule added.${_movedText(moved, _category).replaceFirst(' other', '')}')),
    );
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: Colors.white,
      surfaceTintColor: Colors.transparent,
      title: const Text('New rule'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text('When a transaction has this', style: TextStyle(color: Brand.muted)),
            const SizedBox(height: 8),
            DropdownButtonFormField<RuleKind>(
              key: const Key('ruleKind'),
              initialValue: _kind,
              items: [for (final kind in RuleKind.values) DropdownMenuItem(value: kind, child: Text(kind.label))],
              onChanged: (kind) => setState(() {
                _kind = kind!;
                _problem = null;
              }),
            ),
            const SizedBox(height: 12),
            TextField(
              key: const Key('ruleValue'),
              controller: _value,
              keyboardType: _kind == RuleKind.phone ? TextInputType.phone : TextInputType.text,
              textCapitalization: _kind == RuleKind.name ? TextCapitalization.characters : TextCapitalization.none,
              decoration: InputDecoration(
                hintText: switch (_kind) {
                  RuleKind.name => 'For example, KPLC PREPAID',
                  RuleKind.phone => 'For example, 0712 345 678',
                  RuleKind.account => 'For example, 12345678',
                },
                errorText: _problem,
                errorMaxLines: 2,
              ),
            ),
            const SizedBox(height: 16),
            const Text('put it in', style: TextStyle(color: Brand.muted)),
            const SizedBox(height: 8),
            DropdownButtonFormField<String>(
              key: const Key('ruleCategory'),
              initialValue: _category,
              items: [
                for (final name in widget.actions.names()) DropdownMenuItem(value: name, child: Text(name)),
              ],
              onChanged: (category) => setState(() => _category = category!),
            ),
            if (_kind == RuleKind.account) ...[
              const SizedBox(height: 12),
              const Text(
                'M-Pesa messages show the account number you paid to, not the paybill number.',
                style: TextStyle(fontSize: 12, color: Brand.muted),
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        FilledButton(key: const Key('saveRule'), onPressed: _save, child: const Text('Add')),
      ],
    );
  }
}
