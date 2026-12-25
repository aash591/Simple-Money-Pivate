import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../domain/account.dart';
import '../../../domain/debt.dart';
import '../../../domain/split_bill.dart';
import '../../../state/debt_store.dart';
import '../../../state/main_currency_controller.dart';
import '../../components/action_buttons.dart';
import '../../components/adaptive_sheet.dart';
import '../../components/app_toast.dart';
import '../../components/common.dart';
import '../../components/app_form_controls.dart';
import '../../components/choice_list_sheet.dart';
import '../../components/feature_page.dart';
import '../../components/money_amount_text.dart';
import '../../components/tool_result_value.dart';
import '../../components/money_text.dart';

class SplitBillScreen extends StatefulWidget {
  const SplitBillScreen({super.key, this.debtStore});
  final DebtStore? debtStore;

  @override
  State<SplitBillScreen> createState() => _SplitBillScreenState();
}

class _SplitBillScreenState extends State<SplitBillScreen> {
  final _amount = TextEditingController();
  final _customAmounts = <TextEditingController>[];
  final _recorded = <int, String>{};
  int _people = 2;
  bool _custom = false;
  bool _saving = false;
  bool _paid = false;
  String? _recordCurrency;
  int? _recordDigits;

  bool get _locked => _recorded.isNotEmpty || _saving;

  String _name(int i) => i == 0 ? 'You' : 'Person ${i + 1}';

  @override
  void dispose() {
    _amount.dispose();
    for (final controller in _customAmounts) {
      controller.dispose();
    }
    super.dispose();
  }

  void _retireCustomControllers(List<TextEditingController> retired) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      for (final controller in retired) {
        controller.dispose();
      }
    });
  }

  void _seedCustom(int total, int digits) {
    final shares = equalBillShares(total, _people);
    final retired = _customAmounts.toList();
    _customAmounts.clear();
    _retireCustomControllers(retired);
    for (final amount in shares) {
      final raw = amount.toString().padLeft(digits + 1, '0');
      final value = digits == 0
          ? raw
          : '${raw.substring(0, raw.length - digits)}.${raw.substring(raw.length - digits)}';
      _customAmounts.add(TextEditingController(text: value));
    }
  }

  void _changePeople(int delta) {
    setState(() {
      _people += delta;
      if (!_custom) return;
      if (delta > 0) {
        _customAmounts.add(TextEditingController());
      } else {
        _retireCustomControllers([_customAmounts.removeLast()]);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final main = MainCurrencyScope.maybeOf(context);
    final currency = _recordCurrency ?? main?.code ?? 'INR';
    final digits = _recordDigits ?? main?.digits ?? 2;
    String money(int value) =>
        formatAccountMoney(value, currency: currency, digits: digits);
    final total = parseAccountAmount(_amount.text, digits);
    final validTotal = total != null && total > 0;
    final customValues = _customAmounts
        .map((c) => parseAccountAmount(c.text, digits))
        .toList();
    final validCustom =
        validTotal && validCustomBillShares(total, customValues);
    final shares = !validTotal
        ? <int>[]
        : !_custom
        ? equalBillShares(total, _people)
        : validCustom
        ? customValues.cast<int>()
        : <int>[];
    final store = widget.debtStore ?? DebtStoreScope.maybeOf(context);
    final colors = Theme.of(context).colorScheme;
    return FeaturePage(
      title: 'Split bill',
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
        children: [
          MoneyCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                appFormField(
                  context,
                  key: const Key('bill-total'),
                  controller: _amount,
                  enabled: !_locked,
                  keyboardType: TextInputType.numberWithOptions(
                    decimal: digits > 0,
                  ),
                  decoration: InputDecoration(
                    labelText: 'Bill total',
                    prefixText: '${currencyPrefix(currency)} ',
                    hintText: '0',
                    errorText: _amount.text.isNotEmpty && !validTotal
                        ? 'Enter a valid positive amount'
                        : null,
                  ),
                  onChanged: (_) => setState(() {}),
                ),
                const SizedBox(height: 16),
                Row(
                  children: [
                    const Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('People'),
                          Text('Including you', style: TextStyle(fontSize: 12)),
                        ],
                      ),
                    ),
                    IconButton(
                      tooltip: 'Remove person',
                      onPressed: _locked || _people == 2
                          ? null
                          : () => _changePeople(-1),
                      icon: const Icon(Icons.remove),
                    ),
                    Text(
                      '$_people',
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                    IconButton(
                      tooltip: 'Add person',
                      onPressed: _locked || _people == 20
                          ? null
                          : () => _changePeople(1),
                      icon: const Icon(Icons.add),
                    ),
                  ],
                ),
                if (validTotal || _custom)
                  Align(
                    alignment: Alignment.centerRight,
                    child: TextButton(
                      key: const Key('bill-custom-toggle'),
                      onPressed: _locked
                          ? null
                          : () {
                              FocusManager.instance.primaryFocus?.unfocus();
                              setState(() {
                                _custom = !_custom;
                                if (_custom) _seedCustom(total!, digits);
                              });
                            },
                      child: Text(_custom ? 'Split equally' : 'Custom split'),
                    ),
                  ),
                if (_custom) ...[
                  const SizedBox(height: 12),
                  for (var i = 0; i < _customAmounts.length; i++)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      child: appFormField(
                        context,
                        key: Key('bill-custom-$i'),
                        controller: _customAmounts[i],
                        enabled: !_locked,
                        keyboardType: TextInputType.numberWithOptions(
                          decimal: digits > 0,
                        ),
                        decoration: InputDecoration(
                          labelText: '${_name(i)} share',
                          hintText: '0',
                          prefixText: '${currencyPrefix(currency)} ',
                        ),
                        onChanged: (_) => setState(() {}),
                      ),
                    ),
                  if (validTotal && !validCustom)
                    Padding(
                      padding: const EdgeInsets.only(top: 10),
                      child: Text(
                        customValues.any((v) => v == null || v < 0)
                            ? 'Enter valid, non-negative shares.'
                            : _remainingLabel(total, customValues, money),
                        style: TextStyle(color: colors.error),
                      ),
                    ),
                ],
              ],
            ),
          ),
          ...[
            const SizedBox(height: 12),
            MoneyCard(
              featured: true,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          !_custom &&
                                  (shares.isEmpty ||
                                      shares.every(
                                        (share) => share == shares.first,
                                      ))
                              ? 'Per person'
                              : 'Your share',
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                      ),
                      IconButton(
                        tooltip: 'Copy summary',
                        icon: const Icon(Icons.copy_outlined),
                        onPressed: shares.isEmpty
                            ? null
                            : () async {
                                try {
                                  await Clipboard.setData(
                                    ClipboardData(
                                      text: [
                                        'Split bill - ${money(total!)}',
                                        for (var i = 0; i < shares.length; i++)
                                          '${_recorded[i] ?? _name(i)}: ${money(shares[i])}',
                                      ].join('\n'),
                                    ),
                                  );
                                  if (context.mounted)
                                    showAppToast(context, 'Summary copied');
                                } catch (_) {
                                  if (context.mounted)
                                    showAppToast(
                                      context,
                                      'Could not copy summary',
                                    );
                                }
                              },
                      ),
                    ],
                  ),
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: toolResultMoney(
                      context,
                      shares.isEmpty ? null : money(shares.first),
                      style: MoneyText.style(color: colors.onSurface),
                    ),
                  ),
                  const SizedBox(height: 8),
                  if (!_custom &&
                      (shares.isEmpty ||
                          shares.every((share) => share == shares.first)))
                    Text(
                      '$_people people · split equally',
                      style: TextStyle(color: colors.onSurfaceVariant),
                    )
                  else if (!_custom) ...[
                    for (final amount in shares.skip(1).toSet())
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              '${shares.skip(1).where((v) => v == amount).length} ${shares.skip(1).where((v) => v == amount).length == 1 ? 'other person' : 'other people'}',
                              style: TextStyle(color: colors.onSurfaceVariant),
                            ),
                          ),
                          MoneyAmountText(money(amount)),
                        ],
                      ),
                    const SizedBox(height: 4),
                    Text(
                      'Rounded so shares match the bill.',
                      style: Theme.of(context).textTheme.bodySmall
                          ?.copyWith(color: colors.onSurfaceVariant),
                    ),
                  ] else
                    Row(
                      children: [
                        const Expanded(child: Text('Others combined')),
                        toolResultMoney(
                          context,
                          shares.isEmpty ? null : money(total! - shares.first),
                        ),
                      ],
                    ),
                ],
              ),
            ),
            if (store != null && shares.skip(1).any((share) => share > 0)) ...[
              const SizedBox(height: 12),
              if (!_paid)
                Center(
                  child: TextButton.icon(
                    key: const Key('bill-paid'),
                    icon: const Icon(Icons.receipt_long_outlined),
                    label: const Text('I paid the bill · Record debts'),
                    onPressed: () {
                      FocusManager.instance.primaryFocus?.unfocus();
                      setState(() => _paid = true);
                    },
                  ),
                )
              else
                MoneyCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              'Record debts',
                              style: Theme.of(context).textTheme.titleMedium,
                            ),
                          ),
                          if (!_locked)
                            IconButton(
                              tooltip: 'Close debt recording',
                              icon: const Icon(Icons.close),
                              onPressed: () => setState(() => _paid = false),
                            ),
                        ],
                      ),
                      Text(
                        'No account money moves.',
                        style: TextStyle(color: colors.onSurfaceVariant),
                      ),
                      const SizedBox(height: 8),
                      for (var i = 1; i < shares.length; i++)
                        if (shares[i] > 0) ...[
                          const Divider(height: 16),
                          Row(
                            children: [
                              Expanded(child: Text(_recorded[i] ?? _name(i))),
                              MoneyAmountText(
                                money(shares[i]),
                                style: Theme.of(context).textTheme.titleMedium,
                              ),
                            ],
                          ),
                          if (_recorded.containsKey(i))
                            Text(
                              'Debt recorded',
                              key: Key('bill-saved-$i'),
                              style: TextStyle(
                                color: colors.primary,
                                fontSize: 12,
                              ),
                            )
                          else
                            Align(
                              alignment: Alignment.centerRight,
                              child: TextButton(
                                key: Key('bill-record-$i'),
                                onPressed: _saving
                                    ? null
                                    : () => _record(
                                        store,
                                        i,
                                        shares[i],
                                        currency,
                                        digits,
                                        money(shares[i]),
                                      ),
                                child: const Text('Record debt'),
                              ),
                            ),
                        ],
                      if (_recorded.isNotEmpty) ...[
                        const SizedBox(height: 8),
                        const Text('Bill locked after recording.'),
                        const SizedBox(height: 8),
                        PillButton(
                          label: 'New bill',
                          primary: false,
                          onPressed: _saving ? null : _newBill,
                        ),
                      ],
                    ],
                  ),
                ),
            ],
          ],
        ],
      ),
    );
  }

  String _remainingLabel(
    int total,
    List<int?> values,
    String Function(int) money,
  ) {
    final assigned = values.fold<int>(0, (sum, value) => sum + (value ?? 0));
    final remaining = total - assigned;
    return remaining > 0
        ? '${money(remaining)} left to assign'
        : '${money(-remaining)} over the bill';
  }

  void _newBill() {
    setState(() {
      _amount.clear();
      _recorded.clear();
      _paid = false;
      _custom = false;
      _people = 2;
      _recordCurrency = null;
      _recordDigits = null;
    });
  }

  Future<void> _record(
    DebtStore store,
    int i,
    int amount,
    String currency,
    int digits,
    String label,
  ) async {
    if (_saving || !_paid || _recorded.containsKey(i)) return;
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() => _saving = true);
    try {
      if (store.loading) await store.load();
      if (!mounted) return;
      final picked = await showAdaptiveSheet<({int? id, String name})>(
        context,
        builder: (_) => _DebtPersonDialog(store: store, label: label),
      );
      if (picked == null || !mounted) return;
      // The repository commits one share atomically. Mark it recorded before
      // refreshing the store, so a failed refresh cannot lead to a duplicate.
      await store.repository.addEntry(
        personId: picked.id,
        newPersonName: picked.id == null ? picked.name : null,
        kind: DebtKind.lend,
        amountMinor: amount,
        accountId: null,
        currency: currency,
        digits: digits,
        note: 'Split bill',
        date: DateTime.now(),
      );
      if (mounted) {
        setState(() {
          _recorded[i] = picked.name;
          _recordCurrency = currency;
          _recordDigits = digits;
        });
      }
      await store.load();
      if (mounted) showAppToast(context, 'Debt recorded');
    } catch (_) {
      if (mounted)
        showAppToast(
          context,
          'Could not record debt. Check Debts before retrying.',
        );
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }
}

class _DebtPersonDialog extends StatefulWidget {
  const _DebtPersonDialog({required this.store, required this.label});
  final DebtStore store;
  final String label;
  @override
  State<_DebtPersonDialog> createState() => _DebtPersonDialogState();
}

class _DebtPersonDialogState extends State<_DebtPersonDialog> {
  int? _id;
  bool _new = false;
  final _name = TextEditingController();

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final selected = widget.store.personById(_id ?? -1)?.person;
    final name = _new ? _name.text.trim() : selected?.name ?? '';
    final valid = name.isNotEmpty && name.length <= 40;
    return SheetPage(
      header: const SheetHeader('Record debt'),
      body: SheetCard(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Who owes you ${widget.label} for this bill?'),
              const SizedBox(height: 12),
              if (widget.store.people.isNotEmpty)
                AppChoiceField<int>(
                  label: 'Existing person',
                  value: _new ? null : _id,
                  items: [
                    for (final d in widget.store.people)
                      ChoiceItem(
                        value: d.person.id,
                        label: d.person.name,
                        icon: const Icon(Icons.person_outline_rounded),
                      ),
                  ],
                  onChanged: (value) => setState(() {
                    _id = value;
                    _new = false;
                  }),
                ),
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('New person'),
                value: _new,
                onChanged: (value) => setState(() {
                  _new = value ?? false;
                  _id = null;
                }),
              ),
              if (_new)
                appFormField(
                  context,
                  key: const Key('bill-person-name'),
                  controller: _name,
                  maxLength: 40,
                  onChanged: (_) => setState(() {}),
                  decoration: const InputDecoration(labelText: 'Name'),
                ),
              const SizedBox(height: 8),
              const Text(
                'This records debt only. Account balances and transactions stay unchanged. Any existing opposite debt is offset.',
              ),
            ],
          ),
        ),
      ),
      actions: ActionButtonBar(
        secondaryLabel: 'Cancel',
        onSecondary: () => Navigator.pop(context),
        primaryLabel: 'Confirm debt',
        onPrimary: valid
            ? () => Navigator.pop(context, (id: _new ? null : _id, name: name))
            : null,
      ),
    );
  }
}
