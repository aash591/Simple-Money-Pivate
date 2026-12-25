import 'dart:math' as math;

enum SavingsFrequency {
  daily,
  weekly,
  monthly;

  String get label => switch (this) {
    daily => 'Daily',
    weekly => 'Weekly',
    monthly => 'Monthly',
  };
}

/// All money values are integer minor units. A ceiling ensures that a rounded
/// contribution never leaves the goal short.
const maxSavingsMinor = 9000000000000;

int _ceilDiv(int amount, int divisor) =>
    amount ~/ divisor + (amount % divisor == 0 ? 0 : 1);

DateTime savingsDate(DateTime value) =>
    DateTime.utc(value.year, value.month, value.day);

/// Month anniversaries keep the original day, clamping only for short months.
DateTime _monthAfter(DateTime start, int offset) {
  final first = DateTime.utc(start.year, start.month + offset);
  final days = DateTime.utc(first.year, first.month + 1, 0).day;
  return DateTime.utc(first.year, first.month, math.min(start.day, days));
}

class SavingsGoal {
  SavingsGoal({required this.goalMinor, this.savedMinor = 0}) {
    if (goalMinor <= 0 ||
        goalMinor > maxSavingsMinor ||
        savedMinor < 0 ||
        savedMinor > maxSavingsMinor) {
      throw ArgumentError(
        'Enter a positive goal and a nonnegative saved amount.',
      );
    }
  }

  final int goalMinor, savedMinor;

  int get remainingMinor => math.max(0, goalMinor - savedMinor);
  bool get reached => remainingMinor == 0;
  double get progress => math.min(1.0, savedMinor / goalMinor);
}

class SavingsDeadlineEstimate {
  const SavingsDeadlineEstimate({
    required this.daysLeft,
    required this.dailyDeposits,
    required this.weeklyDeposits,
    required this.monthlyDeposits,
    required this.dailyMinor,
    required this.weeklyMinor,
    required this.monthlyMinor,
  });

  final int daysLeft, dailyDeposits, weeklyDeposits, monthlyDeposits;
  final int dailyMinor, weeklyMinor, monthlyMinor;
}

/// Deposits start after today, then fall at each full interval (a calendar
/// month for monthly deposits). If a deadline is between intervals, one final
/// deposit is scheduled on that deadline. For today, one deposit can be made.
SavingsDeadlineEstimate estimateSavingsByDate({
  required SavingsGoal goal,
  required DateTime today,
  required DateTime deadline,
}) {
  final start = savingsDate(today);
  final end = savingsDate(deadline);
  if (end.isBefore(start)) {
    throw ArgumentError('Choose today or a future date.');
  }
  final days = end.difference(start).inDays;
  final daily = math.max(1, days);
  final weekly = math.max(1, _ceilDiv(days, 7));
  var monthly = (end.year - start.year) * 12 + end.month - start.month;
  if (_monthAfter(start, monthly).isBefore(end)) monthly++;
  monthly = math.max(1, monthly);
  final remaining = goal.remainingMinor;
  return SavingsDeadlineEstimate(
    daysLeft: days,
    dailyDeposits: daily,
    weeklyDeposits: weekly,
    monthlyDeposits: monthly,
    dailyMinor: _ceilDiv(remaining, daily),
    weeklyMinor: _ceilDiv(remaining, weekly),
    monthlyMinor: _ceilDiv(remaining, monthly),
  );
}

class SavingsContributionEstimate {
  const SavingsContributionEstimate({
    required this.deposits,
    required this.lastDepositMinor,
    required this.completionDate,
  });

  final int deposits, lastDepositMinor;

  /// Null for exceptionally long estimates that go beyond a 100-year horizon.
  final DateTime? completionDate;
}

SavingsContributionEstimate estimateSavingsWithContribution({
  required SavingsGoal goal,
  required int contributionMinor,
  required SavingsFrequency frequency,
  required DateTime today,
}) {
  if (contributionMinor <= 0 || contributionMinor > maxSavingsMinor) {
    throw ArgumentError('Enter a positive savings contribution.');
  }
  final start = savingsDate(today);
  final deposits = _ceilDiv(goal.remainingMinor, contributionMinor);
  const maxDays = 36525;
  final completion = switch (frequency) {
    SavingsFrequency.daily =>
      deposits <= maxDays ? start.add(Duration(days: deposits)) : null,
    SavingsFrequency.weekly =>
      deposits <= maxDays ~/ 7 ? start.add(Duration(days: deposits * 7)) : null,
    SavingsFrequency.monthly =>
      deposits <= 1200 ? _monthAfter(start, deposits) : null,
  };
  return SavingsContributionEstimate(
    deposits: deposits,
    lastDepositMinor: deposits == 0
        ? 0
        : goal.remainingMinor - (deposits - 1) * contributionMinor,
    completionDate: completion,
  );
}

/// Rounds the required paid work time up to the next whole minute.
/// This excludes all living costs; it assumes earnings are entirely available.
class SavingsWorkTimeEstimate {
  const SavingsWorkTimeEstimate({
    required this.totalMinutes,
    required this.remainingMinutes,
  });
  final int totalMinutes, remainingMinutes;
}

SavingsWorkTimeEstimate estimateSavingsWorkTime({
  required SavingsGoal goal,
  required int netHourlyMinor,
}) {
  if (netHourlyMinor <= 0 || netHourlyMinor > maxSavingsMinor) {
    throw ArgumentError('Enter a positive take-home hourly pay.');
  }
  return SavingsWorkTimeEstimate(
    totalMinutes: _ceilDiv(goal.goalMinor * 60, netHourlyMinor),
    remainingMinutes: _ceilDiv(goal.remainingMinor * 60, netHourlyMinor),
  );
}
