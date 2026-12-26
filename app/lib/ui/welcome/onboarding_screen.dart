import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../data/db/app_database.dart';
import '../../data/repositories/account_repository.dart';
import '../../data/community/community_fixes.dart';
import '../../data/repositories/sms_import_repository.dart';
import '../../data/repositories/transaction_repository.dart';
import '../../domain/account.dart';
import '../../domain/currency.dart';
import '../../state/account_store.dart';
import '../../state/appearance_controller.dart';
import '../../state/main_currency_controller.dart';
import '../../state/onboarding.dart';
import '../../state/pro_promotion.dart';
import '../../state/pro_controller.dart';
import '../../state/sms_import_store.dart';
import '../../state/sync_controller.dart';
import '../../state/transaction_store.dart';
import '../components/action_buttons.dart';
import '../components/currency_flag.dart';
import '../components/feature_page.dart';
import '../more/accounts/account_card.dart';
import '../more/accounts/currency_screen.dart';
import '../more/accounts/edit_account_screen.dart';
import '../more/settings/sync/backup_widgets.dart';
import '../more/pro/pro_preview_card.dart';
import '../more/settings/sync/backup_pin_screen.dart';
import '../more/settings/sync/sync_flow.dart';
import 'backup_welcome_screen.dart';
import 'onboarding_design.dart';
import 'onboarding_appearance.dart';
import 'onboarding_pro_benefits.dart';
import '../components/common.dart';
import '../components/free_forever_features.dart';
import 'setup_art.dart';

enum _Step { welcome, pro, currency, appearance, backup, sms, accounts, save }

/// The first-open setup, one step at a time with its buttons at the bottom:
/// a welcome that lists what comes next, the main currency (guessed from the
/// phone's region), Drive backup, then bank SMS (one
/// prompt for SMS and alerts), then the accounts the first scan found, with
/// their balances to check.
class OnboardingScreen extends StatefulWidget {
  const OnboardingScreen({
    super.key,
    required this.database,
    required this.onDone,
    this.sync,
    this.community,
    this.sms,
    this.smsOnly = false,
  });
  final AppDatabase database;
  final SyncController? sync;

  /// Shared SMS rules, downloaded here so the first scan already knows them
  /// rather than waiting for the home screen.
  final CommunitySync? community;

  /// Called once, after the choices are saved.
  final VoidCallback onDone;

  /// The SMS store to use instead of a new one, for tests.
  final SmsImportStore? sms;

  /// Only the SMS step, opened later from Settings: no welcome or backup,
  /// and finishing does not mark the first-run setup as done.
  final bool smsOnly;

  @override
  State<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends State<OnboardingScreen> {
  late final SmsImportStore _sms =
      widget.sms ?? SmsImportStore(SmsImportRepository(widget.database));
  List<_Step>? _steps;
  int _index = 0;

  /// SMS import was on before: nothing to ask or scan.
  bool _smsWasOn = false;
  bool _freshForPromotion = false;
  bool _asking = false, _saving = false, _done = false;

  /// The scan result has been seen and the person went on to the balances.
  bool _checking = false;

  /// The SMS prompt was refused or dismissed: the page stays, with a note.
  bool _smsDenied = false;
  final _scroll = ScrollController();

  // The accounts step reuses the Accounts screen: its own stores, so a card
  // opens the same account page (balance, menu) as in More › Accounts.
  AccountStore? _accountStore;
  TransactionStore? _transactionStore;
  bool _accountsReady = false;
  List<Account>? get _rows => _accountsReady ? _accountStore!.accounts : null;
  String? _error;

  /// The main currency on offer: the phone's region to begin with.
  Currency? _currency;

  _Step? get _step => _steps?[_index];

  @override
  void initState() {
    super.initState();
    _sms.addListener(_smsChanged);
    // Starts now, so it is done by the time the SMS step scans.
    _rules = widget.community?.refresh(force: true);
    _decide();
  }

  /// The shared rules' download, if there is one.
  Future<bool>? _rules;

  @override
  void dispose() {
    _sms.removeListener(_smsChanged);
    if (widget.sms == null) _sms.dispose();
    _transactionStore?.dispose();
    _accountStore?.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _decide() async {
    if (widget.smsOnly) {
      if (!mounted) return;
      setState(() => _steps = [_Step.sms]);
      return;
    }
    _freshForPromotion = await ProPromotion.isFreshDatabase(widget.database);
    final sync = widget.sync;
    // A fresh onboarding should offer backup whenever no account is linked,
    // even if an earlier setup or restored preference marked this step seen.
    // On the web keep the optional step visible even when OAuth is unavailable
    // (missing build configuration or an insecure browser origin).
    var backup = false;
    if (sync != null && (sync.supported || kIsWeb)) {
      try {
        if (sync.supported && sync.status == null) await sync.refresh();
      } catch (_) {
        // A failed lookup must not silently remove the sign-in option.
      }
      backup = sync.status?.email == null;
    }
    if (_sms.supported) {
      try {
        _smsWasOn =
            (await _sms.repository.state()).$1 &&
            await _sms.platform.hasPermission();
      } catch (_) {}
    }
    // Always offered where the app can keep the answer. A currency saved
    // before (restored by Android backup after a reinstall, say) is the one
    // on offer; otherwise the phone's region.
    var currency = false;
    // Not dependOn…: this can run inside initState.
    if (mounted &&
        context.getInheritedWidgetOfExactType<MainCurrencyScope>() != null) {
      try {
        final all = await Currency.load();
        _currency =
            await _savedCurrency(all) ??
            Currency.forRegion(all, Currency.deviceRegion()) ??
            Currency.forRegion(all, 'IN');
        currency = _currency != null;
      } catch (_) {}
    }
    final setup = [
      if (_freshForPromotion &&
          (ProController.enforceLimits || ProController.instance.aiRequiresPro))
        _Step.pro,
      if (currency) _Step.currency,
      if (_freshForPromotion &&
          mounted &&
          context.getInheritedWidgetOfExactType<AppearanceScope>() != null)
        _Step.appearance,
      if (backup) _Step.backup,
      if (_sms.supported) _Step.sms,
    ];
    if (!mounted) return;
    if (setup.isEmpty) return _finish();
    setState(() => _steps = [_Step.welcome, ...setup]);
  }

  void _next() {
    if (_index + 1 < _steps!.length) {
      setState(() => _index++);
    } else {
      _finish();
    }
  }

  /// The main currency saved on an earlier run, if there is one.
  Future<Currency?> _savedCurrency(List<Currency> all) async {
    final prefs = await SharedPreferences.getInstance();
    final text = prefs.getString(MainCurrencyController.preferenceKey);
    if (text == null) return null;
    final saved = jsonDecode(text) as Map<String, dynamic>;
    final byCountry = Currency.forRegion(all, saved['territory'] as String?);
    if (byCountry != null && byCountry.code == saved['code']) return byCountry;
    for (final currency in all) {
      if (currency.code == saved['code']) return currency;
    }
    return null;
  }

  Future<void> _pickCurrency() async {
    final current = _currency!;
    final picked = await Navigator.of(context).push<Currency>(
      FeatureRoute<Currency>(
        CurrencyScreen(
          selectedCode: current.code,
          selectedTerritory: current.territory,
        ),
      ),
    );
    if (picked != null && mounted) setState(() => _currency = picked);
  }

  Future<void> _saveCurrency() async {
    final controller = MainCurrencyScope.maybeOf(context);
    final currency = _currency;
    if (controller != null && currency != null) {
      setState(() {
        _saving = true;
        _error = null;
      });
      try {
        await controller.setCurrency(currency);
      } catch (_) {
        if (!mounted) return;
        setState(() {
          _saving = false;
          _error = 'Could not save the currency. Please try again.';
        });
        return;
      }
      if (!mounted) return;
      setState(() => _saving = false);
    }
    _next();
  }

  Future<void> _connect() async {
    final sync = widget.sync!;
    if ((sync.status?.enabled != true ||
            sync.uploadsHeld ||
            sync.needsAuthorization) &&
        (!await connectDrive(context, sync) || !mounted)) {
      return;
    }
    if (_freshForPromotion) {
      _freshForPromotion = await ProPromotion.isFreshDatabase(widget.database);
    }
    if (!mounted) return;
    // Backups can be locked with a PIN from the start; skipping is fine.
    if (sync.status?.encryption == null) {
      await showBackupPinFlow(
        context,
        purpose: BackupPinPurpose.enable,
        optional: true,
        onSubmit: (pin) => sync.setEncryption(true, pin),
      );
    }
    if (mounted) _next();
  }

  /// One system prompt covers SMS and alerts. Once allowed, the first scan
  /// runs here. Refused or dismissed, the page stays so the choice is
  /// made on purpose: Setup Permissions again, or Skip.
  void _allowSms() {
    if (_smsWasOn) {
      _finish();
      return;
    }
    // The scan adds accounts but holds the transactions it finds: whether to
    // save them is asked on the last step, after the accounts are checked.
    _sms.saveFound = false;
    setState(() {
      _asking = true;
      _smsDenied = false;
    });
    unawaited(
      _rulesThenEnable().whenComplete(() {
        if (!mounted) return;
        if (_sms.enabled) {
          _loadAccounts();
        } else {
          setState(() {
            _asking = false;
            _smsDenied = true;
          });
        }
      }),
    );
  }

  /// Waits (briefly) for the shared rules, so the first scan reads messages
  /// with them; offline or slow, the scan goes ahead without.
  Future<void> _rulesThenEnable() async {
    try {
      await _rules?.timeout(const Duration(seconds: 6));
    } catch (_) {}
    await _sms.enable();
  }

  void _smsChanged() {
    if (!mounted || _steps == null) return;
    if (_step == _Step.sms && _sms.enabled) {
      setState(() {
        _asking = false;
        _steps = [..._steps!, _Step.accounts, _Step.save];
        _index = _steps!.length - 2;
      });
    } else if (_step == _Step.accounts) {
      setState(() {});
    }
  }

  Future<void> _loadAccounts() async {
    final accounts = AccountStore(AccountRepository(widget.database));
    _accountStore = accounts;
    _transactionStore = TransactionStore(
      TransactionRepository(widget.database),
      accounts,
    );
    accounts.addListener(_accountsChanged);
    await accounts.load();
    if (mounted) setState(() => _accountsReady = true);
  }

  void _accountsChanged() {
    if (mounted) setState(() {});
  }

  /// Opens an account on its own page, as Accounts does.
  void _openAccount(Account account) => Navigator.of(context).push(
    FeatureRoute<void>(
      EditAccountScreen(
        store: _accountStore!,
        account: account,
        transactionStore: _transactionStore,
        onboarding: true,
      ),
    ),
  );

  Future<void> _finish() async {
    if (_done) return;
    _done = true;
    final steps = _steps ?? const <_Step>[];
    if (!widget.smsOnly) {
      try {
        await Onboarding.finish(
          sawBackup: steps.contains(_Step.backup),
          freshForPromotion: _freshForPromotion,
        );
      } catch (_) {}
    }
    widget.onDone();
  }

  void _goBack() {
    if (_step != _Step.accounts &&
        _index > 0 &&
        !_saving &&
        !_asking &&
        !(_step == _Step.pro &&
            ProController.instance.activatingLocalPreview) &&
        !(_step == _Step.backup &&
            (widget.sync?.connecting == true ||
                widget.sync?.restoring == true))) {
      setState(() => _index--);
    }
  }

  @override
  Widget build(BuildContext context) {
    final step = _step;
    return PopScope(
      // Back steps back; it can't leave the scan, which is already running.
      canPop: !kIsWeb && (step == null || _index == 0),
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _goBack();
      },
      child: OnboardingFrame(
        child: step == null
            ? Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Image.asset(
                      'assets/images/app_icon.webp',
                      width: 76,
                      height: 76,
                    ),
                    const SizedBox(height: 16),
                    const Text('Getting things ready'),
                    const SizedBox(height: 16),
                    const CircularProgressIndicator(strokeWidth: 3),
                  ],
                ),
              )
            : SetupCrossfade(
                page: step,
                child: SizedBox.expand(child: _page(context, step)),
              ),
      ),
    );
  }

  /// How many steps the dots show: the accounts step joins once SMS is on.
  int get _planned {
    final steps = _steps!;
    return steps.length +
        (steps.contains(_Step.sms) &&
                !_smsWasOn &&
                !steps.contains(_Step.accounts)
            ? 2
            : 0);
  }

  Widget _pageScrollBody(BuildContext context, _Step step) {
    final body = SetupScrollBody(
      controller: step == _Step.accounts ? _scroll : null,
      // Only the accounts step, which has no picture, is centred.
      alignment: step == _Step.accounts
          ? Alignment.center
          : const Alignment(0, -1),
      child: switch (step) {
        _Step.welcome => _WelcomeContent(
          smsSupported: _sms.supported,
          driveSupported: widget.sync?.supported ?? false,
        ),
        _Step.pro => _proContent(context),
        _Step.currency => _currencyContent(context),
        _Step.appearance => const OnboardingAppearance(
          includeProIntroduction: false,
        ),
        _Step.backup => BackupWelcomeContent(
          available: widget.sync?.supported ?? false,
        ),
        _Step.sms => _SmsContent(
          currency: _currency,
          denied: _smsDenied,
          alreadyOn: _smsWasOn,
        ),
        _Step.accounts => _accountsContent(context),
        _Step.save => _saveContent(context),
      },
    );
    // Non-account pages use the platform's own scroll behaviour, including
    // the desktop scrollbar that is attached to their actual ScrollPosition.
    if (step != _Step.accounts) return body;
    // The balances list has its own controller and a permanently visible
    // thumb. Avoid a second automatic desktop scrollbar around it.
    return ScrollConfiguration(
      behavior: ScrollConfiguration.of(context).copyWith(scrollbars: false),
      child: Scrollbar(
        controller: _scroll,
        thumbVisibility: true,
        thickness: 5,
        radius: const Radius.circular(3),
        child: body,
      ),
    );
  }

  Widget _page(BuildContext context, _Step step) => Column(
    children: [
      _header(step),
      Expanded(child: _pageScrollBody(context, step)),
      switch (step) {
        _Step.welcome => _welcomeBar(),
        _Step.pro => _proBar(),
        _Step.currency => _currencyBar(),
        _Step.appearance => Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
          child: SizedBox(
            width: double.infinity,
            child: PillButton(label: 'Continue', onPressed: _next),
          ),
        ),
        _Step.backup => _backupBar(),
        _Step.sms => _smsBar(),
        _Step.accounts => _accountsBar(),
        _Step.save => _saveBar(),
      },
    ],
  );

  /// A consistent header with a visible step count and Back affordance for
  /// touch, mouse and keyboard. The scan remains non-navigable as before.
  Widget _header(_Step step) {
    Widget? skip;
    if (step == _Step.sms && !_smsWasOn) {
      skip = TextButton(
        onPressed: _asking ? null : _finish,
        child: const Text('Skip'),
      );
    } else if (step == _Step.appearance) {
      skip = TextButton(onPressed: _next, child: const Text('Skip'));
    } else if (step == _Step.backup) {
      final sync = widget.sync!;
      skip = ListenableBuilder(
        listenable: sync,
        builder: (context, _) => TextButton(
          onPressed: sync.connecting || sync.restoring ? null : _next,
          child: const Text('Skip'),
        ),
      );
    }
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      child: SizedBox(
        height: 52,
        child: Row(
          children: [
            SizedBox(
              width: 64,
              child: _index > 0 && step != _Step.accounts
                  ? Align(
                      alignment: Alignment.centerLeft,
                      child: IconButton(
                        key: const Key('onboarding-back'),
                        tooltip: 'Back',
                        onPressed: _asking || _saving ? null : _goBack,
                        icon: const Icon(Icons.arrow_back_rounded),
                      ),
                    )
                  : null,
            ),
            Expanded(
              child: Semantics(
                label: 'Step ${_index + 1} of $_planned',
                excludeSemantics: true,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      'Step ${_index + 1} of $_planned',
                      style: theme.textTheme.labelMedium?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 7),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        for (var i = 0; i < _planned; i++)
                          Flexible(
                            child: Container(
                              width: i == _index ? 18 : 8,
                              height: 5,
                              margin: const EdgeInsets.symmetric(horizontal: 3),
                              decoration: BoxDecoration(
                                color: i <= _index
                                    ? theme.colorScheme.primary
                                    : theme.colorScheme.onSurface.withValues(
                                        alpha: .15,
                                      ),
                                borderRadius: BorderRadius.circular(3),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
            SizedBox(width: 64, child: skip),
          ],
        ),
      ),
    );
  }

  Widget _welcomeBar() => Padding(
    padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
    child: SizedBox(
      width: double.infinity,
      child: PillButton(label: 'Get started', onPressed: _next),
    ),
  );

  Widget _proContent(BuildContext context) {
    return OnboardingStage(
      art: Icon(
        Icons.workspace_premium_rounded,
        size: 94,
        color: Theme.of(context).colorScheme.primary,
      ),
      title: 'Try Pro features',
      description: 'Try premium tools for 48 hours without signing in. You can always continue with Free. All-device sync requires a separate Google account preview. No subscription starts here.',
      children: [
        const SizedBox(height: 16),
        const OnboardingProBenefits(),
        const SizedBox(height: 12),
        const ProPreviewCard(),
      ],
    );
  }

  Widget _proBar() => ListenableBuilder(
    listenable: ProController.instance,
    builder: (context, _) => Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
      child: SizedBox(
        width: double.infinity,
        child: PillButton(
          label:
              ProController.instance.featuresUnlocked ||
                  ProController.instance.isPro
              ? 'Continue'
              : 'Continue with Free',
          onPressed: ProController.instance.activatingLocalPreview
              ? null
              : _next,
        ),
      ),
    ),
  );

  Widget _currencyBar() => Padding(
    padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
    child: SizedBox(
      width: double.infinity,
      child: PillButton(
        label: 'Continue',
        loading: _saving,
        onPressed: _saveCurrency,
      ),
    ),
  );

  Widget _currencyContent(BuildContext context) {
    final theme = Theme.of(context);
    final text = theme.textTheme;
    final currency = _currency!;
    return OnboardingStage(
      art: SetupArtwork(
        SetupArt.currency,
        symbol: currencyPrefix(currency.code).trim(),
      ),
      title: 'Choose your currency',
      description: 'Totals are shown in this currency. Each account can still keep its own.',
      children: [
        const SizedBox(height: 18),
        MoneyCard(
          padding: EdgeInsets.zero,
          child: Material(
            type: MaterialType.transparency,
            child: InkWell(
              key: const Key('onboarding-currency'),
              onTap: _saving ? null : _pickCurrency,
              borderRadius: BorderRadius.circular(16),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 16,
                ),
                child: Row(
                  children: [
                    CurrencyFlag(currency.territory),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(currency.code, style: text.titleMedium),
                          Text(currency.name, style: text.bodySmall),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    Icon(
                      Icons.chevron_right_rounded,
                      color: theme.colorScheme.primary,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 12),
        Text('You can change this later in Settings.', style: text.bodySmall),
        if (_error != null) ...[
          const SizedBox(height: 14),
          ErrorBanner(_error!),
        ],
      ],
    );
  }

  Widget _backupBar() {
    final sync = widget.sync!;
    return ListenableBuilder(
      listenable: sync,
      builder: (context, _) {
        final busy = sync.connecting || sync.restoring;
        return Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (sync.actionError != null) ...[
                ErrorBanner(sync.actionError!),
                const SizedBox(height: 12),
              ],
              if (sync.status?.enabled == true &&
                  !sync.uploadsHeld &&
                  !sync.needsAuthorization)
                SizedBox(
                  width: double.infinity,
                  child: PillButton(
                    label: 'Continue',
                    loading: busy,
                    onPressed: _connect,
                  ),
                )
              else if (sync.supported) ...[
                GoogleSignInButton(
                  label: 'Sign in with Google',
                  busy: busy,
                  busyLabel: sync.restoring ? 'Restoring your data…' : null,
                  onPressed: _connect,
                ),
                const SizedBox(height: 6),
                TextButton(
                  onPressed: busy ? null : _next,
                  child: const Text('Continue without signing in'),
                ),
              ] else
                SizedBox(
                  width: double.infinity,
                  child: PillButton(
                    label: 'Continue offline',
                    onPressed: _next,
                  ),
                ),
            ],
          ),
        );
      },
    );
  }

  Widget _smsBar() => Padding(
    padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
    child: SizedBox(
      width: double.infinity,
      child: PillButton(
        label: _smsWasOn ? 'Finish' : 'Allow SMS',
        loading: _asking,
        onPressed: _allowSms,
      ),
    ),
  );

  Widget _accountsBar() {
    final rows = _rows;
    // Scanning (rows not known yet): Finish is disabled until the scan is
    // done. The result comes next, then the balances, each only when the
    // person chooses to go on.
    final onResult = rows != null && rows.isNotEmpty && !_checking;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
      child: SizedBox(
        width: double.infinity,
        child: PillButton(
          label: onResult
              ? 'Check accounts'
              : rows != null && rows.isNotEmpty
              ? 'Continue'
              : 'Finish',
          loading: _saving,
          onPressed: rows == null
              ? null
              : onResult
              ? () => setState(() => _checking = true)
              : rows.isEmpty || _sms.foundTransactions == 0
              ? _finish
              : _next,
        ),
      ),
    );
  }

  Widget _saveBar() => Padding(
    padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PillButton(
          label: 'Save found transactions',
          loading: _saving,
          onPressed: _saving ? null : () => _chooseSaving(true),
        ),
        const SizedBox(height: 10),
        PillButton(
          label: 'Start from today',
          primary: false,
          onPressed: _saving ? null : () => _chooseSaving(false),
        ),
      ],
    ),
  );

  /// Saves what the scan found, or sets it aside so only new SMS are saved.
  /// The accounts stay as they are either way.
  Future<void> _chooseSaving(bool saveFound) async {
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      if (saveFound) {
        await _sms.saveReady();
      } else {
        await _sms.dismissPending();
      }
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = 'Could not save. Please try again.';
      });
      return;
    }
    await _finish();
  }

  Widget _saveContent(BuildContext context) {
    final number = NumberFormat.decimalPattern();
    final found = _sms.foundTransactions;
    return OnboardingStage(
      art: const SetupArtwork(SetupArt.save),
      title: 'Import past transactions?',
      description:
          'Save the ${number.format(found)} '
          '${found == 1 ? 'transaction' : 'transactions'} found in your SMS, '
          'or start fresh from today. Your accounts stay either way.',
      children: [
        if (_error != null) ...[
          const SizedBox(height: 14),
          ErrorBanner(_error!),
        ],
      ],
    );
  }

  /// Actual result counts, before checking/editing the found accounts.
  Widget _scanResult(BuildContext context, List<Account> rows) {
    final number = NumberFormat.decimalPattern();
    return OnboardingStage(
      art: const SetupArtwork(SetupArt.found),
      title: 'Here is what we found',
      description: 'Review these accounts before importing your transactions. Bank SMS may not contain the latest balance.',
      children: [
        const SizedBox(height: 18),
        _Figures([
          (number.format(_sms.foundTransactions), 'Transactions'),
          (number.format(_sms.foundAccounts.length), 'Accounts'),
        ]),
        if (_sms.error != null) ...[
          const SizedBox(height: 14),
          ErrorBanner(_sms.error!),
        ],
      ],
    );
  }

  Widget _accountsContent(BuildContext context) {
    final theme = Theme.of(context);
    final text = theme.textTheme;
    final number = NumberFormat.decimalPattern();
    final muted = text.bodyMedium?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
      height: 1.5,
    );
    final rows = _rows;
    if (rows == null) {
      return OnboardingStage(
        art: const SetupArtwork(SetupArt.sms),
        title: 'Reading your bank messages',
        description: _sms.importing
            ? 'Saving your transactions.'
            : '${number.format(_sms.scannedMessages)} checked so far',
        children: [
          const SizedBox(height: 18),
          const LinearProgressIndicator(
            minHeight: 3,
            borderRadius: BorderRadius.all(Radius.circular(2)),
          ),
          const SizedBox(height: 18),
          _Figures([
            (number.format(_sms.foundTransactions), 'Transactions'),
            (number.format(_sms.foundAccounts.length), 'Accounts'),
          ]),
        ],
      );
    }
    if (rows.isNotEmpty && !_checking) return _scanResult(context, rows);
    final saved = _sms.foundTransactions;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          rows.isEmpty ? 'All set' : 'Check your balances',
          style: text.headlineMedium?.copyWith(fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 10),
        Text(
          rows.isEmpty
              ? 'No bank messages found. New supported messages will be tracked automatically.'
              : [
                  if (saved > 0)
                    '${number.format(saved)} ${saved == 1 ? 'transaction' : 'transactions'} found.',
                  'Tap any account to check or correct its balance.',
                ].join(' '),
          style: muted,
        ),
        if (_sms.error != null) ...[
          const SizedBox(height: 14),
          ErrorBanner(_sms.error!),
        ],
        const SizedBox(height: 20),
        for (final account in rows) ...[
          AccountCard(
            account: account,
            showTransactionCount: false,
            subtitle: account.balanceReportedAt != null
                ? 'Balance from your SMS'
                : 'Tap to check the balance',
            onTap: () => _openAccount(account),
          ),
          const SizedBox(height: 12),
        ],
        if (_error != null) ErrorBanner(_error!),
        const SizedBox(height: 8),
      ],
    );
  }
}

/// The first page shows what this app does, before asking for permissions
/// or an account. SMS examples belong on the separate SMS page.
class _WelcomeContent extends StatelessWidget {
  const _WelcomeContent({
    required this.smsSupported,
    required this.driveSupported,
  });
  final bool smsSupported, driveSupported;

  @override
  Widget build(BuildContext context) => OnboardingStage(
    art: const SetupArtwork(SetupArt.welcome),
    title: 'Welcome to Simple Money',
    description: smsSupported
        ? 'See where your money goes. Supported bank SMS can become categorized transactions automatically.'
        : 'See where your money goes. Track accounts, spending, and budgets in one place.',
    children: [
      const SizedBox(height: 16),
      FreeForeverFeatures(
        smsSupported: smsSupported,
        driveSupported: driveSupported,
      ),
      const SizedBox(height: 12),
      const OnboardingTrust(),
    ],
  );
}

/// Describe access before any Android prompt; an already-enabled setting
/// stays enabled without a redundant permission question.
class _SmsContent extends StatelessWidget {
  const _SmsContent({
    this.denied = false,
    this.alreadyOn = false,
    this.currency,
  });
  final Currency? currency;
  final bool denied, alreadyOn;

  @override
  Widget build(BuildContext context) => OnboardingStage(
    art: const SetupArtwork(SetupArt.sms),
    title: alreadyOn
        ? 'SMS tracking is already on'
        : 'Track spending automatically',
    description: alreadyOn
        ? 'Your existing SMS setting stays enabled. No new permission is needed.'
        : 'Recognize supported bank messages, record transactions and suggest categories without typing them yourself.',
    children: [
      const SizedBox(height: 18),
      const OnboardingInfoCard([
        (Icons.phone_android_rounded, 'SMS processing happens on your phone.'),
        (
          Icons.mark_chat_read_outlined,
          'Only bank messages are used. OTPs and chats are skipped.',
        ),
        (Icons.toggle_off_outlined, 'Turn it off anytime in Settings.'),
      ]),
      if (denied) ...[
        const SizedBox(height: 12),
        const ErrorBanner(
          'Permission was not given. Tap Allow SMS to try again, or allow it in Android Settings > Apps > Simple Money > Permissions.',
        ),
      ],
      if (!alreadyOn) ...[
        const SizedBox(height: 14),
        OnboardingSmsExample(currency: currency),
        const SizedBox(height: 12),
        Text(
          'Android will ask to allow SMS and notifications. Skip to enter transactions yourself.',
          style: Theme.of(context).textTheme.bodySmall,
        ),
      ],
    ],
  );
}

/// Big numbers side by side, with what they count under them.
class _Figures extends StatelessWidget {
  const _Figures(this.figures);
  final List<(String, String)> figures;
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return MoneyCard(
      padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 8),
      child: Row(
        children: [
          for (final (value, label) in figures)
            Expanded(
              child: Column(
                children: [
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      value,
                      style: theme.textTheme.headlineSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    label,
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodySmall,
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
