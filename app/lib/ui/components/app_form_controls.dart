import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../theme/sheet_colors.dart';
import 'choice_list_sheet.dart';

/// Standard form controls for page and sheet forms. Unlike the bare Material
/// input theme, their surface remains visible even when the field is empty.
InputDecoration appFormDecoration(
  BuildContext context,
  InputDecoration decoration, {
  bool compact = false,
}) {
  final scheme = Theme.of(context).colorScheme;
  final colors = SheetColors.of(context);
  OutlineInputBorder border(Color color, [double width = 1]) =>
      OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide(color: color, width: width),
      );
  final idle = border(scheme.onSurface.withValues(alpha: .12));
  final error = border(scheme.error);
  return decoration.copyWith(
    filled: true,
    fillColor: scheme.onSurface.withValues(alpha: .055),
    floatingLabelBehavior: FloatingLabelBehavior.always,
    labelStyle: TextStyle(fontSize: 18, color: scheme.onSurfaceVariant),
    floatingLabelStyle: TextStyle(fontSize: 18, color: scheme.onSurfaceVariant),
    hintStyle: TextStyle(fontSize: 18, color: scheme.onSurfaceVariant),
    prefixStyle: TextStyle(fontSize: 16, color: scheme.onSurfaceVariant),
    suffixStyle: TextStyle(fontSize: 16, color: scheme.onSurfaceVariant),
    errorStyle: TextStyle(fontSize: 13, color: scheme.error),
    errorMaxLines: 3,
    contentPadding: EdgeInsets.symmetric(
      horizontal: compact ? 6 : 14,
      vertical: compact ? 12 : 17,
    ),
    isDense: true,
    border: idle,
    enabledBorder: idle,
    disabledBorder: idle,
    focusedBorder: border(colors.primary, 1.5),
    errorBorder: error,
    focusedErrorBorder: border(scheme.error, 1.5),
  );
}

/// Keep the real editable TextField, keyboard, validation, and controller
/// semantics while sharing the visual treatment with choice fields.
TextField appFormField(
  BuildContext context, {
  Key? key,
  required TextEditingController? controller,
  required InputDecoration decoration,
  TextInputType? keyboardType,
  TextInputAction? textInputAction,
  List<TextInputFormatter>? inputFormatters,
  ValueChanged<String>? onChanged,
  ValueChanged<String>? onSubmitted,
  bool? enabled,
  bool autofocus = false,
  int? maxLength,
  TextAlign textAlign = TextAlign.start,
  bool compact = false,
}) => TextField(
  key: key,
  controller: controller,
  keyboardType: keyboardType,
  textInputAction: textInputAction,
  inputFormatters: inputFormatters,
  onChanged: onChanged,
  onSubmitted: onSubmitted,
  enabled: enabled,
  autofocus: autofocus,
  maxLength: maxLength,
  textAlign: textAlign,
  style: TextStyle(
    fontSize: compact ? 17 : 19,
    fontWeight: FontWeight.w500,
    color: Theme.of(context).colorScheme.onSurface,
  ),
  decoration: appFormDecoration(context, decoration, compact: compact),
);

/// A form selector backed by the app's existing adaptive choice sheet,
/// rather than a platform dropdown with unrelated colors and motion.
class AppChoiceField<T> extends StatelessWidget {
  const AppChoiceField({
    super.key,
    required this.label,
    required this.value,
    required this.items,
    required this.onChanged,
    this.placeholder = 'Choose',
  });

  final String label;
  final T? value;
  final List<ChoiceItem<T>> items;
  final ValueChanged<T> onChanged;
  final String placeholder;

  @override
  Widget build(BuildContext context) {
    final selected = items.where((item) => item.value == value).firstOrNull;
    final colors = Theme.of(context).colorScheme;
    final radius = BorderRadius.circular(14);
    return Semantics(
      button: true,
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          borderRadius: radius,
          onTap: () async {
            FocusScope.of(context).unfocus();
            final next = await showChoiceListSheet<T>(
              context,
              title: label,
              items: items,
              selected: value,
            );
            if (next != null && context.mounted) onChanged(next);
          },
          child: InputDecorator(
            isEmpty: false,
            decoration: appFormDecoration(
              context,
              InputDecoration(labelText: label),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    selected?.label ?? placeholder,
                    style: TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w500,
                      color: selected == null
                          ? colors.onSurfaceVariant
                          : colors.onSurface,
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                Icon(
                  Icons.unfold_more_rounded,
                  size: 20,
                  color: colors.onSurfaceVariant,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
