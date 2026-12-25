import 'package:flutter/material.dart';

import '../../../data/agent/agent_accounts.dart';
import '../../../data/agent/agent_suggestion_repository.dart';
import '../../../domain/account.dart';
import '../../components/account_tile.dart';
import 'suggestion_review_widgets.dart';

/// The account, exact proposed change, and its implications. The preview
/// uses current account data for decisions, but recorded facts for history
/// wherever the repository has saved them.
class AccountSuggestionPreview extends StatelessWidget {
  const AccountSuggestionPreview._({
    required this.action,
    required this.account,
    required this.detail,
    required this.payload,
    required this.status,
    this.before,
    this.target,
    this.entry,
  });

  static AccountSuggestionPreview? maybe({
    required Map<String, Object?> payload,
    required List<String> detail,
    required Account? Function(int? id) accountOf,
    Widget? Function(Account account)? adjustmentEntry,
    AgentSuggestionStatus status = AgentSuggestionStatus.pending,
    Map<String, Object?>? before,
  }) {
    final action = AgentAccountAction.fromToolName(
      payload['action'] as String?,
    );
    if (action == null) return null;
    final Account? account;
    final Account? target;
    if (action == AgentAccountAction.create) {
      account = Account(
        id: -1,
        name: payload['name'] as String? ?? '',
        currency: payload['currency'] as String? ?? 'INR',
        digits: payload['digits'] as int? ?? 2,
        icon: payload['icon'] as String?,
        type: AccountType.values.byName(payload['type'] as String? ?? 'bank'),
        lastDigits: payload['lastDigits'] as String?,
        institution: payload['institution'] as String?,
        isBroker: payload['broker'] == true,
        placeId: payload['place'] as String?,
        balanceMinor: payload['balance'] as int? ?? 0,
        creditLimitMinor: payload['creditLimit'] as int?,
        availableCreditLimitMinor: payload['availableCredit'] as int?,
      );
    } else {
      account = accountOf(payload['accountId'] as int?);
      // A completed deletion/merge is described by its original stored
      // summary and detail instead; there is no live account to preview.
      if (account == null) return null;
    }
    if (action == AgentAccountAction.merge) {
      target = accountOf(payload['mergeIntoId'] as int?);
      if (target == null) return null;
    } else {
      target = null;
    }
    return AccountSuggestionPreview._(
      action: action,
      account: account,
      target: target,
      payload: payload,
      detail: detail,
      status: status,
      before: before,
      entry: action == AgentAccountAction.adjustBalance
          ? adjustmentEntry?.call(account)
          : null,
    );
  }

  final AgentAccountAction action;
  final Account account;
  final Account? target;
  final Map<String, Object?> payload;
  final List<String> detail;
  final AgentSuggestionStatus status;
  final Map<String, Object?>? before;
  final Widget? entry;

  bool get _applied => status == AgentSuggestionStatus.applied;

  String _money(Account a, int amount) =>
      formatAccountMoney(amount, digits: a.digits, currency: a.currency);

  Widget _identity(Account a, {String? label, bool balance = false}) =>
      SuggestionReviewIdentity(
        icon: AccountLogo(a.icon, size: 36),
        title: a.name,
        subtitle: [
          a.place?.tag ?? a.type.label,
          a.currency,
          if (a.lastDigits != null) '\u2022\u2022\u2022\u2022 ${a.lastDigits}',
        ].join(' · '),
        label: label,
        end: !balance
            ? null
            : SuggestionReviewFact(
                'Balance',
                _money(a, a.balanceMinor),
                money: true,
                emphasis: true,
              ),
      );

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final a = account;
    final grave = !action.canUndo;
    final isCreate = action == AgentAccountAction.create;
    final isMerge = action == AgentAccountAction.merge;
    final isAdjust = action == AgentAccountAction.adjustBalance;
    final isUpdate = action == AgentAccountAction.update;
    final shownBalance = payload['balance'] as int? ?? a.balanceMinor;
    // A completed balance adjustment remembers the actual previous balance.
    // Older records may lack it; don't claim today's balance was the old one.
    final previousBalance = _applied
        ? (before?['balance'] as int?)
        : a.balanceMinor;
    final balanceChange = previousBalance == null
        ? null
        : shownBalance - previousBalance;
    final relabels =
        isUpdate && detail.any((line) => line.startsWith('Currency: '));
    final deletion = action == AgentAccountAction.delete;
    final archiving = action == AgentAccountAction.archive;
    final children = <Widget>[
      SuggestionReviewHeading(action.label, destructive: grave),
      const SizedBox(height: 10),
      _identity(
        a,
        label: isMerge ? 'Account to remove' : null,
        balance: isMerge || deletion || archiving,
      ),
      if (isCreate) ...[
        const SizedBox(height: 8),
        if (a.place?.holdsCash != false)
          SuggestionReviewFact(
            a.isBroker ? 'Opening funds' : 'Opening balance',
            _money(a, a.balanceMinor),
            money: true,
            emphasis: true,
          ),
        if (a.institution != null)
          SuggestionReviewFact('Institution', a.institution!),
        if (a.type == AccountType.creditCard) ...[
          if (a.creditLimitMinor != null)
            SuggestionReviewFact(
              'Credit limit',
              _money(a, a.creditLimitMinor!),
              money: true,
            ),
          if (a.availableCreditLimitMinor != null)
            SuggestionReviewFact(
              'Available credit',
              _money(a, a.availableCreditLimitMinor!),
              money: true,
            ),
        ],
      ],
      if (isUpdate) ...[
        const SizedBox(height: 8),
        SuggestionReviewChanges(detail),
        if (relabels) ...[
          const SizedBox(height: 8),
          const SuggestionReviewNotice(
            'Currency is relabeled, not converted at an exchange rate.',
          ),
        ],
      ],
      if (isAdjust) ...[
        const SizedBox(height: 8),
        if (previousBalance != null)
          SuggestionReviewFact(
            _applied ? 'Previous balance' : 'Current balance',
            _money(a, previousBalance),
            money: true,
          ),
        SuggestionReviewFact(
          _applied ? 'Balance set to' : 'Set balance to',
          _money(a, shownBalance),
          money: true,
          emphasis: true,
        ),
        if (balanceChange != null)
          SuggestionReviewFact(
            'Adjustment',
            _money(a, balanceChange),
            money: true,
            color: balanceChange == 0 ? null : theme.colorScheme.primary,
          ),
        if (previousBalance == null) SuggestionReviewChanges(detail),
        // Show the existing entry in applied history if still available.
        // Pending cards already state its exact impact above.
        if (_applied && entry != null) ...[const SizedBox(height: 8), entry!],
        const SizedBox(height: 8),
        const SuggestionReviewNotice(
          'Recorded as a balance adjustment, not ordinary spending or income.',
        ),
      ],
      if (target case final into?) ...[
        const SizedBox(height: 5),
        Center(
          child: Icon(
            Icons.arrow_downward_rounded,
            size: 20,
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 5),
        _identity(into, label: 'Account to keep', balance: true),
        const SizedBox(height: 8),
        SuggestionReviewFact(
          'Balance after merge',
          _money(into, a.balanceMinor + into.balanceMinor),
          money: true,
          emphasis: true,
        ),
        const SizedBox(height: 8),
        SuggestionReviewNotice(
          'Moves transactions and linked records to ${into.name}. Transfers between the two accounts are removed. This cannot be undone.',
          destructive: true,
        ),
      ],
      if (deletion) ...[
        const SizedBox(height: 8),
        SuggestionReviewFact(
          'Transactions deleted',
          '${a.transactionCount}',
          emphasis: true,
        ),
        const SizedBox(height: 8),
        SuggestionReviewNotice(
          'This permanently deletes the account and its linked transactions.${a.isBroker ? ' Holdings and trades are also deleted.' : ''} Other account balances stay the same. This cannot be undone.',
          destructive: true,
        ),
      ],
      if (archiving || action == AgentAccountAction.restore) ...[
        const SizedBox(height: 8),
        if (archiving)
          SuggestionReviewFact(
            'Transactions kept',
            '${a.transactionCount}',
            emphasis: true,
          ),
        SuggestionReviewNotice(
          archiving
              ? 'Hidden from accounts and totals. History is kept.'
              : 'Shown in accounts and totals again. History stays intact.',
        ),
      ],
    ];
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: children,
      ),
    );
  }
}
