import 'dart:async';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../../data/repositories/cash_flow_forecast_repository.dart';
import '../../../domain/account.dart';
import '../../../domain/currency_scope.dart';
import '../../../state/account_store.dart';
import '../../../state/category_store.dart';
import '../../../state/loan_store.dart';
import '../../../state/main_currency_controller.dart';
import '../../../state/pro_controller.dart';
import '../../../state/recurring_payment_store.dart';
import '../../../state/transaction_store.dart';
import '../../components/app_toggle.dart';
import '../../components/charts/charts.dart';
import '../../components/choice_list_sheet.dart';
import '../../components/common.dart';
import '../../components/currency_notice.dart';
import '../../components/feature_page.dart';
import '../../components/money_amount_text.dart';
import '../../components/segmented_pill.dart';
import '../../transactions/transaction_sheet.dart';
import '../loans/loan_detail_screen.dart';
import '../pro/pro_screen.dart';
import '../recurring/recurring_payment_detail_screen.dart';

class CashFlowForecastScreen extends StatefulWidget {
  const CashFlowForecastScreen({
    super.key,
    required this.accounts,
    required this.categories,
    required this.transactions,
    this.loans,
    this.recurring,
    this.initialScope,
    this.now,
  });
  final AccountStore accounts;
  final CategoryStore categories;
  final TransactionStore transactions;
  final LoanStore? loans;
  final RecurringPaymentStore? recurring;
  final CurrencyScope? initialScope;
  final DateTime? now;

  @override
  State<CashFlowForecastScreen> createState() => _CashFlowForecastScreenState();
}

class _CashFlowForecastScreenState extends State<CashFlowForecastScreen> {
  final _pro = ProController.instance;
  late final repository = CashFlowForecastRepository(
    widget.transactions.repository.database,
  );
  late final changes = Listenable.merge([
    _pro,
    widget.accounts,
    widget.categories,
    widget.transactions,
    ?widget.loans,
    ?widget.recurring,
  ]);
  CurrencyScope? _scope;
  Future<CashFlowForecast>? _data;
  Timer? _refresh;
  String? _revision;
  int _days = 30;
  bool _estimate = true;
  bool _allMovements = false;

  List<SingleCurrency> get singles => widget.accounts.accounts
      .where(CashFlowForecastRepository.spendable)
      .map((a) => SingleCurrency(a.currency, a.digits))
      .toSet()
      .toList();
  CurrencyScope get scope {
    final main = MainCurrencyScope.maybeOf(context);
    final chosen = _scope ?? widget.initialScope;
    if (chosen is CombinedCurrency) return main?.combined ?? chosen;
    if (chosen != null) return chosen;
    if (singles.length == 1) return singles.single;
    return main?.combined ??
        singles.firstOrNull ??
        const SingleCurrency('INR', 2);
  }

  String _key(CurrencyScope value) =>
      '${value.runtimeType}:${value.code}:${value.digits}:'
      '${value is CombinedCurrency ? value.rateDate : null}:${value is CombinedCurrency ? value.rates : null}:$_days';

  @override
  void initState() {
    super.initState();
    changes.addListener(_changed);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final value = scope;
    if (_pro.featuresUnlocked && (_data == null || _revision != _key(value)))
      _load(value);
  }

  void _load(CurrencyScope value) {
    _revision = _key(value);
    _data = repository.load(value, _days, now: widget.now);
  }

  void _changed() {
    _refresh?.cancel();
    if (!_pro.featuresUnlocked) {
      if (mounted) setState(() => _data = null);
      return;
    }
    _refresh = Timer(const Duration(milliseconds: 150), () {
      if (mounted) setState(() => _load(scope));
    });
  }

  @override
  void dispose() {
    _refresh?.cancel();
    changes.removeListener(_changed);
    super.dispose();
  }

  Future<void> _pickCurrency() async {
    final combined = MainCurrencyScope.maybeOf(context)?.combined;
    final picked = await showChoiceListSheet<CurrencyScope>(
      context,
      title: 'Cash accounts',
      selected: scope,
      items: [
        if (combined != null && singles.length > 1)
          ChoiceItem(
            value: combined,
            icon: const Icon(Icons.account_balance_wallet_outlined),
            label: 'All cash accounts - ${combined.code}',
          ),
        for (final s in singles)
          ChoiceItem(
            value: s,
            icon: const Icon(Icons.account_balance_wallet_outlined),
            label: '${s.code} cash accounts',
          ),
      ],
    );
    if (picked != null && mounted)
      setState(() {
        _scope = picked;
        _load(picked);
      });
  }

  String money(int minor, CurrencyScope s) =>
      '${s is CombinedCurrency ? '\u2248 ' : ''}${formatAccountMoney(minor, currency: s.code, digits: s.digits)}';
  String date(DateTime value) => DateFormat.MMMd().format(value);
  @override
  Widget build(BuildContext context) => FeaturePage(
    title: 'Cash-flow forecast',
    child: !_pro.featuresUnlocked
        ? _locked(context)
        : FutureBuilder<CashFlowForecast>(
            future: _data,
            builder: (context, snapshot) {
              final d = snapshot.connectionState == ConnectionState.done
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
                  SegmentedPill<int>(
                    segments: const [
                      PillSegment(30, '30 days'),
                      PillSegment(60, '60 days'),
                      PillSegment(90, '90 days'),
                    ],
                    value: _days,
                    onChanged: (value) => setState(() {
                      _days = value;
                      _allMovements = false;
                      _load(scope);
                    }),
                  ),
                  const SizedBox(height: 12),
                  if (singles.length > 1)
                    Align(
                      alignment: AlignmentDirectional.centerEnd,
                      child: TextButton.icon(
                        onPressed: _pickCurrency,
                        icon: const Icon(Icons.account_balance_wallet_outlined),
                        label: Text(
                          scope is CombinedCurrency
                              ? 'All cash accounts - ${scope.code}'
                              : '${scope.code} cash accounts',
                        ),
                      ),
                    ),
                  if (snapshot.hasError)
                    MoneyCard(
                      child: Column(
                        children: [
                          const Text('Could not calculate your forecast.'),
                          TextButton(
                            onPressed: _changed,
                            child: const Text('Try again'),
                          ),
                        ],
                      ),
                    )
                  else if (d == null)
                    const Padding(
                      padding: EdgeInsets.all(28),
                      child: Center(child: CircularProgressIndicator()),
                    )
                  else ...[
                    CurrencyNotice(
                      scope: d.scope,
                      missing: d.missingCurrencies,
                    ),
                    if (d.accountCount == 0)
                      const MoneyCard(
                        child: Text(
                          'No active cash or bank accounts in this currency.',
                        ),
                      )
                    else if (!d.available)
                      const MoneyCard(
                        child: Text(
                          'A complete forecast needs the missing exchange rates. Choose a single currency to see its cash projection.',
                        ),
                      )
                    else ...[
                      _projection(context, d),
                      const SizedBox(height: 12),
                      _estimateCard(context, d),
                      const SizedBox(height: 12),
                      _upcoming(context, d),
                      const SizedBox(height: 12),
                      _assumptions(context, d),
                    ],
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
              Icons.show_chart_rounded,
              color: Theme.of(context).colorScheme.primary,
              size: 34,
            ),
            const SizedBox(height: 12),
            Text(
              'Plan the next few weeks',
              style: Theme.of(context).textTheme.headlineSmall,
            ),
            const SizedBox(height: 8),
            const Text(
              'See how confirmed bills, incoming payments and historical spending could affect your available cash over 30, 60 or 90 days. Calculated locally.',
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
              'Your balances, transactions and existing charts stay available for free.',
            ),
          ],
        ),
      ),
    ],
  );

  Widget _value(String label, String amount, TextStyle? style) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Expanded(child: Text(label)),
      const SizedBox(width: 12),
      Expanded(
        child: MoneyAmountText(amount, textAlign: TextAlign.end, style: style),
      ),
    ],
  );

  Widget _projection(BuildContext context, CashFlowForecast d) {
    final theme = Theme.of(context), colors = theme.colorScheme;
    final estimated = _estimate && d.estimatedWeekly != null;
    final low = d.lowest(estimated), finalPoint = d.points.last;
    final bottom = estimated ? low.estimated! : low.known;
    final finish = estimated ? finalPoint.estimated! : finalPoint.known;
    final labels = [
      for (final (i, p) in d.points.indexed) i == 0 ? 'Now' : date(p.date),
    ];
    return MoneyCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Projected cash', style: theme.textTheme.titleLarge),
          const SizedBox(height: 4),
          Text(
            '${date(d.today)} - ${DateFormat.yMMMd().format(finalPoint.date)}  •  ${d.accountCount} cash/bank account${d.accountCount == 1 ? '' : 's'}',
            style: theme.textTheme.bodySmall,
          ),
          const SizedBox(height: 14),
          Text('Available cash today', style: theme.textTheme.bodySmall),
          MoneyAmountText(
            money(d.opening, d.scope),
            style: theme.textTheme.headlineMedium?.copyWith(
              fontWeight: FontWeight.w800,
            ),
          ),
          if (d.futureRecordedCount > 0)
            Text(
              'Today excludes future-dated entries; they return on their dates.',
              style: theme.textTheme.bodySmall,
            ),
          const SizedBox(height: 8),
          _value(
            'Lowest on ${date(low.date)}',
            money(bottom, d.scope),
            theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w700,
              color: bottom < 0 ? colors.error : null,
            ),
          ),
          const SizedBox(height: 14),
          LineChart(
            labels: labels,
            height: 130,
            formatValue: (v) => money(v.round(), d.scope),
            series: [
              ChartSeries(
                label: 'Recorded + scheduled',
                values: [for (final p in d.points) p.known],
                color: colors.primary,
              ),
              if (estimated)
                ChartSeries(
                  label: 'With estimated spending',
                  values: [for (final p in d.points) p.estimated!],
                  color: colors.tertiary,
                  dashed: true,
                ),
            ],
            referenceLines: [
              if (bottom < 0)
                ChartReferenceLine(
                  value: 0,
                  color: colors.error,
                  label: 'Zero',
                ),
            ],
            showEndMarkers: false,
          ),
          const SizedBox(height: 14),
          if (d.estimatedWeekly != null) ...[
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Include estimates',
                    style: theme.textTheme.bodySmall,
                  ),
                ),
                AppToggle(
                  value: _estimate,
                  onChanged: (v) => setState(() => _estimate = v),
                ),
              ],
            ),
            const SizedBox(height: 12),
          ],
          _value(
            'Recorded/planned in',
            money(d.knownIn, d.scope),
            theme.textTheme.titleSmall,
          ),
          const SizedBox(height: 8),
          _value(
            'Recorded/planned out',
            money(d.knownOut, d.scope),
            theme.textTheme.titleSmall,
          ),
          if (estimated) ...[
            const SizedBox(height: 8),
            _value(
              'Estimated spending',
              money(d.estimatedOut, d.scope),
              theme.textTheme.titleSmall,
            ),
          ],
          const Divider(height: 24),
          _value(
            'Projected on ${date(finalPoint.date)}',
            money(finish, d.scope),
            theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 8),
          if (bottom < 0) ...[
            const SizedBox(height: 8),
            Text(
              'Cash may fall below zero in this scenario. Review scheduled costs or available funds.',
              style: theme.textTheme.bodySmall?.copyWith(color: colors.error),
            ),
          ],
          const SizedBox(height: 8),
          Text(
            'Daily closing balance; not an intraday or guaranteed prediction.',
            style: theme.textTheme.bodySmall,
          ),
        ],
      ),
    );
  }

  Widget _estimateCard(BuildContext context, CashFlowForecast d) => MoneyCard(
    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (d.estimatedWeekly == null)
          AppToggleTile(
            title: const Text('Estimate everyday spending'),
            subtitle: const Text('Not enough reliable history'),
            value: false,
            onChanged: null,
          )
        else
          Text(
            '${money(d.estimatedWeekly!, d.scope)} per week estimate',
            style: Theme.of(context).textTheme.titleMedium,
          ),
        if (d.estimatedWeekly == null)
          Text(
            d.estimateMissing.isNotEmpty
                ? 'History has missing rates for ${d.estimateMissing.join(', ')}. Showing recorded and scheduled movements only.'
                : '${d.historyWeeks} of 6 recent weeks have adequate records. At least 4, including the latest week, are needed.',
            style: Theme.of(context).textTheme.bodySmall,
          )
        else
          Text(
            'Median of ${d.historyWeeks} adequately recorded weeks out of the last 6. Starts tomorrow; fixed recurring and loan expenses are excluded.',
            style: Theme.of(context).textTheme.bodySmall,
          ),
      ],
    ),
  );

  Widget _upcoming(BuildContext context, CashFlowForecast d) {
    final theme = Theme.of(context);
    final list = _allMovements ? d.movements : d.movements.take(6).toList();
    return MoneyCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Upcoming cash movements', style: theme.textTheme.titleLarge),
          const SizedBox(height: 4),
          Text(
            'Recorded future entries and configured schedules only.',
            style: theme.textTheme.bodySmall,
          ),
          const SizedBox(height: 8),
          if (list.isEmpty)
            const Text(
              'No recorded or scheduled cash movements in this period.',
            )
          else
            for (final m in list)
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(m.title),
                subtitle: Text(
                  '${date(m.date)} • ${m.account} • ${m.overdue ? 'Overdue - assumed today' : switch (m.kind) {
                          CashFlowKind.recorded => 'Already recorded',
                          CashFlowKind.recurring => 'Recurring',
                          CashFlowKind.loan => 'Loan schedule',
                        }}',
                ),
                trailing: MoneyAmountText(
                  money(m.amount, d.scope),
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                onTap: () => _openMovement(m),
              ),
          if (d.movements.length > 6)
            TextButton(
              onPressed: () => setState(() => _allMovements = !_allMovements),
              child: Text(
                _allMovements
                    ? 'Show fewer'
                    : 'See all ${d.movements.length} movements',
              ),
            ),
        ],
      ),
    );
  }

  Widget _assumptions(BuildContext context, CashFlowForecast d) => MoneyCard(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'What this includes',
          style: Theme.of(context).textTheme.titleMedium,
        ),
        const SizedBox(height: 8),
        const Text(
          'Active cash and bank accounts only. Credit lines, investments, archived accounts and unplanned debt repayments are not included. Transfers within the selected scope cancel out in the same currency. No salary dates are guessed.',
        ),
        if (d.skippedLoans > 0) ...[
          const SizedBox(height: 8),
          Text(
            '${d.skippedLoans} loans excluded: no eligible repayment account, loan-only recording or unsupported schedule.',
          ),
        ],
        if (d.skippedRecurring > 0) ...[
          const SizedBox(height: 8),
          Text(
            '${d.skippedRecurring} recurring plans excluded because their linked account is unavailable or not cash.',
          ),
        ],
        if (d.linkedDuplicates > 0) ...[
          const SizedBox(height: 8),
          Text(
            '${d.linkedDuplicates} recurring plans share a recorded EMI with a loan; projected once as loan payments.',
          ),
        ],
        if (d.exactMatches > 0) ...[
          const SizedBox(height: 8),
          Text(
            '${d.exactMatches} exact same-day account, category, name and amount matches counted once as recorded entries.',
          ),
        ],
        if (d.overdueIncomingSkipped > 0) ...[
          const SizedBox(height: 8),
          Text(
            '${d.overdueIncomingSkipped} overdue incoming payments excluded until actually received.',
          ),
        ],
        if (d.overdueCount > 0) ...[
          const SizedBox(height: 8),
          const Text(
            'Overdue amounts shown as due today. Only one overdue renewal per recurring plan; earlier missed renewals are not guessed.',
          ),
        ],
        const SizedBox(height: 8),
        const Text(
          'Repayment schedules and the optional historical estimate are approximate. Unlinked bills may overlap other entries. Review your actual obligations; no changes are saved.',
        ),
      ],
    ),
  );

  Future<void> _openMovement(ForecastMovement m) async {
    switch (m.kind) {
      case CashFlowKind.recurring:
        if (widget.recurring != null)
          await Navigator.of(context).push(
            FeatureRoute<void>(
              RecurringPaymentDetailScreen(
                store: widget.recurring!,
                id: m.sourceId,
              ),
            ),
          );
        break;
      case CashFlowKind.loan:
        if (widget.loans != null)
          await Navigator.of(context).push(
            FeatureRoute<void>(
              LoanDetailScreen(store: widget.loans!, id: m.sourceId),
            ),
          );
        break;
      case CashFlowKind.recorded:
        final rows = await widget.transactions.repository.load(id: m.sourceId);
        if (mounted && rows.isNotEmpty)
          await showViewTransactionSheet(
            context,
            transaction: rows.first,
            accountStore: widget.accounts,
            categoryStore: widget.categories,
            transactionStore: widget.transactions,
          );
        break;
    }
    if (mounted) setState(() => _load(scope));
  }
}
