import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../data/repositories/home_repository.dart';
import '../../../data/repositories/savings_goal_repository.dart';
import '../../components/private_amount.dart';
import '../../components/money_amount_text.dart';
import '../savings_goals/savings_goals_screen.dart';
import '../../../domain/account.dart';
import '../../../domain/category.dart';
import '../../../domain/transaction.dart';
import '../../../state/account_store.dart';
import '../../../state/category_store.dart';
import '../../../state/transaction_store.dart';
import '../../components/account_balance_card.dart';
import '../../components/account_flow_metric.dart';
import '../../components/account_tile.dart';
import '../../components/category_ranking_list.dart';
import '../../components/charts/charts.dart';
import '../../components/common.dart';
import '../../components/feature_page.dart';
import '../../components/glass_surface.dart';
import '../../components/segmented_pill.dart';
import '../../components/transactions/filter_sheets.dart';
import '../../components/transactions/period.dart';
import '../../components/transactions/period_pager.dart';
import '../../transactions/transaction_sheet.dart';
import '../../transactions/transactions_screen.dart';
import 'edit_account_screen.dart';

/// One category's share of the account's money in or out.
class _Slice {
  _Slice(this.id, this.name, this.icon);
  final int id;
  final String name;
  final String? icon;
  int amount = 0, count = 0;
}

/// One account at a glance: its balance, where its money went or came from
/// by category, and the way into its full transaction list.
class AccountOverviewScreen extends StatefulWidget {
  const AccountOverviewScreen({
    super.key,
    required this.accountId,
    required this.accountStore,
    required this.categoryStore,
    required this.transactionStore,
  });
  final int accountId;
  final AccountStore accountStore;
  final CategoryStore categoryStore;
  final TransactionStore transactionStore;

  @override
  State<AccountOverviewScreen> createState() => _AccountOverviewScreenState();
}

class _AccountOverviewScreenState extends State<AccountOverviewScreen> {
  /// The time range ribbon is the Transactions screen's own: swipe between
  /// periods, or tap the selected one to pick another kind of range. Always
  /// opens on the current month, whatever was last chosen elsewhere.
  final _period = PeriodController();
  TransactionType tab = TransactionType.expense;

  late final Listenable stores = Listenable.merge([
    widget.accountStore,
    widget.categoryStore,
    widget.transactionStore,
  ]);

  late final _goals = SavingsGoalRepository(
    widget.accountStore.repository.database,
  );
  Future<({int reserved, int available, int shortfall, int count})>?
  _allocation;
  @override
  void initState() {
    super.initState();
    widget.accountStore.addListener(_refreshAllocation);
    _refreshAllocation();
  }

  void _refreshAllocation() {
    final account = _account;
    if (mounted && account != null)
      setState(() {
        _allocation = _goals.allocationFor(account);
      });
  }

  @override
  void dispose() {
    widget.accountStore.removeListener(_refreshAllocation);
    _period.dispose();
    super.dispose();
  }

  /// Slides to this account's transactions over the period on screen. Back
  /// returns here, as the page is pushed on top of this one.
  void _seeTransactions(
    Account account, {
    int? categoryId,
    TransactionType? type,
  }) => Navigator.of(context).push(
    FeatureRoute<void>(
      // GlassPage paints the theme's background (Aurora, glass or plain);
      // a bare Scaffold would leave it black.
      GlassPage(
        child: Scaffold(
          body: TransactionsScreen(
            initialAccountId: account.id,
            initialPeriod: _period,
            initialCategoryId: categoryId,
            initialType: type,
            accountStore: widget.accountStore,
            categoryStore: widget.categoryStore,
            transactionStore: widget.transactionStore,
            onAddTransaction: () => showAddTransactionSheet(
              context,
              accountStore: widget.accountStore,
              categoryStore: widget.categoryStore,
              transactionStore: widget.transactionStore,
            ),
          ),
        ),
      ),
    ),
  );

  Account? get _account {
    for (final a in widget.accountStore.allAccounts) {
      if (a.id == widget.accountId) return a;
    }
    return null;
  }

  /// Categories by id, with each subcategory rolled into its parent the way
  /// Home's spending card does.
  List<_Slice> _slices(
    Account account,
    TransactionType type,
    DateTimeRange range,
  ) {
    final byId = {for (final c in widget.categoryStore.categories) c.id: c};
    final slices = <int, _Slice>{};
    for (final t in widget.transactionStore.transactions) {
      final day = DateUtils.dateOnly(t.date);
      if (t.type != type ||
          t.isBalanceAdjustment ||
          t.accountId != account.id ||
          day.isBefore(range.start) ||
          day.isAfter(range.end)) {
        continue;
      }
      Category? category = byId[t.categoryId];
      if (category?.parentId case final parent?) {
        category = byId[parent] ?? category;
      }
      final slice = slices.putIfAbsent(
        category?.id ?? 0,
        () => _Slice(
          category?.id ?? 0,
          category?.isDebtLoan == true && category?.name == 'Repayment'
              ? 'Paid back'
              : category?.name ?? 'Uncategorized',
          category?.icon,
        ),
      );
      slice
        ..amount += t.amountMinor
        ..count += 1;
    }
    return slices.values.toList()..sort((a, b) => b.amount.compareTo(a.amount));
  }

  void _edit(Account account) => Navigator.of(context).push(
    FeatureRoute<void>(
      EditAccountScreen(
        store: widget.accountStore,
        account: account,
        transactionStore: widget.transactionStore,
      ),
    ),
  );

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: stores,
    builder: (context, _) {
      final account = _account;
      if (account == null) {
        return const FeaturePage(
          title: 'Account',
          child: Center(child: Text('This account no longer exists.')),
        );
      }
      String money(int minor) => formatAccountMoney(
        minor,
        digits: account.digits,
        currency: account.currency,
      );
      return FeaturePage(
        title: 'Account summary',
        actions: [
          IconButton(
            tooltip: 'Edit account',
            icon: const Icon(Icons.edit_outlined),
            onPressed: () => _edit(account),
          ),
        ],
        // The account card scrolls away with the page; the period ribbon, which
        // heads the body, stops just under the header and stays there.
        child: Stack(
          children: [
            Positioned.fill(
              child: NestedScrollView(
                headerSliverBuilder: (context, _) => [
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(18, 12, 18, 8),
                      child: AccountBalanceCard(
                        account: account,
                        title: account.name,
                        detail: accountDetailLine(account),
                        balance: account.balanceMinor,
                        balanceLabel: '${account.name} balance',
                        currency: (account.currency, account.digits),
                        format: money,
                      ),
                    ),
                  ),
                  SliverToBoxAdapter(
                    child: FutureBuilder(
                      future: _allocation,
                      builder: (context, snapshot) {
                        final value = snapshot.data;
                        if (value == null || value.count == 0)
                          return const SizedBox.shrink();
                        Widget line(String label, int amount) => Row(
                          children: [
                            Expanded(child: Text(label)),
                            Expanded(
                              child: Align(
                                alignment: Alignment.centerRight,
                                child: PrivateAmount(
                                  label: label,
                                  height: 34,
                                  alignment: Alignment.centerRight,
                                  child: MoneyAmountText(money(amount)),
                                ),
                              ),
                            ),
                          ],
                        );
                        return Padding(
                          padding: const EdgeInsets.fromLTRB(18, 0, 18, 10),
                          child: MoneyCard(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                line('Set aside for goals', value.reserved),
                                line('Available to spend', value.available),
                                if (value.shortfall > 0)
                                  line('Shortfall', value.shortfall),
                                TextButton(
                                  onPressed: () async {
                                    await Navigator.of(context).push(
                                      FeatureRoute<void>(
                                        SavingsGoalsScreen(
                                          accounts: widget.accountStore,
                                          repository: _goals,
                                        ),
                                      ),
                                    );
                                    if (mounted) _refreshAllocation();
                                  },
                                  child: const Text('Manage savings goals'),
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                ],
                body: PeriodPager(
                  controller: _period,
                  onSelectRange: () => pickPeriod(context, _period),
                  pageBuilder: (context, anchor) =>
                      _page(context, account, _period.rangeAt(anchor), money),
                ),
              ),
            ),
            // Keep the wallpaper/theme visible behind the pinned action.
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(18, 24, 18, 6),
                child: FilledButton.icon(
                  style: FilledButton.styleFrom(
                    minimumSize: const Size.fromHeight(50),
                    shape: const StadiumBorder(),
                  ),
                  onPressed: () => _seeTransactions(account),
                  icon: const Icon(Icons.receipt_long_outlined, size: 20),
                  label: const Text('See all transactions'),
                ),
              ),
            ),
          ],
        ),
      );
    },
  );

  /// What happened in [range]: totals, then the category breakdown.
  Widget _page(
    BuildContext context,
    Account account,
    DateTimeRange range,
    String Function(int) money,
  ) {
    final expenses = _slices(account, TransactionType.expense, range);
    final incomes = _slices(account, TransactionType.income, range);
    final shown = tab == TransactionType.expense ? expenses : incomes;
    int total(List<_Slice> s) => s.fold(0, (sum, x) => sum + x.amount);
    final palette = ChartPalette.of(context);
    final when = _period.kind == PeriodKind.all ? 'yet' : 'in this period';
    return LayoutBuilder(
      builder: (context, box) => ListView(
        padding: EdgeInsets.fromLTRB(18, 8, 18, 96),
        children: [
          MoneyCard(
            padding: const EdgeInsets.all(10),
            child: Row(
              children: [
                Expanded(
                  child: AccountFlowMetric(
                    label: 'Spent',
                    icon: Icons.arrow_upward_rounded,
                    color: palette.expense,
                    value: money(total(expenses)),
                    prominent: true,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: AccountFlowMetric(
                    label: 'Received',
                    icon: Icons.arrow_downward_rounded,
                    color: palette.income,
                    value: money(total(incomes)),
                    alignEnd: true,
                    prominent: true,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          // A bare account's card fills the page down to the button, so it
          // isn't a small card floating above empty space; one with a chart
          // is as tall as its chart.
          ConstrainedBox(
            constraints: BoxConstraints(
              minHeight: total(shown) <= 0
                  ? math.max(0, box.maxHeight - 197)
                  : 0,
            ),
            child: MoneyCard(
              padding: EdgeInsets.zero,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 20, 20, 0),
                    child: SegmentedPill<TransactionType>(
                      segments: [
                        PillSegment(
                          TransactionType.expense,
                          'Expense',
                          icon: Icons.arrow_upward_rounded,
                          tone: palette.expense,
                        ),
                        PillSegment(
                          TransactionType.income,
                          'Income',
                          icon: Icons.arrow_downward_rounded,
                          tone: palette.income,
                        ),
                      ],
                      value: tab,
                      onChanged: (value) => setState(() => tab = value),
                    ),
                  ),
                  const SizedBox(height: 16),
                  _Breakdown(
                    key: ValueKey((tab, range)),
                    slices: shown,
                    onCategoryTap: (id) =>
                        _seeTransactions(account, categoryId: id, type: tab),
                    total: total(shown),
                    money: money,
                    noun: tab == TransactionType.expense
                        ? 'spending'
                        : 'income',
                    empty: tab == TransactionType.expense
                        ? 'Nothing spent from this account $when.'
                        : 'Nothing received in this account $when.',
                  ),
                  const SizedBox(height: 16),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// The donut and its ranked category rows.
class _Breakdown extends StatelessWidget {
  const _Breakdown({
    super.key,
    required this.slices,
    required this.total,
    required this.money,
    required this.noun,
    required this.empty,
    required this.onCategoryTap,
  });
  final List<_Slice> slices;
  final int total;
  final String Function(int) money;
  final String noun, empty;
  final ValueChanged<int> onCategoryTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    if (slices.isEmpty || total <= 0) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 28),
        child: Text(
          empty,
          textAlign: TextAlign.center,
          style: theme.textTheme.bodyMedium?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: CategoryDonut(
            categories: [
              for (final s in slices)
                (name: s.name, icon: s.icon, amount: s.amount),
            ],
            total: total,
            money: money,
            caption: noun == 'spending' ? 'spent' : 'received',
          ),
        ),
        const SizedBox(height: 8),
        CategoryRankingList(
          categories: <CategorySpend>[
            for (final s in slices)
              (
                id: s.id,
                name: s.name,
                icon: s.icon,
                amount: s.amount,
                count: s.count,
              ),
          ],
          total: total,
          format: money,
          onTap: (category) => onCategoryTap(category.id),
        ),
      ],
    );
  }
}
