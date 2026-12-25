import 'dart:ui' show Locale;

import 'package:in_app_purchase_android/billing_client_wrappers.dart';
import 'package:in_app_purchase_android/in_app_purchase_android.dart';
import 'package:intl/intl.dart';

import '../data/monetization_config.dart';

enum ProPlanKind { yearly, monthly, lifetime }

/// A real zero-price phase followed by a single recurring annual charge.
class ProTrial {
  const ProTrial._(this.count, this.unit, this.renewal);
  final int count;
  final String unit;
  final PricingPhaseWrapper renewal;
  String get durationLabel => '$count $unit${count == 1 ? '' : 's'}';
  bool get preferred => unit == 'month' && count == 2;
}

class ProPlan {
  const ProPlan(this.kind, this.product, {this.trial});
  final ProPlanKind kind;
  final GooglePlayProductDetails product;
  final GooglePlayProductDetails? trial;
  static SubscriptionOfferDetailsWrapper? offerOf(GooglePlayProductDetails p) {
    final index = p.subscriptionIndex;
    final offers = p.productDetails.subscriptionOfferDetails;
    if (index == null || offers == null || index < 0 || index >= offers.length)
      return null;
    return offers[index];
  }

  static bool _matchesPeriod(ProPlanKind kind, String value) =>
      kind == ProPlanKind.yearly
      ? value == 'P1Y' || value == 'P12M'
      : value == 'P1M';
  static String _baseId(ProPlanKind kind) => kind == ProPlanKind.yearly
      ? MonetizationConfig.yearlyPlan
      : MonetizationConfig.monthlyPlan;
  static bool _recurring(ProPlanKind kind, PricingPhaseWrapper p) =>
      p.priceAmountMicros > 0 &&
      p.priceCurrencyCode.isNotEmpty &&
      p.formattedPrice.trim().isNotEmpty &&
      _matchesPeriod(kind, p.billingPeriod) &&
      p.recurrenceMode == RecurrenceMode.infiniteRecurring;
  bool get valid {
    if (kind == ProPlanKind.lifetime) {
      return product.id == MonetizationConfig.lifetimeId &&
          product.subscriptionIndex == null &&
          product.rawPrice.isFinite &&
          product.rawPrice > 0 &&
          product.currencyCode.isNotEmpty &&
          product.price.trim().isNotEmpty;
    }
    final base = offerOf(product);
    return product.id == MonetizationConfig.subscriptionId &&
        base != null &&
        base.basePlanId == _baseId(kind) &&
        base.offerId == null &&
        base.offerIdToken.isNotEmpty &&
        base.installmentPlanDetails == null &&
        base.pricingPhases.length == 1 &&
        _recurring(kind, base.pricingPhases.single);
  }

  ProTrial? get trialInfo {
    if (kind != ProPlanKind.yearly || trial == null || !valid) return null;
    final o = offerOf(trial!);
    final base = offerOf(product)!;
    if (trial!.id != product.id ||
        o == null ||
        o.basePlanId != base.basePlanId ||
        o.offerId == null ||
        o.offerIdToken.isEmpty ||
        o.installmentPlanDetails != null ||
        o.pricingPhases.length != 2)
      return null;
    final free = o.pricingPhases.first;
    final renewal = o.pricingPhases.last;
    if (free.priceAmountMicros != 0 ||
        !_recurring(kind, renewal) ||
        free.priceCurrencyCode != renewal.priceCurrencyCode ||
        base.pricingPhases.single.priceCurrencyCode !=
            renewal.priceCurrencyCode)
      return null;
    final match = RegExp(r'^P([1-9][0-9]*)([DWM])$')
        .firstMatch(free.billingPeriod);
    if (match == null) return null;
    final cycles = switch (free.recurrenceMode) {
      RecurrenceMode.finiteRecurring => free.billingCycleCount,
      RecurrenceMode.nonRecurring => free.billingCycleCount <= 1 ? 1 : 0,
      RecurrenceMode.infiniteRecurring => 0,
    };
    final count = int.tryParse(match[1]!) ?? 0;
    if (cycles < 1 || count < 1 || count > 1000 || cycles > 1000) return null;
    return ProTrial._(count * cycles, switch (match[2]) {
      'D' => 'day',
      'W' => 'week',
      _ => 'month',
    }, renewal);
  }

  GooglePlayProductDetails get purchaseProduct =>
      trialInfo != null ? trial! : product;
  PricingPhaseWrapper? get _chargedPhase =>
      trialInfo?.renewal ?? offerOf(product)?.pricingPhases.firstOrNull;
  String get price => _chargedPhase?.formattedPrice ?? product.price;
  double get rawPrice => _chargedPhase == null
      ? product.rawPrice
      : _chargedPhase!.priceAmountMicros / 1000000.0;
  String get currencyCode =>
      _chargedPhase?.priceCurrencyCode ?? product.currencyCode;
  String? get trialLabel =>
      trialInfo == null ? null : '${trialInfo!.durationLabel} free trial';

  /// Require another review if the displayed terms or eligible offer changed.
  bool samePurchaseTerms(ProPlan other) {
    if (kind != other.kind ||
        !valid ||
        !other.valid ||
        product.id != other.product.id ||
        price != other.price ||
        rawPrice != other.rawPrice ||
        currencyCode != other.currencyCode ||
        trialInfo?.durationLabel != other.trialInfo?.durationLabel)
      return false;
    final a = offerOf(purchaseProduct), b = offerOf(other.purchaseProduct);
    return a?.basePlanId == b?.basePlanId &&
        a?.offerId == b?.offerId &&
        _chargedPhase?.billingPeriod == other._chargedPhase?.billingPeriod;
  }

  static List<ProPlan> fromStore(List<GooglePlayProductDetails> products) {
    final plans = <ProPlan>[];
    for (final kind in ProPlanKind.values) {
      final bases = products.where((product) => ProPlan(kind, product).valid);
      if (bases.isEmpty) continue;
      final base = bases.first;
      if (kind != ProPlanKind.yearly) {
        plans.add(ProPlan(kind, base));
        continue;
      }
      final trials =
          [
            for (final candidate in products)
              if (ProPlan(kind, base, trial: candidate).trialInfo != null)
                ProPlan(kind, base, trial: candidate),
          ]..sort((a, b) {
            final preferred = (b.trialInfo!.preferred ? 1 : 0).compareTo(
              a.trialInfo!.preferred ? 1 : 0,
            );
            if (preferred != 0) return preferred;
            return offerOf(a.trial!)!.offerId!
                .compareTo(offerOf(b.trial!)!.offerId!);
          });
      plans.add(trials.isEmpty ? ProPlan(kind, base) : trials.first);
    }
    return plans;
  }
}

/// Derived display values only compare identical currencies and known periods.
abstract final class ProOfferCopy {
  static String? monthlyEquivalent(ProPlan annual, Locale locale) {
    if (annual.kind != ProPlanKind.yearly ||
        !annual.valid ||
        annual.rawPrice <= 0)
      return null;
    try {
      final sameRegion =
          const {
            'INR': 'IN',
            'USD': 'US',
            'GBP': 'GB',
            'JPY': 'JP',
            'CAD': 'CA',
            'AUD': 'AU',
            'NZD': 'NZ',
          }[annual.currencyCode] ==
          locale.countryCode;
      final formatter = sameRegion
          ? NumberFormat.simpleCurrency(
              locale: locale.toString(),
              name: annual.currencyCode,
            )
          : NumberFormat.currency(
              locale: locale.toString(),
              name: annual.currencyCode,
              symbol: '${annual.currencyCode} ',
            );
      return formatter.format(annual.rawPrice / 12);
    } catch (_) {
      return null;
    }
  }

  static int? yearlySaving(ProPlan? annual, ProPlan? monthly) {
    if (annual == null ||
        monthly == null ||
        !annual.valid ||
        !monthly.valid ||
        annual.kind != ProPlanKind.yearly ||
        monthly.kind != ProPlanKind.monthly ||
        annual.currencyCode != monthly.currencyCode ||
        monthly.rawPrice <= 0)
      return null;
    final saving = (1 - annual.rawPrice / (monthly.rawPrice * 12)) * 100;
    return saving.isFinite && saving >= 1 ? saving.round() : null;
  }

  static String headline(Locale deviceLocale, ProPlan? annual) =>
      deviceLocale.countryCode == 'IN' && annual?.currencyCode == 'INR'
      ? 'A whole year of better money decisions.'
      : 'More room to manage your money.';
  static String charge(ProPlan plan) => switch (plan.kind) {
    ProPlanKind.yearly => '${plan.price}/year',
    ProPlanKind.monthly => '${plan.price}/month',
    ProPlanKind.lifetime => plan.price,
  };
  static String cta(ProPlan plan) => plan.trialInfo != null
      ? 'Try Pro free for ${plan.trialInfo!.durationLabel}'
      : plan.kind == ProPlanKind.lifetime
      ? 'Get lifetime Pro - ${plan.price}'
      : 'Get Pro - ${charge(plan)}';
  static String terms(ProPlan plan) => plan.kind == ProPlanKind.lifetime
      ? 'One payment of ${plan.price}. No subscription.'
      : plan.trialInfo != null
      ? 'Free for ${plan.trialInfo!.durationLabel}, then ${charge(plan)}, charged by Google Play. Renews automatically. Cancel in Google Play before the trial ends to avoid the charge.'
      : '${charge(plan)}, charged by Google Play. Renews automatically. Cancel in Google Play anytime.';
}
