import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:palette_generator/palette_generator.dart';

import '../ui/video_theme.dart';
import 'ik_glass.dart';

class IkArtworkBackdrop extends StatefulWidget {
  const IkArtworkBackdrop.palette({
    super.key,
    required this.cover,
    required this.identity,
    required this.child,
    this.enabled = true,
    this.mesh = false,
    this.playing = false,
  });

  final ImageProvider? cover;
  final String identity;
  final Widget child;
  final bool enabled, mesh, playing;

  static bool isActive(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_ArtworkScope>()?.active ??
      false;

  static Color? accentColor(BuildContext context) =>
      accentScheme(context)?.primary;

  static Color? dominantColor(BuildContext context) => context
      .dependOnInheritedWidgetOfExactType<_ArtworkScope>()
      ?.colors
      ?.dominant;

  static ColorScheme? accentScheme(BuildContext context) {
    final colors = context
        .dependOnInheritedWidgetOfExactType<_ArtworkScope>()
        ?.colors;
    if (colors == null) return null;
    return Theme.of(context).brightness == Brightness.dark
        ? colors.dark
        : colors.light;
  }

  @override
  State<IkArtworkBackdrop> createState() => _IkArtworkBackdropState();
}

class _ArtworkColors {
  _ArtworkColors(this.dominant, this.muted);

  final Color dominant, muted;
  // 同一张封面只在用到对应明暗模式时取色一次。
  late final light = ColorScheme.fromSeed(seedColor: dominant);
  late final dark = ColorScheme.fromSeed(
    seedColor: dominant,
    brightness: Brightness.dark,
  );
}

class _IkArtworkBackdropState extends State<IkArtworkBackdrop> {
  static final _cache = <String, _ArtworkColors>{};
  _ArtworkColors? _colors;
  ImageStream? _stream;
  ImageStreamListener? _listener;
  Timer? _timeout;
  var _generation = 0;
  bool? _canExtract;

  bool get _customBackground {
    final theme = Theme.of(context);
    return (theme.extension<WindowsAppearanceTheme>()?.hasBackground ??
            false) ||
        (theme.extension<IkThemeColors>()?.hasBackground ?? false);
  }

  bool get _eligible =>
      widget.enabled && !_customBackground && !ikReduceEffects(context);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_canExtract != _eligible) _load();
  }

  @override
  void didUpdateWidget(IkArtworkBackdrop oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.cover != widget.cover ||
        oldWidget.identity != widget.identity ||
        oldWidget.enabled != widget.enabled) {
      _load(
        invalidate:
            oldWidget.identity == widget.identity &&
            oldWidget.cover != widget.cover,
      );
    }
  }

  void _stopListening() {
    _timeout?.cancel();
    _timeout = null;
    final stream = _stream;
    final listener = _listener;
    _stream = null;
    _listener = null;
    if (stream != null && listener != null) stream.removeListener(listener);
  }

  void _load({bool invalidate = false}) {
    final generation = ++_generation;
    _stopListening();
    _colors = null;
    _canExtract = _eligible;
    final identity = widget.identity;
    if (invalidate) _cache.remove(identity);
    if (!_canExtract! || widget.cover == null) return;
    final cached = _cache.remove(identity);
    if (cached != null) {
      _cache[identity] = cached;
      _colors = cached;
      return;
    }
    try {
      final stream = widget.cover!.resolve(
        createLocalImageConfiguration(context),
      );
      final listener = ImageStreamListener(
        (info, _) {
          if (!mounted || generation != _generation) {
            info.dispose();
            return;
          }
          _stopListening();
          unawaited(_extract(info, generation, identity));
        },
        onError: (Object error, StackTrace? stack) {
          if (generation == _generation) _stopListening();
        },
        reportErrors: false,
      );
      _stream = stream;
      _listener = listener;
      _timeout = Timer(const Duration(seconds: 3), () {
        if (generation != _generation) return;
        _generation++;
        _stopListening();
      });
      stream.addListener(listener);
    } on Object {
      _stopListening();
    }
  }

  Future<void> _extract(ImageInfo info, int generation, String identity) async {
    ui.Picture? picture;
    ui.Image? scaled;
    _ArtworkColors? result;
    try {
      final source = info.image;
      final ratio = math.min(1.0, 64 / math.max(source.width, source.height));
      final width = math.max(1, (source.width * ratio).round());
      final height = math.max(1, (source.height * ratio).round());
      final recorder = ui.PictureRecorder();
      Canvas(recorder).drawImageRect(
        source,
        Rect.fromLTWH(0, 0, source.width.toDouble(), source.height.toDouble()),
        Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()),
        Paint()..filterQuality = FilterQuality.low,
      );
      picture = recorder.endRecording();
      scaled = await picture.toImage(width, height);
      if (!mounted || generation != _generation) return;
      final palette = await PaletteGenerator.fromImage(
        scaled,
        maximumColorCount: 16,
        filters: const <PaletteFilter>[],
      );
      final dominant = palette.dominantColor?.color;
      if (dominant != null) {
        result = _ArtworkColors(
          dominant,
          palette.mutedColor?.color ?? dominant,
        );
      }
    } on Object {
      result = null;
    } finally {
      scaled?.dispose();
      picture?.dispose();
      info.dispose();
    }
    if (!mounted || generation != _generation) return;
    if (result != null && identity.isNotEmpty) {
      _cache.remove(identity);
      _cache[identity] = result;
      while (_cache.length > 32) {
        _cache.remove(_cache.keys.first);
      }
    }
    setState(() => _colors = result);
  }

  @override
  void dispose() {
    _generation++;
    _stopListening();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final highContrast = ikReduceEffects(context);
    final enabled = widget.enabled && !_customBackground;
    final colors = enabled && !highContrast ? _colors : null;
    final surface = theme.colorScheme.surface;
    final dark = theme.brightness == Brightness.dark;
    final gradient = colors == null
        ? null
        : LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              Color.alphaBlend(
                colors.dominant.withValues(alpha: dark ? .14 : .09),
                surface,
              ),
              Color.alphaBlend(
                colors.muted.withValues(alpha: dark ? .06 : .025),
                surface,
              ),
            ],
          );
    return _ArtworkScope(
      active: gradient != null,
      colors: colors,
      child: AnimatedContainer(
        duration: gradient == null || MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : const Duration(milliseconds: 450),
        curve: Curves.easeOutCubic,
        decoration: BoxDecoration(
          color: enabled && highContrast ? surface : null,
          gradient: gradient,
        ),
        child: widget.mesh && enabled && !highContrast
            ? Stack(
                fit: StackFit.expand,
                children: [
                  IkAmbientMeshBackdrop(
                    dominant: colors?.dominant ?? theme.colorScheme.primary,
                    muted: colors?.muted ?? theme.colorScheme.secondary,
                    playing: widget.playing,
                  ),
                  widget.child,
                ],
              )
            : widget.child,
      ),
    );
  }
}

class _ArtworkScope extends InheritedWidget {
  const _ArtworkScope({
    required this.active,
    required this.colors,
    required super.child,
  });

  final bool active;
  final _ArtworkColors? colors;

  @override
  bool updateShouldNotify(_ArtworkScope oldWidget) =>
      active != oldWidget.active || colors != oldWidget.colors;
}

class IkAmbientMeshBackdrop extends StatefulWidget {
  const IkAmbientMeshBackdrop({
    super.key,
    required this.dominant,
    required this.muted,
    required this.playing,
  });
  final Color dominant, muted;
  final bool playing;
  @override
  State<IkAmbientMeshBackdrop> createState() => _IkAmbientMeshBackdropState();
}

class _IkAmbientMeshBackdropState extends State<IkAmbientMeshBackdrop>
    with SingleTickerProviderStateMixin {
  late final _phase = AnimationController.unbounded(vsync: this);
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(IkAmbientMeshBackdrop oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.playing != oldWidget.playing) _sync();
  }

  void _sync() {
    if (ikReduceEffects(context) || IkGlassTheme.wallpaper(Theme.of(context))) {
      _phase.stop();
    } else if (widget.playing) {
      _phase.repeat(min: 0, max: 1, period: const Duration(seconds: 28));
    } else if (_phase.isAnimating) {
      _phase.animateTo(
        _phase.value + .014,
        duration: const Duration(milliseconds: 800),
        curve: Curves.easeOutQuad,
      );
    }
  }

  @override
  void dispose() {
    _phase.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final glass = IkGlassTheme.of(context);
    if (IkGlassTheme.wallpaper(Theme.of(context))) {
      return const SizedBox.shrink();
    }
    if (ikReduceEffects(context)) return ColoredBox(color: glass.canvasBase);
    return RepaintBoundary(
      child: CustomPaint(
        painter: _MeshPainter(_phase, glass, widget.dominant, widget.muted),
      ),
    );
  }
}

class _MeshPainter extends CustomPainter {
  _MeshPainter(this.phase, this.glass, this.dominant, this.muted)
    : super(repaint: phase);
  final Animation<double> phase;
  final IkGlassTheme glass;
  final Color dominant, muted;
  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    canvas.drawRect(rect, Paint()..color = glass.canvasBase);
    final hsl = HSLColor.fromColor(dominant);
    final colors = [
      dominant,
      muted,
      hsl.withHue((hsl.hue + 32) % 360).toColor(),
      hsl.withHue((hsl.hue + 328) % 360).toColor(),
    ];
    final angle = phase.value * math.pi * 2;
    for (int i = 0; i < 4; i++) {
      final center = Offset(
        size.width * ((i.isEven ? .16 : .84) + .15 * math.sin(angle + i * 1.6)),
        size.height * ((i < 2 ? .2 : .8) + .12 * math.cos(2 * angle + i)),
      );
      final color = HSLColor.fromColor(colors[i])
          .withLightness(glass.dark ? .32 : .69)
          .toColor();
      canvas.drawRect(
        rect,
        Paint()
          ..shader = ui.Gradient.radial(center, size.width * (.57 + .055 * i), [
            color.withValues(alpha: .62),
            color.withValues(alpha: 0),
          ]),
      );
    }
    canvas.drawRect(
      rect,
      Paint()
        ..color = glass.dark
            ? const Color(0x5706060a)
            : const Color(0x85f8f9fc),
    );
  }

  @override
  bool shouldRepaint(_MeshPainter old) =>
      dominant != old.dominant || muted != old.muted || glass != old.glass;
}
