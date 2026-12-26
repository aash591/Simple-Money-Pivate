import '../../data/platform_info.dart';
import '../../data/community/community_fixes.dart';

import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../data/repositories/sms_import_repository.dart';
import '../../state/sms_import_store.dart';
import '../sms/sms_review_flow.dart';
import 'home_dashboard.dart';
import '../../state/pro_controller.dart';
import '../../state/pro_promotion.dart';
import '../../state/security_controller.dart';
import '../components/feature_page.dart';
import '../more/pro/pro_screen.dart';
import '../more/pro/pro_promotion_card.dart';
import 'responsive_home_layout.dart';
import '../../data/repositories/upi_repository.dart';
import '../../state/upi_settings.dart';
import '../upi/upi_payment_flow.dart';
import '../components/accent_glow.dart';
import '../components/adaptive_sheet.dart';
import '../components/sheet_bottom_anchor.dart';
import '../budgets/budgets_screen.dart';
import '../components/common.dart';
import '../components/content_end_float_location.dart';
import '../components/review_prompt_alert.dart';
import '../../state/review_prompt.dart';
import '../components/liquid_glass_nav_bar.dart';
import '../components/nav_icon_motion.dart';
import '../components/page_motion.dart';
import '../../state/account_store.dart';
import '../../state/holding_store.dart';
import '../../state/budget_store.dart';
import '../../state/sync_controller.dart';
import '../../state/category_store.dart';
import '../../state/debt_store.dart';
import '../../state/loan_store.dart';
import '../../state/recurring_payment_store.dart';
import '../../state/transaction_store.dart';
import '../../data/agent/ai_session.dart';
import '../../data/spend_widgets.dart';
import '../components/transactions/period.dart';
import '../../state/app_update.dart';
import '../components/update_sheet.dart';
import '../more/more_screen.dart';
import '../transactions/transaction_sheet.dart';
import '../transactions/transactions_screen.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({
    super.key,
    required this.themeMode,
    required this.onChangeThemeMode,
    required this.accountStore,
    required this.categoryStore,
    required this.transactionStore,
    required this.budgetStore,
    required this.debtStore,
    this.loanStore,
    this.recurringPaymentStore,
    this.syncController,
    this.community,
    this.allowProPromotion = false,
  });
  final bool allowProPromotion;
  final ValueListenable<ThemeMode> themeMode;
  final ValueChanged<ThemeMode> onChangeThemeMode;
  final AccountStore accountStore;
  final CategoryStore categoryStore;
  final TransactionStore transactionStore;
  final BudgetStore budgetStore;
  final DebtStore debtStore;
  final LoanStore? loanStore;
  final RecurringPaymentStore? recurringPaymentStore;
  final SyncController? syncController;

  /// Shared fixes from other users; null in tests and launcher sheets.
  final CommunitySync? community;

  /// Bumped to bring Home to the front, as a notification tap does.
  static final openRequests = ValueNotifier<int>(0);
  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  late final SmsImportStore _sms = SmsImportStore(
    SmsImportRepository(widget.transactionStore.repository.database),
  );
  // Lives as long as the dashboard, so a session outlasts its screen.
  late final AiSessionController _ai = AiSessionController(
    database: widget.transactionStore.repository.database,
  )..load();
  // Refresh local inbox data after ledger reloads, including an app data wipe.
  Future<void> _reloadSmsQueue() async {
    try {
      await _sms.reload();
    } catch (_) {}
  }

  bool _smsOpen = false;
  Future<void> _openSms(PendingSmsImport sms) async {
    if (_smsOpen || _upiOpen) return;
    _smsOpen = true;
    try {
      await showAdaptiveSheet<void>(
        context,
        dismissible: false,
        topClearance: 62,
        builder: (_) => SmsReviewFlow(
          sms: sms,
          store: _sms,
          accounts: widget.accountStore,
          categories: widget.categoryStore,
          transactions: widget.transactionStore,
        ),
      );
    } finally {
      _smsOpen = false;
    }
  }

  bool _upiOpen = false;
  bool _checkingUpi = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    HomeScreen.openRequests.addListener(_showHome);
    _lastPreviewActive = ProController.instance.previewActive;
    _lastPreviewOffer = ProController.instance.previewPromotionKey;
    ProController.instance.addListener(_previewChanged);
    // A scan adds accounts and saves transactions on its own.
    _sms.onLedgerChanged = () {
      widget.accountStore.load();
      widget.categoryStore.load();
      widget.transactionStore.load();
      widget.budgetStore.reload();
      // An approved portfolio suggestion changes holdings and cash.
      if (mounted) HoldingStoreScope.maybeOf(context)?.load();
    };
    _sms.initialize();
    // A tap on a spending widget, now or the one that started the app.
    SpendWidgets.channel.setMethodCallHandler((call) async {
      if (call.method == 'openSpend') _openSpend(call.arguments as String?);
    });
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      try {
        _openSpend(
          await SpendWidgets.channel.invokeMethod<String>('takeSpendTap'),
        );
      } catch (_) {
        // No widgets here, as off Android.
      }
    });
    widget.transactionStore.addListener(_reloadSmsQueue);
    WidgetsBinding.instance.addPostFrameCallback((_) => _reviewUpi());
    // Tell about a new version at launch, and again once its background
    // download has finished so it can be installed.
    AppUpdate.instance.addListener(_onUpdateChanged);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(maybeShowUpdateSheet(context));
    });
    unawaited(_syncCommunity());
    unawaited(_watchNetwork());
    _schedulePromo();
  }

  bool _lastPreviewActive = false;
  String? _lastPreviewOffer;
  void _previewChanged() {
    final pro = ProController.instance;
    final active = pro.previewActive;
    final key = pro.previewPromotionKey;
    if (active == _lastPreviewActive && key == _lastPreviewOffer) return;
    _lastPreviewActive = active;
    _lastPreviewOffer = key;
    if (active) {
      _leavePromoVisit();
    } else if (key != null) {
      _schedulePromo();
    }
  }

  Timer? _promoTimer;
  int _promoGeneration = 0;
  ProPlan? _promoPlan;
  ProPromotionVisit? _promoVisit;
  final _promoKey = GlobalKey();

  void _cancelPromoAttempt() {
    if (_promoPlan != null) return;
    _promoGeneration++;
    _promoTimer?.cancel();
  }

  void _leavePromoVisit() {
    _promoGeneration++;
    _promoTimer?.cancel();
    if (_promoPlan != null && mounted) {
      setState(() => _promoPlan = null);
    }
    _promoVisit = null;
  }

  bool get _promoIdle {
    if (!mounted ||
        selectedTab != 0 ||
        ModalRoute.of(context)?.isCurrent != true ||
        WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed ||
        AdaptiveSheetRoute.open.value != 0 ||
        SecurityScope.maybeOf(context)?.covered == true ||
        _smsOpen ||
        _upiOpen ||
        _checkingUpi ||
        !_sms.loaded ||
        _sms.scanning ||
        _sms.importing ||
        _sms.busy ||
        widget.accountStore.loading ||
        widget.accountStore.saving ||
        widget.transactionStore.loading ||
        widget.transactionStore.saving ||
        _dragTarget != null ||
        _historySlide.isAnimating ||
        _slidePending) {
      return false;
    }
    final sync = widget.syncController;
    return sync == null ||
        !(sync.connecting ||
            sync.restoring ||
            sync.uploading ||
            sync.manualSyncing ||
            sync.managingData ||
            sync.changingEncryption ||
            sync.activatingPreview ||
            sync.uploadsHeld);
  }

  void _schedulePromo() {
    if (!widget.allowProPromotion || _promoPlan != null || selectedTab != 0)
      return;
    _promoTimer?.cancel();
    final generation = ++_promoGeneration;
    _promoTimer = Timer(
      const Duration(seconds: 3),
      () => _checkPromo(generation),
    );
  }

  Future<void> _checkPromo(int generation) async {
    if (!_promoIdle || generation != _promoGeneration) return;
    final pro = ProController.instance;
    bool safe() =>
        _promoIdle &&
        generation == _promoGeneration &&
        !pro.isPro &&
        !pro.previewActive &&
        !pro.subscribed &&
        !pro.ownsLifetime &&
        !pro.pending &&
        !pro.purchasing &&
        !pro.loadingPlans;
    if (!safe() || !(pro.aiRequiresPro || ProController.enforceLimits)) return;
    final visit = await ProPromotion.qualify(
      widget.transactionStore.repository.database,
      endedPreviewOwner: pro.previewPromotionKey,
    );
    if (visit == null || !safe()) return;
    if (!await pro.refresh() || !safe()) return;
    await pro.loadPlans();
    if (!safe()) return;
    final plan = pro.plans
        .where((p) => p.kind == ProPlanKind.yearly && p.trialInfo != null)
        .firstOrNull;
    if (plan == null || !pro.storeAvailable) return;
    _promoVisit = visit;
    setState(() => _promoPlan = plan);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _promoGeneration != generation) return;
      final box = _promoKey.currentContext?.findRenderObject();
      final top = box is RenderBox && box.attached && box.hasSize
          ? box.localToGlobal(Offset.zero)
          : null;
      // Too far down a scrolled page is not a viewed impression.
      if (!safe() ||
          top == null ||
          box is! RenderBox ||
          box.size.isEmpty ||
          top.dy < 0 ||
          top.dy + box.size.height > MediaQuery.sizeOf(context).height - 100) {
        _leavePromoVisit();
        return;
      }
      unawaited(visit.shown());
    });
  }

  void _dismissPromo(bool openOffer) {
    unawaited(_promoVisit?.dismissed());
    _leavePromoVisit();
    if (openOffer && mounted) {
      Navigator.of(context).push(FeatureRoute<void>(const ProScreen()));
    }
  }

  StreamSubscription<List<ConnectivityResult>>? _network;

  /// A fix shared while offline goes as soon as the phone is back online,
  /// not only on the next app start.
  Future<void> _watchNetwork() async {
    if (widget.community == null) return;
    try {
      // Probe first: an unsupported platform reports to Flutter's error
      // handler before a stream listener can catch it.
      await Connectivity().checkConnectivity();
      if (!mounted) return;
      _network = Connectivity().onConnectivityChanged.listen((networks) {
        if (networks.any((n) => n != ConnectivityResult.none)) {
          unawaited(widget.community?.flush());
        }
      }, onError: (Object _) {});
    } catch (_) {
      // No connectivity events here: start and resume still send.
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _reviewUpi();
      _sms.scan(automatic: true);
      unawaited(_syncCommunity());
      _schedulePromo();
    } else {
      _leavePromoVisit();
    }
  }

  /// Sends fixes waiting to be shared (and SMS rules taught here that have
  /// since read new messages), and about once a day fetches the ones others
  /// shared. New SMS formats mean the inbox is read again.
  Future<void> _syncCommunity() async {
    final community = widget.community;
    if (community == null) return;
    await community.shareProvenRules();
    await community.flush();
    if (await community.refresh() && mounted) await _sms.rulesChanged();
  }

  Future<void> _reviewUpi() async {
    if (!UpiSettings.isSupported ||
        !mounted ||
        _upiOpen ||
        _smsOpen ||
        _checkingUpi ||
        ModalRoute.of(context)?.isCurrent != true) {
      return;
    }
    _checkingUpi = true;
    try {
      final pending = await UpiRepository(
        widget.transactionStore.repository.database,
      ).load();
      if (mounted &&
          pending.isNotEmpty &&
          ModalRoute.of(context)?.isCurrent == true) {
        await _openUpi(review: true);
      }
    } catch (_) {
      // The scanner also exposes the persistent queue for a later retry.
    } finally {
      _checkingUpi = false;
    }
  }

  Future<void> _openUpi({bool review = false}) async {
    if (_upiOpen || _smsOpen) return;
    _upiOpen = true;
    try {
      await showAdaptiveSheet<void>(
        context,
        dismissible: false,
        topClearance: 62,
        builder: (sheetContext) => UpiPaymentFlow(
          reviewPending: review,
          accountStore: widget.accountStore,
          categoryStore: widget.categoryStore,
          transactionStore: widget.transactionStore,
          onBack: () => Navigator.pop(sheetContext),
          onClose: () => Navigator.pop(sheetContext),
        ),
      );
    } finally {
      _upiOpen = false;
    }
  }

  int selectedTab = 0;
  // Mount a tab only when first shown, then retain its scroll/selection state.
  // Offstage still builds and lays out children, so eagerly mounting all tabs
  // makes Home pay for ledger filtering and budget queries it cannot display.
  final _visitedTabs = <int>{0};
  DateTime? transactionMonth;
  int transactionRequest = 0;
  DateTime? budgetMonth;
  (String, int)? budgetCurrency;
  int budgetRequest = 0;
  int? _slidingFromTab;

  /// Later tabs enter from the right; earlier tabs enter from the left.
  int _slideDirection = 1;
  double _tabDragDistance = 0;
  bool _tabDragAllowed = false;
  int? _dragTarget;

  /// Ticks when the drag changes which pages slide, or which way. Only the
  /// tab body listens: a setState here would rebuild every tab — the
  /// Transactions tab filters the whole ledger as it builds — on each frame
  /// of the drag.
  final _tabMotion = ValueNotifier<int>(0);
  late final _tabListenable = Listenable.merge([_historySlide, _tabMotion]);
  final _budgets = GlobalKey<BudgetsScreenState>();
  final _transactions = GlobalKey<TransactionsScreenState>();
  late final _historySlide = AnimationController(
    vsync: this,
    duration: PageMotion.tabDuration,
    value: 1,
  );

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    HomeScreen.openRequests.removeListener(_showHome);
    ProController.instance.removeListener(_previewChanged);
    SpendWidgets.channel.setMethodCallHandler(null);
    AppUpdate.instance.removeListener(_onUpdateChanged);
    _promoTimer?.cancel();
    _network?.cancel();
    _historySlide.dispose();
    _tabMotion.dispose();
    widget.transactionStore.removeListener(_reloadSmsQueue);
    _sms.dispose();
    _ai.dispose();
    super.dispose();
  }

  void _openTransactions(DateTime month) {
    setState(() {
      transactionMonth = month;
      transactionRequest++;
    });
    _selectTab(1);
  }

  void _openSpend(String? period) {
    final kind = switch (period) {
      'today' => PeriodKind.day,
      'week' => PeriodKind.week,
      'month' => PeriodKind.month,
      _ => null,
    };
    if (kind == null || !mounted) return;
    Navigator.of(context).popUntil((route) => route.isFirst);
    _selectTab(1);
    // The tab may only be building now.
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => _transactions.currentState?.showCurrent(kind),
    );
    WidgetsBinding.instance.scheduleFrame();
  }

  void _openBudgets(DateTime month, (String, int) currency) {
    setState(() {
      budgetMonth = month;
      budgetCurrency = currency;
      budgetRequest++;
    });
    _selectTab(2);
  }

  void _selectTab(int index) {
    if (_dragTarget != null) return;
    if (index == selectedTab || index < 0 || index > 3) return;
    // Tapped again mid-switch: the page still mostly on screen is the one
    // that leaves, so nothing on screen vanishes at once.
    final from =
        (_historySlide.isAnimating || _slidePending) &&
            _historySlide.value < .5 &&
            _slidingFromTab != null &&
            _slidingFromTab != index
        ? _slidingFromTab!
        : selectedTab;
    final firstVisit = !_visitedTabs.contains(index);
    _leavePromoVisit();
    setState(() {
      _slidingFromTab = from;
      _slideDirection = index > from ? 1 : -1;
      selectedTab = index;
    });
    if (index == 0) _schedulePromo();
    if (MediaQuery.disableAnimationsOf(context)) {
      _historySlide.value = 1;
    } else if (firstVisit) {
      // A tab opened for the first time builds its whole page in the next
      // frame. Starting the slide in that same long frame made it skip
      // ahead, so the page builds unseen at the start of the slide and the
      // slide begins on the frame after.
      _historySlide.value = 0;
      _slidePending = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || !_slidePending) return;
        _slidePending = false;
        _historySlide.forward(from: 0);
      });
    } else {
      // Linear here: each page applies its own curves from [PageMotion].
      _slidePending = false;
      _historySlide.forward(from: 0);
    }
  }

  /// A slide waiting for its new page's first frame (see [_selectTab]).
  bool _slidePending = false;

  void _startTabDrag(DragStartDetails details) {
    _tabDragDistance = 0;
    _tabDragAllowed =
        !_historySlide.isAnimating &&
        !_slidePending &&
        (selectedTab != 1 ||
            (_transactions.currentState?.allowsTabSwipe ?? false));
  }

  void _endTabDrag(DragEndDetails details) {
    if (!_tabDragAllowed) return;
    final velocity = details.primaryVelocity ?? 0;
    final commit = velocity.abs() >= 400
        ? velocity.sign == -_slideDirection
        : _historySlide.value >= .2;
    _settleTabDrag(commit);
  }

  void _updateTabDrag(DragUpdateDetails details) {
    if (!_tabDragAllowed) return;
    _tabDragDistance += details.primaryDelta ?? 0;
    final direction = _tabDragDistance < 0 ? 1 : -1;
    final target = selectedTab + direction;
    final dragTarget = target >= 0 && target <= 3 ? target : null;
    if (direction != _slideDirection ||
        dragTarget != _dragTarget ||
        _slidingFromTab != selectedTab) {
      _slideDirection = direction;
      _slidingFromTab = selectedTab;
      _dragTarget = dragTarget;
      _tabMotion.value++;
    }
    _historySlide.value = _dragTarget == null
        ? 0
        : (_tabDragDistance.abs() / context.size!.width).clamp(0.0, 1.0);
  }

  Future<void> _settleTabDrag(bool commit) async {
    _tabDragAllowed = false;
    final target = _dragTarget;
    if (target == null) return;
    await _historySlide.animateTo(
      commit ? 1 : 0,
      duration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : const Duration(milliseconds: 220),
      curve: Curves.easeOutCubic,
    );
    if (!mounted) return;
    setState(() {
      if (commit) selectedTab = target;
      _dragTarget = null;
      _slidingFromTab = null;
    });
    if (commit) {
      _leavePromoVisit();
      if (selectedTab == 0) _schedulePromo();
    }
  }

  Widget _tabBody(List<Widget> pages) => AnimatedBuilder(
    animation: _tabListenable,
    builder: (context, _) {
      final sliding =
          _historySlide.isAnimating || _slidePending || _dragTarget != null;
      final progress = _historySlide.value;
      final visibleTab = _dragTarget ?? selectedTab;
      final previousTab = _slidingFromTab;
      _visitedTabs.add(visibleTab);
      // The arriving page is drawn above the one leaving. Keys let the pages
      // change order without losing their state.
      final order = [
        for (var i = 0; i < pages.length; i++)
          if (i != visibleTab) i,
        visibleTab,
      ];
      return ClipRect(
        child: Stack(
          fit: StackFit.expand,
          children: [
            for (final i in order)
              Offstage(
                key: ValueKey(i),
                offstage: i != visibleTab && !(sliding && i == previousTab),
                child: TickerMode(
                  enabled: i == visibleTab || (sliding && i == previousTab),
                  child: ExcludeSemantics(
                    excluding: i != selectedTab,
                    child: IgnorePointer(
                      ignoring: i != selectedTab || sliding,
                      child: _tabTransition(
                        index: i,
                        sliding: sliding,
                        progress: progress,
                        visibleTab: visibleTab,
                        previousTab: previousTab,
                        // Its own layer, so sliding a page moves pixels already
                        // painted instead of repainting it on every frame —
                        // and scrolling one page doesn't repaint the others.
                        child: RepaintBoundary(
                          child: _visitedTabs.contains(i)
                              ? pages[i]
                              : const SizedBox.shrink(),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      );
    },
  );

  /// A finger drag slides whole pages so they track the finger; a tap plays
  /// the app's page transition ([PageMotion]).
  Widget _tabTransition({
    required int index,
    required bool sliding,
    required double progress,
    required int visibleTab,
    required int? previousTab,
    required Widget child,
  }) {
    var dx = 0.0;
    var opacity = 1.0;
    if (sliding) {
      final leaving = index == previousTab;
      final entering = index == visibleTab;
      if (_dragTarget != null) {
        dx = leaving ? -progress : (entering ? 1 - progress : 0);
      } else if (leaving) {
        // Tabs are see-through over one shared backdrop, so the old tab
        // fades out too rather than showing through the new one.
        dx =
            -PageMotion.tabLeaveShift * PageMotion.tabSlide.transform(progress);
        opacity = 1 - PageMotion.tabFadeOut.transform(progress);
      } else if (entering) {
        dx =
            PageMotion.tabEnterShift *
            (1 - PageMotion.tabSlide.transform(progress));
        opacity = PageMotion.tabFadeIn.transform(progress);
      }
    }
    return Opacity(
      opacity: opacity,
      child: FractionalTranslation(
        translation: Offset(_slideDirection * dx, 0),
        child: child,
      ),
    );
  }

  AppUpdateStage _lastUpdateStage = AppUpdateStage.none;

  void _onUpdateChanged() {
    final stage = AppUpdate.instance.stage;
    final becameReady =
        stage == AppUpdateStage.ready && _lastUpdateStage != stage;
    _lastUpdateStage = stage;
    if (becameReady && mounted) unawaited(showUpdateSheet(context));
  }

  Future<void> _openMoneyEntry() async {
    final saves = ReviewPrompt.instance.saves;
    await showAddTransactionSheet(
      context,
      accountStore: widget.accountStore,
      categoryStore: widget.categoryStore,
      transactionStore: widget.transactionStore,
    );
    // Just after something went well is the one moment worth asking.
    if (mounted && isAndroidPlatform) {
      await maybeAskForReview(context, savesBefore: saves);
    }
  }

  void _backToHome() => _selectTab(0);

  void _showHome() {
    Navigator.of(context).popUntil((route) => route.isFirst);
    _selectTab(0);
  }

  @override
  Widget build(BuildContext context) {
    SheetBottomAnchor.markNavigation(ModalRoute.of(context));
    return PopScope(
      // Keep the web app open when browser Back reaches Home.
      canPop: !kIsWeb && selectedTab == 0,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        // A blocked pop never reaches the route's local history, so anything
        // open on top of a tab (the ⋮ menu) has to be dismissed from here.
        if (ModalRoute.of(context)?.willHandlePopInternally ?? false) {
          Navigator.of(context).pop();
          return;
        }
        if (selectedTab == 1 &&
            (_transactions.currentState?.handleBack() ?? false)) {
          return;
        }
        if (selectedTab != 0) _backToHome();
      },
      child: Listener(
        onPointerDown: (_) => _cancelPromoAttempt(),
        onPointerSignal: (_) => _cancelPromoAttempt(),
        child: _scaffold(),
      ),
    );
  }

  Widget _scaffold() {
    final wide = SheetBottomAnchor.wide(MediaQuery.of(context));
    return Scaffold(
      // The tab bar is glass: the tabs have to run underneath it.
      extendBody: true,
      body: AccentGlowScope(
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onHorizontalDragStart: _startTabDrag,
          onHorizontalDragUpdate: _updateTabDrag,
          onHorizontalDragEnd: _endTabDrag,
          onHorizontalDragCancel: () => _settleTabDrag(false),
          // Home's content fades back in as pages over it go back.
          child: PageMotionContent(
            child: _tabBody([
              HomeDashboard(
                onAddTransaction: _openMoneyEntry,
                proPromotion: _promoPlan == null
                    ? null
                    : ProPromotionCard(
                        key: _promoKey,
                        plan: _promoPlan!,
                        onDismiss: () => _dismissPromo(false),
                        onOffer: () => _dismissPromo(true),
                      ),
                smsStore: _sms,
                onReviewSms: _openSms,
                loanStore: widget.loanStore,
                recurringPaymentStore: widget.recurringPaymentStore,
                debtStore: widget.debtStore,
                accountStore: widget.accountStore,
                categoryStore: widget.categoryStore,
                transactionStore: widget.transactionStore,
                budgetStore: widget.budgetStore,
                themeMode: widget.themeMode,
                onChangeThemeMode: widget.onChangeThemeMode,
                onOpenTransactions: _openTransactions,
                onOpenBudgets: _openBudgets,
              ),
              TransactionsScreen(
                key: _transactions,
                parentHandlesBack: true,
                initialMonth: transactionMonth,
                monthRequest: transactionRequest,
                accountStore: widget.accountStore,
                categoryStore: widget.categoryStore,
                transactionStore: widget.transactionStore,
                onAddTransaction: _openMoneyEntry,
                onSync: widget.syncController?.syncNow,
                loanStore: widget.loanStore,
                debtStore: widget.debtStore,
                recurringPaymentStore: widget.recurringPaymentStore,
              ),
              BudgetsScreen(
                key: _budgets,
                initialMonth: budgetMonth,
                initialCurrency: budgetCurrency,
                monthRequest: budgetRequest,
                accountStore: widget.accountStore,
                categoryStore: widget.categoryStore,
                transactionStore: widget.transactionStore,
                budgetStore: widget.budgetStore,
              ),
              MoreScreen(
                budgetStore: widget.budgetStore,
                syncController: widget.syncController,
                store: widget.accountStore,
                categoryStore: widget.categoryStore,
                transactionStore: widget.transactionStore,
                debtStore: widget.debtStore,
                loanStore: widget.loanStore,
                recurringPaymentStore: widget.recurringPaymentStore,
                // Approved suggestions can touch the ledger and the SMS queue,
                // which reloads itself when the transactions do.
                onLedgerChanged: _sms.onLedgerChanged,
                onRulesChanged: _sms.rulesChanged,
                smsStore: _sms,
                aiSession: _ai,
                community: widget.community,
              ),
            ]),
          ),
        ),
      ),
      floatingActionButtonLocation: ContentEndFloatLocation(
        maxContentWidth: selectedTab == 0
            ? HomeResponsiveLayout.maxContentWidthFor(
                MediaQuery.sizeOf(context).width,
              )
            : 620,
      ),
      floatingActionButton: switch (selectedTab) {
        0 => Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (UpiSettingsScope.maybeOf(context)?.enabled ?? false) ...[
              FloatingActionButton.small(
                heroTag: 'upi_scan',
                tooltip: 'Scan QR',
                onPressed: () => _openUpi(),
                child: const Icon(Icons.qr_code_scanner),
              ),
              const SizedBox(height: 12),
            ],
            AddFab(onPressed: _openMoneyEntry, tooltip: 'Add transaction'),
          ],
        ),
        1 => AddFab(onPressed: _openMoneyEntry, tooltip: 'Add transaction'),
        2 => AddFab(
          onPressed: () => _budgets.currentState?.addBudget(),
          tooltip: 'Add budget',
        ),
        _ => null,
      },
      // On phones the overlapping sheet still hides the bar from its frost.
      // Wide sheets dock above the bar, so it stays visible but modal-blocked.
      bottomNavigationBar: ValueListenableBuilder<int>(
        valueListenable: AdaptiveSheetRoute.open,
        builder: (context, sheets, child) => ExcludeFocus(
          excluding: sheets > 0,
          child: IgnorePointer(
            ignoring: sheets > 0,
            child: AnimatedOpacity(
              opacity: sheets > 0 && !wide ? 0 : 1,
              // Gone at once when a sheet opens (it slides up over this spot
              // within a frame or two): fading it drew the bar's glass into a
              // fresh layer on every frame of the sheet's entrance, and kept it
              // in the screen the sheet's frost is made from.
              duration: sheets > 0 || wide
                  ? Duration.zero
                  : const Duration(milliseconds: 180),
              child: child,
            ),
          ),
        ),
        child: ListenableBuilder(
          // The More tab shows a dot while suggestions are waiting.
          listenable: _ai,
          builder: (context, _) => LiquidGlassNavBar(
            selectedIndex: selectedTab,
            onDestinationSelected: _selectTab,
            destinations: [
              const LiquidGlassDestination(
                icon: Icons.home_outlined,
                selectedIcon: Icons.home_rounded,
                label: 'Home',
                motion: NavIconMotion.home,
              ),
              const LiquidGlassDestination(
                icon: Icons.receipt_long_outlined,
                selectedIcon: Icons.receipt_long_rounded,
                label: 'Transactions',
                motion: NavIconMotion.transactions,
              ),
              const LiquidGlassDestination(
                icon: Icons.pie_chart_outline_rounded,
                selectedIcon: Icons.pie_chart_rounded,
                label: 'Budgets',
                motion: NavIconMotion.budgets,
              ),
              LiquidGlassDestination(
                icon: Icons.more_horiz_rounded,
                selectedIcon: Icons.more_horiz_rounded,
                label: 'More',
                motion: NavIconMotion.more,
                dot: _ai.pendingSuggestions > 0,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
