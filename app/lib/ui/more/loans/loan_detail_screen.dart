import '../../../state/pro_controller.dart';
import '../../components/menu_list.dart' show MenuProBadge;

import 'package:flutter/material.dart';

import '../../components/money_amount_text.dart';

import '../../components/advance_payment_notice.dart';

import 'package:intl/intl.dart';

import '../../../domain/loan.dart';
import '../../../state/loan_store.dart';
import '../../components/adaptive_sheet.dart';
import '../../components/app_icon.dart';
import '../../components/common.dart';
import '../../components/app_toast.dart';
import '../../components/more_popup_button.dart';
import '../../components/segmented_pill.dart';
import '../../theme/app_theme.dart' show usesGlass;
import '../../theme/sheet_colors.dart';
import '../../components/confirmation_alert.dart';
import '../../components/detail_page.dart';
import '../../components/feature_page.dart';
import '../debts/debt_widgets.dart';
import 'loan_action_sheet.dart';
import 'loan_repayment_revision_sheet.dart';
import 'loan_repayment_planner_screen.dart';
import 'loan_flow_screen.dart';
import 'loan_payoff_chart.dart';
import 'loan_payment_details.dart';
import 'loan_review_card.dart';
import 'loan_widgets.dart';

class LoanDetailScreen extends StatefulWidget {
  const LoanDetailScreen({super.key, required this.store, required this.id});
  final LoanStore store;
  final int id;
  @override
  State<LoanDetailScreen> createState() => _LoanDetailScreenState();
}

class _LoanDetailScreenState extends State<LoanDetailScreen>
    with SingleTickerProviderStateMixin {
  late final _tabs = TabController(length: 2, vsync: this);
  String? _error;

  @override
  void dispose() {
    _tabs.dispose();
    super.dispose();
  }

  Future<void> _menu(String action, Loan loan) async {
    if (widget.store.saving) return;
    setState(() => _error = null);
    try {
      if (action == 'delete') {
        final confirmed = await showDeleteConfirmation(
          context,
          title: 'Delete this loan?',
          message: 'Stops tracking and reminders. Payments stay in your account history.',
        );
        if (!confirmed || !mounted) return;
        await widget.store.save(() => widget.store.repository.delete(loan));
        if (!mounted) return;
        showAppToast(context, 'Loan deleted');
        Navigator.pop(context);
      } else if (action == 'undo') {
        final confirmed = await showConfirmationAlert(
          context,
          title: 'Undo latest action?',
          message: 'Brings back the previous balance and terms, and removes the linked payment.',
          confirmLabel: 'Undo',
        );
        if (!confirmed || !mounted) return;
        await widget.store.save(() => widget.store.repository.undo(loan));
        if (mounted) showAppToast(context, 'Latest action undone');
      } else if (action == 'edit') {
        await showEditLoanFlow(context, widget.store, loan);
      } else if (action == 'rateChange') {
        await showLoanRepaymentRevision(context, widget.store, loan);
      } else {
        await showLoanAction(
          context,
          widget.store,
          loan,
          LoanEventKind.values.byName(action),
        );
      }
    } catch (e) {
      if (mounted) setState(() => _error = loanError(e));
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.store,
    builder: (context, _) {
      final loan = widget.store.byId(widget.id);
      if (loan == null) {
        return const FeaturePage(
          title: 'Loan',
          child: Center(child: Text('This loan is no longer available.')),
        );
      }
      final theme = Theme.of(context);
      final colors = SheetColors.of(context);
      String money(int n) => loanMoney(loan.terms, n);
      final schedule = loan.schedule;
      final progress = loan.terms.principal <= 0
          ? 0.0
          : ((loan.terms.principal - loan.outstanding) / loan.terms.principal)
                .clamp(0.0, 1.0);
      final repaymentAccount = widget.store.accountStore.byId(loan.accountId);
      final payoff = LoanPayoff([loan]);
      final now = DateTime.now();
      final untilDue = DateTime.utc(
        loan.nextDue.year,
        loan.nextDue.month,
        loan.nextDue.day,
      ).difference(DateTime.utc(now.year, now.month, now.day)).inDays;
      final scheduledTotal = payoff.scheduledTotal;
      final children = <Widget>[
        if (_error != null) LoanNote(_error!, error: true),
        LoanSummaryCard(
          leading: BadgedAppIcon(
            loan.icon,
            badgeKey: loan.icon == loan.terms.icon ? null : loan.terms.icon,
            size: 40,
          ),
          title: loan.title,
          subtitle: loan.terms.mode.label,
          amount: money(loan.terms.principal),
          amountLabel: 'Borrowed',
          compact: true,
          progress: progress,
          repaid: money(loan.terms.principal - loan.outstanding),
          remaining: money(loan.outstanding),
        ),
        if (loan.closed) ...[
          const SizedBox(height: 12),
          Row(
            children: [
              Icon(Icons.check_circle_rounded, size: 18, color: colors.income),
              const SizedBox(width: 8),
              Text(
                'Loan closed',
                style: TextStyle(
                  color: colors.income,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          _closureSummary(loan),
        ],
        const SizedBox(height: 22),
        if (!loan.closed && schedule.isEmpty) ...[
          LoanSection(
            title: 'Payments',
            children: [
              if (loan.terms.mode.amortises) ...[
                LoanValue('Agreed monthly instalment', money(loan.emi)),
                LoanValue('Next instalment date', loanDate(loan.nextDue)),
              ],
              LoanValue(
                'Final due date',
                loan.terms.maturityDate == null
                    ? (loan.terms.months == 0
                          ? 'No fixed duration'
                          : 'Not projected')
                    : loanDate(loan.terms.maturityDate!),
              ),
              LoanValue('Paid from', repaymentAccount?.name ?? 'Not set'),
              const LoanNote(
                'Record the lender’s actual interest and principal allocation for each payment.',
              ),
              FilledButton.icon(
                onPressed: widget.store.saving
                    ? null
                    : () => _menu('emi', loan),
                icon: const Icon(Icons.add_rounded),
                label: const Text('Record payment'),
              ),
            ],
          ),
        ],
        if (!loan.closed && schedule.isNotEmpty) ...[
          DetailSectionHeading(
            'Next ${loan.terms.mode.paymentNoun}',
            status: DueChip(loan.nextDue),
          ),
          const SizedBox(height: 10),
          MoneyCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                MoneyAmountText(
                  money(schedule.first.amount),
                  style: theme.textTheme.headlineMedium,
                ),
                const SizedBox(height: 14),
                // The chip already names the exact date for a distant payment.
                if (untilDue <= 3)
                  LoanValue('Due date', loanDate(loan.nextDue)),
                if (schedule.first.interest > 0) ...[
                  LoanValue('Principal', money(schedule.first.principal)),
                  LoanValue('Interest', money(schedule.first.interest)),
                ],
                if (loan.terms.mode.amortises &&
                    schedule.first.amount != loan.emi)
                  LoanValue('Regular EMI', money(loan.emi)),
                LoanValue('Paid from', repaymentAccount?.name ?? 'Not set'),
                const Divider(height: 24),
                LoanPayoffTimeline(
                  payoff: payoff,
                  currency: loan.terms.currency,
                  digits: loan.terms.digits,
                  singleDetail: true,
                ),
                if (scheduledTotal != loan.outstanding) ...[
                  const SizedBox(height: 8),
                  LoanValue('Scheduled total', money(scheduledTotal)),
                  Text(
                    'Remaining principal and interest at the current rate.',
                    style: theme.textTheme.bodySmall,
                  ),
                ],
                const SizedBox(height: 12),
                DetailActions(
                  primaryLabel: isFuturePayment(loan.nextDue)
                      ? 'Record advance payment'
                      : 'Mark paid',
                  primaryIcon: Icons.check_circle_outline_rounded,
                  onPrimary: widget.store.saving
                      ? null
                      : () => _menu('emi', loan),
                  secondaryLabel: 'Make a part-payment',
                  secondaryIcon: Icons.add_card_rounded,
                  onSecondary: widget.store.saving
                      ? null
                      : () => _menu('partPayment', loan),
                ),
                if (loan.accountId == null)
                  const LoanNote(
                    'Choose a repayment account when recording your payment.',
                  ),
              ],
            ),
          ),
          const SizedBox(height: 22),
        ],
        if (!loan.closed) ...[
          MoneyCard(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
            child: TextButton.icon(
              onPressed: () => Navigator.push(
                context,
                FeatureRoute<void>(
                  LoanRepaymentPlannerScreen(store: widget.store, id: loan.id),
                ),
              ),
              icon: const Icon(Icons.calculate_outlined),
              label: Wrap(
                spacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  const Text('Plan extra repayments'),
                  if (ProController.instance.featureLimitsEnabled)
                    const MenuProBadge(),
                ],
              ),
            ),
          ),
          const SizedBox(height: 22),
        ],
        ..._infoGrids(loan),
      ];
      return FeaturePage(
        title: 'Loan details',
        actions: [
          MorePopupButton<String>(
            items: widget.store.saving
                ? const []
                : [
                    const MorePopupItem(
                      value: 'edit',
                      label: 'Edit loan',
                      icon: Icons.edit_outlined,
                    ),
                    if (!loan.closed) ...[
                      const MorePopupItem(
                        value: 'rateChange',
                        label: 'Change repayment terms',
                        icon: Icons.percent_rounded,
                      ),
                      const MorePopupItem(
                        value: 'closure',
                        label: 'Close loan',
                        icon: Icons.check_circle_outline_rounded,
                      ),
                    ],
                    if (loan.events.isNotEmpty)
                      const MorePopupItem(
                        value: 'undo',
                        label: 'Undo last',
                        icon: Icons.undo_rounded,
                        dividerBefore: true,
                      ),
                    const MorePopupItem(
                      value: 'delete',
                      label: 'Delete loan',
                      icon: Icons.delete_outline_rounded,
                      dividerBefore: true,
                    ),
                  ],
            onSelected: (action) => _menu(action, loan),
          ),
        ],
        child: NestedScrollView(
          headerSliverBuilder: (context, _) => [
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(18, 12, 18, 0),
              sliver: SliverList.list(children: children),
            ),
            SliverOverlapAbsorber(
              handle: NestedScrollView.sliverOverlapAbsorberHandleFor(context),
              sliver: SliverPersistentHeader(
                pinned: true,
                delegate: _ActivityTabsHeader(
                  controller: _tabs,
                  // Glassy and Aurora paint their glow behind the page, so a
                  // solid band would show as black (and darken the first row
                  // through its blur).
                  background: usesGlass(context)
                      ? Colors.transparent
                      : theme.scaffoldBackgroundColor,
                  textScaler: MediaQuery.textScalerOf(context),
                ),
              ),
            ),
          ],
          body: TabBarView(
            controller: _tabs,
            children: [
              _ActivityList(name: 'history', rows: _historyRows(loan)),
              _ActivityList(name: 'schedule', rows: _scheduleRows(loan)),
            ],
          ),
        ),
      );
    },
  );

  List<Widget> _infoGrids(Loan loan) {
    final t = loan.terms;
    final schedule = loan.schedule;
    String money(int n) => loanMoney(t, n);
    final today = DateTime.now();
    final unpaid = loan.unpaidInterestAt(today);
    final total = loan.totalOutstandingAt(today);
    final rate = loan.rate.toStringAsFixed(loan.rate % 1 == 0 ? 0 : 2);
    final months = t.months;
    final start = t.startDate ?? t.firstDue;
    final trackedFrom = t.snapshotDate ?? start;
    bool sameDay(DateTime a, DateTime b) => DateUtils.isSameDay(a, b);
    final projectedEnd = schedule.lastOrNull?.due;
    final originalEndDiffers =
        t.maturityDate != null &&
        (loan.closed ||
            (projectedEnd != null && !sameDay(t.maturityDate!, projectedEnd)));
    final showBalance = !loan.closed && t.tracked && unpaid != 0;
    final knownZeroInterest =
        t.rateKnown &&
        t.rate == 0 &&
        loan.rate == 0 &&
        loan.events.every(
          (event) => event.rateAfter == null || event.rateAfter == 0,
        ) &&
        loan.interestPaid == 0 &&
        loan.futureInterest == 0 &&
        (!t.tracked || unpaid == 0);
    final earlierCostsMayBeMissing =
        t.paidBefore > 0 ||
        t.openingBalance < t.principal ||
        (t.tracked && !sameDay(trackedFrom, start));
    final costTitle = earlierCostsMayBeMissing
        ? (loan.closed ? 'Known loan cost' : 'Known loan cost (est.)')
        : (loan.closed ? 'Total loan cost' : 'Total loan cost (est.)');
    // The lifetime total must not be confused with the remaining instalments.
    // Existing-loan snapshots can omit earlier interest or fees, even when
    // the remaining schedule is known. Qualify that total rather than
    // inventing historical amounts.
    final repayableKnown =
        knownZeroInterest || loan.closed || schedule.isNotEmpty;
    final repayablePartial = earlierCostsMayBeMissing;
    final repayableEstimated = !loan.closed && !knownZeroInterest;
    final repayableLabel = repayablePartial && repayableKnown
        ? 'Known repayable'
        : 'Total repayable';
    final repayableCaption = !repayableKnown
        ? 'Interest and fees cannot be fully estimated'
        : repayablePartial
        ? '${repayableEstimated ? 'Est. \u00b7 ' : ''}Based on recorded data'
        : '${repayableEstimated ? 'Est. \u00b7 ' : ''}Principal, interest and fees';
    final costFacts = <DetailFact>[];
    if (knownZeroInterest) {
      costFacts.add(
        DetailFact(
          earlierCostsMayBeMissing ? 'Known loan cost' : 'Total loan cost',
          money(loan.charges),
          emphasized: true,
          caption: earlierCostsMayBeMissing
              ? (loan.charges == 0 ? 'No recorded costs' : 'Recorded fees only')
              : loan.charges == 0
              ? 'No interest or fees'
              : 'Fees and charges only',
        ),
      );
    } else {
      if (loan.interestPaid > 0)
        costFacts.add(DetailFact('Interest paid', money(loan.interestPaid)));
      if (!loan.closed && schedule.isNotEmpty && loan.futureInterest > 0)
        costFacts.add(
          DetailFact(
            'Future interest (est.)',
            money(loan.futureInterest),
            caption: unpaid != null && unpaid > 0 ? 'After today' : null,
          ),
        );
      if (loan.charges > 0)
        costFacts.add(DetailFact('Fees and charges', money(loan.charges)));
      final costKnown = loan.closed || schedule.isNotEmpty;
      final componentCount = costFacts.length + ((unpaid ?? 0) > 0 ? 1 : 0);
      final onlyCost =
          costKnown && componentCount == 1 && costFacts.length == 1;
      if (onlyCost) {
        final caption = costFacts.single.label;
        costFacts.clear();
        costFacts.add(
          DetailFact(
            costTitle,
            money(loan.totalCost),
            emphasized: true,
            caption: earlierCostsMayBeMissing
                ? 'Based on recorded data'
                : '$caption only',
          ),
        );
      } else {
        costFacts.add(
          DetailFact(
            costTitle,
            costKnown ? money(loan.totalCost) : 'Not projected',
            emphasized: costKnown,
            quiet: !costKnown,
            caption: costKnown
                ? (earlierCostsMayBeMissing
                      ? 'Based on recorded data'
                      : 'Interest and fees only')
                : 'Remaining interest cannot be estimated',
          ),
        );
      }
    }
    Widget section(String title, List<DetailFact> facts) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 20, 4, 8),
          child: Text(title, style: Theme.of(context).textTheme.titleSmall),
        ),
        DetailFacts(facts: facts),
      ],
    );
    return [
      section('Loan terms', [
        DetailFact(
          t.startDate == null ? 'First tracked due date' : 'Start date',
          loanDate(start),
        ),
        DetailFact(
          loan.events.any((e) => e.rateAfter != null)
              ? 'Current annual rate'
              : 'Annual interest rate',
          !loan.currentRateKnown
              ? 'Unknown'
              : loan.rate == 0
              ? 'None'
              : '$rate%',
          quiet: !loan.currentRateKnown,
        ),
        if (months > 0)
          DetailFact(
            'Original term',
            months % 12 == 0
                ? '${months ~/ 12} ${months == 12 ? 'year' : 'years'}'
                : '$months months',
            caption: originalEndDiffers
                ? 'Original end: ${loanDate(t.maturityDate!)}'
                : null,
          ),
        if (loan.closed && months == 0 && t.maturityDate != null)
          DetailFact('Original end', loanDate(t.maturityDate!)),
        DetailFact(
          repayableLabel,
          repayableKnown
              ? money(t.principal + loan.totalCost)
              : 'Not projected',
          emphasized: repayableKnown,
          quiet: !repayableKnown,
          caption: repayableCaption,
        ),
        if (loan.closed && t.mode.amortises)
          DetailFact('Last monthly EMI', money(loan.emi)),
        if (loan.closed)
          DetailFact(
            'Paid from',
            widget.store.accountStore.byId(loan.accountId)?.name ?? 'Not set',
          ),
        if (t.tracked && t.openingBalance != t.principal)
          DetailFact(
            'Opening balance',
            money(t.openingBalance),
            caption: 'As of ${loanDate(trackedFrom)}',
          )
        else if (t.tracked && !sameDay(trackedFrom, start))
          DetailFact('Tracked from', loanDate(trackedFrom)),
        if (t.tracked && t.openingInterest != null && t.openingInterest! > 0)
          DetailFact('Opening interest', money(t.openingInterest!)),
      ]),
      section('Interest & fees', costFacts),
      if (showBalance)
        section('Outstanding today', [
          DetailFact('Principal remaining', money(loan.outstanding)),
          DetailFact(
            'Accrued interest (est.)',
            unpaid == null ? 'Unknown' : money(unpaid),
            quiet: unpaid == null,
          ),
          DetailFact(
            'Total outstanding (est.)',
            total == null ? 'Unknown' : money(total),
            emphasized: total != null,
            quiet: total == null,
            caption: total == null ? 'Interest not confirmed' : null,
          ),
        ]),
      const SizedBox(height: 20),
    ];
  }

  List<Widget> _historyRows(Loan loan) {
    final events = [...loan.events]
      ..sort((a, b) {
        final date = b.date.compareTo(a.date);
        return date == 0 ? b.id.compareTo(a.id) : date;
      });
    final rows = <Widget>[
      if (loan.terms.paidBefore > 0)
        LoanNote(
          '${loan.terms.paidBefore} earlier payments are in the opening balance. Their details weren’t imported.',
        ),
      if (events.isEmpty)
        const _LoanEmpty(
          icon: Icons.receipt_long_outlined,
          title: 'No payments recorded yet',
          message:
              'Record a payment to see its amount, account and breakdown here.',
        ),
    ];
    String money(int n) => loanMoney(loan.terms, n);
    // Payments are numbered as they happened, the first one as 1.
    final paidEvents = events
        .where((e) => e.kind != LoanEventKind.rateChange)
        .toList()
        .reversed
        .toList();
    final serial = {for (final (i, e) in paidEvents.indexed) e.id: i + 1};
    // The principal still owed once each payment was made.
    var owed = loan.terms.openingBalance;
    final left = <int, int>{};
    for (final e in paidEvents) {
      owed -= e.principal;
      left[e.id] = owed;
    }
    final months = <String, List<LoanEvent>>{};
    for (final event in events) {
      months
          .putIfAbsent(DateFormat('MMMM yyyy').format(event.date), () => [])
          .add(event);
    }
    for (final MapEntry(key: heading, value: items) in months.entries) {
      // What is still owed at the end of the month: after its latest payment.
      final latest = items
          .where((e) => e.kind != LoanEventKind.rateChange)
          .firstOrNull;
      rows.add(
        _ListHeading(
          heading,
          trailing: latest == null ? null : '${money(left[latest.id]!)} left',
        ),
      );
      final tiles = <Widget>[];
      for (final (i, event) in items.indexed) {
        final rateChange = event.kind == LoanEventKind.rateChange;
        tiles.add(
          _LoanEntryRow(
            icon: switch (event.kind) {
              LoanEventKind.rateChange =>
                event.repaymentRevision
                    ? Icons.tune_rounded
                    : Icons.percent_rounded,
              _ => null,
            },
            number: serial[event.id],
            tone: rateChange ? _RowTone.accent : _RowTone.settled,
            title: switch (event.kind) {
              LoanEventKind.emi => '${loan.terms.mode.paymentNoun} paid',
              LoanEventKind.partPayment => 'Part-payment',
              LoanEventKind.rateChange =>
                event.repaymentRevision
                    ? 'Repayment terms changed'
                    : 'Interest rate changed',
              LoanEventKind.closure => 'Loan closed',
            },
            subtitle: [
              DateFormat('d MMM').format(event.date),
              ?event.accountName,
              if (event.offLedger) 'Loan only',
            ].join(' · '),
            amount: rateChange
                ? event.repaymentRevision && event.emiAfter != null
                      ? money(event.emiAfter!)
                      : event.rateAfter != null
                      ? '${event.rateAfter}% p.a.'
                      : event.nextDueAfter != null
                      ? loanDate(event.nextDueAfter!)
                      : 'Updated'
                : money(event.amount),
            caption: rateChange
                ? event.repaymentRevision
                      ? event.nextDueAfter != null
                            ? 'Next due ${loanDate(event.nextDueAfter!)}'
                            : 'No payment'
                      : loan.terms.mode.amortises && event.emiAfter != null
                      ? 'EMI ${money(event.emiAfter!)}'
                      : null
                : event.interest > 0
                ? '${money(event.interest)} interest'
                : null,
            first: i == 0,
            last: i == items.length - 1,
            onTap: () => rateChange
                ? _showRateChange(loan, event)
                : _showSplit(
                    loan,
                    'Payment details',
                    event.principal,
                    event.interest,
                    event.fee,
                    date: event.date,
                    account: event.accountName,
                    description: switch (event.kind) {
                      LoanEventKind.emi =>
                        '${loan.terms.mode.paymentNoun} paid',
                      LoanEventKind.partPayment => 'Part-payment made',
                      LoanEventKind.closure => 'Final payment',
                      LoanEventKind.rateChange => 'Rate change',
                    },
                    event: event,
                    balance: event.principalBefore == null
                        ? left[event.id]
                        : event.principalBefore! - event.principal,
                  ),
          ),
        );
      }
      rows.add(_entryGroup(tiles));
    }
    if (paidEvents.isNotEmpty) {
      rows.add(
        const Padding(
          padding: EdgeInsets.only(top: 12),
          child: LoanNote(
            'Numbers count your payments from the first. “Left” by each '
            'month is the principal still owed at its end, so interest and '
            'fees aren’t in it. Tap a payment to see them.',
          ),
        ),
      );
    }
    return rows;
  }

  Future<void> _showRateChange(
    Loan loan,
    LoanEvent event,
  ) => showAdaptiveSheet<void>(
    context,
    builder: (context) => SheetPage(
      header: SheetHeader(
        event.repaymentRevision ? 'Repayment terms changed' : 'Rate change',
        trailing: CloseButton(onPressed: () => Navigator.pop(context)),
      ),
      body: Column(
        children: [
          LoanIdentity(loan),
          LoanSection(
            children: [
              LoanValue('Effective date', loanDate(event.date)),
              if (event.rateAfter != null)
                LoanValue('Interest rate', '${event.rateAfter}% p.a.'),
              if (event.nextDueAfter != null)
                LoanValue(
                  'Revised next payment date',
                  loanDate(event.nextDueAfter!),
                ),
              if (event.remainingMonthsAfter != null)
                LoanValue(
                  'Revised remaining months',
                  '${event.remainingMonthsAfter}',
                ),
              if (loan.terms.mode.amortises && event.emiAfter != null)
                LoanValue(
                  'Revised EMI',
                  loanMoney(loan.terms, event.emiAfter!),
                ),
              const LoanNote(
                'This updates the repayment schedule. No payment was recorded.',
              ),
            ],
          ),
        ],
      ),
    ),
  );

  Widget _closureSummary(Loan loan) {
    if (loan.terms.tracked) {
      return const Text(
        'Principal and interest settled.',
        textAlign: TextAlign.center,
      );
    }
    final baseline = loanSchedule(
      principal: loan.terms.openingBalance,
      rate: loan.terms.rate,
      emi: loan.terms.emi,
      first: loan.terms.firstDue,
      day: loan.terms.day,
      mode: loan.terms.mode,
      months: loan.terms.remainingMonths,
    ).fold(0, (n, r) => n + r.interest);
    final savings = baseline - loan.interestPaid;
    return Text(
      savings > 0
          ? 'You saved ${loanMoney(loan.terms, savings)} interest compared with the opening schedule.'
          : 'All principal repaid.',
      textAlign: TextAlign.center,
    );
  }

  /// A run of entries as one card. Glassy and Aurora draw it like every other
  /// card on the page; Simple keeps each entry's own surface.
  Widget _entryGroup(List<Widget> tiles) => usesGlass(context)
      ? MoneyCard(
          padding: EdgeInsets.zero,
          child: Column(children: [for (final tile in tiles) tile]),
        )
      : Column(children: tiles);

  List<Widget> _scheduleRows(Loan loan) {
    String installment(int number) =>
        loan.terms.mode.amortises ? 'EMI $number' : 'Payment $number';
    String money(int n) => loanMoney(loan.terms, n);
    final upcoming = loan.schedule;
    return [
      if (loan.closed)
        const _LoanEmpty(
          icon: Icons.check_circle_outline_rounded,
          title: 'All principal repaid',
          message: 'There are no upcoming payments.',
        ),
      if (!loan.closed && upcoming.isEmpty)
        const LoanNote(
          'No schedule for these terms. Your payments show in History.',
        ),
      if (!loan.closed && upcoming.isNotEmpty)
        const LoanNote(
          'Estimated at your current rate. Tap a payment for details.',
        ),
      if (loan.terms.paidBefore > 0)
        LoanNote(
          '${loan.terms.paidBefore} earlier payments are in the opening balance. Their split wasn’t imported.',
        ),
      if (upcoming.isNotEmpty)
        _ListHeading(
          'Upcoming · ${upcoming.length}',
          trailing: money(upcoming.fold(0, (n, r) => n + r.amount)),
        ),
      if (upcoming.isNotEmpty)
        _entryGroup([
          for (final (i, row) in upcoming.indexed)
            _LoanEntryRow(
              icon: i == 0 ? Icons.schedule_rounded : Icons.event_outlined,
              tone: i == 0 ? _RowTone.accent : _RowTone.neutral,
              title: installment(row.number),
              badge: i == 0 ? 'Next' : null,
              subtitle: 'Due ${loanDate(row.due)}',
              amount: money(row.amount),
              caption: '${money(row.balance)} left',
              first: i == 0,
              last: i == upcoming.length - 1,
              onTap: () => _showSplit(
                loan,
                installment(row.number),
                row.principal,
                row.interest,
                0,
                date: row.due,
                balance: row.balance,
                estimated: true,
              ),
            ),
        ]),
    ];
  }

  Future<void> _showSplit(
    Loan loan,
    String title,
    int principal,
    int interest,
    int fee, {
    DateTime? date,
    String? account,
    String? description,
    int? balance,
    LoanEvent? event,
    bool estimated = false,
  }) async {
    await showAdaptiveSheet<void>(
      context,
      builder: (context) => SheetPage(
        header: SheetHeader(
          title,
          trailing: CloseButton(onPressed: () => Navigator.pop(context)),
        ),
        body: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            LoanIdentity(loan),
            LoanPaymentDetailsCard(
              loan: loan,
              principal: principal,
              interest: interest,
              fee: fee,
              date: date,
              account: account,
              description: description,
              balanceAfter: balance,
              event: event,
              estimated: estimated,
            ),
            if (estimated)
              const LoanNote(
                'Estimated at today’s rate. Your lender’s amount may differ.',
              ),
          ],
        ),
      ),
    );
  }
}

class _ListHeading extends StatelessWidget {
  const _ListHeading(this.title, {this.trailing});
  final String title;
  final String? trailing;
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 12, 4, 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Expanded(child: Text(title, style: theme.textTheme.titleSmall)),
          if (trailing != null) ...[
            const SizedBox(width: 12),
            Text(trailing!, style: theme.textTheme.bodySmall),
          ],
        ],
      ),
    );
  }
}

/// History / Schedule switch, pinned under the header while the lists scroll.
class _ActivityTabsHeader extends SliverPersistentHeaderDelegate {
  _ActivityTabsHeader({
    required this.controller,
    required this.background,
    required this.textScaler,
  });
  final TabController controller;
  final Color background;
  final TextScaler textScaler;

  @override
  double get minExtent => textScaler.scale(18) + 34;
  @override
  double get maxExtent => minExtent;

  @override
  Widget build(BuildContext context, double shrinkOffset, bool overlaps) =>
      SizedBox(
        height: maxExtent,
        child: ColoredBox(
          color: background,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(18, 8, 18, 8),
            child: Center(
              child: SegmentedPillTabBar(
                controller: controller,
                labels: const ['History', 'Schedule'],
                icons: const [
                  Icons.history_rounded,
                  Icons.calendar_month_outlined,
                ],
              ),
            ),
          ),
        ),
      );

  @override
  bool shouldRebuild(_ActivityTabsHeader old) =>
      old.controller != controller ||
      old.background != background ||
      old.textScaler != textScaler;
}

class _ActivityList extends StatelessWidget {
  const _ActivityList({required this.name, required this.rows});
  final String name;
  final List<Widget> rows;

  @override
  Widget build(BuildContext context) => CustomScrollView(
    key: PageStorageKey(name),
    slivers: [
      SliverOverlapInjector(
        handle: NestedScrollView.sliverOverlapAbsorberHandleFor(context),
      ),
      SliverPadding(
        padding: const EdgeInsets.fromLTRB(18, 4, 18, 32),
        sliver: SliverList.builder(
          itemCount: rows.length,
          itemBuilder: (_, index) => rows[index],
        ),
      ),
    ],
  );
}

class _LoanEmpty extends StatelessWidget {
  const _LoanEmpty({
    required this.icon,
    required this.title,
    required this.message,
  });
  final IconData icon;
  final String title, message;
  @override
  Widget build(BuildContext context) => LoanSection(
    children: [
      const SizedBox(height: 10),
      Icon(icon, size: 32, color: SheetColors.of(context).muted),
      const SizedBox(height: 14),
      Text(
        title,
        textAlign: TextAlign.center,
        style: Theme.of(context).textTheme.titleMedium,
      ),
      const SizedBox(height: 8),
      Text(
        message,
        textAlign: TextAlign.center,
        style: Theme.of(context).textTheme.bodySmall?.copyWith(height: 1.5),
      ),
      const SizedBox(height: 10),
    ],
  );
}

enum _RowTone { settled, accent, neutral }

/// One row of a grouped card; [first] and [last] round the card's corners.
///
/// A thin adapter over [DetailHistoryTile], so a loan payment reads exactly
/// like a recurring payment charge or a debt repayment does.
class _LoanEntryRow extends StatelessWidget {
  const _LoanEntryRow({
    this.icon,
    this.number,
    required this.tone,
    required this.title,
    required this.subtitle,
    required this.amount,
    required this.onTap,
    required this.first,
    required this.last,
    this.caption,
    this.badge,
  });
  final IconData? icon;

  /// Shown in place of [icon] when set.
  final int? number;
  final _RowTone tone;
  final String title, subtitle, amount;
  final String? caption, badge;
  final VoidCallback onTap;
  final bool first, last;

  @override
  Widget build(BuildContext context) {
    final colors = SheetColors.of(context);
    final color = switch (tone) {
      _RowTone.settled => colors.income,
      _RowTone.accent => colors.primary,
      _RowTone.neutral => colors.muted,
    };
    return DetailHistoryTile(
      DetailEntry(
        leading: number != null
            ? DetailIconTile.number(number!, color: color)
            : DetailIconTile(icon!, color: color),
        title: title,
        caption: subtitle,
        badge: badge,
        amount: amount,
        amountCaption: caption,
        onTap: onTap,
      ),
      grouped: !usesGlass(context),
      first: first,
      last: last,
    );
  }
}
