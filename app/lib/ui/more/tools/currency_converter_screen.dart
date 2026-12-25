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
import '../../components/number_keypad.dart';
import '../../transactions/amount_typing.dart';
import '../../theme/sheet_colors.dart';
import '../accounts/currency_screen.dart';

class CurrencyConverterScreen extends StatefulWidget {
  const CurrencyConverterScreen({super.key});

  @override
  State<CurrencyConverterScreen> createState() =>
      _CurrencyConverterScreenState();
}

class _CurrencyConverterScreenState extends State<CurrencyConverterScreen> {
  String _amount = '1';
  bool _replaceAmount = true;
  final _keypadFocus = FocusNode();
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
    unawaited(_loadCurrencyName());
  }

  Future<void> _loadCurrencyName() async {
    try {
      final currencies = await Currency.load();
      if (!mounted || _from.name != _from.code) return;
      final candidates = currencies.where((c) => c.code == _from.code);
      final match =
          candidates.where((c) => c.territory == _from.territory).firstOrNull ??
          candidates.firstOrNull;
      if (match != null) setState(() => _from = match);
    } catch (_) {
      /* Keep the currency code as a readable fallback. */
    }
  }

  @override
  void dispose() {
    _keypadFocus.dispose();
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
    // A converter should show an amount without requiring an extra refresh
    // tap on a fresh install. Keep downloaded rates offline and only ask for
    // a public rate when there is no usable quote for the current pair.
    if (!refresh &&
        _quote == null &&
        !_manual &&
        service != null &&
        from != to) {
      try {
        final online = await controller!.isOnline();
        if (online && mounted && token == _revision && !_manual) {
          await _load(refresh: true);
        }
      } catch (_) {
        // The offline/manual entry remains available.
      }
    }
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
        _changeSource(picked);
      } else {
        _to = picked;
      }
      _manualRate.clear();
    });
    await _load();
    _focusKeypad();
  }

  void _swap() {
    final rate = converterManualRate(_manualRate.text);
    setState(() {
      final old = _from;
      _changeSource(_to);
      _to = old;
      _manualRate.text = rate == null ? '' : (1 / rate).toString();
    });
    unawaited(_load());
    _focusKeypad();
  }

  void _changeSource(Currency next) {
    final current = _amount.endsWith('.')
        ? _amount.substring(0, _amount.length - 1)
        : _amount;
    final value = parseAccountAmount(current, _from.digits);
    final rounded = value == null
        ? null
        : converterAmount(value, _from.digits, next.digits, 1);
    if (_from.digits != next.digits && _amount.isNotEmpty && rounded != null) {
      _amount = AmountTyping.fromMinor(rounded, next.digits);
    }
    _from = next;
  }

  void _focusKeypad() {
    if (!mounted) return;
    if (_keypadFocus.context != null) {
      _keypadFocus.requestFocus();
    } else {
      FocusScope.of(context).unfocus();
    }
  }

  void _digit(String digits) {
    _focusKeypad();
    setState(() {
      if (_replaceAmount) _amount = '';
      _replaceAmount = false;
      for (final char in digits.split('')) {
        _amount = AmountTyping.digit(_amount, char, _from.digits);
      }
    });
  }

  void _decimal() {
    _focusKeypad();
    setState(() {
      if (_replaceAmount) _amount = '';
      _replaceAmount = false;
      _amount = AmountTyping.point(_amount, _from.digits);
    });
  }

  void _delete() {
    _focusKeypad();
    setState(() {
      _replaceAmount = false;
      _amount = AmountTyping.backspace(_amount);
    });
  }

  void _clear() {
    _focusKeypad();
    setState(() {
      _replaceAmount = false;
      _amount = '';
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final same = _from.code == _to.code;
    final sourceText = _amount.endsWith('.')
        ? _amount.substring(0, _amount.length - 1)
        : _amount;
    final source = parseAccountAmount(sourceText, _from.digits);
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

    final fromText = AmountTyping.display(
      _amount,
      currency: _from.code,
      decimals: _from.digits,
    );
    final resultText = result == null
        ? '—'
        : formatAccountMoney(result, digits: _to.digits, currency: _to.code);
    return FeaturePage(
      title: 'Currency converter',
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        children: [
          Stack(
            children: [
              Padding(
                padding: const EdgeInsetsDirectional.only(end: 60),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _currencyCard(
                      context,
                      _from,
                      fromText,
                      true,
                      () => _pick(true),
                    ),
                    const SizedBox(height: 10),
                    _currencyCard(
                      context,
                      _to,
                      resultText,
                      false,
                      () => _pick(false),
                    ),
                  ],
                ),
              ),
              PositionedDirectional(
                top: 0,
                bottom: 0,
                end: 0,
                width: 50,
                child: Tooltip(
                  message: 'Swap currencies',
                  child: MoneyCard(
                    padding: EdgeInsets.zero,
                    child: Material(
                      type: MaterialType.transparency,
                      child: InkWell(
                        onTap: _swap,
                        borderRadius: BorderRadius.circular(26),
                        mouseCursor: SystemMouseCursors.click,
                        child: const Center(
                          child: Icon(Icons.swap_vert_rounded, size: 28),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 3),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (same)
                  const Text('Same currency. No exchange rate needed.')
                else ...[
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              rate == null
                                  ? _loading
                                        ? 'Checking saved rates…'
                                        : _manual
                                        ? 'Enter manual rate'
                                        : 'No downloaded rate. Refresh or enter a manual rate.'
                                  : '1 ${_from.code} = ${rateText(rate)} ${_to.code}',
                              style: theme.textTheme.titleSmall,
                            ),
                            if (_manual)
                              Text(
                                'Manual rate · Your estimate',
                                style: theme.textTheme.bodySmall,
                              )
                            else if (_quote != null)
                              Text(
                                'Rate dated ${DateFormat.yMMMd().format(_quote!.date.toUtc())}${stale ? ' · Old rate' : ''}',
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: stale ? theme.colorScheme.error : null,
                                ),
                              ),
                          ],
                        ),
                      ),
                      if (!_manual)
                        IconButton(
                          tooltip: 'Refresh rate',
                          onPressed: _refreshing || _loading
                              ? null
                              : () => _load(refresh: true),
                          icon: _refreshing
                              ? const SizedBox.square(
                                  dimension: 18,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                )
                              : const Icon(Icons.refresh_rounded),
                        ),
                      TextButton(
                        onPressed: () {
                          setState(() => _manual = !_manual);
                          if (!_manual) _focusKeypad();
                        },
                        child: Text(_manual ? 'Downloaded' : 'Manual rate'),
                      ),
                    ],
                  ),
                  if (_notice != null && !_manual)
                    Text(_notice!, style: theme.textTheme.bodySmall),
                  if (_manual)
                    Padding(
                      padding: const EdgeInsets.only(top: 4, bottom: 8),
                      child: TextField(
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
                        onSubmitted: (_) => _focusKeypad(),
                      ),
                    ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 10),
          NumberKeypad(
            doubleZero: true,
            focusNode: _keypadFocus,
            onDigit: _digit,
            onDecimalPoint: _decimal,
            onBackspace: _delete,
            onClear: _clear,
            decimalEnabled:
                _from.digits > 0 && (_replaceAmount || !_amount.contains('.')),
          ),
          const SizedBox(height: 12),
          Text(
            _manual && !same
                ? 'Manual rate; actual payment rates and fees may differ.'
                : 'Indicative estimate only. Actual payment rates and fees may differ.',
            style: theme.textTheme.bodySmall,
            textAlign: TextAlign.center,
          ),
          if (!_manual && !same)
            Text(
              'Rates: Fawaz Ahmed Currency API',
              textAlign: TextAlign.center,
              style: theme.textTheme.bodySmall,
            ),
        ],
      ),
    );
  }

  Widget _currencyCard(
    BuildContext context,
    Currency currency,
    String amount,
    bool source,
    VoidCallback onTap,
  ) {
    final theme = Theme.of(context);
    return MoneyCard(
      padding: EdgeInsets.zero,
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(26),
          mouseCursor: SystemMouseCursors.click,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    currency.territory.isEmpty
                        ? const Icon(Icons.currency_exchange_rounded, size: 28)
                        : CurrencyFlag(
                            currency.territory,
                            width: 30,
                            height: 26,
                          ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            currency.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.bodyMedium?.copyWith(
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          Text(currency.code, style: theme.textTheme.bodySmall),
                        ],
                      ),
                    ),
                    const Icon(Icons.keyboard_arrow_down_rounded, size: 20),
                  ],
                ),
                const SizedBox(height: 8),
                Semantics(
                  label: source ? 'Amount' : 'Converted amount',
                  liveRegion: !source,
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerRight,
                    child: MoneyAmountText(
                      amount,
                      key: ValueKey(
                        source
                            ? 'currency-source-amount'
                            : 'currency-result-amount',
                      ),
                      style:
                          (source
                                  ? theme.textTheme.headlineMedium
                                  : theme.textTheme.headlineLarge)
                              ?.copyWith(
                                fontWeight: FontWeight.w700,
                                color: source
                                    ? theme.colorScheme.primary
                                    : null,
                              ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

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
