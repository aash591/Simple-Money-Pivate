import 'dart:math' as math;

import 'savings_planner.dart';

enum GoalFunding { manual, linked, reserved }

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
    this.icon = 'deposit',
    this.accountId,
    this.accountLabel,
    this.linkedBalance,
    this.accountReservedMinor = 0,
    this.accountShortfallMinor = 0,
    this.unfundedMinor = 0,
  });
  final int id, digits, targetMinor, recordedMinor, createdAt, updatedAt;
  final String name, currency, icon;
  final DateTime? deadline;
  final GoalFunding funding;
  final GoalStatus status;
  final GoalLinkState linkState;
  final int? accountId, linkedBalance;
  final String? accountLabel;
  final int accountReservedMinor, accountShortfallMinor, unfundedMinor;

  bool get reserved => funding == GoalFunding.reserved;
  int get shortfallMinor => active && reserved && !needsRecovery
      ? math.max(0, recordedMinor - savedMinor)
      : 0;
  int get accountAvailableMinor =>
      math.max(0, (linkedBalance ?? 0) - accountReservedMinor);

  bool get active => status == GoalStatus.active;
  bool get needsRecovery =>
      linkState == GoalLinkState.unavailable ||
      linkState == GoalLinkState.conflict;
  int get savedMinor {
    if (!active || funding == GoalFunding.manual) return recordedMinor;
    if (needsRecovery) return 0;
    if (reserved) return math.max(0, recordedMinor - unfundedMinor);
    return math.max(0, linkedBalance ?? 0);
  }

  int get remainingMinor => math.max(0, targetMinor - savedMinor);
  bool get reached => remainingMinor == 0;
  double get progress => math.min(1.0, savedMinor / targetMinor);
  int? daysLeft(DateTime today) {
    final end = deadline;
    return end == null
        ? null
        : savingsDate(end).difference(savingsDate(today)).inDays;
  }

  /// Reuse the free calculator's integer-ceiling, calendar-based math. The
  /// account balance can exceed the target; no additional deposit is needed.
  SavingsDeadlineEstimate? estimate(DateTime today) {
    final end = deadline;
    if (!active ||
        needsRecovery ||
        reached ||
        end == null ||
        savingsDate(end).isBefore(savingsDate(today)))
      return null;
    return estimateSavingsByDate(
      goal: SavingsGoal(
        goalMinor: targetMinor,
        savedMinor: math.min(targetMinor, savedMinor),
      ),
      today: today,
      deadline: end,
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
    this.icon,
  });
  final String name, currency;
  final String? icon;
  final int digits, targetMinor, savedMinor;
  final DateTime? deadline;
  final GoalFunding funding;
  final int? accountId;

  void validate(DateTime today, {DateTime? previousDeadline}) {
    if (icon != null && (icon!.trim().isEmpty || icon!.length > 256))
      throw ArgumentError('Choose a valid icon.');
    if (name.trim().isEmpty || name.trim().length > 40)
      throw ArgumentError('Name your goal (up to 40 characters).');
    if (!RegExp(r'^[A-Z]{3}$').hasMatch(currency) || digits < 0 || digits > 4)
      throw ArgumentError('Choose a valid currency.');
    if (targetMinor <= 0 || targetMinor > maxSavingsMinor)
      throw ArgumentError('Enter a positive target amount.');
    if (savedMinor < 0 || savedMinor > maxSavingsMinor)
      throw ArgumentError('Enter a valid nonnegative saved amount.');
    final end = deadline;
    if (end != null) {
      if (savingsDate(end).isBefore(savingsDate(today)) &&
          (previousDeadline == null ||
              savingsDate(previousDeadline) != savingsDate(end))) {
        throw ArgumentError('Choose today or a future deadline.');
      }
      if (end.year > 9999 || end.year < 1900) {
        throw ArgumentError('Choose a valid deadline.');
      }
    }
    if (funding != GoalFunding.manual && accountId == null)
      throw ArgumentError('Choose the linked account.');
    if (funding == GoalFunding.manual && accountId != null)
      throw ArgumentError('Manual goals do not link accounts.');
  }
}
