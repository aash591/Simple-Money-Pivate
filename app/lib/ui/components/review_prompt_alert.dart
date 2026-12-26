import 'package:flutter/material.dart';

import '../../data/play_store.dart';
import '../../state/review_prompt.dart';
import '../more/help/report_issue_screen.dart';
import '../theme/sheet_colors.dart';
import 'adaptive_sheet.dart';
import 'app_toast.dart';
import 'feature_page.dart';

/// Asks for a rating on Google Play if [ReviewPrompt] says it's time, having
/// just added a transaction ([savesBefore] is the count before the sheet
/// opened, so a sheet closed without saving never asks).
///
/// The same review link is available to everyone. Feedback is independent
/// from rating; no score is collected or used to route users.
Future<void> maybeAskForReview(
  BuildContext context, {
  required int savesBefore,
  ReviewPrompt? prompt,
}) async {
  final review = prompt ?? ReviewPrompt.instance;
  if (review.saves <= savesBefore || !review.due) return;
  // Let the sheet finish closing, so the two never overlap.
  await Future<void>.delayed(const Duration(milliseconds: 450));
  if (!context.mounted || !(ModalRoute.of(context)?.isCurrent ?? true)) {
    return;
  }
  final answer =
      await showAdaptiveSheet<ReviewAnswer>(
        context,
        builder: (_) => const _ReviewSheet(),
      ) ??
      ReviewAnswer.later;
  await review.answer(answer);
  if (answer == ReviewAnswer.rate) {
    try {
      await openPlayStorePage();
    } catch (_) {
      if (context.mounted) {
        showAppToast(
          context,
          'Could not open Google Play. You can try again from Help.',
        );
      }
    }
  } else if (answer == ReviewAnswer.feedback && context.mounted) {
    await Navigator.of(context)
        .push(FeatureRoute<void>(const ReportIssueScreen()));
  }
}

class _ReviewSheet extends StatelessWidget {
  const _ReviewSheet();

  @override
  Widget build(BuildContext context) {
    final colors = SheetColors.of(context);
    return SheetPage(
      header: const SheetHeader('Rate SimpleMoney'),
      bodyPadding: const EdgeInsets.fromLTRB(24, 8, 24, 8),
      body: Column(
        children: [
          Icon(Icons.rate_review_outlined, size: 40, color: colors.text),
          const SizedBox(height: 12),
          Text(
            'How is Simple Money working for you?',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.w700,
              color: colors.text,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            'An honest review helps others decide. You can also send feedback directly or simply keep using the app.',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 14, height: 1.4, color: colors.muted),
          ),
        ],
      ),
      actions: Padding(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            OutlinedButton(
              onPressed: () => Navigator.of(context).pop(ReviewAnswer.rate),
              child: const Text('Rate on Google Play'),
            ),
            OutlinedButton(
              onPressed: () => Navigator.of(context).pop(ReviewAnswer.feedback),
              child: const Text('Send feedback'),
            ),
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('Not now'),
            ),
          ],
        ),
      ),
    );
  }
}
