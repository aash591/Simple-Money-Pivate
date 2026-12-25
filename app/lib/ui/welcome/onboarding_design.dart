import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../domain/account.dart';
import '../../domain/currency.dart';
import '../components/common.dart';
import '../components/glass_surface.dart';
import '../components/money_amount_text.dart';
import 'privacy_card.dart';

/// Onboarding stays in a comfortable reading column on a wide window. Small
/// phones keep the whole available height; each page scrolls independently
/// while its primary action remains at the bottom.
class OnboardingFrame extends StatelessWidget {
  const OnboardingFrame({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => GlassPage(
    fadeContent: false,
    child: Scaffold(
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, viewport) => Center(
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth: 520,
                maxHeight: viewport.maxWidth >= 720
                    ? math.min(viewport.maxHeight, 800)
                    : viewport.maxHeight,
              ),
              child: SizedBox.expand(child: child),
            ),
          ),
        ),
      ),
    ),
  );
}

/// Compact, consistent stage: real app artwork, a readable heading, then
/// only the information needed to make the next choice.
class OnboardingStage extends StatelessWidget {
  const OnboardingStage({
    super.key,
    required this.art,
    required this.title,
    required this.description,
    this.children = const [],
  });
  final Widget art;
  final String title, description;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        HeroSlot(
          slotHeight: 124,
          child: FittedBox(fit: BoxFit.scaleDown, child: art),
        ),
        const SizedBox(height: 12),
        Semantics(
          header: true,
          child: Text(
            title,
            style: theme.textTheme.headlineMedium?.copyWith(
              fontWeight: FontWeight.w700,
              letterSpacing: -.5,
              height: 1.15,
            ),
          ),
        ),
        const SizedBox(height: 8),
        Text(
          description,
          style: theme.textTheme.bodyLarge?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
            height: 1.4,
          ),
        ),
        ...children,
        const SizedBox(height: 16),
      ],
    );
  }
}

/// Two or three short reassurances in the normal app surface, grouped rather
/// than spread across a page as separate paragraphs.
class OnboardingInfoCard extends StatelessWidget {
  const OnboardingInfoCard(this.points, {super.key});
  final List<(IconData, String)> points;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return MoneyCard(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var i = 0; i < points.length; i++) ...[
            if (i > 0) const SizedBox(height: 12),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(points[i].$1, size: 20, color: theme.colorScheme.primary),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    points[i].$2,
                    style: theme.textTheme.bodyMedium?.copyWith(height: 1.35),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

/// A labeled, synthetic example of the actual SMS-to-category workflow. It
/// is an illustration, not a screenshot, bank record or claim that a given
/// bank's message format is necessarily recognized.
class OnboardingSmsExample extends StatelessWidget {
  const OnboardingSmsExample({super.key, this.currency});
  final Currency? currency;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final code = currency?.code ?? 'INR';
    final digits = currency?.digits ?? 2;
    final value = code == 'INR'
        ? 240
        : code == 'JPY'
        ? 2400
        : 24;
    final amount = formatAccountMoney(
      value * math.pow(10, digits).toInt(),
      currency: code,
      digits: digits,
    );
    return MoneyCard(
      featured: true,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Example · bank SMS',
            style: theme.textTheme.labelMedium?.copyWith(
              color: colors.onSurfaceVariant,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Icon(
                Icons.mark_chat_read_outlined,
                size: 22,
                color: colors.primary,
              ),
              const SizedBox(width: 10),
              Expanded(child: Text('$amount paid at a grocery store')),
            ],
          ),
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 6),
            child: Divider(height: 8),
          ),
          Row(
            children: [
              Icon(
                Icons.shopping_basket_outlined,
                size: 24,
                color: colors.primary,
              ),
              const SizedBox(width: 10),
              Expanded(
                flex: 3,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Groceries', style: theme.textTheme.titleSmall),
                    Text(
                      'Suggested category',
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                flex: 2,
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerRight,
                  child: MoneyAmountText(
                    amount,
                    style: theme.textTheme.titleMedium,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// A lightweight trust note. Wrap avoids an overflow at accessibility text
/// sizes and doesn't force a fixed number of badges on small phones.
class OnboardingTrust extends StatelessWidget {
  const OnboardingTrust({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Wrap(
      spacing: 16,
      runSpacing: 10,
      children: [
        for (final (icon, label) in const [
          (Icons.lock_outline_rounded, 'Private by default'),
          (Icons.block_rounded, 'No ads'),
        ])
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 16, color: theme.colorScheme.primary),
              const SizedBox(width: 6),
              Flexible(child: Text(label, style: theme.textTheme.bodySmall)),
            ],
          ),
      ],
    );
  }
}
