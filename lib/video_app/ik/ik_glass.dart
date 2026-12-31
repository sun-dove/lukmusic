import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/physics.dart' show SpringSimulation;
import 'package:flutter/services.dart';

import '../../core/motion/app_motion.dart';
import '../../models/platform_type.dart';
import 'ik_theme.dart';

export '../../core/motion/app_motion.dart' show AppMotion;
export 'ik_theme.dart' show IkGlassTheme;

bool ikReduceEffects(BuildContext context) =>
    MediaQuery.disableAnimationsOf(context) ||
    MediaQuery.highContrastOf(context);

const ikFigures = TextStyle(fontFeatures: [FontFeature.tabularFigures()]);

class IkSpringCurve extends Curve {
  const IkSpringCurve(this.spring);
  final SpringDescription spring;

  @override
  double transformInternal(double t) =>
      SpringSimulation(spring, 0, 1, 0).x(t * .5);
}

class IkGlassSurface extends StatelessWidget {
  const IkGlassSurface({
    super.key,
    required this.child,
    this.radius = 20,
    this.capsule = false,
    this.blur = true,
    this.lowEndFallback = false,
    this.shadow = false,
    this.color,
    this.noise = true,
    this.padding = EdgeInsets.zero,
    this.borderColor,
  });
  final Widget child;
  final double radius;
  final bool capsule, blur, lowEndFallback, shadow, noise;
  final Color? color, borderColor;
  final EdgeInsetsGeometry padding;

  static final powerSaving = ValueNotifier(false);

  // Preserve luminance while amplifying chroma behind the glass only.
  ui.ImageFilter _filter(double sigma, double saturation) {
    final r = .2126 * (1 - saturation);
    final g = .7152 * (1 - saturation);
    final b = .0722 * (1 - saturation);
    return ui.ImageFilter.compose(
      outer: ColorFilter.matrix([
        r + saturation,
        g,
        b,
        0,
        0,
        r,
        g + saturation,
        b,
        0,
        0,
        r,
        g,
        b + saturation,
        0,
        0,
        0,
        0,
        0,
        1,
        0,
      ]),
      inner: ui.ImageFilter.blur(sigmaX: sigma, sigmaY: sigma),
    );
  }

  @override
  Widget build(BuildContext context) {
    final glass = IkGlassTheme.of(context);
    final reduce = ikReduceEffects(context);
    final wallpaper = IkGlassTheme.wallpaper(Theme.of(context));
    final shape = BorderRadius.circular(radius);
    final base =
        color ??
        (capsule
            ? glass.capsuleGlass
            : blur
            ? glass.thickGlass
            : glass.cardSurface.withValues(alpha: .82));
    final fill = reduce
        ? Color.alphaBlend(base, glass.cardSurface)
        : wallpaper
        ? base.withValues(alpha: base.a * .78)
        : base;
    Widget content = CustomPaint(
      foregroundPainter: _GlassEdges(
        glass,
        radius,
        noise && !reduce ? glass.noiseAlpha : 0,
        borderColor,
      ),
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              reduce
                  ? fill
                  : Color.alphaBlend(
                      Colors.white.withValues(alpha: glass.dark ? .045 : .08),
                      fill,
                    ),
              fill,
            ],
          ),
        ),
        child: Material(
          type: MaterialType.transparency,
          child: Padding(padding: padding, child: child),
        ),
      ),
    );
    if (blur && !reduce) {
      content = ValueListenableBuilder<bool>(
        valueListenable: powerSaving,
        child: content,
        builder: (_, saving, child) {
          final low = saving || lowEndFallback;
          final sigma = capsule ? (low ? 16.0 : 40.0) : (low ? 14.0 : 32.0);
          return BackdropFilter(
            filter: _filter(
              sigma,
              capsule
                  ? 1.9
                  : glass.dark
                  ? 1.8
                  : 1.85,
            ),
            child: child,
          );
        },
      );
    }
    return RepaintBoundary(
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: shape,
          boxShadow: shadow && !reduce
              ? [
                  glass.shadowAmbient,
                  const BoxShadow(
                    color: Color(0x29000000),
                    blurRadius: 7,
                    offset: Offset(0, 2),
                  ),
                ]
              : null,
        ),
        child: ClipRRect(borderRadius: shape, child: content),
      ),
    );
  }
}

class _GlassEdges extends CustomPainter {
  _GlassEdges(this.glass, this.radius, this.noise, this.border);
  final IkGlassTheme glass;
  final double radius, noise;
  final Color? border;
  static final _grain = () {
    final random = math.Random(26);
    return List<Offset>.generate(
      320,
      (_) => Offset(random.nextDouble() * 64, random.nextDouble() * 64),
    );
  }();

  @override
  void paint(Canvas canvas, Size size) {
    if (size.shortestSide < 2) return;
    final rect = Offset.zero & size;
    final outline = RRect.fromRectAndRadius(
      rect,
      Radius.circular(radius),
    ).scaleRadii();
    final edge = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = .5;
    edge.shader = LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      colors: [
        glass.specularTop,
        border ?? glass.specularEdge.withValues(alpha: .16),
        border ?? glass.specularEdge.withValues(alpha: .05),
        border ??
            (glass.dark ? const Color(0x12ffffff) : const Color(0x170f172a)),
      ],
      stops: const [0, .16, .88, 1],
    ).createShader(rect);
    canvas.drawRRect(outline.deflate(.25), edge);
    canvas.save();
    canvas.clipRect(Rect.fromLTWH(0, 0, size.width, 1));
    canvas.drawRRect(
      outline.deflate(.5),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1
        ..color = glass.specularTop,
    );
    canvas.restore();
    if (noise == 0) return;
    final grain = Paint()
      ..color = Colors.white.withValues(alpha: noise)
      ..strokeWidth = 1;
    for (double y = 0; y < size.height; y += 64) {
      canvas.save();
      canvas.translate(0, y);
      for (double x = 0; x < size.width; x += 64) {
        canvas.drawPoints(ui.PointMode.points, _grain, grain);
        canvas.translate(64, 0);
      }
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(_GlassEdges old) =>
      old.glass != glass ||
      old.radius != radius ||
      old.border != border ||
      old.noise != noise;
}

class IkGlassCapsule extends IkGlassSurface {
  const IkGlassCapsule({
    super.key,
    required super.child,
    super.color,
    super.padding,
    super.blur,
    super.shadow,
    super.lowEndFallback,
    super.borderColor,
    super.noise,
  }) : super(radius: 999, capsule: true);
}

class IkPress extends StatefulWidget {
  const IkPress({super.key, required this.child, this.card = false});
  final Widget child;
  final bool card;
  @override
  State<IkPress> createState() => _IkPressState();
}

class _IkPressState extends State<IkPress> {
  bool pressed = false;
  void _set(bool value) {
    if (value != pressed) setState(() => pressed = value);
  }

  @override
  Widget build(BuildContext context) {
    final reduce = ikReduceEffects(context);
    return Listener(
      onPointerDown: (_) => _set(true),
      onPointerUp: (_) => _set(false),
      onPointerCancel: (_) => _set(false),
      child: AnimatedScale(
        duration: reduce ? Duration.zero : AppMotion.pressScale,
        curve: Curves.easeOutCubic,
        scale: pressed && !reduce
            ? (widget.card
                  ? AppMotion.cardPressScale
                  : AppMotion.buttonPressScale)
            : 1,
        child: ColorFiltered(
          colorFilter: ColorFilter.mode(
            pressed && !reduce ? const Color(0x0f000000) : Colors.transparent,
            BlendMode.srcATop,
          ),
          child: widget.child,
        ),
      ),
    );
  }
}

class IkSpecularButton extends StatelessWidget {
  const IkSpecularButton({
    super.key,
    this.buttonKey,
    required this.onPressed,
    required this.child,
    this.tooltip,
    this.primary = false,
  });
  final Key? buttonKey;
  final VoidCallback? onPressed;
  final Widget child;
  final String? tooltip;
  final bool primary;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final color = primary
        ? scheme.primary
        : scheme.onSurface.withValues(alpha: .08);
    final button = IkPress(
      child: IconButton(
        key: buttonKey,
        onPressed: onPressed,
        style: IconButton.styleFrom(
          padding: EdgeInsets.zero,
          minimumSize: const Size(48, 48),
          shape: const StadiumBorder(),
          foregroundColor: primary ? scheme.onPrimary : scheme.onSurfaceVariant,
        ),
        icon: IkGlassCapsule(
          blur: false,
          noise: false,
          color: color,
          child: ConstrainedBox(
            constraints: BoxConstraints(
              minWidth: primary ? 48 : 40,
              minHeight: primary ? 46 : 40,
            ),
            child: Center(widthFactor: 1, heightFactor: 1, child: child),
          ),
        ),
      ),
    );
    return tooltip == null ? button : Tooltip(message: tooltip!, child: button);
  }
}

class IkGlassSegments extends StatelessWidget {
  const IkGlassSegments({
    super.key,
    required this.index,
    required this.children,
    required this.onChanged,
    this.height = 38,
    this.tint,
    this.itemKey,
    this.floating = false,
    this.bottomHitExtension = 0,
  });
  final int index;
  final List<Widget> children;
  final ValueChanged<int> onChanged;
  final double height;
  final Color? tint;
  final Key Function(int)? itemKey;
  final bool floating;
  final double bottomHitExtension;

  @override
  Widget build(BuildContext context) {
    final reduce = ikReduceEffects(context);
    final scheme = Theme.of(context).colorScheme;
    final accent = tint ?? scheme.primary;
    final duration = reduce ? Duration.zero : const Duration(milliseconds: 460);
    // Keep the visible capsule inset while extending the navigation targets
    // down to the device's safe edge.
    return SizedBox(
      height: height + bottomHitExtension,
      child: LayoutBuilder(
        builder: (context, space) {
          final width = (space.maxWidth - 6) / children.length;
          return Stack(
            fit: StackFit.expand,
            children: [
              Positioned(
                left: 0,
                right: 0,
                top: 0,
                height: height,
                child: IkGlassCapsule(
                  blur: floating,
                  shadow: floating,
                  padding: const EdgeInsets.all(3),
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      AnimatedPositioned(
                        duration: duration,
                        curve: const IkSpringCurve(AppMotion.pillSlideSpring),
                        left: width * index,
                        top: 0,
                        bottom: 0,
                        width: width,
                        child: AnimatedContainer(
                          duration: duration,
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(999),
                            color: Color.alphaBlend(
                              accent.withValues(alpha: .14),
                              IkGlassTheme.of(context).groupSurface,
                            ),
                            border: Border.all(
                              width: .5,
                              color: IkGlassTheme.of(context).specularTop,
                            ),
                            boxShadow: const [
                              BoxShadow(
                                blurRadius: 8,
                                offset: Offset(0, 2),
                                color: Color(0x2e000000),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 3),
                child: Material(
                  type: MaterialType.transparency,
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (var i = 0; i < children.length; i++)
                        Expanded(
                          child: Semantics(
                            selected: i == index,
                            button: true,
                            child: InkWell(
                              key: itemKey?.call(i),
                              borderRadius: BorderRadius.circular(999),
                              onTap: () {
                                if (!reduce) HapticFeedback.selectionClick();
                                onChanged(i);
                              },
                              child: Padding(
                                padding: EdgeInsets.only(
                                  bottom: bottomHitExtension,
                                ),
                                child: Center(
                                  child: TweenAnimationBuilder<double>(
                                    key: ValueKey(i == index),
                                    duration: duration,
                                    tween: Tween(begin: 0, end: 1),
                                    builder: (_, v, child) => Transform.scale(
                                      scale: i == index
                                          ? 1 + .06 * math.sin(v * math.pi)
                                          : 1,
                                      child: child,
                                    ),
                                    child: IconTheme.merge(
                                      data: IconThemeData(
                                        color: i == index
                                            ? accent
                                            : scheme.onSurfaceVariant,
                                      ),
                                      child: DefaultTextStyle.merge(
                                        style: TextStyle(
                                          fontSize: 13,
                                          fontWeight: FontWeight.w600,
                                          color: i == index
                                              ? accent
                                              : scheme.onSurface,
                                        ),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        child: children[i],
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class IkBreathingCover extends StatelessWidget {
  const IkBreathingCover({
    super.key,
    required this.playing,
    required this.color,
    required this.child,
  });
  final bool playing;
  final Color color;
  final Widget child;
  @override
  Widget build(BuildContext context) {
    final reduce = ikReduceEffects(context);
    return TweenAnimationBuilder<double>(
      tween: Tween(end: playing || reduce ? 1.0 : AppMotion.coverPausedScale),
      curve: const IkSpringCurve(AppMotion.coverBreathSpring),
      duration: reduce ? Duration.zero : const Duration(milliseconds: 500),
      child: child,
      builder: (_, scale, child) => Transform.scale(
        scale: scale,
        child: DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(22),
            boxShadow: reduce
                ? null
                : [
                    BoxShadow(
                      color: color.withValues(
                        alpha: .42 * ((scale - .86) / .14).clamp(0, 1),
                      ),
                      blurRadius: 56,
                      offset: const Offset(0, 22),
                    ),
                  ],
          ),
          child: child,
        ),
      ),
    );
  }
}

class IkMenuBackdrop extends StatelessWidget {
  const IkMenuBackdrop({super.key, required this.child});
  final Widget child;
  static final open = ValueNotifier(false);
  @override
  Widget build(BuildContext context) {
    if (ikReduceEffects(context)) return child;
    return ValueListenableBuilder<bool>(
      valueListenable: open,
      child: child,
      builder: (_, visible, content) => TweenAnimationBuilder<double>(
        duration: AppMotion.tabIndicator,
        tween: Tween(end: visible ? 1.0 : 0.0),
        child: content,
        builder: (_, t, child) {
          final blur = t * AppMotion.contextMenuRecessBlur;
          return AnimatedScale(
            scale: visible ? AppMotion.contextMenuRecessScale : 1,
            duration: AppMotion.tabIndicator,
            child: ImageFiltered(
              enabled: t > 0,
              imageFilter: ui.ImageFilter.blur(sigmaX: blur, sigmaY: blur),
              child: child!,
            ),
          );
        },
      ),
    );
  }
}

class IkQualityBadge extends StatelessWidget {
  const IkQualityBadge({super.key, this.format, this.bitrate, this.source});
  final String? format, source;
  final int? bitrate;

  @override
  Widget build(BuildContext context) {
    final codec = format?.toUpperCase();
    final (text, color) = switch ((bitrate ?? 0, codec)) {
      (> 1500000, _) || (_, 'HI-RES') => ('Hi-Res', const Color(0xfff59e0b)),
      (_, 'FLAC' || 'ALAC' || 'APE' || 'WAV') => (
        'Lossless',
        const Color(0xff10b981),
      ),
      (>= 320000, _) => ('SQ', const Color(0xff10b981)),
      _ when source?.toUpperCase().contains('LX') == true => (
        'LX',
        const Color(0xffbf5af2),
      ),
      _ => (codec, const Color(0xff94a3b8)),
    };
    if (text == null || text.isEmpty) return const SizedBox.shrink();
    return IkGlassCapsule(
      blur: false,
      noise: false,
      borderColor: color,
      color: color.withValues(alpha: .12),
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      child: Text(
        text,
        maxLines: 1,
        style: ikFigures.copyWith(
          fontSize: 10.5,
          fontWeight: FontWeight.w700,
          color: IkGlassTheme.of(context).dark
              ? color
              : Color.alphaBlend(Colors.black38, color),
        ),
      ),
    );
  }
}

Color ikPlatformTint(PlatformType platform) => switch (platform) {
  PlatformType.qq => const Color(0xff31c27c),
  PlatformType.netease => const Color(0xffe60026),
  PlatformType.kugou => const Color(0xff0091ff),
  _ => const Color(0xffbf5af2),
};

class IkArtworkCard extends StatefulWidget {
  const IkArtworkCard({super.key, required this.child, this.compact = false});
  final Widget child;
  final bool compact;
  @override
  State<IkArtworkCard> createState() => _IkArtworkCardState();
}

class _IkArtworkCardState extends State<IkArtworkCard> {
  bool _hover = false;
  @override
  Widget build(BuildContext context) {
    final reduce = ikReduceEffects(context);
    final duration = reduce ? Duration.zero : AppMotion.tabIndicator;
    const curve = Cubic(.22, 1, .36, 1);
    final desktop = switch (Theme.of(context).platform) {
      TargetPlatform.windows ||
      TargetPlatform.macOS ||
      TargetPlatform.linux => true,
      _ => false,
    };
    final show = !desktop || _hover;
    return MouseRegion(
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: IkPress(
        card: true,
        child: AnimatedContainer(
          duration: duration,
          curve: curve,
          transform: Matrix4.translationValues(
            0,
            _hover && !reduce ? AppMotion.desktopHoverLift : 0,
            0,
          ),
          child: AnimatedScale(
            scale: _hover && !reduce ? 1.015 : 1,
            duration: duration,
            curve: curve,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(16),
              child: Stack(
                children: [
                  widget.child,
                  Positioned.fill(
                    child: IgnorePointer(
                      child: AnimatedContainer(
                        duration: duration,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(
                            color: Colors.white.withValues(
                              alpha: _hover ? .52 : .14,
                            ),
                            width: .8,
                          ),
                        ),
                      ),
                    ),
                  ),
                  Positioned(
                    right: widget.compact ? 2 : 10,
                    bottom: widget.compact ? 2 : 10,
                    child: AnimatedSlide(
                      duration: duration,
                      curve: curve,
                      offset: show ? Offset.zero : const Offset(0, .5),
                      child: AnimatedOpacity(
                        duration: duration,
                        opacity: show ? 1 : 0,
                        child: IkGlassCapsule(
                          blur: false,
                          noise: false,
                          color: Colors.black45,
                          padding: EdgeInsets.all(widget.compact ? 2 : 6),
                          child: Icon(
                            Icons.play_arrow_rounded,
                            color: Colors.white,
                            size: widget.compact ? 14 : 22,
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class IkSearchCapsule extends StatefulWidget {
  const IkSearchCapsule({
    super.key,
    this.fieldKey,
    required this.controller,
    required this.onSubmitted,
    required this.hint,
    this.focusNode,
    this.shortcut,
  });
  final Key? fieldKey;
  final TextEditingController controller;
  final ValueChanged<String> onSubmitted;
  final String hint;
  final FocusNode? focusNode;
  final String? shortcut;
  @override
  State<IkSearchCapsule> createState() => _IkSearchCapsuleState();
}

class _IkSearchCapsuleState extends State<IkSearchCapsule> {
  bool _focused = false;
  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final duration = ikReduceEffects(context)
        ? Duration.zero
        : AppMotion.tabIndicator;
    return Focus(
      onFocusChange: (v) => setState(() => _focused = v),
      child: AnimatedContainer(
        duration: duration,
        height: 44,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(999),
          boxShadow: [
            if (_focused)
              BoxShadow(
                blurRadius: 12,
                color: colors.primary.withValues(alpha: .18),
              ),
          ],
        ),
        child: IkGlassCapsule(
          borderColor: _focused ? colors.primary : null,
          child: TextField(
            key: widget.fieldKey,
            focusNode: widget.focusNode,
            controller: widget.controller,
            textInputAction: TextInputAction.search,
            onSubmitted: widget.onSubmitted,
            textAlignVertical: TextAlignVertical.center,
            decoration: InputDecoration(
              isDense: true,
              filled: false,
              hintText: widget.hint,
              contentPadding: EdgeInsets.zero,
              border: InputBorder.none,
              enabledBorder: InputBorder.none,
              focusedBorder: InputBorder.none,
              prefixIcon: AnimatedScale(
                duration: duration,
                scale: _focused ? 1.1 : 1,
                child: const Icon(Icons.search_rounded),
              ),
              suffixIcon: ValueListenableBuilder(
                valueListenable: widget.controller,
                builder: (_, value, _) => AnimatedSwitcher(
                  duration: duration,
                  switchInCurve: const IkSpringCurve(AppMotion.menuPopSpring),
                  transitionBuilder: (child, animation) => ScaleTransition(
                    scale: animation,
                    child: FadeTransition(opacity: animation, child: child),
                  ),
                  child: value.text.isNotEmpty
                      ? IconButton(
                          key: const ValueKey('clear'),
                          tooltip: MaterialLocalizations.of(context)
                              .deleteButtonTooltip,
                          onPressed: () {
                            widget.controller.clear();
                            widget.onSubmitted('');
                          },
                          icon: const Icon(Icons.cancel_rounded, size: 19),
                        )
                      : widget.shortcut == null
                      ? const SizedBox.shrink()
                      : Padding(
                          padding: const EdgeInsets.only(right: 14),
                          child: Text(
                            widget.shortcut!,
                            style: Theme.of(context).textTheme.labelSmall,
                          ),
                        ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

Future<void> showIkGlassDrawer(
  BuildContext context, {
  required Widget child,
  required String label,
}) => showGeneralDialog<void>(
  context: context,
  useRootNavigator: true,
  barrierDismissible: true,
  barrierLabel: label,
  barrierColor: Colors.black.withValues(alpha: .1),
  transitionDuration: ikReduceEffects(context)
      ? Duration.zero
      : const Duration(milliseconds: 460),
  transitionBuilder: (_, animation, _, child) => FadeTransition(
    opacity: animation,
    child: SlideTransition(
      position: Tween(begin: const Offset(1, 0), end: Offset.zero)
          .chain(
            CurveTween(curve: const IkSpringCurve(AppMotion.pillSlideSpring)),
          )
          .animate(animation),
      child: child,
    ),
  ),
  pageBuilder: (context, _, _) => SafeArea(
    child: Padding(
      padding: EdgeInsets.fromLTRB(
        12,
        12,
        12,
        MediaQuery.sizeOf(context).height > 360 ? 102 : 12,
      ),
      child: Align(
        alignment: Alignment.centerRight,
        child: SizedBox(
          width: 420,
          height: double.infinity,
          child: IkGlassSurface(
            radius: 22,
            shadow: true,
            child: DecoratedBox(
              decoration: BoxDecoration(
                border: Border(
                  left: BorderSide(
                    width: 1,
                    color: IkGlassTheme.of(context).specularTop,
                  ),
                ),
              ),
              child: child,
            ),
          ),
        ),
      ),
    ),
  ),
);
