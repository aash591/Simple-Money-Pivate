import 'package:flutter/material.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';

/// The app's wide capsule toggle. Independently implemented in Flutter,
/// inspired by the proportions of Convx's Cupertino controls. The thumb
/// follows drags directly and settles without overshooting.
class AppToggle extends StatefulWidget {
  const AppToggle({super.key, required this.value, required this.onChanged});

  final bool value;
  final ValueChanged<bool>? onChanged;

  @override
  State<AppToggle> createState() => _AppToggleState();
}

class _AppToggleState extends State<AppToggle>
    with SingleTickerProviderStateMixin {
  static const _travel = 20.0;
  late final _position = AnimationController(
    vsync: this,
    value: widget.value ? 1 : 0,
    duration: const Duration(milliseconds: 220),
  );
  bool _pressed = false;
  bool _dragging = false;
  bool _focused = false;
  bool get _enabled => widget.onChanged != null;

  void _settle(bool target) {
    final end = target ? 1.0 : 0.0;
    if (MediaQuery.disableAnimationsOf(context)) {
      _position.value = end;
    } else {
      _position.animateTo(end, curve: Curves.easeInOutCubic);
    }
  }

  void _press(bool value) {
    if (_pressed != value) setState(() => _pressed = value);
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
    widget.onChanged!(next);
  }

  @override
  void didUpdateWidget(AppToggle oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_enabled && _dragging) {
      _dragging = false;
      _pressed = false;
    }
    if (!_dragging &&
        (oldWidget.value != widget.value ||
            (oldWidget.onChanged != null && !_enabled))) {
      _settle(widget.value);
    }
  }

  @override
  void dispose() {
    _position.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final dark = scheme.brightness == Brightness.dark;
    final rtl = Directionality.of(context) == TextDirection.rtl;
    final duration = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 140);
    final onColor = dark ? const Color(0xff30d158) : const Color(0xff34c759);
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
                  animation: _position,
                  builder: (context, _) {
                    final fraction = rtl
                        ? 1 - _position.value
                        : _position.value;
                    final track = Color.lerp(
                      offColor,
                      onColor,
                      _position.value,
                    )!;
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
                              child: AnimatedScale(
                                scale: _pressed ? 1.035 : 1,
                                duration: duration,
                                curve: Curves.easeOutCubic,
                                child: AnimatedContainer(
                                  duration: duration,
                                  curve: Curves.easeOutCubic,
                                  width: 40,
                                  height: 24,
                                  decoration: BoxDecoration(
                                    borderRadius: BorderRadius.circular(12),
                                    color: Colors.white.withValues(
                                      alpha: _pressed ? .88 : 1,
                                    ),
                                    border: _pressed
                                        ? Border.all(
                                            color: Colors.white.withValues(
                                              alpha: .85,
                                            ),
                                          )
                                        : null,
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
      onTap: onChanged == null ? null : () => onChanged!(!value),
      trailing: AppToggle(value: value, onChanged: onChanged),
    ),
  );
}

/// A 40-by-24 capsule and narrow track with below-track tick marks. Built on
/// Flutter Slider so normal dragging, stepping, keyboard and accessibility
/// still work. The pressed thumb becomes a larger translucent capsule rather
/// than animating a live blur of the wallpaper on every slider movement.
class AppDimSlider extends StatelessWidget {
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
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final track = scheme.onSurface.withValues(alpha: .18);
    final dot = scheme.onSurface.withValues(alpha: .32);
    return SliderTheme(
      data: SliderTheme.of(context).copyWith(
        trackShape: const _EvenTrack(),
        trackHeight: 6,
        activeTrackColor: scheme.primary,
        inactiveTrackColor: track,
        disabledActiveTrackColor: track,
        disabledInactiveTrackColor: track,
        thumbColor: Colors.white,
        disabledThumbColor: Colors.white.withValues(alpha: .5),
        thumbShape: const _CapsuleThumb(),
        tickMarkShape: const _BelowTrackTicks(),
        activeTickMarkColor: dot,
        inactiveTickMarkColor: dot,
        disabledActiveTickMarkColor: dot,
        disabledInactiveTickMarkColor: dot,
        overlayColor: scheme.primary.withValues(alpha: .08),
        overlayShape: const RoundSliderOverlayShape(overlayRadius: 24),
        showValueIndicator: ShowValueIndicator.never,
      ),
      child: Slider(
        value: value,
        max: max,
        divisions: divisions,
        label: label ?? '${(value * 100).round()}%',
        semanticFormatterCallback: (v) => '${(v * 100).round()} percent',
        onChanged: onChanged,
      ),
    );
  }
}

class _EvenTrack extends RoundedRectSliderTrackShape {
  const _EvenTrack();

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
    double additionalActiveTrackHeight = 0,
  }) {
    super.paint(
      context,
      offset,
      parentBox: parentBox,
      sliderTheme: sliderTheme,
      enableAnimation: enableAnimation,
      textDirection: textDirection,
      thumbCenter: thumbCenter,
      secondaryOffset: secondaryOffset,
      isDiscrete: isDiscrete,
      isEnabled: isEnabled,
      additionalActiveTrackHeight: 0,
    );
  }
}

class _CapsuleThumb extends SliderComponentShape {
  const _CapsuleThumb();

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
  }) {
    final press = Curves.easeOutCubic.transform(
      activationAnimation.value.clamp(0.0, 1.0),
    );
    final size = Size(40 + 7 * press, 24 + 7 * press);
    final rect = Rect.fromCenter(
      center: center,
      width: size.width,
      height: size.height,
    );
    final shape = RRect.fromRectAndRadius(
      rect,
      Radius.circular(size.height / 2),
    );
    final white = Color.lerp(
      sliderTheme.disabledThumbColor ?? Colors.white,
      sliderTheme.thumbColor ?? Colors.white,
      enableAnimation.value,
    )!;
    final canvas = context.canvas;
    canvas.drawRRect(
      shape.shift(const Offset(0, 1.3)),
      Paint()..color = Colors.black.withValues(alpha: .08),
    );
    canvas.drawRRect(
      shape,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            white.withValues(alpha: white.a * (1 - .18 * press)),
            white.withValues(alpha: white.a * (1 - .53 * press)),
          ],
        ).createShader(rect),
    );
    if (press > 0) {
      canvas.drawRRect(
        shape.deflate(.6),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.15
          ..color = Colors.white.withValues(alpha: .82 * press),
      );
    }
  }
}

class _BelowTrackTicks extends RoundSliderTickMarkShape {
  const _BelowTrackTicks() : super(tickMarkRadius: 1.5);

  @override
  void paint(
    PaintingContext context,
    Offset center, {
    required RenderBox parentBox,
    required SliderThemeData sliderTheme,
    required Animation<double> enableAnimation,
    required TextDirection textDirection,
    required Offset thumbCenter,
    required bool isEnabled,
  }) {
    super.paint(
      context,
      center + const Offset(0, 7),
      parentBox: parentBox,
      sliderTheme: sliderTheme,
      enableAnimation: enableAnimation,
      textDirection: textDirection,
      thumbCenter: thumbCenter,
      isEnabled: isEnabled,
    );
  }
}
