import 'account.dart';
import 'currency_digits.dart';

/// Typical physical cash face values, in each currency's standard minor
/// units. Notes and coins of the same denomination are combined because
/// either contributes exactly the same value. Not a legal-tender catalogue:
/// regional, rare or newly issued denominations can be added manually.
const _cashPresets = <String, List<int>>{
  'INR': [50000, 20000, 10000, 5000, 2000, 1000, 500, 200, 100, 50],
  'USD': [10000, 5000, 2000, 1000, 500, 200, 100, 50, 25, 10, 5, 1],
  'EUR': [20000, 10000, 5000, 2000, 1000, 500, 200, 100, 50, 20, 10, 5, 2, 1],
  'GBP': [5000, 2000, 1000, 500, 200, 100, 50, 20, 10, 5, 2, 1],
  'AUD': [10000, 5000, 2000, 1000, 500, 200, 100, 50, 20, 10, 5],
  'CAD': [10000, 5000, 2000, 1000, 500, 200, 100, 25, 10, 5],
  'JPY': [10000, 5000, 2000, 1000, 500, 100, 50, 10, 5, 1],
  'CNY': [10000, 5000, 2000, 1000, 500, 100, 50, 10],
  'SGD': [10000, 5000, 1000, 500, 200, 100, 50, 20, 10, 5],
  'AED': [100000, 50000, 20000, 10000, 5000, 2000, 1000, 500, 100, 50, 25],
  'SAR': [
    50000,
    20000,
    10000,
    5000,
    2000,
    1000,
    500,
    200,
    100,
    50,
    25,
    10,
    5,
    1,
  ],
  'QAR': [50000, 20000, 10000, 5000, 1000, 500, 100, 50, 25],
  'KWD': [20000, 10000, 5000, 1000, 500, 250, 100, 50, 20, 10, 5],
  'OMR': [50000, 20000, 10000, 5000, 1000, 500, 100, 50, 25, 10, 5],
  'BHD': [20000, 10000, 5000, 1000, 500, 100, 50, 25, 10, 5],
};

List<int> cashDenominations(String currency, int digits) {
  if (digits < 0 || digits > 3) return [];
  final standardDigits = currencyDigits(currency);
  return [
    for (final minor in _cashPresets[currency] ?? const <int>[])
      if (relabelAmount(minor, standardDigits, digits) case final int value)
        if (value > 0) value,
  ];
}

/// Practical limits also keep multiplication and formatting accurate on web.
const maxCashCount = 999999;
const maxCashMinor = 9999999999999;

/// A blank field counts as zero. Invalid text is never stripped, truncated
/// or interpreted as a different count (for example "-2" becoming "2").
int? parseCashCount(String input) {
  final text = input.trim();
  if (text.isEmpty) return 0;
  if (!RegExp(r'^\d{1,6}$').hasMatch(text)) return null;
  return int.parse(text);
}

int? cashCustomDenomination(String input, int digits) {
  if (digits < 0 || digits > 3) return null;
  final value = parseAccountAmount(input, digits);
  return value != null && value > 0 && value <= maxCashMinor ? value : null;
}

int? cashLineMinor(int faceMinor, int? count) {
  if (faceMinor <= 0 ||
      faceMinor > maxCashMinor ||
      count == null ||
      count < 0 ||
      count > maxCashCount)
    return null;
  if (count != 0 && faceMinor > maxCashMinor ~/ count) return null;
  return faceMinor * count;
}

int? cashTotalMinor(Map<int, int?> counts) {
  var sum = 0;
  for (final row in counts.entries) {
    final value = cashLineMinor(row.key, row.value);
    if (value == null || value > maxCashMinor - sum) return null;
    sum += value;
  }
  return sum;
}
