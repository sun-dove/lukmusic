import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:palette_generator/palette_generator.dart';

import '../ui/video_theme.dart';

class IkArtworkBackdrop extends StatefulWidget {
  const IkArtworkBackdrop.palette({
    super.key,
    required this.cover,
    required this.identity,
    required this.child,
    this.enabled = true,
  });

  final ImageProvider? cover;
  final String identity;
  final Widget child;
  final bool enabled;

  static bool isActive(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_ArtworkScope>()?.active ??
      false;

  /// Returns a readable accent derived from the current song artwork.
  ///
  /// The value is null until the artwork palette is ready, so callers keep
  /// their existing theme color while the cover is loading.
  static Color? accentColor(BuildContext context) {
    final scope = context.dependOnInheritedWidgetOfExactType<_ArtworkScope>();
    final dominant = scope?.dominant;
    if (dominant == null) return null;
    return ColorScheme.fromSeed(
      seedColor: dominant,
      brightness: Theme.of(context).brightness,
    ).primary;
  }

  /// Returns the raw dominant artwork color for artwork-specific tinting.
  static Color? dominantColor(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_ArtworkScope>()?.dominant;

  @override
  State<IkArtworkBackdrop> createState() => _IkArtworkBackdropState();
}

typedef _ArtworkColors = ({Color dominant, Color muted});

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
      widget.enabled &&
      !_customBackground &&
      !MediaQuery.highContrastOf(context);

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
        result = (
          dominant: dominant,
          muted: palette.mutedColor?.color ?? dominant,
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
    final highContrast = MediaQuery.highContrastOf(context);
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
      dominant: colors?.dominant,
      muted: colors?.muted,
      child: AnimatedContainer(
        duration: gradient == null || MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : const Duration(milliseconds: 450),
        curve: Curves.easeOutCubic,
        decoration: BoxDecoration(
          color: enabled && highContrast ? surface : null,
          gradient: gradient,
        ),
        child: widget.child,
      ),
    );
  }
}

class _ArtworkScope extends InheritedWidget {
  const _ArtworkScope({
    required this.active,
    required this.dominant,
    required this.muted,
    required super.child,
  });

  final bool active;
  final Color? dominant, muted;

  @override
  bool updateShouldNotify(_ArtworkScope oldWidget) =>
      active != oldWidget.active ||
      dominant != oldWidget.dominant ||
      muted != oldWidget.muted;
}
