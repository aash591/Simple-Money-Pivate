import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../domain/account.dart';
import '../../../domain/shopping_calculator.dart';
import '../../../state/main_currency_controller.dart';
import '../../components/common.dart';
import '../../components/app_form_controls.dart';
import '../../components/choice_list_sheet.dart';
import '../../components/feature_page.dart';
import '../../components/tool_result_value.dart';

/// Dedicated calculator entry points share form styling and exact arithmetic.
class DiscountCalculatorScreen extends ShoppingCalculatorScreen {
  const DiscountCalculatorScreen({super.key}) : super(compare: false);
}

class UnitPriceCalculatorScreen extends ShoppingCalculatorScreen {
  const UnitPriceCalculatorScreen({super.key}) : super(compare: true);
}

class ShoppingCalculatorScreen extends StatefulWidget {
  const ShoppingCalculatorScreen({super.key, this.compare = false});
  final bool compare;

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
      title: widget.compare ? 'Compare unit prices' : 'Discount calculator',
      child: ListView(
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 28),
        children: [
          if (widget.compare)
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
            const SizedBox(height: 8),
            if (_taxMode == ShoppingTax.none)
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  icon: const Icon(Icons.add_rounded),
                  label: const Text('Add tax / GST'),
                  onPressed: () => setState(() => _taxMode = ShoppingTax.added),
                ),
              )
            else ...[
              Row(
                children: [
                  Expanded(
                    child: Text('Tax / GST', style: theme.textTheme.titleSmall),
                  ),
                  TextButton(
                    child: const Text('Remove tax'),
                    onPressed: () =>
                        setState(() => _taxMode = ShoppingTax.none),
                  ),
                ],
              ),
              _field(_tax, 'Tax rate', 2, suffix: '%', percent: true),
              const SizedBox(height: 12),
              AppChoiceField<ShoppingTax>(
                label: 'Tax treatment',
                value: _taxMode,
                items: const [
                  ChoiceItem(
                    value: ShoppingTax.included,
                    label: 'Included in original price',
                    icon: Icon(Icons.receipt_long_rounded),
                  ),
                  ChoiceItem(
                    value: ShoppingTax.added,
                    label: 'Added after discount',
                    icon: Icon(Icons.add_rounded),
                  ),
                ],
                onChanged: (value) => setState(() => _taxMode = value),
              ),
              const SizedBox(height: 6),
              Text(
                'Enter the rate from the price tag or receipt.',
                style: theme.textTheme.bodySmall,
              ),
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
            toolResultMoney(
              context,
              toolMoney(result?.total, money),
              style: theme.textTheme.headlineLarge?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 18),
            _moneyRow(
              context,
              'Discount savings',
              toolMoney(result?.savings, money),
            ),
            if (_taxMode != ShoppingTax.none)
              _moneyRow(
                context,
                _taxMode == ShoppingTax.included ? 'Tax included' : 'Tax added',
                toolMoney(result?.tax, money),
              ),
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
            finalResultHeadline(context, result),
            const SizedBox(height: 12),
            if (result == null || result.winner != 0) ...[
              if (result == null || result.savings > 0)
                _moneyRow(
                  context,
                  'You save per ${result?.unit ?? _unitA.comparisonLabel}',
                  toolMoney(result?.savings, money),
                )
              else
                Text(
                  'Savings per ${result.unit} are below the smallest currency unit.',
                  style: theme.textTheme.bodySmall,
                ),
              const Divider(),
            ],
            _moneyRow(
              context,
              'Option A per ${result?.unit ?? _unitA.comparisonLabel}',
              toolMoney(result?.first, money),
            ),
            _moneyRow(
              context,
              'Option B per ${result?.unit ?? _unitB.comparisonLabel}',
              toolMoney(result?.second, money),
            ),
            if (result == null && _unitA.dimension != _unitB.dimension)
              Text(
                'Choose compatible units to compare.',
                style: TextStyle(color: theme.colorScheme.error),
              ),
            if (result != null &&
                result.first == result.second &&
                result.winner != 0)
              Text(
                'Rounded unit prices look the same; comparison uses exact prices.',
                style: theme.textTheme.bodySmall,
              ),
          ],
        ),
      ),
    ];
  }

  Widget finalResultHeadline(
    BuildContext context,
    ShoppingComparison? result,
  ) => toolResultText(
    context,
    result == null
        ? null
        : result.winner == 0
        ? 'Both cost the same'
        : 'Option ${result.winner == 1 ? 'A' : 'B'} is cheaper',
    placeholder: 'Best option',
    style: Theme.of(context).textTheme.titleLarge
        ?.copyWith(fontWeight: FontWeight.w700),
  );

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
        _field(price, 'Total price', digits, suffix: code),
        const SizedBox(height: 12),
        LayoutBuilder(
          builder: (context, constraints) {
            final quantityField = _field(
              quantity,
              'Quantity',
              3,
              positive: true,
            );
            final unitField = AppChoiceField<ShoppingUnit>(
              label: 'Unit',
              value: unit,
              items: [
                for (final u in ShoppingUnit.values)
                  ChoiceItem(
                    value: u,
                    label: u.label,
                    icon: const Icon(Icons.straighten_rounded),
                  ),
              ],
              onChanged: onUnit,
            );
            if (constraints.maxWidth < 288 ||
                MediaQuery.textScalerOf(context).scale(14) > 16) {
              return Column(
                children: [
                  quantityField,
                  const SizedBox(height: 12),
                  unitField,
                ],
              );
            }
            return Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: quantityField),
                const SizedBox(width: 10),
                SizedBox(width: 124, child: unitField),
              ],
            );
          },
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
    return appFormField(
      context,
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
    return InputDecoration(
      labelText: label,
      hintText: hint,
      suffixText: suffix,
      errorText: errorText,
    );
  }

  Widget _moneyRow(BuildContext context, String label, String? value) =>
      Padding(
        padding: const EdgeInsets.symmetric(vertical: 5),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: Text(label)),
            const SizedBox(width: 12),
            Expanded(
              child: toolResultMoney(
                context,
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
