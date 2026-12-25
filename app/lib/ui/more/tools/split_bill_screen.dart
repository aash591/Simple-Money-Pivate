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
import '../../components/feature_page.dart';
import '../../components/money_amount_text.dart';
import '../../components/segmented_pill.dart';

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

  void _seedCustom(int total, int digits) {
    final shares = total > 0
        ? equalBillShares(total, _people)
        : List.filled(_people, 0);
    for (final c in _customAmounts) {
      c.dispose();
    }
    _customAmounts.clear();
    final scale = List.filled(digits, '0').join();
    for (final amount in shares) {
      final raw = amount.toString().padLeft(digits + 1, '0');
      final value = digits == 0
          ? raw
          : '${raw.substring(0, raw.length - digits)}.${raw.substring(raw.length - digits)}';
      _customAmounts.add(
        TextEditingController(
          text: total == 0 ? (digits == 0 ? '0' : '0.$scale') : value,
        ),
      );
    }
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
                TextField(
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
                          : () => setState(() {
                              _people--;
                              if (_custom)
                                _seedCustom(validTotal ? total : 0, digits);
                            }),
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
                          : () => setState(() {
                              _people++;
                              if (_custom)
                                _seedCustom(validTotal ? total : 0, digits);
                            }),
                      icon: const Icon(Icons.add),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                SegmentedPill<bool>(
                  segments: const [
                    PillSegment(false, 'Equal'),
                    PillSegment(true, 'Custom'),
                  ],
                  value: _custom,
                  onChanged: _locked
                      ? null
                      : (value) => setState(() {
                          _custom = value;
                          if (value)
                            _seedCustom(validTotal ? total : 0, digits);
                        }),
                ),
                if (_custom) ...[
                  const SizedBox(height: 12),
                  for (var i = 0; i < _customAmounts.length; i++)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      child: TextField(
                        key: Key('bill-custom-$i'),
                        controller: _customAmounts[i],
                        enabled: !_locked,
                        keyboardType: TextInputType.numberWithOptions(
                          decimal: digits > 0,
                        ),
                        decoration: InputDecoration(
                          labelText: '${_name(i)} share',
                          prefixText: '${currencyPrefix(currency)} ',
                        ),
                        onChanged: (_) => setState(() {}),
                      ),
                    ),
                  if (validTotal && !validCustom)
                    Padding(
                      padding: const EdgeInsets.only(top: 10),
                      child: Text(
                        'Shares must be valid, non-negative amounts and add up to ${money(total)}.',
                        style: TextStyle(color: colors.error),
                      ),
                    ),
                ],
              ],
            ),
          ),
          if (shares.isNotEmpty) ...[
            if (store != null) ...[
              const SizedBox(height: 12),
              MoneyCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    CheckboxListTile(
                      key: const Key('bill-paid'),
                      contentPadding: EdgeInsets.zero,
                      value: _paid,
                      onChanged: _locked
                          ? null
                          : (value) => setState(() => _paid = value ?? false),
                      title: const Text('I paid the bill'),
                      subtitle: const Text(
                        'Record what others owe you, one person at a time. No account money moves.',
                      ),
                    ),
                    if (_paid && _recorded.isEmpty)
                      const Text(
                        'Choose Record debt next to each share and confirm the person.',
                      ),
                    if (_recorded.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      const Text(
                        'Bill locked so recorded amounts cannot change.',
                      ),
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
            const SizedBox(height: 12),
            MoneyCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Each share',
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                      ),
                      IconButton(
                        tooltip: 'Copy summary',
                        icon: const Icon(Icons.copy_outlined),
                        onPressed: () async {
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
                        },
                      ),
                    ],
                  ),
                  for (var i = 0; i < shares.length; i++) ...[
                    if (i > 0) const Divider(),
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
                        style: TextStyle(color: colors.primary, fontSize: 12),
                      )
                    else if (i > 0 && _paid && store != null && shares[i] > 0)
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
                  const Divider(),
                  Row(
                    children: [
                      const Expanded(child: Text('Total')),
                      MoneyAmountText(
                        money(total!),
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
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
                DropdownButtonFormField<int>(
                  isExpanded: true,
                  initialValue: _new ? null : _id,
                  decoration: const InputDecoration(
                    labelText: 'Existing person',
                  ),
                  items: [
                    for (final d in widget.store.people)
                      DropdownMenuItem(
                        value: d.person.id,
                        child: Text(
                          d.person.name,
                          overflow: TextOverflow.ellipsis,
                        ),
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
                TextField(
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
