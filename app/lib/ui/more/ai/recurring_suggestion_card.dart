import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../../domain/account.dart';
import '../../../domain/category.dart';
import '../../../domain/recurring_payment.dart';
import '../../components/app_icon.dart';
import '../../components/money_amount_text.dart';
import 'loan_suggestion_card.dart';
import '../../components/transactions/transaction_list_row.dart';
import '../../components/transactions/transaction_row.dart';
import '../../theme/sheet_colors.dart';
import '../loans/loan_widgets.dart';

/// Recurring payment or receipt setup: clear schedule, destination and
/// actual account impact, with past payments available for review.
class RecurringSuggestionPreview extends StatefulWidget {
  const RecurringSuggestionPreview({
    super.key,
    required this.payload,
    required this.account,
    required this.category,
    required this.rowFor,
    this.accountOf,
    this.pending = true,
    this.savedFromSms = const [],
  });

  /// Once approved, the transactions its bank messages became.
  final List<int> savedFromSms;
  final Map<String, Object?> payload;

  /// An account by id, to say where a bank message is saved.
  final Account? Function(int? id)? accountOf;

  /// Still to be decided: its bank messages are yet to be saved.
  final bool pending;

  /// The account it is paid from or into; null when accounts couldn't be loaded.
  final Account? account;

  /// Its category, when one was chosen and could be found.
  final Category? category;

  /// The row for a saved transaction, or null when it can't be shown.
  final Widget? Function(int transactionId) rowFor;

  @override
  State<RecurringSuggestionPreview> createState() =>
      _RecurringSuggestionPreviewState();
}

class _RecurringSuggestionPreviewState
    extends State<RecurringSuggestionPreview> {
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final p = widget.payload;
    final account = widget.account;
    final incoming = p['incoming'] == true;
    final cycle = BillingCycleLabels.fromStorage(p['cycle'] as String);
    final minor = p['amount'] as int;
    // The stored amount is in minor units; don't invent currency or digits
    // when the named account no longer exists.
    String money(int value, Account? source) => source == null
        ? 'Amount unavailable'
        : formatAccountMoney(
            value,
            digits: source.digits,
            currency: source.currency,
          );
    String signedMoney(int value, Account? source) => source == null
        ? money(value, source)
        : '${incoming ? '+' : '-'} ${money(value, source)}';
    final colors = SheetColors.of(context);
    // Bank messages it saves on approval, as the loan suggestion shows them:
    // waiting in SMS review, or unread by any rule. Once approved they are
    // ordinary transactions, listed with the rest.
    Widget message(Map sms) {
      final id = sms['accountId'] as int?;
      final into =
          widget.accountOf?.call(id) ?? (account?.id == id ? account : null);
      final unread = sms['kind'] == 'unparsed';
      return TransactionRow(
        icon: Icon(
          unread ? Icons.mark_chat_unread_outlined : Icons.sms_outlined,
          color: theme.colorScheme.onSurfaceVariant,
          size: 28,
        ),
        title: unread ? 'Unread bank message' : 'Bank message in review',
        subtitle:
            '${widget.pending ? 'Saves to' : 'Saved to'} '
            '${into?.name ?? 'account unavailable'}',
        amount: signedMoney(sms['amount'] as int, into),
        amountColor: incoming ? colors.income : colors.expense,
        stamp: transactionStamp(
          DateTime.parse(sms['date'] as String),
          showDate: true,
        ),
      );
    }

    final messages = (p['smsHistory'] as List? ?? const [])
        .cast<Map>()
        .reversed
        .toList();
    final history = [
      ...(p['history'] as List? ?? const []).cast<int>(),
      ...widget.savedFromSms,
    ];
    final visibleMessages = widget.pending ? messages : const <Map>[];
    final fromSms = visibleMessages.length;
    final rowCount = history.length + fromSms;
    final categoryName =
        widget.category?.name ?? p['categoryName'] as String? ?? 'Automatic';
    final muted = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    const inset = EdgeInsets.symmetric(horizontal: 16);

    // Only bank messages add new account transactions. Already saved history
    // is linked, not counted again; recurring setup itself moves no money.
    final moves = <int, int>{};
    for (final sms in visibleMessages) {
      final id = sms['accountId'] as int;
      moves.update(
        id,
        (value) => value + (sms['amount'] as int),
        ifAbsent: () => sms['amount'] as int,
      );
    }
    final label = incoming ? 'Recurring income' : 'Recurring payment';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: inset,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  AppIcon(p['icon'] as String?, size: 42),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          p['name'] as String,
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text('$label · ${cycle.label}', style: muted),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              MoneyAmountText(
                signedMoney(minor, account),
                style: theme.textTheme.headlineSmall?.copyWith(
                  fontWeight: FontWeight.w700,
                  color: incoming ? colors.income : colors.text,
                ),
              ),
              const SizedBox(height: 4),
              LoanValue(
                'Next due',
                DateFormat('d MMM yyyy')
                    .format(DateTime.parse(p['nextDue'] as String)),
              ),
              LoanValue(
                incoming ? 'Paid into' : 'Paid from',
                account?.name ?? 'Account unavailable',
              ),
              LoanValue('Category', categoryName),
              LoanValue(
                'Reminders',
                p['remind'] == false ? 'Off' : 'Two days before and on the day',
              ),
            ],
          ),
        ),
        if (widget.pending) ...[
          const Divider(height: 24, indent: 16, endIndent: 16),
          Padding(
            padding: inset,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Account changes on approval',
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
                if (moves.isEmpty) ...[
                  const SizedBox(height: 4),
                  Text(
                    'Balances stay the same. Existing payments are only linked as history.',
                    style: muted,
                  ),
                ] else ...[
                  for (final entry in moves.entries)
                    () {
                      final into =
                          widget.accountOf?.call(entry.key) ??
                          (account?.id == entry.key ? account : null);
                      return LoanValue(
                        into?.name ?? 'Account #${entry.key}',
                        signedMoney(entry.value, into),
                      );
                    }(),
                  Text(
                    'Bank messages still waiting are saved as transactions. Already saved payments are not counted again.',
                    style: muted,
                  ),
                ],
              ],
            ),
          ),
        ],
        if (rowCount > 0)
          SuggestionHistoryPreview(
            title: incoming ? 'Past receipts' : 'Past payments',
            pageTitle: incoming ? 'Recurring receipts' : 'Recurring payments',
            name: p['name'] as String,
            summary: fromSms == 0
                ? '${history.length} saved'
                : '${history.length} saved · $fromSms from SMS',
            itemCount: rowCount,
            itemBuilder: (context, index) {
              if (index < fromSms) return message(visibleMessages[index]);
              final id = history[index - fromSms];
              return widget.rowFor(id) ??
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 10,
                    ),
                    child: Text(
                      'Saved transaction #$id unavailable',
                      style: muted,
                    ),
                  );
            },
          ),
      ],
    );
  }
}
