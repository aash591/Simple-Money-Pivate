import 'package:flutter/material.dart';

import '../../components/money_amount_text.dart';

/// Shared compact presentation for MCP review cards. Values receive equal
/// space, rather than being pushed off-screen by long names or large text.
class SuggestionReviewHeading extends StatelessWidget {
  const SuggestionReviewHeading(
    this.title, {
    super.key,
    this.subtitle,
    this.destructive = false,
  });
  final String title;
  final String? subtitle;
  final bool destructive;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          title,
          style: theme.textTheme.titleMedium?.copyWith(
            fontWeight: FontWeight.w700,
            color: destructive ? theme.colorScheme.error : null,
          ),
        ),
        if (subtitle != null) ...[
          const SizedBox(height: 3),
          Text(
            subtitle!,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ],
    );
  }
}

/// The same quiet identity block used across account and holding reviews.
class SuggestionReviewIdentity extends StatelessWidget {
  const SuggestionReviewIdentity({
    super.key,
    required this.icon,
    required this.title,
    required this.subtitle,
    this.label,
    this.end,
  });
  final Widget icon;
  final String title, subtitle;
  final String? label;
  final Widget? end;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: theme.colorScheme.onSurface.withValues(alpha: .045),
        borderRadius: BorderRadius.circular(18),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (label != null) ...[
            Text(label!, style: muted),
            const SizedBox(height: 6),
          ],
          Row(
            children: [
              icon,
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(subtitle, style: muted),
                  ],
                ),
              ),
            ],
          ),
          if (end != null) ...[const SizedBox(height: 9), end!],
        ],
      ),
    );
  }
}

/// A fact is allowed to grow vertically; the value remains right-aligned.
class SuggestionReviewFact extends StatelessWidget {
  const SuggestionReviewFact(
    this.label,
    this.value, {
    super.key,
    this.money = false,
    this.emphasis = false,
    this.color,
  });
  final String label, value;
  final bool money, emphasis;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    final style = theme.textTheme.bodyMedium?.copyWith(
      color: color,
      fontWeight: emphasis ? FontWeight.w700 : FontWeight.w500,
    );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(flex: 4, child: Text(label, style: muted)),
          const SizedBox(width: 12),
          Expanded(
            flex: 6,
            child: money
                ? MoneyAmountText(value, style: style, textAlign: TextAlign.end)
                : Text(value, style: style, textAlign: TextAlign.end),
          ),
        ],
      ),
    );
  }
}

/// A callout for implications that affect the approval decision.
class SuggestionReviewNotice extends StatelessWidget {
  const SuggestionReviewNotice(
    this.message, {
    super.key,
    this.destructive = false,
  });
  final String message;
  final bool destructive;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = destructive
        ? theme.colorScheme.error
        : theme.colorScheme.onSurfaceVariant;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: destructive
            ? theme.colorScheme.error.withValues(alpha: .08)
            : theme.colorScheme.onSurface.withValues(alpha: .045),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            destructive
                ? Icons.warning_amber_rounded
                : Icons.info_outline_rounded,
            color: color,
            size: 19,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              message,
              style: theme.textTheme.bodySmall?.copyWith(color: color),
            ),
          ),
        ],
      ),
    );
  }
}

/// Show repository-generated field diffs in a compact, readable form.
/// Older unstructured lines are kept verbatim instead of being guessed.
class SuggestionReviewChanges extends StatelessWidget {
  const SuggestionReviewChanges(this.lines, {super.key});
  final List<String> lines;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final line in lines)
          if (line.contains(': ') && line.contains(' → '))
            SuggestionReviewFact(
              line.substring(0, line.indexOf(': ')),
              line.substring(line.indexOf(': ') + 2),
            )
          else
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 3),
              child: Text(line, style: theme.textTheme.bodyMedium),
            ),
      ],
    );
  }
}
