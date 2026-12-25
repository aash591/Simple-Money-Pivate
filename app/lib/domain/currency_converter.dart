import '../data/rates/exchange_rates.dart';

/// A quote always comes from one dated table, never a mixture of dates.
class ConverterQuote {
  const ConverterQuote(this.fromRate, this.toRate, this.date);
  final double fromRate, toRate;
  final DateTime date;
  double get rate => toRate / fromRate;

  int? convert(int amount, int fromDigits, int toDigits) =>
      _convertRatio(amount, fromDigits, toDigits, fromRate, toRate);

  static ConverterQuote? best(
    String from,
    String to,
    Iterable<ExchangeRateTable?> tables,
  ) {
    ExchangeRateTable? latest;
    ConverterQuote? best;
    for (final table in tables) {
      if (table == null) continue;
      final a = from == table.base ? 1.0 : table.rates[from];
      final b = to == table.base ? 1.0 : table.rates[to];
      if (a == null ||
          b == null ||
          !a.isFinite ||
          !b.isFinite ||
          a <= 0 ||
          b <= 0 ||
          !(b / a).isFinite ||
          b / a <= 0) {
        continue;
      }
      if (latest != null &&
          (table.date.isBefore(latest.date) ||
              (table.date == latest.date &&
                  !table.fetchedOn.isAfter(latest.fetchedOn)))) {
        continue;
      }
      latest = table;
      best = ConverterQuote(a, b, table.date);
    }
    return best;
  }
}

double? converterManualRate(String input) {
  final text = input.trim();
  if (!RegExp(r'^(?:\d+(?:\.\d*)?|\.\d+)(?:[eE][+-]?\d+)?$').hasMatch(text)) {
    return null;
  }
  final rate = double.tryParse(text);
  if (rate == null ||
      !rate.isFinite ||
      rate <= 0 ||
      !(1 / rate).isFinite ||
      1 / rate <= 0) {
    return null;
  }
  return rate;
}

int? converterAmount(int amount, int fromDigits, int toDigits, double rate) =>
    _convertRatio(amount, fromDigits, toDigits, 1, rate);

/// Decode the provider/manual decimal rates independently so rounding happens
/// exactly once after the ratio. Dividing doubles first would move half-cent
/// boundaries (for example 0.015) to the wrong side of a rounding tie.
(BigInt, BigInt) _fraction(double value) {
  final parts = value.toString().toLowerCase().split('e');
  final mantissa = parts.first.split('.');
  final fraction = mantissa.length == 2 ? mantissa[1] : '';
  final exponent = parts.length == 2 ? int.parse(parts[1]) : 0;
  final numerator = BigInt.parse('${mantissa.first}$fraction');
  final scale = fraction.length - exponent;
  return scale >= 0
      ? (numerator, BigInt.from(10).pow(scale))
      : (numerator * BigInt.from(10).pow(-scale), BigInt.one);
}

int? _convertRatio(
  int amount,
  int fromDigits,
  int toDigits,
  double fromRate,
  double toRate,
) {
  if (!fromRate.isFinite ||
      !toRate.isFinite ||
      fromRate <= 0 ||
      toRate <= 0 ||
      fromDigits < 0 ||
      fromDigits > 4 ||
      toDigits < 0 ||
      toDigits > 4) {
    return null;
  }
  final (fromN, fromD) = _fraction(fromRate);
  final (toN, toD) = _fraction(toRate);
  final numerator =
      BigInt.from(amount).abs() * BigInt.from(10).pow(toDigits) * toN * fromD;
  final denominator = BigInt.from(10).pow(fromDigits) * fromN * toD;
  var result =
      (numerator * BigInt.two + denominator) ~/ (denominator * BigInt.two);
  if (amount < 0) result = -result;
  // Keep the integer exact on both native and web builds.
  final max = BigInt.from(9007199254740991);
  if (result.abs() > max) return null;
  return result.toInt();
}
