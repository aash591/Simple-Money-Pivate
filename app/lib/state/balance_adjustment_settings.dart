import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Visibility only. The ledger and its balance/history always retain adjustments.
class BalanceAdjustmentSettings extends ChangeNotifier {
  static final instance = BalanceAdjustmentSettings();
  static const preferenceKey = 'balance_adjustments_history_only';
  bool historyOnly = true;
  bool saving = false;

  Future<void> restore() async {
    try {
      historyOnly =
          (await SharedPreferences.getInstance()).getBool(preferenceKey) ??
          true;
    } catch (_) {
      historyOnly = true;
    }
    notifyListeners();
  }

  Future<void> setHistoryOnly(bool value) async {
    if (saving) return;
    saving = true;
    notifyListeners();
    try {
      if (!await (await SharedPreferences.getInstance()).setBool(
        preferenceKey,
        value,
      )) {
        throw StateError('Could not save balance adjustment setting.');
      }
      historyOnly = value;
    } finally {
      saving = false;
      notifyListeners();
    }
  }
}
