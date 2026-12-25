import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../data/repositories/home_repository.dart';
import '../../data/repositories/loan_repository.dart';
import '../../domain/loan.dart';
import '../../domain/account.dart';
import '../../domain/category.dart';
import '../../domain/transaction.dart';
import '../../domain/currency_scope.dart';
import '../../state/account_store.dart';
import '../../state/category_store.dart';
import '../../state/debt_store.dart';
import '../../state/loan_store.dart';
import '../../state/main_currency_controller.dart';
import '../../state/recurring_payment_store.dart';
import '../../state/transaction_store.dart';
import '../budgets/budget_widgets.dart';
import '../components/app_back_button.dart';
import '../components/category_ranking_list.dart';
import '../components/choice_list_sheet.dart';
import '../components/common.dart';
import '../components/empty_state.dart';
import '../components/feature_page.dart';
import '../components/glass_surface.dart';
import '../components/money_text.dart';
import '../components/month_picker_popup.dart';
import '../components/skeleton.dart';
import '../components/tab_header.dart';
import '../transactions/transaction_sheet.dart';
import '../transactions/transactions_screen.dart';

/// A month's spending ranked by category, laid out like the Budgets tab. A
/// category opens its transactions.
class TopCategoriesScreen extends StatefulWidget {
  const TopCategoriesScreen({
    super.key,
    required this.accountStore,
    required this.categoryStore,
    required this.transactionStore,
    required this.initialMonth,
    required this.initialScope,
    this.incoming = false,
    this.loanStore,
    this.debtStore,
    this.recurringPaymentStore,
  });
  final AccountStore accountStore;
  final CategoryStore categoryStore;
  final TransactionStore transactionStore;
  final LoanStore? loanStore;
  final DebtStore? debtStore;
  final RecurringPaymentStore? recurringPaymentStore;

  /// The month and currency Home was showing.
  final DateTime initialMonth;
  final CurrencyScope initialScope;
  final bool incoming;

  @override
  State<TopCategoriesScreen> createState() => _TopCategoriesScreenState();
}

class _TopCategoriesScreenState extends State<TopCategoriesScreen> {
  late DateTime month = widget.initialMonth;
  late CurrencyScope scope = widget.initialScope;
  HomeSummary? summary;
  List<CategorySpend> debts = const [], loans = const [];
  String? error;
  int generation = 0;
  final _monthAnchor = GlobalKey();
  bool _pickingMonth = false;
  late final Listenable stores = Listenable.merge([
    widget.accountStore,
    widget.categoryStore,
    widget.transactionStore,
  ]);

  List<SingleCurrency> get currencies => widget.accountStore.accounts
      .map((a) => SingleCurrency(a.currency, a.digits))
      .toSet()
      .toList();

  String amount(int value) =>
      '${scope is CombinedCurrency ? '≈ ' : ''}'
      '${formatAccountMoney(value, currency: scope.code, digits: scope.digits)}';

  @override
  void initState() {
    super.initState();
    stores.addListener(_reload);
    _reload();
  }

  @override
  void dispose() {
    generation++;
    stores.removeListener(_reload);
    super.dispose();
  }

  Future<void> _reload() async {
    if (!mounted) return;
    final request = ++generation;
    if (widget.accountStore.loading ||
        widget.categoryStore.loading ||
        widget.transactionStore.loading) {
      return;
    }
    try {
      final repository = HomeRepository(
        widget.transactionStore.repository.database,
      );
      final shown = scope;
      final result = await repository.loadScope(month, shown);
      final sections = widget.incoming
          ? <List<CategorySpend>>[[], []]
          : await Future.wait([
              repository.debtPayments(month, shown),
              repository.loanPayments(month, shown),
            ]);
      if (!mounted || request != generation) return;
      setState(() {
        summary = result;
        debts = sections[0];
        loans = sections[1];
        error = null;
      });
    } catch (_) {
      if (!mounted || request != generation) return;
      setState(() => error = 'Your spending could not be loaded.');
    }
  }

  Future<void> _retry() async {
    await Future.wait([
      widget.accountStore.load(),
      widget.categoryStore.load(),
      widget.transactionStore.load(),
    ]);
    await _reload();
  }

  Future<void> _pickCurrency() async {
    final combined =
        MainCurrencyScope.maybeOf(context)?.combined ??
        (widget.initialScope is CombinedCurrency ? widget.initialScope : null);
    final picked = await showChoiceListSheet<CurrencyScope>(
      context,
      title: widget.incoming ? 'Income currency' : 'Spending currency',
      selected: scope,
      items: [
        for (final option in <CurrencyScope>[?combined, ...currencies])
          ChoiceItem<CurrencyScope>(
            value: option,
            icon: const Icon(Icons.account_balance_wallet_outlined, size: 20),
            label: _scopeLabel(option),
          ),
      ],
    );
    if (picked == null || picked == scope || !mounted) return;
    setState(() => scope = picked);
    _reload();
  }

  String _scopeLabel(CurrencyScope option) =>
      option is CombinedCurrency ? 'All accounts' : '${option.code} accounts';

  Future<void> _pickMonth() async {
    if (_pickingMonth) return;
    setState(() => _pickingMonth = true);
    final picked = await showMonthPickerPopup(
      context,
      anchorKey: _monthAnchor,
      initialMonth: month,
      alignRight: true,
    );
    if (!mounted) return;
    setState(() => _pickingMonth = false);
    if (picked != null) {
      month = DateTime(picked.year, picked.month);
      _reload();
    }
  }

  /// Slides to this category's expenses for the month on screen. Back
  /// returns here, as the page is pushed on top of this one.
  void _openCategory(CategorySpend category) =>
      _openTransactions(categoryId: category.id);

  Future<void> _openLoan(CategorySpend row) async {
    final loan =
        widget.loanStore?.byId(row.id) ??
        (await LoanRepository(
          widget.transactionStore.repository.database,
        ).load()).where((l) => l.id == row.id).firstOrNull;
    if (mounted && loan != null) _openTransactions(loan: loan);
  }

  void _openTransactions({int? categoryId, Loan? loan}) {
    final shown = scope;
    Navigator.of(context).push(
      FeatureRoute<void>(
        // GlassPage paints the theme's background; a bare Scaffold would
        // leave it black.
        GlassPage(
          child: Scaffold(
            body: TransactionsScreen(
              initialMonth: month,
              initialCategoryId: categoryId,
              initialLoan: loan,
              initialType: widget.incoming
                  ? TransactionType.income
                  : TransactionType.expense,
              initialCurrency: shown is SingleCurrency
                  ? (shown.code, shown.digits)
                  : null,
              accountStore: widget.accountStore,
              categoryStore: widget.categoryStore,
              transactionStore: widget.transactionStore,
              loanStore: widget.loanStore,
              debtStore: widget.debtStore,
              recurringPaymentStore: widget.recurringPaymentStore,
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
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final current = summary;
    final empty =
        error == null &&
        current != null &&
        (widget.incoming ? current.incomeCategories : current.categories)
            .isEmpty &&
        debts.isEmpty &&
        loans.isEmpty;
    return FeaturePage(
      title: widget.incoming ? 'Top income' : 'Top expenses',
      // Stays put while the page scrolls under it.
      header: Padding(
        padding: const EdgeInsets.symmetric(horizontal: TabHeader.sideMargin),
        child: TabHeader(
          title: widget.incoming ? 'Top income' : 'Top expenses',
          leading: const AppBackButton(),
          trailing: GlassPillButton(
            key: _monthAnchor,
            onPressed: _pickMonth,
            semanticLabel: 'Month: ${DateFormat.yMMMM().format(month)}',
            label: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  DateFormat.yMMM().format(month),
                  maxLines: 1,
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(width: 4),
                Icon(
                  _pickingMonth
                      ? Icons.keyboard_arrow_up_rounded
                      : Icons.keyboard_arrow_down_rounded,
                  size: 18,
                  color: scheme.onSurfaceVariant,
                ),
              ],
            ),
          ),
        ),
      ),
      child: RefreshIndicator(
        onRefresh: _retry,
        child: CustomScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: [
            SliverPadding(
              padding: EdgeInsets.fromLTRB(
                TabHeader.sideMargin,
                4,
                TabHeader.sideMargin,
                empty ? 0 : 32,
              ),
              sliver: SliverList.list(
                children: [
                  if (currencies.length > 1)
                    Align(
                      alignment: Alignment.centerRight,
                      child: TextButton(
                        onPressed: _pickCurrency,
                        style: TextButton.styleFrom(
                          foregroundColor: scheme.onSurface,
                          padding: EdgeInsets.zero,
                          minimumSize: const Size(0, 36),
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              _scopeLabel(scope),
                              style: const TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            const SizedBox(width: 4),
                            Icon(
                              Icons.keyboard_arrow_down_rounded,
                              size: 18,
                              color: scheme.onSurfaceVariant,
                            ),
                          ],
                        ),
                      ),
                    ),
                  const SizedBox(height: 10),
                  if (error != null)
                    MoneyCard(
                      child: Column(
                        children: [
                          Text(error!),
                          TextButton(
                            onPressed: _retry,
                            child: const Text('Try again'),
                          ),
                        ],
                      ),
                    )
                  else if (current == null)
                    const SkeletonCards(cards: 2, rows: 2)
                  else if (!empty) ...[
                    _TotalCard(
                      summary: current,
                      format: amount,
                      incoming: widget.incoming,
                    ),
                    if ((widget.incoming
                            ? current.incomeCategories
                            : current.categories)
                        .isNotEmpty) ...[
                      const SizedBox(height: appCardGap),
                      _categoriesCard(current),
                    ],
                    if (loans.isNotEmpty) ..._loansSection(context),
                    if (debts.isNotEmpty) ..._debtsSection(context),
                  ],
                ],
              ),
            ),
            if (empty)
              SliverLayoutBuilder(
                builder: (context, constraints) => SliverToBoxAdapter(
                  child: SizedBox(
                    height:
                        (constraints.viewportMainAxisExtent -
                                constraints.precedingScrollExtent)
                            .clamp(0.0, double.infinity),
                    child: EmptyState(
                      icon: Icons.donut_large_rounded,
                      title: widget.incoming
                          ? 'No income added'
                          : 'No expenses added',
                      message:
                          '${widget.incoming ? 'Income' : 'Expenses'} you add for ${DateFormat.MMMM().format(month)} will show up here, by category.',
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _categoriesCard(HomeSummary current) => MoneyCard(
    padding: EdgeInsets.zero,
    child: CategoryRankingList(
      categories: widget.incoming
          ? current.incomeCategories
          : current.categories,
      total: widget.incoming ? current.income : current.spent,
      format: amount,
      onTap: _openCategory,
    ),
  );

  List<Widget> _loansSection(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return [
      Padding(
        padding: const EdgeInsets.fromLTRB(4, 22, 4, 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Loans & EMIs', style: text.titleMedium),
            const SizedBox(height: 2),
            Text('Already included in total spent', style: text.bodySmall),
          ],
        ),
      ),
      MoneyCard(
        padding: EdgeInsets.zero,
        child: CategoryRankingList(
          categories: loans,
          format: amount,
          onTap: _openLoan,
        ),
      ),
    ];
  }

  /// Money lent and debts paid back: it left an account, but isn't spending.
  List<Widget> _debtsSection(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return [
      Padding(
        padding: const EdgeInsets.fromLTRB(4, 22, 4, 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Debts', style: text.titleMedium),
            const SizedBox(height: 2),
            Text('Not counted in total spent', style: text.bodySmall),
          ],
        ),
      ),
      MoneyCard(
        padding: EdgeInsets.zero,
        child: CategoryRankingList(
          categories: debts,
          title: (debt) =>
              debt.name == moneyLentCategory ? 'Lent' : 'Paid back',
          format: amount,
          onTap: _openCategory,
        ),
      ),
    ];
  }
}

/// The month's spending, large, over how it compares with the month before.
class _TotalCard extends StatelessWidget {
  const _TotalCard({
    required this.summary,
    required this.format,
    required this.incoming,
  });
  final bool incoming;
  final HomeSummary summary;
  final String Function(int) format;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final total = incoming ? summary.income : summary.spent;
    final previous = incoming ? summary.previousIncome : summary.previousSpent;
    final change = total - previous;
    return MoneyCard(
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const BudgetTotalIcon(),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      incoming ? 'Total received' : 'Total spent',
                      style: text.bodySmall?.copyWith(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 2),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      child: MoneyText(
                        format(total),
                        color: Theme.of(context).colorScheme.primary,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (previous > 0) ...[
            const SizedBox(height: 14),
            Text(
              change == 0
                  ? 'Same as the month before'
                  : '${format(change.abs())} ${change > 0 ? 'more' : 'less'} than the month before',
              style: text.bodySmall,
            ),
          ],
        ],
      ),
    );
  }
}
