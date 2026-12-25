import 'dart:math' as math;

import 'savings_planner.dart';

enum GoalFunding { manual, linked }

enum GoalStatus { active, completed, archived }

enum GoalLinkState { manual, available, unavailable, conflict, historic }

class SavedSavingsGoal {
  const SavedSavingsGoal({
    required this.id,
    required this.name,
    required this.currency,
    required this.digits,
    required this.targetMinor,
    required this.recordedMinor,
    required this.deadline,
    required this.funding,
    required this.status,
    required this.linkState,
    required this.createdAt,
    required this.updatedAt,
    this.accountId,
    this.accountLabel,
    this.linkedBalance,
  });
  final int id, digits, targetMinor, recordedMinor, createdAt, updatedAt;
  final String name, currency;
  final DateTime deadline;
  final GoalFunding funding;
  final GoalStatus status;
  final GoalLinkState linkState;
  final int? accountId, linkedBalance;
  final String? accountLabel;

  bool get active => status == GoalStatus.active;
  bool get needsRecovery =>
      linkState == GoalLinkState.unavailable ||
      linkState == GoalLinkState.conflict;
  int get savedMinor => active && funding == GoalFunding.linked
      ? linkState == GoalLinkState.available
            ? math.max(0, linkedBalance ?? 0)
            : 0
      : recordedMinor;
  int get remainingMinor => math.max(0, targetMinor - savedMinor);
  bool get reached => remainingMinor == 0;
  double get progress => math.min(1.0, savedMinor / targetMinor);
  int daysLeft(DateTime today) =>
      savingsDate(deadline).difference(savingsDate(today)).inDays;

  /// Reuse the free calculator's integer-ceiling, calendar-based math. The
  /// account balance can exceed the target; no additional deposit is needed.
  SavingsDeadlineEstimate? estimate(DateTime today) {
    if (!active || needsRecovery || reached || daysLeft(today) < 0) return null;
    return estimateSavingsByDate(
      goal: SavingsGoal(
        goalMinor: targetMinor,
        savedMinor: math.min(targetMinor, savedMinor),
      ),
      today: today,
      deadline: deadline,
    );
  }
}

class SavingsGoalDraft {
  const SavingsGoalDraft({
    required this.name,
    required this.currency,
    required this.digits,
    required this.targetMinor,
    required this.savedMinor,
    required this.deadline,
    required this.funding,
    this.accountId,
  });
  final String name, currency;
  final int digits, targetMinor, savedMinor;
  final DateTime deadline;
  final GoalFunding funding;
  final int? accountId;

  void validate(DateTime today, {DateTime? previousDeadline}) {
    if (name.trim().isEmpty || name.trim().length > 40)
      throw ArgumentError('Name your goal (up to 40 characters).');
    if (!RegExp(r'^[A-Z]{3}$').hasMatch(currency) || digits < 0 || digits > 4)
      throw ArgumentError('Choose a valid currency.');
    if (targetMinor <= 0 || targetMinor > maxSavingsMinor)
      throw ArgumentError('Enter a positive target amount.');
    if (savedMinor < 0 || savedMinor > maxSavingsMinor)
      throw ArgumentError('Enter a valid nonnegative saved amount.');
    if (savingsDate(deadline).isBefore(savingsDate(today)) &&
        (previousDeadline == null ||
            savingsDate(previousDeadline) != savingsDate(deadline)))
      throw ArgumentError('Choose today or a future deadline.');
    if (deadline.year > 9999 || deadline.year < 1900)
      throw ArgumentError('Choose a valid deadline.');
    if (funding == GoalFunding.linked && accountId == null)
      throw ArgumentError('Choose the linked account.');
    if (funding == GoalFunding.manual && accountId != null)
      throw ArgumentError('Manual goals do not link accounts.');
  }
}
