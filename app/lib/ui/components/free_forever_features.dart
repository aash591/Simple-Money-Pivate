import 'package:flutter/material.dart';

import '../../domain/holding.dart';
import '../../state/pro_controller.dart';
import 'common.dart';

/// The same permanent free-plan promises wherever we introduce Pro. Each item
/// is named independently; allowances follow the actual policy, not a promo.
class FreeForeverFeatures extends StatelessWidget {
  const FreeForeverFeatures({
    super.key,
    this.smsSupported = false,
    this.driveSupported = true,
  });

  final bool smsSupported;
  final bool driveSupported;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final limited = ProController.enforceLimits;
    String holdingLabel(HoldingKind kind, String label) {
      if (!limited) return label;
      final count = ProController.freeHoldingsOf(kind);
      return count == null ? 'Unlimited $label' : '$count $label';
    }

    final features = <String>[
      'Transactions',
      'Accounts',
      'Multiple currencies',
      'Categories',
      'Transfers',
      if (smsSupported) 'Auto SMS tracking',
      'Home dashboard',
      'Spending charts',
      limited
          ? '${ProController.freeBudgets} category budgets'
          : 'Category budgets',
      'Total monthly budget',
      'Recurring bills',
      'Debts & paybacks',
      'Loans & EMIs',
      holdingLabel(HoldingKind.stock, 'stocks'),
      holdingLabel(HoldingKind.fund, 'mutual funds'),
      holdingLabel(HoldingKind.etf, 'ETFs'),
      holdingLabel(HoldingKind.crypto, 'crypto holdings'),
      holdingLabel(HoldingKind.metal, 'metal holdings'),
      holdingLabel(HoldingKind.forex, 'forex holdings'),
      'Everyday tools',
      'Import statements',
      'Export data',
      'Backup & restore',
      'Simple theme',
      '4 accent colors',
      if (driveSupported) 'Drive backup',
    ];
    Widget feature(String label) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.check_rounded, size: 18, color: theme.colorScheme.primary),
          const SizedBox(width: 7),
          Expanded(child: Text(label, style: theme.textTheme.bodyMedium)),
        ],
      ),
    );
    return Column(
      key: const Key('free-forever-features'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          header: true,
          child: Text(
            'Free forever',
            style: theme.textTheme.headlineSmall?.copyWith(
              fontWeight: FontWeight.w800,
              letterSpacing: -.4,
            ),
          ),
        ),
        const SizedBox(height: 5),
        Text(
          'All these features stay free. No ads. No Simple Money account needed to track your money.',
          style: theme.textTheme.bodyMedium?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
            height: 1.35,
          ),
        ),
        const SizedBox(height: 12),
        MoneyCard(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          child: LayoutBuilder(
            builder: (context, box) {
              final largeText = MediaQuery.textScalerOf(context).scale(14) > 17;
              final twoColumns = box.maxWidth >= 290 && !largeText;
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (twoColumns)
                    for (var i = 0; i < features.length; i += 2)
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(child: feature(features[i])),
                          const SizedBox(width: 10),
                          Expanded(
                            child: i + 1 < features.length
                                ? feature(features[i + 1])
                                : const SizedBox.shrink(),
                          ),
                        ],
                      )
                  else
                    for (final label in features) feature(label),
                  if (driveSupported) ...[
                    const Divider(height: 18),
                    Text(
                      'Drive backup: Android devices stay separate; web browsers using the same Google account share web data. Google sign-in is needed for Drive backup, not local tracking.',
                      style: theme.textTheme.bodySmall?.copyWith(height: 1.4),
                    ),
                  ],
                ],
              );
            },
          ),
        ),
        const SizedBox(height: 8),
        Text(
          "Your saved money records won't be locked without a subscription.",
          style: theme.textTheme.bodySmall?.copyWith(height: 1.35),
        ),
      ],
    );
  }
}
