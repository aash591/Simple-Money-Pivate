import 'package:flutter/material.dart';

import '../../../data/repositories/home_repository.dart';
import '../../../domain/currency_scope.dart';
import '../../components/charts/charts.dart';
import '../../components/common.dart';
import '../../components/empty_chart_preview.dart';
import 'home_card.dart';

class SpendingCard extends StatelessWidget {
  const SpendingCard({
    super.key,
    required this.data,
    required this.currency,
    required this.onSeeAll,
    this.incoming = false,
  });
  final HomeSummary data;
  final CurrencyScope currency;
  final VoidCallback onSeeAll;
  final bool incoming;
  int get total => incoming ? data.income : data.spent;
  List<CategoryChartEntry> get categories => [
    for (final c in incoming ? data.incomeCategories : data.categories)
      (name: c.name, icon: c.icon, amount: c.amount),
  ];
  @override
  Widget build(BuildContext context) => HomeCard(
    padding: EdgeInsets.zero,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        InkWell(
          onTap: total > 0 ? onSeeAll : null,
          excludeFromSemantics: true,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 20, 20, 14),
            child: SectionTitle(
              compact: true,
              incoming ? 'Top income categories' : 'Top expense categories',
              action: total > 0 ? 'See all' : null,
              onTap: total > 0 ? onSeeAll : null,
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
          child: total == 0
              ? _EmptyDonut(incoming: incoming)
              : CategoryDonut(
                  categories: categories,
                  total: total,
                  money: (v) => homeMoney(v, currency),
                  caption: incoming ? 'received' : 'spent',
                ),
        ),
      ],
    ),
  );
}

/// The donut as it will look, with sample categories, for a month with no
/// spending yet.
class _EmptyDonut extends StatelessWidget {
  const _EmptyDonut({required this.incoming});
  final bool incoming;

  static const _sample = [
    ('Food', 46.0, Icons.restaurant_rounded),
    ('Shopping', 27.0, Icons.shopping_bag_outlined),
    ('Transport', 17.0, Icons.directions_car_outlined),
    ('Bills', 10.0, Icons.receipt_long_outlined),
  ];

  @override
  Widget build(BuildContext context) {
    final palette = ChartPalette.of(context);
    final sample = incoming
        ? [
            ('Salary', 46.0, Icons.work_outline),
            ('Freelance', 27.0, Icons.computer_outlined),
            ('Interest', 17.0, Icons.account_balance_outlined),
            ('Other', 10.0, Icons.savings_outlined),
          ]
        : _sample;
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    return EmptyChartPreview(
      title: incoming ? 'No income this month.' : 'No spending this month.',
      message: incoming
          ? 'Income you add will show up here, by category.'
          : 'Expenses you add will show up here, by category.',
      sample: CalloutDonutChart(
        slices: [
          for (final (i, (name, share, _)) in sample.indexed)
            ChartEntry(label: name, value: share, color: palette.series(i)),
        ],
        centerLabel: homeMoney(0, const SingleCurrency('INR', 2)),
        centerCaption: incoming ? 'received' : 'spent',
        badgeBuilder: (context, i) =>
            Icon(sample[i].$3, size: 18, color: muted),
      ),
    );
  }
}
