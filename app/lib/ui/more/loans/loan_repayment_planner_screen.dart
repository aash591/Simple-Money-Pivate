import 'package:flutter/material.dart';

import '../../../domain/account.dart';
import '../../../domain/loan.dart';
import '../../../domain/loan_repayment_plan.dart';
import '../../../state/loan_store.dart';
import '../../../state/pro_controller.dart';
import '../../components/app_form_controls.dart';
import '../../components/common.dart';
import '../../components/date_picker_sheet.dart';
import '../../components/feature_page.dart';
import '../../components/money_amount_text.dart';
import '../pro/pro_screen.dart';
import 'loan_widgets.dart';

class LoanRepaymentPlannerScreen extends StatefulWidget {
  const LoanRepaymentPlannerScreen({
    super.key,
    required this.store,
    required this.id,
    this.now,
  });
  final LoanStore store;
  final int id;
  final DateTime? now;

  @override
  State<LoanRepaymentPlannerScreen> createState() =>
      _LoanRepaymentPlannerScreenState();
}

class _LoanRepaymentPlannerScreenState
    extends State<LoanRepaymentPlannerScreen> {
  final _oneTime = TextEditingController();
  final _monthly = TextEditingController();
  final _pro = ProController.instance;
  late final _today = LoanRepaymentPlan.day(widget.now ?? DateTime.now());
  late DateTime _date = _today;
  LoanRepaymentPlan? _plan;
  Loan? _source;
  String? _error;
  List<LoanInstallment>? _baseline;

  @override
  void dispose() {
    _oneTime.dispose();
    _monthly.dispose();
    super.dispose();
  }

  void _changed() => setState(() {
    _plan = null;
    _error = null;
  });

  void _calculate(Loan loan) {
    FocusScope.of(context).unfocus();
    final one = _oneTime.text.trim().isEmpty
        ? 0
        : parseAccountAmount(_oneTime.text, loan.terms.digits);
    final monthly = _monthly.text.trim().isEmpty
        ? 0
        : parseAccountAmount(_monthly.text, loan.terms.digits);
    try {
      if (one == null || monthly == null)
        throw ArgumentError('Enter valid amounts.');
      final result = LoanRepaymentPlan.calculate(
        loan,
        _today,
        oneTime: one,
        prepaymentDate: _date,
        monthlyExtra: monthly,
        baseline: _baseline,
      );
      setState(() {
        _plan = result;
        _baseline = result.baseline;
        _error = null;
      });
    } on ArgumentError catch (e) {
      setState(() {
        _error = e.message.toString();
        _plan = null;
      });
    } on StateError catch (e) {
      setState(() {
        _error = e.message;
        _plan = null;
      });
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([widget.store, _pro]),
    builder: (context, _) {
      final loan = widget.store.byId(widget.id);
      if (!identical(loan, _source)) {
        _source = loan;
        _plan = null;
        _baseline = null;
      }
      final reason = loan == null
          ? 'This loan is no longer available.'
          : LoanRepaymentPlan.unavailable(loan, _today);
      String money(int n) => loanMoney(loan!.terms, n);
      final theme = Theme.of(context);
      return FeaturePage(
        title: 'Extra repayments',
        child: ListView(
          padding: const EdgeInsets.fromLTRB(18, 12, 18, 28),
          children: [
            if (!_pro.featuresUnlocked)
              MoneyCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      'Plan extra repayments',
                      style: theme.textTheme.titleLarge,
                    ),
                    const SizedBox(height: 10),
                    const Text(
                      'Compare your existing loan with one-time and regular extra payments. See estimated interest and time saved without recording any payments.',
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
            else if (reason != null)
              MoneyCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Estimate unavailable',
                      style: theme.textTheme.titleLarge,
                    ),
                    const SizedBox(height: 8),
                    Text(reason),
                  ],
                ),
              )
            else ...[
              MoneyCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(loan!.title, style: theme.textTheme.titleLarge),
                    const SizedBox(height: 10),
                    LoanValue('Principal remaining', money(loan.outstanding)),
                    LoanValue(
                      'Accrued unpaid interest',
                      money(loan.unpaidInterestAt(_today)!),
                    ),
                    LoanValue(
                      'Interest recorded as paid',
                      money(loan.interestPaid),
                    ),
                    LoanValue('Current monthly EMI', money(loan.emi)),
                    LoanValue(
                      'Annual rate',
                      '${loan.rate.toStringAsFixed(2)}%',
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'As of ${loanDate(_today)}. Based on your recorded loan history.',
                      style: theme.textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              MoneyCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      'Try a repayment plan',
                      style: theme.textTheme.titleLarge,
                    ),
                    const SizedBox(height: 8),
                    const Text(
                      'Extra payments reduce principal. Nothing is recorded or moved.',
                    ),
                    const SizedBox(height: 18),
                    appFormField(
                      context,
                      key: const ValueKey('one-time-extra'),
                      controller: _oneTime,
                      decoration: InputDecoration(
                        labelText: 'One-time extra',
                        hintText: '0',
                        suffixText: loan.terms.currency,
                      ),
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      onChanged: (_) => _changed(),
                    ),
                    const SizedBox(height: 8),
                    TextButton.icon(
                      onPressed: () async {
                        final date = await showDatePickerSheet(
                          context,
                          initialDate: _date,
                        );
                        if (date != null && mounted)
                          setState(() {
                            _date = LoanRepaymentPlan.day(date);
                            _plan = null;
                            _error = null;
                          });
                      },
                      icon: const Icon(Icons.calendar_today_rounded),
                      label: Text('On ${loanDate(_date)}'),
                    ),
                    const SizedBox(height: 10),
                    appFormField(
                      context,
                      key: const ValueKey('monthly-extra'),
                      controller: _monthly,
                      decoration: InputDecoration(
                        labelText: 'Monthly extra',
                        hintText: '0',
                        suffixText: loan.terms.currency,
                      ),
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      onChanged: (_) => _changed(),
                    ),
                    const SizedBox(height: 12),
                    if (_error != null) ...[
                      Text(
                        _error!,
                        style: TextStyle(color: theme.colorScheme.error),
                      ),
                      const SizedBox(height: 8),
                    ],
                    FilledButton(
                      onPressed: () => _calculate(loan),
                      child: const Text('Compare plans'),
                    ),
                  ],
                ),
              ),
              if (_plan case final plan?) ...[
                const SizedBox(height: 16),
                MoneyCard(
                  featured: true,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        plan.interestSaved < 0
                            ? 'Estimated extra interest'
                            : 'Estimated interest saved',
                        style: theme.textTheme.titleMedium,
                      ),
                      const SizedBox(height: 8),
                      MoneyAmountText(
                        money(plan.interestSaved.abs()),
                        style: theme.textTheme.headlineMedium?.copyWith(
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        [
                          if (plan.monthsSaved > 0)
                            '${plan.monthsSaved} calendar ${plan.monthsSaved == 1 ? 'month' : 'months'} earlier',
                          '${plan.paymentsSaved.abs()} ${plan.paymentsSaved < 0 ? 'more' : 'fewer'} monthly instalments',
                        ].join(' · '),
                      ),
                      if ((parseAccountAmount(
                                _oneTime.text,
                                loan.terms.digits,
                              ) ??
                              0) >
                          0)
                        LoanValue(
                          'One-time principal applied',
                          money(plan.appliedPrepayment),
                        ),
                      const Divider(height: 24),
                      _comparison(context, plan, money),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 16),
              const MoneyCard(
                child: Text(
                  'Your current rate and scheduled EMI stay unchanged. Overdue instalments follow the current projected schedule. Extra payments reduce principal; accrued interest is still payable. Any future fees, prepayment charges or lender-specific rebates are excluded. These totals are payments to the lender, not necessarily your account spending. Confirm actual payoff terms with your lender.',
                ),
              ),
            ],
          ],
        ),
      );
    },
  );

  Widget _comparison(
    BuildContext context,
    LoanRepaymentPlan plan,
    String Function(int) money,
  ) {
    final style = Theme.of(context).textTheme;
    final current = plan.baseline;
    final extra = plan.scenario;
    final values = [
      ('Payoff date', loanDate(current.last.due), loanDate(extra.last.due)),
      (
        'Monthly payments',
        '${LoanRepaymentPlan.payments(current)}',
        '${LoanRepaymentPlan.payments(extra)}',
      ),
      (
        'Interest left to pay',
        money(LoanRepaymentPlan.interest(current)),
        money(LoanRepaymentPlan.interest(extra)),
      ),
      (
        'Total left to pay',
        money(LoanRepaymentPlan.total(current)),
        money(LoanRepaymentPlan.total(extra)),
      ),
      ('Final payment', money(current.last.amount), money(extra.last.amount)),
    ];
    return LayoutBuilder(
      builder: (context, constraints) {
        final narrow = constraints.maxWidth < 440;
        Widget pair(String a, String b, {bool heading = false}) => Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: MoneyAmountText(
                a,
                textAlign: TextAlign.start,
                style: heading ? style.bodySmall : style.bodyMedium,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: MoneyAmountText(
                b,
                textAlign: TextAlign.end,
                style: heading
                    ? style.bodySmall
                    : style.bodyMedium?.copyWith(fontWeight: FontWeight.w600),
              ),
            ),
          ],
        );
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (narrow)
              pair('Current plan', 'With extra', heading: true)
            else
              Row(
                children: [
                  const Spacer(flex: 2),
                  Expanded(
                    flex: 3,
                    child: pair('Current plan', 'With extra', heading: true),
                  ),
                ],
              ),
            for (final value in values) ...[
              const Divider(height: 20),
              if (narrow) ...[
                Text(value.$1, style: style.bodySmall),
                const SizedBox(height: 4),
                pair(value.$2, value.$3),
              ] else
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      flex: 2,
                      child: Text(value.$1, style: style.bodySmall),
                    ),
                    Expanded(flex: 3, child: pair(value.$2, value.$3)),
                  ],
                ),
            ],
          ],
        );
      },
    );
  }
}
