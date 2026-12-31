import 'dart:ui' as ui;
import 'dart:math' as math;

import 'ik_glass.dart';

import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';

/// 两端完整歌词页共用的底色、文字对比度和边缘渐隐。
abstract final class IkLyricStageStyle {
  static const defaultBackground = Color(0xff052c93);
  static const transition = Duration(milliseconds: 200);
  static const scrollTransition = Duration(milliseconds: 420);
  static const emphasisTransition = Duration(milliseconds: 260);
  static const curve = Curves.easeOutCubic;
  static const lineColorTransition = Duration(milliseconds: 420);
  static const lineColorCurve = Curves.easeInOutCubic;

  static Widget depth({
    required int distance,
    required bool reduceMotion,
    required Widget child,
  }) {
    final d = distance.clamp(0, 3);
    final duration = reduceMotion ? Duration.zero : AppMotion.lyricLineFade;
    final blur = reduceMotion ? 0.0 : const [0.0, .8, 1.8, 2.8][d];
    return AnimatedOpacity(
      opacity: reduceMotion && d != 0 ? .62 : const [1.0, .52, .32, .2][d],
      duration: duration,
      child: AnimatedScale(
        duration: duration,
        scale: reduceMotion ? 1 : const [1.0, .97, .95, .93][d],
        child: ImageFiltered(
          enabled: blur > 0,
          imageFilter: ui.ImageFilter.blur(sigmaX: blur, sigmaY: blur),
          child: child,
        ),
      ),
    );
  }

  static Widget emphasize({
    required bool active,
    required bool reduceMotion,
    required Widget child,
  }) {
    return _IkLyricEmphasis(
      active: active,
      reduceMotion: reduceMotion,
      child: child,
    );
  }

  static BoxDecoration background(Color? userBackground) =>
      userBackground == null
      ? const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [defaultBackground, Color(0xff041c66), Color(0xff020d40)],
          ),
        )
      : BoxDecoration(color: userBackground);

  static Color activeColor(Color? custom, Color? userBackground) {
    if (custom != null) return custom;
    if (userBackground == null) return Colors.white;
    return ThemeData.estimateBrightnessForColor(userBackground) ==
            Brightness.dark
        ? Colors.white
        : const Color(0xff172332);
  }

  static Color otherColor(Color? custom, Color? userBackground) =>
      custom ?? activeColor(null, userBackground).withValues(alpha: .57);

  static Widget fadeEdges(Widget child) => ShaderMask(
    blendMode: BlendMode.dstIn,
    shaderCallback: const LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      colors: [
        Color(0x22ffffff),
        Colors.white,
        Colors.white,
        Color(0x22ffffff),
      ],
      stops: [0, .32, .68, 1],
    ).createShader,
    child: child,
  );
}

class _IkLyricEmphasis extends StatefulWidget {
  const _IkLyricEmphasis({
    required this.active,
    required this.reduceMotion,
    required this.child,
  });

  final bool active, reduceMotion;
  final Widget child;

  @override
  State<_IkLyricEmphasis> createState() => _IkLyricEmphasisState();
}

class _IkLyricEmphasisState extends State<_IkLyricEmphasis>
    with SingleTickerProviderStateMixin {
  static const _maxScale = 1.06;
  late final _scale = AnimationController.unbounded(
    vsync: this,
    value: widget.active ? _maxScale : 1,
    animationBehavior: AnimationBehavior.preserve,
  );

  @override
  void didUpdateWidget(_IkLyricEmphasis oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.active == widget.active &&
        oldWidget.reduceMotion == widget.reduceMotion) {
      return;
    }
    final target = widget.active ? _maxScale : 1.0;
    if (widget.reduceMotion) {
      _scale.value = target;
    } else {
      _scale.animateWith(
        SpringSimulation(
          const SpringDescription(mass: 1, stiffness: 225, damping: 30),
          _scale.value,
          target,
          _scale.velocity,
          snapToEnd: true,
          tolerance: const Tolerance(distance: .0001, velocity: .001),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) => FractionallySizedBox(
    widthFactor: 1 / _maxScale,
    child: AnimatedBuilder(
      animation: _scale,
      child: widget.child,
      builder: (_, child) => Transform.scale(scale: _scale.value, child: child),
    ),
  );

  @override
  void dispose() {
    _scale.dispose();
    super.dispose();
  }
}

class IkInterludeDots extends StatefulWidget {
  const IkInterludeDots({super.key, required this.playing});
  final bool playing;
  @override
  State<IkInterludeDots> createState() => _IkInterludeDotsState();
}

class _IkInterludeDotsState extends State<IkInterludeDots>
    with SingleTickerProviderStateMixin {
  late final _beat = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1800),
  );
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(IkInterludeDots oldWidget) {
    super.didUpdateWidget(oldWidget);
    _sync();
  }

  void _sync() {
    if (widget.playing && !ikReduceEffects(context)) {
      if (!_beat.isAnimating) _beat.repeat();
    } else {
      _beat.stop();
    }
  }

  @override
  void dispose() {
    _beat.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _beat,
    builder: (context, _) => Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        for (int i = 0; i < 3; i++)
          Opacity(
            opacity: .6 + .38 * math.sin(_beat.value * math.pi * 2 - i),
            child: const Icon(Icons.circle, size: 12),
          ),
      ],
    ),
  );
}
