import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../domain/account.dart';
import '../theme/app_theme.dart';
import 'account_tile.dart';
import 'animated_amount.dart';
import 'app_icon.dart';
import 'common.dart';
import 'private_amount.dart';

/// The same compact account presentation on Account summary and Transactions.
/// A selectable card folds with the transaction list; the summary keeps the
/// open layout and the account-kind mark instead of the selector arrows.
class AccountBalanceCard extends StatefulWidget {
  const AccountBalanceCard({
    super.key,
    required this.account,
    required this.title,
    required this.detail,
    required this.balance,
    required this.format,
    required this.balanceLabel,
    required this.currency,
    this.fold = 0,
    this.onSelect,
  });

  final Account? account;
  final String title, detail, balanceLabel;
  final Object currency;
  final int balance;
  final String Function(int) format;
  final double fold;
  final VoidCallback? onSelect;

  @override
  State<AccountBalanceCard> createState() => _AccountBalanceCardState();
}

class _AccountBalanceCardState extends State<AccountBalanceCard> {
  final _measured = <(String, TextStyle, TextScaler, TextDirection), Size>{};

  Size _measure(BuildContext context, String text, TextStyle style) {
    final scale = MediaQuery.textScalerOf(context);
    final direction = Directionality.of(context);
    if (_measured.length > 24) _measured.clear();
    return _measured.putIfAbsent((text, style, scale, direction), () {
      final painter = TextPainter(
        text: TextSpan(text: text, style: style),
        textDirection: direction,
        textScaler: scale,
        maxLines: 1,
      )..layout();
      final size = painter.size;
      painter.dispose();
      return size;
    });
  }

  @override
  Widget build(BuildContext context) {
    final fold = widget.fold.clamp(0.0, 1.0);
    double lerp(double a, double b) => a + (b - a) * fold;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final account = widget.account;
    final selectable = widget.onSelect != null;
    final titleStyle = theme.textTheme.titleSmall!.copyWith(
      fontWeight: FontWeight.w600,
    );
    final detailStyle = theme.textTheme.bodySmall!;
    final amountStyle = theme.textTheme.bodyMedium!.copyWith(
      fontSize: 28,
      fontWeight: FontWeight.w700,
      letterSpacing: -.4,
      color: widget.balance < 0 ? coral : scheme.onSurface,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    const eye = 30.0, baseFoldedScale = 22 / 28, minFoldedScale = 16 / 28;
    final titleH = _measure(context, 'Ag', titleStyle).height;
    final detailH = widget.detail.isEmpty
        ? 0.0
        : _measure(context, 'Ag', detailStyle).height;
    final text = _measure(context, widget.format(widget.balance), amountStyle);
    final blockW = text.width + eye, blockH = text.height;
    final iconSize = lerp(42, 28);
    final gap = lerp(12, 10);
    final padV = lerp(12, 8);
    const selectorSize = 20.0, rightGap = 6.0;
    final trailingWidth = selectable
        ? selectorSize + rightGap
        : account?.hasDebitCard == true
        ? 46.0
        : 20.0;
    return MoneyCard(
      padding: EdgeInsets.zero,
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          key: selectable ? const Key('transaction-account-filter') : null,
          onTap: widget.onSelect,
          child: Padding(
            padding: EdgeInsets.fromLTRB(14, padV, 12, padV),
            child: LayoutBuilder(
              builder: (context, box) {
                final textLeft = iconSize + gap;
                // Open: the amount sits beneath the entire name/logo row,
                // rather than wasting the width under the logo.
                final fullW = math.max(
                  1.0,
                  box.maxWidth - (selectable ? trailingWidth : 0),
                );
                final titleAvail = math.max(
                  1.0,
                  fullW -
                      textLeft -
                      (selectable ? 0 : trailingWidth + rightGap),
                );
                const nameMin = 72.0, between = 10.0;
                final foldedScale = ((titleAvail - between - nameMin) / blockW)
                    .clamp(minFoldedScale, baseFoldedScale);
                final foldedW = blockW * foldedScale;
                final rowMode =
                    selectable && foldedW + between + nameMin <= titleAvail;
                final f1 = (fold / .5).clamp(0.0, 1.0);
                final f2 = ((fold - .5) / .5).clamp(0.0, 1.0);
                final scale = math.min(lerp(1, foldedScale), fullW / blockW);
                final amountW = blockW * scale, amountH = blockH * scale;
                final shownDetailH = detailH * (1 - f1);
                final topRowH = math.max(iconSize, titleH + shownDetailH);
                final stackedY = topRowH + lerp(10, 2);
                final stackedH = stackedY + amountH;
                final rowH = math.max(iconSize, math.max(titleH, amountH));
                final height = rowMode
                    ? stackedH + (rowH - stackedH) * f2
                    : stackedH;
                final amountX = selectable ? (fullW - amountW) * f2 : 0.0;
                final amountY = rowMode
                    ? stackedY + ((rowH - amountH) / 2 - stackedY) * f2
                    : stackedY;
                final titleW = rowMode
                    ? titleAvail - (foldedW + between) * f2
                    : titleAvail;
                final openTitleY = (topRowH - titleH - shownDetailH) / 2;
                final titleY = rowMode
                    ? openTitleY + ((rowH - titleH) / 2 - openTitleY) * f2
                    : openTitleY;
                final iconY = rowMode
                    ? (topRowH - iconSize) / 2 +
                          ((rowH - iconSize) / 2 - (topRowH - iconSize) / 2) *
                              f2
                    : (topRowH - iconSize) / 2;
                return SizedBox(
                  height: height,
                  child: Stack(
                    clipBehavior: Clip.none,
                    children: [
                      Positioned(
                        left: 0,
                        top: iconY,
                        child: account == null
                            ? AllAccountsIcon(size: iconSize)
                            : AccountLogo(account.icon, size: iconSize),
                      ),
                      Positioned(
                        left: textLeft,
                        top: titleY,
                        width: titleW,
                        child: Text(
                          widget.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: titleStyle,
                        ),
                      ),
                      if (widget.detail.isNotEmpty && f1 < 1)
                        Positioned(
                          left: textLeft,
                          top: titleY + titleH,
                          width: titleAvail,
                          child: Opacity(
                            opacity: 1 - f1,
                            child: Text(
                              widget.detail,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: detailStyle,
                            ),
                          ),
                        ),
                      Positioned(
                        left: amountX,
                        top: amountY,
                        width: amountW,
                        height: amountH,
                        child: FittedBox(
                          alignment: Alignment.centerLeft,
                          child: SizedBox(
                            width: blockW,
                            height: blockH,
                            child: PrivateAmount(
                              key: ValueKey((account?.id, widget.currency)),
                              height: blockH,
                              label: widget.balanceLabel,
                              maskStyle: amountStyle,
                              alignment: Alignment.lerp(
                                Alignment.centerLeft,
                                Alignment.centerRight,
                                selectable ? f2 : 0,
                              )!,
                              child: Semantics(
                                label: widget.balance < 0 && account != null
                                    ? '${account.name} owes ${widget.format(widget.balance).substring(1)}'
                                    : widget.format(widget.balance),
                                excludeSemantics: true,
                                child: AnimatedAmount(
                                  value: widget.balance,
                                  format: widget.format,
                                  style: amountStyle,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                      Positioned(
                        right: 0,
                        top: selectable ? (height - selectorSize) / 2 : titleY,
                        child: selectable
                            ? Icon(
                                Icons.unfold_more_rounded,
                                size: selectorSize,
                                color: scheme.onSurfaceVariant,
                              )
                            : Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  if (account?.hasDebitCard == true) ...[
                                    Icon(
                                      debitCardIcon,
                                      size: 20,
                                      color: scheme.onSurfaceVariant,
                                      semanticLabel: 'Debit card',
                                    ),
                                    const SizedBox(width: 6),
                                  ],
                                  if (account != null)
                                    Icon(
                                      accountTypeIcon(account.type),
                                      size: 20,
                                      color: scheme.onSurfaceVariant,
                                      semanticLabel: account.type.label,
                                    ),
                                ],
                              ),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}
