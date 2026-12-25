import '../data/platform_info.dart';

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:in_app_purchase/in_app_purchase.dart';
import 'package:in_app_purchase_android/billing_client_wrappers.dart';
import 'package:in_app_purchase_android/in_app_purchase_android.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../data/monetization_config.dart';
import '../data/backup/sync_scope.dart';
import '../data/backup/pro_preview.dart';
import '../domain/holding.dart';

import 'pro_offer.dart';
export 'pro_offer.dart';

/// Whether this install owns Pro, and the plans to buy it with.
///
/// Play is the source of truth; the last answer is cached so Pro holds while
/// offline. There is no server, so the check runs on the device.
class ProController extends ChangeNotifier {
  ProController._();
  static final instance = ProController._();

  static const _lifetimeKey = 'pro_lifetime';
  static const _subscribedKey = 'pro_subscribed';

  // A getter: the instance connects to Play on creation, which must wait for
  // [start] rather than the first [isPro] check.
  InAppPurchase get _iap => InAppPurchase.instance;
  StreamSubscription<List<PurchaseDetails>>? _purchases;

  bool ownsLifetime = false;
  bool subscribed = false;

  ///
  /// A debug build is the free plan: a purchase on its Google account does
  /// not make it Pro, unless PRO_IN_DEBUG=true is given
  /// ([MonetizationConfig.proInDebug]), which makes it Pro. Profile and
  /// release builds follow what was bought.
  bool get isPro =>
      debugPro ||
      ((ownsLifetime || subscribed) &&
          purchaseCounts(
            debug: kDebugMode && !isFlutterTest,
            proInDebug: MonetizationConfig.proInDebug,
          ));

  /// Whether a purchase on the Google account counts. A debug build ignores
  /// it unless it is meant to be Pro, so the free plan can always be tried
  /// on a phone whose account bought Pro.
  @visibleForTesting
  static bool purchaseCounts({required bool debug, required bool proInDebug}) =>
      !debug || proInDebug;

  /// Pro given to a debug build when PRO_IN_DEBUG=true. Widget tests run in
  /// debug mode too, but test the free plan unless they set this.
  @visibleForTesting
  static bool debugPro =
      kDebugMode && MonetizationConfig.proInDebug && !isFlutterTest;

  /// Whether the free plan's limits (budgets, holdings, accent colours) are open: for
  /// Pro, and for everyone while [enforceLimits] is off. [isPro] stays the
  /// truth about what was bought.
  bool get featuresUnlocked => isPro || previewActive || !enforceLimits;

  /// Whether the AI assistant's questions and fixes are open: for Pro, and
  /// for everyone while [aiNeedsPro] is off.
  bool get aiUnlocked => isPro || previewActive || !aiRequiresPro;

  LocalProPreviewRecord? _preview;
  bool activatingLocalPreview = false;
  int _previewGeneration = 0;
  String? localPreviewError;
  final _previewElapsed = Stopwatch();
  int _previewAnchor = 0;
  bool _wasPreviewActive = false;
  Timer? _previewTimer;

  @visibleForTesting
  DateTime Function() previewClock = DateTime.now;
  int get _wall => previewClock().millisecondsSinceEpoch;
  int get _previewNow {
    final elapsed = _previewAnchor + _previewElapsed.elapsedMilliseconds;
    return _wall > elapsed ? _wall : elapsed;
  }

  /// Local-install access, not a purchase, subscription or Google identity.
  /// This state never grants combined sync, which has its own Drive marker.
  bool get previewUsed => _preview != null;
  bool get previewActive =>
      _preview?.active(_previewNow) == true && _wall >= _preview!.observedAt;
  bool get previewExpired => _preview?.expired(_previewNow) == true;
  String? get previewPromotionKey =>
      previewExpired ? _preview?.promotionKey : null;
  DateTime? get previewEndsAt => _preview == null
      ? null
      : DateTime.fromMillisecondsSinceEpoch(_preview!.endsAt);
  Duration get previewRemaining => previewActive
      ? Duration(milliseconds: _preview!.endsAt - _previewNow)
      : Duration.zero;

  /// Restore only local preferences. This is called before the first frame
  /// on mobile and web, including shortcuts; no Google or Play call.
  Future<void> restoreLocalPreview() async {
    final generation = _previewGeneration;
    try {
      final saved = await LocalProPreviewStore.restore();
      if (generation == _previewGeneration) bindLocalPreview(saved);
    } catch (_) {
      // If local preferences cannot be read, don't grant access by guessing.
      // Free tracking and verified paid access are unaffected.
      if (generation == _previewGeneration) bindLocalPreview(null);
    }
  }

  /// User action, once per installation. No request leaves this device.
  Future<bool> startLocalPreview() async {
    if (activatingLocalPreview) return false;
    if (isPro) return true;
    activatingLocalPreview = true;
    _previewGeneration++;
    localPreviewError = null;
    notifyListeners();
    try {
      final saved = await LocalProPreviewStore.start(_wall);
      bindLocalPreview(saved);
      if (!previewActive) {
        localPreviewError = previewExpired
            ? 'Your 48-hour local preview has ended.'
            : 'Check your device date and time to continue your preview.';
      }
      return previewActive;
    } catch (_) {
      localPreviewError =
          'Could not save your preview on this device. Please try again.';
      return false;
    } finally {
      activatingLocalPreview = false;
      notifyListeners();
    }
  }

  /// A same-record refresh cannot restart the in-process elapsed clock.
  @visibleForTesting
  void bindLocalPreview(LocalProPreviewRecord? next) {
    final before = _preview;
    if (next?.startedAt == before?.startedAt &&
        next?.promotionKey == before?.promotionKey &&
        next?.observedAt == before?.observedAt) {
      if (_wasPreviewActive != previewActive) _updatePreviewClock();
      return;
    }
    final same =
        next != null && before != null && next.startedAt == before.startedAt;
    final previousNow = _previewNow;
    _preview = next;
    _previewTimer?.cancel();
    _previewElapsed
      ..stop()
      ..reset();
    _previewAnchor = same && previousNow > _wall ? previousNow : _wall;
    if (next != null) _previewElapsed.start();
    _updatePreviewClock();
  }

  void _updatePreviewClock() {
    _previewTimer?.cancel();
    _previewTimer = null;
    _wasPreviewActive = previewActive;
    if (previewActive) {
      final remaining = previewRemaining;
      const minute = Duration(minutes: 1);
      _previewTimer = Timer(
        remaining < minute ? remaining : minute,
        _updatePreviewClock,
      );
    }
    if (_preview case final record?) {
      unawaited(
        LocalProPreviewStore.markObserved(
          record,
          _previewNow,
        ).catchError((Object _) {}),
      );
    }
    notifyListeners();
  }

  /// The effective AI policy, including overrides used by UI tests.
  bool get aiRequiresPro => aiNeedsPro;
  bool get featureLimitsEnabled => enforceLimits;

  /// [MonetizationConfig.enforceProLimits] and
  /// [MonetizationConfig.aiNeedsPro]; tests change them to check each case.
  @visibleForTesting
  static bool enforceLimits = MonetizationConfig.enforceProLimits;
  @visibleForTesting
  static bool aiNeedsPro = MonetizationConfig.aiNeedsPro;

  /// Budgets a free user may keep.
  static const freeBudgets = 7;

  /// How many holdings of [kind] a free user may keep, or null for no limit.
  /// Stocks are unlimited; funds and ETFs take 7 each; crypto, metal and
  /// forex 3 each.
  static int? freeHoldingsOf(HoldingKind kind) => switch (kind) {
    HoldingKind.stock || HoldingKind.other => null,
    HoldingKind.etf || HoldingKind.fund => 7,
    HoldingKind.crypto || HoldingKind.metal || HoldingKind.forex => 3,
  };

  /// Whether one more holding of [kind] may be added when [held] of that kind
  /// are already kept. Only adding is held back: what a free user already has
  /// stays, whatever its number.
  bool mayAddHolding(HoldingKind kind, int held) {
    final limit = freeHoldingsOf(kind);
    return featuresUnlocked || limit == null || held < limit;
  }

  bool storeAvailable = false;
  bool loadingPlans = false;
  bool purchasing = false;

  /// Paid with a method that settles later, such as some UPI payments.
  bool pending = false;
  String? error;
  List<ProPlan> plans = const [];

  Future<void> start() async {
    if (_purchases != null) return;
    final prefs = await SharedPreferences.getInstance();
    ownsLifetime = prefs.getBool(_lifetimeKey) ?? false;
    subscribed = prefs.getBool(_subscribedKey) ?? false;
    notifyListeners();
    _purchases = _iap.purchaseStream.listen(_onPurchases, onError: (_) {});
    try {
      storeAvailable = await _iap.isAvailable();
    } catch (_) {
      storeAvailable = false;
    }
    notifyListeners();
    if (storeAvailable) await Future.wait([refresh(), loadPlans()]);
  }

  /// Re-reads what Play says this account owns. An expired or refunded
  /// subscription drops out here.
  Future<bool> refresh() async {
    final wasAvailable = storeAvailable;
    if (!await _checkStore()) return false;
    try {
      final response = await _iap
          .getPlatformAddition<InAppPurchaseAndroidPlatformAddition>()
          .queryPastPurchases();
      if (response.error != null) return false;
      pending = response.pastPurchases.any(
        (purchase) =>
            (purchase.productID == MonetizationConfig.subscriptionId ||
                purchase.productID == MonetizationConfig.lifetimeId) &&
            purchase.billingClientPurchase.purchaseState ==
                PurchaseStateWrapper.pending,
      );
      final owned = [
        for (final purchase in response.pastPurchases)
          if (purchase.billingClientPurchase.purchaseState ==
              PurchaseStateWrapper.purchased)
            purchase,
      ];
      for (final purchase in owned) {
        // Play refunds purchases left unacknowledged for three days.
        if (purchase.pendingCompletePurchase) {
          await _iap.completePurchase(purchase);
        }
      }
      await _save(
        lifetime: owned.any(
          (p) => p.productID == MonetizationConfig.lifetimeId,
        ),
        subscription: owned.any(
          (p) => p.productID == MonetizationConfig.subscriptionId,
        ),
      );
      // Only an actual successful Play query can authorize Drive proof.
      // Debug overrides and failed queries never mint or renew one.
      if (!kDebugMode && isAndroidPlatform) {
        await PlaySyncVerification.save(ownsLifetime || subscribed);
      }
      notifyListeners();
      if (!wasAvailable) unawaited(loadPlans());
      return true;
    } catch (_) {
      // Offline or Play unavailable: keep the cached answer.
      return false;
    }
  }

  Future<bool> _checkStore() async {
    try {
      storeAvailable = await _iap.isAvailable();
    } catch (_) {
      storeAvailable = false;
    }
    if (!storeAvailable) plans = const [];
    notifyListeners();
    return storeAvailable;
  }

  Future<List<ProPlan>> _queryPlans() async {
    final response = await _iap.queryProductDetails({
      MonetizationConfig.subscriptionId,
      MonetizationConfig.lifetimeId,
    });
    if (response.error != null && response.productDetails.isEmpty)
      throw StateError('Google Play offers unavailable');
    return ProPlan.fromStore(
      response.productDetails.whereType<GooglePlayProductDetails>().toList(),
    );
  }

  Future<void> loadPlans() async {
    if (loadingPlans || purchasing) return;
    loadingPlans = true;
    plans = const [];
    error = null;
    notifyListeners();
    try {
      if (await _checkStore()) plans = await _queryPlans();
    } catch (_) {
      plans = const [];
    } finally {
      loadingPlans = false;
      notifyListeners();
    }
  }

  Future<void> buy(ProPlan plan) async {
    if (purchasing || pending || isPro || !plan.valid) return;
    purchasing = true;
    error = null;
    notifyListeners();
    try {
      // Never turn a missing free trial into a paid base-plan purchase
      // without the person reviewing the new terms and tapping again.
      if (!await _checkStore()) throw StateError('Store unavailable');
      plans = await _queryPlans();
      final fresh = plans.where((p) => p.kind == plan.kind).firstOrNull;
      if (fresh == null || !plan.samePurchaseTerms(fresh)) {
        purchasing = false;
        error = 'The offer has changed. Review the current terms before continuing.';
        notifyListeners();
        return;
      }
      final details = fresh.purchaseProduct;
      final started = await _iap.buyNonConsumable(
        purchaseParam: GooglePlayPurchaseParam(
          productDetails: details,
          offerToken: details.offerToken,
        ),
      );
      if (!started) throw StateError('Purchase did not start.');
    } catch (_) {
      purchasing = false;
      error = 'Could not start the purchase. Please try again.';
      notifyListeners();
      unawaited(refresh());
    }
  }

  /// For "Restore purchases": true when this account owns Pro.
  Future<bool> restore() async {
    if (!await refresh()) throw StateError('Google Play unavailable');
    return isPro;
  }

  Future<void> _onPurchases(List<PurchaseDetails> updates) async {
    for (final purchase in updates) {
      final lifetime = purchase.productID == MonetizationConfig.lifetimeId;
      final ours =
          lifetime || purchase.productID == MonetizationConfig.subscriptionId;
      if (ours) {
        switch (purchase.status) {
          case PurchaseStatus.pending:
            pending = true;
          case PurchaseStatus.purchased || PurchaseStatus.restored:
            purchasing = pending = false;
            await _save(
              lifetime: lifetime || ownsLifetime,
              subscription: !lifetime || subscribed,
            );
          case PurchaseStatus.error:
            purchasing = pending = false;
            error = 'The purchase did not go through. Please try again.';
          case PurchaseStatus.canceled:
            purchasing = pending = false;
        }
      }
      if (purchase.pendingCompletePurchase) {
        await _iap.completePurchase(purchase);
      }
    }
    notifyListeners();
    if (!kDebugMode && isAndroidPlatform) unawaited(refresh());
  }

  Future<void> _save({
    required bool lifetime,
    required bool subscription,
  }) async {
    if (lifetime == ownsLifetime && subscription == subscribed) return;
    ownsLifetime = lifetime;
    subscribed = subscription;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_lifetimeKey, lifetime);
    await prefs.setBool(_subscribedKey, subscription);
  }

  @override
  void dispose() {
    _purchases?.cancel();
    _previewTimer?.cancel();
    _previewElapsed.stop();
    super.dispose();
  }
}
