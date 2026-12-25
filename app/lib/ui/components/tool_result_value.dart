import 'package:flutter/material.dart';

import 'money_amount_text.dart';

/// Result placeholders are presentation only. A real calculated zero keeps
/// the normal money formatting and colour; missing or invalid inputs never
/// silently become zero-valued calculations.
String? toolMoney(int? minor, String Function(int) format) =>
    minor == null ? null : format(minor);

TextStyle? toolResultStyle(
  BuildContext context,
  bool pending,
  TextStyle? style,
) => pending
    ? (style ?? const TextStyle()).copyWith(
        color: Theme.of(context).colorScheme.onSurface.withValues(alpha: .30),
      )
    : style;

MoneyAmountText toolResultMoney(
  BuildContext context,
  String? amount, {
  Key? key,
  TextStyle? style,
  TextAlign? textAlign,
  int? maxLines,
}) => MoneyAmountText(
  amount ?? '00',
  key: key,
  allowBare: amount == null,
  semanticsLabel: amount == null ? 'Not calculated' : null,
  style: toolResultStyle(context, amount == null, style),
  textAlign: textAlign,
  maxLines: maxLines,
);

Text toolResultText(
  BuildContext context,
  String? value, {
  String placeholder = '00',
  TextStyle? style,
  TextAlign? textAlign,
}) => Text(
  value ?? placeholder,
  semanticsLabel: value == null ? 'Not calculated' : null,
  style: toolResultStyle(context, value == null, style),
  textAlign: textAlign,
);
