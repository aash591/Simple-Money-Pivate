import 'dart:async' show unawaited;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Escape follows the same back request as Android: the current route (or
/// local history, selection or draft guard) decides what happens. Never
/// SystemNavigator.pop, browser history.back or a forced Navigator.pop.
class DesktopBackShortcut extends StatefulWidget {
  const DesktopBackShortcut({
    super.key,
    required this.navigatorKey,
    required this.child,
  });

  final GlobalKey<NavigatorState> navigatorKey;
  final Widget child;

  @override
  State<DesktopBackShortcut> createState() => _DesktopBackShortcutState();
}

class _DesktopBackShortcutState extends State<DesktopBackShortcut> {
  bool _backPending = false;

  bool get _enabled =>
      kIsWeb ||
      switch (defaultTargetPlatform) {
        TargetPlatform.windows ||
        TargetPlatform.linux ||
        TargetPlatform.macOS => true,
        _ => false,
      };

  Future<void> _back() async {
    final navigator = widget.navigatorKey.currentState;
    if (_backPending || navigator == null || !navigator.mounted) return;
    _backPending = true;
    try {
      // maybePop returns false at an unhandled root; deliberately ignore it.
      // A PopScope on Home can still clear search or return to the Home tab.
      await navigator.maybePop();
    } finally {
      _backPending = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!_enabled) return widget.child;
    // Inner shortcuts (for example the overflow menu) have precedence. This
    // wrapper lives inside the app-lock gate and needs no extra focus stop.
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(
          LogicalKeyboardKey.escape,
          includeRepeats: false,
        ): () =>
            unawaited(_back()),
      },
      child: widget.child,
    );
  }
}
