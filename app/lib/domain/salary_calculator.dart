enum SalaryBasis {
  hourly('Hourly'),
  daily('Daily'),
  weekly('Weekly'),
  fortnightly('Every 2 weeks'),
  twiceMonthly('Twice a month'),
  fourWeekly('Every 4 weeks'),
  monthly('Monthly'),
  annual('Annual');

  const SalaryBasis(this.label);
  final String label;

  bool get needsHours => this != hourly;
  bool get needsDays => needsHours && this != daily;
  bool get needsWeeks =>
      this == monthly || this == twiceMonthly || this == annual;

  String get payLabel => switch (this) {
    hourly => 'Take-home hourly pay',
    daily => 'Take-home daily pay',
    weekly => 'Take-home weekly pay',
    fortnightly => 'Take-home pay every 2 weeks',
    twiceMonthly => 'Take-home pay per half month',
    fourWeekly => 'Take-home pay every 4 weeks',
    monthly => 'Take-home monthly salary',
    annual => 'Take-home annual salary',
  };
}

/// A hundredth of a day, hour, week or multiplier; avoids binary decimals.
int? salaryQuantity(String input) {
  final value = input.trim();
  if (!RegExp(r'^\d{1,3}(?:\.\d{1,2})?$').hasMatch(value)) return null;
  final parts = value.split('.');
  return int.parse(parts.first) * 100 +
      (parts.length == 2 ? int.parse(parts.last.padRight(2, '0')) : 0);
}

class SalaryEstimate {
  const SalaryEstimate({
    required this.hourly,
    required this.daily,
    required this.weekly,
    required this.monthly,
    required this.annual,
    required this.overtimeMonthly,
    required this.overtimeAnnual,
    required this.grossMonthly,
    required this.grossAnnual,
    required this.netMonthly,
    required this.netAnnual,
  });
  final int hourly, daily, weekly, monthly, annual;
  final int overtimeMonthly, overtimeAnnual, grossMonthly, grossAnnual;
  final int netMonthly, netAnnual;

  /// All pay and deduction inputs and outputs are minor units. Schedule and
  /// multiplier inputs are fixed point: 500 days/week means 5, etc. Rates
  /// are derived from the regular annual gross, not from rounded intermediates.
  static SalaryEstimate? calculate({
    required int pay,
    required SalaryBasis basis,
    required int daysPerWeek,
    required int hoursPerDay,
    required int weeksPerYear,
    int overtimeHoursPerWeek = 0,
    int overtimeMultiplier = 150,
    int monthlyDeductions = 0,
  }) {
    if (pay < 0 ||
        monthlyDeductions < 0 ||
        daysPerWeek <= 0 ||
        daysPerWeek > 700 ||
        hoursPerDay <= 0 ||
        hoursPerDay > 2400 ||
        weeksPerYear <= 0 ||
        weeksPerYear > 5300 ||
        overtimeHoursPerWeek < 0 ||
        overtimeMultiplier <= 0 ||
        daysPerWeek * hoursPerDay + overtimeHoursPerWeek * 100 > 1680000) {
      return null;
    }
    final days = _Ratio(daysPerWeek, 100);
    final hours = _Ratio(hoursPerDay, 100);
    final weeks = _Ratio(weeksPerYear, 100);
    final paidDays = days * weeks;
    final paidHours = paidDays * hours;
    final amount = _Ratio(pay, 1);
    final annual = switch (basis) {
      SalaryBasis.hourly => amount * paidHours,
      SalaryBasis.daily => amount * paidDays,
      SalaryBasis.weekly => amount * weeks,
      SalaryBasis.fortnightly => amount * weeks / _Ratio(2, 1),
      SalaryBasis.twiceMonthly => amount * _Ratio(24, 1),
      SalaryBasis.fourWeekly => amount * weeks / _Ratio(4, 1),
      SalaryBasis.monthly => amount * _Ratio(12, 1),
      SalaryBasis.annual => amount,
    };
    final hourly = annual / paidHours;
    final overtime =
        hourly *
        _Ratio(overtimeHoursPerWeek, 100) *
        weeks *
        _Ratio(overtimeMultiplier, 100);
    final gross = annual + overtime;
    final net = gross - _Ratio(monthlyDeductions, 1) * _Ratio(12, 1);
    final months = _Ratio(12, 1);
    final values = <_Ratio>[
      hourly,
      annual / paidDays,
      annual / weeks,
      annual / months,
      annual,
      overtime / months,
      overtime,
      gross / months,
      gross,
      net / months,
      net,
    ].map((value) => value.rounded()).toList();
    if (values.any((value) => value == null)) return null;
    return SalaryEstimate(
      hourly: values[0]!,
      daily: values[1]!,
      weekly: values[2]!,
      monthly: values[3]!,
      annual: values[4]!,
      overtimeMonthly: values[5]!,
      overtimeAnnual: values[6]!,
      grossMonthly: values[7]!,
      grossAnnual: values[8]!,
      netMonthly: values[9]!,
      netAnnual: values[10]!,
    );
  }
}

/// A take-home wage as an exact hourly ratio. Only schedule inputs relevant
/// to the selected pay period participate. Do not round the hourly rate
/// before estimating paid work minutes (especially for low-wage currencies).
class WorkPayRate {
  const WorkPayRate._(this._hourly);
  final _Ratio _hourly;

  int? get hourlyMinor => _hourly.rounded();

  int? minutesFor(int priceMinor) {
    if (priceMinor < 0) return null;
    final numerator = BigInt.from(priceMinor) * BigInt.from(60) * _hourly.d;
    final minutes = (numerator + _hourly.n - BigInt.one) ~/ _hourly.n;
    if (minutes > BigInt.from(9007199254740991)) return null;
    return minutes.toInt();
  }

  static WorkPayRate? calculate({
    required int? pay,
    required SalaryBasis basis,
    int? hoursPerDay,
    int? daysPerWeek,
    int? weeksPerYear,
  }) {
    if (pay == null || pay <= 0 || pay > 9007199254740991) return null;
    final amount = _Ratio(pay, 1);
    if (!basis.needsHours) return WorkPayRate._(amount);
    if (hoursPerDay == null || hoursPerDay <= 0 || hoursPerDay > 2400)
      return null;
    final hours = _Ratio(hoursPerDay, 100);
    if (!basis.needsDays) return WorkPayRate._(amount / hours);
    if (daysPerWeek == null || daysPerWeek <= 0 || daysPerWeek > 700)
      return null;
    final hoursWeek = hours * _Ratio(daysPerWeek, 100);
    if (!basis.needsWeeks) {
      final periodWeeks = switch (basis) {
        SalaryBasis.fortnightly => 2,
        SalaryBasis.fourWeekly => 4,
        _ => 1,
      };
      return WorkPayRate._(amount / (hoursWeek * _Ratio(periodWeeks, 1)));
    }
    if (weeksPerYear == null || weeksPerYear <= 0 || weeksPerYear > 5300)
      return null;
    final payments = switch (basis) {
      SalaryBasis.monthly => 12,
      SalaryBasis.twiceMonthly => 24,
      _ => 1,
    };
    final hoursYear = hoursWeek * _Ratio(weeksPerYear, 100);
    return WorkPayRate._(amount * _Ratio(payments, 1) / hoursYear);
  }
}

/// Exact decimal ratio. Each displayed estimate is rounded once, half away
/// from zero; these operations never round an intermediate income rate.
class _Ratio {
  _Ratio(int n, int d) : n = BigInt.from(n), d = BigInt.from(d);
  _Ratio._(this.n, this.d);
  final BigInt n, d;
  _Ratio operator *(_Ratio other) => _Ratio._(n * other.n, d * other.d);
  _Ratio operator /(_Ratio other) => _Ratio._(n * other.d, d * other.n);
  _Ratio operator +(_Ratio other) =>
      _Ratio._(n * other.d + other.n * d, d * other.d);
  _Ratio operator -(_Ratio other) =>
      _Ratio._(n * other.d - other.n * d, d * other.d);

  int? rounded() {
    final magnitude = (n.abs() * BigInt.two + d) ~/ (d * BigInt.two);
    if (magnitude > BigInt.from(9007199254740991)) return null;
    return (n.isNegative ? -magnitude : magnitude).toInt();
  }
}
