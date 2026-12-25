import 'package:in_app_purchase_android/billing_client_wrappers.dart';
import 'package:in_app_purchase_android/in_app_purchase_android.dart';
import 'package:simple_money/data/monetization_config.dart';
import 'package:simple_money/state/pro_offer.dart';

PricingPhaseWrapper phase(
  String period,
  int wholePrice, {
  String currency = 'INR',
  RecurrenceMode recurrence = RecurrenceMode.infiniteRecurring,
  int cycles = 0,
}) => PricingPhaseWrapper(
  billingCycleCount: cycles,
  billingPeriod: period,
  formattedPrice: '$currency $wholePrice',
  priceAmountMicros: wholePrice * 1000000,
  priceCurrencyCode: currency,
  recurrenceMode: recurrence,
);

SubscriptionOfferDetailsWrapper offer(
  String base,
  List<PricingPhaseWrapper> phases, {
  String? id,
}) => SubscriptionOfferDetailsWrapper(
  basePlanId: base,
  offerId: id,
  offerTags: const [],
  offerIdToken: 'token-${id ?? base}',
  pricingPhases: phases,
);

List<ProPlan> plansFor(
  List<SubscriptionOfferDetailsWrapper> offers, {
  bool lifetime = true,
}) => ProPlan.fromStore([
  ...GooglePlayProductDetails.fromProductDetails(
    ProductDetailsWrapper(
      description: 'Test subscription',
      name: 'Test subscription',
      title: 'Test Pro',
      productId: MonetizationConfig.subscriptionId,
      productType: ProductType.subs,
      subscriptionOfferDetails: offers,
    ),
  ),
  if (lifetime)
    ...GooglePlayProductDetails.fromProductDetails(
      ProductDetailsWrapper(
        description: 'Test lifetime',
        name: 'Test lifetime',
        title: 'Test Pro',
        productId: MonetizationConfig.lifetimeId,
        productType: ProductType.inapp,
        oneTimePurchaseOfferDetails: const OneTimePurchaseOfferDetailsWrapper(
          formattedPrice: 'INR 2999',
          priceAmountMicros: 2999000000,
          priceCurrencyCode: 'INR',
        ),
      ),
    ),
]);

List<ProPlan> samplePlans({bool trial = true, bool annual = true}) => plansFor([
  if (annual) offer(MonetizationConfig.yearlyPlan, [phase('P1Y', 899)]),
  offer(MonetizationConfig.monthlyPlan, [phase('P1M', 129)]),
  if (annual && trial)
    offer(MonetizationConfig.yearlyPlan, [
      phase('P2M', 0, recurrence: RecurrenceMode.finiteRecurring, cycles: 1),
      phase('P1Y', 799),
    ], id: 'trial-2m'),
]);
