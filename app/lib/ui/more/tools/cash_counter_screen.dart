import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../domain/account.dart';
import '../../../domain/cash_counter.dart';
import '../../../domain/currency.dart';
import '../../../state/main_currency_controller.dart';
import '../../components/action_buttons.dart';
import '../../components/adaptive_sheet.dart';
import '../../components/app_toast.dart';
import '../../components/common.dart';
import '../../components/confirmation_alert.dart';
import '../../components/currency_flag.dart';
import '../../components/feature_page.dart';
import '../../components/money_amount_text.dart';
import '../../components/money_text.dart';
import '../accounts/currency_screen.dart';

/// A local cash-counting worksheet. It never creates a transaction or edits a
/// balance, even when the currency matches an account.
class CashCounterScreen extends StatefulWidget {
  const CashCounterScreen({super.key});

  @override
  State<CashCounterScreen> createState() => _CashCounterScreenState();
}

class _CashCounterScreenState extends State<CashCounterScreen> {
  late Currency _currency;
  bool _initialized = false;
  final _counts = <int, TextEditingController>{};
  final _custom = <int>{};

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_initialized) return;
    _initialized = true;
    final main = MainCurrencyScope.maybeOf(context);
    _currency = Currency(
      country: '',
      territory: main?.territory ?? 'IN',
      code: main?.code ?? 'INR',
      name: main?.code ?? 'INR',
      digits: main?.digits ?? 2,
    );
    _seedRows();
  }

  void _seedRows() {
    for (final face in cashDenominations(_currency.code, _currency.digits)) {
      _counts[face] = TextEditingController();
    }
  }

  @override
  void dispose() {
    for (final controller in _counts.values) {
      controller.dispose();
    }
    super.dispose();
  }

  bool get _hasCounts => _counts.values.any(
    (c) => c.text.trim().isNotEmpty && parseCashCount(c.text) != 0,
  );

  String _money(int n) =>
      formatAccountMoney(n, currency: _currency.code, digits: _currency.digits);

  Future<void> _pickCurrency() async {
    FocusManager.instance.primaryFocus?.unfocus();
    final picked = await Navigator.of(context).push<Currency>(
      FeatureRoute<Currency>(
        CurrencyScreen(
          selectedCode: _currency.code,
          selectedTerritory: _currency.territory.isEmpty
              ? null
              : _currency.territory,
        ),
      ),
    );
    if (!mounted || picked == null) return;
    if (picked.code == _currency.code && picked.digits == _currency.digits) {
      setState(() => _currency = picked);
      return;
    }
    if ((_hasCounts || _custom.isNotEmpty) &&
        !await showConfirmationAlert(
          context,
          title: 'Change currency?',
          message:
              'This starts a new count for ${picked.code}. Current counts and custom denominations will be cleared.',
          confirmLabel: 'Change currency',
          destructive: false,
        ))
      return;
    if (!mounted) return;
    final retired = _counts.values.toList(growable: false);
    setState(() {
      _counts.clear();
      _custom.clear();
      _currency = picked;
      _seedRows();
    });
    // Mounted fields and the merged summary listener finish detaching from
    // the retired controllers before they are disposed.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      for (final controller in retired) {
        controller.dispose();
      }
    });
  }

  Future<void> _addDenomination() async {
    FocusManager.instance.primaryFocus?.unfocus();
    final result = await showAdaptiveSheet<int>(
      context,
      builder: (_) => _CashDenominationSheet(
        code: _currency.code,
        digits: _currency.digits,
        existing: _counts.keys.toSet(),
      ),
    );
    if (!mounted || result == null || _counts.containsKey(result)) return;
    setState(() {
      _custom.add(result);
      _counts[result] = TextEditingController();
    });
  }

  Future<void> _reset() async {
    FocusManager.instance.primaryFocus?.unfocus();
    if (!await showConfirmationAlert(
      context,
      title: 'Reset counts?',
      message: 'Counts will be cleared. Your denominations will stay.',
      confirmLabel: 'Reset',
      destructive: false,
    ))
      return;
    if (!mounted) return;
    for (final controller in _counts.values) {
      controller.clear();
    }
  }

  Future<void> _copy(Map<int, int?> counts, int total) async {
    final summary = [
      'Cash count - ${_currency.code}',
      for (final row in counts.entries)
        if ((row.value ?? 0) > 0)
          '${_money(row.key)} x ${row.value} = ${_money(row.key * row.value!)}',
      'Total: ${_money(total)}',
    ].join('\n');
    try {
      await Clipboard.setData(ClipboardData(text: summary));
      if (mounted) showAppToast(context, 'Cash summary copied');
    } catch (_) {
      if (mounted) showAppToast(context, 'Could not copy summary');
    }
  }

  @override
  Widget build(BuildContext context) {
    final faces = _counts.keys.toList()..sort((a, b) => b.compareTo(a));
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return FeaturePage(
      title: 'Cash counter',
      child: ListView(
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
        children: [
          MoneyCard(
            featured: true,
            child: AnimatedBuilder(
              animation: Listenable.merge(
                _counts.values.toList(growable: false),
              ),
              builder: (context, _) {
                final parsed = {
                  for (final face in faces)
                    face: parseCashCount(_counts[face]!.text),
                };
                final total = cashTotalMinor(parsed);
                final items = parsed.values.fold<int>(
                  0,
                  (sum, n) => sum + (n ?? 0),
                );
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const Expanded(child: Text('Cash total')),
                        TextButton(
                          key: const Key('cash-currency'),
                          onPressed: _pickCurrency,
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              CurrencyFlag(
                                _currency.territory,
                                width: 22,
                                height: 18,
                              ),
                              const SizedBox(width: 6),
                              Text(_currency.code),
                              const Icon(Icons.expand_more, size: 18),
                            ],
                          ),
                        ),
                      ],
                    ),
                    if (total != null)
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: MoneyText(
                          _money(total),
                          key: const Key('cash-total'),
                          color: colors.onSurface,
                        ),
                      )
                    else
                      Text(
                        'Check your counts',
                        key: const Key('cash-total-error'),
                        style: TextStyle(
                          color: colors.error,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    const SizedBox(height: 8),
                    if (total != null)
                      Text(
                        '$items ${items == 1 ? 'note / coin' : 'notes / coins'}',
                        style: TextStyle(color: colors.onSurfaceVariant),
                      )
                    else
                      Text(
                        'Use whole counts from 0 to 999,999. The total must fit within the supported range.',
                        style: TextStyle(color: colors.onSurfaceVariant),
                      ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: PillButton(
                            label: 'Reset',
                            primary: false,
                            onPressed: _hasCounts ? _reset : null,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: PillButton(
                            label: 'Copy',
                            onPressed: total != null && total > 0
                                ? () => _copy(parsed, total)
                                : null,
                          ),
                        ),
                      ],
                    ),
                  ],
                );
              },
            ),
          ),
          const SizedBox(height: 12),
          MoneyCard(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      flex: 3,
                      child: Text(
                        'Value',
                        style: theme.textTheme.labelMedium?.copyWith(
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                    ),
                    Expanded(
                      flex: 3,
                      child: Text(
                        'Count',
                        textAlign: TextAlign.center,
                        style: theme.textTheme.labelMedium?.copyWith(
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                    ),
                    Expanded(
                      flex: 4,
                      child: Text(
                        'Subtotal',
                        textAlign: TextAlign.end,
                        style: theme.textTheme.labelMedium?.copyWith(
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                if (faces.isEmpty)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 18),
                    child: Text(
                      'No preset cash values for this currency. Add the note and coin values you have.',
                    ),
                  ),
                for (final face in faces) ...[
                  ValueListenableBuilder<TextEditingValue>(
                    key: ValueKey(face),
                    valueListenable: _counts[face]!,
                    builder: (context, value, _) =>
                        _row(face, parseCashCount(value.text)),
                  ),
                  if (face != faces.last) const Divider(height: 14),
                ],
                const SizedBox(height: 10),
                PillButton(
                  label: 'Add denomination',
                  primary: false,
                  onPressed: faces.length >= 30 ? null : _addDenomination,
                ),
                const SizedBox(height: 10),
                Text(
                  'Enter each physical note or coin count. Equal face values are combined. Rare values can be added manually; no account changes are made.',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _row(int face, int? count) {
    final theme = Theme.of(context);
    final value = cashLineMinor(face, count);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Expanded(
            flex: 3,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                MoneyAmountText(
                  _money(face),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                if (_custom.contains(face))
                  Text(
                    'Custom',
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 4),
          Expanded(
            flex: 3,
            child: Semantics(
              label: 'Count for ${_money(face)}',
              child: TextField(
                key: Key('cash-count-$face'),
                controller: _counts[face],
                keyboardType: TextInputType.number,
                textInputAction: TextInputAction.next,
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyMedium,
                decoration: InputDecoration(
                  hintText: '0',
                  isDense: true,
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 4,
                    vertical: 12,
                  ),
                  errorText: count == null ? 'Invalid' : null,
                ),
              ),
            ),
          ),
          const SizedBox(width: 4),
          Expanded(
            flex: 4,
            child: value == null
                ? Text(
                    'Invalid',
                    textAlign: TextAlign.end,
                    style: TextStyle(color: theme.colorScheme.error),
                  )
                : FittedBox(
                    alignment: Alignment.centerRight,
                    fit: BoxFit.scaleDown,
                    child: MoneyAmountText(
                      _money(value),
                      style: theme.textTheme.titleSmall,
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}

class _CashDenominationSheet extends StatefulWidget {
  const _CashDenominationSheet({
    required this.code,
    required this.digits,
    required this.existing,
  });
  final String code;
  final int digits;
  final Set<int> existing;
  @override
  State<_CashDenominationSheet> createState() => _CashDenominationSheetState();
}

class _CashDenominationSheetState extends State<_CashDenominationSheet> {
  final _value = TextEditingController();
  @override
  void dispose() {
    _value.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final face = cashCustomDenomination(_value.text, widget.digits);
    final duplicate = face != null && widget.existing.contains(face);
    final valid = face != null && !duplicate;
    return SheetPage(
      header: const SheetHeader('Add denomination'),
      body: SheetCard(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text('Value of one note or coin'),
              const SizedBox(height: 12),
              TextField(
                key: const Key('cash-custom-value'),
                controller: _value,
                autofocus: true,
                keyboardType: TextInputType.numberWithOptions(
                  decimal: widget.digits > 0,
                ),
                decoration: InputDecoration(
                  prefixText: '${currencyPrefix(widget.code)} ',
                  labelText: 'Face value',
                  errorText: duplicate
                      ? 'Already in the list'
                      : _value.text.isNotEmpty && face == null
                      ? 'Enter a positive cash value'
                      : null,
                ),
                onChanged: (_) => setState(() {}),
              ),
            ],
          ),
        ),
      ),
      actions: ActionButtonBar(
        secondaryLabel: 'Cancel',
        onSecondary: () => Navigator.pop(context),
        primaryLabel: 'Add',
        onPrimary: valid ? () => Navigator.pop(context, face) : null,
      ),
    );
  }
}
