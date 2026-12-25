import 'package:flutter_test/flutter_test.dart';
import 'package:simple_money/domain/savings_planner.dart';

void main() {
  test('calendar days and proportional deposits round up in minor units', () {
    final plan = estimateSavingsByDate(
      goal: SavingsGoal(goalMinor: 101, savedMinor: 1),
      today: DateTime(2026, 1, 31),
      deadline: DateTime(2026, 2, 8),
    );
    expect(plan.daysLeft, 8);
    expect(plan.dailyDeposits, 8);
    expect(plan.weeklyDeposits, 2);
    expect(plan.monthlyDeposits, 1);
    expect(plan.dailyMinor, 13);
    expect(plan.weeklyMinor, 50);
    expect(plan.monthlyMinor, 100);
  });

  test('calendar months respect short months and final partial interval', () {
    final goal = SavingsGoal(goalMinor: 101);
    final endOfFebruary = estimateSavingsByDate(
      goal: goal,
      today: DateTime(2024, 1, 31),
      deadline: DateTime(2024, 2, 29),
    );
    expect(endOfFebruary.daysLeft, 29);
    expect(endOfFebruary.monthlyDeposits, 1);
    final partial = estimateSavingsByDate(
      goal: goal,
      today: DateTime(2024, 1, 31),
      deadline: DateTime(2024, 3, 1),
    );
    expect(partial.monthlyDeposits, 2);
    expect(partial.monthlyMinor, 51);
  });

  test('deadline today and already reached', () {
    final today = DateTime(2026, 12, 25);
    final due = estimateSavingsByDate(
      goal: SavingsGoal(goalMinor: 99, savedMinor: 1),
      today: today,
      deadline: today,
    );
    expect(due.daysLeft, 0);
    expect(due.dailyMinor, 98);
    expect(due.weeklyMinor, 98);
    expect(due.monthlyMinor, 98);
    final goal = SavingsGoal(goalMinor: 50, savedMinor: 80);
    expect(goal.reached, isTrue);
    expect(goal.progress, 1);
    expect(goal.remainingMinor, 0);
    final plan = estimateSavingsWithContribution(
      goal: goal,
      contributionMinor: 10,
      frequency: SavingsFrequency.daily,
      today: today,
    );
    expect(plan.deposits, 0);
    expect(plan.lastDepositMinor, 0);
    expect(plan.completionDate, savingsDate(today));
  });

  test('planned contribution computes exact count and final contribution', () {
    final goal = SavingsGoal(goalMinor: 1000, savedMinor: 100);
    final start = DateTime(2026, 1, 31);
    for (final (frequency, end) in [
      (SavingsFrequency.daily, DateTime.utc(2026, 2, 4)),
      (SavingsFrequency.weekly, DateTime.utc(2026, 2, 28)),
      (SavingsFrequency.monthly, DateTime.utc(2026, 5, 31)),
    ]) {
      final estimate = estimateSavingsWithContribution(
        goal: goal,
        contributionMinor: 250,
        frequency: frequency,
        today: start,
      );
      expect(estimate.deposits, 4);
      expect(estimate.lastDepositMinor, 150);
      expect(estimate.completionDate, end);
    }
    final oddMonth = estimateSavingsWithContribution(
      goal: SavingsGoal(goalMinor: 100),
      contributionMinor: 100,
      frequency: SavingsFrequency.monthly,
      today: DateTime(2026, 1, 31),
    );
    expect(oddMonth.completionDate, DateTime.utc(2026, 2, 28));
  });

  test(
    'very long contributions calculate exact deposits without date overflow',
    () {
      final plan = estimateSavingsWithContribution(
        goal: SavingsGoal(goalMinor: maxSavingsMinor),
        contributionMinor: 1,
        frequency: SavingsFrequency.daily,
        today: DateTime(2026, 1, 1),
      );
      expect(plan.deposits, maxSavingsMinor);
      expect(plan.lastDepositMinor, 1);
      expect(plan.completionDate, isNull);
    },
  );

  test('affordability computes total and remaining work time, rounded up', () {
    final result = estimateSavingsWorkTime(
      goal: SavingsGoal(goalMinor: 6000, savedMinor: 123),
      netHourlyMinor: 1000,
    );
    expect(result.totalMinutes, 360);
    expect(result.remainingMinutes, 353);
    expect(
      estimateSavingsWorkTime(
        goal: SavingsGoal(goalMinor: 1),
        netHourlyMinor: 1000,
      ).totalMinutes,
      1,
    );
    final huge = estimateSavingsWorkTime(
      goal: SavingsGoal(goalMinor: maxSavingsMinor),
      netHourlyMinor: 1,
    );
    expect(huge.totalMinutes, maxSavingsMinor * 60);
  });

  test('invalid amounts and dates reject', () {
    expect(() => SavingsGoal(goalMinor: 0), throwsArgumentError);
    expect(
      () => SavingsGoal(goalMinor: 100, savedMinor: -1),
      throwsArgumentError,
    );
    final goal = SavingsGoal(goalMinor: 100);
    expect(
      () => estimateSavingsByDate(
        goal: goal,
        today: DateTime(2026, 1, 2),
        deadline: DateTime(2026, 1, 1),
      ),
      throwsArgumentError,
    );
    expect(
      () => estimateSavingsWithContribution(
        goal: goal,
        contributionMinor: 0,
        frequency: SavingsFrequency.monthly,
        today: DateTime(2026, 1, 1),
      ),
      throwsArgumentError,
    );
    expect(
      () => estimateSavingsWorkTime(goal: goal, netHourlyMinor: 0),
      throwsArgumentError,
    );
  });
}
