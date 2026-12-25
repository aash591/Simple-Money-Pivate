import 'dart:math' as math;

import 'package:simple_money/state/vibration_settings.dart';

import 'package:flutter/material.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';

import 'glass_control_thumb.dart';

/// The app's wide capsule toggle. Independently implemented in Flutter,
/// inspired by the proportions of Convx's Cupertino controls. The thumb
/// follows drags directly and settles without overshooting.
class AppToggle extends StatefulWidget {
  const AppToggle({
    super.key,
    required this.value,
    required this.onChanged,
    this.haptic = true,
  });

  final bool haptic;

  final bool value;
  final ValueChanged<bool>? onChanged;

  @override
  State<AppToggle> createState() => _AppToggleState();
}

class _AppToggleState extends State<AppToggle> with TickerProviderStateMixin {
  static const _travel = 20.0;
  late final _position = AnimationController(
    vsync: this,
    value: widget.value ? 1 : 0,
    duration: const Duration(milliseconds: 220),
  );
  late final _pressMotion = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 180),
    reverseDuration: const Duration(milliseconds: 220),
  );
  late final _motion = Listenable.merge([_position, _pressMotion]);

  bool _pressed = false;
  bool _dragging = false;
  bool _focused = false;
  bool get _enabled => widget.onChanged != null;

  void _settle(bool target) {
    final end = target ? 1.0 : 0.0;
    if (MediaQuery.disableAnimationsOf(context)) {
      _position.value = end;
    } else {
      _position.animateTo(end, curve: const Cubic(.25, .76, .26, 1));
    }
  }

  void _press(bool value) {
    if (_pressed == value) return;
    _pressed = value;
    if (MediaQuery.disableAnimationsOf(context)) {
      _pressMotion.value = value ? 1 : 0;
    } else if (value) {
      _pressMotion.forward();
    } else {
      _pressMotion.reverse();
    }
  }

  void _change(bool next) {
    _dragging = false;
    _press(false);
    if (!_enabled || next == widget.value) {
      _settle(widget.value);
      return;
    }
    // The parent owns the actual value. An enabled callback may be waiting
    // for authentication or another confirmation, so let its update settle
    // the control rather than permanently displaying an optimistic value.
    _settle(widget.value);
    if (widget.haptic) VibrationSettings.toggle(next);
    widget.onChanged!(next);
  }

  @override
  void didUpdateWidget(AppToggle oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_enabled && _dragging) {
      _dragging = false;
      _press(false);
    }
    if (!_dragging &&
        (oldWidget.value != widget.value ||
            (oldWidget.onChanged != null && !_enabled))) {
      _settle(widget.value);
    }
  }

  @override
  void dispose() {
    _pressMotion.dispose();
    _position.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final dark = scheme.brightness == Brightness.dark;
    final rtl = Directionality.of(context) == TextDirection.rtl;
    final onColor = scheme.primary;
    final offColor = scheme.onSurface.withValues(alpha: dark ? .19 : .18);
    return Semantics(
      toggled: widget.value,
      enabled: _enabled,
      onTap: _enabled ? () => _change(!widget.value) : null,
      child: FocusableActionDetector(
        enabled: _enabled,
        onShowFocusHighlight: (value) => setState(() => _focused = value),
        shortcuts: const {
          SingleActivator(LogicalKeyboardKey.space): ActivateIntent(),
          SingleActivator(LogicalKeyboardKey.enter): ActivateIntent(),
        },
        actions: {
          ActivateIntent: CallbackAction<ActivateIntent>(
            onInvoke: (_) {
              _change(!widget.value);
              return null;
            },
          ),
        },
        child: MouseRegion(
          cursor: _enabled
              ? SystemMouseCursors.click
              : SystemMouseCursors.basic,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            dragStartBehavior: DragStartBehavior.down,
            excludeFromSemantics: true,
            onTapDown: _enabled ? (_) => _press(true) : null,
            onTapUp: _enabled ? (_) => _press(false) : null,
            onTapCancel: _enabled
                ? () {
                    if (!_dragging) _press(false);
                  }
                : null,
            onTap: _enabled ? () => _change(!widget.value) : null,
            onHorizontalDragStart: _enabled
                ? (_) {
                    _dragging = true;
                    _position.stop();
                    _press(true);
                  }
                : null,
            onHorizontalDragUpdate: _enabled
                ? (details) {
                    final delta = details.delta.dx * (rtl ? -1 : 1);
                    _position.value = (_position.value + delta / _travel).clamp(
                      0.0,
                      1.0,
                    );
                  }
                : null,
            onHorizontalDragEnd: _enabled
                ? (details) {
                    final velocity =
                        (details.primaryVelocity ?? 0) * (rtl ? -1 : 1);
                    _change(
                      velocity.abs() > 180
                          ? velocity > 0
                          : _position.value >= .5,
                    );
                  }
                : null,
            onHorizontalDragCancel: _enabled
                ? () => _change(widget.value)
                : null,
            child: SizedBox(
              width: 64,
              height: 48,
              child: Center(
                child: AnimatedBuilder(
                  animation: _motion,
                  builder: (context, _) {
                    final fraction = rtl
                        ? 1 - _position.value
                        : _position.value;
                    final track = Color.lerp(
                      offColor,
                      onColor,
                      _position.value,
                    )!;
                    final stretch = math.sin(math.pi * _position.value).abs();
                    final activation = math.max(
                      _pressMotion.value,
                      _position.isAnimating ? stretch * .86 : 0.0,
                    );
                    final thumbSize = GlassControlThumb.dimensions(
                      activation,
                      stretch,
                    );
                    return Opacity(
                      opacity: _enabled ? 1 : .45,
                      child: Container(
                        width: 64,
                        height: 28,
                        decoration: BoxDecoration(
                          color: track,
                          borderRadius: BorderRadius.circular(14),
                          border: _focused
                              ? Border.all(color: scheme.primary, width: 1.5)
                              : null,
                        ),
                        child: Stack(
                          clipBehavior: Clip.none,
                          children: [
                            Positioned(
                              left: 2 + _travel * fraction,
                              top: 2,
                              child: SizedBox(
                                width: 40,
                                height: 24,
                                child: OverflowBox(
                                  minWidth: thumbSize.width,
                                  maxWidth: thumbSize.width,
                                  minHeight: thumbSize.height,
                                  maxHeight: thumbSize.height,
                                  child: GlassControlThumb(
                                    activation: activation,
                                    stretch: stretch,
                                    repaint: _motion,
                                    leading: track,
                                    trailing: track,
                                    trackHeight: 28,
                                    enabled: _enabled,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Keep the semantics and full-row tap behavior of a switch settings tile.
class AppToggleTile extends StatelessWidget {
  const AppToggleTile({
    super.key,
    required this.title,
    this.subtitle,
    this.secondary,
    required this.value,
    required this.onChanged,
  });
  final Widget title;
  final Widget? subtitle, secondary;
  final bool value;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) => MergeSemantics(
    child: ListTile(
      leading: secondary,
      title: title,
      subtitle: subtitle,
      enabled: onChanged != null,
      onTap: onChanged == null
          ? null
          : () {
              VibrationSettings.toggle(!value);
              onChanged!(!value);
            },
      trailing: AppToggle(value: value, onChanged: onChanged),
    ),
  );
}

/// Native Slider input and accessibility, with an independently painted rail
/// and a shared optical lens that moves and stretches smoothly as values snap.
class AppDimSlider extends StatefulWidget {
  const AppDimSlider({
    super.key,
    required this.value,
    required this.onChanged,
    this.max = 1,
    this.divisions,
    this.label,
  });

  final double value, max;
  final int? divisions;
  final String? label;
  final ValueChanged<double>? onChanged;

  @override
  State<AppDimSlider> createState() => _AppDimSliderState();
}

class _AppDimSliderState extends State<AppDimSlider>
    with TickerProviderStateMixin {
  static const _inset = 24.0;
  late double _target = widget.value / widget.max;
  late final _position = AnimationController(
    vsync: this,
    value: _target,
    duration: const Duration(milliseconds: 130),
  );
  late final _pressMotion = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 180),
    reverseDuration: const Duration(milliseconds: 230),
  );
  late final _motion = Listenable.merge([_position, _pressMotion]);
  bool _dragging = false;
  int? _lastHapticDetent;
  final _hapticClock = Stopwatch();

  int _detent(double value) =>
      (value / widget.max * (widget.divisions ?? 20)).round();

  void _tick(double value) {
    final next = _detent(value);
    if (next == (_lastHapticDetent ?? _detent(widget.value))) return;
    _lastHapticDetent = next;
    if (_hapticClock.isRunning && _hapticClock.elapsedMilliseconds < 45) return;
    _hapticClock
      ..reset()
      ..start();
    VibrationSettings.sliderTick();
  }

  void _move(double value) {
    final target = (value / widget.max).clamp(0.0, 1.0);
    if (target == _target && _position.isAnimating) return;
    _target = target;
    if (MediaQuery.disableAnimationsOf(context)) {
      _position.value = target;
    } else {
      _position.animateTo(
        target,
        duration: _dragging
            ? const Duration(milliseconds: 90)
            : const Duration(milliseconds: 200),
        curve: _dragging ? Curves.easeOutCubic : const Cubic(.23, .7, .25, 1),
      );
    }
  }

  void _press(bool active) {
    _dragging = active;
    _lastHapticDetent = active ? _detent(widget.value) : null;
    _hapticClock
      ..stop()
      ..reset();
    if (MediaQuery.disableAnimationsOf(context)) {
      _pressMotion.value = active ? 1 : 0;
    } else if (active) {
      _pressMotion.forward();
    } else {
      _pressMotion.reverse();
    }
  }

  @override
  void didUpdateWidget(AppDimSlider oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.value != widget.value || oldWidget.max != widget.max) {
      _move(widget.value);
    }
    if (widget.onChanged == null && _dragging) _press(false);
  }

  @override
  void dispose() {
    _position.dispose();
    _pressMotion.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final inactive = scheme.onSurface.withValues(alpha: .19);
    final active = widget.onChanged == null ? inactive : scheme.primary;
    final dot = scheme.onSurface.withValues(alpha: .32);
    final rtl = Directionality.of(context) == TextDirection.rtl;
    return SizedBox(
      height: 48,
      child: LayoutBuilder(
        builder: (context, constraints) => Stack(
          fit: StackFit.expand,
          clipBehavior: Clip.none,
          children: [
            AnimatedBuilder(
              animation: _position,
              builder: (context, _) => CustomPaint(
                painter: _DimRail(
                  fraction: _position.value,
                  active: active,
                  inactive: inactive,
                  dot: dot,
                  rtl: rtl,
                  divisions: widget.divisions,
                ),
              ),
            ),
            SliderTheme(
              data: SliderTheme.of(context).copyWith(
                trackShape: const _DimGeometry(),
                trackHeight: 6,
                padding: EdgeInsets.zero,
                activeTrackColor: Colors.transparent,
                inactiveTrackColor: Colors.transparent,
                thumbShape: const _InvisibleThumb(),
                tickMarkShape: const RoundSliderTickMarkShape(
                  tickMarkRadius: 0,
                ),
                overlayColor: scheme.primary.withValues(alpha: .06),
                overlayShape: const RoundSliderOverlayShape(overlayRadius: 24),
                showValueIndicator: ShowValueIndicator.never,
              ),
              child: Slider(
                value: widget.value,
                max: widget.max,
                divisions: widget.divisions,
                label: widget.label ?? '${(widget.value * 100).round()}%',
                semanticFormatterCallback: (v) =>
                    '${(v * 100).round()} percent',
                onChangeStart: widget.onChanged == null
                    ? null
                    : (_) => _press(true),
                onChangeEnd: widget.onChanged == null
                    ? null
                    : (_) => _press(false),
                onChanged: widget.onChanged == null
                    ? null
                    : (next) {
                        _tick(next);
                        _move(next);
                        widget.onChanged!(next);
                      },
              ),
            ),
            AnimatedBuilder(
              animation: _motion,
              builder: (context, _) {
                final distance = (_target - _position.value).abs();
                final stretch = (distance * 5).clamp(0.0, 1.0);
                final p = math.max(_pressMotion.value, stretch * .72);
                final thumb = GlassControlThumb.dimensions(p, stretch);
                final physical = rtl ? 1 - _position.value : _position.value;
                final x =
                    _inset +
                    math.max(0, constraints.maxWidth - 2 * _inset) * physical;
                return Positioned(
                  left: x - thumb.width / 2,
                  top: (48 - thumb.height) / 2,
                  child: IgnorePointer(
                    child: GlassControlThumb(
                      activation: p,
                      stretch: stretch,
                      repaint: _motion,
                      leading: rtl ? inactive : active,
                      trailing: rtl ? active : inactive,
                      trackHeight: 6,
                      enabled: widget.onChanged != null,
                    ),
                  ),
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}

/// Coordinate system shared by the visible rail and native input widget.
class _DimGeometry extends SliderTrackShape {
  const _DimGeometry();

  @override
  Rect getPreferredRect({
    required RenderBox parentBox,
    Offset offset = Offset.zero,
    required SliderThemeData sliderTheme,
    bool isEnabled = false,
    bool isDiscrete = false,
  }) => Rect.fromCenter(
    center:
        offset + Offset(parentBox.size.width / 2, parentBox.size.height / 2),
    width: math.max(0, parentBox.size.width - 48),
    height: 6,
  );

  @override
  void paint(
    PaintingContext context,
    Offset offset, {
    required RenderBox parentBox,
    required SliderThemeData sliderTheme,
    required Animation<double> enableAnimation,
    required TextDirection textDirection,
    required Offset thumbCenter,
    Offset? secondaryOffset,
    bool isDiscrete = false,
    bool isEnabled = false,
  }) {}
}

class _InvisibleThumb extends SliderComponentShape {
  const _InvisibleThumb();
  @override
  Size getPreferredSize(bool isEnabled, bool isDiscrete) => const Size(40, 24);
  @override
  void paint(
    PaintingContext context,
    Offset center, {
    required Animation<double> activationAnimation,
    required Animation<double> enableAnimation,
    required bool isDiscrete,
    required TextPainter labelPainter,
    required RenderBox parentBox,
    required SliderThemeData sliderTheme,
    required TextDirection textDirection,
    required double value,
    required double textScaleFactor,
    required Size sizeWithOverflow,
  }) {}
}

class _DimRail extends CustomPainter {
  const _DimRail({
    required this.fraction,
    required this.active,
    required this.inactive,
    required this.dot,
    required this.rtl,
    required this.divisions,
  });
  final double fraction;
  final Color active, inactive, dot;
  final bool rtl;
  final int? divisions;

  @override
  void paint(Canvas canvas, Size size) {
    final width = math.max(0.0, size.width - 48);
    final rect = Rect.fromLTWH(24, size.height / 2 - 3, width, 6);
    final shape = RRect.fromRectAndRadius(rect, const Radius.circular(3));
    canvas.drawRRect(shape, Paint()..color = inactive);
    canvas.save();
    canvas.clipRRect(shape);
    final filled = width * fraction;
    canvas.drawRect(
      Rect.fromLTWH(
        rtl ? rect.right - filled : rect.left,
        rect.top,
        filled,
        rect.height,
      ),
      Paint()..color = active,
    );
    canvas.restore();
    final n = divisions;
    if (n != null && n > 0) {
      for (var i = 0; i <= n; i++) {
        canvas.drawCircle(
          Offset(rect.left + width * i / n, rect.center.dy + 8),
          1.4,
          Paint()..color = dot,
        );
      }
    }
  }

  @override
  bool shouldRepaint(_DimRail old) =>
      fraction != old.fraction ||
      active != old.active ||
      inactive != old.inactive ||
      dot != old.dot ||
      rtl != old.rtl ||
      divisions != old.divisions;
}
