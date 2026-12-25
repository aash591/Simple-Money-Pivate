import 'package:flutter/material.dart';

import '../../components/app_icon.dart';
import '../../components/common.dart';
import '../../components/info_guide.dart';

/// One AI app's logo in a round badge: Claude and ChatGPT by name, a robot
/// for anything else.
class AiAppLogo extends StatelessWidget {
  const AiAppLogo(this.name, {super.key, this.size = 40});
  final String name;
  final double size;

  static String? brandKey(String name) {
    final n = name.toLowerCase();
    if (n.contains('claude') || n.contains('anthropic')) return 'brand:claude';
    if (n.contains('chatgpt') || n.contains('openai')) return 'brand:openai';
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final key = brandKey(name);
    if (key == null) return IconTile(Icons.smart_toy_outlined, size: size);
    final theme = Theme.of(context);
    return Container(
      width: size,
      height: size,
      padding: EdgeInsets.all(size * .14),
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: theme.colorScheme.surface,
        border: Border.all(
          color: theme.colorScheme.outlineVariant.withValues(alpha: .6),
        ),
      ),
      child: AppIcon(key, size: size * .72),
    );
  }
}

/// Claude and ChatGPT side by side, slightly overlapping.
class AiLogos extends StatelessWidget {
  const AiLogos({super.key, this.size = 40});
  final double size;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: SizedBox(
      width: size * 1.7,
      height: size,
      child: Stack(
        children: [
          AiAppLogo('Claude', size: size),
          Positioned(
            left: size * .7,
            child: AiAppLogo('ChatGPT', size: size),
          ),
        ],
      ),
    ),
  );
}

const aiAssistantGuide = InfoGuide(
  title: 'About AI assistant',
  art: AiLogos(size: 56),
  headline: 'Ask an AI app about your money',
  summary:
      'Connect ChatGPT or Claude once using a custom connection (MCP). '
      'They can help during a timed session. Review suggested changes before applying them.',
  steps: [
    GuideStep(
      'Connect an app',
      'Choose ChatGPT or Claude and follow the setup shown for your AI app.',
      path: ['More', 'AI assistant', 'Connect an AI app'],
    ),
    GuideStep(
      'Start access',
      'Choose a time limit. The session stops automatically, or you can stop it yourself.',
      path: ['AI assistant', 'Start session'],
    ),
    GuideStep(
      'Review changes',
      'Suggested changes wait for you. Open a suggestion to see its effect before approving.',
      path: ['AI assistant', 'Review suggestions'],
    ),
    GuideStep(
      'Disconnect anytime',
      'Remove an app if you no longer want it to access your records.',
      path: ['AI assistant', 'Connected apps'],
    ),
  ],
  sections: [
    GuideSection('Privacy', [
      GuideTip(
        Icons.shield_outlined,
        'Access is time limited',
        'AI apps can access data only during a session. The AI provider handles data according to its own privacy policy.',
      ),
      GuideTip(
        Icons.fact_check_outlined,
        'You approve changes',
        'Check what the suggestion will change. Some approved changes cannot be undone.',
      ),
    ]),
  ],
);

const aiPromptGuide = InfoGuide(
  title: 'What to ask AI',
  art: AiLogos(size: 48),
  headline: 'Start with a question',
  summary: 'Tap an example to copy it, then paste it into your connected AI app while a session is active.',
  sections: [
    GuideSection('Record and organize', [
      GuideTip.prompt(
        'Add transactions',
        'Add these to SimpleMoney as transactions, using my accounts and '
            'categories: ',
      ),
      GuideTip.prompt(
        'Teach the app missed SMS',
        'Look at the SMS SimpleMoney missed and teach it each payment format '
            'that repeats. Only teach ones that give an account or a clear '
            'category. I’ll pick the other in SMS review, so tell me which. '
            'Once it works, remind me to share it.',
      ),
      GuideTip.prompt(
        'Fix loan payments read as income',
        'My bank\'s loan recovery SMS says "credited" but money leaves my account. '
            'Suggest a debit parser rule for that format and help match payments to my configured loan.',
      ),
      GuideTip.prompt(
        'Read a waiting statement',
        'Check the statements waiting in SimpleMoney and suggest a layout for '
            'each, so I can import them.',
      ),
      GuideTip.prompt(
        'Sort SMS waiting for review',
        'Go through my SMS waiting for review and suggest the right category '
            'and account for each.',
      ),
      GuideTip.prompt(
        'Fix uncategorised spending',
        'Find my transactions still under Personal and suggest a category for '
            'each payee.',
      ),
    ]),
    GuideSection('Loans, recurring and investments', [
      GuideTip.prompt(
        'Find recurring payments',
        'Find my subscriptions, rent, premiums and other payments that repeat, '
            'and suggest them as recurring payments.',
      ),
      GuideTip.prompt(
        'Add a loan',
        'Here’s my loan statement. Add the loan with every payment made so '
            'far.',
      ),
      GuideTip.prompt(
        'Change loan repayment terms',
        'My lender revised my existing loan. Suggest the new confirmed terms '
            'from their effective date, without changing earlier payments: ',
      ),
      GuideTip.prompt(
        'Set up my portfolio',
        'Here’s my broker statement. Add the broker, then each stock, fund '
            'or coin I hold with what I paid, so my portfolio matches it.',
      ),
      GuideTip.prompt(
        'Record a purchase',
        'I bought 10 units of Parag Parikh Flexi Cap today at today’s NAV. '
            'Record it in my portfolio.',
      ),
    ]),
    GuideSection('Understand your money', [
      GuideTip.prompt(
        'See where money went',
        'Where did my money go last month? Break it down by category and top '
            'payees.',
      ),
    ]),
  ],
);
