import 'dart:async';
import 'dart:math' as math;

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
import '../../components/app_icon.dart';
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
  bool _showAllBills = false, _explain = false;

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
                    if (data.trends.length > 1) ...[
                      const SizedBox(height: 10),
                      _otherChanges(context, data),
                    ],
                    if (data.repeats.isNotEmpty) ...[
                      const SizedBox(height: 10),
                      _repeat(context, data),
                    ],
                    if (data.budgets.isNotEmpty) ...[
                      const SizedBox(height: 10),
                      _budget(context, data),
                    ],
                    if (data.recurring.isNotEmpty ||
                        data.recurringMissing.isNotEmpty) ...[
                      const SizedBox(height: 10),
                      _recurring(context, data),
                    ],
                    if (scope case CombinedCurrency combined)
                      if (combined.rateDate == null ||
                          CurrencyNotice.isStale(combined.rateDate)) ...[
                        const SizedBox(height: 8),
                        Text(
                          combined.rateDate == null
                              ? 'Exchange rates are not downloaded yet.'
                              : 'Currency estimates use rates from ${DateFormat.yMMMd().format(combined.rateDate!)}.',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ],
                    _calculationInfo(context),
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
              'See what you spend more or less on, where small payments add up, and how much is left in your budgets. Everything is calculated on your device.',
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

  // Compact, factual month labels; include the year when crossing years.
  String _period(InsightWindow window, {bool year = false}) {
    final end = DateTime(window.end.year, window.end.month, window.end.day - 1);
    return '${DateFormat.MMMd().format(window.start)}–${end.day}${year ? ', ${end.year}' : ''}';
  }

  String _signedMoney(int value) {
    final s = scope;
    final prefix = s is CombinedCurrency ? '≈ ' : '';
    return '$prefix${value > 0 ? '+' : ''}${formatAccountMoney(value, currency: s.code, digits: s.digits)}';
  }

  CategoryTrend? _lead(SpendingInsights data) {
    if (data.trends.isEmpty) return null;
    final delta = data.currentTotal - data.previousTotal;
    return data.trends
            .where(
              (t) => delta == 0 || (t.current - t.previous).sign == delta.sign,
            )
            .firstOrNull ??
        data.trends.first;
  }

  Widget _overview(BuildContext context, SpendingInsights data) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final delta = data.currentTotal - data.previousTotal;
    final lead = _lead(data);
    final includeYear =
        data.current.start.year != data.previous.start.year ||
        data.current.start.year != _now.year;
    return MoneyCard(
      featured: true,
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (!data.comparable) ...[
            Row(
              children: [
                Icon(Icons.insights_rounded, size: 21, color: colors.primary),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    data.missing.isNotEmpty
                        ? 'Cannot compare these currencies yet'
                        : 'More history needed',
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              data.missing.isNotEmpty
                  ? 'Some expenses are missing exchange rates (${data.missing.join(', ')}). Choose one currency to compare the amounts you recorded.'
                  : 'Record expenses on more days in both months to see what changed.',
              style: theme.textTheme.bodyMedium,
            ),
            if (data.missing.isNotEmpty && _singles.length > 1)
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: TextButton(
                  onPressed: _pickCurrency,
                  child: const Text('Choose currency'),
                ),
              ),
          ] else ...[
            Text(
              'You spent',
              style: theme.textTheme.bodyMedium?.copyWith(
                color: colors.onSurfaceVariant,
              ),
            ),
            if (delta == 0)
              Text(
                'The same',
                style: theme.textTheme.headlineSmall?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              )
            else
              Wrap(
                spacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  MoneyAmountText(
                    money(delta.abs()),
                    style: theme.textTheme.headlineMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  Text(
                    delta > 0 ? 'more' : 'less',
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            const SizedBox(height: 3),
            Text(
              'Compared with recorded expenses for the same days in ${DateFormat.MMM().format(data.previous.start)}.',
              style: theme.textTheme.bodySmall,
            ),
            const SizedBox(height: 14),
            _periodBar(
              context,
              _period(data.current, year: includeYear),
              data.currentTotal,
              math.max(data.currentTotal, data.previousTotal),
              colors.primary,
              onTap: () => _openEntries('Spending', data.current),
            ),
            const SizedBox(height: 7),
            _periodBar(
              context,
              _period(data.previous, year: includeYear),
              data.previousTotal,
              math.max(data.currentTotal, data.previousTotal),
              colors.onSurfaceVariant.withValues(alpha: .6),
              onTap: () => _openEntries('Spending', data.previous),
            ),
            if (lead != null) ...[
              const SizedBox(height: 12),
              Divider(
                height: 1,
                color: colors.outlineVariant.withValues(alpha: .38),
              ),
              const SizedBox(height: 8),
              Text(
                delta > 0 && lead.current > lead.previous
                    ? 'Biggest increase'
                    : delta < 0 && lead.current < lead.previous
                    ? 'Biggest decrease'
                    : 'Biggest change',
                style: theme.textTheme.bodySmall,
              ),
              _trendRow(context, data, lead),
            ],
          ],
        ],
      ),
    );
  }

  Widget _periodBar(
    BuildContext context,
    String period,
    int value,
    int maximum,
    Color tint, {
    required VoidCallback onTap,
  }) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Column(
          children: [
            Row(
              children: [
                Expanded(child: Text(period, style: theme.textTheme.bodySmall)),
                const SizedBox(width: 8),
                Flexible(
                  child: Align(
                    alignment: AlignmentDirectional.centerEnd,
                    child: MoneyAmountText(
                      money(value),
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                      textAlign: TextAlign.end,
                    ),
                  ),
                ),
                const SizedBox(width: 4),
                Icon(
                  Icons.chevron_right_rounded,
                  size: 16,
                  color: colors.onSurfaceVariant,
                ),
              ],
            ),
            const SizedBox(height: 5),
            ClipRRect(
              borderRadius: BorderRadius.circular(5),
              child: LinearProgressIndicator(
                value: maximum <= 0 ? 0 : (value / maximum).clamp(0.0, 1.0),
                minHeight: 5,
                backgroundColor: colors.onSurface.withValues(alpha: .07),
                valueColor: AlwaysStoppedAnimation(tint),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _section(
    BuildContext context,
    String title,
    List<Widget> rows, {
    String? subtitle,
    String? total,
  }) {
    final theme = Theme.of(context);
    return MoneyCard(
      padding: const EdgeInsets.fromLTRB(16, 13, 16, 9),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Text(
                  title,
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              if (total != null) ...[
                const SizedBox(width: 10),
                Flexible(
                  child: Align(
                    alignment: AlignmentDirectional.centerEnd,
                    child: MoneyAmountText(
                      total,
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                      textAlign: TextAlign.end,
                    ),
                  ),
                ),
              ],
            ],
          ),
          if (subtitle != null) ...[
            const SizedBox(height: 3),
            Text(subtitle, style: theme.textTheme.bodySmall),
          ],
          const SizedBox(height: 6),
          ...rows,
        ],
      ),
    );
  }

  Widget _iconFor(int id, IconData fallback) {
    final category = widget.categoryStore.categories
        .where((c) => c.id == id)
        .firstOrNull;
    return category?.icon != null
        ? AppIcon(category!.icon, size: 30)
        : Icon(fallback, size: 24);
  }

  Widget _insightRow(
    BuildContext context,
    String title,
    String subtitle,
    String amount, {
    required Widget icon,
    VoidCallback? onTap,
    String? valueCaption,
    Color? amountColor,
  }) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    // Keep amounts aligned to the right, with a separate muted secondary line.
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            SizedBox(width: 30, height: 30, child: Center(child: icon)),
            const SizedBox(width: 9),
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
                  Text(subtitle, style: theme.textTheme.bodySmall),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Flexible(
              flex: 0,
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxWidth: MediaQuery.sizeOf(context).width < 400 ? 88 : 150,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerRight,
                      child: MoneyAmountText(
                        amount,
                        style: theme.textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w700,
                          color: amountColor,
                        ),
                      ),
                    ),
                    if (valueCaption != null)
                      Text(
                        valueCaption,
                        textAlign: TextAlign.end,
                        style: theme.textTheme.bodySmall,
                      ),
                  ],
                ),
              ),
            ),
            if (onTap != null) ...[
              const SizedBox(width: 3),
              Icon(
                Icons.chevron_right_rounded,
                size: 17,
                color: colors.onSurfaceVariant,
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _trendRow(
    BuildContext context,
    SpendingInsights data,
    CategoryTrend trend,
  ) {
    final delta = trend.current - trend.previous;
    return _insightRow(
      context,
      trend.name,
      '${money(trend.previous)} → ${money(trend.current)}',
      _signedMoney(delta),
      icon: _iconFor(trend.id, Icons.category_outlined),
      onTap: () => _openEntries(
        trend.name,
        trend.count > 0 ? data.current : data.previous,
        parentId: trend.id,
      ),
    );
  }

  Widget _otherChanges(BuildContext context, SpendingInsights data) =>
      _section(context, 'Other changes', [
        for (final trend in data.trends)
          if (trend.id != _lead(data)?.id) _trendRow(context, data, trend),
      ]);

  Widget _repeat(BuildContext context, SpendingInsights data) => _section(
    context,
    'Frequent spends',
    [
      for (final repeat in data.repeats)
        _insightRow(
          context,
          repeat.title,
          '${repeat.count} payments · ${repeat.days} days',
          money(repeat.amount),
          icon: _iconFor(repeat.categoryId, Icons.receipt_long_outlined),
          onTap: () => _openEntries(
            repeat.title,
            data.current,
            categoryId: repeat.categoryId,
            label: repeat.label,
          ),
        ),
    ],
    subtitle:
        '${_period(data.current)} · ${data.repeats.length > 1 ? 'total of shown payments' : 'repeat payments'}',
    total: data.repeats.length > 1
        ? money(data.repeats.fold(0, (sum, row) => sum + row.amount))
        : null,
  );

  Widget _budget(BuildContext context, SpendingInsights data) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    String local(int value) =>
        money(value, inScope: SingleCurrency(scope.code, scope.digits));
    return _section(
      context,
      'Budgets',
      [
        for (final b in data.budgets) ...[
          _insightRow(
            context,
            b.name,
            b.line.isOver
                ? 'Over the budget'
                : b.line.left == 0
                ? 'Limit reached'
                : '${local(b.line.left ~/ b.daysRemaining)}/day left',
            local(b.line.left.abs()),
            icon: const Icon(Icons.pie_chart_outline_rounded, size: 24),
            valueCaption: b.line.isOver ? 'over' : 'left',
            amountColor: b.line.isOver ? colors.error : null,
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
          ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: LinearProgressIndicator(
              value: b.line.fraction.clamp(0.0, 1.0),
              minHeight: 5,
              backgroundColor: colors.onSurface.withValues(alpha: .07),
              valueColor: AlwaysStoppedAnimation(
                b.line.isOver ? colors.error : colors.primary,
              ),
            ),
          ),
          if (b.ahead && !b.line.isOver && b.line.left > 0)
            Padding(
              padding: const EdgeInsets.only(top: 4, bottom: 3),
              child: Text(
                'Spending faster than an even monthly pace.',
                style: theme.textTheme.bodySmall,
              ),
            ),
          const SizedBox(height: 4),
        ],
      ],
      subtitle:
          '${DateFormat.MMMM().format(_now)} · ${data.budgets.first.daysRemaining} days left including today${scope is CombinedCurrency ? ' · ${scope.code}' : ''}',
    );
  }

  Widget _recurring(BuildContext context, SpendingInsights data) {
    final theme = Theme.of(context);
    return _section(
      context,
      'Regular bills',
      [
        if (data.recurringMissing.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 4, bottom: 6),
            child: Text(
              'Some bills could not be converted, so a total is unavailable.',
              style: theme.textTheme.bodySmall,
            ),
          ),
        for (final cost in data.recurring.take(
          _showAllBills ? data.recurring.length : 3,
        ))
          _insightRow(
            context,
            cost.payment.name,
            cost.payment.cycle == BillingCycle.monthly &&
                    cost.payment.currency == scope.code
                ? 'Monthly'
                : '${formatAccountMoney(cost.payment.amountMinor, currency: cost.payment.currency, digits: cost.payment.digits)} per ${cost.payment.cycle.per}',
            money(cost.monthly),
            icon: cost.payment.icon == null
                ? const Icon(Icons.event_repeat_rounded, size: 23)
                : AppIcon(cost.payment.icon, size: 30),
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
        if (data.recurring.length > 3)
          TextButton(
            onPressed: () => setState(() => _showAllBills = !_showAllBills),
            child: Text(
              _showAllBills
                  ? 'Show less'
                  : 'Show all ${data.recurring.length} bills',
            ),
          ),
      ],
      subtitle: 'Monthly average · active bills',
      total: data.recurringMissing.isEmpty && data.recurring.isNotEmpty
          ? money(data.recurringMonthly)
          : null,
    );
  }

  Widget _calculationInfo(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Align(
        alignment: AlignmentDirectional.center,
        child: TextButton.icon(
          onPressed: () => setState(() => _explain = !_explain),
          icon: const Icon(Icons.info_outline_rounded, size: 16),
          label: Text(_explain ? 'Hide details' : 'About these numbers'),
        ),
      ),
      if (_explain)
        Padding(
          padding: const EdgeInsets.only(bottom: 12, left: 6, right: 6),
          child: Text(
            'Only expenses you recorded are compared, over equal completed days. Today is excluded from the comparison. Transfers, debt movements and balance adjustments are not spending. Refunds recorded as income are separate. Loan entries that do not count as spending are excluded. Frequent spends include named expenses recorded on at least three different days; up to four groups are shown.',
            style: Theme.of(context).textTheme.bodySmall,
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
