import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';

import '../../l10n/ik_player_alignment_strings.dart';
import '../../l10n/ik_lyrics_style_strings.dart';
import '../../l10n/ik_strings.dart';
import '../../l10n/video_strings.dart';
import '../../l10n/windows_music_strings.dart';
import '../../lyrics/lyrics_progress.dart';
import '../../lyrics/models/lyrics_line.dart';
import '../../models/platform_type.dart';
import '../../models/song.dart';
import '../ik/ik_player_lyrics_style.dart';
import '../ik/ik_estimated_word_preview.dart';
import '../ik/ik_lyrics_render_mode.dart';
import '../ik/ik_lyric_browse_list.dart';
import '../ik/ik_lyric_stage_style.dart';
import '../ik/ik_timed_lyric_text.dart';
import '../ik/ik_playback_clock.dart';
import '../ik/ik_playback_progress.dart';
import '../ik/ik_lyrics_style_panel.dart';
import '../ik/ik_glass.dart';
import '../ik/ik_artwork_backdrop.dart';
import '../ik/mobile/ik_mobile_playback.dart' show IkPlayerDisc;
import '../ui/catalog_pages.dart';
import '../ui/player_page.dart';
import '../ui/video_shell.dart';
import '../ui/video_theme.dart';
import 'windows_platform_icon.dart';

class WindowsSourceDetails {
  const WindowsSourceDetails({
    this.sourceName,
    this.format,
    this.bitrate,
    this.note,
  });
  final String? sourceName, format, note;
  final int? bitrate;
}

class WindowsPlayerPage extends StatefulWidget {
  const WindowsPlayerPage({
    super.key,
    required this.song,
    required this.position,
    required this.duration,
    required this.isPlaying,
    required this.onToggle,
    required this.onPrevious,
    required this.onNext,
    required this.onSeek,
    required this.onQueue,
    required this.onMode,
    this.isLoading = false,
    this.error,
    this.qualityLabel,
    this.isPreview = false,
    this.lyrics = const [],
    this.timedLyrics = true,
    this.lyricsLoading = false,
    this.lyricsError,
    this.onLyricsRetry,
    this.modeLabel = VideoStrings.sequential,
    this.onQuality,
    this.sourceStatus,
    this.sourceDetails,
    this.playbackBar,
    this.onDesktopLyrics,
    this.onFloatingLyricsSettings,
    this.onComments,
    this.desktopLyricsEnabled = false,
    this.alignToDesign = false,
    this.compactLayout = false,
    this.refinedLayout = false,
    this.lyricsPreferences,
    this.systemFonts = const [],
    this.applicationFontLabel,
    this.lyricsAutoResumeDelay,
    this.onArtist,
    this.onAlbum,
    this.stableLyrics = false,
    this.activeLyricsIndex,
    this.lyricsOffset = Duration.zero,
    this.playbackSpeed = 1,
    this.lyricsClock,
    this.lyricsClockSongKey,
    this.lyricsClockSessionKey,
    this.timingControl,
    this.estimatedWordPreview = false,
    this.renderMode,
    this.wordPreviewControl,
  });
  final Song song;
  final Duration position, duration;
  final bool isPlaying, isLoading, isPreview, lyricsLoading, timedLyrics;
  final String? error, qualityLabel, lyricsError;
  final List<LyricsLine> lyrics;
  final String modeLabel;
  final VoidCallback onToggle, onPrevious, onNext, onQueue, onMode;
  final ValueChanged<Duration> onSeek;
  final VoidCallback? onQuality, onLyricsRetry;
  final Widget? sourceStatus;
  final WindowsSourceDetails? sourceDetails;
  final Widget? playbackBar;
  final VoidCallback? onDesktopLyrics;
  final VoidCallback? onFloatingLyricsSettings;
  final VoidCallback? onComments;
  final bool desktopLyricsEnabled;
  final bool alignToDesign;

  /// 独立播放详情的紧凑排版；缺省保留既有页面布局。
  final bool compactLayout;
  final bool refinedLayout;
  final IkPlayerLyricsPreferences? lyricsPreferences;
  final List<String> systemFonts;
  final String? applicationFontLabel;

  /// 手动浏览结束后的恢复延时；缺省保持手动返回歌词的原行为。
  final Duration? lyricsAutoResumeDelay;
  final VoidCallback? onArtist, onAlbum;
  final bool stableLyrics;
  final int? activeLyricsIndex;
  final Duration lyricsOffset;
  final double playbackSpeed;
  final IkPlaybackClockSource? lyricsClock;
  final String? lyricsClockSongKey;
  final Object? lyricsClockSessionKey;
  final Widget? timingControl;
  final bool estimatedWordPreview;
  final IkLyricsRenderMode? renderMode;
  final Widget? wordPreviewControl;
  @override
  State<WindowsPlayerPage> createState() => _WindowsPlayerPageState();
}

class _WindowsPlayerPageState extends State<WindowsPlayerPage> {
  final _scroll = IkLyricScrollController();
  final _informationScroll = ScrollController();
  final _lyricsStyleScroll = ScrollController();
  final _lyricsStyleMenu = MenuController();
  final _lyricsStyleButtonFocus = FocusNode();
  final _lyricsFocus = FocusNode();
  List<GlobalKey> _lineKeys = [];
  int _stage = 0;
  bool _following = true;
  bool _showTranslation = true;
  bool _sourceExpanded = false;
  bool _lyricsStyleBusy = false;
  String? _lyricsStyleIssue;
  double _lyricsFontSize = 22;
  Size _lastSize = Size.zero;
  Size? _compactPageSize;
  double _lastFontSize = 0;
  int _revision = 0;
  Timer? _autoResumeTimer;
  final Set<int> _lyricsPointers = {};
  bool _manualScrollActive = false;
  bool _lyricsVisible = true;
  bool _positionedPreviewLyrics = false;
  bool _settleLyricsOnNextFollow = false;
  bool get _previewLyrics => widget.refinedLayout;
  String? get _lyricsFontFamily {
    final family = widget.lyricsPreferences?.value.fontFamily;
    if (_previewLyrics &&
        widget.applicationFontLabel != null &&
        !widget.systemFonts.contains(family)) {
      return null;
    }
    return family;
  }

  bool get _canAutoResume =>
      widget.lyricsAutoResumeDelay != null &&
      widget.timedLyrics &&
      widget.lyrics.isNotEmpty &&
      !widget.lyricsLoading &&
      !widget.isLoading &&
      widget.duration > Duration.zero;
  int get _active => _activeFor(widget);

  int _activeFor(WindowsPlayerPage page) {
    final sample = page.activeLyricsIndex;
    final preview = page.refinedLayout;
    if (sample != null &&
        (!preview || sample >= 0 || page.isLoading || page.lyricsLoading)) {
      return sample;
    }
    if (!page.timedLyrics) return -1;
    final position = preview
        ? applyLyricsOffset(page.position, page.lyricsOffset)
        : page.position;
    return page.lyrics.lastIndexWhere((line) => line.timestamp <= position);
  }

  @override
  void initState() {
    super.initState();
    if (widget.refinedLayout) {
      _lyricsFontSize = widget.lyricsPreferences?.value.fontSize ?? 32;
      widget.lyricsPreferences?.addListener(_lyricsStyleChanged);
    }
    _resetKeys();
  }

  void _lyricsStyleChanged() {
    if (!mounted || !widget.refinedLayout) return;
    setState(() {
      _lyricsFontSize = widget.lyricsPreferences?.value.fontSize ?? 32;
    });
    if (!_following) _scheduleAutoResume();
    _follow();
  }

  void _lyricsStyleMenuChanged() {
    if (mounted) setState(() {});
  }

  Future<void> _saveLyricsStyle(IkPlayerLyricsStyle value) async {
    final preferences = widget.lyricsPreferences;
    if (preferences == null || _lyricsStyleBusy) return;
    setState(() {
      _lyricsStyleBusy = true;
      _lyricsStyleIssue = null;
    });
    try {
      await preferences.save(value);
    } catch (_) {
      if (mounted) {
        setState(() => _lyricsStyleIssue = IkLyricsStyleStrings.saveFailed);
      }
    } finally {
      if (mounted) setState(() => _lyricsStyleBusy = false);
    }
  }

  Future<void> _resetLyricsStyle() async {
    final preferences = widget.lyricsPreferences;
    if (preferences == null || _lyricsStyleBusy) return;
    setState(() {
      _lyricsStyleBusy = true;
      _lyricsStyleIssue = null;
    });
    try {
      await preferences.reset();
    } catch (_) {
      if (mounted) {
        setState(() => _lyricsStyleIssue = IkLyricsStyleStrings.saveFailed);
      }
    } finally {
      if (mounted) setState(() => _lyricsStyleBusy = false);
    }
  }

  Widget _lyricsStylePanel(BuildContext context) {
    final value = widget.lyricsPreferences!.value;
    final (current, other, _) = _stageColors(context, value);
    final canvas = VideoTheme.canvas(context);
    final fontFamily = _lyricsFontFamily;
    final fontLabels = _previewLyrics
        ? const {'IkPingFangSC': IkLyricsStyleStrings.pingFang}
        : const <String, String>{};
    return IkLyricsStylePanel(
      key: const ValueKey('ik-player-lyrics-style-panel'),
      singleRowPalette: _previewLyrics,
      currentFontLabel: _previewLyrics
          ? fontLabels[fontFamily] ?? fontFamily ?? widget.applicationFontLabel
          : null,
      title: IkLyricsStyleStrings.player,
      systemFonts: widget.systemFonts,
      fontLabels: fontLabels,
      fontFamily: fontFamily,
      fontSize: _lyricsFontSize,
      backgroundColor:
          value.backgroundColor ??
          (_previewLyrics && canvas.a == 0
              ? Theme.of(context).colorScheme.surface
              : canvas),
      defaultBackgroundColor: _previewLyrics && canvas.a == 0
          ? Theme.of(context).colorScheme.surface
          : canvas,
      onDefaultBackgroundColor: () =>
          unawaited(_saveLyricsStyle(value.resetBackgroundColor())),
      currentLineColor: _previewLyrics
          ? current
          : value.currentLineColor ?? VideoTheme.accent(context),
      otherLineColor: _previewLyrics
          ? other
          : value.otherLineColor ??
                Theme.of(context).colorScheme.onSurface.withValues(alpha: .62),
      shadowOpacity: value.shadowOpacity,
      onFontFamily: (family) => unawaited(
        _saveLyricsStyle(
          value.copyWith(fontFamily: family, clearFont: family == null),
        ),
      ),
      onFontSize: (size) =>
          unawaited(_saveLyricsStyle(value.copyWith(fontSize: size))),
      onBackgroundColor: (color) =>
          unawaited(_saveLyricsStyle(value.copyWith(backgroundColor: color))),
      onCurrentLineColor: (color) =>
          unawaited(_saveLyricsStyle(value.copyWith(currentLineColor: color))),
      onOtherLineColor: (color) =>
          unawaited(_saveLyricsStyle(value.copyWith(otherLineColor: color))),
      onShadowOpacity: (opacity) =>
          unawaited(_saveLyricsStyle(value.copyWith(shadowOpacity: opacity))),
      onReset: () => unawaited(_resetLyricsStyle()),
      onClose: _lyricsStyleMenu.close,
      timingControl: widget.timingControl,
      wordPreviewControl: widget.wordPreviewControl,
      busy: _lyricsStyleBusy,
      issue: _lyricsStyleIssue,
    );
  }

  Widget _lyricsStyleAnchor(
    BuildContext context, {
    bool iconOnly = false,
  }) => PopScope<Object?>(
    canPop: !_lyricsStyleMenu.isOpen,
    onPopInvokedWithResult: (didPop, _) {
      if (!didPop && _lyricsStyleMenu.isOpen) _lyricsStyleMenu.close();
    },
    child: RawMenuAnchor(
      controller: _lyricsStyleMenu,
      childFocusNode: _lyricsStyleButtonFocus,
      useRootOverlay: false,
      onOpen: _lyricsStyleMenuChanged,
      onClose: _lyricsStyleMenuChanged,
      overlayBuilder: (overlayContext, info) {
        final colors = Theme.of(overlayContext).colorScheme;
        final padding = math.min(
          12.0,
          math.min(info.overlaySize.width, info.overlaySize.height) / 4,
        );
        final width = math.min(364.0, info.overlaySize.width - padding * 2);
        final desiredTop = info.anchorRect.bottom + 8;
        final minimumHeight = math.min(
          180.0,
          info.overlaySize.height - padding * 2,
        );
        final top = desiredTop
            .clamp(padding, info.overlaySize.height - padding - minimumHeight)
            .toDouble();
        final height = math.min(620.0, info.overlaySize.height - top - padding);
        final left = (info.anchorRect.right - width)
            .clamp(padding, info.overlaySize.width - width - padding)
            .toDouble();
        return Positioned(
          top: top,
          left: left,
          width: width,
          child: TapRegion(
            groupId: info.tapRegionGroupId,
            onTapOutside: (_) => _lyricsStyleMenu.close(),
            child: Semantics(
              container: true,
              explicitChildNodes: true,
              label: IkLyricsStyleStrings.style,
              child: FocusScope(
                child: Focus(
                  autofocus: true,
                  onKeyEvent: (_, event) {
                    if (event is KeyDownEvent &&
                        event.logicalKey == LogicalKeyboardKey.escape) {
                      _lyricsStyleMenu.close();
                      return KeyEventResult.handled;
                    }
                    return KeyEventResult.ignored;
                  },
                  child: Material(
                    elevation: 12,
                    color: colors.surfaceContainerLow,
                    surfaceTintColor: Colors.transparent,
                    clipBehavior: Clip.antiAlias,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16),
                      side: BorderSide(color: colors.outlineVariant),
                    ),
                    child: ConstrainedBox(
                      constraints: BoxConstraints(maxHeight: height),
                      child: Scrollbar(
                        controller: _lyricsStyleScroll,
                        thumbVisibility: true,
                        child: SingleChildScrollView(
                          key: const ValueKey('ik-player-style-scroll'),
                          controller: _lyricsStyleScroll,
                          child: _lyricsStylePanel(overlayContext),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
      builder: (context, controller, _) => iconOnly
          ? IconButton(
              key: const ValueKey('ik-player-lyrics-style-toggle'),
              focusNode: _lyricsStyleButtonFocus,
              tooltip: IkLyricsStyleStrings.style,
              onPressed: () =>
                  controller.isOpen ? controller.close() : controller.open(),
              style: IconButton.styleFrom(
                foregroundColor: controller.isOpen
                    ? VideoTheme.accent(context)
                    : VideoTheme.secondaryText(context),
                backgroundColor: controller.isOpen
                    ? Theme.of(context).colorScheme.primary
                          .withValues(alpha: .08)
                    : null,
              ),
              icon: const Icon(Icons.tune_rounded, size: 18),
            )
          : TextButton.icon(
              key: const ValueKey('ik-player-lyrics-style-toggle'),
              focusNode: _lyricsStyleButtonFocus,
              onPressed: () =>
                  controller.isOpen ? controller.close() : controller.open(),
              style: TextButton.styleFrom(
                foregroundColor: controller.isOpen
                    ? VideoTheme.accent(context)
                    : VideoTheme.secondaryText(context),
                backgroundColor: controller.isOpen
                    ? Theme.of(context).colorScheme.primary
                          .withValues(alpha: .08)
                    : null,
                visualDensity: VisualDensity.compact,
                padding: const EdgeInsets.symmetric(horizontal: 10),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
              icon: const Icon(Icons.tune_rounded, size: 18),
              label: const Text(IkLyricsStyleStrings.style),
            ),
    ),
  );

  Widget _refinedPlayerToolbar(BuildContext context) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Expanded(
        child: Align(
          alignment: Alignment.centerRight,
          child: Wrap(
            alignment: WrapAlignment.end,
            spacing: 4,
            runSpacing: 2,
            children: [
              if (widget.onDesktopLyrics != null)
                TextButton.icon(
                  onPressed: widget.onDesktopLyrics,
                  icon: Icon(
                    Icons.subtitles_outlined,
                    size: 18,
                    color: widget.desktopLyricsEnabled
                        ? VideoTheme.accent(context)
                        : null,
                  ),
                  label: const Text(IkStrings.floating),
                  style: TextButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                  ),
                ),
              if (widget.onFloatingLyricsSettings != null)
                TextButton.icon(
                  key: const ValueKey('ik-player-floating-lyrics-settings'),
                  onPressed: widget.onFloatingLyricsSettings,
                  style: TextButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                  ),
                  icon: const Icon(Icons.settings_outlined, size: 18),
                  label: const Text(IkLyricsStyleStrings.desktopSettings),
                ),
              if (widget.lyricsPreferences != null)
                IkGlassCapsule(
                  blur: false,
                  noise: false,
                  child: _lyricsStyleAnchor(context, iconOnly: true),
                ),
              IkSpecularButton(
                tooltip: '收起 (Esc)',
                onPressed: () => Navigator.maybePop(context),
                child: const Icon(Icons.keyboard_arrow_down_rounded),
              ),
            ],
          ),
        ),
      ),
    ],
  );

  void _resetKeys() {
    _lineKeys = List.generate(widget.lyrics.length, (_) => GlobalKey());
    _positionedPreviewLyrics = false;
    _revision++;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final visible =
        TickerMode.valuesOf(context).enabled &&
        (ModalRoute.isCurrentOf(context) ?? true);
    if (_lyricsVisible == visible) return;
    _lyricsVisible = visible;
    if (widget.lyricsAutoResumeDelay == null) return;
    _cancelAutoResume();
    if (!visible) {
      _lyricsPointers.clear();
      _manualScrollActive = false;
      _positionedPreviewLyrics = false;
    } else if (_following) {
      _follow();
    } else {
      _scheduleAutoResume();
    }
  }

  @override
  void didUpdateWidget(WindowsPlayerPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.lyricsPreferences != oldWidget.lyricsPreferences ||
        widget.refinedLayout != oldWidget.refinedLayout) {
      if (oldWidget.refinedLayout) {
        oldWidget.lyricsPreferences?.removeListener(_lyricsStyleChanged);
      }
      if (widget.refinedLayout) {
        _lyricsFontSize = widget.lyricsPreferences?.value.fontSize ?? 32;
        widget.lyricsPreferences?.addListener(_lyricsStyleChanged);
      }
    }
    final changedSong = widget.alignToDesign
        ? widget.song.id != oldWidget.song.id ||
              widget.song.platform != oldWidget.song.platform
        : widget.song.dedupeKey != oldWidget.song.dedupeKey;
    final changedLyrics = widget.lyrics != oldWidget.lyrics;
    if (widget.lyricsClockSessionKey != oldWidget.lyricsClockSessionKey ||
        widget.lyricsOffset != oldWidget.lyricsOffset ||
        (_active - _activeFor(oldWidget)).abs() > 1) {
      _settleLyricsOnNextFollow = true;
    }
    if (changedSong || changedLyrics) _resetKeys();
    if (changedLyrics && IkLyricBrowseScope.of(context)) _following = true;
    if (changedSong) {
      _cancelAutoResume();
      _lyricsPointers.clear();
      _manualScrollActive = false;
      _following = true;
      _sourceExpanded = false;
    }
    if (widget.lyricsAutoResumeDelay != oldWidget.lyricsAutoResumeDelay ||
        changedLyrics ||
        !_canAutoResume) {
      _cancelAutoResume();
    }
    if (widget.lyricsAutoResumeDelay != null && widget.lyrics.isEmpty) {
      _lyricsPointers.clear();
      _manualScrollActive = false;
    }
    final becameReady =
        _canAutoResume &&
        (oldWidget.lyrics.isEmpty ||
            !oldWidget.timedLyrics ||
            oldWidget.lyricsLoading ||
            oldWidget.isLoading ||
            oldWidget.duration <= Duration.zero);
    if (becameReady) {
      _following = true;
      _manualScrollActive = false;
    } else if (changedLyrics ||
        widget.lyricsAutoResumeDelay != oldWidget.lyricsAutoResumeDelay) {
      _scheduleAutoResume();
    }
    if (changedSong ||
        changedLyrics ||
        becameReady ||
        widget.activeLyricsIndex != oldWidget.activeLyricsIndex ||
        widget.lyricsClockSessionKey != oldWidget.lyricsClockSessionKey ||
        widget.lyricsOffset != oldWidget.lyricsOffset ||
        _active != _activeFor(oldWidget)) {
      _follow();
    }
  }

  void _follow({int? settleInitialIndex}) {
    final revision = _revision;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted ||
          !_following ||
          revision != _revision ||
          !widget.timedLyrics ||
          (widget.lyricsAutoResumeDelay != null &&
              (!_lyricsVisible ||
                  _lyricsPointers.isNotEmpty ||
                  _manualScrollActive))) {
        return;
      }
      if (widget.lyricsClock?.snapshot.pendingSeek == true) {
        if (_scroll.hasClients && _scroll.position.isScrollingNotifier.value) {
          _scroll.jumpTo(_scroll.offset);
        }
        _settleLyricsOnNextFollow = true;
        return;
      }
      final active = _active;
      if (settleInitialIndex != null && active != settleInitialIndex) return;
      if (active < 0) {
        if (_scroll.hasClients) _scroll.jumpTo(0);
        return;
      }
      final line = _lineKeys[active].currentContext;
      if (line != null) {
        final initial = _previewLyrics && !_positionedPreviewLyrics;
        final settle = initial || _settleLyricsOnNextFollow;
        _settleLyricsOnNextFollow = false;
        _positionedPreviewLyrics = true;
        final immediately =
            settle || settleInitialIndex != null || ikReduceEffects(context);
        if (_previewLyrics) {
          _scroll.followLine(line, alignment: .5, immediately: immediately);
        } else {
          Scrollable.ensureVisible(
            line,
            alignment: widget.refinedLayout ? .5 : .38,
            duration: immediately
                ? Duration.zero
                : const Duration(milliseconds: 250),
            curve: Curves.easeOut,
          );
        }
        // 首尾行首次测量后视口内边距会更新，在新布局就绪时立即校正当前句。
        if (initial) _follow(settleInitialIndex: active);
      }
    });
  }

  void _pauseFollow() {
    if (_following) setState(() => _following = false);
    _scheduleAutoResume();
  }

  void _cancelAutoResume() {
    _autoResumeTimer?.cancel();
    _autoResumeTimer = null;
  }

  void _scheduleAutoResume() {
    _cancelAutoResume();
    if (_following ||
        !_canAutoResume ||
        !_lyricsVisible ||
        _manualScrollActive ||
        _lyricsPointers.isNotEmpty) {
      return;
    }
    final revision = _revision;
    _autoResumeTimer = Timer(widget.lyricsAutoResumeDelay!, () {
      _autoResumeTimer = null;
      if (!mounted ||
          !_canAutoResume ||
          !_lyricsVisible ||
          revision != _revision ||
          _manualScrollActive ||
          _lyricsPointers.isNotEmpty) {
        return;
      }
      _resumeFollow();
    });
  }

  void _resumeFollow() {
    _cancelAutoResume();
    _manualScrollActive = false;
    setState(() => _following = true);
    _follow();
  }

  void _lyricsPointerStart(int pointer) {
    _lyricsPointers.add(pointer);
    _cancelAutoResume();
  }

  void _lyricsPointerEnd(int pointer) {
    _lyricsPointers.remove(pointer);
    if (_following) {
      _follow();
    } else {
      _scheduleAutoResume();
    }
  }

  KeyEventResult _keyboard(FocusNode node, KeyEvent event) {
    if ((event is! KeyDownEvent &&
            (widget.lyricsAutoResumeDelay == null ||
                event is! KeyRepeatEvent)) ||
        !_scroll.hasClients) {
      return KeyEventResult.ignored;
    }
    final key = event.logicalKey;
    final position = _scroll.position;
    final amount = key == LogicalKeyboardKey.arrowDown
        ? 48.0
        : key == LogicalKeyboardKey.arrowUp
        ? -48.0
        : key == LogicalKeyboardKey.pageDown
        ? position.viewportDimension * .8
        : key == LogicalKeyboardKey.pageUp
        ? -position.viewportDimension * .8
        : null;
    if (amount == null &&
        key != LogicalKeyboardKey.home &&
        key != LogicalKeyboardKey.end) {
      return KeyEventResult.ignored;
    }
    _pauseFollow();
    final target = key == LogicalKeyboardKey.home
        ? 0.0
        : key == LogicalKeyboardKey.end
        ? position.maxScrollExtent
        : (_scroll.offset + amount!).clamp(0.0, position.maxScrollExtent);
    _scroll.jumpTo(target);
    return KeyEventResult.handled;
  }

  @override
  void dispose() {
    if (widget.refinedLayout) {
      widget.lyricsPreferences?.removeListener(_lyricsStyleChanged);
    }
    _cancelAutoResume();
    _revision++;
    _scroll.dispose();
    _informationScroll.dispose();
    _lyricsStyleScroll.dispose();
    _lyricsStyleButtonFocus.dispose();
    _lyricsFocus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final page = widget.refinedLayout
        ? _compactAlignedPage
        : widget.alignToDesign
        ? (widget.compactLayout ? _compactAlignedPage : _alignedPage)
        : _page;
    if (widget.refinedLayout) {
      final url = widget.song.coverUrl;
      return CallbackShortcuts(
        bindings: {
          const SingleActivator(LogicalKeyboardKey.escape): () =>
              Navigator.maybePop(context),
        },
        child: Focus(
          autofocus: true,
          skipTraversal: true,
          child: IkArtworkBackdrop.palette(
            identity: '$url',
            cover: url == null || url.isEmpty ? null : NetworkImage(url),
            mesh: true,
            playing: widget.isPlaying && !widget.isLoading,
            child: Builder(builder: page),
          ),
        ),
      );
    }
    if (Theme.of(context).extension<IkThemeColors>() == null) {
      return page(context);
    }
    final cover = widget.song.coverUrl;
    return IkCoverTheme(
      cover: cover == null || cover.isEmpty ? null : NetworkImage(cover),
      preserveChildState: _previewLyrics,
      child: Builder(builder: page),
    );
  }

  Widget _compactAlignedPage(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      if ((ModalRoute.isCurrentOf(context) ?? true) ||
          _compactPageSize == null) {
        _compactPageSize = constraints.biggest;
      }
      final size = _compactPageSize!;
      // 主壳先恢复时，退场页按原尺寸布局，并整体适配收缩后的正文。
      return FittedBox(
        fit: BoxFit.scaleDown,
        alignment: Alignment.topLeft,
        child: SizedBox(
          width: size.width,
          height: size.height,
          child: Overlay.wrap(
            clipBehavior: Clip.none,
            child: _compactAlignedContent(context),
          ),
        ),
      );
    },
  );

  Widget _compactAlignedContent(BuildContext context) => Scaffold(
    backgroundColor:
        widget.refinedLayout || IkGlassTheme.wallpaper(Theme.of(context))
        ? Colors.transparent
        : VideoTheme.canvas(context),
    body: SafeArea(
      child: Column(
        children: [
          Expanded(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
              child: Column(
                children: [
                  if (widget.refinedLayout)
                    _refinedPlayerToolbar(context)
                  else
                    Row(
                      children: [
                        TextButton.icon(
                          onPressed: () => Navigator.maybePop(context),
                          icon: const Icon(Icons.keyboard_arrow_down_rounded),
                          label: const Text(WindowsMusicStrings.back),
                        ),
                        const Spacer(),
                        if (widget.onDesktopLyrics != null)
                          TextButton.icon(
                            onPressed: widget.onDesktopLyrics,
                            icon: Icon(
                              Icons.subtitles_outlined,
                              size: 20,
                              color: widget.desktopLyricsEnabled
                                  ? VideoTheme.accent(context)
                                  : null,
                            ),
                            label: const Text(IkStrings.floating),
                          ),
                        if (widget.onFloatingLyricsSettings != null)
                          TextButton.icon(
                            key: const ValueKey(
                              'ik-player-floating-lyrics-settings',
                            ),
                            onPressed: widget.onFloatingLyricsSettings,
                            style: TextButton.styleFrom(
                              visualDensity: VisualDensity.compact,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                              ),
                            ),
                            icon: const Icon(Icons.settings_outlined, size: 18),
                            label: const Text(
                              IkLyricsStyleStrings.desktopSettings,
                            ),
                          ),
                      ],
                    ),
                  const SizedBox(height: 12),
                  Expanded(
                    child: Center(
                      child: ConstrainedBox(
                        constraints: BoxConstraints(
                          maxWidth: widget.refinedLayout ? 1460 : 1240,
                        ),
                        child: LayoutBuilder(
                          builder: (context, constraints) {
                            final fontSize = MediaQuery.textScalerOf(context)
                                .scale(_lyricsFontSize);
                            if (_lastSize != constraints.biggest ||
                                _lastFontSize != fontSize) {
                              _lastSize = constraints.biggest;
                              _lastFontSize = fontSize;
                              _follow();
                            }
                            final wide = constraints.maxWidth >= 800;
                            final gap = (constraints.maxWidth * .03).clamp(
                              24.0,
                              40.0,
                            );
                            final informationWidth = wide
                                ? (constraints.maxWidth - gap) *
                                      (widget.refinedLayout ? .46 : .4)
                                : constraints.maxWidth;
                            final coverSize = wide
                                ? math.min(
                                    math.min(
                                      widget.refinedLayout ? 360.0 : 420.0,
                                      informationWidth * .92,
                                    ),
                                    math.max(
                                      widget.refinedLayout ? 96.0 : 160.0,
                                      constraints.maxHeight -
                                          (widget.refinedLayout ? 230 : 210),
                                    ),
                                  )
                                : 68.0;
                            final information = Scrollbar(
                              key: const ValueKey(
                                'ik-player-information-scrollbar',
                              ),
                              controller: _informationScroll,
                              thumbVisibility: true,
                              thickness: 3,
                              child: SingleChildScrollView(
                                key: const ValueKey('ik-player-information'),
                                controller: _informationScroll,
                                child: ConstrainedBox(
                                  constraints: BoxConstraints(
                                    minHeight: wide ? constraints.maxHeight : 0,
                                  ),
                                  child: Column(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    crossAxisAlignment:
                                        CrossAxisAlignment.stretch,
                                    children: [
                                      if (wide) ...[
                                        if (widget.refinedLayout)
                                          _artworkStage(context, coverSize)
                                        else
                                          Center(
                                            child: VideoCover(
                                              url: widget.song.coverUrl,
                                              size: coverSize,
                                              radius: 18,
                                            ),
                                          ),
                                        const SizedBox(height: 14),
                                        _alignedMetadata(
                                          context,
                                          centered: true,
                                        ),
                                      ] else
                                        Row(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            VideoCover(
                                              url: widget.song.coverUrl,
                                              size: coverSize,
                                              radius: 10,
                                            ),
                                            const SizedBox(width: 12),
                                            Expanded(
                                              child: _alignedMetadata(context),
                                            ),
                                          ],
                                        ),
                                      const SizedBox(height: 10),
                                      if (widget.refinedLayout)
                                        _stageTransport(context),
                                      _compactSourceInfo(context),
                                    ],
                                  ),
                                ),
                              ),
                            );
                            final lyrics = _alignedLyricsPane(
                              context,
                              compact: true,
                            );
                            return wide
                                ? Row(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.stretch,
                                    children: [
                                      SizedBox(
                                        width: informationWidth,
                                        child: information,
                                      ),
                                      SizedBox(width: gap),
                                      Expanded(child: lyrics),
                                    ],
                                  )
                                : Column(
                                    children: [
                                      SizedBox(
                                        height: math.min(
                                          widget.refinedLayout ? 240 : 300,
                                          constraints.maxHeight *
                                              (widget.refinedLayout
                                                  ? .35
                                                  : .43),
                                        ),
                                        child: information,
                                      ),
                                      const SizedBox(height: 14),
                                      Expanded(child: lyrics),
                                    ],
                                  );
                          },
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          Padding(
            padding: EdgeInsets.all(widget.refinedLayout ? 12 : 0),
            child: widget.playbackBar ?? _alignedTransport(context),
          ),
        ],
      ),
    ),
  );

  Widget _artworkStage(BuildContext context, double size) {
    final url = widget.song.coverUrl;
    final cover = url == null || url.isEmpty ? null : NetworkImage(url);
    final playing = widget.isPlaying && !widget.isLoading;
    final tint =
        IkArtworkBackdrop.dominantColor(context) ??
        Theme.of(context).colorScheme.primary;
    return Column(
      children: [
        SizedBox(
          width: 300,
          child: IkGlassSegments(
            index: _stage,
            onChanged: (value) => setState(() => _stage = value),
            children: const [Text('封面'), Text('黑胶'), Text('留声机')],
          ),
        ),
        const SizedBox(height: 16),
        SizedBox.square(
          dimension: size,
          child: IkBreathingCover(
            playing: playing,
            color: tint,
            child: Center(
              child: switch (_stage) {
                1 => FittedBox(
                  child: IkPlayerDisc.vinyl(
                    size: size,
                    cover: cover,
                    playing: playing,
                    armLowered: playing,
                    covered: false,
                  ),
                ),
                2 => FittedBox(
                  child: IkPlayerDisc.gramophone(
                    size: size,
                    cover: cover,
                    playing: playing,
                    armLowered: playing,
                    covered: false,
                  ),
                ),
                _ => VideoCover(url: url, size: size, radius: 22),
              },
            ),
          ),
        ),
      ],
    );
  }

  Widget _stageTransport(BuildContext context) {
    final source = widget.sourceDetails;
    return Wrap(
      alignment: WrapAlignment.center,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 6,
      children: [
        IkQualityBadge(
          format: source?.format,
          bitrate: source?.bitrate,
          source: source?.sourceName,
        ),
        IconButton(
          tooltip: VideoStrings.previousSong,
          onPressed: widget.onPrevious,
          icon: const Icon(Icons.skip_previous_rounded),
        ),
        IconButton.filled(
          tooltip: widget.isPlaying ? VideoStrings.pause : VideoStrings.play,
          onPressed: widget.isLoading ? null : widget.onToggle,
          icon: Icon(
            widget.isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded,
          ),
        ),
        IconButton(
          tooltip: VideoStrings.nextSong,
          onPressed: widget.onNext,
          icon: const Icon(Icons.skip_next_rounded),
        ),
      ],
    );
  }

  Widget _alignedPage(BuildContext context) => Scaffold(
    backgroundColor: VideoTheme.canvas(context),
    body: SafeArea(
      child: Column(
        children: [
          Expanded(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
              child: Column(
                children: [
                  Row(
                    children: [
                      TextButton.icon(
                        onPressed: () => Navigator.maybePop(context),
                        icon: const Icon(Icons.keyboard_arrow_down_rounded),
                        label: const Text(WindowsMusicStrings.back),
                      ),
                      const Spacer(),
                      if (widget.onDesktopLyrics != null)
                        TextButton.icon(
                          onPressed: widget.onDesktopLyrics,
                          icon: Icon(
                            Icons.subtitles_outlined,
                            size: 20,
                            color: widget.desktopLyricsEnabled
                                ? VideoTheme.accent(context)
                                : null,
                          ),
                          label: const Text(IkStrings.floating),
                        ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Expanded(
                    child: Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 1160),
                        child: LayoutBuilder(
                          builder: (context, constraints) {
                            final fontSize = MediaQuery.textScalerOf(context)
                                .scale(_lyricsFontSize);
                            if (_lastSize != constraints.biggest ||
                                _lastFontSize != fontSize) {
                              _lastSize = constraints.biggest;
                              _lastFontSize = fontSize;
                              _follow();
                            }
                            final wide = constraints.maxWidth >= 840;
                            final coverSize = (constraints.maxHeight - 320)
                                .clamp(160.0, 330.0);
                            final information = Scrollbar(
                              key: const ValueKey(
                                'ik-player-information-scrollbar',
                              ),
                              controller: _informationScroll,
                              thumbVisibility: true,
                              thickness: 3,
                              child: SingleChildScrollView(
                                key: const ValueKey('ik-player-information'),
                                controller: _informationScroll,
                                child: Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: [
                                    if (wide) ...[
                                      Center(
                                        child: VideoCover(
                                          url: widget.song.coverUrl,
                                          size: coverSize,
                                          radius: 18,
                                        ),
                                      ),
                                      const SizedBox(height: 20),
                                      _alignedMetadata(context, centered: true),
                                    ] else
                                      Row(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          VideoCover(
                                            url: widget.song.coverUrl,
                                            size: 68,
                                            radius: 10,
                                          ),
                                          const SizedBox(width: 14),
                                          Expanded(
                                            child: _alignedMetadata(context),
                                          ),
                                        ],
                                      ),
                                    const SizedBox(height: 18),
                                    _alignedSourceInfo(context),
                                  ],
                                ),
                              ),
                            );
                            return wide
                                ? Row(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.stretch,
                                    children: [
                                      SizedBox(
                                        width: math.min(
                                          390,
                                          constraints.maxWidth * .36,
                                        ),
                                        child: information,
                                      ),
                                      VerticalDivider(
                                        key: const ValueKey(
                                          'ik-player-divider',
                                        ),
                                        width: 44,
                                        thickness: 1,
                                        color: Theme.of(context)
                                            .colorScheme
                                            .outlineVariant
                                            .withValues(alpha: .6),
                                      ),
                                      Expanded(
                                        child: _alignedLyricsPane(context),
                                      ),
                                    ],
                                  )
                                : Column(
                                    children: [
                                      SizedBox(
                                        height: math.min(
                                          260,
                                          constraints.maxHeight * .42,
                                        ),
                                        child: information,
                                      ),
                                      const SizedBox(height: 16),
                                      Expanded(
                                        child: _alignedLyricsPane(context),
                                      ),
                                    ],
                                  );
                          },
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          widget.playbackBar ?? _alignedTransport(context),
        ],
      ),
    ),
  );

  Widget _alignedMetadata(BuildContext context, {bool centered = false}) {
    final song = widget.song;
    final local = song.platform == PlatformType.local;
    final artistId =
        song.artistId?.trim().isNotEmpty == true ||
        song.artists.any((artist) => artist.id.trim().isNotEmpty);
    final albumId =
        song.albumId?.trim().isNotEmpty == true ||
        song.album?.id.trim().isNotEmpty == true;
    final artist = song.artistNames.isEmpty
        ? VideoStrings.unknownArtist
        : song.artistNames;
    final album = song.album?.name;
    final albumLabel = album == null || album.isEmpty
        ? (albumId ? IkStrings.album : null)
        : album;
    return Column(
      key: const ValueKey('ik-player-metadata'),
      crossAxisAlignment: centered
          ? CrossAxisAlignment.center
          : CrossAxisAlignment.start,
      children: [
        Tooltip(
          message: song.name,
          child: Text(
            song.name,
            textAlign: centered ? TextAlign.center : TextAlign.start,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontSize: 23,
              height: 1.35,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
        const SizedBox(height: 8),
        _metadataEntry(
          context,
          text: artist,
          tooltip: IkStrings.artist,
          key: const ValueKey('ik-player-artist'),
          onTap: !local && artistId ? widget.onArtist : null,
          centered: centered,
        ),
        if (albumLabel != null) ...[
          const SizedBox(height: 4),
          _metadataEntry(
            context,
            text: albumLabel,
            tooltip: IkStrings.album,
            key: const ValueKey('ik-player-album'),
            onTap: !local && albumId ? widget.onAlbum : null,
            centered: centered,
          ),
        ],
      ],
    );
  }

  Widget _metadataEntry(
    BuildContext context, {
    required String text,
    required String tooltip,
    required Key key,
    VoidCallback? onTap,
    bool centered = false,
  }) {
    final label = Text(
      text,
      textAlign: centered ? TextAlign.center : TextAlign.start,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(
        fontSize: 13,
        color: onTap == null
            ? VideoTheme.secondaryText(context)
            : VideoTheme.accent(context),
      ),
    );
    if (onTap == null) return label;
    return Tooltip(
      message: tooltip,
      child: InkWell(
        key: key,
        onTap: onTap,
        borderRadius: BorderRadius.circular(4),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 3),
          child: label,
        ),
      ),
    );
  }

  Widget _alignedSourceInfo(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final details = widget.sourceDetails;
    final source = details?.sourceName?.trim();
    final format = details?.format?.trim();
    final formatParts = [
      if (format != null && format.isNotEmpty) format.toUpperCase(),
      if (details?.bitrate != null && details!.bitrate! > 0)
        '${(details.bitrate! / 1000).round()} kbps',
    ];
    return Container(
      key: const ValueKey('ik-player-source-inline'),
      padding: const EdgeInsets.fromLTRB(14, 6, 14, 12),
      decoration: BoxDecoration(
        color: VideoTheme.surface(context),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: scheme.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Expanded(
                child: Text(
                  IkStrings.sourceDetails,
                  style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                ),
              ),
              IconButton(
                key: const ValueKey('ik-player-source-expand'),
                tooltip: _sourceExpanded
                    ? IkPlayerAlignmentStrings.collapseSource
                    : IkPlayerAlignmentStrings.expandSource,
                onPressed: () =>
                    setState(() => _sourceExpanded = !_sourceExpanded),
                icon: Icon(
                  _sourceExpanded
                      ? Icons.expand_less_rounded
                      : Icons.expand_more_rounded,
                  size: 20,
                ),
              ),
            ],
          ),
          _sourceValue(
            context,
            IkPlayerAlignmentStrings.songSource,
            '${widget.song.platform == PlatformType.local ? VideoStrings.localAudio : videoPlatformLabel(widget.song.platform)}${widget.isPreview ? VideoStrings.previewSuffix : ''}',
          ),
          const SizedBox(height: 8),
          _sourceValue(
            context,
            IkStrings.sourceName,
            source == null || source.isEmpty ? IkStrings.sourceUnknown : source,
          ),
          const SizedBox(height: 8),
          _sourceValue(
            context,
            IkPlayerAlignmentStrings.audioFormat,
            formatParts.isEmpty
                ? IkStrings.sourceUnknown
                : formatParts.join(' · '),
          ),
          if (_sourceExpanded) ...[
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 10),
              child: Divider(height: 1),
            ),
            if (widget.sourceStatus != null)
              widget.sourceStatus!
            else if (details?.note case final note?)
              Text(note, style: const TextStyle(fontSize: 12)),
            if (widget.song.platform != PlatformType.local &&
                widget.onQuality != null)
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton(
                  onPressed: widget.onQuality,
                  child: const Text(IkStrings.changeQuality),
                ),
              ),
          ],
        ],
      ),
    );
  }

  Widget _sourceValue(BuildContext context, String label, String value) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Expanded(
        flex: 4,
        child: Text(
          label,
          style: TextStyle(
            fontSize: 12,
            color: VideoTheme.secondaryText(context),
          ),
        ),
      ),
      const SizedBox(width: 10),
      Expanded(
        flex: 6,
        child: Text(value, style: const TextStyle(fontSize: 12)),
      ),
    ],
  );

  Widget _compactSourceInfo(BuildContext context) {
    final details = widget.sourceDetails;
    final source = details?.sourceName?.trim();
    final format = details?.format?.trim();
    final formatParts = [
      if (format != null && format.isNotEmpty) format.toUpperCase(),
      if (details?.bitrate != null && details!.bitrate! > 0)
        '${(details.bitrate! / 1000).round()} kbps',
    ];
    final platform =
        '${widget.song.platform == PlatformType.local ? VideoStrings.localAudio : videoPlatformLabel(widget.song.platform)}${widget.isPreview ? VideoStrings.previewSuffix : ''}';
    return Column(
      key: const ValueKey('ik-player-source-inline'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Divider(color: Theme.of(context).colorScheme.outlineVariant),
        Tooltip(
          message: _sourceExpanded
              ? IkPlayerAlignmentStrings.collapseSource
              : IkPlayerAlignmentStrings.expandSource,
          child: TextButton(
            key: const ValueKey('ik-player-source-expand'),
            onPressed: () => setState(() => _sourceExpanded = !_sourceExpanded),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    '$platform · ${source == null || source.isEmpty ? IkStrings.sourceUnknown : source}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 12),
                  ),
                ),
                const SizedBox(width: 8),
                Icon(
                  _sourceExpanded
                      ? Icons.expand_less_rounded
                      : Icons.expand_more_rounded,
                  size: 18,
                ),
              ],
            ),
          ),
        ),
        if (_sourceExpanded)
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 6, 8, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _sourceValue(
                  context,
                  IkPlayerAlignmentStrings.songSource,
                  platform,
                ),
                const SizedBox(height: 8),
                _sourceValue(
                  context,
                  IkStrings.sourceName,
                  source == null || source.isEmpty
                      ? IkStrings.sourceUnknown
                      : source,
                ),
                const SizedBox(height: 8),
                _sourceValue(
                  context,
                  IkPlayerAlignmentStrings.audioFormat,
                  formatParts.isEmpty
                      ? IkStrings.sourceUnknown
                      : formatParts.join(' · '),
                ),
                const SizedBox(height: 12),
                if (widget.sourceStatus != null)
                  widget.sourceStatus!
                else if (details?.note case final note?)
                  Text(note, style: const TextStyle(fontSize: 12)),
                if (widget.song.platform != PlatformType.local &&
                    widget.onQuality != null)
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton(
                      onPressed: widget.onQuality,
                      child: const Text(IkStrings.changeQuality),
                    ),
                  ),
              ],
            ),
          ),
      ],
    );
  }

  Widget _alignedLyricsPane(BuildContext context, {bool compact = false}) =>
      Column(
        key: const ValueKey('ik-player-lyrics-pane'),
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (!compact)
            Row(
              children: [
                const Text(
                  IkPlayerAlignmentStrings.lyrics,
                  style: TextStyle(fontSize: 17, fontWeight: FontWeight.w600),
                ),
                const SizedBox(width: 12),
                if (widget.lyrics.isNotEmpty && widget.timedLyrics)
                  Expanded(
                    child: Align(
                      alignment: Alignment.centerRight,
                      child: Text(
                        _following
                            ? IkPlayerAlignmentStrings.following
                            : IkPlayerAlignmentStrings.browsing,
                        maxLines: 1,
                        style: TextStyle(
                          fontSize: 12,
                          color: VideoTheme.secondaryText(context),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          if (!compact) const SizedBox(height: 4),
          if (compact)
            LayoutBuilder(
              builder: (context, constraints) {
                final controls = Wrap(
                  spacing: 12,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    const Text(
                      IkPlayerAlignmentStrings.lyrics,
                      style: TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    _translationControl(context),
                    if (!widget.refinedLayout)
                      SizedBox(
                        width: math.min(190, constraints.maxWidth),
                        child: _lyricsSizeControl(context),
                      ),
                    if (widget.lyrics.isNotEmpty && widget.timedLyrics)
                      Text(
                        _following
                            ? IkPlayerAlignmentStrings.following
                            : IkPlayerAlignmentStrings.browsing,
                        style: TextStyle(
                          fontSize: 12,
                          color: VideoTheme.secondaryText(context),
                        ),
                      ),
                  ],
                );
                return controls;
              },
            )
          else
            Row(
              children: [
                _translationControl(context),
                const SizedBox(width: 12),
                Expanded(
                  child: Align(
                    alignment: Alignment.centerRight,
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 270),
                      child: _lyricsSizeControl(context),
                    ),
                  ),
                ),
              ],
            ),
          Expanded(
            child: _previewLyrics ? _lyricsStage(context) : _lyrics(context),
          ),
        ],
      );

  Widget _lyricsStage(BuildContext context) {
    final background = widget.lyricsPreferences?.value.backgroundColor;
    final lyrics = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 4),
      child: _lyrics(context),
    );
    if (background == null) return lyrics;
    return ClipRRect(
      borderRadius: BorderRadius.circular(16),
      child: DecoratedBox(
        key: const ValueKey('windows-lyrics-stage'),
        decoration: BoxDecoration(color: background),
        child: lyrics,
      ),
    );
  }

  (Color, Color, Color) _stageColors(
    BuildContext context,
    IkPlayerLyricsStyle? style,
  ) {
    final scheme = Theme.of(context).colorScheme;
    final background = style?.backgroundColor;
    final foreground = background == null
        ? scheme.onSurface
        : ThemeData.estimateBrightnessForColor(background) == Brightness.dark
        ? Colors.white
        : const Color(0xff172332);
    final current =
        style?.currentLineColor ??
        (background == null
            ? Color.lerp(scheme.primary, foreground, .20)!
            : foreground);
    return (current, style?.otherLineColor ?? foreground, foreground);
  }

  Widget _translationControl(BuildContext context) => TextButton.icon(
    key: const ValueKey('ik-player-translation'),
    onPressed: widget.lyrics.any((line) => line.hasTranslation)
        ? () {
            setState(() => _showTranslation = !_showTranslation);
            if (!_following) _scheduleAutoResume();
            _follow();
          }
        : null,
    style: TextButton.styleFrom(
      padding: const EdgeInsets.symmetric(horizontal: 8),
      foregroundColor: _showTranslation
          ? VideoTheme.accent(context)
          : VideoTheme.secondaryText(context),
    ),
    icon: Icon(
      _showTranslation ? Icons.check_rounded : Icons.translate_rounded,
      size: 17,
    ),
    label: const Text(
      IkPlayerAlignmentStrings.translation,
      style: TextStyle(fontSize: 12),
    ),
  );

  Widget _lyricsSizeControl(BuildContext context) => Row(
    children: [
      const Icon(Icons.text_fields_rounded, size: 19),
      Expanded(
        child: Tooltip(
          message: IkPlayerAlignmentStrings.lyricsSize,
          child: Listener(
            onPointerDown: widget.lyricsAutoResumeDelay == null
                ? null
                : (event) => _lyricsPointerStart(event.pointer),
            onPointerUp: widget.lyricsAutoResumeDelay == null
                ? null
                : (event) => _lyricsPointerEnd(event.pointer),
            onPointerCancel: widget.lyricsAutoResumeDelay == null
                ? null
                : (event) => _lyricsPointerEnd(event.pointer),
            child: Semantics(
              container: true,
              child: Slider(
                key: const ValueKey('ik-player-lyrics-size'),
                value: _lyricsFontSize,
                min: 16,
                max: 30,
                divisions: 7,
                label: '${_lyricsFontSize.round()}',
                semanticFormatterCallback: (value) =>
                    '${IkPlayerAlignmentStrings.lyricsSize} ${value.round()}',
                onChanged: widget.lyrics.isEmpty
                    ? null
                    : (value) {
                        setState(() => _lyricsFontSize = value);
                        if (!_following) _scheduleAutoResume();
                        _follow();
                      },
              ),
            ),
          ),
        ),
      ),
      Text('${_lyricsFontSize.round()}', style: const TextStyle(fontSize: 12)),
    ],
  );

  Widget _playbackProgress({bool compact = false}) {
    final style = compact
        ? TextStyle(
            fontSize: Theme.of(context).extension<IkThemeColors>() == null
                ? 11
                : 12,
          )
        : null;
    return IkPlaybackProgress(
      clock: widget.lyricsClock,
      songKey: widget.lyricsClockSongKey,
      fallback: widget.position,
      duration: widget.duration,
      onSeek: widget.isLoading || widget.duration <= Duration.zero
          ? null
          : widget.onSeek,
      builder: (position, slider) => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (compact)
            SliderTheme(
              data: SliderTheme.of(context).copyWith(trackHeight: 3),
              child: slider,
            )
          else
            slider,
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(videoTime(position), style: style),
              Text(videoTime(widget.duration), style: style),
            ],
          ),
        ],
      ),
    );
  }

  Widget _alignedTransport(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
    child: Column(
      children: [
        if (widget.error != null || widget.isLoading)
          Text(
            widget.error ?? VideoStrings.preparingAudio,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 12,
              color: widget.error == null
                  ? VideoTheme.secondaryText(context)
                  : Theme.of(context).colorScheme.error,
            ),
          ),
        _playbackProgress(),
        Wrap(
          alignment: WrapAlignment.center,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 12,
          children: [
            IconButton(
              tooltip: widget.modeLabel,
              onPressed: widget.onMode,
              icon: Icon(
                widget.modeLabel == VideoStrings.shuffle
                    ? Icons.shuffle_rounded
                    : widget.modeLabel == VideoStrings.repeatOne
                    ? Icons.repeat_one_rounded
                    : Icons.repeat_rounded,
              ),
            ),
            IconButton(
              tooltip: VideoStrings.previousSong,
              onPressed: widget.onPrevious,
              icon: const Icon(Icons.skip_previous_rounded),
            ),
            IconButton.filled(
              tooltip: widget.isPlaying
                  ? VideoStrings.pause
                  : VideoStrings.play,
              onPressed: widget.isLoading ? null : widget.onToggle,
              icon: widget.isLoading
                  ? const SizedBox(
                      height: 20,
                      width: 20,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : Icon(widget.isPlaying ? Icons.pause : Icons.play_arrow),
            ),
            IconButton(
              tooltip: VideoStrings.nextSong,
              onPressed: widget.onNext,
              icon: const Icon(Icons.skip_next_rounded),
            ),
            IconButton(
              tooltip: IkStrings.nextUp,
              onPressed: widget.onQueue,
              icon: const Icon(Icons.queue_music_rounded),
            ),
          ],
        ),
      ],
    ),
  );

  Widget _page(BuildContext context) => Scaffold(
    backgroundColor: VideoTheme.canvas(context),
    body: SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 8, 24, 16),
        child: Column(
          children: [
            Row(
              children: [
                TextButton.icon(
                  onPressed: () => Navigator.maybePop(context),
                  icon: const Icon(Icons.keyboard_arrow_down_rounded),
                  label: const Text(WindowsMusicStrings.back),
                ),
                const Spacer(),
                if (widget.onDesktopLyrics != null)
                  TextButton.icon(
                    onPressed: widget.onDesktopLyrics,
                    icon: Icon(
                      Icons.subtitles_outlined,
                      size: 20,
                      color: widget.desktopLyricsEnabled
                          ? Theme.of(context).colorScheme.primary
                          : null,
                    ),
                    label: const Text(IkStrings.floating),
                  ),
              ],
            ),
            if (widget.sourceStatus != null &&
                Theme.of(context).extension<IkThemeColors>() == null)
              ConstrainedBox(
                constraints: BoxConstraints(
                  maxHeight: math.min(
                    96,
                    MediaQuery.sizeOf(context).height * .18,
                  ),
                ),
                child: SingleChildScrollView(child: widget.sourceStatus!),
              ),
            Expanded(
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final fontSize = MediaQuery.textScalerOf(context).scale(22);
                  if (_lastSize != constraints.biggest ||
                      _lastFontSize != fontSize) {
                    _lastSize = constraints.biggest;
                    _lastFontSize = fontSize;
                    _follow();
                  }
                  final wide = constraints.maxWidth >= 840;
                  return wide
                      ? Row(
                          key: const ValueKey('windows-player-wide'),
                          children: [
                            SizedBox(
                              width: constraints.maxWidth * .40,
                              child: _cover(
                                context,
                                constraints.maxWidth * .31,
                              ),
                            ),
                            const SizedBox(width: 36),
                            Expanded(child: _lyrics(context)),
                          ],
                        )
                      : Column(
                          key: const ValueKey('windows-player-narrow'),
                          children: [
                            if (constraints.maxHeight >= 120)
                              SizedBox(
                                height: constraints.maxHeight < 220 ? 80 : 105,
                                child: _compactCover(
                                  context,
                                  constraints.maxHeight < 220 ? 56 : 84,
                                ),
                              ),
                            const SizedBox(height: 8),
                            Expanded(child: _lyrics(context)),
                          ],
                        );
                },
              ),
            ),
            if (widget.isLoading || widget.error != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  widget.error ?? VideoStrings.preparingAudio,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    color: widget.error == null
                        ? VideoTheme.secondaryText(context)
                        : Theme.of(context).colorScheme.error,
                  ),
                ),
              ),
            if (Theme.of(context).extension<IkThemeColors>() != null)
              _sourceCard(context)
            else
              TextButton(
                onPressed: widget.song.platform == PlatformType.local
                    ? null
                    : widget.onQuality,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    WindowsPlatformIcon(
                      platform: widget.song.platform,
                      size: 18,
                    ),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        '${videoPlatformLabel(widget.song.platform)} · ${widget.qualityLabel ?? VideoStrings.qualityUnknown}${widget.isPreview ? VideoStrings.previewSuffix : ''}',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 12),
                      ),
                    ),
                  ],
                ),
              ),
            if (widget.playbackBar == null) ...[
              _playbackProgress(compact: true),
              Wrap(
                alignment: WrapAlignment.center,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 12,
                children: [
                  IconButton(
                    tooltip: widget.modeLabel,
                    onPressed: widget.onMode,
                    icon: Icon(
                      widget.modeLabel == VideoStrings.shuffle
                          ? Icons.shuffle_rounded
                          : widget.modeLabel == VideoStrings.repeatOne
                          ? Icons.repeat_one_rounded
                          : Icons.repeat_rounded,
                    ),
                  ),
                  IconButton(
                    tooltip: VideoStrings.previousSong,
                    onPressed: widget.onPrevious,
                    icon: const Icon(Icons.skip_previous_rounded, size: 30),
                  ),
                  IconButton.filled(
                    tooltip: widget.isPlaying && !widget.isLoading
                        ? VideoStrings.pause
                        : VideoStrings.play,
                    onPressed: widget.isLoading ? null : widget.onToggle,
                    style: IconButton.styleFrom(fixedSize: const Size(54, 54)),
                    icon: widget.isLoading
                        ? const SizedBox(
                            width: 20,
                            height: 20,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : Icon(
                            widget.isPlaying
                                ? Icons.pause_rounded
                                : Icons.play_arrow_rounded,
                            size: 32,
                          ),
                  ),
                  IconButton(
                    tooltip: VideoStrings.nextSong,
                    onPressed: widget.onNext,
                    icon: const Icon(Icons.skip_next_rounded, size: 30),
                  ),
                  IconButton(
                    tooltip: VideoStrings.playQueue,
                    onPressed: widget.onQueue,
                    icon: const Icon(Icons.queue_music_rounded),
                  ),
                ],
              ),
            ] else
              widget.playbackBar!,
          ],
        ),
      ),
    ),
  );

  Widget _sourceCard(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 8),
    child: Material(
      color: VideoTheme.surface(context),
      borderRadius: BorderRadius.circular(12),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        key: const ValueKey('ik-source-card'),
        onTap: () => _showSourceDetails(context),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          child: Row(
            children: [
              WindowsPlatformIcon(platform: widget.song.platform, size: 20),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      IkStrings.sourceDetails,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    Text(
                      '${widget.sourceDetails == null ? videoPlatformLabel(widget.song.platform) : widget.sourceDetails!.sourceName ?? IkStrings.sourceUnknown} · ${widget.qualityLabel ?? VideoStrings.qualityUnknown}${widget.isPreview ? VideoStrings.previewSuffix : ''}',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12,
                        color: VideoTheme.secondaryText(context),
                      ),
                    ),
                  ],
                ),
              ),
              const Icon(Icons.chevron_right, size: 20),
            ],
          ),
        ),
      ),
    ),
  );

  Future<void> _showSourceDetails(BuildContext context) => showDialog<void>(
    context: context,
    builder: (dialog) {
      final details = widget.sourceDetails;
      return AlertDialog(
        title: const Text(IkStrings.sourceDetails),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '${videoPlatformLabel(widget.song.platform)} · ${widget.qualityLabel ?? VideoStrings.qualityUnknown}',
              ),
              if (details != null) ...[
                const SizedBox(height: 16),
                Text(
                  '${IkStrings.sourceName}：${details.sourceName ?? IkStrings.sourceUnknown}',
                ),
                Text(
                  '${IkStrings.sourceFormat}：${details.format?.toUpperCase() ?? IkStrings.sourceUnknown}',
                ),
                Text(
                  '${IkStrings.sourceBitrate}：${details.bitrate != null && details.bitrate! > 0 ? '${(details.bitrate! / 1000).round()} kbps' : IkStrings.sourceUnknown}',
                ),
                if (details.note case final note?) ...[
                  const SizedBox(height: 12),
                  Text(note),
                ],
              ],
              if (widget.sourceStatus != null) ...[
                const SizedBox(height: 16),
                widget.sourceStatus!,
              ],
            ],
          ),
        ),
        actions: [
          if (widget.song.platform != PlatformType.local &&
              widget.onQuality != null)
            TextButton(
              onPressed: () {
                Navigator.pop(dialog);
                widget.onQuality!();
              },
              child: const Text(IkStrings.changeQuality),
            ),
          TextButton(
            onPressed: () => Navigator.pop(dialog),
            child: const Text(IkStrings.close),
          ),
        ],
      );
    },
  );

  Widget _cover(BuildContext context, double size) => SingleChildScrollView(
    child: Column(
      children: [
        VideoCover(
          url: widget.song.coverUrl,
          size: size.clamp(120, 350),
          radius: 24,
        ),
        const SizedBox(height: 24),
        Text(
          widget.song.name,
          textAlign: TextAlign.center,
          style: const TextStyle(fontSize: 25, fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 8),
        Text(
          widget.song.artistNames,
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 14,
            color: VideoTheme.secondaryText(context),
          ),
        ),
      ],
    ),
  );
  Widget _compactCover(BuildContext context, double coverSize) => Row(
    children: [
      VideoCover(url: widget.song.coverUrl, size: coverSize, radius: 14),
      const SizedBox(width: 16),
      Expanded(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              widget.song.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w600),
            ),
            Text(
              widget.song.artistNames,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 12),
            ),
          ],
        ),
      ),
    ],
  );
  Duration _targetFor(int i) {
    final timestamp = widget.lyrics[i].timestamp;
    if (!widget.stableLyrics && !_previewLyrics) return timestamp;
    return Duration(
      microseconds: (timestamp - widget.lyricsOffset).inMicroseconds.clamp(
        0,
        widget.duration.inMicroseconds,
      ),
    );
  }

  void _jumpTo(int i) {
    if (widget.alignToDesign) {
      _cancelAutoResume();
      _manualScrollActive = false;
      setState(() => _following = true);
    }
    widget.onSeek(_targetFor(i));
    if (widget.alignToDesign) _follow();
  }

  Widget _lyrics(BuildContext context) {
    final style = widget.refinedLayout ? widget.lyricsPreferences?.value : null;
    final fontFamily = widget.refinedLayout ? _lyricsFontFamily : null;
    final preview = _previewLyrics;
    final active = _active;
    final stable = widget.stableLyrics || preview;
    final scheme = Theme.of(context).colorScheme;
    final accent = VideoTheme.accent(context);
    final (currentColor, otherColor, controlColor) = preview
        ? _stageColors(context, style)
        : (
            style?.currentLineColor ?? accent,
            style?.otherLineColor ?? scheme.onSurface.withValues(alpha: .62),
            null,
          );
    final pendingColor = (controlColor ?? scheme.onSurface).withValues(
      alpha: .66,
    );
    final reduceMotion = ikReduceEffects(context);
    int distance(int i) =>
        !widget.timedLyrics || !_following ? 0 : (i - active).abs().clamp(0, 3);
    Widget lyricGroup(int index, Widget child) => preview
        ? IkLyricStageStyle.depth(
            distance: distance(index),
            reduceMotion: reduceMotion,
            child: child,
          )
        : child;
    final browseTime = IkLyricBrowseScope.of(context);
    Color translationColor(Color base) => widget.refinedLayout
        ? base.withValues(alpha: preview ? base.a * .78 : .72)
        : VideoTheme.secondaryText(context);
    final shadows = style != null && style.shadowOpacity > 0
        ? [
            Shadow(
              color: Colors.black.withValues(alpha: style.shadowOpacity),
              offset: const Offset(0, 2),
              blurRadius: 8,
            ),
          ]
        : null;
    if (widget.lyrics.isEmpty) {
      final empty = Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            widget.lyricsLoading
                ? VideoStrings.loadingLyrics
                : widget.lyricsError ?? VideoStrings.noLyrics,
            style: preview ? TextStyle(color: controlColor) : null,
          ),
          if (widget.lyricsError != null && widget.onLyricsRetry != null)
            TextButton(
              onPressed: widget.onLyricsRetry,
              style: preview
                  ? TextButton.styleFrom(foregroundColor: controlColor)
                  : null,
              child: const Text(VideoStrings.retry),
            ),
        ],
      );
      return Center(
        child: widget.alignToDesign
            ? SingleChildScrollView(child: empty)
            : empty,
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (!widget.timedLyrics)
          Text(
            WindowsMusicStrings.plainLyrics,
            style: TextStyle(fontSize: 12, color: controlColor),
          ),
        Expanded(
          child: Focus(
            key: const ValueKey('windows-lyrics-focus'),
            focusNode: _lyricsFocus,
            onKeyEvent: _keyboard,
            child: Listener(
              onPointerDown: (event) {
                _lyricsFocus.requestFocus();
                if (widget.lyricsAutoResumeDelay != null) {
                  _lyricsPointerStart(event.pointer);
                }
              },
              onPointerUp: widget.lyricsAutoResumeDelay == null
                  ? null
                  : (event) => _lyricsPointerEnd(event.pointer),
              onPointerCancel: widget.lyricsAutoResumeDelay == null
                  ? null
                  : (event) => _lyricsPointerEnd(event.pointer),
              onPointerSignal: (event) {
                if (widget.lyricsAutoResumeDelay == null ||
                    event is PointerScrollEvent) {
                  _pauseFollow();
                }
              },
              child: NotificationListener<ScrollNotification>(
                onNotification: (notification) {
                  if ((notification is UserScrollNotification &&
                          notification.direction != ScrollDirection.idle) ||
                      (notification is ScrollUpdateNotification &&
                          notification.dragDetails != null) ||
                      (widget.lyricsAutoResumeDelay != null &&
                          notification is ScrollStartNotification &&
                          notification.dragDetails != null)) {
                    if (widget.lyricsAutoResumeDelay != null) {
                      _manualScrollActive = true;
                    }
                    _pauseFollow();
                  } else if (notification is ScrollEndNotification &&
                      _manualScrollActive) {
                    _manualScrollActive = false;
                    _scheduleAutoResume();
                  }
                  return false;
                },
                child: Scrollbar(
                  controller: _scroll,
                  thumbVisibility: true,
                  child: _lyricViewport(
                    IkLyricBrowseList(
                      scrollKey: const ValueKey('windows-lyrics-scroll'),
                      controller: _scroll,
                      enabled: widget.timedLyrics && (preview || browseTime),
                      browsing:
                          !_following &&
                          (!preview || browseTime) &&
                          !widget.isLoading &&
                          !widget.lyricsLoading &&
                          widget.lyricsError == null &&
                          widget.duration > Duration.zero,
                      lineKeys: _lineKeys,
                      targetFor: _targetFor,
                      onJump: _jumpTo,
                      color: currentColor,
                      onLineMetricsChanged: preview ? _follow : null,
                      padding: const EdgeInsets.fromLTRB(12, 30, 18, 110),
                      children: [
                        for (var i = 0; i < widget.lyrics.length; i++)
                          InkWell(
                            key: _lineKeys[i],
                            borderRadius: BorderRadius.circular(12),
                            onTap:
                                !preview &&
                                    widget.timedLyrics &&
                                    (!widget.alignToDesign ||
                                        (!widget.isLoading &&
                                            !widget.lyricsLoading &&
                                            widget.duration > Duration.zero))
                                ? () => _jumpTo(i)
                                : null,
                            child: Container(
                              width: widget.refinedLayout
                                  ? double.infinity
                                  : null,
                              padding: const EdgeInsets.symmetric(
                                vertical: 13,
                                horizontal: 6,
                              ),
                              child: lyricGroup(
                                i,
                                Column(
                                  crossAxisAlignment: widget.refinedLayout
                                      ? CrossAxisAlignment.center
                                      : CrossAxisAlignment.start,
                                  children: [
                                    _lyricText(
                                      context,
                                      widget.lyrics[i].text,
                                      active: i == active,
                                      timedIndex: preview && widget.timedLyrics
                                          ? i
                                          : null,
                                      pendingColor: pendingColor,
                                      textAlign: widget.refinedLayout
                                          ? TextAlign.center
                                          : null,
                                      style: TextStyle(
                                        fontFamily: fontFamily,
                                        shadows: shadows,
                                        fontSize: preview
                                            ? _lyricsFontSize *
                                                  const [
                                                    1.0,
                                                    .75,
                                                    .65625,
                                                    .59375,
                                                  ][distance(i)]
                                            : stable
                                            ? _lyricsFontSize
                                            : widget.alignToDesign ||
                                                  widget.refinedLayout
                                            ? _lyricsFontSize *
                                                  (!widget.timedLyrics ||
                                                          i == active
                                                      ? 1
                                                      : 18 / 22)
                                            : 22,
                                        height: preview ? 1.375 : 1.6,
                                        fontWeight: preview
                                            ? const [
                                                FontWeight.w700,
                                                FontWeight.w600,
                                                FontWeight.w500,
                                                FontWeight.w500,
                                              ][distance(i)]
                                            : stable
                                            ? FontWeight.w500
                                            : i == active
                                            ? FontWeight.w600
                                            : FontWeight.w400,
                                        color: i == active
                                            ? currentColor
                                            : otherColor,
                                      ),
                                    ),
                                    if (widget.lyrics[i].hasTranslation &&
                                        (!widget.alignToDesign ||
                                            _showTranslation))
                                      _lyricText(
                                        context,
                                        widget.lyrics[i].translation!,
                                        active: i == active,
                                        textAlign: widget.refinedLayout
                                            ? TextAlign.center
                                            : null,
                                        style: TextStyle(
                                          fontFamily: fontFamily,
                                          shadows: shadows,
                                          fontSize:
                                              widget.alignToDesign ||
                                                  widget.refinedLayout
                                              ? _lyricsFontSize * 13 / 22
                                              : 13,
                                          height: 1.6,
                                          color: translationColor(
                                            i == active
                                                ? currentColor
                                                : otherColor,
                                          ),
                                        ),
                                      ),
                                  ],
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
          ),
        ),
        if (!_following && widget.timedLyrics)
          Align(
            alignment: Alignment.centerRight,
            child: TextButton.icon(
              onPressed: _resumeFollow,
              style: preview
                  ? TextButton.styleFrom(foregroundColor: controlColor)
                  : null,
              icon: const Icon(Icons.my_location_outlined, size: 16),
              label: const Text(WindowsMusicStrings.returnToLyrics),
            ),
          ),
      ],
    );
  }

  Widget _lyricViewport(Widget child) =>
      _previewLyrics ? IkLyricStageStyle.fadeEdges(child) : child;

  Widget _lyricText(
    BuildContext context,
    String text, {
    required bool active,
    required TextStyle style,
    TextAlign? textAlign,
    int? timedIndex,
    Color? pendingColor,
  }) {
    if (timedIndex != null) {
      return Semantics(
        selected: active,
        child: IkTimedLyricText(
          key: ValueKey((widget.song.platform, widget.song.id, timedIndex)),
          line: widget.lyrics[timedIndex],
          position: applyLyricsOffset(widget.position, widget.lyricsOffset),
          nextTimestamp: timedIndex + 1 < widget.lyrics.length
              ? widget.lyrics[timedIndex + 1].timestamp
              : null,
          playing:
              widget.isPlaying &&
              !widget.isLoading &&
              !widget.lyricsLoading &&
              _lyricsVisible,
          speed: widget.playbackSpeed,
          playbackClock: _previewLyrics ? widget.lyricsClock : null,
          playbackSongKey: _previewLyrics ? widget.lyricsClockSongKey : null,
          lyricsOffset: widget.lyricsOffset,
          sessionKey: _previewLyrics ? widget.lyricsClockSessionKey : null,
          estimateUntimedWords: _previewLyrics
              ? widget.estimatedWordPreview
              : true,
          wordPreview: ikWordLyricsPreview,
          renderMode: widget.renderMode,
          trackDuration: widget.duration,
          active: _previewLyrics ? active : null,
          style: style,
          sungColor: _previewLyrics
              ? _stageColors(context, widget.lyricsPreferences?.value).$1
              : style.color!,
          pendingColor: pendingColor!,
          inactiveColor: _previewLyrics
              ? _stageColors(context, widget.lyricsPreferences?.value).$2
              : null,
          textAlign: textAlign ?? TextAlign.center,
        ),
      );
    }
    if (!widget.stableLyrics && !_previewLyrics) {
      return Text(text, style: style, textAlign: textAlign);
    }
    final reduced = ikReduceEffects(context);
    final animatedText = TweenAnimationBuilder<Color?>(
      tween: ColorTween(end: style.color),
      duration: reduced
          ? Duration.zero
          : _previewLyrics
          ? IkLyricStageStyle.lineColorTransition
          : const Duration(milliseconds: 180),
      curve: _previewLyrics ? IkLyricStageStyle.lineColorCurve : Curves.linear,
      builder: (context, color, _) => Text(
        text,
        style: style.copyWith(color: color),
        textAlign: textAlign,
      ),
    );
    return Semantics(selected: active, child: animatedText);
  }
}

/// 从已缓存封面取色，仅用于新版播放器；失败时保留基础主题。
class IkCoverTheme extends StatefulWidget {
  const IkCoverTheme({
    super.key,
    required this.cover,
    required this.child,
    this.preserveChildState = false,
  });
  final ImageProvider? cover;
  final Widget child;
  final bool preserveChildState;

  @override
  State<IkCoverTheme> createState() => _IkCoverThemeState();
}

class _IkCoverThemeState extends State<IkCoverTheme> {
  ColorScheme? _scheme;
  Brightness? _brightness;
  int _generation = 0;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final brightness = Theme.of(context).brightness;
    if (_brightness != brightness) {
      _brightness = brightness;
      unawaited(_load());
    }
  }

  @override
  void didUpdateWidget(IkCoverTheme oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.cover != widget.cover) unawaited(_load());
  }

  Future<void> _load() async {
    final generation = ++_generation;
    _scheme = null;
    final cover = widget.cover;
    if (cover == null) return;
    ColorScheme? scheme;
    try {
      scheme = await ColorScheme.fromImageProvider(
        provider: cover,
        brightness: _brightness!,
      );
    } catch (_) {
      // 封面不可读不阻断播放，也不保留上一首的颜色。
    }
    if (!mounted || generation != _generation) return;
    setState(() => _scheme = scheme);
  }

  @override
  Widget build(BuildContext context) {
    final base = Theme.of(context);
    final scheme = _scheme;
    final palette = base.extension<IkThemeColors>();
    if (palette == null) return widget.child;
    if (scheme == null) {
      // 取色前后保留同一个 Theme，避免重新创建歌词视口、丢失当前滚动位置。
      return widget.preserveChildState
          ? Theme(data: base, child: widget.child)
          : widget.child;
    }
    return Theme(
      data: base.copyWith(
        colorScheme: scheme,
        extensions: [
          ...base.extensions.values.where((value) => value is! IkThemeColors),
          palette.copyWith(
            background: scheme.surface,
            surface: scheme.surfaceContainerLow,
          ),
        ],
      ),
      child: widget.child,
    );
  }
}
