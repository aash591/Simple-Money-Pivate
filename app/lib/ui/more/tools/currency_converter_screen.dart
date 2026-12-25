import 'dart:async';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../../data/rates/exchange_rates.dart';
import '../../../domain/account.dart';
import '../../../domain/currency.dart';
import '../../../domain/currency_converter.dart';
import '../../../state/main_currency_controller.dart';
import '../../components/common.dart';
import '../../components/currency_flag.dart';
import '../../components/currency_notice.dart';
import '../../components/feature_page.dart';
import '../../components/money_amount_text.dart';
import '../../components/segmented_pill.dart';
import '../../theme/sheet_colors.dart';
import '../accounts/currency_screen.dart';

class CurrencyConverterScreen extends StatefulWidget {
  const CurrencyConverterScreen({super.key});

  @override
  State<CurrencyConverterScreen> createState() =>
      _CurrencyConverterScreenState();
}

class _CurrencyConverterScreenState extends State<CurrencyConverterScreen> {
  final _amount = TextEditingController(text: '1');
  final _manualRate = TextEditingController();
  late Currency _from;
  late Currency _to;
  MainCurrencyController? _controller;
  ConverterQuote? _quote;
  bool _initialized = false,
      _manual = false,
      _loading = false,
      _refreshing = false;
  String? _notice;
  int _revision = 0;

  static const _usd = Currency(
    country: 'United States',
    territory: 'US',
    code: 'USD',
    name: 'US Dollar',
    digits: 2,
  );
  static const _eur = Currency(
    country: 'Euro area',
    territory: 'EU',
    code: 'EUR',
    name: 'Euro',
    digits: 2,
  );
  static const _inr = Currency(
    country: 'India',
    territory: 'IN',
    code: 'INR',
    name: 'Indian Rupee',
    digits: 2,
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_initialized) return;
    _initialized = true;
    _controller = MainCurrencyScope.maybeOf(context);
    final main = _controller;
    _from = main == null
        ? _inr
        : Currency(
            country: '',
            territory: main.territory ?? '',
            code: main.code,
            name: main.code,
            digits: main.digits,
          );
    _to = _from.code == 'USD' ? _eur : _usd;
    final table = main?.table;
    _quote = ConverterQuote.best(_from.code, _to.code, [table]);
    unawaited(_load());
  }

  @override
  void dispose() {
    _amount.dispose();
    _manualRate.dispose();
    super.dispose();
  }

  Future<void> _load({bool refresh = false}) async {
    final token = ++_revision;
    final from = _from.code, to = _to.code;
    final controller = _controller;
    final service = controller?.exchangeRates;
    setState(() {
      _loading = !refresh;
      _refreshing = refresh;
      _notice = null;
      if (!refresh) _quote = ConverterQuote.best(from, to, [controller?.table]);
    });
    final tables = <ExchangeRateTable?>[controller?.table];
    ExchangeRateTable? before;
    if (service != null && from != to) {
      for (final base in {from, to, if (controller != null) controller.code}) {
        try {
          final cached = await service.cached(base);
          tables.add(cached);
          if (base == from) before = cached;
        } catch (_) {
          /* Keep any other usable cached quote. */
        }
      }
    }
    if (!mounted || token != _revision) return;
    String? notice;
    if (refresh && from != to) {
      try {
        if (controller == null || !await controller.isOnline()) {
          notice = 'Offline. Showing available cached rates.';
        } else {
          final next = await service!.refresh(from, force: true);
          tables.add(next);
          if (next == null || next.fetchedOn == before?.fetchedOn) {
            notice = 'Could not update rates. Showing available cached rates.';
          } else {
            notice = ConverterQuote.best(from, to, [next]) == null
                ? 'The downloaded rates do not include this currency pair.'
                : 'Rates refreshed.';
          }
        }
      } catch (_) {
        notice = 'Could not update rates. Showing available cached rates.';
      }
    }
    if (!mounted || token != _revision) return;
    setState(() {
      _quote = ConverterQuote.best(from, to, tables);
      _loading = false;
      _refreshing = false;
      _notice = notice;
      if (_quote == null && notice != null) {
        _notice = 'No downloaded rate available. Enter a manual rate.';
      }
    });
  }

  Future<void> _pick(bool from) async {
    final current = from ? _from : _to;
    final picked = await Navigator.of(context).push<Currency>(
      FeatureRoute<Currency>(
        CurrencyScreen(
          selectedCode: current.code,
          selectedTerritory: current.territory.isEmpty
              ? null
              : current.territory,
        ),
      ),
    );
    if (!mounted || picked == null) return;
    setState(() {
      if (from) {
        _from = picked;
      } else {
        _to = picked;
      }
      _manualRate.clear();
    });
    await _load();
  }

  void _swap() {
    final rate = converterManualRate(_manualRate.text);
    setState(() {
      final old = _from;
      _from = _to;
      _to = old;
      _manualRate.text = rate == null ? '' : (1 / rate).toString();
    });
    unawaited(_load());
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final same = _from.code == _to.code;
    final source = _amount.text.isEmpty
        ? null
        : parseAccountAmount(_amount.text, _from.digits);
    final manual = converterManualRate(_manualRate.text);
    final rate = same
        ? 1.0
        : _manual
        ? manual
        : _quote?.rate;
    final result = source == null || source < 0 || rate == null
        ? null
        : same || _manual
        ? converterAmount(source, _from.digits, _to.digits, rate)
        : _quote!.convert(source, _from.digits, _to.digits);
    final stale = CurrencyNotice.isStale(_quote?.date);
    String rateText(double value) {
      final parts = value.toStringAsPrecision(8).split('e');
      final mantissa = parts.first.contains('.')
          ? parts.first
                .replaceFirst(RegExp(r'0+$'), '')
                .replaceFirst(RegExp(r'\.$'), '')
          : parts.first;
      return parts.length == 2 ? '${mantissa}e${parts.last}' : mantissa;
    }

    return FeaturePage(
      title: 'Currency converter',
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 28),
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        children: [
          MoneyCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _currencyRow('From', _from, () => _pick(true)),
                const SizedBox(height: 12),
                TextField(
                  controller: _amount,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  maxLength: 15,
                  decoration: _decoration(
                    context,
                    'Amount',
                    _from.code,
                    error:
                        source == null && _amount.text.isNotEmpty ||
                            (source ?? 0) < 0
                        ? 'Enter a valid positive amount'
                        : null,
                  ),
                  onChanged: (_) => setState(() {}),
                ),
                Align(
                  alignment: Alignment.center,
                  child: IconButton.filledTonal(
                    tooltip: 'Swap currencies',
                    icon: const Icon(Icons.swap_vert_rounded),
                    onPressed: _swap,
                  ),
                ),
                _currencyRow('To', _to, () => _pick(false)),
                const SizedBox(height: 12),
                Text('Converted amount', style: theme.textTheme.bodyMedium),
                const SizedBox(height: 6),
                MoneyAmountText(
                  result == null
                      ? '—'
                      : formatAccountMoney(
                          result,
                          digits: _to.digits,
                          currency: _to.code,
                        ),
                  style: theme.textTheme.headlineLarge?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          MoneyCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text('Exchange rate', style: theme.textTheme.titleMedium),
                const SizedBox(height: 12),
                if (!same)
                  SegmentedPill<bool>(
                    segments: const [
                      PillSegment(false, 'Downloaded'),
                      PillSegment(true, 'Manual'),
                    ],
                    value: _manual,
                    onChanged: (v) => setState(() => _manual = v),
                  ),
                const SizedBox(height: 12),
                if (same)
                  const Text('Same currency. No exchange rate needed.')
                else if (_manual)
                  TextField(
                    controller: _manualRate,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    maxLength: 24,
                    decoration: _decoration(
                      context,
                      'Rate for 1 ${_from.code}',
                      _to.code,
                      error: _manualRate.text.isNotEmpty && manual == null
                          ? 'Enter a valid rate above zero'
                          : null,
                    ),
                    onChanged: (_) => setState(() {}),
                  )
                else ...[
                  if (_quote != null)
                    Text(
                      'Rate dated ${DateFormat.yMMMd().format(_quote!.date.toUtc())}${stale ? ' · Old rate' : ''}',
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: stale ? theme.colorScheme.error : null,
                      ),
                    )
                  else
                    Text(
                      _loading ? 'Checking saved rates…' : 'No downloaded rate. Refresh or enter a manual rate.',
                    ),
                  if (_notice != null) ...[
                    const SizedBox(height: 8),
                    Text(_notice!, style: theme.textTheme.bodySmall),
                  ],
                  const SizedBox(height: 12),
                  FilledButton.icon(
                    onPressed: _refreshing || _loading
                        ? null
                        : () => _load(refresh: true),
                    icon: _refreshing
                        ? const SizedBox.square(
                            dimension: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.refresh),
                    label: Text(_refreshing ? 'Refreshing…' : 'Refresh rate'),
                  ),
                ],
                if (!same && rate != null) ...[
                  const SizedBox(height: 12),
                  Text(
                    '1 ${_from.code} = ${rateText(rate)} ${_to.code}',
                    style: theme.textTheme.titleSmall,
                  ),
                ],
                const SizedBox(height: 12),
                Text(
                  _manual && !same
                      ? 'Manual rate entered by you. No rate is downloaded.'
                      : 'Indicative estimate only. Actual payment rates and fees may differ.',
                  style: theme.textTheme.bodySmall,
                ),
                if (!_manual && !same)
                  Text(
                    'Rates: Fawaz Ahmed Currency API',
                    style: theme.textTheme.bodySmall,
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _currencyRow(String label, Currency currency, VoidCallback onTap) =>
      Material(
        type: MaterialType.transparency,
        child: ListTile(
          contentPadding: EdgeInsets.zero,
          leading: currency.territory.isEmpty
              ? const Icon(Icons.currency_exchange_rounded)
              : CurrencyFlag(currency.territory),
          title: Text(currency.code),
          subtitle: Text(label),
          trailing: const Icon(Icons.chevron_right_rounded),
          onTap: onTap,
        ),
      );

  InputDecoration _decoration(
    BuildContext context,
    String label,
    String suffix, {
    String? error,
  }) {
    final colors = SheetColors.of(context);
    OutlineInputBorder border(Color color, [double width = 1]) =>
        OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: color, width: width),
        );
    return InputDecoration(
      labelText: label,
      suffixText: suffix,
      errorText: error,
      counterText: '',
      floatingLabelBehavior: FloatingLabelBehavior.always,
      filled: true,
      fillColor: colors.card,
      isDense: true,
      contentPadding: const EdgeInsets.fromLTRB(12, 15, 12, 14),
      border: border(colors.outline),
      enabledBorder: border(colors.outline),
      focusedBorder: border(colors.primary, 1.5),
    );
  }
}
