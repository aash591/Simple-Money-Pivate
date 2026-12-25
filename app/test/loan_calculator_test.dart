import 'package:flutter_test/flutter_test.dart';
import 'package:simple_money/domain/loan_calculator.dart';

void main() {
  test('fixed-rate EMI and total interest', () {
    final result = calculateLoan(
      principalMinor: 10000000,
      annualRate: 12,
      months: 12,
    );
    expect(result.monthlyMinor, 888488);
    expect(result.totalMinor, 10661855);
    expect(result.interestMinor, 661855);
    expect(result.paymentCount, 12);
  });

  test('reducing balance and flat rate match the requested loan example', () {
    final reducing = calculateLoan(
      principalMinor: 2000000,
      annualRate: 18,
      months: 24,
    );
    final flat = calculateLoan(
      principalMinor: 2000000,
      annualRate: 18,
      months: 24,
      method: LoanInterestMethod.flatRate,
    );
    expect(reducing.monthlyMinor, 99848);
    expect(reducing.interestMinor, 396357);
    expect(flat.monthlyMinor, 113333);
    expect(flat.interestMinor, 720000);
    expect(flat.totalMinor, 2720000);
    expect(flat.paymentCount, 24);
    expect(
      calculateLoan(
        principalMinor: 100000,
        annualRate: 0,
        months: 3,
        method: LoanInterestMethod.flatRate,
      ).totalMinor,
      100000,
    );
    expect(
      () => calculateLoan(
        principalMinor: 100000,
        annualRate: 10,
        months: 12,
        extraMinor: 100,
        afterPayment: 1,
        method: LoanInterestMethod.flatRate,
      ),
      throwsArgumentError,
    );
  });

  test('zero interest and longer term', () {
    final result = calculateLoan(
      principalMinor: 100000,
      annualRate: 0,
      months: 3,
    );
    expect(result.monthlyMinor, 33333);
    expect(result.totalMinor, 100000);
    expect(result.interestMinor, 0);
    expect(result.paymentCount, 3);
    final longer = calculateLoan(
      principalMinor: 100000,
      annualRate: 10,
      months: 24,
    );
    final shorter = calculateLoan(
      principalMinor: 100000,
      annualRate: 10,
      months: 12,
    );
    expect(longer.monthlyMinor, lessThan(shorter.monthlyMinor));
    expect(longer.interestMinor, greaterThan(shorter.interestMinor));
  });

  test('prepayment reduces interest and term, same monthly EMI', () {
    final base = calculateLoan(
      principalMinor: 10000000,
      annualRate: 12,
      months: 24,
    );
    final revised = calculateLoan(
      principalMinor: 10000000,
      annualRate: 12,
      months: 24,
      extraMinor: 2000000,
      afterPayment: 6,
    );
    expect(revised.monthlyMinor, base.monthlyMinor);
    expect(revised.interestMinor, lessThan(base.interestMinor));
    expect(revised.paymentCount, lessThan(base.paymentCount));
    expect(revised.extraMinor, 2000000);
    expect(revised.totalMinor, 10000000 + revised.interestMinor);
  });

  test('zero-rate prepayment caps extra at balance', () {
    final result = calculateLoan(
      principalMinor: 100000,
      annualRate: 0,
      months: 10,
      extraMinor: 1000000,
      afterPayment: 3,
    );
    expect(result.totalMinor, 100000);
    expect(result.extraMinor, 70000);
    expect(result.paymentCount, 3);
  });

  test('tiny rate and extreme long rate are finite', () {
    final low = calculateLoan(
      principalMinor: 100000,
      annualRate: 0.00000001,
      months: 600,
    );
    expect(low.totalMinor, 100000);
    final high = calculateLoan(
      principalMinor: 1000000,
      annualRate: 100,
      months: 600,
      extraMinor: 1,
      afterPayment: 1,
    );
    expect(high.interestMinor, greaterThanOrEqualTo(0));
    expect(high.paymentCount, lessThanOrEqualTo(600));
    expect(high.paymentCount, greaterThan(1));
  });

  test('invalid input is rejected', () {
    expect(
      () => calculateLoan(principalMinor: 0, annualRate: 0, months: 12),
      throwsArgumentError,
    );
    expect(
      () => calculateLoan(
        principalMinor: 100,
        annualRate: double.nan,
        months: 12,
      ),
      throwsArgumentError,
    );
    expect(
      () => calculateLoan(principalMinor: 100, annualRate: 1, months: 601),
      throwsArgumentError,
    );
    expect(
      () => calculateLoan(
        principalMinor: 100,
        annualRate: 1,
        months: 12,
        extraMinor: 1,
        afterPayment: 12,
      ),
      throwsArgumentError,
    );
  });
}
