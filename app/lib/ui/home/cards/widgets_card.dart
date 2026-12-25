import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../components/money_amount_text.dart';

import '../../../data/spend_widgets.dart';
import '../../../data/widget_theme.dart';
import '../../../domain/account.dart';
import '../../../domain/currency_scope.dart';
import '../../components/app_toast.dart';
import '../../components/common.dart';
import '../../theme/app_theme.dart';
import 'home_card.dart';

/// The home screen widgets, each drawn as it looks there. Tapping one opens
/// Android's prompt to add it.
class WidgetsCard extends StatelessWidget {
  const WidgetsCard({super.key, required this.currency, this.figures});

  /// The currency the example figures are shown in.
  final CurrencyScope currency;

  /// What the widgets show now. Example figures when null or not yet counted.
  final ValueListenable<SpendSnapshot?>? figures;

  Future<void> _add(
    BuildContext context,
    HomeWidgetKind kind,
    HomeWidgetSize size,
  ) async {
    if (await SpendWidgets.pin(kind, size) || !context.mounted) return;
    showAppToast(
      context,
      'Press and hold your home screen › Widgets › SimpleMoney',
      duration: const Duration(seconds: 4),
    );
  }

  @override
  Widget build(BuildContext context) => HomeCard(
    padding: const EdgeInsets.symmetric(vertical: 20),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Padding(
          padding: EdgeInsets.symmetric(horizontal: 20),
          child: SectionTitle('Widgets', compact: true),
        ),
        const SizedBox(height: 14),
        // A drag along the strip scrolls it rather than switching tabs.
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: figures == null
              ? _strip(context, null)
              : ValueListenableBuilder<SpendSnapshot?>(
                  valueListenable: figures!,
                  builder: (context, snapshot, _) => _strip(context, snapshot),
                ),
        ),
      ],
    ),
  );

  Widget _strip(BuildContext context, SpendSnapshot? snapshot) => Row(
    children: [
      for (final kind in HomeWidgetKind.values) ...[
        if (kind.index > 0) const SizedBox(width: 16),
        // The 2x2, with the 2x1 and 1x1 stacked beside it.
        Row(
          children: [
            _tile(context, kind, HomeWidgetSize.large, snapshot),
            const SizedBox(width: 8),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _tile(context, kind, HomeWidgetSize.wide, snapshot),
                const SizedBox(height: 8),
                _tile(context, kind, HomeWidgetSize.small, snapshot),
              ],
            ),
          ],
        ),
      ],
    ],
  );

  Widget _tile(
    BuildContext context,
    HomeWidgetKind kind,
    HomeWidgetSize size,
    SpendSnapshot? snapshot,
  ) => Semantics(
    button: true,
    label: 'Add ${kind.title} widget, ${size.label}',
    excludeSemantics: true,
    child: WidgetPreview(
      kind: kind,
      size: size,
      amount: _amount(context, kind, snapshot),
      onTap: () => _add(context, kind, size),
    ),
  );

  /// The widget's figure, as the home screen shows it.
  String _amount(
    BuildContext context,
    HomeWidgetKind kind,
    SpendSnapshot? snapshot,
  ) {
    if (!kind.isSpend) return '';
    if (snapshot == null) {
      // Example figures, in whole units of the currency Home shows.
      final whole = switch (kind) {
        HomeWidgetKind.today => 618,
        HomeWidgetKind.week => 4250,
        _ => 18940,
      };
      return formatAccountMoney(
        whole * math.pow(10, currency.digits).toInt(),
        currency: currency.code,
        digits: currency.digits,
      );
    }
    return snapshot.amount(kind);
  }
}

/// Matches res/layout/spend_widget_*.xml and action_widget_*.xml at [size].
class WidgetPreview extends StatelessWidget {
  const WidgetPreview({
    required this.kind,
    required this.size,
    required this.amount,
    required this.onTap,
  });
  final HomeWidgetKind kind;
  final HomeWidgetSize size;
  bool get large => size == HomeWidgetSize.large;
  final String amount;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    // In the phone's light or dark, as the widget will be, not the app's.
    final theme = Theme.of(context);
    final chrome = theme.extension<AppChrome>();
    final colors = WidgetColors.forLook(
      MediaQuery.platformBrightnessOf(context),
      accentColor: theme.colorScheme.primary,
      black: chrome?.cardBorder != null,
      style: chrome?.style ?? AppStyle.glassy,
    );
    final radius = BorderRadius.circular(large ? 22 : 18);
    return SizedBox(
      width: size == HomeWidgetSize.small ? 60 : 128,
      height: large ? 128 : 60,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: colors.surface,
          borderRadius: radius,
          border: Border.all(color: colors.rim),
        ),
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            onTap: onTap,
            borderRadius: radius,
            // A picture of the widget: the launcher sets its own text size,
            // so the app's text scale stays out of it.
            child: MediaQuery.withNoTextScaling(
              child: kind.isSpend ? _spend(colors) : _action(colors),
            ),
          ),
        ),
      ),
    );
  }

  String get _shortTitle => switch (kind) {
    HomeWidgetKind.today => 'Today',
    HomeWidgetKind.week => 'This week',
    _ => 'This month',
  };

  Widget _mark(WidgetColors colors, double width, double height) => Container(
    width: width,
    height: height,
    decoration: BoxDecoration(
      color: colors.accent,
      borderRadius: BorderRadius.circular(2),
    ),
  );

  Widget _amountText(WidgetColors colors, double size) => FittedBox(
    fit: BoxFit.scaleDown,
    child: MoneyAmountText(
      amount,
      style: TextStyle(
        fontSize: size,
        fontWeight: FontWeight.w600,
        letterSpacing: -.5,
        color: colors.text,
      ),
    ),
  );

  Widget _spend(WidgetColors colors) => switch (size) {
    HomeWidgetSize.wide => _wideSpend(colors),
    HomeWidgetSize.large => Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              _mark(colors, 3, 14),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  _shortTitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 12, color: colors.subtle),
                ),
              ),
            ],
          ),
          Expanded(
            child: Align(
              alignment: Alignment.bottomLeft,
              child: _amountText(colors, 30),
            ),
          ),
        ],
      ),
    ),
    HomeWidgetSize.small => Padding(
      padding: const EdgeInsets.all(6),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          _mark(colors, 12, 3),
          const SizedBox(height: 4),
          Text(
            _shortTitle,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 8, color: colors.subtle),
          ),
          _amountText(colors, 13),
        ],
      ),
    ),
  };

  Widget _wideSpend(WidgetColors colors) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
    child: Row(
      children: [
        _mark(colors, 3, 30),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text(
                _shortTitle,
                maxLines: 1,
                style: TextStyle(fontSize: 10, color: colors.subtle),
              ),
              Flexible(child: _amountText(colors, 18)),
            ],
          ),
        ),
      ],
    ),
  );

  Widget _action(WidgetColors colors) {
    final square = Container(
      width: large ? 44 : 36,
      height: large ? 44 : 36,
      decoration: BoxDecoration(
        color: colors.soft,
        borderRadius: BorderRadius.circular(large ? 14 : 12),
      ),
      child: Icon(
        kind == HomeWidgetKind.scan
            ? Icons.qr_code_scanner_rounded
            : Icons.add_rounded,
        size: large ? 22 : 20,
        color: colors.accentText,
      ),
    );
    if (size == HomeWidgetSize.small) return Center(child: square);
    if (size == HomeWidgetSize.wide) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12),
        child: Row(
          children: [
            square,
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                kind.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: colors.text,
                ),
              ),
            ),
          ],
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          square,
          Expanded(
            child: Align(
              alignment: Alignment.bottomLeft,
              child: Text(
                kind.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                  color: colors.text,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
