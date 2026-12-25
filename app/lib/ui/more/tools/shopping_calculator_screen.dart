import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../domain/account.dart';
import '../../../domain/shopping_calculator.dart';
import '../../../state/main_currency_controller.dart';
import '../../components/common.dart';
import '../../components/feature_page.dart';
import '../../components/money_amount_text.dart';
import '../../components/segmented_pill.dart';
import '../../theme/sheet_colors.dart';

class ShoppingCalculatorScreen extends StatefulWidget {
  const ShoppingCalculatorScreen({super.key});

  @override
  State<ShoppingCalculatorScreen> createState() =>
      _ShoppingCalculatorScreenState();
}

class _ShoppingCalculatorScreenState extends State<ShoppingCalculatorScreen> {
  final _price = TextEditingController();
  final _discount = TextEditingController();
  final _tax = TextEditingController();
  final _priceA = TextEditingController();
  final _quantityA = TextEditingController();
  final _priceB = TextEditingController();
  final _quantityB = TextEditingController();
  ShoppingTax _taxMode = ShoppingTax.none;
  ShoppingUnit _unitA = ShoppingUnit.item, _unitB = ShoppingUnit.item;
  bool _compare = false;

  @override
  void dispose() {
    for (final c in [
      _price,
      _discount,
      _tax,
      _priceA,
      _quantityA,
      _priceB,
      _quantityB,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  int? _optional(TextEditingController controller, int digits) =>
      controller.text.trim().isEmpty
      ? 0
      : shoppingDecimal(controller.text, digits);

  @override
  Widget build(BuildContext context) {
    final currency = MainCurrencyScope.maybeOf(context);
    final code = currency?.code ?? 'INR';
    final digits = currency?.digits ?? 2;
    String money(int value) =>
        formatAccountMoney(value, digits: digits, currency: code);
    return FeaturePage(
      title: 'Shopping calculator',
      child: ListView(
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 28),
        children: [
          SegmentedPill<bool>(
            segments: const [
              PillSegment(false, 'Discount & tax'),
              PillSegment(true, 'Unit price'),
            ],
            value: _compare,
            onChanged: (value) {
              FocusScope.of(context).unfocus();
              setState(() => _compare = value);
            },
          ),
          const SizedBox(height: 16),
          if (_compare)
            ..._comparison(context, digits, code, money)
          else
            ..._sale(context, digits, code, money),
        ],
      ),
    );
  }

  List<Widget> _sale(
    BuildContext context,
    int digits,
    String code,
    String Function(int) money,
  ) {
    final result = ShoppingPrice.calculate(
      price: shoppingDecimal(_price.text, digits),
      discount: _optional(_discount, 2),
      taxRate: _optional(_tax, 2),
      mode: _taxMode,
    );
    final theme = Theme.of(context);
    return [
      MoneyCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _field(_price, 'Original price', digits, suffix: code),
            const SizedBox(height: 14),
            _field(_discount, 'Discount', 2, suffix: '%', percent: true),
            const SizedBox(height: 18),
            Text('Sales tax / GST', style: theme.textTheme.titleSmall),
            const SizedBox(height: 8),
            DropdownButtonFormField<ShoppingTax>(
              initialValue: _taxMode,
              isExpanded: true,
              decoration: _decoration(context),
              items: const [
                DropdownMenuItem(
                  value: ShoppingTax.none,
                  child: Text('No tax'),
                ),
                DropdownMenuItem(
                  value: ShoppingTax.included,
                  child: Text('Included in price'),
                ),
                DropdownMenuItem(
                  value: ShoppingTax.added,
                  child: Text('Added to price'),
                ),
              ],
              onChanged: (value) => setState(() => _taxMode = value!),
            ),
            if (_taxMode != ShoppingTax.none) ...[
              const SizedBox(height: 14),
              _field(_tax, 'Tax rate', 2, suffix: '%', percent: true),
            ],
          ],
        ),
      ),
      const SizedBox(height: 16),
      MoneyCard(
        featured: true,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Final price', style: theme.textTheme.titleMedium),
            const SizedBox(height: 6),
            if (result == null)
              Text(
                'Enter valid prices and percentages to calculate.',
                style: theme.textTheme.bodyMedium,
              )
            else ...[
              MoneyAmountText(
                money(result.total),
                style: theme.textTheme.headlineLarge?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 18),
              _moneyRow(context, 'Discount savings', money(result.savings)),
              if (_taxMode != ShoppingTax.none)
                _moneyRow(context, 'Price before tax', money(result.net)),
              if (_taxMode != ShoppingTax.none)
                _moneyRow(context, 'Tax', money(result.tax)),
            ],
          ],
        ),
      ),
    ];
  }

  List<Widget> _comparison(
    BuildContext context,
    int digits,
    String code,
    String Function(int) money,
  ) {
    final result = ShoppingComparison.calculate(
      priceA: shoppingDecimal(_priceA.text, digits),
      quantityA: shoppingDecimal(_quantityA.text, 3),
      unitA: _unitA,
      priceB: shoppingDecimal(_priceB.text, digits),
      quantityB: shoppingDecimal(_quantityB.text, 3),
      unitB: _unitB,
    );
    final theme = Theme.of(context);
    return [
      _offer(
        context,
        'Option A',
        _priceA,
        _quantityA,
        _unitA,
        (u) => setState(() => _unitA = u),
        digits,
        code,
      ),
      const SizedBox(height: 12),
      _offer(
        context,
        'Option B',
        _priceB,
        _quantityB,
        _unitB,
        (u) => setState(() => _unitB = u),
        digits,
        code,
      ),
      const SizedBox(height: 16),
      MoneyCard(
        featured: true,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Best value', style: theme.textTheme.titleMedium),
            const SizedBox(height: 8),
            if (result == null)
              Text(
                _unitA.dimension != _unitB.dimension
                    ? 'Choose compatible units to compare.'
                    : 'Enter both prices and positive quantities.',
                style: theme.textTheme.bodyMedium,
              )
            else ...[
              Text(
                result.winner == 0
                    ? 'Both cost the same'
                    : 'Option ${result.winner == 1 ? 'A' : 'B'} is cheaper',
                style: theme.textTheme.titleLarge?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 12),
              _moneyRow(context, 'A / ${result.unit}', money(result.first)),
              _moneyRow(context, 'B / ${result.unit}', money(result.second)),
              if (result.first == result.second && result.winner != 0)
                const Text(
                  'Rounded unit prices look the same; comparison uses exact prices.',
                ),
            ],
          ],
        ),
      ),
    ];
  }

  Widget _offer(
    BuildContext context,
    String title,
    TextEditingController price,
    TextEditingController quantity,
    ShoppingUnit unit,
    ValueChanged<ShoppingUnit> onUnit,
    int digits,
    String code,
  ) => MoneyCard(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(title, style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 12),
        _field(price, '$title price', digits, suffix: code),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: _field(quantity, '$title quantity', 3, positive: true),
            ),
            const SizedBox(width: 10),
            SizedBox(
              width: 84,
              child: DropdownButtonFormField<ShoppingUnit>(
                initialValue: unit,
                isExpanded: true,
                decoration: _decoration(context, label: 'Unit'),
                items: ShoppingUnit.values
                    .map(
                      (u) => DropdownMenuItem(value: u, child: Text(u.label)),
                    )
                    .toList(),
                onChanged: (value) => onUnit(value!),
              ),
            ),
          ],
        ),
      ],
    ),
  );

  Widget _field(
    TextEditingController controller,
    String label,
    int digits, {
    String? suffix,
    bool percent = false,
    bool positive = false,
  }) {
    final value = shoppingDecimal(controller.text, digits);
    final invalid =
        controller.text.isNotEmpty &&
        (value == null ||
            (percent && value > 10000) ||
            (positive && value <= 0));
    return TextField(
      controller: controller,
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      textInputAction: TextInputAction.done,
      inputFormatters: [LengthLimitingTextInputFormatter(15)],
      decoration: _decoration(
        context,
        label: label,
        hint: '0',
        suffix: suffix,
        errorText: invalid
            ? (percent
                  ? 'Use 0–100%'
                  : positive
                  ? 'Enter a positive quantity'
                  : 'Enter a valid amount')
            : null,
      ),
      onChanged: (_) => setState(() {}),
    );
  }

  InputDecoration _decoration(
    BuildContext context, {
    String? label,
    String? hint,
    String? suffix,
    String? errorText,
  }) {
    final colors = SheetColors.of(context);
    OutlineInputBorder border(Color color, [double width = 1]) =>
        OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: color, width: width),
        );
    return InputDecoration(
      labelText: label,
      hintText: hint,
      suffixText: suffix,
      errorText: errorText,
      floatingLabelBehavior: FloatingLabelBehavior.always,
      isDense: true,
      filled: true,
      fillColor: colors.card,
      contentPadding: const EdgeInsets.fromLTRB(12, 15, 12, 14),
      border: border(colors.outline),
      enabledBorder: border(colors.outline),
      focusedBorder: border(colors.primary, 1.5),
    );
  }

  Widget _moneyRow(BuildContext context, String label, String value) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 5),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(child: Text(label)),
        const SizedBox(width: 12),
        Expanded(
          child: MoneyAmountText(
            value,
            textAlign: TextAlign.end,
            style: Theme.of(context).textTheme.bodyLarge
                ?.copyWith(fontWeight: FontWeight.w600),
          ),
        ),
      ],
    ),
  );
}
