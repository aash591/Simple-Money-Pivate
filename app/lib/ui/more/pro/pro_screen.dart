import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show SystemUiOverlayStyle;
import 'package:package_info_plus/package_info_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../data/monetization_config.dart';
import '../../../data/play_store.dart';
import '../../../data/platform_info.dart';
import '../../../state/pro_controller.dart';
import '../../../state/sync_controller.dart';
import 'pro_preview_card.dart';
import '../../../state/vibration_settings.dart';
import '../../components/app_back_button.dart';
import '../../components/tab_header.dart';
import '../../components/action_buttons.dart';
import '../../components/app_toast.dart';
import '../../components/common.dart';
import '../../components/feature_page.dart';
import '../../components/feature_content.dart';
import '../../components/free_forever_features.dart';
import '../help/about/legal_screen.dart';
import '../help/about/privacy_policy_screen.dart';
import 'pro_thanks.dart';

class ProScreen extends StatefulWidget {
  const ProScreen({super.key});
  @override
  State<ProScreen> createState() => _ProScreenState();
}

class _ProScreenState extends State<ProScreen>
    with SingleTickerProviderStateMixin {
  final _pro = ProController.instance;
  late final _confetti = AnimationController(
    vsync: this,
    duration: ConfettiBurst.burstDuration,
  );
  late bool _wasPro = _pro.isPro;
  var _selected = ProPlanKind.yearly;
  bool _restoring = false;

  @override
  void initState() {
    super.initState();
    if (_pro.storeAvailable && _pro.plans.isEmpty) unawaited(_pro.loadPlans());
    _pro.addListener(_onProChanged);
  }

  @override
  void dispose() {
    _pro.removeListener(_onProChanged);
    _confetti.dispose();
    super.dispose();
  }

  void _onProChanged() {
    if (_pro.isPro && !_wasPro) {
      VibrationSettings.confirm();
      _celebrate();
    }
    _wasPro = _pro.isPro;
  }

  void _celebrate() {
    if (mounted) _confetti.forward(from: 0);
  }

  Future<void> _review() => openPlayStorePage();
  ProPlan? _plan(ProPlanKind kind) =>
      _pro.plans.where((p) => p.kind == kind && p.valid).firstOrNull;
  List<ProPlan> get _ordered => [
    for (final kind in ProPlanKind.values) ?_plan(kind),
  ];
  List<ThanksPerk> get _perks => [
    if (_pro.aiRequiresPro)
      const ThanksPerk(
        Icons.auto_awesome_rounded,
        Color(0xff7c4dff),
        'AI assistant',
        'Ask Claude or ChatGPT about your money',
      ),
    if (ProController.enforceLimits) ...[
      const ThanksPerk(
        Icons.devices_rounded,
        Color(0xff0f9d7a),
        'All-device sync',
        'Share one ledger across Android and web with a linked Google Drive account',
      ),
      const ThanksPerk(
        Icons.assessment_outlined,
        Color(0xff0f9d7a),
        'Cash-flow reports & PDFs',
        'See how money moved and export a report for any period',
      ),
      const ThanksPerk(
        Icons.calculate_outlined,
        Color(0xff0f9d7a),
        'Loan repayment planner',
        'See the interest and time extra payments could save on supported EMI loans',
      ),
      const ThanksPerk(
        Icons.savings_rounded,
        Color(0xff0f9d7a),
        'Savings goals',
        'Know how much to set aside to reach a target on time',
      ),

      const ThanksPerk(
        Icons.show_chart_rounded,
        Color(0xff0f9d7a),
        'Cash-flow forecast',
        'Know what cash could be left after upcoming bills',
      ),

      const ThanksPerk(
        Icons.insights_rounded,
        Color(0xff2962ff),
        'Spending insights',
        'Find what changed, what repeats and where your budgets stand',
      ),
      const ThanksPerk(
        Icons.pie_chart_rounded,
        Color(0xff0f9d7a),
        'Unlimited budgets',
        'Add more category budgets beyond the free monthly allowance',
      ),
      const ThanksPerk(
        Icons.palette_rounded,
        Color(0xffe0457b),
        'Premium appearance',
        'Make Simple Money feel like yours with themes, colors and wallpapers',
      ),
      const ThanksPerk(
        Icons.stacked_line_chart_rounded,
        Color(0xffe8830c),
        'Unlimited portfolio holdings',
        'Funds, ETFs, crypto, metals and foreign currencies',
      ),
    ],
  ];

  Future<void> _restore() async {
    setState(() => _restoring = true);
    try {
      final owned = await _pro.restore();
      if (mounted)
        showAppToast(
          context,
          owned
              ? 'Pro restored'
              : 'No Pro purchase found on this Google account',
        );
    } catch (_) {
      if (mounted)
        showAppToast(
          context,
          'Could not check purchases. Try again when Google Play is available.',
        );
    } finally {
      if (mounted) setState(() => _restoring = false);
    }
  }

  Future<void> _manage() async {
    try {
      final info = await PackageInfo.fromPlatform();
      final opened = await launchUrl(
        Uri.https('play.google.com', '/store/account/subscriptions', {
          'sku': MonetizationConfig.subscriptionId,
          'package': info.packageName,
        }),
        mode: LaunchMode.externalApplication,
      );
      if (!opened && mounted)
        showAppToast(
          context,
          'Open Google Play > Payments & subscriptions to manage your plan.',
        );
    } catch (_) {
      if (mounted)
        showAppToast(
          context,
          'Open Google Play > Payments & subscriptions to manage your plan.',
        );
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _pro,
    builder: (context, _) =>
        _pro.isPro ? _ownedPage(context) : _purchasePage(context),
  );

  Widget _purchasePage(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final plans = _ordered;
    final perks = _perks;
    final annual = _plan(ProPlanKind.yearly);
    final monthly = _plan(ProPlanKind.monthly);
    final selected = _plan(_selected) ?? plans.firstOrNull;
    final locale = View.of(context).platformDispatcher.locale;
    final savings = ProOfferCopy.yearlySaving(annual, monthly);
    final monthlyEquivalent = annual == null
        ? null
        : ProOfferCopy.monthlyEquivalent(annual, locale);
    final sync = SyncScope.maybeOf(context);
    final trial = annual?.trialInfo;
    final previewSupported = _pro.featureLimitsEnabled || _pro.aiRequiresPro;

    Widget heading(String title) => Text(
      title,
      style: text.titleLarge?.copyWith(fontWeight: FontWeight.w800),
    );

    // One ordered scroll. In particular, the checkout CTA is not docked
    // over the opening Free section. The user sees the free commitment
    // and what the optional extras do before any offer or price.
    return FeaturePage(
      title: 'Simple Money Pro',
      titleIcon: Icon(Icons.workspace_premium_rounded, color: scheme.primary),
      actions: [
        IconButton(
          tooltip: 'Restore an existing purchase',
          onPressed: _restoring || _pro.purchasing || _pro.pending
              ? null
              : _restore,
          icon: const Icon(Icons.restore_rounded),
        ),
      ],
      child: ListView(
        key: const Key('pro-features-scroll'),
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 24),
        children: [
          FreeForeverFeatures(
            key: const Key('pro-free-forever'),
            smsSupported: isAndroidPlatform,
            driveSupported: sync?.supported ?? true,
          ),
          if (perks.isNotEmpty) ...[
            const SizedBox(height: 28),
            heading('What Pro adds'),
            const SizedBox(height: 6),
            Text(
              ProOfferCopy.headline(locale, annual),
              style: text.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
            ),
            const SizedBox(height: 12),
            MoneyCard(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (final perk in perks) ...[
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(perk.icon, size: 22, color: scheme.primary),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                perk.title,
                                style: text.titleSmall?.copyWith(
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              const SizedBox(height: 3),
                              Text(
                                perk.subtitle,
                                style: text.bodySmall?.copyWith(
                                  color: scheme.onSurfaceVariant,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    if (perk != perks.last) const SizedBox(height: 14),
                  ],
                ],
              ),
            ),
          ],
          if (previewSupported || trial != null) ...[
            const SizedBox(height: 28),
            heading('Preview and trial'),
            const SizedBox(height: 12),
            if (previewSupported) const ProPreviewCard(),
            if (previewSupported && trial != null) const SizedBox(height: 12),
            if (trial != null)
              MoneyCard(
                padding: const EdgeInsets.all(16),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(Icons.event_available_outlined, color: scheme.primary),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Google Play trial available',
                            style: text.titleSmall?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            'An eligible annual trial offers ${trial.durationLabel} free. '
                            'Review the renewal price and cancellation terms below before choosing it.',
                            style: text.bodyMedium,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
          ],
          const SizedBox(height: 28),
          heading('Plans and pricing'),
          const SizedBox(height: 6),
          Text(
            'No ads on either plan. Choose Pro only if the extras are useful to you.',
            style: text.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
          ),
          const SizedBox(height: 12),
          if (_pro.loadingPlans)
            const Center(
              child: Padding(
                padding: EdgeInsets.all(20),
                child: CircularProgressIndicator(),
              ),
            )
          else if (plans.isEmpty)
            MoneyCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    _pro.storeAvailable
                        ? 'Pro plans are unavailable right now.'
                        : 'Google Play isn\'t available on this device.',
                  ),
                  const SizedBox(height: 8),
                  TextButton(
                    onPressed: _pro.loadPlans,
                    child: const Text('Try again'),
                  ),
                ],
              ),
            )
          else
            for (final plan in plans)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: _PurchasePlanCard(
                  key: ValueKey('pro-plan-${plan.kind.name}'),
                  plan: plan,
                  selected: plan.kind == selected?.kind,
                  equivalent: plan.kind == ProPlanKind.yearly
                      ? monthlyEquivalent
                      : null,
                  savings: plan.kind == ProPlanKind.yearly ? savings : null,
                  onTap: _pro.purchasing || _pro.pending
                      ? null
                      : () => setState(() => _selected = plan.kind),
                ),
              ),
          const SizedBox(height: 12),
          _paymentFooter(context, !_pro.loadingPlans ? selected : null),
          Wrap(
            alignment: WrapAlignment.center,
            spacing: 8,
            children: [
              TextButton(
                onPressed: () =>
                    Navigator.of(context)
                        .push(FeatureRoute<void>(const LegalScreen())),
                child: const Text('Terms'),
              ),
              TextButton(
                onPressed: () =>
                    Navigator.of(context)
                        .push(FeatureRoute<void>(const PrivacyPolicyScreen())),
                child: const Text('Privacy'),
              ),
              TextButton(
                onPressed: _manage,
                child: const Text('Manage or cancel'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _paymentFooter(BuildContext context, ProPlan? plan) {
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_pro.error case final error?)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Text(
              error,
              style: text.bodySmall?.copyWith(color: scheme.error),
            ),
          ),
        if (_pro.pending)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(
              'Payment processing. Pro turns on once Google Play confirms.',
              style: text.bodySmall,
            ),
          ),
        if (plan != null) ...[
          Text(
            ProOfferCopy.terms(plan),
            key: const Key('pro-purchase-terms'),
            textAlign: TextAlign.center,
            style: text.bodySmall?.copyWith(height: 1.35),
          ),
          const SizedBox(height: 8),
          FilledButton(
            key: const Key('pro-purchase'),
            onPressed: _pro.purchasing || _pro.pending || _restoring
                ? null
                : () => _pro.buy(plan),
            style: FilledButton.styleFrom(
              minimumSize: const Size.fromHeight(50),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
              shape: const StadiumBorder(),
            ),
            child: _pro.purchasing
                ? const SizedBox.square(
                    dimension: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : Text(ProOfferCopy.cta(plan), textAlign: TextAlign.center),
          ),
        ],
        Center(
          child: TextButton(
            onPressed: _restoring || _pro.purchasing || _pro.pending
                ? null
                : _restore,
            child: Text(_restoring ? 'Checking…' : 'Restore purchases'),
          ),
        ),
      ],
    );
  }

  Widget _ownedPage(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final insets = MediaQuery.paddingOf(context);
    final heroHeight = (MediaQuery.sizeOf(context).height * .3)
        .clamp(200.0, 268.0)
        .toDouble();
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light.copyWith(
        statusBarColor: Colors.transparent,
        systemNavigationBarColor: Colors.transparent,
      ),
      child: Scaffold(
        backgroundColor: scheme.surface,
        body: Stack(
          children: [
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              height: insets.top + heroHeight + 40,
              child: _Hero(
                compact: heroHeight < 240,
                owned: true,
                lifetime: _pro.ownsLifetime,
                onBadgeTap: _celebrate,
                topInset: insets.top,
                onBack: () => Navigator.maybePop(context),
              ),
            ),
            Positioned.fill(
              top: insets.top + heroHeight,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: scheme.surface,
                  borderRadius: const BorderRadius.vertical(
                    top: Radius.circular(32),
                  ),
                ),
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 620),
                    child: Column(
                      children: [
                        Expanded(
                          child: ListView(
                            padding: const EdgeInsets.fromLTRB(22, 26, 22, 16),
                            children: [
                              ProThanksBody(
                                lifetime: _pro.ownsLifetime,
                                perks: _perks,
                                onReview: _review,
                              ),
                            ],
                          ),
                        ),
                        if (!_pro.ownsLifetime)
                          Padding(
                            padding: EdgeInsets.fromLTRB(
                              22,
                              8,
                              22,
                              insets.bottom + 8,
                            ),
                            child: PillButton(
                              label: 'Manage subscription',
                              onPressed: _manage,
                              primary: false,
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            Positioned.fill(
              child: ConfettiBurst(
                controller: _confetti,
                originY: insets.top + heroHeight,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _PurchasePlanCard extends StatelessWidget {
  const _PurchasePlanCard({
    super.key,
    required this.plan,
    required this.selected,
    required this.onTap,
    this.equivalent,
    this.savings,
  });
  final ProPlan plan;
  final bool selected;
  final VoidCallback? onTap;
  final String? equivalent;
  final int? savings;
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final text = theme.textTheme;
    final name = switch (plan.kind) {
      ProPlanKind.yearly => 'Annual',
      ProPlanKind.monthly => 'Monthly',
      ProPlanKind.lifetime => 'Lifetime',
    };
    final trial = plan.trialInfo;
    return Semantics(
      button: true,
      selected: selected,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(20),
          onTap: onTap,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            decoration: BoxDecoration(
              color: selected
                  ? scheme.primary.withValues(alpha: .10)
                  : scheme.surface.withValues(alpha: .38),
              borderRadius: BorderRadius.circular(20),
              border: Border.all(
                color: selected ? scheme.primary : scheme.outlineVariant,
                width: selected ? 2 : 1,
              ),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.only(top: 3),
                  child: Icon(
                    selected
                        ? Icons.check_circle_rounded
                        : Icons.radio_button_unchecked_rounded,
                    color: selected ? scheme.primary : scheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        spacing: 8,
                        runSpacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(
                            name,
                            style: text.titleMedium?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          if (savings != null)
                            Text(
                              'Approx. $savings% less',
                              style: text.labelMedium?.copyWith(
                                color: scheme.primary,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 5),
                      Text(
                        trial != null
                            ? 'Then ${ProOfferCopy.charge(plan)}'
                            : ProOfferCopy.charge(plan),
                        style: text.titleLarge?.copyWith(
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      if (trial != null)
                        Text(
                          '${trial.durationLabel} free first',
                          style: text.bodySmall?.copyWith(
                            color: scheme.primary,
                          ),
                        ),
                      if (equivalent != null)
                        Text(
                          'About $equivalent/month, billed yearly',
                          style: text.bodySmall?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      if (plan.kind == ProPlanKind.lifetime)
                        Text(
                          'One payment, no renewal',
                          style: text.bodySmall?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The top of the page: a rich gradient reaching under the status bar, with
/// the crown, the name and its promise.
class _Hero extends StatelessWidget {
  const _Hero({
    required this.compact,
    required this.owned,
    required this.lifetime,
    required this.topInset,
    required this.onBack,
    required this.onBadgeTap,
  });
  final bool owned, lifetime, compact;
  final double topInset;
  final VoidCallback onBack, onBadgeTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final deep = Color.lerp(scheme.primary, Colors.black, .45)!;
    final violet = Color.lerp(scheme.primary, const Color(0xff8b5cf6), .7)!;
    Widget glow(double size, Color color) => Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: RadialGradient(
          colors: [color.withValues(alpha: .55), color.withValues(alpha: 0)],
        ),
      ),
    );
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [deep, scheme.primary, violet],
        ),
      ),
      child: Stack(
        clipBehavior: Clip.hardEdge,
        children: [
          Positioned(top: -60, right: -40, child: glow(240, Colors.white)),
          Positioned(bottom: -30, left: -70, child: glow(220, violet)),
          if (owned) const Positioned.fill(child: SparkleField()),
          Padding(
            padding: EdgeInsets.only(top: topInset),
            child: FeatureContent(
              child: Column(
                children: [
                  Align(
                    alignment: Alignment.centerLeft,
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(
                        TabHeader.sideMargin - GlassCircleButton.edgeInset,
                        4,
                        0,
                        4,
                      ),
                      child: AppBackButton(onPressed: onBack),
                    ),
                  ),
                  if (owned)
                    // The halo adds height; pull it up so the title stays put.
                    Transform.translate(
                      offset: const Offset(0, -6),
                      child: SupporterBadge(
                        size: compact ? 50 : 64,
                        lifetime: lifetime,
                        onTap: onBadgeTap,
                      ),
                    )
                  else
                    Container(
                      width: compact ? 56 : 76,
                      height: compact ? 56 : 76,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: Colors.white.withValues(alpha: .18),
                        border: Border.all(
                          color: Colors.white.withValues(alpha: .45),
                          width: 1.5,
                        ),
                      ),
                      child: Icon(
                        Icons.workspace_premium_rounded,
                        size: compact ? 30 : 40,
                        color: Colors.white,
                      ),
                    ),
                  SizedBox(height: compact ? 10 : 16),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 24),
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            'SimpleMoney',
                            style: text.headlineMedium?.copyWith(
                              color: Colors.white,
                              fontWeight: FontWeight.w800,
                              letterSpacing: -.5,
                            ),
                          ),
                          const SizedBox(width: 8),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 4,
                            ),
                            decoration: BoxDecoration(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(20),
                            ),
                            child: Text(
                              'PRO',
                              style: text.titleMedium?.copyWith(
                                color: scheme.primary,
                                fontWeight: FontWeight.w900,
                                letterSpacing: 1,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 32),
                    child: Text(
                      owned
                          ? 'Thank you for keeping SimpleMoney growing'
                          : 'Get more from SimpleMoney',
                      textAlign: TextAlign.center,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: text.bodyLarge?.copyWith(
                        color: Colors.white.withValues(alpha: .9),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
