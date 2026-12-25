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
import '../../components/app_form_controls.dart';
import '../../components/app_toast.dart';
import '../../components/choice_list_sheet.dart';
import '../../components/common.dart';
import '../../components/date_picker_sheet.dart';
import '../../components/feature_page.dart';
import '../../components/money_amount_text.dart';
import '../pro/pro_screen.dart';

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
  late final repository = FinancialReportRepository(
    widget.transactions.repository.database,
  );
  late final changes = Listenable.merge([
    widget.accounts,
    widget.transactions,
    _pro,
  ]);
  DateTime get now => widget.now ?? DateTime.now();
  late ReportRange _range = ReportRange.month(now);
  int _account = 0;
  CurrencyScope? _scope;
  Future<FinancialReport>? _data;
  String? _key;
  bool _entries = false,
      _branding = true,
      _exporting = false,
      _details = false,
      _allCategories = false;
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
    _filters(() => _range = next);
  }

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
            MoneyCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text('Financial reports', style: theme.textTheme.titleLarge),
                  const SizedBox(height: 8),
                  const Text(
                    'Review income, spending and account movements for a selected period, then save a private PDF. Your existing CSV and ledger exports remain free.',
                  ),
                  const SizedBox(height: 12),
                  FilledButton(
                    onPressed: () => Navigator.push(
                      context,
                      FeatureRoute<void>(const ProScreen()),
                    ),
                    child: const Text('Explore Pro'),
                  ),
                ],
              ),
            )
          else ...[
            MoneyCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text('Report period', style: theme.textTheme.titleMedium),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    runSpacing: 4,
                    children: [
                      OutlinedButton(
                        onPressed: () =>
                            _filters(() => _range = ReportRange.month(now)),
                        child: const Text('This month'),
                      ),
                      OutlinedButton(
                        onPressed: () => _filters(
                          () => _range = ReportRange(
                            DateTime(now.year, now.month - 1),
                            DateTime(now.year, now.month),
                          ),
                        ),
                        child: const Text('Last month'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton(
                          onPressed: () => _date(true),
                          child: Text(
                            'From\n${DateFormat('d MMM yy').format(_range.start)}',
                            textAlign: TextAlign.center,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: OutlinedButton(
                          onPressed: () => _date(false),
                          child: Text(
                            'To\n${DateFormat('d MMM yy').format(_range.last)}',
                            textAlign: TextAlign.center,
                          ),
                        ),
                      ),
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
    String money(int v) => reportMoney(report, v);
    Widget row(String label, int value, {bool strong = false}) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(child: Text(label, style: theme.textTheme.bodyMedium)),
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
    Widget section(String title, List<Widget> children) => MoneyCard(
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
        MoneyCard(
          featured: true,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Income minus spending', style: theme.textTheme.bodyMedium),
              const SizedBox(height: 6),
              MoneyAmountText(
                money(p.netIncome),
                style: theme.textTheme.headlineMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 8),
              row('Income', p.income),
              row('Spending', p.expense),
              Text(reportDates(report.range), style: theme.textTheme.bodySmall),
              if (p.count == 0)
                const Text(
                  'No recorded entries. That does not establish no money moved.',
                ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        section('Money movement', [
          row('Net movement', p.netMovement, strong: true),
          Text(
            'Includes movements that are not income or spending.',
            style: theme.textTheme.bodySmall,
          ),
          TextButton.icon(
            onPressed: () => setState(() => _details = !_details),
            icon: Icon(_details ? Icons.expand_less : Icons.expand_more),
            label: Text(_details ? 'Hide breakdown' : 'See breakdown'),
          ),
          if (_details) ...[
            row('Debt / loan movement', p.debt),
            row('Balance corrections', p.adjustments),
            row('Transfers in', p.transferIn),
            row('Transfers out', -p.transferOut),
            row('Internal transfer differences', p.transferVariance),
            Text(
              'Internal transfers cancel except differences in recorded or converted amounts. Opening balances and changes not recorded as entries are not included.',
              style: theme.textTheme.bodySmall,
            ),
          ],
        ]),
        const SizedBox(height: 14),
        section('Previous ${report.range.days} days', [
          if (report.comparable) ...[
            Text(
              reportDates(report.range.previous),
              style: theme.textTheme.bodySmall,
            ),
            row('Previous spending', report.previous.expense),
            row(
              'Spending change',
              p.expense - report.previous.expense,
              strong: true,
            ),
            row('Previous income', report.previous.income),
            row(
              'Income change',
              p.income - report.previous.income,
              strong: true,
            ),
          ] else
            Text(report.comparisonNote),
        ]),
        if (p.categories.isNotEmpty || p.incomeCategories.isNotEmpty) ...[
          const SizedBox(height: 14),
          section('Categories', [
            if (p.categories.isNotEmpty) ...[
              Text('Spending', style: theme.textTheme.bodySmall),
              for (final c
                  in (_allCategories ? p.categories : p.categories.take(5)))
                row(c.name, c.amount),
            ],
            if (p.incomeCategories.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text('Income', style: theme.textTheme.bodySmall),
              for (final c
                  in (_allCategories
                      ? p.incomeCategories
                      : p.incomeCategories.take(5)))
                row(c.name, c.amount),
            ],
            if (p.categories.length > 5 || p.incomeCategories.length > 5)
              TextButton(
                onPressed: () =>
                    setState(() => _allCategories = !_allCategories),
                child: Text(
                  _allCategories ? 'Show less' : 'Show all categories',
                ),
              ),
          ]),
        ],
        if (p.loanPayments > 0) ...[
          const SizedBox(height: 14),
          section('Loan payments', [
            row('Included in spending', p.loanPayments, strong: true),
            row('Principal', p.loanPrincipal),
            row('Interest', p.loanInterest),
            row('Fees', p.loanFees),
            if (p.loanUnsplit > 0) row('No verified breakdown', p.loanUnsplit),
            const Text('Loan-only records are excluded. No double counting.'),
          ]),
        ],
        if (report.scope is CombinedCurrency) ...[
          const SizedBox(height: 12),
          Text(
            'Combined values use saved exchange rates${(report.scope as CombinedCurrency).rateDate == null ? '' : ' dated ${DateFormat.yMMMd().format((report.scope as CombinedCurrency).rateDate!)}'}; not historical exchange rates.',
            style: theme.textTheme.bodySmall,
          ),
        ],
        const SizedBox(height: 14),
        section('PDF report', [
          Text(report.scopeLabel, style: theme.textTheme.bodySmall),
          CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Include entry details'),
            subtitle: const Text(
              'Date, direction, category and amount. No titles, notes or account names.',
            ),
            value: _entries,
            onChanged: _exporting
                ? null
                : (v) => _filters(() => _entries = v ?? false),
          ),
          if (report.includesEntries) ...[
            Text(
              '${p.entries.length} entries in the PDF',
              style: theme.textTheme.bodySmall,
            ),
            for (final e in p.entries.take(3))
              row(
                '${DateFormat('d MMM').format(e.date)} · ${e.kind}\n${e.category}',
                e.amount,
              ),
          ],
          CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Simple Money branding'),
            value: _branding,
            onChanged: _exporting
                ? null
                : (v) => setState(() => _branding = v ?? true),
          ),
          const SizedBox(height: 8),
          FilledButton.icon(
            onPressed: _exporting ? null : () => _export(report),
            icon: const Icon(Icons.picture_as_pdf_outlined),
            label: Text(_exporting ? 'Preparing PDF...' : 'Save / share PDF'),
          ),
        ]),
      ],
    );
  }
}
