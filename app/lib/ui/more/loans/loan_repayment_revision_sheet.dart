import 'package:simple_money/state/vibration_settings.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../../domain/account.dart';
import '../../../domain/loan.dart';
import '../../../state/loan_store.dart';
import '../../components/adaptive_sheet.dart';
import '../../components/app_toast.dart';
import '../../components/date_picker_sheet.dart';
import '../../components/segmented_pill.dart';
import '../../transactions/amount_typing.dart';
import '../../transactions/transaction_widgets.dart';
import 'loan_widgets.dart';

typedef _Preview = ({Loan loan, List<LoanInstallment> schedule});

_Preview _calculate(({Loan loan, LoanRepaymentRevision revision}) input) {
  final revised = input.loan.previewRevision(input.revision);
  return (loan: revised, schedule: revised.schedule);
}

Future<void> showLoanRepaymentRevision(
  BuildContext context,
  LoanStore store,
  Loan loan,
) => showAdaptiveSheet<void>(
  context,
  dismissible: false,
  builder: (_) => _LoanRepaymentRevisionSheet(store: store, loan: loan),
);

enum _PaymentChoice { keep, amount, tenure }

class _LoanRepaymentRevisionSheet extends StatefulWidget {
  const _LoanRepaymentRevisionSheet({required this.store, required this.loan});
  final LoanStore store;
  final Loan loan;
  @override
  State<_LoanRepaymentRevisionSheet> createState() =>
      _LoanRepaymentRevisionSheetState();
}

class _LoanRepaymentRevisionSheetState
    extends State<_LoanRepaymentRevisionSheet> {
  Loan get loan => widget.loan;
  late final _rate = TextEditingController(
    text: loan.currentRateKnown ? loan.rate.toString() : '',
  );
  late final _payment = TextEditingController(
    text: AmountTyping.fromMinor(loan.emi, loan.terms.digits),
  );
  late final _months = TextEditingController(
    text:
        '${loan.schedule.isEmpty ? loan.remainingMonths : loan.schedule.length}',
  );
  DateTime _effective = DateUtils.dateOnly(DateTime.now());
  DateTime? _nextDue;
  _PaymentChoice _choice = _PaymentChoice.keep;
  _Preview? _preview;
  LoanRepaymentRevision? _validated;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _rate.dispose();
    _payment.dispose();
    _months.dispose();
    super.dispose();
  }

  void _changed([VoidCallback? apply]) {
    setState(() {
      apply?.call();
      _preview = null;
      _validated = null;
      _error = null;
    });
  }

  Future<void> _pickDate(bool due) async {
    final value = await showDatePickerSheet(
      context,
      initialDate: due ? _nextDue ?? loan.nextDue : _effective,
    );
    if (value != null && mounted)
      _changed(() {
        if (due) {
          _nextDue =
              DateUtils.dateOnly(value) == DateUtils.dateOnly(loan.nextDue)
              ? null
              : value;
        } else {
          _effective = value;
        }
      });
  }

  LoanRepaymentRevision _input() {
    final rateText = _rate.text.trim();
    final rate = rateText.isEmpty ? null : double.tryParse(rateText);
    if (rateText.isNotEmpty && rate == null)
      throw ArgumentError('Enter a valid annual rate.');
    final payment = _choice == _PaymentChoice.amount
        ? parseAccountAmount(_payment.text, loan.terms.digits)
        : null;
    if (_choice == _PaymentChoice.amount && (payment == null || payment <= 0)) {
      throw ArgumentError('Enter the lender-confirmed monthly payment.');
    }
    final months = _choice == _PaymentChoice.tenure
        ? int.tryParse(_months.text)
        : null;
    if (_choice == _PaymentChoice.tenure && months == null) {
      throw ArgumentError('Enter the remaining number of monthly payments.');
    }
    return LoanRepaymentRevision(
      effectiveDate: _effective,
      annualRate: rate,
      paymentMinor: payment,
      remainingMonths: months,
      nextPaymentDate: _nextDue,
    );
  }

  Future<void> _continue() async {
    if (_busy) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final validated = _validated;
      if (validated != null && _preview != null) {
        await widget.store.save(
          () => widget.store.repository.reviseRepayment(loan, validated),
        );
        if (!mounted) return;
        VibrationSettings.confirm();
        showAppToast(context, 'Repayment terms updated');
        Navigator.pop(context);
        return;
      }
      final input = _input();
      final result = await compute(_calculate, (loan: loan, revision: input));
      if (!mounted) return;
      setState(() {
        _validated = input;
        _preview = result;
      });
    } catch (e) {
      if (mounted) setState(() => _error = loanError(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _dateRow(String label, DateTime date, bool next) =>
      TransactionDetailRow(
        leading: const SheetIconTile(icon: Icons.calendar_today_outlined),
        label: label,
        value: loanDate(date),
        onTap: () => _pickDate(next),
      );

  String _money(int value) => loanMoney(loan.terms, value);
  String _rateText(Loan l) =>
      l.currentRateKnown ? '${l.rate}% p.a.' : 'Unknown';

  @override
  Widget build(BuildContext context) {
    final preview = _preview;
    return PopScope(
      canPop: !_busy && preview == null,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && !_busy && preview != null) _changed();
      },
      child: SheetPage(
        header: SheetHeader(
          preview == null ? 'Change repayment terms' : 'Review changes',
          centered: true,
          onBack: preview == null || _busy ? null : _changed,
        ),
        body: AbsorbPointer(
          absorbing: _busy,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              LoanIdentity(loan),
              if (preview == null) ...[
                TransactionDetailsCard(
                  rows: [
                    _dateRow('Effective from', _effective, false),
                    if (loan.terms.mode.amortises)
                      _dateRow(
                        'Next payment date',
                        _nextDue ?? loan.nextDue,
                        true,
                      ),
                  ],
                ),
                if (_nextDue != null)
                  Align(
                    alignment: Alignment.centerRight,
                    child: TextButton(
                      onPressed: () => _changed(() => _nextDue = null),
                      child: const Text('Keep current due date'),
                    ),
                  ),
                const SizedBox(height: 16),
                LoanSection(
                  title: 'Interest and repayment',
                  children: [
                    LoanField(
                      _rate,
                      'Annual interest rate (%)',
                      placeholder: loan.currentRateKnown
                          ? _rateText(loan)
                          : 'Not known',
                      onChanged: _changed,
                    ),
                    if (loan.terms.mode.amortises) ...[
                      SegmentedPill<_PaymentChoice>(
                        segments: const [
                          PillSegment(_PaymentChoice.keep, 'Keep EMI'),
                          PillSegment(_PaymentChoice.amount, 'New EMI'),
                          PillSegment(_PaymentChoice.tenure, 'Tenure'),
                        ],
                        value: _choice,
                        onChanged: (v) => _changed(() => _choice = v),
                      ),
                      const SizedBox(height: 16),
                      if (_choice == _PaymentChoice.keep)
                        LoanValue('Monthly payment', _money(loan.emi)),
                      if (_choice == _PaymentChoice.amount)
                        LoanField(
                          _payment,
                          'New monthly payment',
                          prefix: currencyPrefix(loan.terms.currency).trim(),
                          onChanged: _changed,
                        ),
                      if (_choice == _PaymentChoice.tenure) ...[
                        LoanField(
                          _months,
                          'Remaining months',
                          onChanged: _changed,
                        ),
                        const LoanNote(
                          'Estimates the EMI for this duration. Use the actual EMI if your lender has provided it.',
                        ),
                      ],
                    ],
                  ],
                ),
                const LoanNote(
                  'Enter the lender-confirmed change, then preview the revised schedule.',
                ),
              ] else
                LoanSection(
                  title: 'Revised repayment',
                  children: [
                    LoanValue(
                      'Effective from',
                      loanDate(_validated!.effectiveDate),
                    ),
                    LoanValue(
                      'Interest rate',
                      '${_rateText(loan)} → ${_rateText(preview.loan)}',
                    ),
                    if (loan.terms.mode.amortises) ...[
                      LoanValue(
                        'Monthly EMI',
                        '${_money(loan.emi)} → ${_money(preview.loan.emi)}',
                      ),
                      LoanValue(
                        'Next payment date',
                        loanDate(preview.loan.nextDue),
                      ),
                      LoanValue(
                        'Payments left (est.)',
                        preview.schedule.isEmpty
                            ? 'Not available'
                            : '${loan.schedule.isEmpty ? "?" : loan.schedule.length.toString()} → ${preview.schedule.length}',
                      ),
                      if (preview.schedule.isNotEmpty) ...[
                        LoanValue(
                          'Estimated payoff',
                          loanDate(preview.schedule.last.due),
                        ),
                        LoanValue(
                          'Remaining scheduled payments',
                          _money(
                            preview.schedule.fold<int>(
                              0,
                              (sum, row) => sum + row.amount,
                            ),
                          ),
                        ),
                      ],
                    ],
                    const LoanNote(
                      'Past payments and principal are unchanged. No money is recorded or moved.',
                    ),
                  ],
                ),
            ],
          ),
        ),
        actions: LoanFormActions(
          saving: _busy,
          error: _error,
          label: preview == null ? 'Preview changes' : 'Save changes',
          secondaryLabel: preview == null ? 'Cancel' : 'Edit',
          busyLabel: preview == null ? 'Calculating...' : 'Saving...',
          onSave: _continue,
          onBack: preview == null ? () => Navigator.pop(context) : _changed,
        ),
      ),
    );
  }
}
