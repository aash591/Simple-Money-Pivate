import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme/app_motion.dart';

import 'private_amount.dart';

/// A money amount whose digits roll like an odometer. Currency symbols, signs
/// and separators stay still; each digit reel turns on its own.
///
/// It rolls only when the eye was just pressed to show amounts. Opening the
/// app, switching account or period, a refresh and the like change the digits
/// without any motion.
///
/// The motion is meant to be quiet: a long, soft deceleration with no
/// overshoot, the digits at the right (the ones that change most) finishing
/// first, and the reel fading out at its top and bottom edge so digits dissolve
/// rather than being cut off. Nothing moves for reduced motion.
///
/// Reusable anywhere an amount is shown: pass the minor-unit [value] and a
/// [format] that turns it into text. Place inside PrivateAmount when the value
/// needs privacy protection.
class AnimatedAmount extends StatefulWidget {
  const AnimatedAmount({
    super.key,
    required this.value,
    required this.format,
    this.style,
  });

  final int value;
  final String Function(int) format;
  final TextStyle? style;

  /// The curve every reel decelerates along: the app's shared settle.
  static const curve = AppMotion.enter;

  @override
  State<AnimatedAmount> createState() => _AnimatedAmountState();
}

class _AnimatedAmountState extends State<AnimatedAmount> {
  late final bool _rollOnMount = PrivateAmount.revealing(context);

  @override
  Widget build(BuildContext context) {
    final formatted = widget.format(widget.value);
    if (MediaQuery.disableAnimationsOf(context)) {
      return Text(formatted, style: widget.style, maxLines: 1);
    }
    final textStyle = DefaultTextStyle.of(context).style
        .merge(widget.style)
        .copyWith(fontFeatures: const [FontFeature.tabularFigures()]);
    final scaler = MediaQuery.textScalerOf(context);
    final direction = Directionality.of(context);
    var width = 0.0, height = 0.0;
    for (var digit = 0; digit < 10; digit++) {
      final painter = TextPainter(
        text: TextSpan(text: '$digit', style: textStyle),
        textDirection: direction,
        textScaler: scaler,
        maxLines: 1,
      )..layout();
      width = math.max(width, painter.width);
      height = math.max(height, painter.height);
      painter.dispose();
    }
    final characters = formatted.characters.toList();
    var place = characters.where((c) => int.tryParse(c) != null).length;
    return Semantics(
      label: formatted,
      child: ExcludeSemantics(
        // Its own layer: while the digits roll, only they repaint, not the
        // card (and its charts) around them.
        child: RepaintBoundary(
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final character in characters)
                if (int.tryParse(character) case final digit?)
                  _DigitReel(
                    // Keep decimal places aligned when the number
                    // grows/shrinks.
                    key: ValueKey(--place),
                    digit: digit,
                    place: place,
                    roll: _rollOnMount,
                    width: width,
                    height: height,
                    style: textStyle,
                  )
                else
                  Text(character, style: textStyle, maxLines: 1),
            ],
          ),
        ),
      ),
    );
  }
}

class _DigitReel extends StatefulWidget {
  const _DigitReel({
    super.key,
    required this.digit,
    required this.place,
    required this.roll,
    required this.width,
    required this.height,
    required this.style,
  });
  final int digit, place;

  /// Whether to roll into place when first shown.
  final bool roll;
  final double width, height;
  final TextStyle style;

  @override
  State<_DigitReel> createState() => _DigitReelState();
}

class _DigitReelState extends State<_DigitReel>
    with SingleTickerProviderStateMixin {
  // Ones finish first and each place further left takes a little longer, so
  // the number settles from the right like a real counter.
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: Duration(milliseconds: 820 + math.min(widget.place, 6) * 70),
  );
  late double _from = widget.roll
      ? widget.digit - 3.0
      : widget.digit.toDouble();
  late double _to = widget.digit.toDouble();

  double get _position =>
      _from + (_to - _from) * AnimatedAmount.curve.transform(_controller.value);

  @override
  void initState() {
    super.initState();
    if (widget.roll) {
      _controller.forward();
    } else {
      _controller.value = 1;
    }
  }

  @override
  void didUpdateWidget(_DigitReel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.digit == widget.digit) return;
    _from = _to = widget.digit.toDouble();
    _controller.value = 1;
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  /// Fades the reel out over its top and bottom edge.
  static final _edge = const LinearGradient(
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
    colors: [
      Color(0x00000000),
      Color(0xFF000000),
      Color(0xFF000000),
      Color(0x00000000),
    ],
    stops: [0, .22, .78, 1],
  );

  @override
  Widget build(BuildContext context) => SizedBox(
    width: widget.width,
    height: widget.height,
    child: AnimatedBuilder(
      animation: _controller,
      builder: (context, _) {
        final position = _position;
        final current = position.floor();
        final fraction = position - current;
        Widget digit(int number, double offset) => Positioned(
          top: offset * widget.height,
          left: 0,
          right: 0,
          child: Text(
            '${number % 10}',
            style: widget.style,
            textAlign: TextAlign.center,
            maxLines: 1,
          ),
        );
        final reel = Stack(
          clipBehavior: Clip.hardEdge,
          children: [
            digit(current, -fraction),
            if (fraction > 0) digit(current + 1, 1 - fraction),
          ],
        );
        // At rest the digit is plain text, so a settled number is never
        // dimmed by the mask; it only applies while the reel is turning.
        if (_controller.isCompleted) return reel;
        return ShaderMask(
          blendMode: BlendMode.dstIn,
          shaderCallback: (bounds) => _edge.createShader(bounds),
          child: reel,
        );
      },
    ),
  );
}
