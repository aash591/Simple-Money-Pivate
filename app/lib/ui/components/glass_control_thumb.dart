import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import 'liquid_glass_nav_bar.dart' show LiquidGlassBackdrop;

/// A tiny optical control lens. At rest it is softly lit and almost opaque.
/// During an interaction it grows into clear glass and refracts the live
/// content beneath it. The existing app shader samples a single backdrop
/// texel per fragment (no blur or multichannel dispersion).
class GlassControlThumb extends StatefulWidget {
  const GlassControlThumb({
    super.key,
    required this.activation,
    required this.stretch,
    required this.repaint,
    required this.leading,
    required this.trailing,
    required this.trackHeight,
    this.enabled = true,
  });

  final double activation, stretch, trackHeight;
  final Listenable repaint;
  final Color leading, trailing;
  final bool enabled;

  static Size dimensions(double activation, double stretch) => Size(
    40 + activation * 15 + stretch * 7,
    24 + activation * 12 - stretch * 2,
  );

  @override
  State<GlassControlThumb> createState() => _GlassControlThumbState();
}

class _GlassControlThumbState extends State<GlassControlThumb> {
  static Future<ui.FragmentProgram>? _loading;
  static ui.FragmentProgram? _program;
  ui.FragmentShader? _shader;
  bool _awaiting = false;

  @override
  void initState() {
    super.initState();
    if (ui.ImageFilter.isShaderFilterSupported) {
      // Warm the shared program without allocating a shader for each idle row.
      _loading ??= ui.FragmentProgram.fromAsset('shaders/liquid_glass.frag')
          .then((program) => _program = program);
      _loading!.then<void>((_) {}, onError: (Object _) {});
      if (widget.activation > 0) _ensureShader();
    }
  }

  @override
  void didUpdateWidget(GlassControlThumb oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.activation > 0) _ensureShader();
  }

  void _ensureShader() {
    if (!ui.ImageFilter.isShaderFilterSupported || _shader != null || _awaiting)
      return;
    if (_program case final program?) {
      _shader = program.fragmentShader();
      return;
    }
    final load = _loading;
    if (load == null) return;
    _awaiting = true;
    load.then<void>(
      (program) {
        if (!mounted) return;
        _awaiting = false;
        setState(() => _shader = program.fragmentShader());
      },
      onError: (Object _) {
        _awaiting = false;
      },
    );
  }

  @override
  void dispose() {
    _shader?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final p = widget.activation.clamp(0.0, 1.0);
    final size = GlassControlThumb.dimensions(p, widget.stretch);
    final radius = BorderRadius.circular(size.height / 2);
    final live = _shader != null && p > .015;
    return SizedBox(
      width: size.width,
      height: size.height,
      child: Stack(
        fit: StackFit.expand,
        clipBehavior: Clip.none,
        children: [
          DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: radius,
              boxShadow: [
                // A tiny shadow, not a full-panel glass filter.
                BoxShadow(
                  color: Colors.black.withValues(alpha: dark ? .24 : .13),
                  blurRadius: 3 + p * 3,
                  offset: Offset(0, 1 + p),
                ),
              ],
            ),
          ),
          ClipRRect(
            borderRadius: radius,
            child: live
                ? LiquidGlassBackdrop(
                    shader: _shader!,
                    pixelRatio: MediaQuery.devicePixelRatioOf(context),
                    repaint: widget.repaint,
                    refractionHeight: 6 + p * 4,
                    refractionAmount: 9 * p,
                    magnification: Offset(1 + .07 * p, 1 + .20 * p),
                    tint: Colors.white.withValues(alpha: .025 * p),
                    highlight: (dark ? .45 : .7) * p,
                  )
                : CustomPaint(
                    painter: _LocalLens(
                      activation: p,
                      leading: widget.leading,
                      trailing: widget.trailing,
                      trackHeight: widget.trackHeight,
                      dark: dark,
                    ),
                  ),
          ),
          // Resting milky glass transitions into a transparent lens; the
          // directional edge highlights keep its volume readable throughout.
          CustomPaint(
            painter: _GlassFinish(
              activation: p,
              dark: dark,
              enabled: widget.enabled,
            ),
          ),
        ],
      ),
    );
  }
}

/// Cross-platform local optical fallback. The strip beneath the lens is
/// magnified and gently bowed rather than using a flat translucent badge.
/// This is also the test/Skia path; it never reads or blurs the whole page.
class _LocalLens extends CustomPainter {
  const _LocalLens({
    required this.activation,
    required this.leading,
    required this.trailing,
    required this.trackHeight,
    required this.dark,
  });

  final double activation, trackHeight;
  final Color leading, trailing;
  final bool dark;

  @override
  void paint(Canvas canvas, Size size) {
    if (activation <= 0) return;
    canvas.drawRect(
      Offset.zero & size,
      Paint()
        ..color = (dark ? Colors.black : Colors.white).withValues(
          alpha: .09 * activation,
        ),
    );
    final h = (trackHeight * (1 + .20 * activation)).clamp(
      0.0,
      size.height - 3,
    );
    final strip = Path()
      ..moveTo(0, size.height / 2 - h / 2 + 2)
      ..quadraticBezierTo(
        size.width / 2,
        size.height / 2 - h / 2 - 3,
        size.width,
        size.height / 2 - h / 2 + 2,
      )
      ..lineTo(size.width, size.height / 2 + h / 2 - 2)
      ..quadraticBezierTo(
        size.width / 2,
        size.height / 2 + h / 2 + 3,
        0,
        size.height / 2 + h / 2 - 2,
      )
      ..close();
    canvas.drawPath(
      strip,
      Paint()
        ..shader = LinearGradient(
          colors: [leading, leading, trailing, trailing],
          stops: const [0, .46, .54, 1],
        ).createShader(Offset.zero & size),
    );
  }

  @override
  bool shouldRepaint(_LocalLens old) =>
      activation != old.activation ||
      leading != old.leading ||
      trailing != old.trailing ||
      trackHeight != old.trackHeight ||
      dark != old.dark;
}

class _GlassFinish extends CustomPainter {
  const _GlassFinish({
    required this.activation,
    required this.dark,
    required this.enabled,
  });
  final double activation;
  final bool dark, enabled;

  @override
  void paint(Canvas canvas, Size size) {
    final p = activation;
    final rect = Offset.zero & size;
    final shape = RRect.fromRectAndRadius(
      rect,
      Radius.circular(size.height / 2),
    );
    final opacity = enabled ? 1.0 : .5;
    canvas.drawRRect(
      shape,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Colors.white.withValues(alpha: (.99 - .75 * p) * opacity),
            const Color(0xfff7f8fc)
                .withValues(alpha: (.94 - .89 * p) * opacity),
            const Color(0xffe3e6ed)
                .withValues(alpha: (.91 - .78 * p) * opacity),
          ],
          stops: const [0, .48, 1],
        ).createShader(rect),
    );
    final edge = shape.deflate(.65);
    canvas.drawRRect(
      edge,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.3
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Colors.white.withValues(alpha: (.55 + .43 * p) * opacity),
            Colors.white.withValues(alpha: (.10 + .18 * p) * opacity),
            Colors.white.withValues(alpha: (.35 + .53 * p) * opacity),
          ],
          stops: const [0, .54, 1],
        ).createShader(rect),
    );
    if (p > 0.01) {
      canvas.drawRRect(
        shape.deflate(2),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.0
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              Colors.black.withValues(alpha: (dark ? .16 : .10) * p),
              Colors.white.withValues(alpha: .11 * p),
              Colors.black.withValues(alpha: .09 * p),
            ],
          ).createShader(rect),
      );
    }
  }

  @override
  bool shouldRepaint(_GlassFinish old) =>
      activation != old.activation ||
      dark != old.dark ||
      enabled != old.enabled;
}
