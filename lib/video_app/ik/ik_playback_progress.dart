import 'package:flutter/material.dart';

import 'package:flutter/services.dart';

import 'ik_glass.dart';
import 'ik_lyrics_frame.dart';
import 'ik_playback_clock.dart';

/// 仅进度控件订阅媒体时间。保留调用方的布局、悬停提示和定位行为。
class IkPlaybackProgress extends StatefulWidget {
  const IkPlaybackProgress({
    super.key,
    required this.clock,
    required this.songKey,
    required this.fallback,
    required this.duration,
    required this.builder,
    this.onSeek,
    this.sliderKey,
    this.semanticFormatter,
  });

  final IkPlaybackClockSource? clock;
  final String? songKey;
  final Duration fallback, duration;
  final Widget Function(Duration position, Slider slider) builder;
  final ValueChanged<Duration>? onSeek;
  final Key? sliderKey;
  final String Function(double)? semanticFormatter;

  @override
  State<IkPlaybackProgress> createState() => _IkPlaybackProgressState();
}

class _IkPlaybackProgressState extends State<IkPlaybackProgress> {
  IkPlaybackClockDisplay? _display;
  bool _visible = false;
  Duration? _selected;
  int? _mediaGeneration, _seekGeneration;
  bool _dragging = false;

  void _bind() {
    _display?.dispose();
    final source = widget.clock;
    _display = _visible && widget.songKey != null && source != null
        ? IkPlaybackClockDisplay(source)
        : null;
    _display?.addListener((_) => setState(() {}), fireImmediately: false);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final visible =
        TickerMode.valuesOf(context).enabled &&
        Visibility.of(context) &&
        (ModalRoute.isCurrentOf(context) ?? true);
    if (visible != _visible) {
      _visible = visible;
      _bind();
    }
  }

  @override
  void didUpdateWidget(IkPlaybackProgress oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.songKey != oldWidget.songKey ||
        widget.clock != oldWidget.clock) {
      _selected = null;
      _dragging = false;
      _bind();
    }
  }

  @override
  void dispose() {
    _display?.dispose();
    super.dispose();
  }

  void _seek(double value) {
    final target = Duration(milliseconds: value.round());
    final snapshot = widget.clock?.snapshot;
    setState(() {
      _selected = target;
      _mediaGeneration = snapshot?.mediaGeneration;
      _seekGeneration = snapshot?.seekGeneration;
    });
    widget.onSeek!(target);
  }

  @override
  Widget build(BuildContext context) {
    final display = _display?.sample;
    final snapshot = display?.snapshot;
    final current = snapshot != null && snapshot.songKey == widget.songKey;
    final pendingSelection =
        current &&
        snapshot.mediaGeneration == _mediaGeneration &&
        snapshot.seekGeneration == (_seekGeneration ?? -1) + 1 &&
        snapshot.pendingSeek;
    final useClock =
        current &&
        !snapshot.pendingSeek &&
        snapshot.status != IkPlaybackClockStatus.waitingMedia &&
        snapshot.status != IkPlaybackClockStatus.unavailable;
    final position = _selected != null && (_dragging || pendingSelection)
        ? _selected!
        : useClock
        ? snapshot.positionAt(display!.elapsed)
        : widget.fallback;
    final max = widget.duration.inMilliseconds.toDouble().clamp(
      1.0,
      double.infinity,
    );
    return widget.builder(
      position,
      Slider(
        key: widget.sliderKey,
        value: position.inMilliseconds.toDouble().clamp(0.0, max),
        max: max,
        semanticFormatterCallback: widget.semanticFormatter,
        onChangeStart: widget.onSeek == null
            ? null
            : (value) => setState(() {
                _dragging = true;
                _selected = Duration(milliseconds: value.round());
              }),
        onChanged: widget.onSeek == null ? null : _seek,
        onChangeEnd: widget.onSeek == null
            ? null
            : (_) => setState(() => _dragging = false),
      ),
    );
  }
}

/// The clock and provisional seek stay in IkPlaybackProgress. Only this
/// overlay needs pointer coordinates, including mouse hover without a seek.
class IkLiquidSeek extends StatefulWidget {
  const IkLiquidSeek({
    super.key,
    required this.slider,
    required this.position,
    required this.duration,
    this.desktop = false,
  });
  final Slider slider;
  final Duration position, duration;
  final bool desktop;
  @override
  State<IkLiquidSeek> createState() => _IkLiquidSeekState();
}

class _IkLiquidSeekState extends State<IkLiquidSeek> {
  double? _x;
  bool _dragging = false;
  String _stamp(Duration value) =>
      '${value.inMinutes}:${(value.inSeconds % 60).toString().padLeft(2, '0')}';

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final desktop = widget.desktop;
    final active = _x != null;
    final animation = ikReduceEffects(context)
        ? Duration.zero
        : AppMotion.progressExpand;
    Widget time(Duration value) => AnimatedScale(
      scale: active ? 1.08 : 1,
      duration: animation,
      child: Text(
        _stamp(value),
        style: ikFigures.copyWith(
          fontSize: desktop ? 11 : 12,
          color: active
              ? theme.colorScheme.onSurface
              : theme.colorScheme.onSurfaceVariant,
        ),
      ),
    );
    return Row(
      children: [
        time(widget.position),
        Expanded(
          child: LayoutBuilder(
            builder: (context, bounds) {
              final width = bounds.maxWidth;
              final ratio =
                  (((_x ?? 0) - 12) / (width - 24).clamp(1, double.infinity))
                      .clamp(0.0, 1.0);
              final target = widget.duration * ratio;
              return MouseRegion(
                onHover: desktop
                    ? (e) => setState(() => _x = e.localPosition.dx)
                    : null,
                onExit: (_) {
                  if (!_dragging) setState(() => _x = null);
                },
                child: Listener(
                  onPointerDown: (e) {
                    if (widget.slider.onChanged == null) return;
                    if (!desktop && !ikReduceEffects(context)) {
                      HapticFeedback.lightImpact();
                    }
                    setState(() {
                      _dragging = true;
                      _x = e.localPosition.dx;
                    });
                  },
                  onPointerMove: (e) {
                    if (_dragging) setState(() => _x = e.localPosition.dx);
                  },
                  onPointerUp: (_) => setState(() {
                    _dragging = false;
                    _x = null;
                  }),
                  onPointerCancel: (_) => setState(() {
                    _dragging = false;
                    _x = null;
                  }),
                  child: Stack(
                    clipBehavior: Clip.none,
                    alignment: Alignment.center,
                    children: [
                      SizedBox(
                        height: desktop ? 24 : 48,
                        child: TweenAnimationBuilder<double>(
                          duration: animation,
                          curve: Curves.easeOut,
                          tween: Tween(
                            end: active ? (desktop ? 7.0 : 8.0) : 4.0,
                          ),
                          child: widget.slider,
                          builder: (_, height, child) => SliderTheme(
                            data: theme.sliderTheme.copyWith(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                              ),
                              trackHeight: height,
                              activeTrackColor:
                                  theme.brightness == Brightness.dark
                                  ? Colors.white
                                  : theme.colorScheme.primary,
                              inactiveTrackColor: theme.colorScheme.onSurface
                                  .withValues(alpha: .22),
                              overlayShape: SliderComponentShape.noOverlay,
                              thumbShape: RoundSliderThumbShape(
                                enabledThumbRadius: height / 2,
                                elevation: 0,
                                pressedElevation: 0,
                              ),
                            ),
                            child: child!,
                          ),
                        ),
                      ),
                      if (active && width >= 60)
                        Positioned(
                          left: (_x! - 32).clamp(0.0, width - 60),
                          bottom: desktop ? 26 : 46,
                          child: IgnorePointer(
                            child: IkGlassCapsule(
                              shadow: true,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 6,
                              ),
                              child: Text(
                                _stamp(target),
                                style: ikFigures.copyWith(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                ),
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
        time(widget.duration),
      ],
    );
  }
}
