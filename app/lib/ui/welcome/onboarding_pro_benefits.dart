import 'package:flutter/material.dart';

import '../../state/pro_controller.dart';
import '../components/common.dart';

/// Explain the actual extra capabilities before the optional local preview.
class OnboardingProBenefits extends StatelessWidget {
  const OnboardingProBenefits({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final pro = ProController.instance;
    final benefits = <(IconData, String)>[
      if (pro.aiRequiresPro) (Icons.auto_awesome_rounded, 'AI assistant'),
      if (ProController.enforceLimits) ...[
        (Icons.insights_rounded, 'Spending insights and cash-flow forecasts'),
        (Icons.savings_outlined, 'Savings goals and loan repayment planning'),
        (Icons.description_outlined, 'Financial reports and PDF summaries'),
        (Icons.devices_rounded, 'All-device sync (Google sign-in required)'),
        (Icons.pie_chart_rounded, 'Unlimited budgets and holdings'),
        (Icons.palette_outlined, 'Premium themes, colors and wallpaper'),
      ],
    ];
    if (benefits.isEmpty) return const SizedBox.shrink();
    return MoneyCard(
      key: const Key('onboarding-pro-benefits'),
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'What Pro adds',
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 8),
          for (final (icon, label) in benefits)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(icon, size: 18, color: theme.colorScheme.primary),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(label, style: theme.textTheme.bodyMedium),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
