import 'dart:convert';

import 'ai_assistant_guide.dart';
import 'category_assignment_preview.dart';
import 'structured_suggestion_preview.dart';
import 'loan_suggestion_card.dart';
import 'account_suggestion_card.dart';
import 'portfolio_suggestion_card.dart';
import 'recurring_suggestion_card.dart';
import 'share_fix_prompt.dart';
import '../../../data/community/community_fixes.dart';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../../data/agent/agent_suggestion_repository.dart';
import '../../../data/db/app_database.dart';
import '../../../data/repositories/account_repository.dart';
import '../../../data/repositories/category_repository.dart';
import '../../../data/repositories/transaction_repository.dart';
import '../../../domain/account.dart';
import '../../../domain/category.dart';
import '../../../domain/transaction.dart';
import '../../../state/account_store.dart';
import '../../../state/category_store.dart';
import '../../../state/transaction_store.dart';
import '../../components/app_toast.dart';
import '../../components/action_buttons.dart';
import '../../components/app_form_controls.dart';
import '../../components/choice_list_sheet.dart';
import '../../components/confirmation_alert.dart';
import '../../components/more_popup_button.dart';
import '../../components/card_action.dart';
import '../../components/segmented_pill.dart';
import '../../components/common.dart';
import '../../components/empty_art.dart';
import '../../components/empty_state.dart';
import '../../components/feature_page.dart';
import '../../components/transactions/transaction_list_row.dart';
import '../../theme/app_theme.dart';
import '../../components/transactions/transaction_day_header.dart';
import '../../transactions/amount_typing.dart';
import '../../transactions/transaction_sheet.dart';
import '../../transactions/transaction_widgets.dart';

/// Changes a connected AI app suggested. Nothing reaches the ledger until the
/// user approves it here; an approved transaction edit or SMS rule can be
/// undone.
class AiSuggestionsScreen extends StatefulWidget {
  const AiSuggestionsScreen({
    super.key,
    required this.database,
    this.onLedgerChanged,
    this.onRulesChanged,
    this.onLayoutApproved,
    this.community,
  });
  final AppDatabase database;

  /// Called after approving or undoing, so the ledger screens reload.
  final VoidCallback? onLedgerChanged;

  /// Called after an SMS rule is approved or undone, so the inbox is read
  /// again with the new set of rules.
  final VoidCallback? onRulesChanged;

  /// Called with each approved statement layout's signature, to offer
  /// importing the file it was made for.
  final Future<void> Function(BuildContext context, String signature)?
  onLayoutApproved;

  /// Offers to share approved SMS formats and statement layouts with other
  /// users; null asks nothing.
  final CommunitySync? community;

  @override
  State<AiSuggestionsScreen> createState() => _AiSuggestionsScreenState();
}

class _AiSuggestionsScreenState extends State<AiSuggestionsScreen>
    with SingleTickerProviderStateMixin {
  late final _tabs = TabController(length: _Tab.values.length, vsync: this)
    ..addListener(() => setState(() {}));
  late final _repository = AgentSuggestionRepository(widget.database);

  /// For showing the transactions a suggestion edits, and opening them.
  late final _accounts = AccountStore(AccountRepository(widget.database));
  late final _categories = CategoryStore(CategoryRepository(widget.database));
  late final _transactions = TransactionStore(
    TransactionRepository(widget.database),
    _accounts,
  );
  bool _stores = false;
  List<AgentSuggestion>? _suggestions;
  bool _busy = false;
  int? _expandedId;
  final _filters = <_Tab, _ReviewGroup>{};
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _tabs.dispose();
    _transactions.dispose();
    _categories.dispose();
    _accounts.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final suggestions = await _repository.load();
      // The transactions behind edit and loan suggestions, so each shows as
      // the row it is in the app. Without them a card falls back to its text.
      if (suggestions.any(
        (s) =>
            s.kind == AgentSuggestionKind.transactionEdit ||
            s.kind == AgentSuggestionKind.transactionAdd ||
            s.kind == AgentSuggestionKind.parserRule ||
            s.kind == AgentSuggestionKind.recurringPayment ||
            s.kind == AgentSuggestionKind.account ||
            s.kind == AgentSuggestionKind.newLoan ||
            s.kind == AgentSuggestionKind.debtEntry,
      )) {
        try {
          await Future.wait([
            _accounts.load(),
            _categories.load(),
            _transactions.load(),
          ]);
          _stores = true;
        } catch (_) {
          _stores = false;
        }
      }
      if (mounted) setState(() => _suggestions = suggestions);
    } catch (_) {
      if (mounted) setState(() => _error = 'Couldn’t load suggestions.');
    }
  }

  MoneyTransaction? _transactionOf(AgentSuggestion s) {
    final id = int.tryParse(s.target);
    return _transactions.transactions.where((t) => t.id == id).firstOrNull;
  }

  Future<void> _openTransaction(MoneyTransaction transaction) async {
    String fingerprint(MoneyTransaction? t) => t == null
        ? ''
        : '${t.amountMinor}|${t.accountId}|${t.toAccountId}|${t.categoryId}|'
              '${t.title}|${t.note}|${t.date}';
    final was = fingerprint(transaction);
    await showViewTransactionSheet(
      context,
      transaction: transaction,
      accountStore: _accounts,
      categoryStore: _categories,
      transactionStore: _transactions,
    );
    await _load();
    // Edited or deleted there: the ledger screens reload.
    final now = _transactions.transactions
        .where((t) => t.id == transaction.id)
        .firstOrNull;
    if (fingerprint(now) != was) widget.onLedgerChanged?.call();
  }

  Future<void> _editSuggested(AgentSuggestion s, MoneyTransaction t) async {
    final digits = _account(t.accountId)?.digits ?? 2;
    await showSuggestedTransactionSheet(
      context,
      draft: TransactionDraft(
        type: t.type,
        amountText: AmountTyping.fromMinor(t.amountMinor, digits),
        title: t.title,
        categoryId: t.categoryId,
        accountId: t.accountId,
        date: t.date,
        note: t.note,
      ),
      onSave: (draft) async {
        final account = _account(draft.accountId);
        final minor = parseAccountAmount(
          draft.amountText,
          account?.digits ?? 2,
        );
        if (account == null || minor == null || draft.categoryId == null) {
          throw ArgumentError('Fill in the amount, category and account.');
        }
        await _repository.editTransactionAdd(
          s.id,
          type: draft.type,
          amountMinor: minor,
          accountId: account.id,
          categoryId: draft.categoryId!,
          title: draft.title,
          note: draft.note,
          date: draft.date,
        );
      },
      accountStore: _accounts,
      categoryStore: _categories,
      transactionStore: _transactions,
    );
    await _load();
  }

  /// The day an "add transaction" suggestion's transaction falls on.
  DateTime? _dayOf(AgentSuggestion s) {
    final date = DateTime.tryParse('${s.payload['date']}');
    return date == null ? null : DateUtils.dateOnly(date);
  }

  /// The day header for each run of "add transaction" suggestions on the same
  /// day, keyed by the run's first suggestion — the same grouping as the
  /// Transactions list, with the day's totals when they share a currency.
  Map<int, Widget> _dayHeaders(List<AgentSuggestion> shown, Set<int> grouped) {
    final headers = <int, Widget>{};
    if (!_stores) return headers;
    var i = 0;
    while (i < shown.length) {
      final first = shown[i];
      final day = first.kind == AgentSuggestionKind.transactionAdd
          ? _dayOf(first)
          : null;
      var j = i + 1;
      if (day != null) {
        while (j < shown.length &&
            shown[j].kind == AgentSuggestionKind.transactionAdd &&
            _dayOf(shown[j]) == day) {
          j++;
        }
        if (j - i > 1) grouped.addAll(shown.sublist(i, j).map((s) => s.id));
        var income = 0, expenses = 0;
        final accounts = <Account>{};
        for (final s in shown.sublist(i, j)) {
          if (s.payload['type'] == 'transfer') continue;
          final account = _account(s.payload['accountId'] as int?);
          final amount = s.payload['amount'];
          if (account == null || amount is! int) continue;
          accounts.add(account);
          if (s.payload['type'] == 'income') {
            income += amount;
          } else {
            expenses += amount;
          }
        }
        final one =
            accounts.map((a) => (a.currency, a.digits)).toSet().length == 1;
        final account = one ? accounts.first : null;
        headers[first.id] = TransactionDayHeader(
          date: day,
          income: account != null && income > 0
              ? formatTransactionMoney(income, account)
              : null,
          expenses: account != null && expenses > 0
              ? formatTransactionMoney(expenses, account)
              : null,
        );
      }
      i = j;
    }
    return headers;
  }

  /// [t] with the fields in [values] (a suggestion's payload, or what it
  /// replaced) put in.
  MoneyTransaction _with(MoneyTransaction t, Map<String, Object?> values) {
    final type = switch (values['type']) {
      final String stored => TransactionTypeStorage.fromStorage(stored),
      _ => t.type,
    };
    // A transfer has no category or title; one that stops being a transfer
    // has no destination.
    final transfer = type == TransactionType.transfer;
    return MoneyTransaction(
      id: t.id,
      type: type,
      amountMinor: values['amountMinor'] as int? ?? t.amountMinor,
      accountId: values['accountId'] as int? ?? t.accountId,
      toAccountId: transfer
          ? (values.containsKey('toAccountId')
                ? values['toAccountId'] as int?
                : t.toAccountId)
          : null,
      toAmountMinor: transfer
          ? (values.containsKey('toAmountMinor')
                ? values['toAmountMinor'] as int?
                : t.toAmountMinor)
          : null,
      categoryId: transfer
          ? null
          : values.containsKey('categoryId')
          ? values['categoryId'] as int?
          : t.categoryId,
      title: transfer
          ? null
          : values.containsKey('title')
          ? values['title'] as String?
          : t.title,
      note: values.containsKey('note') ? values['note'] as String? : t.note,
      date: switch (values['date']) {
        final int ms => DateTime.fromMillisecondsSinceEpoch(ms),
        _ => t.date,
      },
      icon: t.icon,
      badgeIcon: t.badgeIcon,
      isCreditCard: t.isCreditCard,
      isBalanceAdjustment: t.isBalanceAdjustment,
    );
  }

  /// The entry a new balance records: the saved one once approved, until
  /// then the one approving would add.
  Widget? _adjustmentEntry(AgentSuggestion s, Account account) {
    final Widget row;
    if (s.status == AgentSuggestionStatus.applied) {
      final saved = _transactions.transactions
          .where((t) => t.id == s.before?['transactionId'])
          .firstOrNull;
      if (saved == null) return null;
      row = _row(saved);
    } else {
      final difference =
          (s.payload['balance'] as int? ?? account.balanceMinor) -
          account.balanceMinor;
      if (difference == 0) return null;
      row = _row(
        MoneyTransaction(
          id: -1,
          type: difference > 0
              ? TransactionType.income
              : TransactionType.expense,
          amountMinor: difference.abs(),
          accountId: account.id,
          title: balanceAdjustmentCategory,
          date: s.createdAt,
          isBalanceAdjustment: true,
        ),
        // Nothing saved to open yet.
        onTap: () {},
      );
    }
    return MoneyCard(
      padding: EdgeInsets.zero,
      child: Material(type: MaterialType.transparency, child: row),
    );
  }

  Account? _account(int? id) =>
      _accounts.accounts.where((a) => a.id == id).firstOrNull;
  Category? _category(int? id) =>
      _categories.categories.where((c) => c.id == id).firstOrNull;

  /// A transaction as the row the rest of the app shows. [newCategory] names
  /// a category the AI suggested that doesn't exist yet.
  Widget _row(
    MoneyTransaction t, {
    String? newCategory,
    VoidCallback? onTap,
    bool showDate = true,
  }) {
    final category = newCategory == null
        ? _category(t.categoryId)
        : Category(
            id: -1,
            name: newCategory,
            type: t.type == TransactionType.income
                ? CategoryType.income
                : CategoryType.expense,
          );
    final source = _account(t.accountId);
    final String amount;
    if (t.type == TransactionType.transfer) {
      final to = _account(t.toAccountId);
      final sent = formatTransactionMoney(t.amountMinor, source);
      final received = formatTransactionMoney(t.receivedMinor, to);
      amount = sent == received ? sent : '$sent → $received';
    } else {
      amount =
          '${t.type == TransactionType.income ? '+ ' : '- '}'
          '${formatTransactionMoney(t.amountMinor, source)}';
    }
    return TransactionListRow(
      transaction: t,
      account: source,
      toAccount: _account(t.toAccountId),
      category: category,
      parentCategory: _category(category?.parentId),
      formattedAmount: amount,
      showDate: showDate,
      onTap: onTap ?? () => _openTransaction(t),
    );
  }

  /// A new SMS rule as the payment it would read, shown like an added
  /// transaction. With no account or category in the SMS the row asks for
  /// them; tapping it opens the transaction sheet, and saving there with them
  /// picked records the payment. Once saved, the row is that transaction.
  Widget _rulePreview(AgentSuggestion s, _RuleSample sample) {
    final scheme = Theme.of(context).colorScheme;
    final saved = _transactions.transactions
        .where((t) => t.id == s.payload['savedTransactionId'])
        .firstOrNull;
    final minor =
        ((double.tryParse(sample.amount.replaceAll(RegExp(r'[^0-9.]'), '')) ??
                    0) *
                100)
            .round();
    // The catch-all "Personal" says nothing, so it counts as no category.
    final known = switch (sample.category?.toLowerCase()) {
      null || 'personal' => null,
      _ => sample.category,
    };
    // What the user still picks on each payment when they review it.
    final todo = [
      if (sample.missingAccount) 'account',
      if (known == null) 'category',
    ];
    final t = MoneyTransaction(
      id: -1,
      type: sample.credit ? TransactionType.income : TransactionType.expense,
      amountMinor: minor,
      accountId: 0,
      title: sample.payee,
      note: sample.message,
      date: s.createdAt,
    );
    final row = saved != null
        ? _row(saved)
        : TransactionListRow(
            transaction: t,
            account: null,
            toAccount: null,
            category: known == null
                ? null
                : Category(
                    id: -1,
                    name: known,
                    type: sample.credit
                        ? CategoryType.income
                        : CategoryType.expense,
                  ),
            parentCategory: null,
            formattedAmount: '${sample.credit ? '+ ' : '- '}${sample.amount}',
            subtitle: todo.isEmpty
                ? null
                : '${known == null ? '' : '$known · '}Select ${todo.join(' and ')}',
            subtitleColor: todo.isEmpty ? null : coral,
            showDate: true,
            onTap: () => showSuggestedTransactionSheet(
              context,
              draft: TransactionDraft(
                type: t.type,
                amountText: AmountTyping.fromMinor(minor, 2),
                title: sample.payee,
                categoryId: _categories.categories
                    .where(
                      (c) =>
                          c.name.toLowerCase() == known?.toLowerCase() &&
                          c.type ==
                              (sample.credit
                                  ? CategoryType.income
                                  : CategoryType.expense),
                    )
                    .firstOrNull
                    ?.id,
                date: t.date,
                note: sample.message,
              ),
              onSave: (draft) async {
                final account = _account(draft.accountId);
                final minor = parseAccountAmount(
                  draft.amountText,
                  account?.digits ?? 2,
                );
                if (account == null ||
                    draft.categoryId == null ||
                    minor == null) {
                  throw ArgumentError(
                    'Pick an account and a category to save it.',
                  );
                }
                await _repository.saveRuleSample(
                  s.id,
                  type: draft.type,
                  amountMinor: minor,
                  accountId: account.id,
                  categoryId: draft.categoryId!,
                  title: draft.title,
                  note: draft.note,
                  date: draft.date,
                );
                widget.onLedgerChanged?.call();
              },
              accountStore: _accounts,
              categoryStore: _categories,
              transactionStore: _transactions,
            ).then((_) => _load()),
          );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(10, 4, 10, 10),
          child: Row(
            children: [
              Icon(Icons.rule_rounded, size: 18, color: scheme.primary),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  s.summary,
                  style: Theme.of(context).textTheme.titleSmall
                      ?.copyWith(fontWeight: FontWeight.w600),
                ),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10),
          child: Text(
            saved == null ? 'Example transaction' : 'Saved transaction',
            style: Theme.of(context).textTheme.labelMedium,
          ),
        ),
        MoneyCard(
          padding: EdgeInsets.zero,
          child: Material(type: MaterialType.transparency, child: row),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(10, 6, 10, 0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Approving installs the parser rule. Saving the example is a separate action.',
                style: Theme.of(context).textTheme.bodySmall,
              ),
              if (saved == null)
                Text(
                  'Tap the example to review and save it separately.',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              for (final line in s.detail)
                if (!line.startsWith('Sample:') &&
                    !line.startsWith('Read all '))
                  SuggestionDetailLine(line),
              ExpansionTile(
                tilePadding: EdgeInsets.zero,
                childrenPadding: const EdgeInsets.only(bottom: 8),
                title: const Text('Original SMS sample'),
                children: [
                  Text(
                    sample.message,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                  for (final line in s.detail)
                    if (line.startsWith('Read all '))
                      SuggestionDetailLine(line),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }

  /// An edit suggestion as two rows, the transaction before and after; null
  /// when its transaction is gone.
  Widget? _preview(AgentSuggestion s) {
    if (s.isCategoryAssignment) return CategoryAssignmentPreview(suggestion: s);
    if (const {
      AgentSuggestionKind.newCategory,
      AgentSuggestionKind.smsCorrection,
      AgentSuggestionKind.statementLayout,
      AgentSuggestionKind.debtEntry,
      AgentSuggestionKind.developerFeedback,
    }.contains(s.kind)) {
      return StructuredSuggestionPreview(suggestion: s);
    }
    if (s.isLoanRevision) return LoanRevisionSuggestionPreview(suggestion: s);
    if (s.kind == AgentSuggestionKind.newLoan) {
      final pending = s.status == AgentSuggestionStatus.pending;
      return LoanSuggestionPreview(
        payload: s.payload,
        pending: s.status != AgentSuggestionStatus.applied,
        accountOf: _account,
        rowFor: (id) {
          final t = _transactions.transactions
              .where((t) => t.id == id)
              .firstOrNull;
          return t == null || !_stores ? null : _row(t);
        },
        onUpdatesBalance: !pending || _busy
            ? null
            : (on) => _run(() async {
                await _repository.setUpdatesBalance(s.id, on);
                return false;
              }),
      );
    }
    if (s.kind == AgentSuggestionKind.portfolio) {
      return PortfolioSuggestionPreview.maybe(
        payload: s.payload,
        detail: s.detail,
        status: s.status,
      );
    }
    if (s.kind == AgentSuggestionKind.account) {
      if (!_stores) return null;
      // Archived accounts too: restoring names one.
      return AccountSuggestionPreview.maybe(
        payload: s.payload,
        detail: s.detail,
        status: s.status,
        before: s.before,
        accountOf: _accounts.byId,
        adjustmentEntry: (account) => _adjustmentEntry(s, account),
      );
    }
    if (s.kind == AgentSuggestionKind.recurringPayment) {
      return RecurringSuggestionPreview(
        payload: s.payload,
        account: _stores ? _account(s.payload['accountId'] as int?) : null,
        category: _stores
            ? _categories.categories
                  .where((c) => c.id == s.payload['categoryId'])
                  .firstOrNull
            : null,
        rowFor: (id) {
          final t = _transactions.transactions
              .where((t) => t.id == id)
              .firstOrNull;
          return t == null || !_stores ? null : _row(t);
        },
        accountOf: _stores ? _account : null,
        pending: s.status != AgentSuggestionStatus.applied,
        savedFromSms: s.status == AgentSuggestionStatus.applied
            ? [...?(s.before?['savedSms'] as List?)?.cast<int>()]
            : const [],
      );
    }
    if (s.kind == AgentSuggestionKind.parserRule) {
      final sample = _RuleSample.parse(s.detail);
      if (sample == null) return null;
      return _rulePreview(s, sample);
    }
    if (s.kind == AgentSuggestionKind.transactionAdd) {
      if (!_stores) return null;
      final p = s.payload;
      final amount = p['amount'];
      final accountId = p['accountId'];
      if (amount is! int || accountId is! int || _account(accountId) == null) {
        return null;
      }
      final type = TransactionTypeStorage.fromStorage('${p['type']}');
      final saved = s.status == AgentSuggestionStatus.applied
          ? _transactions.transactions
                .where((t) => t.id == s.before?['transactionId'])
                .firstOrNull
          : null;
      final t =
          saved ??
          MoneyTransaction(
            id: -1,
            type: type,
            amountMinor: amount,
            accountId: accountId,
            toAccountId: p['toAccountId'] as int?,
            toAmountMinor: p['toAmount'] as int?,
            categoryId: p['categoryId'] as int?,
            title: p['title'] as String?,
            note: p['note'] as String?,
            date: DateTime.tryParse('${p['date']}') ?? s.createdAt,
          );
      // Tapping opens the usual edit page, so a wrong detail can be fixed
      // before approving; saving rewrites the suggestion, not the ledger.
      final row = _row(
        t,
        newCategory: saved == null ? p['categoryName'] as String? : null,
        showDate: false,
        onTap: saved != null
            ? () => _openTransaction(saved)
            : type == TransactionType.transfer ||
                  s.status == AgentSuggestionStatus.applied
            ? () {}
            : () => _editSuggested(s, t),
      );
      // The row in its card, as the Transactions list shows it (the day heads
      // the group of suggestions). The note is left to the view sheet.
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(10, 3, 10, 5),
            child: Text(
              s.status == AgentSuggestionStatus.applied
                  ? 'Transaction recorded'
                  : switch (type) {
                      TransactionType.expense => 'Add expense',
                      TransactionType.income => 'Add income',
                      TransactionType.transfer => 'Add transfer',
                    },
              style: Theme.of(context).textTheme.titleSmall,
            ),
          ),
          MoneyCard(
            padding: EdgeInsets.zero,
            child: Material(type: MaterialType.transparency, child: row),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(10, 4, 10, 2),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final line in s.detail) SuggestionDetailLine(line),
                if (saved == null &&
                    s.status != AgentSuggestionStatus.applied &&
                    type != TransactionType.transfer)
                  Text(
                    'Tap the transaction to edit before approving.',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
              ],
            ),
          ),
        ],
      );
    }
    if (s.kind != AgentSuggestionKind.transactionEdit || !_stores) return null;
    final current = _transactionOf(s);
    if (current == null) return null;
    final applied = s.status == AgentSuggestionStatus.applied;
    if (s.payload['loanId'] != null) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              applied ? 'Loan payment linked' : 'Link to loan payment',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            _row(current),
            for (final line in s.detail) SuggestionDetailLine(line),
          ],
        ),
      );
    }
    if (s.payload['delete'] == true) {
      final theme = Theme.of(context);
      return _EditPreview(
        beforeLabel: 'Now',
        afterLabel: 'If approved',
        before: _row(current),
        after: Padding(
          padding: const EdgeInsets.fromLTRB(16, 6, 16, 10),
          child: Text(
            'Deleted. Undo puts it back.',
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.error,
            ),
          ),
        ),
      );
    }
    final newCategory = s.payload['categoryName'] as String?;
    final before = applied && s.before != null
        ? _with(current, s.before!)
        : current;
    final after = applied ? current : _with(current, s.payload);
    return _EditPreview(
      beforeLabel: applied ? 'Before' : 'Now',
      afterLabel: applied ? 'Now' : 'If approved',
      before: _row(
        before,
        onTap: applied ? () {} : () => _openTransaction(current),
      ),
      after: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _row(
            after,
            newCategory: applied ? null : newCategory,
            onTap: applied ? () => _openTransaction(current) : () {},
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final line in s.detail)
                  if (!line.startsWith('Category:') &&
                      !line.startsWith('Title:'))
                    SuggestionDetailLine(line),
                if (s.payload.containsKey('note') &&
                    (s.payload['note'] as String?)?.isNotEmpty == true)
                  SuggestionDetailLine('New note: ${s.payload['note']}'),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// Runs [action], then reloads. [changed] says whether the ledger moved.
  Future<void> _run(Future<bool> Function() action, {String? done}) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    var changed = false;
    try {
      changed = await action();
    } catch (_) {
      _error = 'Something went wrong. Try again.';
    }
    if (changed) widget.onLedgerChanged?.call();
    await _load();
    if (!mounted) return;
    setState(() => _busy = false);
    if (done != null && _error == null) {
      showAppToast(context, done, icon: Icons.check_circle_rounded);
    }
  }

  void _approve(AgentSuggestion s) async {
    var applied = false;
    await _run(() async {
      final error = await _repository.apply(s.id);
      if (error == null) _rulesChanged([s]);
      return applied = error == null;
    });
    if (applied) {
      await _offerToShare([s]);
      await _offerImports([s]);
    }
  }

  /// A well-done note for approved fixes, offering to share them.
  Future<void> _offerToShare(Iterable<AgentSuggestion> approved) async {
    final community = widget.community;
    if (community == null || !mounted) return;
    await offerToShareFixes(context, community, approved);
  }

  /// For each approved statement layout, offers to import its file now.
  Future<void> _offerImports(Iterable<AgentSuggestion> approved) async {
    for (final s in approved) {
      if (s.kind != AgentSuggestionKind.statementLayout || !mounted) continue;
      if (s.payload['signature'] case final String signature) {
        await widget.onLayoutApproved?.call(context, signature);
      }
    }
  }

  void _rulesChanged(Iterable<AgentSuggestion> changed) {
    if (changed.any((s) => s.kind == AgentSuggestionKind.parserRule)) {
      widget.onRulesChanged?.call();
    }
  }

  void _reject(AgentSuggestion s) => _run(() async {
    await _repository.reject(s.id);
    return false;
  });

  void _undo(AgentSuggestion s) => _run(() async {
    final error = await _repository.undo(s.id);
    if (error != null) _error = error;
    if (error == null) _rulesChanged([s]);
    return error == null;
  }, done: 'Change undone');

  List<AgentSuggestion> get _pending => [
    for (final s in _suggestions ?? const <AgentSuggestion>[])
      if (s.status == AgentSuggestionStatus.pending) s,
  ];

  Future<void> _approveAll() async {
    final selected = _pending;
    if (_busy || selected.isEmpty) return;
    if (!await showConfirmationAlert(
          context,
          title: 'Approve ${selected.length} suggestions?',
          message:
              'This applies every listed pending change, including hidden types. '
              'Balances, transactions, and rules may change; some changes cannot be undone.',
          confirmLabel: 'Approve all',
        ) ||
        !mounted)
      return;
    final selectedPayloads = {
      for (final s in selected) s.id: jsonEncode(s.payload),
    };
    final approved = <AgentSuggestion>[];
    await _run(() async {
      final current = await _repository.load(
        statuses: {AgentSuggestionStatus.pending},
        limit: -1,
      );
      for (final s in current.where(
        (s) => selectedPayloads[s.id] == jsonEncode(s.payload),
      )) {
        if (await _repository.apply(s.id) == null) approved.add(s);
      }
      _rulesChanged(approved);
      final failed = selected.length - approved.length;
      if (failed > 0)
        _error = '$failed could not be applied. Review the remaining changes.';
      return approved.isNotEmpty;
    });
    if (!mounted || approved.isEmpty) return;
    showAppToast(
      context,
      '${approved.length} approved',
      icon: Icons.check_circle_rounded,
    );
    await _offerToShare(approved);
    await _offerImports(approved);
  }

  Future<void> _rejectAll() async {
    final selected = _pending;
    if (_busy || selected.isEmpty) return;
    if (!await showConfirmationAlert(
          context,
          title: 'Skip ${selected.length} suggestions?',
          message: 'No records will change. You can find these suggestions again in Skipped.',
          confirmLabel: 'Skip all',
        ) ||
        !mounted)
      return;
    await _run(() async {
      final selectedPayloads = {
        for (final s in selected) s.id: jsonEncode(s.payload),
      };
      final current = await _repository.load(
        statuses: {AgentSuggestionStatus.pending},
        limit: -1,
      );
      for (final s in current.where(
        (s) => selectedPayloads[s.id] == jsonEncode(s.payload),
      )) {
        await _repository.reject(s.id);
      }
      return false;
    }, done: 'Suggestions skipped');
  }

  @override
  Widget build(BuildContext context) => FeaturePage(
    title: 'AI suggestions',
    actions: [
      IconButton(
        tooltip: 'Refresh suggestions',
        onPressed: _busy ? null : _load,
        icon: const Icon(Icons.refresh_rounded),
      ),
      if (_pending.length > 1)
        MorePopupButton<bool>(
          tooltip: 'Manage pending suggestions',
          items: const [
            MorePopupItem(
              value: true,
              label: 'Approve all',
              icon: Icons.check_rounded,
            ),
            MorePopupItem(
              value: false,
              label: 'Skip all',
              icon: Icons.close_rounded,
            ),
          ],
          onSelected: (approve) {
            if (approve) {
              _approveAll();
            } else {
              _rejectAll();
            }
          },
        ),
    ],
    child: _body(context),
  );

  Widget _body(BuildContext context) {
    final suggestions = _suggestions;
    if (suggestions == null) {
      return _error == null
          ? const Center(child: CircularProgressIndicator())
          : EmptyState(
              icon: Icons.error_outline_rounded,
              title: 'Couldn’t load',
              message: _error!,
              actionLabel: 'Try again',
              onAction: _load,
            );
    }
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodyMedium?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    List<AgentSuggestion> of(Set<AgentSuggestionStatus> statuses) => [
      for (final s in suggestions)
        if (statuses.contains(s.status)) s,
    ];
    final pending = of({AgentSuggestionStatus.pending});
    final applied = of({AgentSuggestionStatus.applied});
    // Undone ones are as good as rejected: not in effect, and can come back.
    final rejected = of({
      AgentSuggestionStatus.rejected,
      AgentSuggestionStatus.undone,
    });
    Widget page(_Tab tab) {
      final items = switch (tab) {
        _Tab.pending => pending,
        _Tab.applied => applied,
        _Tab.rejected => rejected,
      };
      final groups = items.map(_groupFor).toSet();
      final requested = _filters[tab] ?? _ReviewGroup.all;
      final filter = groups.contains(requested) ? requested : _ReviewGroup.all;
      final shown = filter == _ReviewGroup.all
          ? items
          : items.where((s) => _groupFor(s) == filter).toList();
      final grouped = <int>{};
      final headers = _dayHeaders(shown, grouped);
      return RefreshIndicator(
        onRefresh: _load,
        child: CustomScrollView(
          // Pull to refresh works even when the list is short.
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: [
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(18, 4, 18, 0),
              sliver: SliverList(
                delegate: SliverChildListDelegate([
                  if (items.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(4, 2, 4, 8),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            tab == _Tab.pending
                                ? '${items.length} ${items.length == 1 ? 'change' : 'changes'} to review'
                                : '${items.length} ${tab == _Tab.applied ? 'approved' : 'skipped'}',
                            style: theme.textTheme.titleMedium,
                          ),
                          if (tab == _Tab.pending)
                            Text(
                              'Open a change to review its effect. Nothing is applied until you approve.',
                              style: muted,
                            ),
                          if (groups.length > 1) ...[
                            const SizedBox(height: 12),
                            AppChoiceField<_ReviewGroup>(
                              label: 'Show changes',
                              value: filter,
                              items: [
                                const ChoiceItem(
                                  value: _ReviewGroup.all,
                                  label: 'All types',
                                  icon: Icon(Icons.list_alt_rounded),
                                ),
                                for (final group in _ReviewGroup.values)
                                  if (groups.contains(group))
                                    ChoiceItem(
                                      value: group,
                                      label:
                                          '${group.label} (${items.where((s) => _groupFor(s) == group).length})',
                                      icon: Icon(group.icon),
                                    ),
                              ],
                              onChanged: (value) => setState(() {
                                _filters[tab] = value;
                                _expandedId = null;
                              }),
                            ),
                          ],
                        ],
                      ),
                    ),
                  if (_error != null)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
                      child: Semantics(
                        liveRegion: true,
                        child: Text(
                          _error!,
                          style: TextStyle(color: theme.colorScheme.error),
                        ),
                      ),
                    ),
                ]),
              ),
            ),
            SliverPadding(
              padding: const EdgeInsets.symmetric(horizontal: 18),
              sliver: SliverList(
                delegate: SliverChildBuilderDelegate(
                  (context, index) {
                    final s = shown[index];
                    final expanded = shown.length == 1 || _expandedId == s.id;
                    return Column(
                      key: ValueKey(s.id),
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        ?headers[s.id],
                        Padding(
                          padding: const EdgeInsets.only(bottom: appCardGap),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              if (shown.length > 1)
                                _SuggestionSummary(
                                  suggestion: s,
                                  expanded: expanded,
                                  onTap: () => setState(
                                    () => _expandedId = expanded ? null : s.id,
                                  ),
                                ),
                              if (expanded) ...[
                                if (shown.length > 1) const SizedBox(height: 8),
                                _SuggestionCard(
                                  key: ValueKey('detail-${s.id}'),
                                  suggestion: s,
                                  preview: _preview(s),
                                  hideReason: false,
                                  bare:
                                      s.kind ==
                                          AgentSuggestionKind.transactionAdd ||
                                      s.kind == AgentSuggestionKind.parserRule,
                                  onApprove: _busy ? null : () => _approve(s),
                                  onReject: _busy || tab != _Tab.pending
                                      ? null
                                      : () => _reject(s),
                                  onUndo: s.canUndo && !_busy
                                      ? () => _undo(s)
                                      : null,
                                ),
                              ],
                            ],
                          ),
                        ),
                      ],
                    );
                  },
                  childCount: shown.length,
                  findChildIndexCallback: (key) {
                    final index = shown.indexWhere(
                      (s) => key == ValueKey(s.id),
                    );
                    return index < 0 ? null : index;
                  },
                ),
              ),
            ),
            // At the end of the list, or the foot of the screen when
            // the list is short.
            SliverFillRemaining(
              // Empty: a body of the viewport's height for the empty
              // state. Otherwise the footnote hugs the bottom.
              hasScrollBody: shown.isEmpty,
              child: Column(
                children: [
                  if (shown.isEmpty)
                    Expanded(
                      child: switch (tab) {
                        _Tab.pending => const EmptyState(
                          icon: Icons.auto_awesome_outlined,
                          art: EmptyArt.chat,
                          title: 'Nothing waiting',
                          message:
                              'Fixes from Claude or ChatGPT show up here. '
                              'Nothing changes until you approve.',
                        ),
                        _Tab.applied => const EmptyState(
                          icon: Icons.check_circle_outline_rounded,
                          art: EmptyArt.chatRead,
                          title: 'Nothing approved yet',
                          message: 'Suggestions you approve are listed here.',
                        ),
                        _Tab.rejected => const EmptyState(
                          icon: Icons.archive_outlined,
                          art: EmptyArt.archive,
                          title: 'Nothing skipped',
                          message:
                              'Suggestions you skip or undo are listed here.',
                        ),
                      },
                    )
                  else
                    const Spacer(),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(22, 16, 22, 28),
                    child: Text(
                      'Suggestions are kept for 30 days after you decide.',
                      textAlign: TextAlign.center,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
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

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(18, 4, 18, 8),
          child: SegmentedPillTabBar(
            controller: _tabs,
            labels: [
              pending.isEmpty ? 'Review' : 'Review ${pending.length}',
              'Done',
              'Skipped',
            ],
          ),
        ),
        Expanded(
          child: TabBarView(
            controller: _tabs,
            children: [for (final tab in _Tab.values) page(tab)],
          ),
        ),
      ],
    );
  }
}

enum _Tab { pending, applied, rejected }

enum _ReviewGroup {
  all('All types', Icons.list_alt_rounded),
  transactions('Transactions', Icons.receipt_long_outlined),
  categories('Categories', Icons.category_outlined),
  messages('SMS & statements', Icons.sms_outlined),
  accounts('Accounts', Icons.account_balance_wallet_outlined),
  loans('Loans & debts', Icons.handshake_outlined),
  recurring('Recurring payments', Icons.autorenew_rounded),
  investments('Investments', Icons.show_chart_rounded),
  feedback('Feedback', Icons.forum_outlined);

  const _ReviewGroup(this.label, this.icon);
  final String label;
  final IconData icon;
}

_ReviewGroup _groupFor(AgentSuggestion s) {
  if (s.isCategoryAssignment) return _ReviewGroup.categories;
  return switch (s.kind) {
    AgentSuggestionKind.transactionAdd ||
    AgentSuggestionKind.transactionEdit => _ReviewGroup.transactions,
    AgentSuggestionKind.newCategory => _ReviewGroup.categories,
    AgentSuggestionKind.smsCorrection ||
    AgentSuggestionKind.parserRule ||
    AgentSuggestionKind.statementLayout => _ReviewGroup.messages,
    AgentSuggestionKind.account => _ReviewGroup.accounts,
    AgentSuggestionKind.newLoan ||
    AgentSuggestionKind.debtEntry => _ReviewGroup.loans,
    AgentSuggestionKind.recurringPayment => _ReviewGroup.recurring,
    AgentSuggestionKind.portfolio => _ReviewGroup.investments,
    AgentSuggestionKind.developerFeedback => _ReviewGroup.feedback,
  };
}

class _SuggestionSummary extends StatelessWidget {
  const _SuggestionSummary({
    required this.suggestion,
    required this.expanded,
    required this.onTap,
  });
  final AgentSuggestion suggestion;
  final bool expanded;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final group = _groupFor(suggestion);
    return MoneyCard(
      padding: EdgeInsets.zero,
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Row(
              children: [
                IconTile(group.icon, size: 36),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        group.label,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        suggestion.kind == AgentSuggestionKind.newCategory &&
                                !suggestion.isCategoryAssignment &&
                                suggestion.payload['name'] is String
                            ? 'Create ${suggestion.payload['name']}'
                            : suggestion.summary,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.titleSmall,
                      ),
                      const SizedBox(height: 6),
                      Row(
                        children: [
                          if (suggestion.source case final source?) ...[
                            AiAppLogo(source, size: 18),
                            const SizedBox(width: 6),
                          ],
                          Expanded(
                            child: Text(
                              DateFormat('d MMM, HH:mm').format(
                                suggestion.decidedAt ?? suggestion.createdAt,
                              ),
                              style: theme.textTheme.bodySmall,
                            ),
                          ),
                          if (suggestion.error != null)
                            Text(
                              'Needs attention',
                              style: TextStyle(
                                fontSize: 12,
                                color: theme.colorScheme.error,
                              ),
                            )
                          else if (suggestion.status !=
                              AgentSuggestionStatus.pending)
                            _Status(suggestion.status),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Icon(
                  expanded
                      ? Icons.expand_less_rounded
                      : Icons.chevron_right_rounded,
                  color: theme.colorScheme.primary,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _SuggestionCard extends StatelessWidget {
  const _SuggestionCard({
    super.key,
    required this.suggestion,
    this.preview,
    this.bare = false,
    this.hideReason = false,
    this.onApprove,
    this.onReject,
    this.onUndo,
  });
  final AgentSuggestion suggestion;

  /// For a transaction edit: the transaction before and after, shown in
  /// place of the summary and the list of changes.
  final Widget? preview;

  /// Drawn without its own card, for a preview that is already a card (the
  /// day and row as the Transactions list shows them).
  final bool bare;

  /// Several suggestions share a day, so the AI's reason is left out; the
  /// AI is asked to give one only when an entry needs attention.
  final bool hideReason;
  final VoidCallback? onApprove, onReject, onUndo;

  IconData get _icon => switch (suggestion.kind) {
    AgentSuggestionKind.newCategory => Icons.create_new_folder_outlined,
    AgentSuggestionKind.smsCorrection => Icons.sms_outlined,
    AgentSuggestionKind.transactionEdit => Icons.edit_note_rounded,
    AgentSuggestionKind.parserRule => Icons.rule_rounded,
    AgentSuggestionKind.statementLayout => Icons.table_chart_outlined,
    AgentSuggestionKind.newLoan => Icons.account_balance_outlined,
    AgentSuggestionKind.debtEntry => Icons.handshake_outlined,
    AgentSuggestionKind.transactionAdd => Icons.add_card_rounded,
    AgentSuggestionKind.recurringPayment => Icons.autorenew_rounded,
    AgentSuggestionKind.account => Icons.account_balance_wallet_outlined,
    AgentSuggestionKind.portfolio => Icons.show_chart_rounded,
    AgentSuggestionKind.developerFeedback => Icons.forum_outlined,
  };

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final s = suggestion;
    final pending = s.status == AgentSuggestionStatus.pending;
    final preview = this.preview;
    // The rows carry their own padding, so the card's sits around the rest.
    final bare = this.bare && preview != null;
    // Claude's or ChatGPT's mark, for a suggestion that says who made it.
    final source = s.source;
    final logo = source == null ? null : AiAppLogo(source, size: 18);
    final inset = EdgeInsets.symmetric(horizontal: bare ? 6 : 16);
    Widget wrap(Widget child) => bare
        // A thin outline sets one suggestion apart from the next.
        ? Container(
            padding: const EdgeInsets.fromLTRB(8, 8, 8, 6),
            decoration: BoxDecoration(
              border: Border.all(
                color: scheme.outlineVariant.withValues(alpha: .6),
              ),
              borderRadius: BorderRadius.circular(24),
            ),
            child: child,
          )
        : MoneyCard(
            padding: const EdgeInsets.only(top: 14, bottom: 10),
            child: child,
          );
    return wrap(
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (preview != null) ...[
            if (!pending && !bare)
              Padding(
                padding: inset,
                child: Align(
                  alignment: Alignment.centerRight,
                  child: _Status(s.status),
                ),
              ),
            preview,
          ] else ...[
            Padding(
              padding: inset,
              child: Row(
                children: [
                  Icon(_icon, size: 20, color: scheme.primary),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      s.summary,
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  if (!pending) ...[
                    const SizedBox(width: 8),
                    _Status(s.status),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 8),
            for (final line in s.detail)
              Padding(
                padding: inset.copyWith(bottom: 2),
                child: Text(line, style: theme.textTheme.bodyMedium),
              ),
          ],
          if (s.reason != null && !hideReason) ...[
            const SizedBox(height: 6),
            Padding(
              padding: inset,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (logo != null) ...[
                    Padding(
                      padding: const EdgeInsets.only(top: 1),
                      child: logo,
                    ),
                    const SizedBox(width: 8),
                  ],
                  Expanded(
                    child: Text(
                      '“${s.reason}”',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                        fontStyle: FontStyle.italic,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
          if (s.error != null) ...[
            const SizedBox(height: 6),
            Padding(
              padding: inset,
              child: Text(
                s.error!,
                style: theme.textTheme.bodySmall?.copyWith(color: scheme.error),
              ),
            ),
          ],
          const SizedBox(height: 8),
          Padding(
            padding: inset,
            child: LayoutBuilder(
              builder: (context, constraints) {
                final meta = Row(
                  children: [
                    if (logo != null && !(s.reason != null && !hideReason)) ...[
                      logo,
                      const SizedBox(width: 8),
                    ],
                    Expanded(
                      child: Text(
                        DateFormat('d MMM, HH:mm')
                            .format(s.decidedAt ?? s.createdAt),
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                    if (bare && !pending) _Status(s.status),
                  ],
                );
                if (pending) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      meta,
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          Expanded(
                            child: PillButton(
                              label: 'Skip',
                              primary: false,
                              onPressed: onReject,
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: PillButton(
                              label: 'Approve',
                              onPressed: onApprove,
                            ),
                          ),
                        ],
                      ),
                    ],
                  );
                }
                final actions = <Widget>[
                  if (s.canUndo)
                    CardAction(
                      label: 'Undo',
                      icon: Icons.undo_rounded,
                      color: scheme.primary,
                      outlined: true,
                      onTap: onUndo,
                    )
                  else if (s.status != AgentSuggestionStatus.applied)
                    CardAction(
                      label: 'Apply',
                      icon: Icons.check_rounded,
                      color: scheme.primary,
                      onTap: onApprove,
                    ),
                ];
                if (constraints.maxWidth < 310 ||
                    MediaQuery.textScalerOf(context).scale(14) > 17) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      meta,
                      if (actions.isNotEmpty) ...[
                        const SizedBox(height: 8),
                        Wrap(
                          alignment: WrapAlignment.end,
                          spacing: 8,
                          runSpacing: 6,
                          children: actions,
                        ),
                      ],
                    ],
                  );
                }
                return Row(
                  children: [
                    Expanded(child: meta),
                    for (final action in actions) ...[
                      const SizedBox(width: 8),
                      action,
                    ],
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

/// What a "New SMS rule" suggestion says it read, taken back out of its
/// detail lines: the example ("₹216.00 credit · Meesho"), whether it reads an
/// account, and the sample message. Null when the lines aren't in that shape.
class _RuleSample {
  const _RuleSample(
    this.amount,
    this.credit,
    this.payee,
    this.message,
    this.category,
    this.missingAccount,
    this.missingCategory,
  );
  final String amount, payee, message;
  final bool missingAccount, missingCategory;

  /// What the parser filed it under, e.g. "Refunds"; null when it has no idea.
  final String? category;
  final bool credit;

  static _RuleSample? parse(List<String> detail) {
    String? value(String prefix) {
      for (final line in detail) {
        if (line.startsWith(prefix)) return line.substring(prefix.length);
      }
      return null;
    }

    final from = value('From: ');
    final reads = value('Reads: ');
    final read = value('Read all ');
    final sample = value('Sample: ');
    if (from == null || reads == null || read == null || sample == null) {
      return null;
    }
    final at = read.indexOf(', e.g. ');
    if (at < 0) return null;
    final pieces = read.substring(at + 7).split(' · ');
    final money = pieces.first.split(' ');
    return _RuleSample(
      money.first,
      money.length > 1 && money.last == 'credit',
      pieces.length > 1 ? pieces[1] : from.split(', ').first,
      sample,
      value('Category: '),
      value('Missing: account') != null ||
          !reads.split(', ').contains('account'),
      value('Missing: category') != null,
    );
  }
}

/// A transaction edit as the transaction before and after it, each the row
/// the rest of the app shows, joined by an arrow.
class _EditPreview extends StatelessWidget {
  const _EditPreview({
    required this.beforeLabel,
    required this.afterLabel,
    required this.before,
    required this.after,
  });
  final String beforeLabel, afterLabel;
  final Widget before, after;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final label = Theme.of(context).textTheme.labelMedium
        ?.copyWith(color: scheme.onSurfaceVariant, fontWeight: FontWeight.w600);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Text(beforeLabel, style: label),
        ),
        before,
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Row(
            children: [
              Text(afterLabel, style: label?.copyWith(color: scheme.primary)),
              const SizedBox(width: 6),
              Icon(
                Icons.arrow_downward_rounded,
                size: 16,
                color: scheme.primary,
              ),
            ],
          ),
        ),
        after,
      ],
    );
  }
}

class _Status extends StatelessWidget {
  const _Status(this.status);
  final AgentSuggestionStatus status;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final (label, color) = switch (status) {
      AgentSuggestionStatus.applied => ('Approved', scheme.primary),
      AgentSuggestionStatus.rejected => ('Skipped', scheme.onSurfaceVariant),
      AgentSuggestionStatus.undone => ('Undone', scheme.onSurfaceVariant),
      AgentSuggestionStatus.pending => ('Pending', scheme.onSurfaceVariant),
    };
    return Text(
      label,
      style: Theme.of(context).textTheme.labelMedium?.copyWith(color: color),
    );
  }
}
