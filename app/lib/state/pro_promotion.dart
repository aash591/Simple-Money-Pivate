import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../data/db/app_database.dart';

/// An opportunistic local offer, never an onboarding step or a modal.
abstract final class ProPromotion {
  static const completedKey = 'pro_promotion_onboarding_completed_v1';
  static const stateKey = 'pro_promotion_state_v1';
  static const maxImpressions = 2;

  // Initial startup may already have seeded the empty default cash account.
  static Future<bool> isFreshDatabase(AppDatabase db) async {
    try {
      final row = await db.customSelect('''
        SELECT (
          (SELECT COUNT(*) FROM accounts) <= 1
          AND NOT EXISTS(SELECT 1 FROM accounts WHERE name <> 'Cash in hand'
            OR type <> 'cash' OR balance_minor <> 0 OR transaction_count <> 0
            OR archived_at IS NOT NULL)
          AND NOT EXISTS(SELECT 1 FROM transactions)
          AND NOT EXISTS(SELECT 1 FROM debt_entries)
          AND NOT EXISTS(SELECT 1 FROM loans)
          AND NOT EXISTS(SELECT 1 FROM budgets)
          AND NOT EXISTS(SELECT 1 FROM holdings)
          AND NOT EXISTS(SELECT 1 FROM recurring_payments)
          AND NOT EXISTS(SELECT 1 FROM savings_goals)
        ) AS fresh
      ''').getSingle();
      return row.read<int>('fresh') == 1;
    } catch (_) {
      return false;
    }
  }

  static Future<void> recordOnboardingCompleted(
    SharedPreferences prefs, {
    DateTime? now,
  }) async {
    if (!prefs.containsKey(completedKey)) {
      await prefs.setInt(
        completedKey,
        (now ?? DateTime.now()).millisecondsSinceEpoch,
      );
    }
  }

  static Future<ProPromotionVisit?> qualify(
    AppDatabase db, {
    DateTime? now,
    String? endedPreviewOwner,
  }) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      // After an actual preview expires, an eligible store trial can be
      // offered immediately on idle Home, once per account on this install.
      // The ordinary promotion remains restricted to new, engaged installs.
      if (endedPreviewOwner != null) {
        final key = '${stateKey}_preview_$endedPreviewOwner';
        if (prefs.containsKey(key)) return null;
        return ProPromotionVisit._(prefs, 0, 0, key: key);
      }
      final completed = prefs.getInt(completedKey);
      final at = (now ?? DateTime.now()).millisecondsSinceEpoch;
      if (completed == null ||
          completed <= 0 ||
          at - completed < const Duration(hours: 48).inMilliseconds) {
        return null;
      }
      final saved = prefs.getString(stateKey);
      final previous = saved == null
          ? const <String, dynamic>{}
          : jsonDecode(saved) as Map<String, dynamic>;
      final shown = previous['shown'] as int? ?? 0;
      final lastAt = previous['lastAt'] as int? ?? 0;
      final lastCount = previous['count'] as int? ?? 0;
      if (shown < 0 ||
          shown >= maxImpressions ||
          (shown > 0 && at - lastAt < const Duration(days: 7).inMilliseconds)) {
        return null;
      }
      // Only ordinary income/expenses, actually recorded after this new
      // setup. Exclude account adjustments, transfers, loans and debt entries.
      final row = await db
          .customSelect(
            '''
        SELECT COUNT(*) AS n FROM transactions t JOIN categories c
          ON c.id = t.category_id
        WHERE t.created_at >= ? AND t.date >= ? AND t.date <= ?
          AND t.type IN ('expense', 'income')
          AND c.type IN ('expense', 'income')
          AND t.amount_minor > 0
      ''',
            variables: [Variable(completed), Variable(completed), Variable(at)],
          )
          .getSingle();
      final count = row.read<int>('n');
      if (count < 5 || (shown > 0 && count < lastCount + 3)) return null;
      return ProPromotionVisit._(prefs, shown, count);
    } catch (_) {
      return null;
    }
  }
}

class ProPromotionVisit {
  ProPromotionVisit._(
    this._prefs,
    this._shown,
    this.count, {
    String key = ProPromotion.stateKey,
  }) : _key = key;
  final String _key;
  final SharedPreferences _prefs;
  final int _shown;
  final int count;
  bool _counted = false;

  Future<void> shown({DateTime? now}) async {
    if (_counted) return;
    _counted = true;
    await _save(now);
  }

  Future<void> dismissed({DateTime? now}) async {
    if (_counted) await _save(now);
  }

  Future<void> _save(DateTime? now) async {
    try {
      await _prefs.setString(
        _key,
        jsonEncode({
          'shown': _shown + 1,
          'count': count,
          'lastAt': (now ?? DateTime.now()).millisecondsSinceEpoch,
        }),
      );
    } catch (_) {
      // An offer must never block the ledger if local preferences fail.
    }
  }
}
