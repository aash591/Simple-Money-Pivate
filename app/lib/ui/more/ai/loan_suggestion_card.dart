import 'package:flutter/material.dart';

import '../../components/money_amount_text.dart';

import '../../../data/agent/agent_suggestion_repository.dart';
import '../../../domain/account.dart';
import '../../../domain/loan.dart';
import '../../components/app_icon.dart';
import '../../components/feature_page.dart';
import '../../components/transactions/transaction_list_row.dart';
import '../../components/transactions/transaction_row.dart';
import '../../theme/sheet_colors.dart';
import '../../transactions/transaction_widgets.dart';
import '../loans/loan_widgets.dart';
import '../../components/settled_progress.dart';
import 'suggestion_review_widgets.dart';

/// A suggested loan as it would stand once approved: what it is, how far
/// along, which account pays, and each payment beside the transaction it
/// was matched to.
class LoanSuggestionPreview extends StatefulWidget {
  const LoanSuggestionPreview({
    super.key,
    required this.payload,
    required this.pending,
    required this.accountOf,
    required this.rowFor,
    this.onUpdatesBalance,
  });
  final Map<String, Object?> payload;

  /// Still to be decided: what approving would do to balances is shown.
  final bool pending;

  /// An account by id; null when accounts couldn't be loaded.
  final Account? Function(int? id) accountOf;

  /// Sets whether payments the ledger lacks come out of the paying account.
  final ValueChanged<bool>? onUpdatesBalance;

  /// The row for a saved transaction, or null when it can't be shown.
  final Widget? Function(int transactionId) rowFor;

  @override
  State<LoanSuggestionPreview> createState() => _LoanSuggestionPreviewState();
}

class _LoanSuggestionPreviewState extends State<LoanSuggestionPreview> {
  List<Map> get _payments => (widget.payload['payments'] as List).cast<Map>();

  /// The loan as approving it would leave it.
  late Loan _loan = _makeLoan();

  Loan _makeLoan() => Loan(
    id: 0,
    accountId: widget.payload['accountId'] as int?,
    terms: LoanTerms.fromJson(
      Map<String, dynamic>.from(widget.payload['terms'] as Map),
    ),
    events: [
      for (final (i, p) in _payments.indexed)
        LoanEvent(
          id: i + 1,
          kind: p['part'] == true
              ? LoanEventKind.partPayment
              : LoanEventKind.emi,
          date: DateTime.parse(p['date'] as String),
          principal: (p['amount'] as int) - (p['interest'] as int),
          interest: p['interest'] as int,
          fee: p['fee'] as int,
        ),
    ],
  );

  @override
  void didUpdateWidget(covariant LoanSuggestionPreview oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.payload != widget.payload) _loan = _makeLoan();
  }

  String _money(int minor) => loanMoney(_loan.terms, minor);

  Account? get _paidFrom => widget.accountOf(_loan.accountId);

  /// What approving moves each account by. Whatever is matched to a saved
  /// transaction moves nothing: the ledger already counted it.
  Map<int, int> get _moves {
    final moves = <int, int>{};
    void move(int account, int minor) =>
        moves[account] = (moves[account] ?? 0) + minor;
    final terms = _loan.terms;
    final payload = widget.payload;
    final paying = _loan.accountId;
    if (paying != null) {
      for (final p in _payments) {
        if (p['transactionId'] != null) continue;
        final total = (p['amount'] as int) + (p['fee'] as int);
        // A bank message waiting for review is saved into its own account.
        if (p['smsAccount'] case final int account) {
          move(account, -total);
        } else if (p['unparsed'] != null || p['offLedger'] != true) {
          move(paying, -total);
        }
      }
      if (terms.chargesMinor > 0 &&
          !terms.chargesDeducted &&
          payload['adoptCharges'] == null) {
        move(paying, -terms.chargesMinor);
      }
    }
    if (payload['receivedIn'] case final int into
        when payload['adoptDisbursal'] == null) {
      move(
        into,
        terms.principal - (terms.chargesDeducted ? terms.chargesMinor : 0),
      );
    }
    return moves;
  }

  /// Number EMI entries in one pass, rather than walking the whole payment
  /// history again for each row.
  List<int> _emiNumbers(List<Map> payments) {
    var count = 0;
    return [for (final p in payments) p['part'] == true ? count : ++count];
  }

  Widget _paymentRow(BuildContext context, Map p, int emiNumber) {
    final scheme = Theme.of(context).colorScheme;
    final colors = SheetColors.of(context);
    final total = (p['amount'] as int) + (p['fee'] as int);
    final date = DateTime.parse(p['date'] as String);
    if (p['transactionId'] case final int id) {
      return widget.rowFor(id) ??
          TransactionRow(
            icon: AppIcon(_loan.icon),
            title: 'Saved payment',
            subtitle: 'Transaction #$id',
            amount: '- ${_money(total)}',
            amountColor: colors.expense,
            stamp: transactionStamp(date, showDate: true),
          );
    }
    final smsAccount =
        p['smsAccount'] as int? ??
        (p['unparsed'] != null ? _loan.accountId : null);
    if (smsAccount case final int account) {
      return TransactionRow(
        icon: Icon(
          Icons.sms_outlined,
          color: scheme.onSurfaceVariant,
          size: 28,
        ),
        title: p['unparsed'] != null ? 'Unread bank message' : 'Bank message',
        subtitle: widget.pending
            ? 'Saves to ${widget.accountOf(account)?.name ?? 'your account'}'
            : widget.accountOf(account)?.name ?? 'Bank message',
        amount: '- ${_money(total)}',
        amountColor: colors.expense,
        stamp: transactionStamp(date, showDate: true),
      );
    }
    final adds = p['offLedger'] != true;
    return TransactionRow(
      icon: Icon(
        adds ? Icons.add_circle_outline_rounded : Icons.history_rounded,
        color: scheme.onSurfaceVariant,
        size: 28,
      ),
      title: p['part'] == true
          ? 'Part-payment'
          : '${_loan.terms.mode == LoanRepaymentMode.emi ? 'EMI' : 'Payment'} $emiNumber',
      subtitle: adds
          ? 'Adds to ${_paidFrom?.name ?? 'your account'}'
          : 'Counted as paid',
      amount: '- ${_money(total)}',
      amountColor: adds ? colors.expense : scheme.onSurfaceVariant,
      stamp: transactionStamp(date, showDate: true),
    );
  }

  Widget _adoptedRow(BuildContext context, String key, int id) =>
      widget.rowFor(id) ??
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        child: Text(
          '${key == 'adoptDisbursal' ? 'Saved money received' : 'Saved loan charges'} · Transaction #$id',
          style: Theme.of(context).textTheme.bodySmall,
        ),
      );

  /// Each account's balance now and after, or that none will move.
  List<Widget> _balances() {
    final moves = _moves;
    if (moves.values.every((value) => value == 0)) {
      return [
        LoanValue('${_paidFrom?.name ?? 'Account'} balance', 'Stays the same'),
      ];
    }
    return [
      for (final MapEntry(key: id, :value) in moves.entries)
        if (value != 0)
          () {
            final account = widget.accountOf(id);
            String shown(int minor) => account == null
                ? _money(minor)
                : formatAccountMoney(
                    minor,
                    digits: account.digits,
                    currency: account.currency,
                  );
            return LoanValue(
              '${account?.name ?? 'Account'} balance',
              account == null
                  ? '${value < 0 ? 'Down' : 'Up'} ${shown(value.abs())}'
                  : '${shown(account.balanceMinor)} → '
                        '${shown(account.balanceMinor + value)}',
            );
          }(),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final loan = _loan;
    final terms = loan.terms;
    final muted = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    final payments = _payments;
    final emiNumbers = _emiNumbers(payments);
    final adopted = [
      for (final key in ['adoptCharges', 'adoptDisbursal'])
        if (widget.payload[key] case final int id) (key, id),
    ];
    final unmatched = payments.where(
      (p) =>
          p['transactionId'] == null &&
          p['smsId'] == null &&
          p['unparsed'] == null,
    );
    final found = payments.length - unmatched.length;
    final missing = unmatched.length;
    final updates = unmatched.any((p) => p['offLedger'] != true);
    final bankMessages = payments
        .where((p) => p['smsId'] != null || p['unparsed'] != null)
        .length;
    final historyCount = payments.length + adopted.length;
    const inset = EdgeInsets.symmetric(horizontal: 16);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: inset,
          child: Row(
            children: [
              BadgedAppIcon(
                loan.icon,
                badgeKey: loan.icon == terms.icon ? null : terms.icon,
                size: 48,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      loan.title,
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text('New loan · ${terms.mode.label}', style: muted),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        Padding(
          padding: inset,
          child: _Progress(loan: loan),
        ),
        const SizedBox(height: 8),
        Padding(
          padding: inset,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const _ReviewHeading('Loan terms'),
              LoanValue('Loan amount', _money(terms.principal)),
              if (DateTime.tryParse('${widget.payload['statementAsOf']}')
                  case final DateTime asOf)
                LoanValue('Statement date', loanDate(asOf)),
              LoanValue(
                'Interest',
                !terms.rateKnown
                    ? 'Not stated'
                    : terms.rate == 0
                    ? 'No interest'
                    : '${terms.rate}% a year',
              ),
              if (loan.emi > 0)
                LoanValue(
                  'Monthly EMI',
                  [
                    _money(loan.emi),
                    if (terms.months > 0) '${terms.months} months',
                  ].join(' · '),
                ),
              if (payments.isNotEmpty)
                LoanValue('Interest paid', _money(loan.interestPaid)),
              if (widget.payload['interestSplitEstimated'] == true)
                Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: Text(
                    'EMI splits estimated from statement totals.',
                    style: muted,
                  ),
                ),
              if (loan.charges > 0) LoanValue('Charges', _money(loan.charges)),
              if ((widget.payload['unpaidInterest'] as int? ?? 0) > 0)
                LoanValue(
                  'Unpaid interest',
                  _money(widget.payload['unpaidInterest'] as int),
                ),
              if (loan.emi > 0 && !loan.closed)
                LoanValue('Next EMI', loanDate(loan.nextDue)),
              _PaidFromRow(
                account: _paidFrom,
                name: widget.payload['paidFrom'] as String?,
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
                const _ReviewHeading('Account changes on approval'),
                ..._balances(),
                if (bankMessages > 0)
                  Text(
                    'Bank messages are saved as transactions. Existing transactions are linked without being counted again.',
                    style: muted,
                  )
                else if (found > 0)
                  Text(
                    'Existing transactions are linked without being counted again.',
                    style: muted,
                  ),
              ],
            ),
          ),
          if (missing > 0)
            TransactionSwitchRow(
              icon: Icons.account_balance_wallet_outlined,
              label: 'Count missing payments as expenses',
              value: updates
                  ? 'Takes ${missing == 1 ? 'the missing payment' : '$missing missing payments'} '
                        'out of ${_paidFrom?.name ?? 'your account'}'
                  : 'Only tracked here',
              on: updates,
              onChanged: widget.onUpdatesBalance,
            ),
          if (missing > 0)
            Padding(
              padding: inset,
              child: Text(
                'Off means missing payments only appear in this loan, not accounts, transactions or spending reports.',
                style: muted,
              ),
            ),
        ],
        if (historyCount > 0)
          SuggestionHistoryPreview(
            title: 'Payments',
            pageTitle: 'Loan payments',
            name: loan.title,
            summary: '$found of ${payments.length} found',
            detail: [
              if (found - bankMessages > 0) '${found - bankMessages} saved',
              if (bankMessages > 0) '$bankMessages from SMS',
              if (missing > 0) '$missing unmatched',
              if (adopted.isNotEmpty) '${adopted.length} other linked entries',
            ].join(' · '),
            itemCount: historyCount,
            itemBuilder: (context, index) {
              if (index < payments.length) {
                final i = payments.length - 1 - index;
                return _paymentRow(context, payments[i], emiNumbers[i]);
              }
              final (key, id) = adopted[index - payments.length];
              return _adoptedRow(context, key, id);
            },
          ),
      ],
    );
  }
}

/// What is left to repay, with a bar once anything has been.
class _Progress extends StatelessWidget {
  const _Progress({required this.loan});
  final Loan loan;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = SheetColors.of(context);
    final terms = loan.terms;
    final left = loan.outstanding;
    final repaid = terms.principal - left;
    final fraction = terms.principal > 0
        ? (repaid / terms.principal).clamp(0.0, 1.0).toDouble()
        : 0.0;
    final label = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    Widget amount(String name, int value, CrossAxisAlignment side) => Column(
      crossAxisAlignment: side,
      children: [
        Text(name, style: label),
        const SizedBox(height: 2),
        MoneyAmountText(
          loanMoney(terms, value),
          style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
        ),
      ],
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          runSpacing: 8,
          spacing: 16,
          children: [
            amount('Principal left', left, CrossAxisAlignment.start),
            if (repaid > 0)
              amount('Principal repaid', repaid, CrossAxisAlignment.end),
          ],
        ),
        if (repaid > 0) ...[
          const SizedBox(height: 10),
          Semantics(
            label: 'Principal repayment progress',
            // A rounded 100% must not imply a small balance is cleared.
            value: '${(fraction * 100).floor()}% repaid',
            child: ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: SettledProgress(
                value: fraction,
                builder: (context, value) => LinearProgressIndicator(
                  value: value,
                  minHeight: 8,
                  color: colors.income,
                  backgroundColor: colors.primary.withValues(alpha: 0.18),
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }
}

/// The paying account, with the icon the account lists show.
class _PaidFromRow extends StatelessWidget {
  const _PaidFromRow({required this.account, required this.name});
  final Account? account;
  final String? name;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final account = this.account;
    final shown = account?.name ?? name;
    if (shown == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Text('Paid from', style: theme.textTheme.bodySmall),
          const SizedBox(width: 16),
          Expanded(
            child: Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                if (account != null) ...[
                  AppIcon(account.icon, size: 28),
                  const SizedBox(width: 8),
                ],
                Flexible(
                  child: Text(
                    shown,
                    textAlign: TextAlign.end,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Matched-payment previews share the same three-row summary and a bounded,
/// lazily built review route for genuinely long histories.
class SuggestionHistoryPreview extends StatefulWidget {
  const SuggestionHistoryPreview({
    super.key,
    required this.title,
    required this.pageTitle,
    required this.name,
    required this.summary,
    this.detail = '',
    required this.itemCount,
    required this.itemBuilder,
  });

  final String title, pageTitle, name, summary, detail;
  final int itemCount;
  final IndexedWidgetBuilder itemBuilder;

  @override
  State<SuggestionHistoryPreview> createState() =>
      _SuggestionHistoryPreviewState();
}

class _SuggestionHistoryPreviewState extends State<SuggestionHistoryPreview> {
  static const _collapsed = 3;
  static const _inlineLimit = 10;
  bool _expanded = false;

  void _openAll(BuildContext context) {
    final preview = widget;
    Navigator.of(context).push(
      FeatureRoute<void>(
        FeaturePage(
          title: preview.pageTitle,
          child: Material(
            type: MaterialType.transparency,
            child: ListView.separated(
              padding: const EdgeInsets.fromLTRB(18, 0, 18, 28),
              itemCount: preview.itemCount + 1,
              separatorBuilder: (_, index) =>
                  const Divider(height: 1, indent: 16, endIndent: 16),
              itemBuilder: (context, index) => index == 0
                  ? Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            preview.name,
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                          const SizedBox(height: 4),
                          Text(
                            preview.summary,
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                          if (preview.detail.isNotEmpty)
                            Text(
                              preview.detail,
                              style: Theme.of(context).textTheme.bodySmall,
                            ),
                        ],
                      ),
                    )
                  : preview.itemBuilder(context, index - 1),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    final count = widget.itemCount;
    final inline = count <= _inlineLimit;
    final expanded = inline && _expanded;
    final shown = expanded || count <= _collapsed ? count : _collapsed;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Divider(height: 24, indent: 16, endIndent: 16),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Wrap(
                crossAxisAlignment: WrapCrossAlignment.center,
                alignment: WrapAlignment.spaceBetween,
                spacing: 8,
                runSpacing: 4,
                children: [
                  _ReviewHeading(widget.title),
                  Text(widget.summary, style: muted),
                ],
              ),
              if (widget.detail.isNotEmpty) ...[
                const SizedBox(height: 4),
                Text(widget.detail, style: muted),
              ],
            ],
          ),
        ),
        AnimatedSize(
          duration: const Duration(milliseconds: 180),
          alignment: Alignment.topCenter,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (var i = 0; i < shown; i++) ...[
                if (i > 0) const Divider(height: 1, indent: 16, endIndent: 16),
                widget.itemBuilder(context, i),
              ],
            ],
          ),
        ),
        if (count > _collapsed)
          Center(
            child: TextButton(
              onPressed: inline
                  ? () => setState(() => _expanded = !_expanded)
                  : () => _openAll(context),
              child: Text(expanded ? 'Show less' : 'Show all $count'),
            ),
          ),
      ],
    );
  }
}

class _ReviewHeading extends StatelessWidget {
  const _ReviewHeading(this.label);
  final String label;

  @override
  Widget build(BuildContext context) => Text(
    label,
    style: Theme.of(context).textTheme.titleSmall
        ?.copyWith(fontWeight: FontWeight.w600),
  );
}

/// A dated revision compares saved and suggested terms without depicting a
/// payment or account change. Historical approval retains the exact snapshot.
class LoanRevisionSuggestionPreview extends StatelessWidget {
  const LoanRevisionSuggestionPreview({super.key, required this.suggestion});
  final AgentSuggestion suggestion;

  @override
  Widget build(BuildContext context) {
    final p = suggestion.payload;
    final original = Map<String, Object?>.from(p['original'] as Map);
    final revised = Map<String, Object?>.from(p['revised'] as Map);
    final request = Map<String, Object?>.from(p['revision'] as Map);
    final currency = p['currency'] as String;
    final digits = p['digits'] as int;
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    String display(String field, Object? value) {
      if (value == null) return 'Not available';
      switch (field) {
        case 'annual_rate':
          final number = (value as num).toDouble();
          return '${number % 1 == 0 ? number.toInt() : number}%';
        case 'payment_amount':
        case 'estimated_remaining_interest':
          final minor = parseAccountAmount(value as String, digits);
          return minor == null
              ? 'Not available'
              : formatAccountMoney(minor, digits: digits, currency: currency);
        case 'next_payment_date':
        case 'estimated_payoff_date':
          return loanDate(DateTime.parse(value as String));
        default:
          return '$value';
      }
    }

    const fields = {
      'annual_rate': 'Annual interest',
      'payment_amount': 'Monthly payment',
      'remaining_months': 'Contract months left',
      'next_payment_date': 'Next payment',
      'estimated_payments': 'Estimated payments left',
      'estimated_payoff_date': 'Estimated payoff',
      'estimated_remaining_interest': 'Estimated remaining interest',
    };
    const moneyFields = {'payment_amount', 'estimated_remaining_interest'};
    final changed = fields.keys
        .where((field) => original[field] != revised[field])
        .toList();
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SuggestionReviewHeading('Revise repayment terms'),
          const SizedBox(height: 10),
          SuggestionReviewIdentity(
            icon: AppIcon(p['icon'] as String?, size: 40),
            title: p['title'] as String,
            subtitle:
                'Effective ${loanDate(DateTime.parse(request['effectiveDate'] as String))}',
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(child: Text('Before', style: muted)),
              const SizedBox(width: 24),
              Expanded(
                child: Text(
                  'Revised',
                  style: muted?.copyWith(color: theme.colorScheme.primary),
                  textAlign: TextAlign.end,
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          for (final field in changed) ...[
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(fields[field]!, style: muted),
                  const SizedBox(height: 3),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: MoneyAmountText(
                          display(field, original[field]),
                          style: theme.textTheme.bodyMedium,
                        ),
                      ),
                      const SizedBox(width: 4),
                      Icon(
                        Icons.arrow_forward_rounded,
                        size: 16,
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                      const SizedBox(width: 4),
                      Expanded(
                        child: MoneyAmountText(
                          display(field, revised[field]),
                          textAlign: TextAlign.end,
                          style: theme.textTheme.bodyMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                            color: theme.colorScheme.primary,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const Divider(height: 1),
          ],
          if (changed.isEmpty)
            const Text(
              'The lender terms are recorded from this date. The forecast is unchanged.',
            ),
          for (final field in [
            'payment_amount',
            'next_payment_date',
            'estimated_payoff_date',
          ])
            if (!changed.contains(field) && revised[field] != null)
              SuggestionReviewFact(
                fields[field]!,
                display(field, revised[field]),
                money: moneyFields.contains(field),
              ),
          const SizedBox(height: 10),
          const SuggestionReviewNotice(
            'Terms only. Account balances, transactions and recorded payments stay unchanged.',
          ),
        ],
      ),
    );
  }
}
