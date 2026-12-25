import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../../domain/account.dart';
import '../../../domain/trip_calculator.dart';
import '../../../state/main_currency_controller.dart';
import '../../components/common.dart';
import '../../components/feature_page.dart';
import '../../components/money_amount_text.dart';
import '../../components/segmented_pill.dart';

class TripCalculatorScreen extends StatefulWidget {
  const TripCalculatorScreen({super.key});

  @override
  State<TripCalculatorScreen> createState() => _TripCalculatorScreenState();
}

class _TripCalculatorScreenState extends State<TripCalculatorScreen> {
  final _distance = TextEditingController();
  final _mileage = TextEditingController();
  final _price = TextEditingController();
  final _extra = TextEditingController();
  TripMileageUnit _unit = TripMileageUnit.kmPerLitre;
  bool _roundTrip = false;
  bool _showExtras = false;

  @override
  void dispose() {
    for (final controller in [_distance, _mileage, _price, _extra]) {
      controller.dispose();
    }
    super.dispose();
  }

  double? _number(TextEditingController controller, {bool zero = false}) {
    final value = double.tryParse(controller.text.trim());
    if (value == null ||
        !value.isFinite ||
        value < 0 ||
        (!zero && value == 0)) {
      return null;
    }
    return value;
  }

  void _changeUnit(TripMileageUnit next) {
    if (_unit == next) return;
    FocusScope.of(context).unfocus();
    void convert(
      TextEditingController controller,
      double? value,
      double Function(double) transform,
    ) {
      if (value == null) return;
      final converted = transform(value);
      if (!converted.isFinite) {
        controller.clear();
        return;
      }
      // Keep conversion errors far below practical measurement precision.
      final text = double.parse(converted.toStringAsPrecision(12)).toString();
      controller.text = text.endsWith('.0')
          ? text.substring(0, text.length - 2)
          : text;
    }

    setState(() {
      convert(
        _distance,
        _number(_distance),
        (v) => next.distanceFromKm(_unit.distanceToKm(v)),
      );
      convert(
        _mileage,
        _number(_mileage),
        (v) => next.mileageFromKmPerLitre(_unit.mileageToKmPerLitre(v)),
      );
      convert(
        _price,
        _number(_price, zero: true),
        (v) => next.priceFromLitre(_unit.pricePerLitre(v)),
      );
      _unit = next;
    });
  }

  @override
  Widget build(BuildContext context) {
    final currency = MainCurrencyScope.maybeOf(context);
    final code = currency?.code ?? 'INR';
    final digits = currency?.digits ?? 2;
    final distance = _number(_distance);
    final mileage = _number(_mileage);
    final price = _number(_price, zero: true);
    final extra = parseAccountAmount(_extra.text, digits);
    final extraValid = extra != null && extra >= 0;
    TripCostEstimate? result;
    var tooLarge = false;
    if (distance != null && mileage != null && price != null && extraValid) {
      try {
        result = estimateTripCost(
          distance: distance,
          mileage: mileage,
          pricePerFuelMinor: price * math.pow(10, digits),
          unit: _unit,
          roundTrip: _roundTrip,
          extraCostMinor: extra,
        );
      } on ArgumentError {
        tooLarge = true;
      }
    }
    String money(int amount) =>
        formatAccountMoney(amount, digits: digits, currency: code);
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    return FeaturePage(
      title: 'Trip cost',
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 28),
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        children: [
          MoneyCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SegmentedPill<bool>(
                  segments: const [
                    PillSegment(false, 'One way'),
                    PillSegment(true, 'Round trip'),
                  ],
                  value: _roundTrip,
                  onChanged: (value) {
                    FocusScope.of(context).unfocus();
                    setState(() => _roundTrip = value);
                  },
                ),
                const SizedBox(height: 14),
                _field(
                  _roundTrip ? 'One-way distance' : 'Distance',
                  _distance,
                  suffix: _unit.distanceLabel,
                  error: _distance.text.isNotEmpty && distance == null
                      ? 'Enter a positive distance'
                      : null,
                ),
                if (_roundTrip) ...[
                  const SizedBox(height: 4),
                  Text(
                    'Return distance is included.',
                    style: theme.textTheme.bodySmall?.copyWith(color: muted),
                  ),
                ],
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Mileage unit',
                        style: theme.textTheme.bodySmall,
                      ),
                    ),
                    DropdownButton<TripMileageUnit>(
                      value: _unit,
                      underline: const SizedBox.shrink(),
                      items: [
                        for (final unit in TripMileageUnit.values)
                          DropdownMenuItem(
                            value: unit,
                            child: Text(unit.mileageLabel),
                          ),
                      ],
                      onChanged: (value) {
                        if (value != null) _changeUnit(value);
                      },
                    ),
                  ],
                ),
                _field(
                  'Vehicle mileage',
                  _mileage,
                  suffix: _unit.mileageLabel,
                  error: _mileage.text.isNotEmpty && mileage == null
                      ? 'Enter a positive mileage'
                      : null,
                ),
                const SizedBox(height: 12),
                _field(
                  'Fuel price',
                  _price,
                  prefix: '$code ',
                  suffix: '/ ${_unit.fuelLabel}',
                  error: _price.text.isNotEmpty && price == null
                      ? 'Enter a price of zero or more'
                      : null,
                ),
                const SizedBox(height: 6),
                if (!_showExtras)
                  TextButton.icon(
                    onPressed: () => setState(() => _showExtras = true),
                    icon: const Icon(Icons.add),
                    label: const Text('Add tolls or parking'),
                  )
                else
                  _field(
                    'Tolls & parking (optional)',
                    _extra,
                    prefix: '$code ',
                    error: !extraValid ? 'Enter a valid cost' : null,
                  ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          MoneyCard(
            child: result == null
                ? Text(
                    tooLarge
                        ? 'This trip estimate is too large or too small. Check the inputs.'
                        : 'Enter your trip details to estimate the cost.',
                  )
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Estimated trip cost',
                        style: TextStyle(color: muted),
                      ),
                      const SizedBox(height: 4),
                      MoneyAmountText(
                        money(result.totalCostMinor),
                        style: theme.textTheme.headlineMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                        maxLines: 2,
                      ),
                      const Divider(height: 28),
                      _row(
                        'Fuel required',
                        Text(
                          '${_quantity(result.fuel)} ${_unit.fuelLabel}',
                          textAlign: TextAlign.end,
                        ),
                      ),
                      if (_roundTrip)
                        _row(
                          'Total distance',
                          Text(
                            '${_quantity(result.distance)} ${_unit.distanceLabel}',
                            textAlign: TextAlign.end,
                          ),
                        ),
                      if (result.extraCostMinor > 0)
                        _row(
                          'Fuel cost',
                          MoneyAmountText(
                            money(result.fuelCostMinor),
                            textAlign: TextAlign.end,
                          ),
                        ),
                      if (result.extraCostMinor > 0)
                        _row(
                          'Tolls & parking',
                          MoneyAmountText(
                            money(result.extraCostMinor),
                            textAlign: TextAlign.end,
                          ),
                        ),
                      _row(
                        'Cost per ${_unit.distanceLabel}',
                        MoneyAmountText(
                          money(result.costPerDistanceMinor),
                          textAlign: TextAlign.end,
                        ),
                      ),
                    ],
                  ),
          ),
          const SizedBox(height: 16),
          Text(
            'Estimate uses the same mileage and fuel price across the trip. '
            'Actual cost may vary with driving conditions. Nothing is added to your accounts.',
            style: theme.textTheme.bodySmall?.copyWith(color: muted),
          ),
        ],
      ),
    );
  }

  String _quantity(double value) =>
      value < .001 ? '<0.001' : NumberFormat('#,##0.###').format(value);

  Widget _field(
    String label,
    TextEditingController controller, {
    String? prefix,
    String? suffix,
    String? error,
  }) => TextField(
    controller: controller,
    keyboardType: const TextInputType.numberWithOptions(decimal: true),
    decoration: InputDecoration(
      labelText: label,
      prefixText: prefix,
      suffixText: suffix,
      errorText: error,
    ),
    onChanged: (_) => setState(() {}),
  );

  Widget _row(String label, Widget value) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 6),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(child: Text(label)),
        const SizedBox(width: 12),
        Expanded(
          child: DefaultTextStyle.merge(
            style: const TextStyle(fontWeight: FontWeight.w600),
            child: value,
          ),
        ),
      ],
    ),
  );
}
