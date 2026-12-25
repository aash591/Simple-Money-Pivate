/// Shopping calculations use integer currency minor units and exact ratios.
enum ShoppingTax { none, included, added }

enum ShoppingUnit {
  item('items', 'item', 'count', 1),
  gram('g', 'kg', 'mass', 1),
  kilogram('kg', 'kg', 'mass', 1000),
  millilitre('ml', 'L', 'volume', 1),
  litre('L', 'L', 'volume', 1000);

  const ShoppingUnit(
    this.label,
    this.comparisonLabel,
    this.dimension,
    this.factor,
  );
  final String label, comparisonLabel, dimension;
  final int factor;
}

/// Reads a nonnegative fixed-point decimal without binary floating rounding.
/// Empty fields and excess fractional digits are intentionally invalid.
int? shoppingDecimal(String raw, int digits) {
  final value = raw.trim();
  if (!RegExp(r'^(?:\d+|\d*\.\d+|\d+\.)$').hasMatch(value)) return null;
  final parts = value.split('.');
  final fraction = parts.length == 2 ? parts[1] : '';
  if (fraction.length > digits || parts[0].length > 9) return null;
  final scale = BigInt.from(10).pow(digits);
  final whole = BigInt.tryParse(parts[0].isEmpty ? '0' : parts[0]);
  if (whole == null) return null;
  return (whole * scale +
          BigInt.parse(
            fraction.padRight(digits, '0').isEmpty
                ? '0'
                : fraction.padRight(digits, '0'),
          ))
      .toInt();
}

int _round(BigInt numerator, BigInt denominator) =>
    ((numerator * BigInt.two + denominator) ~/ (denominator * BigInt.two))
        .toInt();

class ShoppingPrice {
  const ShoppingPrice(this.savings, this.net, this.tax, this.total);
  final int savings, net, tax, total;

  static ShoppingPrice? calculate({
    required int? price,
    required int? discount,
    required int? taxRate,
    required ShoppingTax mode,
  }) {
    if (price == null ||
        price < 0 ||
        discount == null ||
        discount < 0 ||
        discount > 10000 ||
        (mode != ShoppingTax.none &&
            (taxRate == null || taxRate < 0 || taxRate > 10000)))
      return null;
    final rate = BigInt.from(mode == ShoppingTax.none ? 0 : taxRate!);
    final base = BigInt.from(10000);
    final savings = _round(BigInt.from(price) * BigInt.from(discount), base);
    final discounted = price - savings;
    final tax = _round(
      BigInt.from(discounted) * rate,
      base + (mode == ShoppingTax.included ? rate : BigInt.zero),
    );
    return mode == ShoppingTax.included
        ? ShoppingPrice(savings, discounted - tax, tax, discounted)
        : ShoppingPrice(savings, discounted, tax, discounted + tax);
  }
}

class ShoppingComparison {
  const ShoppingComparison(
    this.first,
    this.second,
    this.winner,
    this.unit,
    this.savings,
  );
  final int first, second;

  /// Unit-price difference rounded once, from the exact unrounded rates.
  final int savings;

  /// 0 = equal, 1 = first is cheaper, 2 = second is cheaper.
  final int winner;
  final String unit;

  static ShoppingComparison? calculate({
    required int? priceA,
    required int? quantityA,
    required ShoppingUnit unitA,
    required int? priceB,
    required int? quantityB,
    required ShoppingUnit unitB,
  }) {
    if (priceA == null ||
        priceB == null ||
        priceA < 0 ||
        priceB < 0 ||
        quantityA == null ||
        quantityB == null ||
        quantityA <= 0 ||
        quantityB <= 0 ||
        unitA.dimension != unitB.dimension)
      return null;
    final qa = BigInt.from(quantityA) * BigInt.from(unitA.factor);
    final qb = BigInt.from(quantityB) * BigInt.from(unitB.factor);
    // Quantity inputs have three decimal places; convert to one displayed unit.
    final scale = BigInt.from(unitA == ShoppingUnit.item ? 1000 : 1000000);
    final pa = BigInt.from(priceA), pb = BigInt.from(priceB);
    final maxSafe = BigInt.from(9007199254740991);
    if (pa * scale > maxSafe * qa || pb * scale > maxSafe * qb) return null;
    final difference = pa * qb - pb * qa;
    final comparison = difference.compareTo(BigInt.zero);
    return ShoppingComparison(
      _round(pa * scale, qa),
      _round(pb * scale, qb),
      comparison == 0
          ? 0
          : comparison < 0
          ? 1
          : 2,
      unitA.comparisonLabel,
      _round(difference.abs() * scale, qa * qb),
    );
  }
}
