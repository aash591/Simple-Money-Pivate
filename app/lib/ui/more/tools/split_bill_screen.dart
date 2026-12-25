import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../domain/account.dart';
import '../../../data/people_platform.dart';
import '../../../data/repositories/debt_repository.dart';
import '../../../domain/split_bill.dart';
import '../../../state/debt_store.dart';
import '../../../state/main_currency_controller.dart';
import '../../components/action_buttons.dart';
import '../../components/app_toast.dart';
import '../../components/common.dart';
import '../../components/app_form_controls.dart';
import '../../components/confirmation_alert.dart';
import '../../components/feature_page.dart';
import '../../components/money_amount_text.dart';
import '../../components/tool_result_value.dart';
import '../../components/money_text.dart';
import '../debts/debt_sheet.dart';
import '../debts/debt_widgets.dart';

class SplitBillScreen extends StatefulWidget {
  const SplitBillScreen({super.key, this.debtStore});
  final DebtStore? debtStore;

  @override
  State<SplitBillScreen> createState() => _SplitBillScreenState();
}

class _SplitBillScreenState extends State<SplitBillScreen> {
  final _amount = TextEditingController();
  final _customAmounts = <TextEditingController>[];
  final _selected = <int, DebtPersonSelection>{};
  final _recorded =
      <int, ({DebtPersonSelection person, SplitBillDebtReceipt receipt})>{};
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
      _selected.removeWhere((i, _) => i >= _people);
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
                                          '${_recorded[i]?.person.name ?? _selected[i]?.name ?? _name(i)}: ${money(shares[i])}',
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
                          _debtRow(
                            store,
                            i,
                            shares[i],
                            currency,
                            digits,
                            money(shares[i]),
                          ),
                        ],
                      if (_recorded.isNotEmpty) ...[
                        const SizedBox(height: 8),
                        const Text('Bill locked while recorded shares remain.'),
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
      _selected.clear();
      _paid = false;
      _custom = false;
      _people = 2;
      _recordCurrency = null;
      _recordDigits = null;
    });
  }

  Widget _debtRow(
    DebtStore store,
    int i,
    int amount,
    String currency,
    int digits,
    String label,
  ) {
    final chosen = _selected[i];
    final recorded = _recorded[i];
    final person = recorded?.person ?? chosen;
    final colors = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            if (person != null) ...[
              PersonAvatar(person.name, size: 36),
              const SizedBox(width: 10),
            ],
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    person?.name ?? _name(i),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  if (recorded != null)
                    Text(
                      'Debt recorded',
                      key: Key('bill-saved-$i'),
                      style: TextStyle(color: colors.primary, fontSize: 12),
                    )
                  else if (person != null)
                    Text(
                      'Ready to record',
                      style: TextStyle(
                        color: colors.onSurfaceVariant,
                        fontSize: 12,
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(width: 6),
            Flexible(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerRight,
                child: MoneyAmountText(
                  label,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
            ),
          ],
        ),
        if (recorded != null)
          Align(
            alignment: Alignment.centerRight,
            child: TextButton.icon(
              key: Key('bill-remove-$i'),
              onPressed: _saving ? null : () => _remove(store, i, label),
              icon: const Icon(Icons.undo_rounded, size: 18),
              label: const Text('Remove debt'),
              style: TextButton.styleFrom(foregroundColor: colors.error),
            ),
          )
        else if (chosen == null)
          Align(
            alignment: Alignment.centerRight,
            child: TextButton.icon(
              key: Key('bill-choose-$i'),
              onPressed: _saving ? null : () => _choosePerson(store, i, label),
              icon: const Icon(Icons.person_add_alt_1_rounded, size: 18),
              label: const Text('Choose person'),
            ),
          )
        else
          Wrap(
            alignment: WrapAlignment.end,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              IconButton(
                key: Key('bill-clear-$i'),
                tooltip: 'Clear person selection',
                onPressed: _saving
                    ? null
                    : () => setState(() => _selected.remove(i)),
                icon: const Icon(Icons.close),
              ),
              IconButton(
                key: Key('bill-change-$i'),
                tooltip: 'Change person',
                onPressed: _saving
                    ? null
                    : () => _choosePerson(store, i, label),
                icon: const Icon(Icons.edit_outlined),
              ),
              TextButton(
                key: Key('bill-record-$i'),
                onPressed: _saving
                    ? null
                    : () => _record(store, i, amount, currency, digits, label),
                child: const Text('Record debt'),
              ),
            ],
          ),
      ],
    );
  }

  Future<void> _choosePerson(DebtStore store, int i, String label) async {
    if (_saving || !_paid || _recorded.containsKey(i)) return;
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() => _saving = true);
    try {
      if (store.loading) await store.load();
      if (!mounted) return;
      final selected = await showDebtPersonPickerSheet(
        context,
        store: store,
        title: 'Record debt',
        question: 'Who owes you $label?',
        selected: _selected[i],
      );
      if (mounted && selected != null) setState(() => _selected[i] = selected);
    } catch (_) {
      if (mounted) showAppToast(context, 'Could not choose a person.');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _record(
    DebtStore store,
    int i,
    int amount,
    String currency,
    int digits,
    String label,
  ) async {
    final chosen = _selected[i];
    if (_saving || !_paid || _recorded.containsKey(i) || chosen == null) return;
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() => _saving = true);
    try {
      // Another share may already have created a person selected earlier.
      // Match the name/contact again just before writing to avoid duplicates.
      final picked = chosen.id == null
          ? debtSelectionForContact(
              store.people,
              PickedContact(chosen.name, chosen.phone),
            )
          : chosen;
      if (!await showConfirmationAlert(
        context,
        title: 'Record debt?',
        message:
            '${picked.name} owes you $label for this bill. If you already owe them, that debt is offset first. No account money moves.',
        confirmLabel: 'Confirm debt',
        destructive: false,
      ))
        return;
      if (!mounted) return;
      final receipt = await store.repository.recordSplitBillShare(
        personId: picked.id,
        newPersonName: picked.id == null ? picked.name : null,
        newPersonPhone: picked.id == null ? picked.phone : null,
        amountMinor: amount,
        currency: currency,
        digits: digits,
        date: DateTime.now(),
      );
      // Set provenance before refreshing: a failed refresh must never offer
      // to record the same share again.
      if (mounted) {
        setState(() {
          _recorded[i] = (
            person: DebtPersonSelection(
              id: receipt.personId,
              name: picked.name,
              phone: picked.phone,
            ),
            receipt: receipt,
          );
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

  Future<void> _remove(DebtStore store, int i, String label) async {
    final recorded = _recorded[i];
    if (_saving || recorded == null) return;
    setState(() => _saving = true);
    try {
      if (!await showConfirmationAlert(
        context,
        title: 'Remove recorded debt?',
        message:
            'Undo the $label share for ${recorded.person.name}? Only the entries created by this share will be removed. Other debts and account balances stay unchanged.',
        confirmLabel: 'Remove debt',
      ))
        return;
      if (!mounted) return;
      await store.repository.removeSplitBillShare(recorded.receipt);
      if (mounted) {
        setState(() {
          _recorded.remove(i);
          _selected.remove(i);
          if (_recorded.isEmpty) {
            _recordCurrency = null;
            _recordDigits = null;
          }
        });
      }
      await store.load();
      if (mounted) showAppToast(context, 'Recorded share removed');
    } catch (_) {
      if (mounted)
        showAppToast(
          context,
          'This recorded share may have changed. Review it in Debts.',
        );
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }
}
