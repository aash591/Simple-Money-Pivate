import 'package:flutter/material.dart';

import '../app_icon.dart';
import 'callout_donut_chart.dart';
import 'chart_data.dart';
import 'chart_palette.dart';

/// Money categories share exactly the same top-five / Others donut, palette,
/// callouts and animation, whether they come from Home or an account.
typedef CategoryChartEntry = ({String name, String? icon, int amount});

class CategoryDonut extends StatelessWidget {
  const CategoryDonut({
    super.key,
    required this.categories,
    required this.total,
    required this.money,
    required this.caption,
  });
  final List<CategoryChartEntry> categories;
  final int total;
  final String Function(int) money;
  final String caption;
  static const named = 5;
  @override
  Widget build(BuildContext context) {
    final palette = ChartPalette.of(context);
    final tail = categories.skip(named);
    return CalloutDonutChart(
      slices: [
        for (final (i, c) in categories.take(named).indexed)
          ChartEntry(
            label: c.name,
            value: c.amount.toDouble(),
            color: palette.series(i),
          ),
        if (tail.isNotEmpty)
          ChartEntry(
            label: 'Others',
            value: tail.fold(0.0, (v, c) => v + c.amount),
            color: palette.other,
          ),
      ],
      centerLabel: money(total),
      centerCaption: caption,
      formatValue: (v) => money(v.round()),
      badgeBuilder: (context, i) => i < named
          ? AppIcon(categories[i].icon)
          : Icon(
              Icons.more_horiz_rounded,
              size: 18,
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
    );
  }
}

/// Dense category breakdown row. Ink and semantics are shared, while callers
/// decide whether opening the matching transaction list is available.
class CategoryBreakdownRow extends StatelessWidget {
  const CategoryBreakdownRow({
    super.key,
    required this.name,
    required this.icon,
    required this.amount,
    required this.total,
    required this.count,
    required this.index,
    required this.money,
    required this.noun,
    this.onTap,
  });
  final String name, noun;
  final String? icon;
  final int amount, total, count, index;
  final String Function(int) money;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = ChartPalette.of(context).series(index);
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Row(
            children: [
              Container(
                width: 40,
                height: 40,
                padding: const EdgeInsets.all(7),
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: color.withValues(alpha: .14),
                ),
                child: icon == null
                    ? Icon(Icons.label_outline_rounded, size: 20, color: color)
                    : AppIcon(icon),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    Text(
                      '${(amount * 100 / total).round()}% of $noun',
                      style: theme.textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    money(amount),
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  Text(
                    '$count ${count == 1 ? 'transaction' : 'transactions'}',
                    style: theme.textTheme.bodySmall,
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
