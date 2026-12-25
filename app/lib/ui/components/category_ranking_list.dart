import 'package:flutter/material.dart';

import 'money_amount_text.dart';

import '../../data/repositories/home_repository.dart';
import '../budgets/budget_widgets.dart';
import 'app_icon.dart';

/// The ranked category list used in Top expenses, Top income, and Account
/// summary. Callers supply their already-scoped totals and drilldown action.
class CategoryRankingList extends StatelessWidget {
  const CategoryRankingList({
    super.key,
    required this.categories,
    required this.format,
    required this.onTap,
    this.total,
    this.title,
  });

  final List<CategorySpend> categories;
  final String Function(int) format;
  final ValueChanged<CategorySpend> onTap;

  /// Null for debts (no share of spending).
  final int? total;
  final String Function(CategorySpend)? title;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 4),
    child: Material(
      type: MaterialType.transparency,
      child: Column(
        children: [
          for (final (i, category) in categories.indexed) ...[
            if (i > 0)
              const Divider(
                height: 1,
                indent: BudgetRow.dividerIndent,
                endIndent: 18,
              ),
            _CategoryRow(
              category: category,
              title: title?.call(category) ?? category.name,
              share: total == null
                  ? null
                  : total == 0
                  ? 0
                  : category.amount / total!,
              amount: format(category.amount),
              onTap: () => onTap(category),
            ),
          ],
        ],
      ),
    ),
  );
}

/// A [BudgetRow] for money going out: the category and what it took, how
/// many transactions that was, and for spending a bar of its share of the
/// month.
class _CategoryRow extends StatelessWidget {
  const _CategoryRow({
    required this.category,
    required this.title,
    this.share,
    required this.amount,
    required this.onTap,
  });
  final CategorySpend category;
  final String title;

  /// Null for debts, which are no part of the month's spending.
  final double? share;
  final String amount;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final percent = ((share ?? 0) * 100).round();
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: BudgetRow.padding,
        child: Row(
          children: [
            AppIcon(category.icon, size: BudgetRow.iconSize),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      MoneyAmountText(
                        amount,
                        style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                  if (share case final share?) ...[
                    const SizedBox(height: 8),
                    BudgetProgressBar(
                      fraction: share,
                      color: Theme.of(context).colorScheme.primary,
                    ),
                    const SizedBox(height: 6),
                  ] else
                    const SizedBox(height: 4),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          '${category.count} ${category.count == 1 ? 'transaction' : 'transactions'}',
                          style: text.bodySmall,
                        ),
                      ),
                      if (share != null)
                        Text(
                          percent == 0 ? '<1%' : '$percent%',
                          style: text.bodySmall,
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
