import 'package:flutter/material.dart';

import 'money_amount_text.dart';

/// A compact in/out metric shared by Transactions and Account summary.
class AccountFlowMetric extends StatelessWidget {
  const AccountFlowMetric({
    required this.label,
    required this.value,
    required this.icon,
    required this.color,
    this.alignEnd = false,
    this.prominent = false,
  });
  final String label;
  final String value;
  final IconData icon;
  final Color color;
  final bool alignEnd, prominent;

  @override
  Widget build(BuildContext context) => Container(
    padding: EdgeInsets.symmetric(
      horizontal: prominent ? 10 : 9,
      vertical: prominent ? 11 : 7,
    ),
    decoration: BoxDecoration(
      color: color.withValues(alpha: .08),
      borderRadius: BorderRadius.circular(13),
    ),
    child: Row(
      children: [
        if (!alignEnd) ...[
          Icon(icon, size: prominent ? 19 : 14, color: color),
          const SizedBox(width: 6),
        ],
        Expanded(
          child: Column(
            crossAxisAlignment: alignEnd
                ? CrossAxisAlignment.end
                : CrossAxisAlignment.start,
            children: [
              Text(
                label,
                textAlign: alignEnd ? TextAlign.end : TextAlign.start,
                style: Theme.of(context).textTheme.bodySmall
                    ?.copyWith(fontSize: prominent ? 13 : 10, height: 1),
              ),
              if (prominent) const SizedBox(height: 5),
              if (prominent)
                SizedBox(
                  width: double.infinity,
                  height: 26,
                  child: FittedBox(
                    alignment: alignEnd
                        ? Alignment.centerRight
                        : Alignment.centerLeft,
                    fit: BoxFit.scaleDown,
                    child: Semantics(
                      label: '$label $value',
                      excludeSemantics: true,
                      child: MoneyAmountText(
                        value,
                        maxLines: 1,
                        style: TextStyle(
                          fontSize: 21,
                          fontWeight: FontWeight.w700,
                          color: color,
                        ),
                      ),
                    ),
                  ),
                )
              else
                MoneyAmountText(
                  value,
                  textAlign: alignEnd ? TextAlign.end : TextAlign.start,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    color: color,
                    fontSize: 13,
                  ),
                ),
            ],
          ),
        ),
        if (alignEnd) ...[
          const SizedBox(width: 6),
          Icon(icon, size: prominent ? 19 : 14, color: color),
        ],
      ],
    ),
  );
}
