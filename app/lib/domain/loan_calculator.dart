import 'dart:math' as math;

enum LoanInterestMethod { reducingBalance, flatRate }

/// Fixed-rate loan estimates. Calculations retain fractional
/// minor units until the outputs are rounded so displayed EMI rounding does
/// not introduce a fictitious balloon payment.
class LoanCalculatorEstimate {
  const LoanCalculatorEstimate({
    required this.monthlyMinor,
    required this.totalMinor,
    required this.interestMinor,
    required this.paymentCount,
    this.extraMinor = 0,
  });
  final int monthlyMinor, totalMinor, interestMinor, paymentCount, extraMinor;
}

LoanCalculatorEstimate calculateLoan({
  required int principalMinor,
  required double annualRate,
  required int months,
  LoanInterestMethod method = LoanInterestMethod.reducingBalance,
  int extraMinor = 0,
  int? afterPayment,
}) {
  if (principalMinor <= 0 ||
      principalMinor > 1000000000000 ||
      !annualRate.isFinite ||
      annualRate < 0 ||
      annualRate > 100 ||
      months < 1 ||
      months > 600 ||
      extraMinor < 0 ||
      (method == LoanInterestMethod.flatRate && extraMinor > 0) ||
      (extraMinor > 0 &&
          (afterPayment == null ||
              afterPayment < 1 ||
              afterPayment >= months))) {
    throw ArgumentError('Enter valid loan terms and extra payment.');
  }
  // Flat/add-on interest is charged on the original principal for the
  // entire agreed term. Prepayment rebates depend on the lender's contract
  // and are intentionally not estimated for this method.
  if (method == LoanInterestMethod.flatRate) {
    final interest = principalMinor * (annualRate / 1200) * months;
    final total = principalMinor + interest;
    final rounded = total.round();
    return LoanCalculatorEstimate(
      monthlyMinor: (total / months).round(),
      totalMinor: rounded,
      interestMinor: rounded - principalMinor,
      paymentCount: months,
    );
  }
  final rate = annualRate / 1200;
  // Present value of n monthly payments. Recurrence avoids cancellation for
  // very small rates and growth overflow for large rates/long durations.
  final present = List<double>.filled(months + 1, 0);
  for (var i = 1; i <= months; i++) {
    present[i] = (present[i - 1] + 1) / (1 + rate);
  }
  final emi = principalMinor / present[months];
  var total = emi * months;
  var count = months;
  var extra = 0.0;
  if (extraMinor > 0) {
    final month = afterPayment!;
    final remaining = emi * present[months - month];
    extra = math.min(extraMinor.toDouble(), remaining);
    total = emi * month + extra;
    var reduction = extra;
    count = month;
    for (var i = month; i < months; i++) {
      // Balance without prepayment, minus accumulated reduction. This avoids
      // unstable forward amortization when the balance initially barely falls.
      final due =
          math.max(0.0, emi * present[months - i] - reduction) * (1 + rate);
      if (due <= 1e-7) break;
      total += math.min(emi, due);
      count++;
      if (due <= emi + 1e-7) break;
      reduction *= 1 + rate;
    }
  }
  final roundedTotal = math.max(principalMinor, total.round());
  return LoanCalculatorEstimate(
    monthlyMinor: emi.round(),
    totalMinor: roundedTotal,
    interestMinor: roundedTotal - principalMinor,
    paymentCount: count,
    extraMinor: extra.round(),
  );
}
