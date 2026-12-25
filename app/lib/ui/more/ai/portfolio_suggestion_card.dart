import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../../data/agent/agent_portfolio.dart';
import '../../../data/agent/agent_suggestion_repository.dart';
import '../../../domain/account.dart';
import '../../../domain/holding.dart';
import '../../theme/sheet_colors.dart';
import '../portfolio/holding_logo.dart';
import 'suggestion_review_widgets.dart';

/// The main decision is a recorded investment movement, not a market price
/// estimate. Show the exact cash effect, fees, and resulting holding units.
class PortfolioSuggestionPreview extends StatelessWidget {
  const PortfolioSuggestionPreview._({
    required this.action,
    required this.holding,
    required this.payload,
    required this.view,
    required this.changes,
    required this.status,
  });

  static PortfolioSuggestionPreview? maybe({
    required Map<String, Object?> payload,
    required List<String> detail,
    AgentSuggestionStatus status = AgentSuggestionStatus.pending,
  }) {
    final action = AgentPortfolioAction.fromToolName(
      payload['action'] as String?,
    );
    final rawView = payload['view'];
    if (action == null || rawView is! Map) return null;
    final view = Map<String, Object?>.from(rawView);
    return PortfolioSuggestionPreview._(
      action: action,
      payload: payload,
      view: view,
      changes: detail,
      status: status,
      holding: Holding(
        id: -1,
        accountId: -1,
        kind: HoldingKind.parse(view['kind'] as String?),
        name: view['name'] as String? ?? '',
        symbol: view['symbol'] as String?,
        exchange: view['exchange'] as String?,
        priceSource: view['priceSource'] as String?,
        meta: view['meta'] as String?,
        lastPriceE4: view['priceE4'] as int?,
      ),
    );
  }

  final AgentPortfolioAction action;
  final Holding holding;
  final Map<String, Object?> payload, view;
  final List<String> changes;
  final AgentSuggestionStatus status;

  bool get _applied => status == AgentSuggestionStatus.applied;

  HoldingTrade? _trade() {
    final raw = action == AgentPortfolioAction.addHolding
        ? payload['buy']
        : payload['trade'];
    if (raw is! Map) return null;
    final type = TradeType.values
        .where((t) => t.name == raw['type'])
        .firstOrNull;
    final date = raw['date'];
    final amount = raw['amountMinor'];
    if (type == null || date is! int || amount is! int) return null;
    return HoldingTrade(
      id: 0,
      holdingId: -1,
      type: type,
      date: DateTime.fromMillisecondsSinceEpoch(date),
      unitsE6: raw['unitsE6'] as int? ?? 0,
      priceE4: raw['priceE4'] as int? ?? 0,
      amountMinor: amount,
      feesMinor: raw['feesMinor'] as int? ?? 0,
      payAccountId: raw['payAccountId'] as int?,
      note: raw['note'] as String?,
    );
  }

  /// Preserve all six supported unit decimals, rather than rounding a
  /// proposed trade amount or the resulting ownership to four places.
  static String _units(int value) {
    final whole = value ~/ unitScale;
    final fraction = (value % unitScale)
        .toString()
        .padLeft(6, '0')
        .replaceFirst(RegExp(r'0+$'), '');
    return fraction.isEmpty ? '$whole' : '$whole.$fraction';
  }

  String _price(int price, String currency) {
    final digits = price % priceScale == 0
        ? 0
        : price % 100 == 0
        ? 2
        : 4;
    final value = NumberFormat.decimalPatternDigits(
      locale: currency == 'INR' ? 'en_IN' : 'en_US',
      decimalDigits: digits,
    ).format(price / priceScale);
    return '${currencyPrefix(currency)}$value';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = SheetColors.of(context);
    final digits = view['digits'] as int? ?? 2;
    final brokerCurrency = view['brokerCurrency'] as String? ?? 'INR';
    final code = view['currency'] as String? ?? brokerCurrency;
    final broker = view['brokerName'] as String? ?? 'Portfolio';
    final unitsE6 = view['unitsE6'] as int? ?? 0;
    final unit = holding.kind == HoldingKind.metal ? 'g' : 'units';
    final grave = !action.canUndo;
    final removesTrade = action == AgentPortfolioAction.removeTrade;
    final trade = _trade();
    final cash = trade == null
        ? null
        : trade.cashEffectMinor * (removesTrade ? -1 : 1);
    String money(int minor) =>
        formatAccountMoney(minor, digits: digits, currency: brokerCurrency);
    String signedMoney(int minor) =>
        minor > 0 ? '+${money(minor)}' : money(minor);
    final payerLine = changes
        .where((line) => line.startsWith('Paid from '))
        .firstOrNull;
    final tradeAccount =
        trade?.type == TradeType.buy && trade?.payAccountId != null
        ? payerLine?.substring('Paid from '.length) ?? 'Linked payment account'
        : '$broker funds';
    final identity = [
      holding.kind.label,
      if (holding.symbol?.isNotEmpty == true) holding.symbol!,
      if (holding.exchange?.isNotEmpty == true) holding.exchange!,
      broker,
    ].join(' · ');
    final proposedPrice = payload['priceE4'] as int?;
    final priceDate = payload['date'] as int?;
    final children = <Widget>[
      SuggestionReviewHeading(action.label, destructive: grave),
      const SizedBox(height: 10),
      SuggestionReviewIdentity(
        icon: HoldingLogo(
          holdingLogoUrl(holding),
          kind: holding.kind,
          iconKey: holding.iconKey,
          symbol: holding.symbol,
        ),
        title: holding.name,
        subtitle: identity,
        end: grave
            ? null
            : SuggestionReviewFact(
                _applied
                    ? 'Units in approved position'
                    : (trade == null ? 'Holding units' : 'Units after change'),
                '${_units(unitsE6)} $unit',
                emphasis: true,
              ),
      ),
      if (trade != null && cash != null) ...[
        const SizedBox(height: 8),
        if (action == AgentPortfolioAction.addHolding)
          Text(
            'Opening purchase',
            style: theme.textTheme.titleSmall?.copyWith(
              fontWeight: FontWeight.w600,
            ),
          ),
        if (removesTrade)
          SuggestionReviewFact(
            'Trade to remove',
            trade.type.label,
            emphasis: true,
          ),
        SuggestionReviewFact(
          'Trade date',
          DateFormat('d MMM yyyy').format(trade.date),
        ),
        if (trade.type != TradeType.dividend) ...[
          if (action != AgentPortfolioAction.addHolding)
            SuggestionReviewFact(
              trade.type == TradeType.buy ? 'Bought' : 'Sold',
              '${_units(trade.unitsE6)} $unit',
            ),
          SuggestionReviewFact(
            'Unit price ($code)',
            _price(trade.priceE4, code),
            money: true,
          ),
        ],
        SuggestionReviewFact(
          'Trade amount ($brokerCurrency)',
          money(trade.amountMinor),
          money: true,
        ),
        if (trade.feesMinor != 0)
          SuggestionReviewFact('Fees', money(trade.feesMinor), money: true),
        const Divider(height: 16),
        SuggestionReviewFact(
          removesTrade ? 'Cash adjustment' : 'Cash change',
          signedMoney(cash),
          money: true,
          emphasis: true,
          color: cash < 0
              ? colors.expense
              : cash > 0
              ? colors.income
              : colors.muted,
        ),
        SuggestionReviewFact('Account', tradeAccount),
        if (trade.note?.isNotEmpty == true)
          SuggestionReviewFact('Note', trade.note!),
        const SizedBox(height: 8),
        SuggestionReviewNotice(
          removesTrade
              ? 'Removes the recorded trade and reverses its cash effect.'
              : 'Records an investment transaction only. No order is placed with a broker.',
        ),
      ] else if (action == AgentPortfolioAction.setPrice) ...[
        const SizedBox(height: 8),
        // This detail stores the previous price as well as the proposed one.
        SuggestionReviewChanges(changes),
        if (proposedPrice != null && changes.isEmpty)
          SuggestionReviewFact(
            'Price ($code)',
            _price(proposedPrice, code),
            money: true,
          ),
        if (priceDate != null)
          SuggestionReviewFact(
            'Price date',
            DateFormat('d MMM yyyy')
                .format(DateTime.fromMillisecondsSinceEpoch(priceDate)),
          ),
        const SizedBox(height: 8),
        const SuggestionReviewNotice(
          'Updates the recorded price, not your cash or number of units.',
        ),
      ] else if (action == AgentPortfolioAction.archiveHolding ||
          action == AgentPortfolioAction.restoreHolding) ...[
        const SizedBox(height: 8),
        SuggestionReviewNotice(
          action == AgentPortfolioAction.archiveHolding
              ? 'Hidden from the portfolio and totals. Trade history is kept.'
              : 'Shown in the portfolio and totals again. Trade history stays intact.',
        ),
      ] else if (grave) ...[
        const SizedBox(height: 8),
        SuggestionReviewChanges(changes),
        const SizedBox(height: 8),
        const SuggestionReviewNotice(
          'Permanently deletes this holding and its trades. This cannot be undone.',
          destructive: true,
        ),
      ] else if (action == AgentPortfolioAction.addHolding &&
          payload['buy'] == null) ...[
        const SizedBox(height: 8),
        const SuggestionReviewNotice(
          'Adds the holding with no recorded purchase. No cash changes.',
        ),
      ] else ...[
        const SizedBox(height: 8),
        SuggestionReviewChanges(changes),
      ],
    ];
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: children,
      ),
    );
  }
}
