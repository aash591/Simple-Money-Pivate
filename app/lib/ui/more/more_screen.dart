import '../../data/community/community_fixes.dart';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

import '../../data/backup/sync_repository.dart';
import '../../state/account_store.dart';
import '../../state/budget_store.dart';
import '../../state/category_store.dart';
import '../../state/debt_store.dart';
import '../../state/loan_store.dart';
import 'loans/loans_screen.dart';
import '../../state/sms_import_store.dart';
import '../../state/recurring_payment_store.dart';
import 'recurring/recurring_payments_screen.dart';
import '../../state/transaction_store.dart';
import '../../state/sync_controller.dart';
import '../../state/pro_controller.dart';
import '../../state/home_layout.dart';
import '../../state/upi_settings.dart';
import '../components/common.dart';
import '../components/menu_list.dart';
import '../components/empty_art.dart' show menuProTint;
import '../components/feature_page.dart';
import '../components/status_bar_blur_scope.dart';
import 'activity/activity_log_screen.dart';
import 'debts/debts_screen.dart';
import '../../data/agent/ai_session.dart';
import 'ai/ai_assistant_screen.dart';
import 'ai/ai_suggestions_screen.dart';
import 'pro/pro_screen.dart';
import 'insights/spending_insights_screen.dart';
import 'reports/financial_reports_screen.dart';
import 'forecast/cash_flow_forecast_screen.dart';
import 'savings_goals/savings_goals_screen.dart';
import '../../data/repositories/savings_goal_repository.dart';
import 'help/help_screen.dart';
import 'settings/settings_screen.dart';
import 'smart_tracking/smart_tracking_screen.dart';
import '../../state/holding_store.dart';
import 'accounts/accounts_screen.dart';
import 'portfolio/portfolio_screens.dart';
import 'categories/categories_screen.dart';
import 'settings/sync/sync_screen.dart';
import 'statements/statement_file.dart';
import 'statements/statement_start_screen.dart';
import 'tools/tools_screen.dart';

class MoreScreen extends StatelessWidget {
  const MoreScreen({
    super.key,
    required this.store,
    required this.categoryStore,
    required this.transactionStore,
    this.syncController,
    this.debtStore,
    this.loanStore,
    this.recurringPaymentStore,
    this.budgetStore,
    this.onLedgerChanged,
    this.onRulesChanged,
    this.smsStore,
    this.aiSession,
    this.community,
  });
  final AccountStore store;
  final CategoryStore categoryStore;
  final TransactionStore transactionStore;
  final SyncController? syncController;
  final DebtStore? debtStore;
  final LoanStore? loanStore;
  final RecurringPaymentStore? recurringPaymentStore;
  final BudgetStore? budgetStore;

  /// Reloads the ledger screens after something here changed it.
  final VoidCallback? onLedgerChanged;

  /// Reads the inbox again after the user's SMS rules changed.
  final VoidCallback? onRulesChanged;

  /// The bank SMS reader, for the on/off switch in Settings.
  final SmsImportStore? smsStore;

  /// Connecting AI apps; without it, the row opens just the suggestions.
  final AiSessionController? aiSession;

  /// Offers to share approved fixes with other users.
  final CommunitySync? community;

  /// More › AI assistant, from here or from a statement import it can help.
  /// After an AI's statement layout is approved: its file, kept on the
  /// phone, imports in one tap.
  Future<void> _offerImport(BuildContext context, String signature) async {
    if (syncController case final sync?) {
      await offerPendingImport(context, sync, signature);
    }
  }

  void _openAi(BuildContext context) => Navigator.of(context).push(
    FeatureRoute<void>(
      aiSession != null
          ? AiAssistantScreen(
              controller: aiSession!,
              onOpenSuggestions: _openSuggestions,
            )
          : _suggestionsScreen(),
    ),
  );

  Widget _suggestionsScreen() => AiSuggestionsScreen(
    database: aiSession?.database ?? transactionStore.repository.database,
    onLedgerChanged: onLedgerChanged,
    onRulesChanged: onRulesChanged,
    onLayoutApproved: _offerImport,
    community: community,
  );

  /// More › AI suggestions: what Claude or ChatGPT suggested, waiting for a yes.
  Future<void> _openSuggestions(BuildContext context) async {
    await Navigator.of(context).push(FeatureRoute<void>(_suggestionsScreen()));
    await aiSession?.refreshSuggestions();
  }

  /// More › Smart tracking, saying whether SMS reading is on.
  Widget _trackingRow(BuildContext context) {
    Widget row() => MenuRow(
      icon: Icons.sms_rounded,
      title: 'Smart tracking',
      onTap: () => Navigator.of(context).push(
        FeatureRoute<void>(
          SmartTrackingScreen(
            smsStore: smsStore,
            community: community,
            database: transactionStore.repository.database,
            onRulesChanged: onRulesChanged,
            onTeach: () => _openAi(context),
          ),
        ),
      ),
    );
    final sms = smsStore;
    return sms == null
        ? row()
        : ListenableBuilder(listenable: sms, builder: (_, _) => row());
  }

  Widget _suggestionsRow(BuildContext context) {
    Widget row() {
      final count = aiSession?.pendingSuggestions ?? 0;
      return MenuRow(
        icon: Icons.task_alt_rounded,
        title: 'AI suggestions',
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (count > 0) ...[
              Badge.count(
                count: count,
                backgroundColor: Theme.of(context).colorScheme.primary,
              ),
              const SizedBox(width: 6),
            ],
            Icon(
              Icons.chevron_right_rounded,
              size: 22,
              color: Theme.of(context).colorScheme.onSurfaceVariant
                  .withValues(alpha: .8),
            ),
          ],
        ),
        onTap: () => _openSuggestions(context),
      );
    }

    final session = aiSession;
    return session == null
        ? row()
        : ListenableBuilder(listenable: session, builder: (_, _) => row());
  }

  Widget _proRow(BuildContext context) => ListenableBuilder(
    listenable: ProController.instance,
    builder: (context, _) {
      final pro = ProController.instance;
      final remaining = pro.previewRemaining;
      final hours = (remaining.inMinutes / 60).ceil();
      return MenuRow(
        icon: Icons.workspace_premium_rounded,
        tint: menuProTint,
        title: 'SimpleMoney Pro',
        subtitle: pro.previewActive
            ? 'Preview · ${hours > 0 ? '$hours h' : 'Under 1 h'} left'
            : pro.isPro
            ? 'Membership and purchases'
            : 'Optional extras and plans',
        onTap: () =>
            Navigator.of(context).push(FeatureRoute<void>(const ProScreen())),
      );
    },
  );

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final upi = UpiSettingsScope.maybeOf(context);
    final homeLayout = HomeLayoutScope.maybeOf(context);
    return StatusBarBlurScope(
      builder: (context, scrollController, topInset) => Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 620),
          // A dozen rows, so no lazy list: every group is built, as the one
          // long card was before.
          child: SingleChildScrollView(
            key: const PageStorageKey('more'),
            controller: scrollController,
            padding: EdgeInsets.fromLTRB(
              18,
              topInset + 12,
              18,
              96 + MediaQuery.paddingOf(context).bottom,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                MoneyCard(
                  padding: EdgeInsets.zero,
                  child: _ProfileCard(sync: syncController, text: text),
                ),
                const SizedBox(height: appCardGap),
                MenuGroup(
                  label: 'Manage money',
                  children: [
                    MenuRow(
                      icon: Icons.account_balance_wallet_rounded,
                      title: 'Accounts',
                      onTap: () => Navigator.of(context).push(
                        FeatureRoute<void>(
                          AccountsScreen(
                            store: store,
                            transactionStore: transactionStore,
                          ),
                        ),
                      ),
                    ),
                    MenuRow(
                      icon: Icons.category_rounded,
                      title: 'Categories',
                      onTap: () => Navigator.of(context).push(
                        FeatureRoute<void>(
                          CategoriesScreen(store: categoryStore),
                        ),
                      ),
                    ),
                    if (recurringPaymentStore != null)
                      MenuRow(
                        icon: Icons.autorenew_rounded,
                        title: 'Recurring payments',
                        onTap: () => Navigator.of(context).push(
                          FeatureRoute<void>(
                            RecurringPaymentsScreen(
                              store: recurringPaymentStore!,
                            ),
                          ),
                        ),
                      ),
                    if (debtStore != null)
                      MenuRow(
                        icon: Icons.handshake_rounded,
                        title: 'Debts',
                        onTap: () => Navigator.of(context).push(
                          FeatureRoute<void>(DebtsScreen(store: debtStore!)),
                        ),
                      ),
                    if (loanStore != null)
                      MenuRow(
                        icon: Icons.account_balance_rounded,
                        title: 'Loans',
                        onTap: () => Navigator.of(context).push(
                          FeatureRoute<void>(LoansScreen(store: loanStore!)),
                        ),
                      ),
                    if (HoldingStoreScope.maybeOf(context) case final holdings?)
                      MenuRow(
                        icon: Icons.show_chart_rounded,
                        title: 'Portfolio',
                        onTap: () => Navigator.of(context).push(
                          FeatureRoute<void>(
                            PortfolioScreen(
                              accounts: store,
                              holdings: holdings,
                              transactions: transactionStore,
                              categories: categoryStore,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 24),
                MenuGroup(
                  children: [
                    MenuRow(
                      icon: Icons.calculate_rounded,
                      title: 'Tools',
                      subtitle: 'Everyday calculators',
                      onTap: () => Navigator.of(context).push(
                        FeatureRoute<void>(ToolsScreen(debtStore: debtStore)),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 24),
                MenuGroup(
                  label: 'Understand & plan',
                  children: [
                    MenuRow(
                      icon: Icons.insights_rounded,
                      title: 'Spending insights',
                      subtitle: 'See what changed',
                      proBadge: ProController.instance.featureLimitsEnabled,
                      onTap: () => Navigator.of(context).push(
                        FeatureRoute<void>(
                          SpendingInsightsScreen(
                            accountStore: store,
                            categoryStore: categoryStore,
                            transactionStore: transactionStore,
                            recurringStore: recurringPaymentStore,
                            budgetStore: budgetStore,
                          ),
                        ),
                      ),
                    ),
                    MenuRow(
                      icon: Icons.assessment_outlined,
                      title: 'Reports',
                      subtitle: 'Cash flow and PDF export',
                      proBadge: ProController.instance.featureLimitsEnabled,
                      onTap: () => Navigator.of(context).push(
                        FeatureRoute<void>(
                          FinancialReportsScreen(
                            accounts: store,
                            transactions: transactionStore,
                          ),
                        ),
                      ),
                    ),
                    MenuRow(
                      icon: Icons.show_chart_rounded,
                      title: 'Cash-flow forecast',
                      subtitle: 'See upcoming bills and cash',
                      proBadge: ProController.instance.featureLimitsEnabled,
                      onTap: () => Navigator.of(context).push(
                        FeatureRoute<void>(
                          CashFlowForecastScreen(
                            accounts: store,
                            categories: categoryStore,
                            transactions: transactionStore,
                            loans: loanStore,
                            recurring: recurringPaymentStore,
                          ),
                        ),
                      ),
                    ),
                    MenuRow(
                      icon: Icons.savings_rounded,
                      title: 'Savings goals',
                      subtitle: 'Set targets and track progress',
                      proBadge: ProController.instance.featureLimitsEnabled,
                      onTap: () => Navigator.of(context).push(
                        FeatureRoute<void>(
                          SavingsGoalsScreen(
                            accounts: store,
                            repository: SavingsGoalRepository(
                              transactionStore.repository.database,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 24),
                MenuGroup(
                  label: 'Tracking & AI',
                  children: [
                    // Ways transactions come in, then the AI pair: the assistant
                    // and the suggestions it leaves for a yes. The More tab's dot
                    // says when one is waiting, wherever the row is.
                    if (SmartTrackingScreen.offered(smsStore, community))
                      _trackingRow(context),
                    if (syncController != null)
                      MenuRow(
                        icon: Icons.file_download_rounded,
                        title: 'Import statement',
                        onTap: () => Navigator.of(context).push(
                          FeatureRoute<void>(
                            StatementStartScreen(
                              sync: syncController!,
                              onOpenAi: () => _openAi(context),
                            ),
                          ),
                        ),
                      ),
                    MenuRow(
                      icon: Icons.auto_awesome_rounded,
                      title: 'AI assistant',
                      proBadge: ProController.instance.aiRequiresPro,
                      subtitle: 'Connect ChatGPT or Claude',
                      onTap: () => _openAi(context),
                    ),
                    _suggestionsRow(context),
                  ],
                ),
                const SizedBox(height: 24),
                MenuGroup(
                  label: 'App',
                  children: [
                    _proRow(context),
                    MenuRow(
                      icon: Icons.settings_rounded,
                      title: 'Settings',
                      onTap: () => Navigator.of(context).push(
                        FeatureRoute<void>(
                          SettingsScreen(
                            syncController: syncController,
                            upiSettings: upi,
                            homeLayout: homeLayout,
                            database: transactionStore.repository.database,
                            onRulesChanged: onRulesChanged,
                          ),
                        ),
                      ),
                    ),
                    MenuRow(
                      icon: Icons.history_rounded,
                      title: 'History',
                      onTap: () => Navigator.of(context).push(
                        FeatureRoute<void>(
                          ActivityLogScreen(
                            database: transactionStore.repository.database,
                            accounts: store,
                            categories: categoryStore,
                            transactions: transactionStore,
                            sync: syncController,
                            onLedgerChanged: onLedgerChanged,
                          ),
                        ),
                      ),
                    ),
                    MenuRow(
                      icon: Icons.help_rounded,
                      title: 'Help',
                      onTap: () =>
                          Navigator.of(context)
                              .push(FeatureRoute<void>(const HelpScreen())),
                    ),
                  ],
                ),
                const SizedBox(height: 28),
                Text(
                  'Made with ❤️ by AasH591',
                  textAlign: TextAlign.center,
                  style: text.bodySmall?.copyWith(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ProfileCard extends StatelessWidget {
  const _ProfileCard({required this.sync, required this.text});
  final SyncController? sync;
  final TextTheme text;

  @override
  Widget build(BuildContext context) {
    if (sync == null) return _content(context, null);
    return ListenableBuilder(
      listenable: sync!,
      builder: (context, _) => _content(context, sync!.status),
    );
  }

  Widget _content(BuildContext context, SyncStatus? status) {
    final name = status?.displayName;
    final email = status?.email;
    final picture = status?.pictureUrl;
    final loading = sync != null && status == null;
    final reconnect = sync?.needsAuthorization == true;
    final offline = sync?.offline == true;
    final enabled = status?.enabled == true && email != null;
    final connected = enabled && !reconnect && !offline;
    final busy =
        sync?.manualSyncing == true ||
        sync?.uploading == true ||
        sync?.connecting == true ||
        sync?.restoring == true ||
        status?.busy == true;
    final blocked = sync?.uploadsHeld == true;
    final label = loading
        ? 'Loading account…'
        : enabled && offline
        ? 'Offline · changes saved'
        : reconnect
        ? 'Reconnect Google Drive'
        : enabled
        ? 'Google Drive connected'
        : email != null
        ? 'Sync is off'
        : 'Back up to Google Drive';
    void openSync() =>
        Navigator.of(context)
            .push(FeatureRoute<void>(SyncScreen(controller: sync)));
    final colors = Theme.of(context).colorScheme;
    final pending = status?.pending ?? 0;
    final error = sync?.actionError ?? status?.error;
    final last = status?.lastSynced;
    final detail = !enabled
        ? (loading ? null : 'Your money is saved on this device')
        : busy
        ? 'Syncing…'
        : blocked
        ? 'Backup waiting for review'
        : offline || reconnect
        ? (pending > 0
              ? '$pending changes saved here'
              : 'Your data stays on this device')
        : error != null
        ? 'Sync needs attention'
        : pending > 0
        ? '$pending change${pending == 1 ? '' : 's'} waiting'
        : last == null
        ? 'Ready to sync'
        : 'Up to date';
    return Material(
      color: Colors.transparent,
      child: InkWell(
        key: const Key('profile-open-sync'),
        onTap: openSync,
        borderRadius: BorderRadius.circular(24),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  _Avatar(pictureUrl: picture),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          name ??
                              (email == null ? 'Your data' : 'Your profile'),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: text.titleLarge,
                        ),
                        if (email != null) ...[
                          const SizedBox(height: 4),
                          Text(
                            email,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: text.bodySmall?.copyWith(height: 1.35),
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(width: 6),
                  Icon(
                    Icons.chevron_right_rounded,
                    color: colors.onSurfaceVariant,
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  Icon(
                    connected
                        ? Icons.cloud_done_outlined
                        : loading
                        ? Icons.hourglass_empty_rounded
                        : enabled || email != null
                        ? Icons.cloud_off_outlined
                        : Icons.login_rounded,
                    size: 17,
                    color: colors.primary,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          label,
                          style: text.bodySmall?.copyWith(
                            color: colors.primary,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        if (detail != null)
                          Padding(
                            padding: const EdgeInsets.only(top: 3),
                            child: Text(detail, style: text.bodySmall),
                          ),
                      ],
                    ),
                  ),
                  if (enabled && !offline) ...[
                    const SizedBox(width: 8),
                    Tooltip(
                      message: reconnect
                          ? 'Open reconnect settings'
                          : blocked
                          ? 'Review backup'
                          : 'Sync now',
                      child: TextButton.icon(
                        key: const Key('profile-sync-now'),
                        onPressed: busy
                            ? null
                            : (reconnect || blocked ? openSync : sync!.syncNow),
                        icon: busy
                            ? const SizedBox.square(
                                dimension: 16,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : Icon(
                                reconnect
                                    ? Icons.link_rounded
                                    : blocked
                                    ? Icons.lock_outline_rounded
                                    : Icons.sync_rounded,
                                size: 17,
                              ),
                        label: Text(
                          reconnect
                              ? 'Reconnect'
                              : blocked
                              ? 'Review'
                              : 'Sync now',
                        ),
                        style: TextButton.styleFrom(
                          minimumSize: const Size(44, 44),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 8,
                          ),
                          backgroundColor: colors.primary.withValues(
                            alpha: .08,
                          ),
                          shape: const StadiumBorder(),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Avatar extends StatelessWidget {
  const _Avatar({this.pictureUrl});
  final String? pictureUrl;

  @override
  Widget build(BuildContext context) => Container(
    width: 72,
    height: 72,
    clipBehavior: Clip.antiAlias,
    decoration: BoxDecoration(
      shape: BoxShape.circle,
      color: Theme.of(context).colorScheme.primary,
      boxShadow: [
        BoxShadow(
          color: Theme.of(context).colorScheme.primary.withValues(alpha: .18),
          blurRadius: 20,
          offset: const Offset(0, 6),
        ),
      ],
    ),
    child: pictureUrl == null
        ? const Icon(
            Icons.person_outline_rounded,
            color: Colors.white,
            size: 34,
          )
        : CachedNetworkImage(
            imageUrl: pictureUrl!,
            fit: BoxFit.cover,
            fadeInDuration: Duration.zero,
            errorWidget: (_, _, _) => const Icon(
              Icons.person_outline_rounded,
              color: Colors.white,
              size: 34,
            ),
          ),
  );
}
