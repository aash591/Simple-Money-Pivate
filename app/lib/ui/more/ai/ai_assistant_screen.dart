import 'dart:async';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

import '../../../data/agent/ai_session.dart';
import '../../../state/pro_controller.dart';
import '../../components/action_buttons.dart';
import '../../components/app_toast.dart';
import '../../components/choice_list_sheet.dart';
import '../../components/common.dart';
import '../../components/confirmation_alert.dart';
import '../../components/feature_page.dart';
import '../../components/info_guide.dart';
import '../../components/menu_list.dart';
import '../../components/segmented_pill.dart';
import '../../components/text_entry_alert.dart';
import '../pro/pro_screen.dart';
import 'ai_assistant_guide.dart';
import 'ai_suggestions_screen.dart';

enum _AiProvider {
  chatgpt('ChatGPT'),
  claude('Claude'),
  other('Other AI app');

  const _AiProvider(this.label);
  final String label;
}

/// A control center for everyday AI use, separate from one-time setup.
class AiAssistantScreen extends StatefulWidget {
  const AiAssistantScreen({
    super.key,
    required this.controller,
    this.onOpenSuggestions,
  });
  final AiSessionController controller;
  final Future<void> Function(BuildContext)? onOpenSuggestions;
  @override
  State<AiAssistantScreen> createState() => _AiAssistantScreenState();
}

class _AiAssistantScreenState extends State<AiAssistantScreen>
    with WidgetsBindingObserver {
  AiSessionController get _ai => widget.controller;
  int _minutes = 30;
  bool _busy = false;
  String? _error;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_refresh());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  Future<void> _refresh() async {
    try {
      await Future.wait([_ai.refreshConnections(), _ai.refreshSuggestions()]);
    } catch (e) {
      if (mounted) setState(() => _error = _errorMessage(e));
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) unawaited(_refresh());
  }

  Future<void> _do(Future<void> Function() action) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await action();
    } catch (e) {
      _error = _errorMessage(e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _connect(BuildContext context) async {
    if (_ai.relayUrl == null) {
      try {
        await _editRelay(context, _ai);
      } catch (e) {
        if (mounted) setState(() => _error = _errorMessage(e));
      }
      if (!context.mounted || _ai.relayUrl == null) return;
    }
    final provider = await showChoiceListSheet<_AiProvider>(
      context,
      title: 'Choose your AI app',
      selected: null,
      items: [
        for (final p in _AiProvider.values)
          ChoiceItem(
            value: p,
            icon: AiAppLogo(p.label, size: 32),
            label: p.label,
            subtitle: p == _AiProvider.other ? 'Remote MCP with OAuth' : null,
          ),
      ],
    );
    if (provider == null || !context.mounted) return;
    await Navigator.of(context).push(
      FeatureRoute<void>(
        _AiConnectScreen(
          controller: _ai,
          provider: provider,
          minutes: _minutes,
        ),
      ),
    );
    if (mounted) await _refresh();
  }

  Future<void> _openSuggestions(BuildContext context) async {
    final open = widget.onOpenSuggestions;
    if (open != null) {
      await open(context);
    } else {
      await Navigator.of(
        context,
      ).push(FeatureRoute<void>(AiSuggestionsScreen(database: _ai.database)));
    }
    if (mounted) await _ai.refreshSuggestions();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _ai,
    builder: (context, _) {
      final connected = _ai.connections.isNotEmpty;
      final active = _ai.status != AiSessionStatus.off;
      return FeaturePage(
        title: 'AI assistant',
        actions: const [InfoGuideButton(aiAssistantGuide)],
        child: RefreshIndicator(
          onRefresh: _refresh,
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(18, 8, 18, 32),
            children: [
              MoneyCard(
                child: active || connected
                    ? _session(context)
                    : _welcome(context),
              ),
              if (_error ?? _ai.error case final error?)
                Padding(
                  padding: const EdgeInsets.fromLTRB(4, 8, 4, 0),
                  child: _ErrorText(error),
                ),
              const SizedBox(height: appCardGap),
              MenuGroup(
                label: 'Your AI assistant',
                children: [
                  MenuRow(
                    icon: Icons.task_alt_rounded,
                    title: 'Review suggestions',
                    subtitle: _ai.pendingSuggestions == 0
                        ? 'No changes waiting'
                        : '${_ai.pendingSuggestions} waiting for your approval',
                    trailing: _ai.pendingSuggestions == 0
                        ? null
                        : Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Badge.count(count: _ai.pendingSuggestions),
                              const SizedBox(width: 8),
                              const Icon(Icons.chevron_right_rounded, size: 22),
                            ],
                          ),
                    onTap: () => _openSuggestions(context),
                  ),
                  MenuRow(
                    icon: Icons.link_rounded,
                    title: 'Connected apps',
                    subtitle: connected
                        ? '${_ai.connections.length} connected'
                        : 'Manage access and connect apps',
                    onTap: () async {
                      await Navigator.of(context).push(
                        FeatureRoute<void>(
                          _ConnectedAppsScreen(
                            controller: _ai,
                            onConnect: _connect,
                          ),
                        ),
                      );
                      if (mounted) await _refresh();
                    },
                  ),
                  MenuRow(
                    icon: Icons.chat_bubble_outline_rounded,
                    title: 'Ideas for what to ask',
                    subtitle: 'Copy a ready-to-use question',
                    onTap: () => openInfoGuide(context, aiPromptGuide),
                  ),
                ],
              ),
              if (_ai.pairing != null && (active || connected)) ...[
                const SizedBox(height: appCardGap),
                MoneyCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        'Connection in progress',
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      const SizedBox(height: 6),
                      _muted(
                        context,
                        'A connection code is still valid. Resume setup to use it.',
                      ),
                      const SizedBox(height: 12),
                      PillButton(
                        label: 'Resume setup',
                        primary: false,
                        onPressed: () => _connect(context),
                      ),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: appCardGap),
              ListenableBuilder(
                listenable: ProController.instance,
                builder: (context, _) => ProController.instance.aiUnlocked
                    ? const SizedBox.shrink()
                    : Padding(
                        padding: const EdgeInsets.only(bottom: appCardGap),
                        child: MoneyCard(
                          padding: EdgeInsets.zero,
                          child: MenuRow(
                            icon: Icons.workspace_premium_rounded,
                            title: 'AI questions and fixes are Pro',
                            subtitle:
                                'Teach new SMS or statement formats for free',
                            onTap: () => Navigator.of(context)
                                .push(FeatureRoute<void>(const ProScreen())),
                          ),
                        ),
                      ),
              ),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    Icons.shield_outlined,
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                    size: 20,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _muted(
                      context,
                      'AI apps access records only during an active session. Review suggested changes before they are applied.',
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      );
    },
  );
  Widget _welcome(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const Center(child: AiLogos(size: 48)),
      const SizedBox(height: 14),
      Text(
        'Ask AI about your money',
        textAlign: TextAlign.center,
        style: Theme.of(context).textTheme.titleLarge,
      ),
      const SizedBox(height: 6),
      _muted(
        context,
        'Connect ChatGPT or Claude to understand spending, organize transactions and teach new payment formats.',
        center: true,
      ),
      const SizedBox(height: 18),
      PillButton(
        label: _ai.pairing == null
            ? 'Connect an AI app'
            : 'Continue connecting',
        onPressed: () => _connect(context),
      ),
    ],
  );
  Widget _session(BuildContext context) {
    final theme = Theme.of(context);
    final active = _ai.status != AiSessionStatus.off;
    final live = _ai.status == AiSessionStatus.live;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            const AiLogos(size: 34),
            const SizedBox(width: 10),
            Expanded(
              child: Text('AI access', style: theme.textTheme.titleMedium),
            ),
            _AccessStatus(active: active, live: live),
          ],
        ),
        const SizedBox(height: 16),
        if (active) ...[
          _Countdown(endsAt: _ai.endsAt, session: true),
          if (_ai.endsAt case final end?)
            _muted(context, 'Ends at ${DateFormat.jm().format(end)}'),
          const SizedBox(height: 8),
          _muted(
            context,
            live
                ? 'Connected apps can read data and suggest changes now.'
                : 'Establishing the connection. You can stop access anytime.',
          ),
          if (kIsWeb) _muted(context, 'Keep SimpleMoney open in this tab.'),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: PillButton(
                  label: 'Stop access',
                  primary: false,
                  onPressed: _busy ? null : () => _do(_ai.stop),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: PillButton(
                  label: '+15 min',
                  onPressed: _busy ? null : _ai.extend,
                ),
              ),
            ],
          ),
        ] else ...[
          Text('Ready to start', style: theme.textTheme.titleLarge),
          const SizedBox(height: 4),
          _muted(
            context,
            'Choose how long your connected apps can access your records.',
          ),
          const SizedBox(height: 14),
          SegmentedPill<int>(
            segments: const [
              PillSegment(15, '15 min'),
              PillSegment(30, '30 min'),
              PillSegment(60, '1 hour'),
            ],
            value: _minutes,
            onChanged: (m) => setState(() => _minutes = m),
          ),
          const SizedBox(height: 12),
          PillButton(
            label: 'Start session',
            loading: _busy,
            onPressed: () => _do(() => _ai.start(Duration(minutes: _minutes))),
          ),
        ],
      ],
    );
  }
}

/// The one-time connection flow, specific to the chosen AI app.
class _AiConnectScreen extends StatefulWidget {
  const _AiConnectScreen({
    required this.controller,
    required this.provider,
    required this.minutes,
  });
  final AiSessionController controller;
  final _AiProvider provider;
  final int minutes;
  @override
  State<_AiConnectScreen> createState() => _AiConnectScreenState();
}

class _AiConnectScreenState extends State<_AiConnectScreen>
    with WidgetsBindingObserver {
  AiSessionController get _ai => widget.controller;
  late final Set<String> _before;
  Timer? _poll;
  bool _busy = false, _checking = false, _copied = false;
  String? _error;
  bool get _connected => _ai.connections.any((c) => !_before.contains(c.id));
  bool get _codeJustUsed =>
      _ai.pairedAt != null &&
      DateTime.now().difference(_ai.pairedAt!) < const Duration(seconds: 45);

  @override
  void initState() {
    super.initState();
    _before = _ai.connections.map((c) => c.id).toSet();
    WidgetsBinding.instance.addObserver(this);
    _poll = Timer.periodic(const Duration(seconds: 5), (_) {
      if ((_ai.pairing != null || _codeJustUsed) && !_connected) {
        unawaited(_check());
      }
    });
  }

  @override
  void dispose() {
    _poll?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) unawaited(_check());
  }

  Future<void> _check() async {
    if (_checking) return;
    if (mounted) setState(() => _checking = true);
    try {
      await _ai.refreshConnections();
    } catch (e) {
      _error = _errorMessage(e);
    } finally {
      if (mounted) setState(() => _checking = false);
    }
  }

  Future<void> _getCode() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final pairing = await _ai.pairingCode();
      await Clipboard.setData(ClipboardData(text: pairing.code));
      if (_ai.status == AiSessionStatus.off)
        await _ai.start(Duration(minutes: widget.minutes));
      if (mounted) showAppToast(context, 'Code copied');
    } catch (e) {
      _error = _errorMessage(e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  List<String> get _path => switch (widget.provider) {
    _AiProvider.chatgpt => ['ChatGPT', 'Plugins', '+', 'Add custom MCP server'],
    _AiProvider.claude => [
      'Claude',
      'Connectors',
      '+ Add',
      'Add custom connector',
    ],
    _AiProvider.other => ['Your AI app', 'Add remote MCP connector'],
  };
  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _ai,
    builder: (context, _) {
      final pairing = _ai.pairing;
      final theme = Theme.of(context);
      final active = _ai.status != AiSessionStatus.off;
      return FeaturePage(
        title: 'Connect ${widget.provider.label}',
        child: ListView(
          padding: const EdgeInsets.fromLTRB(18, 8, 18, 28),
          children: [
            MoneyCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      AiAppLogo(widget.provider.label, size: 42),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          _connected
                              ? 'Connected successfully'
                              : 'Link your AI app',
                          style: theme.textTheme.titleLarge,
                        ),
                      ),
                      if (_connected)
                        Icon(
                          Icons.check_circle_rounded,
                          color: theme.colorScheme.primary,
                        ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  _muted(
                    context,
                    _connected
                        ? 'Your connected app is ready. Return to AI assistant.'
                        : 'You only need to do this once for each app.',
                  ),
                  if (_connected) ...[
                    const SizedBox(height: 16),
                    PillButton(
                      label: 'Done',
                      onPressed: () => Navigator.pop(context),
                    ),
                  ],
                ],
              ),
            ),
            if (!_connected) ...[
              const SizedBox(height: appCardGap + 6),
              _StepHeading(1, 'Add SimpleMoney in ${widget.provider.label}'),
              MoneyCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Text(
                      'Open the AI app on the web or desktop. Name the connection SimpleMoney.',
                    ),
                    const SizedBox(height: 10),
                    GuidePath(_path),
                    if (widget.provider == _AiProvider.chatgpt) ...[
                      const SizedBox(height: 6),
                      _muted(
                        context,
                        'Older Apps settings: use Apps > Create. Account eligibility may vary.',
                      ),
                    ],
                    const SizedBox(height: 12),
                    if (_ai.connectorUrl case final url?) ...[
                      SelectableText(url, style: theme.textTheme.bodySmall),
                      const SizedBox(height: 8),
                      PillButton(
                        label: _copied
                            ? 'Copy link again'
                            : 'Copy connection link',
                        primary: false,
                        onPressed: () async {
                          await _copyText(
                            context,
                            url,
                            'Connection link copied',
                          );
                          if (mounted) setState(() => _copied = true);
                        },
                      ),
                    ],
                    const SizedBox(height: 8),
                    _muted(
                      context,
                      'Paste the link as the server address. Use OAuth sign-in, then continue to connect.',
                    ),
                  ],
                ),
              ),
              const SizedBox(height: appCardGap + 6),
              const _StepHeading(2, 'Sign in with a connection code'),
              MoneyCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _muted(
                      context,
                      'When the AI app asks for a code, return here. '
                      '${active ? 'Your access session is already on.' : 'Getting a code starts a ${widget.minutes}-minute access session.'}',
                    ),
                    const SizedBox(height: 12),
                    if (pairing == null && _codeJustUsed)
                      const Text('Code used. Checking for the connected app…')
                    else if (pairing == null)
                      PillButton(
                        label: 'Get connection code',
                        loading: _busy,
                        onPressed: _getCode,
                      )
                    else ...[
                      Center(
                        child: SelectableText(
                          pairing.code.length == 6
                              ? '${pairing.code.substring(0, 3)} ${pairing.code.substring(3)}'
                              : pairing.code,
                          style: theme.textTheme.displaySmall?.copyWith(
                            fontWeight: FontWeight.w700,
                            letterSpacing: 4,
                          ),
                        ),
                      ),
                      Center(
                        child: _Countdown(
                          endsAt: pairing.expiresAt,
                          session: false,
                          onExpire: () {
                            if (mounted) setState(() {});
                          },
                        ),
                      ),
                      const SizedBox(height: 10),
                      PillButton(
                        label: 'Copy code',
                        primary: false,
                        onPressed: () =>
                            _copyText(context, pairing.code, 'Code copied'),
                      ),
                      if (!active) ...[
                        const SizedBox(height: 8),
                        PillButton(
                          label: 'Start access',
                          loading: _busy,
                          onPressed: _getCode,
                        ),
                      ],
                    ],
                    if (_error case final error?)
                      Padding(
                        padding: const EdgeInsets.only(top: 10),
                        child: _ErrorText(error),
                      ),
                    const SizedBox(height: 8),
                    _muted(
                      context,
                      'Paste the code only in the SimpleMoney sign-in prompt. It expires automatically.',
                    ),
                  ],
                ),
              ),
              const SizedBox(height: appCardGap + 6),
              const _StepHeading(3, 'Check that it connected'),
              MoneyCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _muted(
                      context,
                      _ai.pairedAt == null
                          ? 'Complete sign-in in your AI app, then return to check.'
                          : 'The code was used. Check the connected apps to confirm.',
                    ),
                    const SizedBox(height: 12),
                    PillButton(
                      label: 'Check connection',
                      loading: _checking,
                      primary: false,
                      onPressed: _check,
                    ),
                    if (_ai.error case final error?)
                      Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: _ErrorText(error),
                      ),
                  ],
                ),
              ),
            ],
            if (active) ...[
              const SizedBox(height: 12),
              TextButton.icon(
                onPressed: _busy
                    ? null
                    : () async {
                        try {
                          await _ai.stop();
                        } catch (e) {
                          if (mounted)
                            setState(() => _error = _errorMessage(e));
                        }
                      },
                icon: const Icon(Icons.stop_circle_outlined),
                label: const Text('Stop AI access'),
              ),
            ],
          ],
        ),
      );
    },
  );
}

class _ConnectedAppsScreen extends StatefulWidget {
  const _ConnectedAppsScreen({
    required this.controller,
    required this.onConnect,
  });
  final AiSessionController controller;
  final Future<void> Function(BuildContext) onConnect;
  @override
  State<_ConnectedAppsScreen> createState() => _ConnectedAppsScreenState();
}

class _ConnectedAppsScreenState extends State<_ConnectedAppsScreen> {
  AiSessionController get _ai => widget.controller;
  bool _busy = false;
  String? _error;
  Future<void> _do(Future<void> Function() action) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await action();
    } catch (e) {
      _error = _errorMessage(e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _ai,
    builder: (context, _) => FeaturePage(
      title: 'Connected apps',
      actions: [
        IconButton(
          tooltip: 'Refresh',
          icon: const Icon(Icons.refresh_rounded),
          onPressed: _busy ? null : () => _do(_ai.refreshConnections),
        ),
      ],
      child: ListView(
        padding: const EdgeInsets.fromLTRB(18, 8, 18, 28),
        children: [
          if (_ai.connections.isEmpty)
            MoneyCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Center(child: AiLogos(size: 46)),
                  const SizedBox(height: 14),
                  Text(
                    'No AI apps connected',
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  const SizedBox(height: 6),
                  _muted(
                    context,
                    'Connect an app once, then start a timed session whenever you need help.',
                    center: true,
                  ),
                ],
              ),
            )
          else
            MenuGroup(
              label: 'Connected to SimpleMoney',
              children: [
                for (final connection in _ai.connections)
                  MenuRow(
                    icon: Icons.link_rounded,
                    leading: AiAppLogo(connection.clientName),
                    title: connection.clientName,
                    subtitle:
                        '${connection.canSuggest ? 'Read and suggest' : 'Read only'} · ${_lastUsed(connection.lastUsedAt)}',
                    trailing: IconButton(
                      tooltip: 'Disconnect ${connection.clientName}',
                      icon: const Icon(Icons.link_off_rounded),
                      color: Theme.of(context).colorScheme.error,
                      onPressed: _busy
                          ? null
                          : () async {
                              if (await showConfirmationAlert(
                                context,
                                title: 'Disconnect ${connection.clientName}?',
                                message: 'It will lose access and need to connect again.',
                                confirmLabel: 'Disconnect',
                              )) {
                                await _do(() => _ai.disconnect(connection));
                              }
                            },
                    ),
                  ),
              ],
            ),
          const SizedBox(height: appCardGap),
          PillButton(
            label: _ai.connections.isEmpty
                ? 'Connect an app'
                : 'Connect another app',
            onPressed: _busy ? null : () => widget.onConnect(context),
          ),
          const SizedBox(height: 20),
          MenuGroup(
            label: 'Advanced',
            children: [
              MenuRow(
                icon: Icons.settings_ethernet_rounded,
                title: 'Connection address (MCP)',
                subtitle: _ai.relayUrl == null
                    ? 'Not configured'
                    : 'Custom relay settings',
                onTap: _busy ? null : () => _do(() => _editRelay(context, _ai)),
              ),
              if (_ai.connections.isNotEmpty)
                MenuRow(
                  icon: Icons.link_off_rounded,
                  title: 'Disconnect all apps',
                  tint: Theme.of(context).colorScheme.error,
                  onTap: _busy
                      ? null
                      : () async {
                          if (await showConfirmationAlert(
                            context,
                            title: 'Disconnect all apps?',
                            message: 'This stops the current session and signs out all connected AI apps.',
                            confirmLabel: 'Disconnect all',
                          )) {
                            await _do(_ai.disconnectAll);
                          }
                        },
                ),
            ],
          ),
          if (_error ?? _ai.error case final error?)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: _ErrorText(error),
            ),
        ],
      ),
    ),
  );
}

Future<void> _editRelay(BuildContext context, AiSessionController ai) async {
  final value = await showTextEntryAlert(
    context,
    title: 'Connection relay address',
    message: 'Advanced setting. Use your trusted HTTPS relay address.',
    initialValue: ai.relayUrl ?? '',
    hintText: 'https://example.com',
    maxLength: 200,
    keyboardType: TextInputType.url,
    allowEmpty: false,
  );
  if (value == null || !context.mounted) return;
  if (ai.relayUrl != null &&
      ai.connections.isNotEmpty &&
      !await showConfirmationAlert(
        context,
        title: 'Change connection relay?',
        message: 'The session stops and connected apps will need to be linked again.',
        confirmLabel: 'Change',
      ))
    return;
  await ai.setRelayUrl(value);
}

Future<void> _copyText(BuildContext context, String value, String label) async {
  await Clipboard.setData(ClipboardData(text: value));
  if (context.mounted) showAppToast(context, label, icon: Icons.copy_rounded);
}

String _errorMessage(Object e) =>
    e is AiRelayException ? e.message : 'Something went wrong. Try again.';
String _lastUsed(DateTime? at) {
  if (at == null) return 'Not used yet';
  final ago = DateTime.now().difference(at);
  if (ago.inMinutes < 2) return 'Used just now';
  if (ago.inHours < 1) return 'Used ${ago.inMinutes} min ago';
  if (ago.inDays < 1) return 'Used ${ago.inHours} h ago';
  if (ago.inDays == 1) return 'Used yesterday';
  return 'Used ${ago.inDays} days ago';
}

Widget _muted(BuildContext context, String text, {bool center = false}) => Text(
  text,
  textAlign: center ? TextAlign.center : null,
  style: Theme.of(context).textTheme.bodyMedium
      ?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
);

class _ErrorText extends StatelessWidget {
  const _ErrorText(this.message);
  final String message;
  @override
  Widget build(BuildContext context) => Semantics(
    liveRegion: true,
    child: Text(
      message,
      style: TextStyle(color: Theme.of(context).colorScheme.error),
    ),
  );
}

class _AccessStatus extends StatelessWidget {
  const _AccessStatus({required this.active, required this.live});
  final bool active, live;
  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final color = live
        ? Colors.green
        : active
        ? Colors.orange
        : scheme.onSurfaceVariant;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: color.withValues(alpha: .12),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.circle, size: 8, color: color),
          const SizedBox(width: 6),
          Text(
            live
                ? 'Active'
                : active
                ? 'Connecting'
                : 'Off',
            style: Theme.of(context).textTheme.labelMedium
                ?.copyWith(color: color, fontWeight: FontWeight.w600),
          ),
        ],
      ),
    );
  }
}

/// Local countdown: never rebuild the entire assistant page every second.
class _Countdown extends StatefulWidget {
  const _Countdown({
    required this.endsAt,
    required this.session,
    this.onExpire,
  });
  final DateTime? endsAt;
  final bool session;
  final VoidCallback? onExpire;
  @override
  State<_Countdown> createState() => _CountdownState();
}

class _CountdownState extends State<_Countdown> {
  Timer? _timer;
  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      if (widget.endsAt?.isBefore(DateTime.now()) == true)
        widget.onExpire?.call();
      setState(() {});
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final left = widget.endsAt?.difference(DateTime.now());
    final seconds = left == null || left.isNegative ? 0 : left.inSeconds;
    final text = seconds == 0
        ? (widget.session ? 'Ending…' : 'Code expired')
        : '${seconds ~/ 60}:${(seconds % 60).toString().padLeft(2, '0')} ${widget.session ? 'left' : 'until expiry'}';
    return Text(
      text,
      style: widget.session
          ? Theme.of(context).textTheme.headlineMedium
                ?.copyWith(fontWeight: FontWeight.w700)
          : Theme.of(context).textTheme.bodyMedium?.copyWith(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
    );
  }
}

class _StepHeading extends StatelessWidget {
  const _StepHeading(this.number, this.label);
  final int number;
  final String label;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
    child: Row(
      children: [
        CircleAvatar(
          radius: 12,
          backgroundColor: Theme.of(context).colorScheme.primary
              .withValues(alpha: .12),
          child: Text(
            '$number',
            style: TextStyle(
              color: Theme.of(context).colorScheme.primary,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Text(label, style: Theme.of(context).textTheme.titleSmall),
        ),
      ],
    ),
  );
}
