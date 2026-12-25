import 'package:flutter/material.dart';

/// The centered content boundary for secondary screens. Keep the Scaffold and
/// background full-viewport; put headers, tabs, content and bottom controls
/// inside this shared column so they track one another on larger displays.
class FeatureContent extends StatelessWidget {
  const FeatureContent({
    super.key,
    required this.child,
    this.alignment = Alignment.topCenter,
  });

  static const maxWidth = 620.0;
  final Widget child;
  final AlignmentGeometry alignment;

  @override
  Widget build(BuildContext context) => Align(
    alignment: alignment,
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: maxWidth),
      child: child,
    ),
  );
}
