import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:in_app_purchase_android/billing_client_wrappers.dart';
import 'package:simple_money/data/monetization_config.dart';
import 'package:simple_money/state/pro_offer.dart';

import 'pro_offer_fixture.dart';

void main() {
  test('uses genuine two-month annual trial and renewal price', () {
    final plans = samplePlans();
    expect(plans.map((p) => p.kind), ProPlanKind.values);
    final p = plans.first;
    expect(p.trialInfo!.durationLabel, '2 months');
    expect(p.rawPrice, 799);
    expect(p.price, 'INR 799');
    expect(ProOfferCopy.terms(p), contains('then INR 799/year'));
    expect(ProOfferCopy.yearlySaving(p, plans[1]), 48);
    expect(
      ProOfferCopy.monthlyEquivalent(p, const Locale('en', 'IN')),
      contains('66.58'),
    );
    expect(
      ProOfferCopy.monthlyEquivalent(p, const Locale('en', 'US')),
      contains('INR'),
    );
  });

  test(
    'never invents trial, ignores monthly, rejects paid intermediate fee',
    () {
      final plans = plansFor([
        offer(MonetizationConfig.yearlyPlan, [phase('P1Y', 899)]),
        offer(MonetizationConfig.monthlyPlan, [phase('P1M', 129)]),
        offer(MonetizationConfig.monthlyPlan, [
          phase(
            'P2M',
            0,
            recurrence: RecurrenceMode.finiteRecurring,
            cycles: 1,
          ),
          phase('P1M', 129),
        ], id: 'monthly-free'),
        offer(MonetizationConfig.yearlyPlan, [
          phase(
            'P2M',
            0,
            recurrence: RecurrenceMode.finiteRecurring,
            cycles: 1,
          ),
          phase(
            'P1M',
            10,
            recurrence: RecurrenceMode.finiteRecurring,
            cycles: 1,
          ),
          phase('P1Y', 899),
        ], id: 'invalid'),
      ]);
      expect(plans.every((p) => p.trialInfo == null), isTrue);
      expect(ProOfferCopy.cta(plans.first), isNot(contains('free')));
    },
  );

  test('prefers 2 calendar months over another offer', () {
    final plans = plansFor([
      offer(MonetizationConfig.yearlyPlan, [phase('P1Y', 899)]),
      offer(MonetizationConfig.yearlyPlan, [
        phase('P7D', 0, recurrence: RecurrenceMode.nonRecurring),
        phase('P1Y', 799),
      ], id: 'a-week'),
      offer(MonetizationConfig.yearlyPlan, [
        phase('P1M', 0, recurrence: RecurrenceMode.finiteRecurring, cycles: 2),
        phase('P1Y', 899),
      ], id: 'z-2-months'),
    ]);
    expect(plans.first.trialInfo!.preferred, isTrue);
    expect(plans.first.price, 'INR 899');
  });

  test('fallback retains monthly and lifetime; terms change needs review', () {
    expect(samplePlans(annual: false).map((p) => p.kind), [
      ProPlanKind.monthly,
      ProPlanKind.lifetime,
    ]);
    expect(samplePlans().first.samePurchaseTerms(samplePlans().first), isTrue);
    expect(
      samplePlans().first.samePurchaseTerms(samplePlans(trial: false).first),
      isFalse,
    );
    final plans = plansFor([
      offer(MonetizationConfig.yearlyPlan, [phase('P1Y', 899)]),
      offer(MonetizationConfig.monthlyPlan, [phase('P1M', 5, currency: 'USD')]),
    ]);
    expect(ProOfferCopy.yearlySaving(plans.first, plans[1]), isNull);
  });
}
