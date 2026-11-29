import 'package:flutter/material.dart';

import '../../../data/repositories/home_repository.dart';
import '../../../domain/currency_scope.dart';
import '../../components/app_icon.dart';
import '../../components/charts/charts.dart';
import '../../components/common.dart';
import '../../components/empty_chart_preview.dart';
import 'home_card.dart';

/// The month's spending by category as a pie, with the full ranking a tap
/// away on its own screen.
class SpendingCard extends StatelessWidget {
  const SpendingCard({
    super.key,
    required this.data,
    required this.currency,
    required this.onSeeAll,
  });
  final HomeSummary data;
  final CurrencyScope currency;

  /// Opens every category, ranked.
  final VoidCallback onSeeAll;

  String _amount(double value) => homeMoney(value.round(), currency);

  /// The five biggest categories keep a hue of their own; the tail folds into
  /// one grey "Others", so no two categories ever share a colour. The query
  /// already returns them biggest first, so index i here is category i.
  static const _named = 5;

  List<ChartEntry> _segments(BuildContext context) {
    final palette = ChartPalette.of(context);
    final rest = data.categories.skip(_named);
    return [
      for (final (i, c) in data.categories.take(_named).indexed)
        ChartEntry(
          label: c.name,
          value: c.amount + .0,
          color: palette.series(i),
        ),
      if (rest.isNotEmpty)
        ChartEntry(
          label: 'Others',
          value: rest.fold(0.0, (sum, c) => sum + c.amount),
          color: palette.other,
        ),
    ];
  }

  Widget _badge(BuildContext context, int index) => index < _named
      ? AppIcon(data.categories[index].icon)
      : Icon(
          Icons.more_horiz_rounded,
          size: 18,
          color: Theme.of(context).colorScheme.onSurfaceVariant,
        );

  @override
  Widget build(BuildContext context) => HomeCard(
    // The title strip pads itself, so a tap anywhere along it counts.
    padding: EdgeInsets.zero,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        InkWell(
          onTap: data.spent > 0 ? onSeeAll : null,
          // The chevron inside is the button screen readers announce.
          excludeFromSemantics: true,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 20, 20, 14),
            child: SectionTitle(
              compact: true,
              'Top expense categories',
              action: data.spent > 0 ? 'See all' : null,
              onTap: data.spent > 0 ? onSeeAll : null,
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
          child: data.spent == 0
              ? const _EmptyDonut()
              : CalloutDonutChart(
                  slices: _segments(context),
                  centerLabel: homeMoney(data.spent, currency),
                  centerCaption: 'spent',
                  formatValue: _amount,
                  badgeBuilder: _badge,
                ),
        ),
      ],
    ),
  );
}

/// The donut as it will look, with sample categories, for a month with no
/// spending yet.
class _EmptyDonut extends StatelessWidget {
  const _EmptyDonut();

  static const _sample = [
    ('Food', 46.0, Icons.restaurant_rounded),
    ('Shopping', 27.0, Icons.shopping_bag_outlined),
    ('Transport', 17.0, Icons.directions_car_outlined),
    ('Bills', 10.0, Icons.receipt_long_outlined),
  ];

  @override
  Widget build(BuildContext context) {
    final palette = ChartPalette.of(context);
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    return EmptyChartPreview(
      title: 'No spending this month.',
      message: 'Expenses you add will show up here, by category.',
      sample: CalloutDonutChart(
        slices: [
          for (final (i, (name, share, _)) in _sample.indexed)
            ChartEntry(label: name, value: share, color: palette.series(i)),
        ],
        centerLabel: homeMoney(0, const SingleCurrency('INR', 2)),
        centerCaption: 'spent',
        badgeBuilder: (context, i) =>
            Icon(_sample[i].$3, size: 18, color: muted),
      ),
    );
  }
}
