part of 'ik_mobile_playback.dart';

const _artSize = Size(264, 222);
const _platter = Rect.fromLTWH(35, 113, 155, 60);
const _pivot = Offset(207, 128);

class _MobileGramophoneArtwork extends StatelessWidget {
  const _MobileGramophoneArtwork({
    required this.width,
    required this.cover,
    required this.rotation,
    required this.armLowered,
    required this.animateArm,
    this.tint,
  });

  final double width;
  final ImageProvider? cover;
  final Animation<double> rotation;
  final bool armLowered, animateArm;
  final Color? tint;

  @override
  Widget build(BuildContext context) {
    return ExcludeSemantics(
      key: const ValueKey('ik-mobile-player-cover'),
      child: SizedBox(
        key: const ValueKey('ik-mobile-gramophone'),
        width: width,
        height: width / _artSize.aspectRatio,
        child: FittedBox(
          child: SizedBox.fromSize(
            size: _artSize,
            child: Stack(
              fit: StackFit.expand,
              children: [
                RepaintBoundary(
                  child: tint == null
                      ? const CustomPaint(painter: _GramophoneBody())
                      : ColorFiltered(
                          colorFilter: ColorFilter.mode(
                            tint!.withValues(alpha: .22),
                            BlendMode.srcATop,
                          ),
                          child: const CustomPaint(painter: _GramophoneBody()),
                        ),
                ),
                Positioned.fromRect(
                  rect: _platter,
                  child: FittedBox(
                    fit: BoxFit.fill,
                    child: SizedBox.square(
                      dimension: _platter.width,
                      child: RotationTransition(
                        key: const ValueKey('ik-mobile-gramophone-record'),
                        turns: rotation,
                        child: RepaintBoundary(
                          child: CustomPaint(
                            painter: const _VinylGrooves(),
                            child: Stack(
                              alignment: Alignment.center,
                              children: [
                                VideoCover(
                                  key: const ValueKey(
                                    'ik-mobile-gramophone-label',
                                  ),
                                  image: cover,
                                  size: 61,
                                  radius: 31,
                                ),
                                const DecoratedBox(
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    color: Color(0xffe4c89a),
                                  ),
                                  child: SizedBox.square(dimension: 3.5),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                AnimatedRotation(
                  key: const ValueKey('ik-mobile-gramophone-arm'),
                  alignment: Alignment(
                    2 * _pivot.dx / _artSize.width - 1,
                    2 * _pivot.dy / _artSize.height - 1,
                  ),
                  turns: armLowered ? 0 : .12,
                  duration: animateArm
                      ? const Duration(milliseconds: 280)
                      : Duration.zero,
                  curve: Curves.easeOutCubic,
                  child: const CustomPaint(painter: _GramophoneArm()),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

Paint _solid(int color) => Paint()..color = Color(color);

Paint _stroke(int color, double width) => _solid(color)
  ..style = PaintingStyle.stroke
  ..strokeCap = StrokeCap.round
  ..strokeJoin = StrokeJoin.round
  ..strokeWidth = width;

Paint _gradient(Offset from, Offset to, List<Color> colors) =>
    Paint()
      ..shader = ui.Gradient.linear(
        from,
        to,
        colors,
        List.generate(colors.length, (index) => index / (colors.length - 1)),
      );

class _GramophoneBody extends CustomPainter {
  const _GramophoneBody();

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawOval(
      const Rect.fromLTRB(12, 204, 250, 217),
      _solid(0x32362b26)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3),
    );
    for (final x in [28.0, 218.0]) {
      canvas.drawRRect(
        RRect.fromLTRBR(x, 199, x + 13, 214, const Radius.circular(3)),
        _solid(0xff483026),
      );
    }
    final cabinet = Path()
      ..moveTo(16, 168)
      ..lineTo(244, 168)
      ..lineTo(238, 200)
      ..quadraticBezierTo(237, 204, 232, 204)
      ..lineTo(28, 204)
      ..quadraticBezierTo(23, 204, 22, 199)
      ..close();
    canvas.drawPath(
      cabinet,
      _gradient(const Offset(100, 170), const Offset(105, 203), const [
        Color(0xff52382b),
        Color(0xff85593f),
        Color(0xff65432f),
      ]),
    );
    final deck = Path()
      ..moveTo(14, 164)
      ..lineTo(43, 116)
      ..quadraticBezierTo(45, 113, 49, 113)
      ..lineTo(210, 113)
      ..quadraticBezierTo(214, 113, 216, 116)
      ..lineTo(244, 164)
      ..quadraticBezierTo(249, 172, 241, 175)
      ..lineTo(18, 175)
      ..quadraticBezierTo(8, 173, 14, 164)
      ..close();
    canvas.drawPath(deck.shift(const Offset(0, 3)), _solid(0xff493023));
    canvas.drawPath(
      deck,
      _gradient(const Offset(40, 112), const Offset(128, 177), const [
        Color(0xffaf8660),
        Color(0xff82593d),
        Color(0xff916748),
      ]),
    );
    canvas.drawPath(deck, _stroke(0xff735035, 1.2));
    canvas.drawLine(
      const Offset(17, 173),
      const Offset(241, 173),
      _stroke(0xffc29969, 1.4),
    );
    final inset = RRect.fromLTRBR(30, 181, 231, 199, const Radius.circular(2));
    canvas.drawRRect(inset.shift(const Offset(0, .8)), _stroke(0xffaa7852, 1));
    canvas.drawRRect(inset, _stroke(0xff65442f, 1.3));
    for (final y in [186.0, 193.0]) {
      final grain = Path()
        ..moveTo(36, y)
        ..cubicTo(68, y - 3, 74, y + 2.6, 104, y);
      canvas.drawPath(grain, _stroke(0x61714b34, .8));
      canvas.drawPath(
        grain.shift(const Offset(116, 1)),
        _stroke(0x61714b34, .8),
      );
    }
    final footRail = RRect.fromLTRBR(
      19,
      201,
      241,
      207,
      const Radius.circular(2),
    );
    canvas.drawRRect(footRail, _solid(0xff553928));
    canvas.drawLine(
      const Offset(22, 202),
      const Offset(238, 202),
      _stroke(0xffa57951, 1.3),
    );
    final plaque = RRect.fromLTRBR(
      116,
      185,
      146,
      193,
      const Radius.circular(2),
    );
    canvas.drawRRect(
      plaque,
      _gradient(const Offset(120, 184), const Offset(122, 194), const [
        Color(0xffdfc192),
        Color(0xffa98450),
      ]),
    );
    for (final x in [119.5, 142.5]) {
      canvas.drawCircle(Offset(x, 189), .8, _solid(0xff785e3f));
    }
    final crank = Path()
      ..moveTo(241, 182)
      ..lineTo(248, 180)
      ..lineTo(251, 189)
      ..lineTo(256, 188);
    canvas.drawPath(crank, _stroke(0xff664c34, 3.3));
    canvas.drawPath(
      crank.shift(const Offset(0, -.5)),
      _stroke(0xffd3b27d, 1.3),
    );
    canvas.drawRRect(
      RRect.fromLTRBR(252, 184, 261, 190, const Radius.circular(2.5)),
      _solid(0xff563d30),
    );

    canvas.drawOval(
      _platter.inflate(2.5).shift(const Offset(0, 1.4)),
      _solid(0xff44392f),
    );
    canvas.drawOval(_platter.inflate(1.3), _solid(0xffbcaa87));
    _paintHorn(canvas);
    canvas.drawOval(
      const Rect.fromLTRB(195, 124, 219, 133),
      _solid(0xff705335),
    );
    canvas.drawOval(
      const Rect.fromLTRB(196, 123, 218, 130),
      _solid(0xffc6a16b),
    );
    canvas.drawCircle(_pivot, 6, _solid(0xff755733));
  }

  void _paintHorn(Canvas canvas) {
    final crook = Path()
      ..moveTo(175, 76)
      ..cubicTo(193, 83, 217, 70, 223, 83)
      ..cubicTo(232, 101, 205, 104, 207, 126);
    canvas.drawPath(crook, _stroke(0xff7c5932, 11));
    canvas.drawPath(crook, _stroke(0xffbc9256, 8));
    canvas.drawPath(
      crook.shift(const Offset(-1.1, -1.3)),
      _stroke(0xffead09a, 2.3),
    );
    final flare = Path()
      ..moveTo(105, 9)
      ..cubicTo(153, 1, 156, 62, 181, 74)
      ..lineTo(182, 82)
      ..cubicTo(153, 83, 129, 110, 86, 104)
      ..close();
    canvas.drawPath(
      flare,
      _gradient(const Offset(134, 38), const Offset(145, 94), const [
        Color(0xff9a703d),
        Color(0xffd7b67e),
        Color(0xffac824c),
        Color(0xff825c33),
      ]),
    );
    canvas.drawPath(flare, _stroke(0xff986e3d, 1.2));
    for (final x in [178.0, 182.0]) {
      canvas.drawLine(
        Offset(x + 1, 73.8),
        Offset(x - .8, 82.3),
        _stroke(0xff805b33, 2.3),
      );
      canvas.drawLine(
        Offset(x + 1, 74),
        Offset(x, 81),
        _stroke(0xffebd09b, 1.1),
      );
    }

    canvas.save();
    canvas.translate(94, 56);
    canvas.rotate(-.25);
    canvas.scale(1, .70);
    const throat = Offset(27, 21);
    const segments = 9;
    const sweep = 2 * math.pi / segments;
    final rim = Path();
    for (var i = 0; i < segments; i++) {
      final angle = i * sweep - math.pi * .58;
      final start = Offset.fromDirection(angle, 68);
      final crest = Offset.fromDirection(angle + sweep / 2, 87);
      final end = Offset.fromDirection(angle + sweep, 68);
      final ridge = Offset.lerp(throat, start, .54)! + const Offset(3, -2);
      final nextRidge = Offset.lerp(throat, end, .54)! + const Offset(3, -2);
      final petal = Path()
        ..moveTo(throat.dx, throat.dy)
        ..quadraticBezierTo(ridge.dx, ridge.dy, start.dx, start.dy)
        ..quadraticBezierTo(crest.dx, crest.dy, end.dx, end.dy)
        ..quadraticBezierTo(nextRidge.dx, nextRidge.dy, throat.dx, throat.dy)
        ..close();
      final light = (1 - math.sin(angle + .8)) / 2;
      canvas.drawPath(
        petal,
        _gradient(throat, Offset.lerp(start, crest, .5)!, [
          const Color(0xff76502d),
          Color.lerp(const Color(0xffa2743f), const Color(0xffce9c5a), light)!,
          Color.lerp(const Color(0xffc19659), const Color(0xfff3d69d), light)!,
        ]),
      );
      final fold = Path()
        ..moveTo(throat.dx, throat.dy)
        ..quadraticBezierTo(ridge.dx, ridge.dy, start.dx, start.dy);
      canvas.drawPath(fold, _stroke(0x627c542b, 1.3));
      canvas.drawPath(
        fold.shift(const Offset(0, -.85)),
        _stroke(0x78f1d099, .9),
      );
      if (i == 0) rim.moveTo(start.dx, start.dy);
      rim.quadraticBezierTo(crest.dx, crest.dy, end.dx, end.dy);
    }
    rim.close();
    canvas.drawPath(rim, _stroke(0xff9c7545, 3.6));
    canvas.drawPath(rim, _stroke(0xffeed2a0, 1.6));
    canvas.drawOval(
      Rect.fromCenter(center: throat, width: 17, height: 13),
      _solid(0xff98703f),
    );
    canvas.drawOval(
      Rect.fromCenter(center: throat, width: 13, height: 9),
      _solid(0xff5a3e26),
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(_GramophoneBody oldDelegate) => false;
}

class _VinylGrooves extends CustomPainter {
  const _VinylGrooves();

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final radius = size.shortestSide / 2;
    const finish = SweepGradient(
      transform: GradientRotation(-.75),
      colors: [
        Color(0xff222727),
        Color(0xff464b49),
        Color(0xff222525),
        Color(0xff1d2122),
        Color(0xff414748),
        Color(0xff222727),
      ],
    );
    canvas.drawCircle(
      center,
      radius,
      Paint()..shader = finish.createShader(Offset.zero & size),
    );
    for (double r = 34; r < radius - 1; r += 2.2) {
      canvas.drawCircle(center, r, _stroke(0x73878b82, .55));
    }
    for (final r in [45.3, 59.4, 71.5]) {
      canvas.drawCircle(center, r, _stroke(0xff252a29, 1.15));
    }
    canvas.drawArc(
      Rect.fromCircle(center: center, radius: radius - 1),
      -2.8,
      1.5,
      false,
      _stroke(0x99ffffff, 1.5),
    );
    canvas.drawCircle(center, 31.3, _solid(0xffbc9b65));
  }

  @override
  bool shouldRepaint(_VinylGrooves oldDelegate) => false;
}

class _GramophoneArm extends CustomPainter {
  const _GramophoneArm();

  @override
  void paint(Canvas canvas, Size size) {
    final arm = Path()
      ..moveTo(_pivot.dx, _pivot.dy)
      ..cubicTo(207, 139, 198, 144, 185, 148)
      ..lineTo(163, 154)
      ..quadraticBezierTo(160, 155, 157, 159);
    canvas.drawPath(arm, _stroke(0xff665339, 6.4));
    canvas.drawPath(arm, _stroke(0xffcfb78b, 4.6));
    canvas.drawPath(
      arm.shift(const Offset(-.5, -.9)),
      _stroke(0xfff2e1be, 1.4),
    );
    canvas.drawLine(
      const Offset(153, 161),
      const Offset(149, 165),
      _stroke(0xff444744, 1.4),
    );
    canvas.save();
    canvas.translate(155, 157);
    canvas.rotate(-.5);
    canvas.drawOval(const Rect.fromLTRB(-7.4, -6, 7.4, 6), _solid(0xff575347));
    canvas.drawOval(const Rect.fromLTRB(-6, -5.3, 6, 4.3), _solid(0xffc4ba9d));
    canvas.drawOval(const Rect.fromLTRB(-4, -3.6, 4, 2.5), _solid(0xff928974));
    canvas.restore();
    canvas.drawCircle(_pivot, 4.8, _solid(0xffe0c596));
    canvas.drawCircle(_pivot, 2.4, _solid(0xff97805c));
  }

  @override
  bool shouldRepaint(_GramophoneArm oldDelegate) => false;
}
