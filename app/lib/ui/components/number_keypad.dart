import 'package:simple_money/state/vibration_settings.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../theme/sheet_colors.dart';
import 'glass_button.dart';

/// The custom number pad used to type a money amount — large, evenly sized
/// keys instead of the system keyboard, built just for entering numbers.
class NumberKeypad extends StatelessWidget {
  const NumberKeypad({
    super.key,
    required this.onDigit,
    required this.onDecimalPoint,
    required this.onBackspace,
    this.onClear,
    this.decimalEnabled = true,
    this.onOperation,
    this.onSubmit,
    this.doubleZero = false,
    this.focusNode,
  });
  final ValueChanged<String> onDigit;
  final VoidCallback onDecimalPoint;
  final VoidCallback onBackspace;

  /// Called when backspace is long-pressed, to clear the whole amount.
  final VoidCallback? onClear;

  /// False once a decimal point has already been typed (or the amount's
  /// currency has no decimal places), so a second one can't be entered.
  final bool decimalEnabled;
  final ValueChanged<String>? onOperation;

  /// Optional action when the hardware Enter key is pressed on the keypad.
  final VoidCallback? onSubmit;

  /// A calculator-style amount-only layout with a clear/backspace row and
  /// an extra 00 key. Its callback receives '00' as two digits.
  final bool doubleZero;
  final FocusNode? focusNode;

  static const _gap = 10.0;
  static const _digitRows = [
    ['7', '8', '9'],
    ['4', '5', '6'],
    ['1', '2', '3'],
  ];

  static final _hardwareDigits = {
    LogicalKeyboardKey.digit0: '0',
    LogicalKeyboardKey.digit1: '1',
    LogicalKeyboardKey.digit2: '2',
    LogicalKeyboardKey.digit3: '3',
    LogicalKeyboardKey.digit4: '4',
    LogicalKeyboardKey.digit5: '5',
    LogicalKeyboardKey.digit6: '6',
    LogicalKeyboardKey.digit7: '7',
    LogicalKeyboardKey.digit8: '8',
    LogicalKeyboardKey.digit9: '9',
    LogicalKeyboardKey.numpad0: '0',
    LogicalKeyboardKey.numpad1: '1',
    LogicalKeyboardKey.numpad2: '2',
    LogicalKeyboardKey.numpad3: '3',
    LogicalKeyboardKey.numpad4: '4',
    LogicalKeyboardKey.numpad5: '5',
    LogicalKeyboardKey.numpad6: '6',
    LogicalKeyboardKey.numpad7: '7',
    LogicalKeyboardKey.numpad8: '8',
    LogicalKeyboardKey.numpad9: '9',
  };

  static final _hardwareOperators = {
    LogicalKeyboardKey.numpadAdd: '+',
    LogicalKeyboardKey.numpadSubtract: '-',
    LogicalKeyboardKey.numpadMultiply: '×',
    LogicalKeyboardKey.numpadDivide: '÷',
    LogicalKeyboardKey.numpadEqual: '=',
  };

  KeyEventResult _handleKey(BuildContext context, KeyEvent event) {
    if ((event is! KeyDownEvent && event is! KeyRepeatEvent) ||
        ModalRoute.of(context)?.isCurrent == false) {
      return KeyEventResult.ignored;
    }
    final keyboard = HardwareKeyboard.instance;
    if (keyboard.isControlPressed ||
        keyboard.isMetaPressed ||
        keyboard.isAltPressed) {
      return KeyEventResult.ignored;
    }
    final key = event.logicalKey;

    final character = event.character ?? key.keyLabel;
    // On real keyboards, shifted digits may actually be operator characters.
    final digit = RegExp(r'^\d$').hasMatch(character)
        ? character
        : event.character == null || event.character!.isEmpty
        ? _hardwareDigits[key]
        : null;
    if (digit != null) {
      onDigit(digit);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.backspace) {
      onBackspace();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.delete && onClear != null) {
      onClear!();
      return KeyEventResult.handled;
    }
    if (character == '.' ||
        key == LogicalKeyboardKey.period ||
        key == LogicalKeyboardKey.numpadDecimal) {
      if (decimalEnabled) onDecimalPoint();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.enter ||
        key == LogicalKeyboardKey.numpadEnter) {
      if (onSubmit != null && event is KeyDownEvent) {
        onSubmit!();
        return KeyEventResult.handled;
      }
      return KeyEventResult.ignored;
    }

    final operation =
        _hardwareOperators[key] ??
        switch (character) {
          '+' => '+',
          '-' => '-',
          '*' => '×',
          '/' => '÷',
          '%' => '%',
          '=' => '=',
          _ => null,
        };
    if (operation != null && onOperation != null) {
      if (event is KeyDownEvent) onOperation!(operation);
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    final compactAmount = doubleZero && MediaQuery.sizeOf(context).height < 680;
    final rows = onOperation != null
        ? [
            for (final labels in const [
              ['AC', '%', '÷', '⌫'],
              ['7', '8', '9', '×'],
              ['4', '5', '6', '−'],
              ['1', '2', '3', '+'],
              ['±', '0', '.', '='],
            ])
              [
                for (final label in labels)
                  _Key(
                    label: label == '⌫' ? null : label,
                    icon: label == '⌫' ? Icons.backspace_outlined : null,
                    semanticLabel: switch (label) {
                      'AC' => 'Clear all',
                      '⌫' => 'Delete',
                      '×' => 'Multiply',
                      '÷' => 'Divide',
                      '−' => 'Subtract',
                      '+' => 'Add',
                      '%' => 'Percent',
                      '±' => 'Change sign',
                      '=' => 'Equals',
                      '.' => 'Decimal point',
                      _ => label,
                    },
                    compact: true,
                    onTap: switch (label) {
                      'AC' => onClear,
                      '⌫' => onBackspace,
                      '.' => decimalEnabled ? onDecimalPoint : null,
                      '0' ||
                      '1' ||
                      '2' ||
                      '3' ||
                      '4' ||
                      '5' ||
                      '6' ||
                      '7' ||
                      '8' ||
                      '9' => () => onDigit(label),
                      _ => () => onOperation!(label),
                    },
                  ),
              ],
          ]
        : doubleZero
        ? [
            [
              _Key(
                label: 'AC',
                semanticLabel: 'Clear all',
                compact: true,
                onTap: onClear,
              ),
              _Key(
                icon: Icons.backspace_outlined,
                semanticLabel: 'Delete',
                compact: true,
                onTap: onBackspace,
                onLongPress: onClear,
              ),
            ],
            for (final row in _digitRows)
              [
                for (final d in row)
                  _Key(
                    label: d,
                    compact: compactAmount,
                    onTap: () => onDigit(d),
                  ),
              ],
            [
              _Key(
                label: '00',
                compact: compactAmount,
                onTap: () => onDigit('00'),
              ),
              _Key(
                label: '0',
                compact: compactAmount,
                onTap: () => onDigit('0'),
              ),
              _Key(
                label: '.',
                semanticLabel: 'Decimal point',
                compact: compactAmount,
                onTap: decimalEnabled ? onDecimalPoint : null,
              ),
            ],
          ]
        : [
            for (final row in _digitRows)
              [for (final d in row) _Key(label: d, onTap: () => onDigit(d))],
            [
              _Key(
                label: '.',
                semanticLabel: 'Decimal point',
                onTap: decimalEnabled ? onDecimalPoint : null,
              ),
              _Key(label: '0', onTap: () => onDigit('0')),
              _Key(
                icon: Icons.backspace_outlined,
                semanticLabel: 'Delete',
                onTap: onBackspace,
                onLongPress: onClear,
              ),
            ],
          ];
    final keypad = Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var r = 0; r < rows.length; r++) ...[
          if (r > 0) const SizedBox(height: _gap),
          Row(
            children: [
              for (var k = 0; k < rows[r].length; k++) ...[
                if (k > 0) const SizedBox(width: _gap),
                Expanded(child: rows[r][k]),
              ],
            ],
          ),
        ],
      ],
    );
    final platform = Theme.of(context).platform;
    final hardwareLayout =
        MediaQuery.sizeOf(context).width >= 720 ||
        const [
          TargetPlatform.windows,
          TargetPlatform.linux,
          TargetPlatform.macOS,
        ].contains(platform);
    if (!hardwareLayout) return keypad;
    // Focus only the keypad while the step is visible. Other sheet fields
    // retain normal typing and traversal; covered routes cannot handle keys.
    return Focus(
      focusNode: focusNode,
      autofocus: true,
      skipTraversal: true,
      onKeyEvent: (_, event) => _handleKey(context, event),
      child: keypad,
    );
  }
}

class _Key extends StatelessWidget {
  const _Key({
    this.label,
    this.icon,
    this.semanticLabel,
    required this.onTap,
    this.onLongPress,
    this.compact = false,
  }) : assert(label != null || icon != null);
  final String? label;
  final bool compact;
  final IconData? icon;
  final String? semanticLabel;

  /// Null shows the key disabled.
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final primary = SheetColors.of(context).primary;
    final operator =
        compact && const {'AC', '%', '÷', '×', '−', '+', '='}.contains(label);
    // Operators are solid accent pills with white text, like the app's main
    // action buttons.
    final opFill = primary;
    return GlassButton(
      // Calculator keys are flat, wide pills like a phone dialer's.
      height: compact ? 38 : 56,
      // Subtler than an action button in dark mode, so a full grid of keys
      // stays calm. In light mode a translucent key vanishes into the white
      // frost, so keys are solid light grey, raised off the sheet by a soft
      // shadow, like a phone dialer's.
      fill: dark
          ? Colors.white.withValues(alpha: operator ? .11 : .06)
          : (operator ? opFill : Colors.white),
      flatFill: dark ? null : (operator ? opFill : Colors.white),
      shadow: !dark,
      foregroundColor: onTap == null
          ? SheetColors.of(context).muted.withValues(alpha: .4)
          : (operator && !dark
                ? ThemeData.estimateBrightnessForColor(primary) ==
                          Brightness.dark
                      ? Colors.white
                      : Colors.black
                : null),
      textStyle: TextStyle(
        fontSize: compact ? 22 : 28,
        fontWeight: operator ? FontWeight.w600 : FontWeight.w500,
      ),
      onPressed: onTap == null
          ? null
          : () {
              VibrationSettings.softTick();
              onTap!();
            },
      onLongPress: onLongPress == null
          ? null
          : () {
              VibrationSettings.softTick();
              onLongPress!();
            },
      child: label != null
          ? Text(label!, semanticsLabel: semanticLabel)
          : Icon(icon, semanticLabel: semanticLabel),
    );
  }
}
