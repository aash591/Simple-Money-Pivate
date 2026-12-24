import 'dart:async';
import 'dart:ui_web' as ui_web;

import 'package:flutter/widgets.dart';

void installWebBackNavigation() {
  ui_web.urlStrategy = _BackStrategy();
}

/// Navigator's single-entry mode keeps an origin entry immediately before
/// the app entry. Reuse the app entry on Back. Pushing a replacement during
/// popstate makes Chrome skip same-document entries on the next toolbar Back.
class _BackStrategy extends ui_web.HashUrlStrategy {
  final _browser = const ui_web.HashUrlStrategy();

  @override
  VoidCallback addPopStateListener(ui_web.PopStateListener listener) {
    var restoring = false;
    return super.addPopStateListener((state) {
      if (restoring && state is Map && state['flutter'] == true) {
        restoring = false;
        unawaited(WidgetsBinding.instance.handlePopRoute());
        return;
      }
      if (state is Map && state['origin'] == true && !restoring) {
        restoring = true;
        unawaited(_browser.go(1));
        return;
      }
      restoring = false;
      listener(state);
    });
  }
}
