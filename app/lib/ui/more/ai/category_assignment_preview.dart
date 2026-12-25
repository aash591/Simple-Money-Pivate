import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../../data/agent/agent_suggestion_repository.dart';
import '../../../domain/account.dart';
import '../../components/app_icon.dart';
import '../../components/common.dart';
import '../../components/feature_page.dart';
import '../../components/money_amount_text.dart';

/// One review card for the full category path and all selected transactions.
/// The snapshot is intentionally used for review, so subsequent ledger edits
/// cannot make an old proposal look as if it was approved for different data.
class CategoryAssignmentPreview extends StatelessWidget {
  const CategoryAssignmentPreview({super.key, required this.suggestion});
  final AgentSuggestion suggestion;

  List<Map> get rows => (suggestion.payload['assignments'] as List).cast<Map>();
  List<Map> get totals => (suggestion.payload['totals'] as List).cast<Map>();
  String get parent => suggestion.payload['parentName'] as String;
  String? get child => suggestion.payload['subcategoryName'] as String?;

  Widget _category(
    BuildContext context,
    String label,
    String? icon,
    bool exists, {
    bool nested = false,
  }) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final applied = suggestion.status == AgentSuggestionStatus.applied;
    return Padding(
      padding: EdgeInsets.fromLTRB(nested ? 24 : 0, 7, 0, 7),
      child: Row(
        children: [
          if (nested) ...[
            Icon(
              Icons.subdirectory_arrow_right_rounded,
              size: 18,
              color: scheme.onSurfaceVariant,
            ),
            const SizedBox(width: 6),
          ],
          AppIcon(icon, size: 32),
          const SizedBox(width: 10),
          Expanded(child: Text(label, style: theme.textTheme.titleSmall)),
          const SizedBox(width: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
            decoration: BoxDecoration(
              color: exists || applied
                  ? scheme.onSurface.withValues(alpha: .07)
                  : scheme.primary.withValues(alpha: .13),
              borderRadius: BorderRadius.circular(14),
            ),
            child: Text(
              applied
                  ? 'Ready'
                  : exists
                  ? 'Existing'
                  : 'New',
              style: theme.textTheme.labelSmall?.copyWith(
                color: exists || applied
                    ? scheme.onSurfaceVariant
                    : scheme.primary,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }

  void _openAll(BuildContext context) => Navigator.of(context).push(
    FeatureRoute<void>(
      FeaturePage(
        title: 'Transactions to categorize',
        child: ListView.separated(
          padding: const EdgeInsets.fromLTRB(18, 12, 18, 28),
          itemCount: rows.length + 1,
          separatorBuilder: (_, i) => i == 0
              ? const SizedBox(height: 12)
              : const Divider(height: 1, indent: 12, endIndent: 12),
          itemBuilder: (context, index) => index == 0
              ? MoneyCard(
                  child: Text(
                    child == null ? parent : '$parent > $child',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                )
              : _AssignmentRow(row: rows[index - 1], expanded: true),
        ),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final applied = suggestion.status == AgentSuggestionStatus.applied;
    final count = rows.length;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            applied ? 'Transactions categorized' : 'Create & categorize',
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 3),
          Text(
            '${count} ${count == 1 ? 'transaction' : 'transactions'} · ${suggestion.payload['type'] == 'income' ? 'Income' : 'Expense'}',
            style: theme.textTheme.bodySmall?.copyWith(
              color: scheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
            decoration: BoxDecoration(
              color: scheme.onSurface.withValues(alpha: .045),
              borderRadius: BorderRadius.circular(18),
            ),
            child: Column(
              children: [
                _category(
                  context,
                  parent,
                  suggestion.payload['parentIcon'] as String?,
                  suggestion.payload['parentId'] != null,
                ),
                if (child != null)
                  _category(
                    context,
                    child!,
                    suggestion.payload['subcategoryIcon'] as String?,
                    suggestion.payload['subcategoryId'] != null,
                    nested: true,
                  ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                flex: 3,
                child: Text(
                  applied ? 'Transactions moved' : 'Transactions to move',
                  style: theme.textTheme.titleSmall,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                flex: 2,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    for (final t in totals)
                      MoneyAmountText(
                        '${formatAccountMoney(t['amountMinor'] as int, currency: t['currency'] as String, digits: t['digits'] as int)}${totals.length > 1 ? ' ${t['currency']}' : ''}',
                        textAlign: TextAlign.end,
                        style: theme.textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          for (final (index, row) in rows.take(3).indexed) ...[
            if (index > 0) const Divider(height: 1),
            _AssignmentRow(row: row),
          ],
          if (count > 3) ...[
            const Divider(height: 1),
            Center(
              child: TextButton(
                onPressed: () => _openAll(context),
                child: Text('View all $count transactions'),
              ),
            ),
          ],
          const SizedBox(height: 5),
          Text(
            applied
                ? 'Undo restores the original categories. New categories stay.'
                : 'Category only. Account balances and all other transaction details stay the same.',
            style: theme.textTheme.bodySmall?.copyWith(
              color: scheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}

class _AssignmentRow extends StatelessWidget {
  const _AssignmentRow({required this.row, this.expanded = false});
  final Map row;
  final bool expanded;
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final amount = formatAccountMoney(
      row['amountMinor'] as int,
      currency: row['currency'] as String,
      digits: row['digits'] as int,
    );
    final date = DateFormat('d MMM yyyy')
        .format(DateTime.fromMillisecondsSinceEpoch(row['date'] as int));
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 9, horizontal: 2),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            flex: 3,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  (row['title'] as String?)?.trim().isNotEmpty == true
                      ? row['title'] as String
                      : row['category'] as String,
                  maxLines: expanded ? null : 1,
                  overflow: expanded ? null : TextOverflow.ellipsis,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  'From: ${row['category']}',
                  maxLines: expanded ? null : 2,
                  overflow: expanded ? null : TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
                if (expanded)
                  Text(
                    '$date · ${row['account']}',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            flex: 2,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                MoneyAmountText(
                  amount,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                  textAlign: TextAlign.end,
                ),
                if (!expanded)
                  Text(
                    date,
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                    textAlign: TextAlign.end,
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
