import 'dart:async';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../../data/repositories/spending_insights_repository.dart';
import '../../../domain/account.dart';
import '../../../domain/currency_scope.dart';
import '../../../domain/recurring_payment.dart';
import '../../../state/budget_store.dart';
import '../../budgets/budget_summary_screen.dart';
import '../../../domain/transaction.dart';
import '../../../state/account_store.dart';
import '../../../state/category_store.dart';
import '../../../state/main_currency_controller.dart';
import '../../../state/pro_controller.dart';
import '../../../state/recurring_payment_store.dart';
import '../../../state/transaction_store.dart';
import '../../components/choice_list_sheet.dart';
import '../../components/common.dart';
import '../../components/currency_notice.dart';
import '../../components/feature_page.dart';
import '../../components/money_amount_text.dart';
import '../../components/transactions/transaction_list_row.dart';
import '../../transactions/transaction_sheet.dart';
import '../pro/pro_screen.dart';
import '../recurring/recurring_payment_detail_screen.dart';

class SpendingInsightsScreen extends StatefulWidget {
  const SpendingInsightsScreen({
    super.key,
    required this.accountStore,
    required this.categoryStore,
    required this.transactionStore,
    this.recurringStore,
    this.budgetStore,
    this.initialScope,
    this.now,
  });
  final AccountStore accountStore;
  final CategoryStore categoryStore;
  final TransactionStore transactionStore;
  final RecurringPaymentStore? recurringStore;
  final BudgetStore? budgetStore;
  final CurrencyScope? initialScope;
  final DateTime? now;

  @override
  State<SpendingInsightsScreen> createState() => _SpendingInsightsScreenState();
}

class _SpendingInsightsScreenState extends State<SpendingInsightsScreen> {
  final _pro = ProController.instance;
  late final repository = SpendingInsightsRepository(
    widget.transactionStore.repository.database,
  );
  late final changes = Listenable.merge([
    widget.accountStore,
    widget.categoryStore,
    widget.transactionStore,
    ?widget.recurringStore,
    ?widget.budgetStore,
    _pro,
  ]);
  CurrencyScope? _scope;
  Future<SpendingInsights>? _data;
  Timer? _refreshTimer;
  String? _scopeRevision;

  List<SingleCurrency> get _singles => [
    ...widget.accountStore.allAccounts
        .map((a) => SingleCurrency(a.currency, a.digits))
        .toSet(),
  ];
  CurrencyScope get scope =>
      (_scope is CombinedCurrency
          ? MainCurrencyScope.maybeOf(context)?.combined ?? _scope
          : _scope) ??
      widget.initialScope ??
      MainCurrencyScope.maybeOf(context)?.accountScope ??
      _singles.firstOrNull ??
      const SingleCurrency('INR', 2);
  DateTime get _now => widget.now ?? DateTime.now();

  @override
  void initState() {
    super.initState();
    changes.addListener(_changed);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final value = scope;
    final revision =
        "${value.runtimeType}:${value.code}:${value.digits}:"
        "${value is CombinedCurrency ? value.rateDate : null}:"
        "${value is CombinedCurrency ? value.rates.toString() : ''}";
    if (_pro.featuresUnlocked &&
        (_data == null || revision != _scopeRevision)) {
      _scopeRevision = revision;
      _data = repository.load(value, asOf: _now);
    }
  }

  void _changed() {
    _refreshTimer?.cancel();
    if (!_pro.featuresUnlocked) {
      if (mounted) setState(() => _data = null);
      return;
    }
    _refreshTimer = Timer(const Duration(milliseconds: 150), () {
      if (mounted)
        setState(() {
          _data = repository.load(scope, asOf: _now);
        });
    });
  }

  @override
  void dispose() {
    _refreshTimer?.cancel();
    changes.removeListener(_changed);
    super.dispose();
  }

  String money(int value, {CurrencyScope? inScope}) {
    final s = inScope ?? scope;
    return '${s is CombinedCurrency ? '\u2248 ' : ''}${formatAccountMoney(value, currency: s.code, digits: s.digits)}';
  }

  static String range(InsightWindow w) =>
      '${DateFormat.MMMd().format(w.start)} - ${DateFormat.yMMMd().format(DateTime(w.end.year, w.end.month, w.end.day - 1))}';

  Future<void> _pickCurrency() async {
    final combined = MainCurrencyScope.maybeOf(context)?.combined;
    final picked = await showChoiceListSheet<CurrencyScope>(
      context,
      title: 'Currency',
      selected: scope,
      items: [
        if (combined != null && _singles.length > 1)
          ChoiceItem(
            value: combined,
            icon: const Icon(Icons.account_balance_wallet_outlined),
            label: 'All accounts - ${combined.code}',
          ),
        for (final s in _singles)
          ChoiceItem(
            value: s,
            icon: const Icon(Icons.account_balance_wallet_outlined),
            label: '${s.code} accounts',
          ),
      ],
    );
    if (picked != null && mounted)
      setState(() {
        _scope = picked;
        _data = repository.load(picked, asOf: _now);
      });
  }

  @override
  Widget build(BuildContext context) => FeaturePage(
    title: 'Spending insights',
    child: !_pro.featuresUnlocked
        ? _locked(context)
        : FutureBuilder<SpendingInsights>(
            future: _data,
            builder: (context, snapshot) {
              final data = snapshot.connectionState == ConnectionState.done
                  ? snapshot.data
                  : null;
              return ListView(
                padding: EdgeInsets.fromLTRB(
                  18,
                  12,
                  18,
                  24 + MediaQuery.paddingOf(context).bottom,
                ),
                children: [
                  if (_singles.length > 1)
                    Align(
                      alignment: AlignmentDirectional.centerEnd,
                      child: TextButton.icon(
                        onPressed: _pickCurrency,
                        icon: const Icon(Icons.account_balance_wallet_outlined),
                        label: Text(
                          scope is CombinedCurrency
                              ? 'All accounts - ${scope.code}'
                              : '${scope.code} accounts',
                        ),
                      ),
                    ),
                  if (snapshot.hasError)
                    MoneyCard(
                      child: Column(
                        children: [
                          const Text('Could not load spending insights.'),
                          TextButton(
                            onPressed: _changed,
                            child: const Text('Try again'),
                          ),
                        ],
                      ),
                    )
                  else if (data == null)
                    const Padding(
                      padding: EdgeInsets.all(28),
                      child: Center(child: CircularProgressIndicator()),
                    )
                  else ...[
                    if (snapshot.connectionState == ConnectionState.waiting)
                      const LinearProgressIndicator(),
                    _overview(context, data),
                    const SizedBox(height: 12),
                    CurrencyNotice(
                      scope: scope,
                      missing: {...data.missing, ...data.recurringMissing},
                    ),
                    _trends(context, data),
                    const SizedBox(height: 12),
                    _repeat(context, data),
                    const SizedBox(height: 12),
                    _budget(context, data),
                    const SizedBox(height: 12),
                    _recurring(context, data),
                    const SizedBox(height: 12),
                    Text(
                      'Based on recorded gross expenses, including historical spending in archived accounts. Transfers, debt movements and balance adjustments are excluded. Refunds recorded as income are separate; no unrecorded or unlinked refunds are guessed. Loan-only entries have no spending to include.',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                ],
              );
            },
          ),
  );

  Widget _locked(BuildContext context) => ListView(
    padding: const EdgeInsets.all(18),
    children: [
      MoneyCard(
        featured: true,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(
              Icons.insights_rounded,
              color: Theme.of(context).colorScheme.primary,
              size: 34,
            ),
            const SizedBox(height: 12),
            Text(
              'See what changed in your spending',
              style: Theme.of(context).textTheme.headlineSmall,
            ),
            const SizedBox(height: 8),
            const Text(
              'Compare like-for-like periods, find repeat expenses, check budget pace and understand configured recurring costs. Calculated locally on your device.',
            ),
            const SizedBox(height: 16),
            FilledButton(
              onPressed: () =>
                  Navigator.of(context)
                      .push(FeatureRoute<void>(const ProScreen())),
              child: const Text('Explore Pro'),
            ),
            const SizedBox(height: 8),
            const Text(
              'Your existing charts and financial records stay available for free.',
            ),
          ],
        ),
      ),
    ],
  );

  Widget _section(
    BuildContext context,
    String title,
    String caption,
    List<Widget> rows,
  ) => MoneyCard(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(title, style: Theme.of(context).textTheme.titleLarge),
        const SizedBox(height: 5),
        Text(caption, style: Theme.of(context).textTheme.bodySmall),
        const SizedBox(height: 10),
        ...rows,
      ],
    ),
  );

  Widget _overview(BuildContext context, SpendingInsights data) {
    final delta = data.currentTotal - data.previousTotal;
    return _section(
      context,
      'Spending comparison',
      '${range(data.current)} vs ${range(data.previous)} (equal completed days)',
      [
        if (!data.comparable)
          Text(
            data.missing.isNotEmpty
                ? 'Missing exchange rates. Choose one currency for a complete comparison.'
                : 'Not enough recorded days in both periods for a reliable comparison.',
          )
        else ...[
          MoneyAmountText(
            money(delta.abs()),
            style: Theme.of(context).textTheme.headlineMedium,
          ),
          Text(
            delta == 0
                ? 'Recorded spending is unchanged'
                : delta > 0
                ? 'More recorded spending'
                : 'Less recorded spending',
          ),
          const SizedBox(height: 12),
          _valueRow('Recent period', money(data.currentTotal)),
          _valueRow('Earlier period', money(data.previousTotal)),
        ],
      ],
    );
  }

  Widget _valueRow(String label, String value) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 5),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(child: Text(label)),
        const SizedBox(width: 12),
        Expanded(
          child: MoneyAmountText(
            value,
            textAlign: TextAlign.end,
            style: const TextStyle(fontWeight: FontWeight.w700),
          ),
        ),
      ],
    ),
  );

  Widget _insightRow(
    String title,
    String subtitle,
    String amount, {
    VoidCallback? onTap,
  }) => Builder(
    builder: (context) {
      final text = Theme.of(context).textTheme;
      final colors = Theme.of(context).colorScheme;
      final value = MoneyAmountText(
        amount,
        style: text.titleMedium?.copyWith(fontWeight: FontWeight.w700),
      );
      final name = Text(
        title,
        style: text.titleSmall?.copyWith(fontWeight: FontWeight.w700),
      );
      final detail = Text(
        subtitle,
        style: text.bodySmall?.copyWith(color: colors.onSurfaceVariant),
      );
      return InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              LayoutBuilder(
                builder: (context, box) {
                  final compact =
                      box.maxWidth < 250 ||
                      MediaQuery.textScalerOf(context).scale(16) > 21;
                  if (compact)
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(child: name),
                            if (onTap != null)
                              const Icon(Icons.chevron_right_rounded, size: 20),
                          ],
                        ),
                        const SizedBox(height: 4),
                        value,
                      ],
                    );
                  return Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(child: name),
                      const SizedBox(width: 12),
                      Flexible(
                        child: Align(
                          alignment: AlignmentDirectional.centerEnd,
                          child: value,
                        ),
                      ),
                      if (onTap != null) ...[
                        const SizedBox(width: 4),
                        const Icon(Icons.chevron_right_rounded, size: 20),
                      ],
                    ],
                  );
                },
              ),
              const SizedBox(height: 4),
              detail,
            ],
          ),
        ),
      );
    },
  );

  Widget _trends(BuildContext context, SpendingInsights data) => _section(
    context,
    'Category changes',
    'Largest changes in recorded spending.',
    [
      if (data.trends.isEmpty)
        Text(
          data.comparable
              ? 'No substantial category changes in the recorded periods.'
              : 'More complete records are needed to compare categories.',
        )
      else
        for (final trend in data.trends)
          _insightRow(
            trend.name,
            '${money(trend.current)} vs ${money(trend.previous)}'
                '${trend.previous > 0 && trend.current > 0 ? ' recorded' : ''}',
            '${trend.current >= trend.previous ? '+' : '-'}${money((trend.current - trend.previous).abs())}',
            onTap: () => _openEntries(
              trend.name,
              trend.count > 0 ? data.current : data.previous,
              parentId: trend.id,
            ),
          ),
    ],
  );

  Widget _repeat(BuildContext context, SpendingInsights data) => _section(
    context,
    'Repeat expenses',
    'Same name and category on 3 or more distinct days; not assumed to be subscriptions.',
    [
      if (data.repeats.isEmpty)
        const Text(
          'No repeated named expenses found in the recent comparison window.',
        )
      else
        for (final repeat in data.repeats)
          _insightRow(
            repeat.title,
            '${repeat.count} payments on ${repeat.days} days',
            money(repeat.amount),
            onTap: () => _openEntries(
              repeat.title,
              data.current,
              categoryId: repeat.categoryId,
              label: repeat.label,
            ),
          ),
    ],
  );

  Widget _budget(BuildContext context, SpendingInsights data) => _section(
    context,
    'Budget pace',
    'Current month through now - ${scope.code} budgets.',
    [
      if (data.budgets.isEmpty)
        const Text('No spending against a configured budget yet.')
      else
        for (final b in data.budgets)
          _insightRow(
            b.name,
            b.line.isOver
                ? 'Limit reached; review upcoming costs.'
                : '${money(b.line.left ~/ b.daysRemaining, inScope: SingleCurrency(scope.code, scope.digits))}/day for ${b.daysRemaining} days, including today${b.ahead ? ' - ahead of even pace' : ''}',
            '${money(b.line.left.abs(), inScope: SingleCurrency(scope.code, scope.digits))} ${b.line.isOver ? 'over' : 'left'}',
            onTap: widget.budgetStore == null
                ? null
                : () => Navigator.of(context).push(
                    FeatureRoute<void>(
                      BudgetSummaryScreen(
                        accountStore: widget.accountStore,
                        categoryStore: widget.categoryStore,
                        transactionStore: widget.transactionStore,
                        budgetStore: widget.budgetStore!,
                        month: _now,
                        currency: scope.code,
                        digits: scope.digits,
                        budgetId: b.line.categoryIds.isEmpty ? null : b.line.id,
                      ),
                    ),
                  ),
          ),
    ],
  );

  Widget _recurring(BuildContext context, SpendingInsights data) => _section(
    context,
    'Confirmed recurring costs',
    'Configured outgoing bills linked to active accounts, averaged per month.',
    [
      if (data.recurringMissing.isNotEmpty)
        const Text(
          'Some bills have unavailable currency rates; the total is incomplete.',
        )
      else if (data.recurring.isNotEmpty)
        MoneyAmountText(
          money(data.recurringMonthly),
          style: Theme.of(context).textTheme.headlineSmall,
        ),
      if (data.recurring.isEmpty)
        const Text(
          'No confirmed active outgoing recurring bills in this currency.',
        )
      else
        for (final cost in data.recurring)
          _insightRow(
            cost.payment.name,
            '${formatAccountMoney(cost.payment.amountMinor, currency: cost.payment.currency, digits: cost.payment.digits)}/${cost.payment.cycle.per}',
            '${money(cost.monthly)}/month avg.',
            onTap: widget.recurringStore == null
                ? null
                : () => Navigator.of(context).push(
                    FeatureRoute<void>(
                      RecurringPaymentDetailScreen(
                        store: widget.recurringStore!,
                        id: cost.payment.id,
                      ),
                    ),
                  ),
          ),
    ],
  );

  void _openEntries(
    String title,
    InsightWindow window, {
    int? parentId,
    int? categoryId,
    String? label,
  }) {
    Navigator.of(context).push(
      FeatureRoute<void>(
        _InsightEntries(
          title: title,
          window: window,
          scope: scope,
          repository: repository,
          parentId: parentId,
          categoryId: categoryId,
          label: label,
          accounts: widget.accountStore,
          categories: widget.categoryStore,
          transactions: widget.transactionStore,
        ),
      ),
    );
  }
}

class _InsightEntries extends StatefulWidget {
  const _InsightEntries({
    required this.title,
    required this.window,
    required this.scope,
    required this.repository,
    required this.accounts,
    required this.categories,
    required this.transactions,
    this.parentId,
    this.categoryId,
    this.label,
  });
  final String title;
  final InsightWindow window;
  final CurrencyScope scope;
  final SpendingInsightsRepository repository;
  final AccountStore accounts;
  final CategoryStore categories;
  final TransactionStore transactions;
  final int? parentId, categoryId;
  final String? label;
  @override
  State<_InsightEntries> createState() => _InsightEntriesState();
}

class _InsightEntriesState extends State<_InsightEntries> {
  late Future<List<MoneyTransaction>> _entries = _load();
  Future<List<MoneyTransaction>> _load() => widget.repository.entries(
    widget.scope,
    widget.window,
    parentId: widget.parentId,
    categoryId: widget.categoryId,
    label: widget.label,
  );

  @override
  Widget build(BuildContext context) => FeaturePage(
    title: widget.title,
    child: FutureBuilder<List<MoneyTransaction>>(
      future: _entries,
      builder: (context, snapshot) {
        final rows = snapshot.data;
        return ListView.builder(
          padding: const EdgeInsets.all(18),
          itemCount: 1 + (rows?.length ?? 0),
          itemBuilder: (context, index) {
            if (index == 0)
              return Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Text(
                  '${_SpendingInsightsScreenState.range(widget.window)}'
                  '${snapshot.hasError
                      ? ' - could not load entries'
                      : rows == null
                      ? ' - loading'
                      : rows.isEmpty
                      ? ' - no matching entries'
                      : ' - ${rows.length} entries'}',
                ),
              );
            final t = rows![index - 1];
            final account = widget.accounts.byId(t.accountId);
            final category = widget.categories.categories
                .where((c) => c.id == t.categoryId)
                .firstOrNull;
            final parent = widget.categories.categories
                .where((c) => c.id == category?.parentId)
                .firstOrNull;
            return MoneyCard(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              child: TransactionListRow(
                transaction: t,
                account: account,
                toAccount: null,
                category: category,
                parentCategory: parent,
                formattedAmount: formatAccountMoney(
                  t.amountMinor,
                  currency: account?.currency ?? widget.scope.code,
                  digits: account?.digits ?? widget.scope.digits,
                ),
                showDate: true,
                onTap: () async {
                  await showViewTransactionSheet(
                    context,
                    transaction: t,
                    accountStore: widget.accounts,
                    categoryStore: widget.categories,
                    transactionStore: widget.transactions,
                  );
                  if (mounted)
                    setState(() {
                      _entries = _load();
                    });
                },
              ),
            );
          },
        );
      },
    ),
  );
}
