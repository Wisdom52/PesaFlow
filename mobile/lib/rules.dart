import 'main.dart';

enum RuleKind {
  name('Name'),
  phone('Phone number'),
  account('Account number');

  final String label;

  const RuleKind(this.label);
}

/// Puts every transaction with a certain name, phone number or account number in a category.
class CategoryRule {
  final RuleKind kind;

  /// As the user typed it, for showing
  final String value;
  final String category;

  const CategoryRule({required this.kind, required this.value, required this.category});

  factory CategoryRule.fromJson(Map<String, dynamic> json) => CategoryRule(
        kind: RuleKind.values.byName(json['kind'] as String),
        value: json['value'] as String,
        category: json['category'] as String,
      );

  Map<String, dynamic> toJson() => {'kind': kind.name, 'value': value, 'category': category};

  /// Two rules with the same key match the same transactions
  String get key => '${kind.name}|${normalizeRuleValue(kind, value)}';

  bool matches(TransactionItem item) {
    final wanted = normalizeRuleValue(kind, value);
    bool same(String? field) => field != null && _equal(normalizeRuleValue(kind, field), wanted);
    return switch (kind) {
      RuleKind.name => same(item.recipient) || same(item.sender),
      RuleKind.phone => same(item.phone),
      RuleKind.account => same(item.accountNumber),
    };
  }

  /// Phone numbers in messages may be partly hidden, as in 0712***678
  bool _equal(String a, String b) {
    if (kind != RuleKind.phone) return a == b;
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i] && a[i] != '*' && b[i] != '*') return false;
    }
    return true;
  }
}

/// Makes values comparable: names ignore case and spacing, phone numbers ignore
/// the country code and leading 0, account numbers ignore case and spaces.
String normalizeRuleValue(RuleKind kind, String value) {
  final lower = value.trim().toLowerCase();
  switch (kind) {
    case RuleKind.name:
      return lower.replaceAll(RegExp(r'\s+'), ' ');
    case RuleKind.account:
      return lower.replaceAll(RegExp(r'\s+'), '');
    case RuleKind.phone:
      final digits = lower.replaceAll('x', '*').replaceAll(RegExp(r'[^0-9*]'), '');
      if (digits.startsWith('254')) return digits.substring(3);
      if (digits.startsWith('0')) return digits.substring(1);
      return digits;
  }
}

/// Returns what is wrong with a rule's value, or null if it is fine.
String? ruleValueProblem(RuleKind kind, String value) {
  if (value.trim().isEmpty) return 'Enter a ${kind.label.toLowerCase()}.';
  if (value.trim().length > 60) return 'Use 60 characters at most.';
  if (kind == RuleKind.phone && !RegExp(r'^[17]\d{8}$').hasMatch(normalizeRuleValue(kind, value))) {
    return 'Enter a full phone number, such as 0712 345 678.';
  }
  return null;
}

/// The category the first matching rule gives [item]. Account numbers and phone numbers
/// are more specific than names, so they are checked first.
String? categoryFromRules(TransactionItem item, List<CategoryRule> rules) {
  for (final kind in [RuleKind.account, RuleKind.phone, RuleKind.name]) {
    for (final rule in rules) {
      if (rule.kind == kind && rule.matches(item)) return rule.category;
    }
  }
  return null;
}

/// Puts transactions that have no category in the one their rules give.
/// Categories the user chose are never changed.
List<TransactionItem> applyRules(List<TransactionItem> items, List<CategoryRule> rules) {
  if (rules.isEmpty) return items;
  return [
    for (final item in items)
      switch (item.userCategory == null ? categoryFromRules(item, rules) : null) {
        final category? => item.withUserCategory(category),
        null => item,
      },
  ];
}
