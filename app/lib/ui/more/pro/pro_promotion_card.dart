import 'package:flutter/material.dart';

import '../../../state/pro_controller.dart';
import '../../components/common.dart';

class ProPromotionCard extends StatelessWidget {
  const ProPromotionCard({
    super.key,
    required this.plan,
    required this.onDismiss,
    required this.onOffer,
  });
  final ProPlan plan;
  final VoidCallback onDismiss;
  final VoidCallback onOffer;

  @override
  Widget build(BuildContext context) {
    final pro = ProController.instance;
    return ListenableBuilder(
      listenable: pro,
      builder: (context, _) {
        if (pro.isPro ||
            pro.previewActive ||
            pro.pending ||
            !pro.storeAvailable ||
            !pro.plans.any((p) => plan.samePurchaseTerms(p))) {
          return const SizedBox.shrink();
        }
        final trial = plan.trialInfo;
        if (trial == null) return const SizedBox.shrink();
        final theme = Theme.of(context);
        return MoneyCard(
          featured: true,
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(
                    Icons.workspace_premium_rounded,
                    color: theme.colorScheme.primary,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Try Pro free',
                      style: theme.textTheme.titleMedium,
                    ),
                  ),
                  IconButton(
                    onPressed: onDismiss,
                    icon: const Icon(Icons.close),
                    tooltip: 'Dismiss Pro offer',
                  ),
                ],
              ),
              Text(
                '${trial.durationLabel} free, then ${ProOfferCopy.charge(plan)}. '
                'Cancel in Google Play before the trial ends to avoid the charge.',
                style: theme.textTheme.bodyMedium,
              ),
              const SizedBox(height: 6),
              Text(
                pro.aiRequiresPro
                    ? 'Ask the AI assistant about your money.'
                    : 'More room for budgets, investments and appearance.',
                style: theme.textTheme.bodySmall,
              ),
              const SizedBox(height: 8),
              Align(
                alignment: AlignmentDirectional.centerEnd,
                child: Wrap(
                  spacing: 8,
                  children: [
                    TextButton(
                      onPressed: onDismiss,
                      child: const Text('Not now'),
                    ),
                    FilledButton(
                      onPressed: onOffer,
                      child: const Text('See offer'),
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
