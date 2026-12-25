import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../../data/agent/agent_suggestion_repository.dart';
import '../../../domain/account.dart';
import '../../components/app_icon.dart';
import '../../components/money_amount_text.dart';
import 'suggestion_review_widgets.dart';

/// Compact, review-only preview for suggestions without a dedicated ledger card.
/// Every detail is retained; action effects are visually separated from identity.
class StructuredSuggestionPreview extends StatelessWidget {
  const StructuredSuggestionPreview({super.key, required this.suggestion});
  final AgentSuggestion suggestion;

  @override
  Widget build(BuildContext context) {
    final s = suggestion;
    final p = s.payload;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final applied = s.status == AgentSuggestionStatus.applied;

    String heading = s.summary;
    String? caption;
    String? primary;
    String? amount;
    String? effect;
    Widget? artwork;
    var lines = s.detail;
    switch (s.kind) {
      case AgentSuggestionKind.newCategory:
        heading = 'Create category';
        caption = p['type'] == 'income'
            ? 'Income category'
            : 'Expense category';
        primary = s.detail.firstOrNull ?? p['name'] as String?;
        artwork = AppIcon(p['icon'] as String?, size: 32);
        effect = applied
            ? 'Category created.'
            : 'Adds a category only. No transactions or balances change.';
        lines = const [];
      case AgentSuggestionKind.debtEntry:
        final kind = p['kind'];
        heading = switch (kind) {
          'lend' => 'Lend money',
          'borrow' => 'Borrow money',
          'collect' => 'Receive repayment',
          'repay' => 'Pay back debt',
          _ => 'Record debt',
        };
        primary = p['personName'] as String?;
        artwork = Icon(
          Icons.person_outline_rounded,
          color: scheme.primary,
          size: 30,
        );
        final date = DateTime.tryParse('${p['date']}');
        caption = date == null ? null : DateFormat('d MMM yyyy').format(date);
        if (p['amount'] is int) {
          amount = formatAccountMoney(
            p['amount'] as int,
            currency: p['currency'] as String? ?? 'INR',
            digits: p['digits'] as int? ?? 2,
          );
        }
        break;
      case AgentSuggestionKind.smsCorrection:
        if (p['loanRecoveryKey'] != null) {
          heading = 'Teach loan repayment';
          primary = applied ? 'Mapping saved' : 'Match future payments';
          artwork = Icon(
            Icons.account_balance_outlined,
            color: scheme.primary,
            size: 26,
          );
          effect = 'Remembers the paying account and loan only. No payment is recorded by approval.';
        } else {
          heading = p['dismiss'] == true
              ? 'Dismiss bank message'
              : 'Review bank message';
          primary = s.summary;
          artwork = Icon(Icons.sms_outlined, color: scheme.primary, size: 26);
          effect = p['dismiss'] == true
              ? 'This message will not be saved as a transaction.'
              : 'Review the proposed corrections before approval.';
        }
        break;
      case AgentSuggestionKind.statementLayout:
        heading = 'Statement layout';
        primary = p['fileName'] as String?;
        artwork = Icon(
          Icons.table_chart_outlined,
          color: scheme.primary,
          size: 26,
        );
        effect = applied
            ? 'Layout saved. Import the statement again to review transactions.'
            : 'Saves the column layout. Transactions are not imported by approval alone.';
        break;
      case AgentSuggestionKind.developerFeedback:
        heading = 'Send developer feedback';
        primary = switch (p['kind']) {
          'missing_tool' => 'AI tool missing',
          'feature_request' => 'Feature request',
          'bug' => 'Problem',
          _ => 'Feedback',
        };
        caption = 'Review the message below';
        artwork = Icon(Icons.forum_outlined, color: scheme.primary, size: 26);
        lines = [AgentSuggestionRepository.feedbackText(p)];
        effect = applied ? 'Feedback sent.' : 'Approval sends this exact message to the developer. It cannot be undone.';
        break;
      default:
        break;
    }
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SuggestionReviewHeading(heading, destructive: p['dismiss'] == true),
          if (primary != null || caption != null || amount != null) ...[
            const SizedBox(height: 10),
            SuggestionReviewIdentity(
              icon: artwork ?? Icon(Icons.info_outline, color: scheme.primary),
              title: primary ?? heading,
              subtitle: caption ?? '',
              end: amount == null
                  ? null
                  : MoneyAmountText(
                      amount,
                      style: theme.textTheme.titleLarge?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
            ),
          ],
          if (lines.isNotEmpty) ...[
            const SizedBox(height: 12),
            if (s.kind != AgentSuggestionKind.developerFeedback)
              Text(
                s.kind == AgentSuggestionKind.statementLayout
                    ? 'Column mapping & sample'
                    : s.kind == AgentSuggestionKind.debtEntry
                    ? 'What this records'
                    : 'Proposed details',
                style: theme.textTheme.titleSmall,
              ),
            for (final (i, line) in lines.indexed) ...[
              if (i != 0 && s.kind != AgentSuggestionKind.developerFeedback)
                const Divider(height: 1),
              SuggestionDetailLine(line),
            ],
          ],
          if (effect != null) ...[
            const SizedBox(height: 8),
            SuggestionReviewNotice(
              effect,
              destructive:
                  p['dismiss'] == true ||
                  (s.kind == AgentSuggestionKind.developerFeedback && !applied),
            ),
          ],
        ],
      ),
    );
  }
}

/// Formats repository-produced change lines without discarding historical detail.
class SuggestionDetailLine extends StatelessWidget {
  const SuggestionDetailLine(this.line, {super.key});
  final String line;
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final split = line.indexOf(': ');
    final structured = split > 0 && split < 30 && !line.contains('\n');
    if (structured && line.length < 75) {
      return SuggestionReviewFact(
        line.substring(0, split),
        line.substring(split + 2),
      );
    }
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: structured
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  line.substring(0, split),
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  line.substring(split + 2),
                  style: theme.textTheme.bodyMedium,
                ),
              ],
            )
          : Text(line, style: theme.textTheme.bodyMedium),
    );
  }
}
