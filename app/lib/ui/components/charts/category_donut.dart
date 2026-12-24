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
