import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../state/main_currency_controller.dart';

/// A formatted amount split into its sign, currency prefix, whole digits and
/// fractional digits. Formatting, rounding and grouping remain in the
/// existing domain formatter; this is presentation only.
class MoneyAmountParts {
  const MoneyAmountParts(this.sign, this.prefix, this.whole, this.fraction);

  final String sign, prefix, whole, fraction;

  static final _pattern = RegExp(
    r'^((?:[\u2248=]\s*)?[+\-\u2212]?\s*)([\u20b9$\u20ac\u00a3\u00a5]\s*|[A-Z]{3}\s+)?([+\-\u2212]?[0-9][0-9,]*)(\.[0-9]+)?$',
    unicode: true,
  );
  static final _code = RegExp(r'^[A-Z]{3}$');
  static final _separator = RegExp(r'\s+(?:\+|\u2192|\u2248|/)\s+');

  static MoneyAmountParts? parse(String value, {bool allowBare = false}) {
    final match = _pattern.firstMatch(value);
    if (match == null || (!allowBare && match.group(2) == null)) return null;
    return MoneyAmountParts(
      match.group(1) ?? '',
      match.group(2) ?? '',
      match.group(3)!,
      match.group(4) ?? '',
    );
  }

  static (MoneyAmountParts, String)? _displayPart(
    String value, {
    bool allowBare = false,
  }) {
    final exact = parse(value, allowBare: allowBare);
    if (exact != null) return (exact, '');
    // Gain percentage, recurring units, and the currency of a quoted asset.
    final detail = RegExp(
      r'^(.+?)(\s+\([+\-\u2212]?[0-9]+(?:\.[0-9]+)?%\)|/[A-Za-z][A-Za-z0-9 ]*|\s+in [A-Z]{3})$',
      unicode: true,
    ).firstMatch(value);
    if (detail == null) return null;
    final part = parse(detail.group(1)!);
    return part == null ? null : (part, detail.group(2)!);
  }

  /// Multiple amounts in one value (e.g. a transfer or a multi-currency
  /// debt) always keep their currency prefixes.
  static List<(MoneyAmountParts, String)>? group(
    String value, {
    bool allowBare = false,
  }) {
    final exact = _displayPart(value, allowBare: allowBare);
    if (exact != null) return [exact];
    final separators = _separator.allMatches(value).toList();
    if (separators.isEmpty) return null;
    final result = <(MoneyAmountParts, String)>[];
    var start = 0;
    for (final separator in separators) {
      final part = _displayPart(value.substring(start, separator.start));
      if (part == null) return null;
      result.add((part.$1, part.$2 + separator.group(0)!));
      start = separator.end;
    }
    final last = _displayPart(value.substring(start));
    if (last == null) return null;
    return [...result, last];
  }

  /// Known symbols are always visible. A textual ISO code is unnecessary
  /// when it names the sole currency currently used by the ledger.
  /// Keep it if the scope is unknown, the amount is explicitly foreign,
  /// or this value presents a mix of currencies.
  String displayPrefix(BuildContext context, {bool forceCode = false}) {
    final code = prefix.trim();
    if (forceCode || !_code.hasMatch(code)) return prefix;
    final currency = MainCurrencyScope.maybeOf(context);
    if (currency == null || currency.multipleCurrencies) return prefix;
    final active = {
      ...currency.accounts.accounts.map((a) => a.currency),
      ...currency.extraCurrencies(),
    };
    final single = active.length == 1 ? active.single : currency.code;
    return single == code ? '' : prefix;
  }

  String display(BuildContext context, {bool forceCode = false}) =>
      '$sign${displayPrefix(context, forceCode: forceCode)}$whole$fraction';
}

/// Shared size/colour rules for all monetary amounts. Compact list rows keep
/// the symbol and fraction legible while a large hero uses the more distinct
/// hierarchy of the reference design.
abstract final class MoneyAmountTypography {
  static TextStyle whole(TextStyle style) =>
      (style.fontSize ?? 14) >= 24 &&
          (style.fontWeight ?? FontWeight.w400).index < FontWeight.w700.index
      ? style.copyWith(fontWeight: FontWeight.w700)
      : style;
  static double prefixTop(TextStyle whole) => (whole.fontSize ?? 14) * .11;

  static TextStyle prefix(TextStyle whole) {
    final size = whole.fontSize ?? 14;
    return whole.copyWith(
      fontSize: math.min(size, math.max(10.0, size * (size < 22 ? .68 : .48))),
      letterSpacing: 0,
      height: 1.1,
    );
  }

  static TextStyle fraction(TextStyle whole) {
    final size = whole.fontSize ?? 14;
    final color = whole.color;
    return whole.copyWith(
      fontSize: size * (size < 22 ? .78 : .62),
      letterSpacing: (whole.letterSpacing ?? 0) * .6,
      color: color?.withValues(alpha: color.a * .72),
    );
  }
}

/// Text-compatible monetary display. Ordinary values passed through shared
/// detail rows are left unchanged. A standalone formatted amount gets a
/// raised symbol (or currency code), prominent whole digits, and smaller,
/// quieter decimal digits. It renders with the same accessibility label as
/// the underlying full amount.
class MoneyAmountText extends Text {
  const MoneyAmountText(
    super.data, {
    super.key,
    super.style,
    super.strutStyle,
    super.textAlign,
    super.textDirection,
    super.locale,
    super.softWrap,
    super.overflow,
    super.textScaler,
    super.maxLines,
    super.semanticsLabel,
    super.semanticsIdentifier,
    super.textWidthBasis,
    super.textHeightBehavior,
    super.hyphens,
    super.selectionColor,
    this.allowBare = false,
    this.suffixStyle,
  });

  /// For known numeric amount displays whose currency is labelled separately.
  final bool allowBare;
  final TextStyle? suffixStyle;

  /// Reuses exactly the same monetary spans inside a mixed amount comparison
  /// that has its own colour, captions, or semantic label.
  static List<InlineSpan> styledSpans(
    BuildContext context,
    String value, {
    TextStyle? style,
    bool allowBare = false,
    bool forceCode = false,
    TextStyle? suffixStyle,
  }) {
    final group = MoneyAmountParts.group(value, allowBare: allowBare);
    if (group == null) return [TextSpan(text: value, style: style)];
    return _compose(
      context,
      group,
      wholeStyle: MoneyAmountTypography.whole(
        DefaultTextStyle.of(context).style.merge(style),
      ),
      forceCode: forceCode,
      suffixStyle: suffixStyle,
    );
  }

  static List<InlineSpan> _compose(
    BuildContext context,
    List<(MoneyAmountParts, String)> group, {
    required TextStyle wholeStyle,
    bool forceCode = false,
    TextStyle? suffixStyle,
  }) {
    final prefixStyle = MoneyAmountTypography.prefix(wholeStyle);
    final fractionStyle = MoneyAmountTypography.fraction(wholeStyle);
    final spans = <InlineSpan>[];
    for (final (parts, separator) in group) {
      if (parts.sign.isNotEmpty)
        spans.add(TextSpan(text: parts.sign, style: wholeStyle));
      final prefix = parts.displayPrefix(
        context,
        forceCode: forceCode || group.length > 1,
      );
      if (prefix.isNotEmpty) {
        // WidgetSpan's top alignment aligns the smaller glyph with the top of
        // the large line, rather than lowering it to the number's baseline.
        // Flutter scales the inline widget with the containing paragraph.
        spans.add(
          WidgetSpan(
            alignment: PlaceholderAlignment.top,
            style: wholeStyle,
            child: Padding(
              padding: EdgeInsets.only(
                top: MoneyAmountTypography.prefixTop(wholeStyle),
                right: prefix.endsWith(' ') ? 0 : 1,
              ),
              child: RichText(
                text: TextSpan(text: prefix, style: prefixStyle),
                textScaler: TextScaler.noScaling,
              ),
            ),
          ),
        );
      }
      spans.add(TextSpan(text: parts.whole, style: wholeStyle));
      if (parts.fraction.isNotEmpty) {
        spans.add(TextSpan(text: parts.fraction, style: fractionStyle));
      }
      if (separator.isNotEmpty)
        spans.add(
          TextSpan(
            text: separator,
            style: group.length == 1 ? suffixStyle ?? wholeStyle : wholeStyle,
          ),
        );
    }
    return spans;
  }

  @override
  Widget build(BuildContext context) {
    final value = data!;
    final group = MoneyAmountParts.group(value, allowBare: allowBare);
    if (group == null) return super.build(context);
    final wholeStyle = MoneyAmountTypography.whole(
      DefaultTextStyle.of(context).style.merge(style),
    );
    final spans = _compose(
      context,
      group,
      wholeStyle: wholeStyle,
      suffixStyle: suffixStyle,
    );
    return Text.rich(
      TextSpan(children: spans),
      style: wholeStyle,
      strutStyle: strutStyle,
      textAlign: textAlign,
      textDirection: textDirection,
      locale: locale,
      softWrap: softWrap,
      overflow: overflow,
      textScaler: textScaler,
      maxLines: maxLines,
      semanticsLabel: semanticsLabel ?? value,
      semanticsIdentifier: semanticsIdentifier,
      textWidthBasis: textWidthBasis,
      textHeightBehavior: textHeightBehavior,
      hyphens: hyphens,
      selectionColor: selectionColor,
    ).build(context);
  }
}
