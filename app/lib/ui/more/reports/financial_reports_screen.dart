import 'dart:async';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../../data/financial_report_pdf.dart';
import '../../../data/people_platform.dart';
import '../../../data/repositories/financial_report_repository.dart';
import '../../../domain/currency_scope.dart';
import '../../../state/account_store.dart';
import '../../../state/main_currency_controller.dart';
import '../../../state/pro_controller.dart';
import '../../../state/transaction_store.dart';
import '../../components/action_buttons.dart';
import '../../components/app_form_controls.dart';
import '../../components/glass_button.dart';
import '../../components/app_toast.dart';
import '../../components/app_toggle.dart';
import '../../components/choice_list_sheet.dart';
import '../../components/common.dart';
import '../../components/date_picker_sheet.dart';
import '../../components/feature_page.dart';
import '../../components/money_amount_text.dart';
import '../pro/pro_feature_intro.dart';

enum _ReportPreset { thisMonth, lastMonth, last30, yearToDate, custom }

class FinancialReportsScreen extends StatefulWidget {
  const FinancialReportsScreen({
    super.key,
    required this.accounts,
    required this.transactions,
    this.initialScope,
    this.now,
    this.exportPdf,
  });
  final AccountStore accounts;
  final TransactionStore transactions;
  final CurrencyScope? initialScope;
  final DateTime? now;
  final Future<void> Function(FinancialReport, bool branding)? exportPdf;

  @override
  State<FinancialReportsScreen> createState() => _FinancialReportsScreenState();
}

class _FinancialReportsScreenState extends State<FinancialReportsScreen> {
  final _pro = ProController.instance;
  late bool _unlocked = _pro.featuresUnlocked;
  void _entitlementChanged() {
    final unlocked = _pro.featuresUnlocked;
    if (_unlocked == unlocked) return;
    _unlocked = unlocked;
    _changed();
  }

  late final repository = FinancialReportRepository(
    widget.transactions.repository.database,
  );
  late final changes = Listenable.merge([widget.accounts, widget.transactions]);
  DateTime get now => widget.now ?? DateTime.now();
  late ReportRange _range = ReportRange.month(now);
  _ReportPreset _preset = _ReportPreset.thisMonth;
  int _account = 0;
  CurrencyScope? _scope;
  Future<FinancialReport>? _data;
  String? _key;
  bool _entries = false, _branding = true, _exporting = false;
  String? _error;
  Timer? _reloadTimer;
  List<SingleCurrency> get singles => widget.accounts.allAccounts
      .map((a) => SingleCurrency(a.currency, a.digits))
      .toSet()
      .toList();
  CurrencyScope get scope {
    final selected = widget.accounts.byId(_account);
    if (selected != null)
      return SingleCurrency(selected.currency, selected.digits);
    final main = MainCurrencyScope.maybeOf(context);
    return (_scope is CombinedCurrency ? main?.combined ?? _scope : _scope) ??
        widget.initialScope ??
        (singles.length > 1 ? main?.combined : null) ??
        singles.firstOrNull ??
        main?.single ??
        const SingleCurrency('INR', 2);
  }

  String get _revision {
    final s = scope;
    return '$_account:${s.runtimeType}:${s.code}:${s.digits}:${s is CombinedCurrency ? s.rateDate : null}:${s is CombinedCurrency ? s.rates : null}:${_range.start}:${_range.end}:$_entries';
  }

  void _load() {
    _key = _revision;
    _data = _pro.featuresUnlocked
        ? repository.load(
            _range,
            scope,
            accountId: _account == 0 ? null : _account,
            includeEntries: _entries,
            now: now,
          )
        : null;
  }

  void _changed() {
    _reloadTimer?.cancel();
    _reloadTimer = Timer(const Duration(milliseconds: 100), () {
      if (mounted)
        setState(() {
          _load();
        });
    });
  }

  @override
  void initState() {
    super.initState();
    _unlocked = _pro.featuresUnlocked;
    _pro.addListener(_entitlementChanged);
    changes.addListener(_changed);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_key != _revision || (_data == null && _pro.featuresUnlocked)) _load();
  }

  @override
  void dispose() {
    _reloadTimer?.cancel();
    _pro.removeListener(_entitlementChanged);
    changes.removeListener(_changed);
    super.dispose();
  }

  void _filters(VoidCallback update) {
    setState(() {
      update();
      _error = null;
      _load();
    });
  }

  Future<void> _date(bool start) async {
    final picked = await showDatePickerSheet(
      context,
      initialDate: start ? _range.start : _range.last,
    );
    if (picked == null || !mounted) return;
    final next = start
        ? ReportRange(ReportRange.day(picked), _range.end)
        : ReportRange(
            _range.start,
            ReportRange.shift(ReportRange.day(picked), 1),
          );
    if (next.days < 1 ||
        next.days > 366 ||
        next.last.isAfter(ReportRange.day(now))) {
      setState(
        () => _error =
            'Choose dates in order, within 366 days and through today.',
      );
      return;
    }
    _filters(() {
      _range = next;
      _preset = _ReportPreset.custom;
    });
  }

  void _choosePreset(_ReportPreset choice) {
    final today = ReportRange.day(now);
    final end = ReportRange.shift(today, 1);
    _filters(() {
      _preset = choice;
      _range = switch (choice) {
        _ReportPreset.thisMonth => ReportRange.month(now),
        _ReportPreset.lastMonth => ReportRange(
          DateTime(today.year, today.month - 1),
          DateTime(today.year, today.month),
        ),
        _ReportPreset.last30 => ReportRange(ReportRange.shift(end, -30), end),
        _ReportPreset.yearToDate => ReportRange(DateTime(today.year), end),
        _ReportPreset.custom => _range,
      };
    });
  }

  Widget _dateControl(bool start) => GlassButton(
    height: 54,
    onPressed: () => _date(start),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          start ? 'From' : 'To',
          style: Theme.of(context).textTheme.bodySmall,
        ),
        Text(
          DateFormat('d MMM yy').format(start ? _range.start : _range.last),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
      ],
    ),
  );

  Future<void> _export(FinancialReport report) async {
    if (_exporting || !_pro.featuresUnlocked || !report.current.complete)
      return;
    setState(() => _exporting = true);
    try {
      if (widget.exportPdf != null) {
        await widget.exportPdf!(report, _branding);
      } else {
        final bytes = await renderFinancialReportPdf(
          report,
          branding: _branding,
        );
        if (mounted && _pro.featuresUnlocked)
          await const PeoplePlatform().shareFinancialReport(bytes);
      }
    } catch (_) {
      if (mounted)
        showAppToast(
          context,
          'Could not prepare the PDF. Try a smaller date range.',
        );
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final data = _data;
    final currentScope = scope;
    final main = MainCurrencyScope.maybeOf(context);
    final choices = <CurrencyScope>[...singles];
    if ((singles.length > 1 || currentScope is CombinedCurrency) &&
        (main != null || currentScope is CombinedCurrency)) {
      choices.insert(0, main?.combined ?? currentScope);
    }
    if (!choices.contains(currentScope)) choices.add(currentScope);
    return FeaturePage(
      title: 'Reports',
      child: ListView(
        padding: const EdgeInsets.fromLTRB(18, 12, 18, 28),
        children: [
          if (!_pro.featuresUnlocked)
            const ProFeatureIntro(
              icon: Icons.assessment_outlined,
              title: 'Financial reports',
              description: 'Reconcile money movements for a selected account and date range, then save a private PDF.',
              example: 'See how debt, transfers and corrections affect recorded balances, then share only the report details you choose.',
              freeNote: 'Your existing CSV and ledger exports remain free.',
            )
          else ...[
            MoneyCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text('Report scope', style: theme.textTheme.titleMedium),
                  const SizedBox(height: 10),
                  AppChoiceField<_ReportPreset>(
                    label: 'Period',
                    value: _preset,
                    items: const [
                      ChoiceItem(
                        value: _ReportPreset.thisMonth,
                        icon: Icon(Icons.calendar_month_outlined),
                        label: 'This month',
                        subtitle: 'Through today',
                      ),
                      ChoiceItem(
                        value: _ReportPreset.lastMonth,
                        icon: Icon(Icons.calendar_month_outlined),
                        label: 'Last month',
                      ),
                      ChoiceItem(
                        value: _ReportPreset.last30,
                        icon: Icon(Icons.date_range_outlined),
                        label: 'Last 30 days',
                        subtitle: 'Including today',
                      ),
                      ChoiceItem(
                        value: _ReportPreset.yearToDate,
                        icon: Icon(Icons.calendar_today_outlined),
                        label: 'Year to date',
                        subtitle: 'Through today',
                      ),
                      ChoiceItem(
                        value: _ReportPreset.custom,
                        icon: Icon(Icons.edit_calendar_outlined),
                        label: 'Custom dates',
                      ),
                    ],
                    onChanged: _choosePreset,
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(child: _dateControl(true)),
                      const SizedBox(width: 8),
                      Expanded(child: _dateControl(false)),
                    ],
                  ),
                  const SizedBox(height: 12),
                  AppChoiceField<int>(
                    label: 'Accounts',
                    value: _account,
                    items: [
                      const ChoiceItem(
                        value: 0,
                        icon: Icon(Icons.account_balance_wallet_outlined),
                        label: 'All accounts',
                      ),
                      for (final a in widget.accounts.allAccounts)
                        ChoiceItem(
                          value: a.id,
                          icon: const Icon(Icons.account_balance_outlined),
                          label: a.name,
                          subtitle:
                              '${a.currency}${a.isArchived ? ' · Archived' : ''}',
                        ),
                    ],
                    onChanged: (value) => _filters(() => _account = value),
                  ),
                  if (_account == 0 && choices.length > 1) ...[
                    const SizedBox(height: 12),
                    AppChoiceField<CurrencyScope>(
                      label: 'Currency',
                      value: currentScope,
                      items: [
                        for (final c in choices)
                          ChoiceItem(
                            value: c,
                            icon: const Icon(Icons.currency_exchange_rounded),
                            label: c is CombinedCurrency
                                ? 'Combined in ${c.code}'
                                : c.code,
                          ),
                      ],
                      onChanged: (value) => _filters(() => _scope = value),
                    ),
                  ],
                  if (_error != null) ...[
                    const SizedBox(height: 8),
                    Text(
                      _error!,
                      style: TextStyle(color: theme.colorScheme.error),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 16),
            FutureBuilder<FinancialReport>(
              future: data,
              builder: (context, snapshot) {
                if (snapshot.connectionState != ConnectionState.done)
                  return const MoneyCard(
                    child: Center(child: CircularProgressIndicator()),
                  );
                if (snapshot.hasError || !snapshot.hasData)
                  return MoneyCard(
                    child: Column(
                      children: [
                        const Text(
                          'Could not prepare this report. Check account and date selections.',
                        ),
                        TextButton(
                          onPressed: () => _filters(() {}),
                          child: const Text('Try again'),
                        ),
                      ],
                    ),
                  );
                final report = snapshot.data!;
                if (!report.current.complete)
                  return MoneyCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Report incomplete',
                          style: theme.textTheme.titleLarge,
                        ),
                        const SizedBox(height: 8),
                        if (report.current.missing.isNotEmpty)
                          Text(
                            'Missing exchange rates: ${report.current.missing.join(', ')}. Choose one currency or update saved rates.',
                          ),
                        if (report.current.invalid)
                          const Text(
                            'Some recorded entries cannot be interpreted. Totals are hidden to avoid a partial report.',
                          ),
                      ],
                    ),
                  );
                return _preview(report);
              },
            ),
          ],
        ],
      ),
    );
  }

  Widget _preview(FinancialReport report) {
    final theme = Theme.of(context), p = report.current;
    final muted = theme.colorScheme.onSurfaceVariant;
    String money(int v) => reportMoney(report, v);
    Widget row(String label, int value, {bool strong = false}) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Text(
              label,
              style: theme.textTheme.bodyMedium?.copyWith(
                fontWeight: strong ? FontWeight.w700 : FontWeight.w400,
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: MoneyAmountText(
              money(value),
              textAlign: TextAlign.end,
              style: theme.textTheme.bodyMedium?.copyWith(
                fontWeight: strong ? FontWeight.w700 : FontWeight.w500,
              ),
            ),
          ),
        ],
      ),
    );
    Widget caption(String value) => Text(
      value,
      style: theme.textTheme.bodySmall?.copyWith(color: muted, height: 1.4),
    );
    Widget subtotal(String name) => Padding(
      padding: const EdgeInsets.only(top: 12, bottom: 4),
      child: Text(
        name,
        style: theme.textTheme.titleSmall?.copyWith(
          color: muted,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
    Widget divider() => const Divider(height: 16);
    Widget total(String label, int value) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        caption(label),
        const SizedBox(height: 4),
        MoneyAmountText(
          money(value),
          style: theme.textTheme.titleLarge?.copyWith(
            fontWeight: FontWeight.w700,
          ),
        ),
      ],
    );
    Widget section(
      String title,
      List<Widget> children, {
      bool featured = false,
    }) => MoneyCard(
      featured: featured,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(title, style: theme.textTheme.titleMedium),
          const SizedBox(height: 8),
          ...children,
        ],
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // The PDF, rather than another spending dashboard, is the primary
        // action. Its category totals and comparison remain in the document.
        section('PDF report', [
          Text(reportDates(report.range), style: theme.textTheme.titleSmall),
          caption(report.scopeLabel),
          const SizedBox(height: 8),
          caption(
            'Category totals, cash flow and comparison when available. Created on your device.',
          ),
          const SizedBox(height: 12),
          PillButton(
            onPressed: _exporting ? null : () => _export(report),
            loading: _exporting,
            label: _exporting ? 'Preparing PDF...' : 'Save / share PDF',
          ),
          ListTileTheme(
            data: const ListTileThemeData(contentPadding: EdgeInsets.zero),
            child: AppToggleTile(
              title: const Text('Include entry details'),
              subtitle: const Text(
                'Dates, types, categories and amounts only.',
              ),
              value: _entries,
              onChanged: _exporting
                  ? null
                  : (v) => _filters(() => _entries = v),
            ),
          ),
          if (report.includesEntries)
            caption('${p.entries.length} entries in the PDF'),
          ListTileTheme(
            data: const ListTileThemeData(contentPadding: EdgeInsets.zero),
            child: AppToggleTile(
              title: const Text('Simple Money branding'),
              value: _branding,
              onChanged: _exporting
                  ? null
                  : (v) => setState(() => _branding = v),
            ),
          ),
        ]),
        const SizedBox(height: 14),
        section('Recorded cash flow', [
          caption(
            'Net before balance corrections and internal transfer differences',
          ),
          const SizedBox(height: 6),
          MoneyAmountText(
            money(p.netCashFlow),
            style: theme.textTheme.headlineMedium?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          if (p.count == 0) ...[
            const SizedBox(height: 8),
            caption(
              'No recorded entries in this period. This does not establish that no money moved.',
            ),
          ],
          const SizedBox(height: 12),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: total('Money in', p.cashIn)),
              const SizedBox(width: 12),
              Expanded(child: total('Money out', p.cashOut)),
            ],
          ),
          divider(),
          subtotal('Incoming breakdown'),
          row('Income', p.income),
          row('Debt / loan money received', p.debtIn),
          row('Transfers from outside selection', p.transferIn),
          subtotal('Outgoing breakdown'),
          row('Spending', p.expense),
          row('Debt / loan money paid', p.debtOut),
          row('Transfers outside selection', p.transferOut),
          divider(),
          subtotal('Balance movement'),
          row('Net cash flow', p.netCashFlow, strong: true),
          row('Balance corrections', p.adjustments),
          row('Internal transfer differences', p.transferVariance),
          divider(),
          row('Net recorded movement', p.netMovement, strong: true),
          const SizedBox(height: 6),
          caption(
            'Internal transfers cancel within this scope, except amount or currency differences. Corrections are not cash flows. Opening balances and unrecorded changes are excluded. Not a bank statement.',
          ),
        ], featured: true),
        if (p.loanPayments > 0) ...[
          const SizedBox(height: 14),
          section('Loan payments included in spending', [
            row('Principal', p.loanPrincipal),
            row('Interest', p.loanInterest),
            row('Fees', p.loanFees),
            if (p.loanUnsplit > 0) row('No verified breakdown', p.loanUnsplit),
            divider(),
            row('Total loan payments', p.loanPayments, strong: true),
            caption(
              'These payments are already counted in outflows. Loan-only records are excluded.',
            ),
          ]),
        ],
        if (report.scope is CombinedCurrency) ...[
          const SizedBox(height: 12),
          caption(
            'Combined values use saved exchange rates${(report.scope as CombinedCurrency).rateDate == null ? '' : ' dated ${DateFormat.yMMMd().format((report.scope as CombinedCurrency).rateDate!)}'}; not historical exchange rates.',
          ),
        ],
      ],
    );
  }
}
