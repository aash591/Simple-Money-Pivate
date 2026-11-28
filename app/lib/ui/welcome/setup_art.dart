import 'package:flutter/material.dart';

import '../theme/app_theme.dart' show green;
import 'privacy_card.dart' show HeroSlot;

/// The pictures of the first-open setup, one per page.
enum SetupArt {
  welcome,
  currency,
  backup,
  sms,
  found,
  save,
  lock,
  unlocked,
  shield,
}

/// A setup page's picture: a few flat shapes that rise off their shadow as
/// the page opens and then float there, as the splash shows the wallet.
class SetupArtwork extends StatefulWidget {
  const SetupArtwork(this.art, {super.key, this.symbol = ''});
  final SetupArt art;

  /// The currency symbol on the front coin, for [SetupArt.currency].
  final String symbol;

  @override
  State<SetupArtwork> createState() => _SetupArtworkState();
}

class _SetupArtworkState extends State<SetupArtwork>
    with SingleTickerProviderStateMixin {
  // Plays once: a picture that never stops moving keeps the phone busy.
  late final _rise = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1100),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _rise.value = 1;
    } else if (_rise.isDismissed) {
      _rise.forward();
    }
  }

  @override
  void dispose() {
    _rise.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final art = widget.art == SetupArt.welcome
        ? Image.asset('assets/images/app_icon.webp', width: 118, height: 118)
        : CustomPaint(
            size: const Size(150, 112),
            painter: _ArtPainter(
              widget.art,
              scheme: scheme,
              dark: dark,
              symbol: widget.symbol,
            ),
          );
    return ExcludeSemantics(
      child: SizedBox(
        width: 200,
        height: 148,
        child: AnimatedBuilder(
          animation: _rise,
          child: art,
          builder: (context, child) {
            final t = Curves.easeOutCubic.transform(_rise.value);
            return Stack(
              alignment: Alignment.topCenter,
              children: [
                // The further it rises, the smaller and fainter its shadow.
                Positioned(
                  bottom: 6,
                  child: CustomPaint(
                    size: Size(104 - 22 * t, 14),
                    painter: _ShadowPainter(
                      (dark ? scheme.primary : const Color(0xff342070))
                          .withValues(alpha: (dark ? .55 : .26) - .1 * t),
                    ),
                  ),
                ),
                Positioned(
                  top: 22 - 18 * t,
                  child: Opacity(opacity: t, child: child),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

/// Fades [child] in and lifts it a little into place, after [delay], so a
/// page's parts arrive one after another instead of all at once.
class SetupEntrance extends StatefulWidget {
  const SetupEntrance({super.key, required this.delay, required this.child});
  final Duration delay;
  final Widget child;

  static const _length = Duration(milliseconds: 650);

  @override
  State<SetupEntrance> createState() => _SetupEntranceState();
}

class _SetupEntranceState extends State<SetupEntrance>
    with SingleTickerProviderStateMixin {
  late final _controller = AnimationController(
    vsync: this,
    duration: widget.delay + SetupEntrance._length,
  );
  late final Animation<double> _shown = CurvedAnimation(
    parent: _controller,
    curve: Interval(
      widget.delay.inMilliseconds / _controller.duration!.inMilliseconds,
      1,
      curve: Curves.easeOutCubic,
    ),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _controller.value = 1;
    } else if (_controller.isDismissed) {
      _controller.forward();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FadeTransition(
    opacity: _shown,
    child: AnimatedBuilder(
      animation: _shown,
      child: widget.child,
      builder: (context, child) => Transform.translate(
        offset: Offset(0, 14 * (1 - _shown.value)),
        child: child,
      ),
    ),
  );
}

class _ShadowPainter extends CustomPainter {
  const _ShadowPainter(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) => canvas.drawOval(
    Offset.zero & size,
    Paint()
      ..color = color
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 7),
  );

  @override
  bool shouldRepaint(_ShadowPainter old) => old.color != color;
}

class _ArtPainter extends CustomPainter {
  const _ArtPainter(
    this.art, {
    required this.scheme,
    required this.dark,
    required this.symbol,
  });
  final SetupArt art;
  final ColorScheme scheme;
  final bool dark;
  final String symbol;

  Color get _primary => scheme.primary;
  Color get _faint => scheme.onSurface.withValues(alpha: dark ? .14 : .08);
  Color get _line => scheme.onSurface.withValues(alpha: dark ? .22 : .14);
  Color get _paper => dark ? const Color(0xff2a2a30) : Colors.white;

  Paint _fill(Color color) => Paint()..color = color;

  @override
  void paint(Canvas canvas, Size size) {
    switch (art) {
      case SetupArt.welcome:
        break;
      case SetupArt.currency:
        _coins(canvas);
      case SetupArt.backup:
        _drive(canvas);
        _syncBadge(canvas, const Offset(120, 92));
      case SetupArt.sms:
        _messages(canvas);
      case SetupArt.found:
        _receipt(canvas, const Offset(40, 4));
        _badge(canvas, const Offset(112, 88), green);
      case SetupArt.save:
        canvas.save();
        canvas.translate(54, 58);
        canvas.rotate(-.14);
        canvas.translate(-54, -58);
        _receipt(canvas, const Offset(20, 8), color: _faint, rows: false);
        canvas.restore();
        _receipt(canvas, const Offset(46, 4));
        _badge(canvas, const Offset(114, 88), _primary, down: true);
      case SetupArt.lock:
        _padlock(canvas, open: false);
      case SetupArt.unlocked:
        _padlock(canvas, open: true);
      case SetupArt.shield:
        _shield(canvas);
    }
  }

  /// A padlock, its shackle lifted when [open]; a cloud sits behind it, as
  /// it guards what goes to Drive.
  void _padlock(Canvas canvas, {required bool open}) {
    final cloud = Path()
      ..addOval(Rect.fromCircle(center: const Offset(40, 50), radius: 20))
      ..addOval(Rect.fromCircle(center: const Offset(62, 36), radius: 25))
      ..addRRect(RRect.fromLTRBR(18, 46, 86, 70, const Radius.circular(12)));
    canvas.drawPath(cloud, _fill(_faint));
    final shackle = Path()
      ..moveTo(78, 62)
      ..lineTo(78, 40)
      ..arcToPoint(const Offset(116, 40), radius: const Radius.circular(19))
      ..lineTo(116, open ? 30 : 62);
    canvas.save();
    if (open) canvas.translate(0, -8);
    canvas.drawPath(
      shackle,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 10
        ..strokeCap = StrokeCap.round
        ..color = _line.withValues(alpha: dark ? .5 : .35),
    );
    canvas.restore();
    canvas.drawRRect(
      RRect.fromLTRBR(64, 54, 130, 106, const Radius.circular(14)),
      _fill(_primary),
    );
    canvas.drawCircle(const Offset(97, 74), 7, _fill(Colors.white));
    canvas.drawRRect(
      RRect.fromLTRBR(94, 76, 100, 92, const Radius.circular(3)),
      _fill(Colors.white),
    );
  }

  /// A shield with a tick: the PIN is set and checked.
  void _shield(Canvas canvas) {
    final shield = Path()
      ..moveTo(75, 4)
      ..cubicTo(92, 14, 108, 16, 120, 16)
      ..cubicTo(120, 62, 106, 92, 75, 108)
      ..cubicTo(44, 92, 30, 62, 30, 16)
      ..cubicTo(42, 16, 58, 14, 75, 4)
      ..close();
    canvas.drawPath(shield, _fill(_primary));
    _tick(canvas, const Offset(75, 56), 16, Colors.white, 6);
  }

  /// Three coins fanned out, the main currency's symbol on the front one.
  void _coins(Canvas canvas) {
    canvas.drawCircle(const Offset(46, 56), 32, _fill(_faint));
    canvas.drawCircle(const Offset(104, 50), 32, _fill(green));
    canvas.drawCircle(
      const Offset(104, 50),
      24,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..color = Colors.white.withValues(alpha: .3),
    );
    canvas.drawCircle(const Offset(74, 62), 40, _fill(_primary));
    canvas.drawCircle(
      const Offset(74, 62),
      31,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..color = Colors.white.withValues(alpha: .3),
    );
    final text = TextPainter(
      text: TextSpan(
        text: symbol,
        style: TextStyle(
          color: Colors.white,
          fontSize: symbol.characters.length <= 1 ? 32 : 18,
          fontWeight: FontWeight.w700,
        ),
      ),
      textDirection: TextDirection.ltr,
      maxLines: 1,
    )..layout(maxWidth: 56);
    text.paint(canvas, Offset(74 - text.width / 2, 62 - text.height / 2));
    text.dispose();
  }

  /// The Google Drive mark: three bands in Google's green, yellow and blue.
  void _drive(Canvas canvas) {
    // Points on a 256 square, scaled into the picture.
    const scale = .42, left = 21.0, top = 2.0;
    Path band(List<(double, double)> points) {
      final path = Path();
      for (final (i, (x, y)) in points.indexed) {
        final p = Offset(left + x * scale, top + y * scale);
        i == 0 ? path.moveTo(p.dx, p.dy) : path.lineTo(p.dx, p.dy);
      }
      return path..close();
    }

    final round = Paint()
      ..strokeJoin = StrokeJoin.round
      ..strokeWidth = 4
      ..style = PaintingStyle.fill;
    for (final (points, color) in [
      (
        [(78.0, 34.0), (118.0, 103.0), (40.0, 240.0), (0.0, 168.0)],
        const Color(0xff0f9d58),
      ),
      (
        [(88.0, 15.0), (168.0, 15.0), (248.0, 157.0), (168.0, 157.0)],
        const Color(0xfff4b400),
      ),
      (
        [(100.0, 168.0), (256.0, 168.0), (216.0, 240.0), (60.0, 240.0)],
        const Color(0xff4285f4),
      ),
    ]) {
      final path = band(points);
      canvas.drawPath(path, round..color = color);
      // Softened corners, as the real mark has.
      canvas.drawPath(
        path,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 4
          ..strokeJoin = StrokeJoin.round
          ..color = color,
      );
    }
  }

  /// A message, and in front of it the payment it turned into.
  void _messages(Canvas canvas) {
    canvas.drawRRect(
      RRect.fromLTRBR(10, 6, 100, 52, const Radius.circular(16)),
      _fill(_faint),
    );
    canvas.drawPath(
      Path()
        ..moveTo(22, 46)
        ..lineTo(16, 62)
        ..lineTo(36, 50)
        ..close(),
      _fill(_faint),
    );
    for (final (y, width) in [(22.0, 62.0), (36.0, 40.0)]) {
      canvas.drawRRect(
        RRect.fromLTRBR(26, y - 4, 26 + width, y + 4, const Radius.circular(4)),
        _fill(_line),
      );
    }
    canvas.drawRRect(
      RRect.fromLTRBR(44, 44, 140, 98, const Radius.circular(18)),
      _fill(_primary),
    );
    canvas.drawPath(
      Path()
        ..moveTo(124, 92)
        ..lineTo(134, 108)
        ..lineTo(112, 96)
        ..close(),
      _fill(_primary),
    );
    _tick(canvas, const Offset(92, 71), 15, Colors.white, 5);
  }

  /// A slip of paper with a few entries on it.
  void _receipt(Canvas canvas, Offset at, {Color? color, bool rows = true}) {
    final paper = RRect.fromRectAndRadius(
      at & const Size(72, 96),
      const Radius.circular(10),
    );
    canvas.drawRRect(paper, _fill(color ?? _paper));
    if (color != null) return;
    canvas.drawRRect(
      paper,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5
        ..color = _line,
    );
    if (!rows) return;
    for (var i = 0; i < 4; i++) {
      final y = at.dy + 22 + i * 17;
      canvas.drawRRect(
        RRect.fromLTRBR(
          at.dx + 12,
          y - 3,
          at.dx + 40,
          y + 3,
          const Radius.circular(3),
        ),
        _fill(_line),
      );
      canvas.drawRRect(
        RRect.fromLTRBR(
          at.dx + 48,
          y - 3,
          at.dx + 60,
          y + 3,
          const Radius.circular(3),
        ),
        _fill(i.isEven ? _primary.withValues(alpha: .7) : green),
      );
    }
  }

  /// A small round mark with two turning arrows: it syncs on its own.
  void _syncBadge(Canvas canvas, Offset c) {
    canvas.drawCircle(c, 19, _fill(dark ? scheme.surface : Colors.white));
    canvas.drawCircle(c, 16, _fill(_primary));
    const icon = Icons.sync_rounded;
    final glyph = TextPainter(
      text: TextSpan(
        text: String.fromCharCode(icon.codePoint),
        style: TextStyle(
          fontFamily: icon.fontFamily,
          package: icon.fontPackage,
          fontSize: 23,
          color: Colors.white,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    glyph.paint(canvas, c - Offset(glyph.width / 2, glyph.height / 2));
    glyph.dispose();
  }

  void _badge(Canvas canvas, Offset c, Color color, {bool down = false}) {
    canvas.drawCircle(c, 19, _fill(dark ? scheme.surface : Colors.white));
    canvas.drawCircle(c, 16, _fill(color));
    if (!down) return _tick(canvas, c, 8, Colors.white, 3.4);
    final stroke = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3.4
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..color = Colors.white;
    canvas.drawLine(c.translate(0, -7), c.translate(0, 6), stroke);
    canvas.drawPath(
      Path()
        ..moveTo(c.dx - 6, c.dy + 1)
        ..lineTo(c.dx, c.dy + 7)
        ..lineTo(c.dx + 6, c.dy + 1),
      stroke,
    );
  }

  void _tick(Canvas canvas, Offset c, double s, Color color, double width) {
    canvas.drawPath(
      Path()
        ..moveTo(c.dx - s, c.dy)
        ..lineTo(c.dx - s * .3, c.dy + s * .7)
        ..lineTo(c.dx + s, c.dy - s * .75),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = width
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..color = color,
    );
  }

  @override
  bool shouldRepaint(_ArtPainter old) =>
      old.art != art ||
      old.scheme != scheme ||
      old.dark != dark ||
      old.symbol != symbol;
}

/// A few quiet lines, each with a small icon: what a step does and doesn't
/// do, said before it asks for anything.
class SetupPoints extends StatelessWidget {
  const SetupPoints(this.points, {super.key});
  final List<(IconData, String)> points;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final (icon, point) in points)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 7),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(top: 1),
                    child: Icon(
                      icon,
                      size: 18,
                      color: theme.colorScheme.primary,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      point,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        height: 1.35,
                        color: theme.colorScheme.onSurface.withValues(
                          alpha: .82,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/// A page's title and the one line under it.
class SetupTitle extends StatelessWidget {
  const SetupTitle(this.title, this.line, {super.key});
  final String title, line;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          title,
          textAlign: TextAlign.center,
          style: theme.textTheme.headlineMedium?.copyWith(
            fontWeight: FontWeight.w700,
            letterSpacing: -.4,
          ),
        ),
        const SizedBox(height: 10),
        Text(
          line,
          textAlign: TextAlign.center,
          style: theme.textTheme.bodyLarge?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
            height: 1.5,
          ),
        ),
      ],
    );
  }
}

/// A setup page's top: its picture, in the same slot on every page, then
/// its [title] (usually a [SetupTitle]) and whatever follows, each bringing
/// its own spacing.
class SetupContent extends StatelessWidget {
  const SetupContent({
    super.key,
    required this.art,
    required this.title,
    this.children = const [],
  });
  final Widget art, title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      HeroSlot(child: art),
      const SizedBox(height: 20),
      title,
      ...children,
    ],
  );
}

/// The frame every setup page sits in: a reading-width column, centred,
/// clear of the system bars.
class SetupScaffold extends StatelessWidget {
  const SetupScaffold({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520),
          child: child,
        ),
      ),
    ),
  );
}

/// Crossfades from one setup page (or part of one) to the next, told apart
/// by [page]; at once with reduced motion.
class SetupCrossfade extends StatelessWidget {
  const SetupCrossfade({super.key, required this.page, required this.child});
  final Object page;
  final Widget child;

  @override
  Widget build(BuildContext context) => AnimatedSwitcher(
    duration: MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 320),
    switchInCurve: Curves.easeInOut,
    switchOutCurve: Curves.easeInOut,
    child: KeyedSubtree(key: ValueKey(page), child: child),
  );
}

/// A setup page's words: they scroll when they don't fit, and otherwise
/// fill the height so [alignment] can hold them at the top (pictures stay
/// put from page to page) or in the middle.
class SetupScrollBody extends StatelessWidget {
  const SetupScrollBody({
    super.key,
    required this.child,
    this.alignment = const Alignment(0, -1),
    this.controller,
  });
  final Widget child;
  final AlignmentGeometry alignment;
  final ScrollController? controller;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) => SingleChildScrollView(
      controller: controller,
      padding: const EdgeInsets.symmetric(horizontal: 24),
      child: ConstrainedBox(
        constraints: BoxConstraints(minHeight: box.maxHeight),
        child: Align(alignment: alignment, child: child),
      ),
    ),
  );
}
