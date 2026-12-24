import '../../../l10n/ik_song_comment_strings.dart';
import '../../../l10n/ik_impulse_strings.dart';

import 'dart:async';
import 'dart:io' show File;
import 'dart:math' as math;
import 'dart:ui' as ui show Gradient;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart' hide RepeatMode;
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart' show SystemUiOverlayStyle;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../features/library/presentation/providers/likes_provider.dart';
import '../../../features/local_music/presentation/providers/local_music_provider.dart';
import '../../../features/player/presentation/providers/lyrics_provider.dart';
import '../../../features/player/presentation/providers/lyrics_offset_provider.dart';
import '../../../features/player/presentation/providers/player_provider.dart';
import '../../../l10n/ik_contextual_error_strings.dart';
import '../../../l10n/ik_lyrics_style_strings.dart';
import '../../../l10n/ik_mobile_playback_strings.dart';
import '../../../l10n/ik_player_alignment_strings.dart';
import '../../../l10n/ik_playback_notice_strings.dart';
import '../../../l10n/ik_strings.dart';
import '../../../l10n/ik_workspace_strings.dart';
import '../../../l10n/video_strings.dart';
import '../../../models/platform_type.dart';
import '../../../models/playlist.dart';
import '../../../models/song.dart';
import '../../../lyrics/models/lyrics_line.dart';
import '../../../lyrics/lyrics_progress.dart';
import '../../ios/ios_ui_capabilities.dart';
import '../../multi_source/multi_source_player.dart';
import '../../playback/video_stream_state.dart';
import '../../ui/video_shell.dart';
import '../../ui/video_theme.dart';
import '../ik_like_action.dart';
import '../ik_artwork_backdrop.dart';
import '../ik_lyrics_style_panel.dart';
import '../ik_lyric_browse_list.dart';
import '../ik_lyrics_frame.dart';
import '../ik_estimated_word_preview.dart';
import '../ik_lyrics_render_mode.dart';
import '../ik_lyric_stage_style.dart';
import '../ik_playback_clock.dart';
import '../ik_playback_progress.dart';
import '../ik_timed_lyric_text.dart';
import '../ik_player_lyrics_style.dart';
import '../ik_quick_effects_button.dart';
import '../ik_song_comments.dart';
import '../ik_user_gain.dart';
import '../ik_windows_preview.dart';
import '../ik_single_font_preview.dart';
import 'ik_mobile_lyric_fonts.dart';
import 'ik_mobile_preview.dart';
import 'ik_mobile_scope.dart';

part 'ik_mobile_gramophone.dart';
part 'ik_mobile_vinyl.dart';

// 本地曲目只在曲库索引中保存封面。按歌曲订阅，避免随播放进度重复查找。
final _localCoverProvider = Provider.autoDispose.family<FileImage?, String>((
  ref,
  id,
) {
  final tracks = ref.watch(localMusicProvider.select((state) => state.tracks));
  final path = tracks.where((track) => track.path == id).firstOrNull?.coverPath;
  return path == null || path.isEmpty ? null : FileImage(File(path));
});

String _songKey(Song song) => '${song.platform.name}:${song.id}';

String _time(Duration value) =>
    '${value.inMinutes}:${(value.inSeconds % 60).toString().padLeft(2, '0')}';

Widget _playbackSafeArea(
  BuildContext context, {
  bool top = true,
  required Widget child,
}) {
  final safeArea = SafeArea(top: top, child: child);
  if (!ikIosUiEnabled) return safeArea;
  final media = MediaQuery.of(context);
  return MediaQuery(
    // 播放控件已有底内边距，iPhone 手势区沿用导航的最多 16px。
    data: media.copyWith(
      padding: media.padding.copyWith(
        bottom: media.padding.bottom.clamp(0.0, 16.0),
      ),
    ),
    child: safeArea,
  );
}

Widget _icon({
  required String label,
  required IconData icon,
  required VoidCallback? onPressed,
  Key? key,
  Color? color,
}) => SizedBox(
  width: 48,
  height: 48,
  child: IconButton(
    key: key,
    tooltip: label,
    onPressed: onPressed,
    color: color,
    icon: Icon(icon),
    style: IconButton.styleFrom(minimumSize: const Size(48, 48)),
  ),
);

class IkMobileMiniPlayer extends ConsumerWidget {
  const IkMobileMiniPlayer({super.key, required this.onOpen, this.onSongMore});

  final VoidCallback onOpen;
  final ValueChanged<Song>? onSongMore;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final player = ref.watch(playerProvider);
    final song = player.currentSong;
    final content = song == null
        ? const SizedBox(width: double.infinity, height: 0)
        : _content(context, ref, player, song);
    if (MediaQuery.disableAnimationsOf(context)) return content;
    return AnimatedSize(
      alignment: Alignment.topCenter,
      duration: const Duration(milliseconds: 200),
      curve: Curves.easeOut,
      child: content,
    );
  }

  Widget _content(
    BuildContext context,
    WidgetRef ref,
    PlayerState player,
    Song song,
  ) {
    final source = ref.watch(sourcePlaybackViewProvider);
    final busy = player.isTransitioning || source.busy;
    final preparing = source.automatic && source.busy;
    final failed =
        !busy && !player.isPlaying && player.error?.isNotEmpty == true;
    final colors = Theme.of(context).colorScheme;
    return Material(
      key: const ValueKey('ik-mobile-mini-player'),
      color: colors.surfaceContainerLow,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
            child: Row(
              children: [
                Expanded(
                  child: InkWell(
                    key: const ValueKey('ik-mobile-mini-open'),
                    onTap: onOpen,
                    borderRadius: BorderRadius.circular(10),
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(minHeight: 48),
                      child: Row(
                        children: [
                          VideoCover(url: song.coverUrl, size: 44, radius: 9),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  song.name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontSize: 14,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                Text(
                                  busy
                                      ? IkMobilePlaybackStrings.preparing
                                      : failed
                                      ? source.automatic
                                            ? source.message
                                            : IkPlaybackNoticeStrings.failed
                                      : song.artistNames,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: failed
                                        ? colors.error
                                        : colors.onSurfaceVariant,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                if (failed)
                  _icon(
                    key: const ValueKey('ik-mobile-mini-details'),
                    label: IkPlaybackNoticeStrings.detailsTitle,
                    icon: Icons.info_outline_rounded,
                    onPressed: () => showIkMobilePlaybackDetails(context),
                  )
                else
                  SizedBox(
                    width: 48,
                    height: 48,
                    child: IconButton(
                      key: const ValueKey('ik-mobile-mini-toggle'),
                      tooltip: preparing
                          ? IkPlaybackNoticeStrings.cancel
                          : busy
                          ? IkMobilePlaybackStrings.preparing
                          : player.isPlaying
                          ? VideoStrings.pause
                          : VideoStrings.play,
                      onPressed: preparing
                          ? ref.read(playerProvider.notifier).pause
                          : busy
                          ? null
                          : ref.read(playerProvider.notifier).togglePlay,
                      icon: busy
                          ? const SizedBox(
                              width: 20,
                              height: 20,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : Icon(
                              player.isPlaying
                                  ? Icons.pause_rounded
                                  : Icons.play_arrow_rounded,
                            ),
                    ),
                  ),
                _icon(
                  key: const ValueKey('ik-mobile-mini-queue'),
                  label: IkStrings.nextUp,
                  icon: Icons.queue_music_rounded,
                  onPressed: () =>
                      showIkMobileQueue(context, onSongMore: onSongMore),
                ),
                if (source.automatic && (preparing || failed))
                  _icon(
                    key: const ValueKey('ik-mobile-mini-next'),
                    label: VideoStrings.nextSong,
                    icon: Icons.skip_next_rounded,
                    onPressed: ikIosUiEnabled
                        ? ref.read(playerProvider.notifier).nextQueueEntry
                        : ref.read(playerProvider.notifier).nextFromControl,
                  ),
              ],
            ),
          ),
          IkPlaybackProgress(
            clock: ref.watch(ikMobilePlaybackClockProvider),
            songKey: _songKey(song),
            fallback: player.position,
            duration: player.duration,
            builder: (position, _) => LinearProgressIndicator(
              value: player.duration > Duration.zero
                  ? (position.inMicroseconds / player.duration.inMicroseconds)
                        .clamp(0.0, 1.0)
                  : 0.0,
              minHeight: 2,
            ),
          ),
        ],
      ),
    );
  }
}

class IkMobilePlayerPage extends ConsumerStatefulWidget {
  const IkMobilePlayerPage({
    super.key,
    required this.onAudio,
    this.onBack,
    this.onLyricsSettings,
    this.onSleepTimer,
    this.onSongMore,
    this.lyricsPreferences,
    this.systemFonts = const [],
  });

  final VoidCallback onAudio;
  final VoidCallback? onBack, onLyricsSettings, onSleepTimer;
  final ValueChanged<Song>? onSongMore;
  final IkPlayerLyricsPreferences? lyricsPreferences;
  final List<String> systemFonts;

  @override
  ConsumerState<IkMobilePlayerPage> createState() => _IkMobilePlayerPageState();
}

class _IkMobilePlayerPageState extends ConsumerState<IkMobilePlayerPage> {
  bool _lyrics = false;
  bool _showTranslation = true;
  int _discSheets = 0;
  IkPlayerLyricsStyle _sessionLyricsStyle = const IkPlayerLyricsStyle();
  late IkMobileLyricFonts _fontLibrary;
  String? _fontIssue;

  IkPlayerLyricsStyle get _savedStyle =>
      widget.lyricsPreferences?.value ?? _sessionLyricsStyle;
  IkPlayerLyricsStyle get _lyricsStyle {
    final style = _savedStyle;
    if (ikFixedFont) {
      return style.copyWith(fontFamily: ikSingleFontFamily);
    }
    final family = _fontLibrary.resolveFamily(style.fontFamily);
    if ((ikAndroidPagePreviewEnabled || ikIosUiEnabled) &&
        family != null &&
        !widget.systemFonts.contains(family) &&
        !_fontLibrary.isReady(family)) {
      return style.copyWith(clearFont: true);
    }
    return family == style.fontFamily
        ? style
        : style.copyWith(fontFamily: family);
  }

  Future<void> _restoreFont() async {
    final family = _fontLibrary.resolveFamily(_savedStyle.fontFamily);
    if ((!ikAndroidPagePreviewEnabled &&
            !ikSingleFontPreview &&
            !ikIosUiEnabled) ||
        family == null ||
        !_fontLibrary.manages(family)) {
      return;
    }
    try {
      await _fontLibrary.ensure(family);
    } catch (_) {
      if (mounted && _savedStyle.fontFamily == family) {
        _fontIssue = IkLyricsStyleStrings.savedFontUnavailable;
      }
    }
    if (mounted &&
        (ikSingleFontPreview ||
            ikIosUiEnabled ||
            _savedStyle.fontFamily == family)) {
      setState(() {});
    }
  }

  @override
  void initState() {
    super.initState();
    _fontLibrary = IkMobileLyricFonts(widget.lyricsPreferences?.box);
    unawaited(_restoreFont());
    widget.lyricsPreferences?.addListener(_styleChanged);
  }

  @override
  void didUpdateWidget(IkMobilePlayerPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.lyricsPreferences != oldWidget.lyricsPreferences) {
      oldWidget.lyricsPreferences?.removeListener(_styleChanged);
      widget.lyricsPreferences?.addListener(_styleChanged);
      _fontLibrary = IkMobileLyricFonts(widget.lyricsPreferences?.box);
      unawaited(_restoreFont());
    }
  }

  void _styleChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    widget.lyricsPreferences?.removeListener(_styleChanged);
    super.dispose();
  }

  // 底部面板挂在根导航器，内层播放页的路由仍可能显示为当前页。
  Future<void> _withDiscCovered(Future<void> Function() open) async {
    if (IkMobileScope.of(context)?.compactDetails != true) return open();
    setState(() => _discSheets++);
    try {
      await open();
    } finally {
      if (mounted) setState(() => _discSheets--);
    }
  }

  Future<void> _editLyricsStyle() {
    final stage = IkMobileScope.of(context)?.refinedPages == true;
    final pageColors = Theme.of(context).colorScheme;
    final pageAccent = VideoTheme.textAccent(context);
    var saving = false;
    final fontsEnabled =
        (ikAndroidPagePreviewEnabled || ikIosUiEnabled) && stage;
    String? issue = _fontIssue;
    return _showSheet(
      context,
      sheetKey: 'ik-mobile-lyrics-style-sheet',
      closeKey: 'ik-mobile-lyrics-style-close',
      title: const Text(IkLyricsStyleStrings.style),
      child: StatefulBuilder(
        builder: (context, update) {
          Future<void> write(
            IkPlayerLyricsStyle value, {
            bool reset = false,
          }) async {
            if (saving) return;
            update(() {
              saving = true;
              issue = null;
            });
            try {
              final preferences = widget.lyricsPreferences;
              if (preferences == null) {
                if (mounted) setState(() => _sessionLyricsStyle = value);
              } else if (reset) {
                await preferences.reset();
              } else {
                await preferences.save(value);
              }
            } catch (_) {
              issue = IkLyricsStyleStrings.saveFailed;
            } finally {
              if (context.mounted) update(() => saving = false);
            }
          }

          final style = _lyricsStyle;
          final colors = Theme.of(context).colorScheme;
          final fontLabels = fontsEnabled
              ? _fontLibrary.labels
              : const <String, String>{};
          Future<void> selectFont(
            String? family, {
            bool importFile = false,
          }) async {
            if (saving) return;
            update(() {
              saving = true;
              issue = null;
            });
            try {
              if (importFile) {
                family = await _fontLibrary.pick();
                if (family == null) return;
              } else if (family != null && _fontLibrary.manages(family)) {
                await _fontLibrary.ensure(family);
              }
              if (!mounted || !context.mounted) return;
              final selected = _savedStyle.copyWith(
                fontFamily: family,
                clearFont: family == null,
              );
              final preferences = widget.lyricsPreferences;
              if (preferences == null) {
                setState(() => _sessionLyricsStyle = selected);
              } else {
                await preferences.save(selected);
              }
              _fontIssue = null;
            } on FormatException catch (e) {
              issue = e.message;
            } catch (_) {
              issue = IkLyricsStyleStrings.fontLoadSaveFailed;
            } finally {
              if (context.mounted) update(() => saving = false);
            }
          }

          return ListView(
            key: const ValueKey('ik-mobile-lyrics-style-scroll'),
            padding: const EdgeInsets.all(12),
            children: [
              SwitchListTile(
                key: const ValueKey('ik-mobile-lyrics-translation'),
                title: const Text(IkMobilePlaybackStrings.showTranslation),
                value: _showTranslation,
                onChanged: (value) {
                  setState(() => _showTranslation = value);
                  update(() {});
                },
              ),
              IkLyricsStylePanel.mobile(
                timingControl: const IkLyricsTimingControl(),
                wordPreviewControl: ikWordLyricsPreview
                    ? const IkLyricsRenderModeControl()
                    : null,
                title: IkLyricsStyleStrings.player,
                systemFonts: [...widget.systemFonts, ...fontLabels.keys],
                fontLabels: fontLabels,
                loadFontSample: fontsEnabled ? _fontLibrary.ensure : null,
                compactMobileColors: fontsEnabled,
                currentFontLabel: fontsEnabled
                    ? fontLabels[style.fontFamily] ??
                          style.fontFamily ??
                          IkLyricsStyleStrings.inheritFont
                    : null,
                onImportFont: fontsEnabled && widget.lyricsPreferences != null
                    ? () => selectFont(null, importFile: true)
                    : null,
                fontFamily: style.fontFamily,
                fontSize: style.fontSize ?? 22,
                backgroundColor:
                    style.backgroundColor ??
                    (stage ? pageColors.surface : colors.surface),
                currentLineColor: stage
                    ? IkLyricStageStyle.activeColor(
                        style.currentLineColor ??
                            (style.backgroundColor == null ? pageAccent : null),
                        style.backgroundColor ?? pageColors.surface,
                      )
                    : style.currentLineColor ??
                          (style.backgroundColor == null
                              ? VideoTheme.textAccent(context)
                              : colors.primary),
                otherLineColor: stage
                    ? IkLyricStageStyle.otherColor(
                        style.otherLineColor,
                        style.backgroundColor ?? pageColors.surface,
                      )
                    : style.otherLineColor ??
                          colors.onSurface.withValues(alpha: .62),
                shadowOpacity: style.shadowOpacity,
                busy: saving,
                issue: issue,
                onFontFamily: fontsEnabled
                    ? selectFont
                    : (value) => write(
                        style.copyWith(
                          fontFamily: value,
                          clearFont: value == null,
                        ),
                      ),
                onFontSize: (value) => write(style.copyWith(fontSize: value)),
                onBackgroundColor: (value) =>
                    write(style.copyWith(backgroundColor: value)),
                onCurrentLineColor: (value) =>
                    write(style.copyWith(currentLineColor: value)),
                onOtherLineColor: (value) =>
                    write(style.copyWith(otherLineColor: value)),
                onShadowOpacity: (value) =>
                    write(style.copyWith(shadowOpacity: value)),
                onReset: () => write(const IkPlayerLyricsStyle(), reset: true),
              ),
            ],
          );
        },
      ),
    );
  }

  void _mode() {
    final player = ref.read(playerProvider);
    final notifier = ref.read(playerProvider.notifier);
    if (player.isShuffle) {
      notifier.toggleShuffle();
    } else if (player.repeatMode == RepeatMode.one) {
      notifier.cycleRepeatMode();
      notifier.toggleShuffle();
    } else {
      notifier.cycleRepeatMode();
    }
  }

  Future<void> _quickEffects() async {
    final showSettings = await _showSheet<bool>(
      context,
      sheetKey: 'ik-mobile-effects-sheet',
      closeKey: 'ik-mobile-effects-close',
      title: const Text(IkImpulseStrings.quickEffects),
      fitContent: true,
      child: Builder(
        builder: (context) => ikMobileQuickEffects(
          onAudioSettings: () => Navigator.pop(context, true),
        ),
      ),
    );
    if (showSettings == true && mounted) widget.onAudio();
  }

  Future<void> _more(Song song) {
    final refined = IkMobileScope.of(context)?.refinedPages == true;
    final quickEffects =
        refined && (ikAndroidPagePreviewEnabled || ikIosUiEnabled);
    return _showSheet(
      context,
      sheetKey: 'ik-mobile-player-more-sheet',
      closeKey: 'ik-mobile-player-more-close',
      title: const Text(IkStrings.more),
      fitContent: refined,
      child: Consumer(
        builder: (context, ref, _) {
          final gain = ref.watch(ikUserGainProvider);
          final current = ref.watch(playerProvider).currentSong;
          final sameSong =
              current != null && _songKey(current) == _songKey(song);
          void open(VoidCallback callback) {
            Navigator.pop(context);
            callback();
          }

          return ListView(
            key: const ValueKey('ik-mobile-player-more-scroll'),
            shrinkWrap: refined,
            padding: EdgeInsets.fromLTRB(16, 4, 16, refined ? 8 : 16),
            children: [
              if (!refined) Text(IkMobilePlaybackStrings.volume(gain.gain)),
              Row(
                children: [
                  _icon(
                    key: const ValueKey('ik-mobile-player-mute'),
                    label: gain.gain == 0
                        ? IkMobilePlaybackStrings.unmute
                        : IkMobilePlaybackStrings.mute,
                    icon: gain.gain == 0
                        ? Icons.volume_off_outlined
                        : Icons.volume_up_outlined,
                    onPressed: ref.read(ikUserGainProvider.notifier).toggleMute,
                  ),
                  Expanded(
                    child: Semantics(
                      label: refined ? IkWorkspaceStrings.volume : null,
                      child: Slider(
                        key: const ValueKey('ik-mobile-player-volume'),
                        value: gain.gain,
                        label: refined ? '${(gain.gain * 100).round()}%' : null,
                        showValueIndicator: refined
                            ? ShowValueIndicator.onlyForContinuous
                            : null,
                        semanticFormatterCallback: (value) =>
                            '${(value * 100).round()}%',
                        onChanged: ref
                            .read(ikUserGainProvider.notifier)
                            .setGain,
                      ),
                    ),
                  ),
                ],
              ),
              if (gain.error != null) Text(gain.error!),
              if (!quickEffects)
                ListTile(
                  minTileHeight: refined ? 48 : 56,
                  leading: const Icon(Icons.tune_rounded),
                  title: const Text(IkMobilePlaybackStrings.audio),
                  onTap: () => open(widget.onAudio),
                ),
              ListTile(
                minTileHeight: refined ? 48 : 56,
                leading: const Icon(Icons.bedtime_outlined),
                title: const Text(IkStrings.sleep),
                onTap: () => open(widget.onSleepTimer ?? widget.onAudio),
              ),
              if (widget.onLyricsSettings != null)
                ListTile(
                  minTileHeight: refined ? 48 : 56,
                  leading: const Icon(Icons.subtitles_outlined),
                  title: Text(
                    ikIosUiEnabled
                        ? IkStrings.floating
                        : IkMobilePlaybackStrings.floatingLyrics,
                  ),
                  onTap: () => open(widget.onLyricsSettings!),
                ),
              if (!_lyrics || !refined)
                ListTile(
                  minTileHeight: refined ? 48 : 56,
                  leading: const Icon(Icons.palette_outlined),
                  title: const Text(IkLyricsStyleStrings.style),
                  onTap: () => open(() => _withDiscCovered(_editLyricsStyle)),
                ),
              ListTile(
                minTileHeight: refined ? 48 : 56,
                leading: const Icon(Icons.info_outline_rounded),
                title: const Text(IkMobilePlaybackStrings.sourceDetails),
                enabled: sameSong,
                onTap: sameSong
                    ? () => open(
                        () => _withDiscCovered(
                          () => showIkMobilePlaybackDetails(this.context),
                        ),
                      )
                    : null,
              ),
              if (widget.onSongMore != null)
                ListTile(
                  minTileHeight: refined ? 48 : 56,
                  leading: const Icon(Icons.more_horiz_rounded),
                  title: const Text(IkMobilePlaybackStrings.songActions),
                  enabled: sameSong,
                  onTap: sameSong
                      ? () => open(() => widget.onSongMore!(song))
                      : null,
                ),
            ],
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final player = ref.watch(playerProvider);
    final song = player.currentSong;
    final source = ref.watch(sourcePlaybackViewProvider);
    final notifier = ref.read(playerProvider.notifier);
    final busy = player.isTransitioning || source.busy;
    final preparing = source.automatic && source.busy;
    final playbackNotice = busy
        ? IkMobilePlaybackStrings.preparing
        : player.error == null
        ? null
        : source.automatic
        ? source.message
        : IkPlaybackNoticeStrings.failed;
    final mobileScope = IkMobileScope.of(context);
    final discEnabled = mobileScope?.compactDetails == true;
    final refined = mobileScope?.refinedPages == true;
    final vinylEnabled = discEnabled && ref.watch(ikMobileVinylPlayerProvider);
    final lyricClock =
        TickerMode.valuesOf(context).enabled &&
            Visibility.of(context) &&
            (ModalRoute.isCurrentOf(context) ?? true)
        ? ref.watch(ikMobilePlaybackClockProvider)
        : null;
    final renderMode = ikWordLyricsPreview
        ? ref.watch(ikLyricsRenderModeProvider)
        : null;
    final estimatedWordPreview = renderMode == IkLyricsRenderMode.estimated;
    final lyricFrame = lyricClock != null && (_lyrics || vinylEnabled)
        ? ref.watch(
            ikLyricsFrameProvider.select(
              (frame) => (
                index: frame.index,
                ready: frame.ready,
                pendingSeek: frame.pendingSeek,
                motionEnabled: frame.motionEnabled,
                usesPlayerPosition: frame.usesPlayerPosition,
                offset: frame.offset,
                sessionKey: frame.sessionKey,
              ),
            ),
          )
        : null;
    final Duration lyricOffset =
        lyricFrame?.offset ?? ref.watch<Duration>(lyricsOffsetProvider);
    final lyricPosition =
        lyricFrame?.ready == true && !lyricFrame!.usesPlayerPosition
        ? applyLyricsOffset(
            lyricClock!.snapshot.positionAt(lyricClock.elapsed),
            lyricOffset,
          )
        : applyLyricsOffset(player.position, lyricOffset);
    final lyricsState = _lyrics || ((vinylEnabled || refined) && song != null)
        ? ref.watch(lyricsProvider)
        : null;
    final gramophoneEnabled =
        discEnabled && ref.watch(ikMobileGramophoneProvider);
    final gramophonePage = gramophoneEnabled && !vinylEnabled && !_lyrics;
    final localCover =
        song != null &&
            song.platform == PlatformType.local &&
            (song.coverUrl == null || song.coverUrl!.isEmpty)
        ? ref.watch(_localCoverProvider(song.id))
        : null;
    final coverImage =
        localCover ??
        VideoCover.imageProvider(
          song?.coverUrl,
          neteaseCompatibility: const bool.fromEnvironment(
            'IK_COVER_THUMBNAIL_PREVIEW',
          ),
        );
    final colors = Theme.of(context).colorScheme;
    final lyricStage = refined && _lyrics && song != null;
    final customStage = lyricStage && _lyricsStyle.backgroundColor != null;
    final stageInk = IkLyricStageStyle.activeColor(
      null,
      _lyricsStyle.backgroundColor ?? colors.surface,
    );
    final liked =
        song != null &&
        ref
            .watch(likesProvider)
            .songs
            .any((entry) => _songKey(entry) == _songKey(song));
    final likeAction = ref.watch(ikLikeActionProvider);
    final size = MediaQuery.sizeOf(context);
    final quickControls =
        refined && (ikAndroidPagePreviewEnabled || ikIosUiEnabled);
    final likeButton = _icon(
      key: const ValueKey('ik-mobile-player-like'),
      label: liked ? VideoStrings.unlike : VideoStrings.like,
      icon: liked ? Icons.favorite : Icons.favorite_border,
      color: liked ? VideoTheme.textAccent(context) : null,
      onPressed: song == null || likeAction.busy
          ? null
          : () => ref.read(ikLikeActionProvider.notifier).toggle(song),
    );
    final (repeatLabel, repeatIcon) = switch (player.repeatMode) {
      RepeatMode.off => (
        VideoStrings.sequential,
        quickControls ? Icons.playlist_play_rounded : Icons.repeat_rounded,
      ),
      RepeatMode.all => (VideoStrings.repeatAll, Icons.repeat_rounded),
      RepeatMode.one => (VideoStrings.repeatOne, Icons.repeat_one_rounded),
    };
    final modeButton = _icon(
      key: const ValueKey('ik-mobile-player-mode'),
      label: !player.isShuffle
          ? repeatLabel
          : quickControls && player.repeatMode != RepeatMode.off
          ? '${VideoStrings.shuffle} · $repeatLabel'
          : VideoStrings.shuffle,
      icon: player.isShuffle ? Icons.shuffle_rounded : repeatIcon,
      onPressed: _mode,
    );
    final queueButton = _icon(
      key: const ValueKey('ik-mobile-player-queue'),
      label: IkStrings.nextUp,
      icon: Icons.queue_music_rounded,
      onPressed: () => _withDiscCovered(
        () => showIkMobileQueue(context, onSongMore: widget.onSongMore),
      ),
    );
    final usableHeight = size.height - MediaQuery.paddingOf(context).vertical;
    final edgeSpace = refined && size.height > size.width
        ? ((usableHeight - 620) / 15).clamp(0.0, 8.0)
        : 0.0;
    final content = _playbackSafeArea(
      context,
      child: Column(
        children: [
          Padding(
            padding: EdgeInsets.fromLTRB(8, edgeSpace, 8, 0),
            child: Row(
              children: [
                _icon(
                  key: const ValueKey('ik-mobile-player-close'),
                  label: IkMobilePlaybackStrings.collapse,
                  icon: Icons.keyboard_arrow_down_rounded,
                  onPressed: widget.onBack ?? () => Navigator.maybePop(context),
                ),
                Expanded(
                  child: lyricStage
                      ? Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              song.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                color: stageInk,
                                fontSize: 15,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            Text(
                              song.artistNames,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                color: stageInk.withValues(alpha: .72),
                                fontSize: 12,
                              ),
                            ),
                          ],
                        )
                      : const Text(
                          IkMobilePlaybackStrings.nowPlaying,
                          textAlign: TextAlign.center,
                        ),
                ),
                if (lyricStage)
                  _icon(
                    key: const ValueKey('ik-mobile-lyrics-style-toggle'),
                    label: IkLyricsStyleStrings.style,
                    icon: Icons.tune_rounded,
                    onPressed: () => _withDiscCovered(_editLyricsStyle),
                  ),
                if (!quickControls || song == null)
                  _icon(
                    key: const ValueKey('ik-mobile-player-more'),
                    label: IkStrings.more,
                    icon: Icons.more_horiz_rounded,
                    onPressed: song == null
                        ? null
                        : () => _withDiscCovered(() => _more(song)),
                  )
                else if (!lyricStage)
                  const SizedBox.square(dimension: 48),
              ],
            ),
          ),
          if (song == null)
            const Expanded(child: Center(child: Text(VideoStrings.chooseSong)))
          else ...[
            Flexible(
              fit: gramophonePage && !refined ? FlexFit.loose : FlexFit.tight,
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final compact =
                      constraints.maxHeight <
                      MediaQuery.textScalerOf(context).scale(240);
                  final coverSize = math.min(
                    math.min(320.0, constraints.maxWidth - 48),
                    math.max(96.0, constraints.maxHeight * .62),
                  );
                  final discSize = compact
                      ? 96.0
                      : math.min(200.0, constraints.maxWidth * .54);
                  final cover = gramophonePage
                      ? _MobilePlayerDisc.gramophone(
                          key: ValueKey(_songKey(song)),
                          cover: coverImage,
                          size:
                              constraints.maxWidth > constraints.maxHeight &&
                                  compact
                              ? (refined ? 136 : 166)
                              : math.min(
                                  refined ? 236.0 : 284.0,
                                  constraints.maxWidth * (refined ? .60 : .735),
                                ),
                          playing:
                              player.isPlaying && !busy && _discSheets == 0,
                          armLowered: player.isPlaying && !busy,
                          covered: _discSheets != 0,
                        )
                      : discEnabled
                      ? SizedBox.square(
                          key: const ValueKey('ik-mobile-player-cover'),
                          dimension: discSize,
                          child: _MobilePlayerDisc(
                            key: ValueKey(_songKey(song)),
                            cover: coverImage,
                            size: discSize,
                            playing:
                                player.isPlaying && !busy && _discSheets == 0,
                          ),
                        )
                      : VideoCover(
                          key: const ValueKey('ik-mobile-player-cover'),
                          image: coverImage,
                          size: compact ? 96 : coverSize,
                          radius: compact ? 12 : 20,
                        );
                  final metadata = Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              song.name,
                              key: gramophonePage
                                  ? const ValueKey('ik-mobile-gramophone-title')
                                  : null,
                              maxLines:
                                  refined ||
                                      (compact &&
                                          !gramophonePage &&
                                          !vinylEnabled)
                                  ? 2
                                  : null,
                              overflow:
                                  refined ||
                                      (compact &&
                                          !gramophonePage &&
                                          !vinylEnabled)
                                  ? TextOverflow.ellipsis
                                  : null,
                              style: const TextStyle(
                                fontSize: 22,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              song.artistNames,
                              maxLines: refined
                                  ? 1
                                  : !gramophonePage &&
                                        !vinylEnabled &&
                                        compact &&
                                        constraints.maxWidth < 500
                                  ? 1
                                  : !gramophonePage && !vinylEnabled && compact
                                  ? 2
                                  : null,
                              overflow:
                                  refined ||
                                      (compact &&
                                          !gramophonePage &&
                                          !vinylEnabled)
                                  ? TextOverflow.ellipsis
                                  : null,
                              style: TextStyle(
                                fontSize: 15,
                                color: colors.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ),
                      likeButton,
                    ],
                  );
                  if ((vinylEnabled || (refined && gramophonePage)) &&
                      !_lyrics) {
                    return _MobileVinylBody(
                      bounds: constraints,
                      artworkAspectRatio: gramophonePage
                          ? _artSize.aspectRatio
                          : 1 / 1.2,
                      artwork: (diameter) => gramophonePage
                          ? _MobilePlayerDisc.gramophone(
                              key: ValueKey(_songKey(song)),
                              cover: coverImage,
                              size: diameter,
                              playing:
                                  player.isPlaying && !busy && _discSheets == 0,
                              armLowered: player.isPlaying && !busy,
                              covered: _discSheets != 0,
                            )
                          : _MobilePlayerDisc.vinyl(
                              key: ValueKey(_songKey(song)),
                              cover: coverImage,
                              size: diameter,
                              playing:
                                  player.isPlaying && !busy && _discSheets == 0,
                              armLowered: player.isPlaying && !busy,
                              covered: _discSheets != 0,
                            ),
                      metadata: metadata,
                      lyrics: lyricsState!,
                      position: lyricPosition,
                      trackDuration: player.duration,
                      estimatedWordPreview: estimatedWordPreview,
                      renderMode: renderMode,
                      activeIndex: lyricFrame?.ready == true
                          ? lyricFrame!.index
                          : null,
                      playbackClock: lyricClock,
                      playbackSongKey: _songKey(song),
                      playbackSessionKey: lyricFrame?.sessionKey,
                      lyricsOffset: lyricOffset,
                      playing: player.isPlaying && !busy,
                      speed: player.playbackSpeed,
                      lyricStyle: _lyricsStyle,
                      showTranslation: _showTranslation,
                      onLyrics: () => setState(() => _lyrics = true),
                      onRetry: () => ref.invalidate(lyricsProvider),
                      likeIssue: likeAction.issue,
                      playbackNotice: playbackNotice,
                      onDetails: () => _withDiscCovered(
                        () => showIkMobilePlaybackDetails(context),
                      ),
                    );
                  }
                  final returnToCover = TextButton.icon(
                    key: const ValueKey('ik-mobile-player-show-cover'),
                    style: TextButton.styleFrom(
                      minimumSize: const Size(48, 48),
                    ),
                    onPressed: () => setState(() => _lyrics = false),
                    icon: const Icon(Icons.album_outlined),
                    label: const Text(IkMobilePlaybackStrings.returnToCover),
                  );
                  return _lyrics
                      ? GestureDetector(
                          behavior: HitTestBehavior.translucent,
                          onTap: refined
                              ? () => setState(() => _lyrics = false)
                              : null,
                          child: Column(
                            children: [
                              if (!refined) returnToCover,
                              Expanded(
                                child: lyricsState?.hasError == true
                                    ? SingleChildScrollView(
                                        padding: const EdgeInsets.all(20),
                                        child: Column(
                                          children: [
                                            const Text(
                                              VideoStrings.lyricsRetry,
                                            ),
                                            TextButton(
                                              key: const ValueKey(
                                                'ik-mobile-lyrics-retry',
                                              ),
                                              style: TextButton.styleFrom(
                                                minimumSize: const Size(48, 48),
                                              ),
                                              onPressed: () => ref.invalidate(
                                                lyricsProvider,
                                              ),
                                              child: const Text(
                                                IkMobilePlaybackStrings
                                                    .retryLyrics,
                                              ),
                                            ),
                                          ],
                                        ),
                                      )
                                    : lyricsState?.isLoading == true
                                    ? const Center(
                                        child: Text(VideoStrings.loadingLyrics),
                                      )
                                    : _MobileLyrics(
                                        key: ValueKey(
                                          'ik-mobile-lyrics-${_songKey(song)}',
                                        ),
                                        document: lyricsState?.asData?.value,
                                        position: lyricPosition,
                                        duration: player.duration,
                                        estimatedWordPreview:
                                            estimatedWordPreview,
                                        renderMode: renderMode,
                                        busy: busy,
                                        playing: player.isPlaying && !busy,
                                        speed: player.playbackSpeed,
                                        playbackClock: lyricClock,
                                        playbackSongKey: _songKey(song),
                                        playbackSessionKey:
                                            lyricFrame?.sessionKey,
                                        lyricsOffset: lyricOffset,
                                        activeLyricIndex:
                                            lyricFrame?.ready == true
                                            ? lyricFrame!.index
                                            : null,
                                        refined: refined,
                                        style: _lyricsStyle,
                                        showTranslation: _showTranslation,
                                        browseTime: ref.watch(
                                          ikPlayerLyricBrowseTimeProvider,
                                        ),
                                        onSeek: notifier.seek,
                                        onReturn: refined
                                            ? () => setState(
                                                () => _lyrics = false,
                                              )
                                            : null,
                                      ),
                              ),
                            ],
                          ),
                        )
                      : SingleChildScrollView(
                          key: const ValueKey('ik-mobile-player-content'),
                          padding: gramophonePage
                              ? const EdgeInsets.fromLTRB(20, 12, 20, 8)
                              : compact
                              ? const EdgeInsets.fromLTRB(16, 4, 16, 8)
                              : const EdgeInsets.fromLTRB(16, 8, 16, 8),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              if (gramophonePage) ...[
                                if (compact && constraints.maxWidth >= 500)
                                  Row(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.center,
                                    children: [
                                      cover,
                                      const SizedBox(width: 20),
                                      Expanded(child: metadata),
                                    ],
                                  )
                                else ...[
                                  Center(child: cover),
                                  SizedBox(height: refined ? 10 : 16),
                                  metadata,
                                ],
                              ] else if (!compact) ...[
                                if (discEnabled)
                                  SizedBox(
                                    height: math.max(
                                      discSize,
                                      constraints.maxHeight * .65,
                                    ),
                                    child: Align(
                                      alignment: const Alignment(0, .18),
                                      child: cover,
                                    ),
                                  )
                                else
                                  Center(child: cover),
                                const SizedBox(height: 12),
                                metadata,
                              ] else if (constraints.maxWidth >= 500)
                                Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    cover,
                                    const SizedBox(width: 20),
                                    Expanded(child: metadata),
                                  ],
                                )
                              else
                                metadata,
                              if (likeAction.issue != null)
                                Text(likeAction.issue!),
                              TextButton.icon(
                                key: const ValueKey(
                                  'ik-mobile-player-show-lyrics',
                                ),
                                style: TextButton.styleFrom(
                                  minimumSize: const Size(48, 48),
                                ),
                                onPressed: () => setState(() => _lyrics = true),
                                icon: const Icon(Icons.lyrics_outlined),
                                label: const Text(
                                  IkMobilePlaybackStrings.showLyrics,
                                ),
                              ),
                              if (playbackNotice != null)
                                TextButton.icon(
                                  key: const ValueKey(
                                    'ik-mobile-player-details',
                                  ),
                                  style: TextButton.styleFrom(
                                    minimumSize: const Size(48, 48),
                                  ),
                                  onPressed: () => _withDiscCovered(
                                    () => showIkMobilePlaybackDetails(context),
                                  ),
                                  icon: const Icon(Icons.info_outline_rounded),
                                  label: Text(playbackNotice),
                                ),
                            ],
                          ),
                        );
                },
              ),
            ),
            Padding(
              padding: EdgeInsets.fromLTRB(
                16,
                4,
                16,
                (vinylEnabled ? 16 : 8) + edgeSpace,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IkPlaybackProgress(
                    clock: lyricClock,
                    songKey: _songKey(song),
                    fallback: player.position,
                    duration: player.duration,
                    sliderKey: const ValueKey('ik-mobile-player-seek'),
                    semanticFormatter: (value) =>
                        _time(Duration(milliseconds: value.round())),
                    onSeek: busy || player.duration <= Duration.zero
                        ? null
                        : notifier.seek,
                    builder: (position, slider) => Row(
                      children: [
                        Text(
                          _time(position),
                          style: const TextStyle(fontSize: 12),
                        ),
                        Expanded(child: slider),
                        Text(
                          _time(player.duration),
                          style: const TextStyle(fontSize: 12),
                        ),
                      ],
                    ),
                  ),
                  if (gramophonePage && !refined)
                    SizedBox(
                      height: ((MediaQuery.sizeOf(context).height - 580) * .22)
                          .clamp(0.0, 80.0),
                    ),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      modeButton,
                      _icon(
                        key: const ValueKey('ik-mobile-player-previous'),
                        label: VideoStrings.previousSong,
                        icon: Icons.skip_previous_rounded,
                        onPressed: ikIosUiEnabled
                            ? notifier.previousQueueEntry
                            : notifier.previousFromControl,
                      ),
                      SizedBox(
                        width: 56,
                        height: 56,
                        child: IconButton.filled(
                          key: const ValueKey('ik-mobile-player-toggle'),
                          style: customStage
                              ? IconButton.styleFrom(
                                  backgroundColor: stageInk,
                                  foregroundColor: _lyricsStyle.backgroundColor,
                                )
                              : null,
                          tooltip: preparing
                              ? IkPlaybackNoticeStrings.cancel
                              : busy
                              ? IkMobilePlaybackStrings.preparing
                              : player.isPlaying
                              ? VideoStrings.pause
                              : VideoStrings.play,
                          onPressed: preparing
                              ? notifier.pause
                              : busy
                              ? null
                              : notifier.togglePlay,
                          icon: busy
                              ? SizedBox(
                                  width: 24,
                                  height: 24,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: preparing ? colors.onPrimary : null,
                                  ),
                                )
                              : Icon(
                                  player.isPlaying
                                      ? Icons.pause_rounded
                                      : Icons.play_arrow_rounded,
                                  size: 32,
                                ),
                        ),
                      ),
                      _icon(
                        key: const ValueKey('ik-mobile-player-next'),
                        label: VideoStrings.nextSong,
                        icon: Icons.skip_next_rounded,
                        onPressed: ikIosUiEnabled
                            ? notifier.nextQueueEntry
                            : notifier.nextFromControl,
                      ),
                      queueButton,
                    ],
                  ),
                  if (quickControls) ...[
                    SizedBox(height: size.height > size.width ? 16 : 8),
                    Row(
                      key: const ValueKey('ik-mobile-player-shortcuts'),
                      mainAxisAlignment: MainAxisAlignment.spaceAround,
                      children: [
                        IconButton(
                          key: const ValueKey('ik-mobile-player-comments'),
                          tooltip: IkSongCommentStrings.title,
                          icon: const IkSongCommentIcon(),
                          style: IconButton.styleFrom(
                            minimumSize: const Size.square(48),
                          ),
                          onPressed: () => _withDiscCovered(
                            () =>
                                showIkSongComments(context, song, mobile: true),
                          ),
                        ),
                        _icon(
                          key: const ValueKey('ik-mobile-player-effects'),
                          label: IkImpulseStrings.effects,
                          icon: Icons.graphic_eq_rounded,
                          onPressed: () => _withDiscCovered(_quickEffects),
                        ),
                        _icon(
                          key: const ValueKey('ik-mobile-player-more'),
                          label: IkStrings.more,
                          icon: Icons.more_horiz_rounded,
                          onPressed: () => _withDiscCovered(() => _more(song)),
                        ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          ],
        ],
      ),
    );
    final theme = Theme.of(context);
    return Scaffold(
      key: const ValueKey('ik-mobile-player-page'),
      body: customStage
          ? AnnotatedRegion<SystemUiOverlayStyle>(
              value:
                  (ThemeData.estimateBrightnessForColor(stageInk) ==
                              Brightness.light
                          ? SystemUiOverlayStyle.light
                          : SystemUiOverlayStyle.dark)
                      .copyWith(
                        statusBarColor: Colors.transparent,
                        systemNavigationBarColor: Colors.transparent,
                      ),
              child: DecoratedBox(
                decoration: BoxDecoration(color: _lyricsStyle.backgroundColor),
                child: Theme(
                  data: theme.copyWith(
                    colorScheme: colors.copyWith(
                      primary: stageInk,
                      onSurface: stageInk,
                      onSurfaceVariant: stageInk,
                    ),
                    iconButtonTheme: IconButtonThemeData(
                      style: IconButton.styleFrom(foregroundColor: stageInk),
                    ),
                    sliderTheme: theme.sliderTheme.copyWith(
                      activeTrackColor: stageInk,
                      thumbColor: stageInk,
                      inactiveTrackColor: stageInk.withValues(alpha: .28),
                    ),
                  ),
                  child: DefaultTextStyle.merge(
                    style: TextStyle(color: stageInk),
                    child: content,
                  ),
                ),
              ),
            )
          : IkArtworkBackdrop.palette(
              cover: coverImage,
              identity: song == null
                  ? ''
                  : '${_songKey(song)}:${localCover?.file.path ?? song.coverUrl ?? ''}',
              enabled: _lyricsStyle.backgroundColor == null,
              child: Builder(
                builder: (context) {
                  final accent = IkArtworkBackdrop.accentScheme(context);
                  return Theme(
                    data: accent == null
                        ? theme
                        : theme.copyWith(
                            colorScheme: colors.copyWith(
                              primary: accent.primary,
                              onPrimary: accent.onPrimary,
                            ),
                            sliderTheme: theme.sliderTheme.copyWith(
                              activeTrackColor: accent.primary,
                              thumbColor: accent.primary,
                              inactiveTrackColor: accent.primary.withValues(
                                alpha: .24,
                              ),
                            ),
                          ),
                    child: content,
                  );
                },
              ),
            ),
    );
  }
}

class _MobilePlayerDisc extends StatefulWidget {
  const _MobilePlayerDisc({
    super.key,
    required this.cover,
    required this.size,
    required this.playing,
  }) : armLowered = null,
       vinyl = false,
       covered = false;

  const _MobilePlayerDisc.gramophone({
    super.key,
    required this.cover,
    required this.size,
    required this.playing,
    required this.armLowered,
    required this.covered,
  }) : vinyl = false;

  const _MobilePlayerDisc.vinyl({
    super.key,
    required this.cover,
    required this.size,
    required this.playing,
    required this.armLowered,
    required this.covered,
  }) : vinyl = true;

  final ImageProvider? cover;
  final double size;
  final bool playing;
  final bool? armLowered;
  final bool covered;
  final bool vinyl;

  @override
  State<_MobilePlayerDisc> createState() => _MobilePlayerDiscState();
}

class _MobilePlayerDiscState extends State<_MobilePlayerDisc>
    with SingleTickerProviderStateMixin {
  late final _rotation = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 24),
  );
  bool _motionAllowed = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _motionAllowed =
        !MediaQuery.disableAnimationsOf(context) &&
        TickerMode.valuesOf(context).enabled &&
        (ModalRoute.isCurrentOf(context) ?? true);
    _syncRotation();
  }

  @override
  void didUpdateWidget(_MobilePlayerDisc oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.playing != widget.playing) _syncRotation();
  }

  void _syncRotation() {
    final shouldTurn = widget.playing && _motionAllowed;
    if (shouldTurn == _rotation.isAnimating) return;
    if (shouldTurn) {
      _rotation.repeat();
    } else {
      _rotation.stop();
    }
  }

  @override
  void dispose() {
    _rotation.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.vinyl) {
      return _MobileVinylArtwork(
        diameter: widget.size,
        cover: widget.cover,
        rotation: _rotation,
        lowered: widget.armLowered!,
        animateArm: _motionAllowed && !widget.covered,
      );
    }
    if (widget.armLowered case final lowered?) {
      return _MobileGramophoneArtwork(
        width: widget.size,
        cover: widget.cover,
        rotation: _rotation,
        armLowered: lowered,
        animateArm: _motionAllowed && !widget.covered,
        tint: IkArtworkBackdrop.accentColor(context),
      );
    }
    final colors = Theme.of(context).colorScheme;
    final size = widget.size;
    final silver = Color.lerp(colors.onSurface, colors.surface, .48)!;
    final sheen = Color.lerp(colors.primaryContainer, Colors.white, .72)!;
    return RepaintBoundary(
      child: DecoratedBox(
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          boxShadow: [
            BoxShadow(
              color: colors.shadow.withValues(alpha: .18),
              blurRadius: 12,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: ClipOval(
          child: RotationTransition(
            turns: _rotation,
            child: DecoratedBox(
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: SweepGradient(
                  colors: [silver, sheen, silver, sheen, silver],
                ),
                border: Border.all(color: silver),
              ),
              child: Stack(
                alignment: Alignment.center,
                children: [
                  VideoCover(
                    image: widget.cover,
                    size: size * .89,
                    radius: size,
                  ),
                  Container(
                    key: const ValueKey('ik-mobile-player-disc-hub'),
                    width: size * .16,
                    height: size * .16,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: sheen.withValues(alpha: .88),
                      border: Border.all(color: silver),
                    ),
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: colors.surface,
                        border: Border.all(color: silver),
                      ),
                      child: SizedBox.square(dimension: size * .075),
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

class _MobileLyrics extends StatefulWidget {
  const _MobileLyrics({
    super.key,
    required this.document,
    required this.position,
    required this.duration,
    this.estimatedWordPreview = false,
    this.renderMode,
    required this.busy,
    required this.playing,
    required this.speed,
    this.playbackClock,
    this.playbackSongKey,
    this.playbackSessionKey,
    this.lyricsOffset = Duration.zero,
    this.activeLyricIndex,
    required this.refined,
    required this.style,
    required this.showTranslation,
    required this.browseTime,
    required this.onSeek,
    this.onReturn,
  });

  final LyricsDocument? document;
  final Duration position, duration;
  final bool estimatedWordPreview;
  final IkLyricsRenderMode? renderMode;
  final bool busy, playing, showTranslation, browseTime, refined;
  final double speed;
  final IkPlaybackClockSource? playbackClock;
  final String? playbackSongKey;
  final Object? playbackSessionKey;
  final Duration lyricsOffset;
  final int? activeLyricIndex;
  final IkPlayerLyricsStyle style;
  final ValueChanged<Duration> onSeek;
  final VoidCallback? onReturn;

  @override
  State<_MobileLyrics> createState() => _MobileLyricsState();
}

class _MobileLyricsState extends State<_MobileLyrics> {
  final _scroll = IkLyricScrollController();
  final _pointers = <int>{};
  List<GlobalKey> _lines = [];
  Timer? _resumeTimer;
  bool _following = true;
  bool _dragging = false;
  bool _visible = true;
  bool _positioned = false;
  bool _followPending = false;
  Size? _viewport;
  double? _textScale;

  bool get _timed => widget.document?.format != LyricsFormat.unknown;
  bool get _ready => _timed && !widget.busy && widget.duration > Duration.zero;
  int _activeFor(_MobileLyrics page) {
    final activeIndex = page.activeLyricIndex;
    if (activeIndex != null) return activeIndex;
    if (page.document?.format == LyricsFormat.unknown) return -1;
    return page.document?.lines.lastIndexWhere(
          (line) => line.timestamp <= page.position,
        ) ??
        -1;
  }

  @override
  void initState() {
    super.initState();
    _resetLines();
  }

  void _resetLines() {
    _resumeTimer?.cancel();
    _lines = List.generate(
      widget.document?.lines.length ?? 0,
      (_) => GlobalKey(),
    );
    _following = true;
    _positioned = false;
    _dragging = false;
    _pointers.clear();
    _follow();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final visible =
        TickerMode.valuesOf(context).enabled &&
        (ModalRoute.isCurrentOf(context) ?? true);
    final scale = MediaQuery.textScalerOf(context)
        .scale(widget.style.fontSize ?? 22);
    if (_visible != visible) {
      _visible = visible;
      if (!visible) _positioned = false;
      _resumeTimer?.cancel();
      if (visible) {
        if (_following) {
          _follow();
        } else {
          _scheduleResume();
        }
      }
    }
    if (_textScale != scale) {
      _textScale = scale;
      _follow();
    }
  }

  @override
  void didUpdateWidget(_MobileLyrics oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.document != oldWidget.document) {
      _resetLines();
      return;
    }
    final activeChanged = _activeFor(widget) != _activeFor(oldWidget);
    final sessionChanged =
        widget.playbackSessionKey != oldWidget.playbackSessionKey;
    if (sessionChanged ||
        widget.lyricsOffset != oldWidget.lyricsOffset ||
        (_activeFor(widget) - _activeFor(oldWidget)).abs() > 1) {
      _positioned = false;
    }
    if (!_ready) _resumeTimer?.cancel();
    if (_ready &&
        (oldWidget.busy ||
            (widget.refined && oldWidget.duration <= Duration.zero))) {
      _following = true;
      _follow();
    } else if (activeChanged ||
        sessionChanged ||
        !_positioned ||
        (widget.position != oldWidget.position &&
            (!widget.refined || _activeFor(widget) != _activeFor(oldWidget))) ||
        widget.style != oldWidget.style ||
        widget.showTranslation != oldWidget.showTranslation) {
      _follow();
    }
  }

  void _follow({int? settleInitialIndex}) {
    if (widget.refined && _followPending) return;
    _followPending = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _followPending = false;
      if (!mounted ||
          !_following ||
          !_visible ||
          !_ready ||
          _dragging ||
          _pointers.isNotEmpty ||
          !_scroll.hasClients) {
        return;
      }
      final active = _activeFor(widget);
      if (settleInitialIndex != null && active != settleInitialIndex) return;
      if (widget.playbackClock?.snapshot.pendingSeek == true) {
        if (_scroll.position.isScrollingNotifier.value) {
          _scroll.jumpTo(_scroll.offset);
        }
        _positioned = false;
        return;
      }
      if (active < 0) {
        _scroll.jumpTo(0);
      } else if (active < _lines.length) {
        final line = _lines[active].currentContext;
        if (line != null) {
          final initial = widget.refined && !_positioned;
          final immediately =
              widget.refined &&
              (initial ||
                  settleInitialIndex != null ||
                  MediaQuery.disableAnimationsOf(context));
          _positioned = true;
          if (widget.refined) {
            _scroll.followLine(line, alignment: .5, immediately: immediately);
          } else {
            Scrollable.ensureVisible(
              line,
              alignment: .5,
              duration: const Duration(milliseconds: 250),
              curve: Curves.easeOut,
            );
          }
          if (initial) _follow(settleInitialIndex: active);
        }
      }
    });
  }

  void _browse() {
    if (_following) setState(() => _following = false);
    _scheduleResume();
  }

  Duration _targetFor(int i) => Duration(
    microseconds: (widget.document!.lines[i].timestamp - widget.lyricsOffset)
        .inMicroseconds
        .clamp(0, widget.duration.inMicroseconds),
  );

  void _jumpTo(int i) {
    _resumeTimer?.cancel();
    setState(() => _following = true);
    widget.onSeek(_targetFor(i));
    _follow();
  }

  void _scheduleResume() {
    _resumeTimer?.cancel();
    if (_following ||
        !_visible ||
        !_ready ||
        _dragging ||
        _pointers.isNotEmpty) {
      return;
    }
    _resumeTimer = Timer(const Duration(seconds: 3), () {
      if (!mounted ||
          !_visible ||
          !_ready ||
          _dragging ||
          _pointers.isNotEmpty) {
        return;
      }
      setState(() => _following = true);
      _follow();
    });
  }

  @override
  void dispose() {
    _resumeTimer?.cancel();
    _scroll.dispose();
    super.dispose();
  }

  Widget _lyricText(String text, {Key? key, required TextStyle style}) {
    if (!widget.refined) {
      return Text(text, key: key, textAlign: TextAlign.center, style: style);
    }
    return TweenAnimationBuilder<TextStyle?>(
      tween: TextStyleTween(end: style),
      duration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : IkLyricStageStyle.lineColorTransition,
      curve: IkLyricStageStyle.lineColorCurve,
      builder: (context, animatedStyle, _) => Text(
        text,
        key: key,
        textAlign: TextAlign.center,
        style: animatedStyle,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final lines = widget.document?.lines ?? const <LyricsLine>[];
    if (lines.isEmpty) return const Center(child: Text(VideoStrings.noLyrics));
    final colors = Theme.of(context).colorScheme;
    final artworkAccent = IkArtworkBackdrop.accentColor(context);
    final fontSize = widget.style.fontSize ?? 22;
    final active = _activeFor(widget);
    final currentColor = widget.refined
        ? IkLyricStageStyle.activeColor(
            widget.style.currentLineColor ??
                (widget.style.backgroundColor == null
                    ? artworkAccent ?? VideoTheme.textAccent(context)
                    : null),
            widget.style.backgroundColor ?? colors.surface,
          )
        : widget.style.currentLineColor ??
              (widget.style.backgroundColor == null
                  ? artworkAccent ?? VideoTheme.textAccent(context)
                  : colors.primary);
    final customColors =
        widget.style.currentLineColor != null ||
        widget.style.backgroundColor != null;
    final otherColor = widget.refined
        ? IkLyricStageStyle.otherColor(
            widget.style.otherLineColor,
            widget.style.backgroundColor ?? colors.surface,
          )
        : widget.style.otherLineColor ??
              colors.onSurface.withValues(alpha: .62);
    final decorateList =
        widget.refined && _timed && !MediaQuery.highContrastOf(context)
        ? IkLyricStageStyle.fadeEdges
        : (Widget child) => child;
    final shadows = widget.style.shadowOpacity == 0
        ? null
        : [
            Shadow(
              color: Colors.black.withValues(alpha: widget.style.shadowOpacity),
              offset: const Offset(0, 2),
              blurRadius: 8,
            ),
          ];
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    Widget lyricPair(int index) {
      final line = lines[index];
      final current = index == active;
      final textKey = ValueKey('ik-mobile-lyric-text-$index');
      final style = TextStyle(
        fontFamily: widget.style.fontFamily,
        fontSize:
            fontSize * (widget.refined || !_timed || current ? 1 : 18 / 22),
        color: current ? currentColor : otherColor,
        fontWeight: widget.refined
            ? FontWeight.w500
            : current
            ? FontWeight.w600
            : FontWeight.w400,
        height: widget.refined ? 1.3 : 1.6,
        shadows: shadows,
      );
      final pair = Column(
        children: [
          if (widget.refined && _timed)
            IkTimedLyricText(
              key: textKey,
              active: current,
              line: line,
              position: widget.position,
              nextTimestamp: index + 1 < lines.length
                  ? lines[index + 1].timestamp
                  : null,
              playing: widget.playing,
              speed: widget.speed,
              style: style,
              sungColor: currentColor,
              pendingColor: otherColor,
              playbackClock: widget.playbackClock,
              playbackSongKey: widget.playbackSongKey,
              lyricsOffset: widget.lyricsOffset,
              sessionKey: widget.playbackSessionKey,
              estimateUntimedWords: widget.estimatedWordPreview,
              wordPreview: ikWordLyricsPreview,
              renderMode: widget.renderMode,
              trackDuration: widget.duration,
            )
          else
            _lyricText(line.text, key: textKey, style: style),
          if (widget.showTranslation && line.hasTranslation)
            _lyricText(
              line.translation!,
              style: style.copyWith(
                fontSize: fontSize * 13 / 22,
                color: widget.refined
                    ? style.color
                    : style.color!.withValues(
                        alpha: current && !customColors ? 1 : .72,
                      ),
                fontWeight: FontWeight.w400,
              ),
            ),
        ],
      );
      return widget.refined && _timed
          ? IkLyricStageStyle.emphasize(
              active: current,
              reduceMotion: reduceMotion,
              child: pair,
            )
          : pair;
    }

    return ColoredBox(
      key: const ValueKey('ik-mobile-lyrics-surface'),
      color: widget.refined
          ? Colors.transparent
          : widget.style.backgroundColor ??
                (IkArtworkBackdrop.isActive(context)
                    ? Colors.transparent
                    : colors.surface),
      child: LayoutBuilder(
        builder: (context, constraints) {
          if (_viewport != constraints.biggest) {
            _viewport = constraints.biggest;
            _follow();
          }
          return Column(
            children: [
              if (!_following && _timed)
                TextButton(
                  key: const ValueKey('ik-mobile-lyrics-follow'),
                  style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
                  onPressed: () {
                    _resumeTimer?.cancel();
                    setState(() => _following = true);
                    _follow();
                  },
                  child: const Text(IkPlayerAlignmentStrings.browsing),
                ),
              Expanded(
                child: Listener(
                  onPointerDown: (event) {
                    _pointers.add(event.pointer);
                    _resumeTimer?.cancel();
                  },
                  onPointerUp: (event) {
                    _pointers.remove(event.pointer);
                    if (_following) {
                      _follow();
                    } else {
                      _scheduleResume();
                    }
                  },
                  onPointerCancel: (event) {
                    _pointers.remove(event.pointer);
                    if (_following) {
                      _follow();
                    } else {
                      _scheduleResume();
                    }
                  },
                  onPointerSignal: (event) {
                    if (event is PointerScrollEvent) _browse();
                  },
                  child: NotificationListener<ScrollNotification>(
                    onNotification: (notice) {
                      if ((!widget.refined &&
                              notice is ScrollStartNotification &&
                              notice.dragDetails != null) ||
                          (notice is ScrollUpdateNotification &&
                              notice.dragDetails != null &&
                              (!widget.refined ||
                                  (notice.scrollDelta ?? 0) != 0)) ||
                          (!widget.refined &&
                              notice is UserScrollNotification &&
                              notice.direction != ScrollDirection.idle)) {
                        _dragging = true;
                        _browse();
                      } else if (notice is ScrollEndNotification && _dragging) {
                        _dragging = false;
                        _scheduleResume();
                      }
                      return false;
                    },
                    child: decorateList(
                      IkLyricBrowseList(
                        scrollKey: const ValueKey('ik-mobile-lyrics-scroll'),
                        controller: _scroll,
                        enabled: widget.browseTime && _timed,
                        browsing: !_following && _ready,
                        lineKeys: _lines,
                        targetFor: _targetFor,
                        onJump: _jumpTo,
                        color: currentColor,
                        onLineMetricsChanged: widget.refined ? _follow : null,
                        padding: EdgeInsets.symmetric(
                          horizontal: 20,
                          vertical: widget.refined ? 16 : 40,
                        ),
                        children: [
                          for (final entry in lines.indexed)
                            InkWell(
                              key: _lines[entry.$1],
                              onTap: widget.refined
                                  ? widget.onReturn
                                  : !_ready
                                  ? null
                                  : () => _jumpTo(entry.$1),
                              child: Container(
                                constraints: widget.refined
                                    ? const BoxConstraints(minHeight: 40)
                                    : null,
                                alignment: widget.refined
                                    ? Alignment.center
                                    : null,
                                padding: EdgeInsets.symmetric(
                                  vertical: widget.refined ? 6 : 13,
                                ),
                                child: lyricPair(entry.$1),
                              ),
                            ),
                        ],
                      ),
                    ),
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

Future<T?> _showSheet<T>(
  BuildContext context, {
  required String sheetKey,
  required String closeKey,
  required Widget title,
  required Widget child,
  bool fitContent = false,
}) => showModalBottomSheet<T>(
  context: context,
  useRootNavigator: true,
  useSafeArea: true,
  isScrollControlled: true,
  constraints: const BoxConstraints(maxWidth: double.infinity),
  builder: (context) => Container(
    key: ValueKey(sheetKey),
    height: fitContent ? null : MediaQuery.sizeOf(context).height * .86,
    constraints: BoxConstraints(
      maxHeight: MediaQuery.sizeOf(context).height * .86,
    ),
    child: _playbackSafeArea(
      context,
      top: false,
      child: Column(
        mainAxisSize: fitContent ? MainAxisSize.min : MainAxisSize.max,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 8, 8, 0),
            child: Row(
              children: [
                Expanded(
                  child: DefaultTextStyle.merge(
                    style: Theme.of(context).textTheme.titleLarge,
                    child: title,
                  ),
                ),
                _icon(
                  key: ValueKey(closeKey),
                  label: IkStrings.close,
                  icon: Icons.close_rounded,
                  onPressed: () => Navigator.pop(context),
                ),
              ],
            ),
          ),
          const Divider(height: 1),
          Flexible(
            fit: fitContent ? FlexFit.loose : FlexFit.tight,
            child: child,
          ),
        ],
      ),
    ),
  ),
);

class _MobileQueueTitle extends ConsumerWidget {
  const _MobileQueueTitle();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final (count, name) = ref.watch(
      playerProvider.select((player) {
        final songs = player.playlist;
        return (songs.length, songs is PlaylistQueue ? songs.name : null);
      }),
    );
    final theme = Theme.of(context);
    final secondary = theme.textTheme.bodyMedium?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    return LayoutBuilder(
      builder: (context, constraints) => Row(
        children: [
          ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: constraints.maxWidth * (name == null ? 1 : .66),
            ),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Row(
                children: [
                  const Text(IkStrings.nextUp),
                  const SizedBox(width: 8),
                  Text(IkWorkspaceStrings.tracks(count), style: secondary),
                ],
              ),
            ),
          ),
          if (name != null)
            Expanded(
              child: Padding(
                padding: const EdgeInsets.only(left: 12),
                child: Tooltip(
                  message: name,
                  child: Text(
                    name,
                    textAlign: TextAlign.end,
                    style: secondary,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

Future<void> showIkMobileQueue(
  BuildContext context, {
  ValueChanged<Song>? onSongMore,
}) => _showSheet(
  context,
  sheetKey: 'ik-mobile-queue-sheet',
  closeKey: 'ik-mobile-queue-close',
  title: const _MobileQueueTitle(),
  child: Consumer(
    builder: (context, ref, _) {
      final player = ref.watch(playerProvider);
      if (player.playlist.isEmpty) {
        return const Center(child: Text(IkStrings.emptyQueue));
      }
      return Column(
        children: [
          Expanded(
            child: ListView.builder(
              key: const ValueKey('ik-mobile-queue-scroll'),
              padding: const EdgeInsets.symmetric(vertical: 8),
              itemCount: player.playlist.length,
              itemBuilder: (context, index) {
                final song = player.playlist[index];
                if (IkMobileScope.of(context)?.refinedPages == true) {
                  return Padding(
                    key: ValueKey('ik-mobile-queue-row-$index'),
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: IkMobileSongRow(
                      song: song,
                      playing: player.currentIndex == index,
                      onPlay: () => ref
                          .read(playerProvider.notifier)
                          .playPlaylist(player.playlist, startIndex: index),
                      showMore: onSongMore != null,
                      moreKey: ValueKey('ik-mobile-queue-more-$index'),
                      onMore: (_) {
                        if (onSongMore == null) return;
                        Navigator.pop(context);
                        onSongMore(song);
                      },
                    ),
                  );
                }
                return ListTile(
                  key: ValueKey('ik-mobile-queue-row-$index'),
                  minTileHeight: 64,
                  selected: player.currentIndex == index,
                  leading: VideoCover(url: song.coverUrl, size: 44, radius: 8),
                  title: Text(
                    song.name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  subtitle: Text(
                    song.artistNames,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  onTap: () => ref
                      .read(playerProvider.notifier)
                      .playPlaylist(player.playlist, startIndex: index),
                  trailing: onSongMore == null
                      ? null
                      : _icon(
                          key: ValueKey('ik-mobile-queue-more-$index'),
                          label: '${IkStrings.more} · ${song.name}',
                          icon: Icons.more_horiz_rounded,
                          onPressed: () {
                            Navigator.pop(context);
                            onSongMore(song);
                          },
                        ),
                );
              },
            ),
          ),
        ],
      );
    },
  ),
);

Future<void> showIkMobilePlaybackDetails(BuildContext context) {
  final song = ProviderScope.containerOf(context)
      .read(playerProvider)
      .currentSong;
  if (song == null) return Future.value();
  return _showSheet(
    context,
    sheetKey: 'ik-mobile-playback-details',
    closeKey: 'ik-mobile-playback-details-close',
    title: const Text(IkPlaybackNoticeStrings.detailsTitle),
    child: _MobilePlaybackDetails(song: song),
  );
}

class _MobilePlaybackDetails extends ConsumerStatefulWidget {
  const _MobilePlaybackDetails({required this.song});
  final Song song;

  @override
  ConsumerState<_MobilePlaybackDetails> createState() =>
      _MobilePlaybackDetailsState();
}

class _MobilePlaybackDetailsState
    extends ConsumerState<_MobilePlaybackDetails> {
  bool _acting = false;

  @override
  Widget build(BuildContext context) {
    final player = ref.watch(playerProvider);
    final current = player.currentSong;
    if (current == null || _songKey(current) != _songKey(widget.song)) {
      return const Center(child: Text(IkMobilePlaybackStrings.songChanged));
    }
    final source = ref.watch(sourcePlaybackViewProvider);
    final notifier = ref.read(playerProvider.notifier);
    final info = ref.watch(videoStreamInfoProvider)[_songKey(current)];
    final reset = player.error == IkContextualErrorStrings.playerResetReason;
    final canContinue =
        !reset &&
        source.canContinue &&
        notifier is MultiSourceVideoPlayerNotifier;
    final busy = source.busy || player.isTransitioning || _acting;
    final failure = player.error?.isNotEmpty == true && !player.isPlaying;
    final showActualSource = !source.automatic || (!busy && !failure);
    final reason = busy
        ? source.automatic
              ? IkMobilePlaybackStrings.preparing
              : IkMobilePlaybackStrings.waiting
        : source.automatic
        ? (failure ? source.message : '')
        : player.error ?? source.message;
    return ListView(
      key: const ValueKey('ik-mobile-playback-details-scroll'),
      padding: const EdgeInsets.all(20),
      children: [
        Text(current.name, style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 12),
        if (reason.isNotEmpty) Text(reason),
        const SizedBox(height: 12),
        if (showActualSource &&
            (!source.automatic || source.sourceName != null))
          Text(
            source.sourceName ??
                info?.customSourceName ??
                IkStrings.sourceUnknown,
          ),
        if (showActualSource &&
            (!source.automatic ||
                source.format != null ||
                source.bitrate != null))
          Text(
            [
              if (source.format != null) source.format!.toUpperCase(),
              if (source.bitrate != null)
                '${(source.bitrate! / 1000).round()} kbps',
              if (source.format == null && source.bitrate == null)
                videoStreamLabel(info),
            ].join(' · '),
          ),
        if (info?.isPreview == true && showActualSource)
          const Text(VideoStrings.previewSuffix),
        if (source.automatic && source.busy)
          TextButton(
            onPressed: notifier.pause,
            child: const Text(IkPlaybackNoticeStrings.cancel),
          ),
        if (failure && (!source.automatic || !busy))
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 16),
            child: FilledButton(
              key: const ValueKey('ik-mobile-playback-retry'),
              style: FilledButton.styleFrom(minimumSize: const Size(48, 48)),
              onPressed: busy
                  ? null
                  : () async {
                      final active = ref.read(playerProvider);
                      final latest = ref.read(sourcePlaybackViewProvider);
                      if (_acting ||
                          active.currentSong == null ||
                          _songKey(active.currentSong!) !=
                              _songKey(widget.song) ||
                          active.isTransitioning ||
                          latest.busy) {
                        return;
                      }
                      setState(() => _acting = true);
                      try {
                        if (active.error !=
                                IkContextualErrorStrings.playerResetReason &&
                            latest.canContinue &&
                            notifier is MultiSourceVideoPlayerNotifier) {
                          await notifier.continueSources();
                        } else {
                          await notifier.playSong(widget.song);
                        }
                      } finally {
                        if (mounted) setState(() => _acting = false);
                      }
                    },
              child: Text(
                source.automatic && !reset
                    ? VideoStrings.retry
                    : canContinue
                    ? IkPlaybackNoticeStrings.continueTrying
                    : IkContextualErrorStrings.replay,
              ),
            ),
          ),
        if (!source.automatic && source.details.isNotEmpty) ...[
          const SizedBox(height: 12),
          const Text(IkPlaybackNoticeStrings.attempts),
          const SizedBox(height: 8),
          for (final entry in source.details.split('\n').indexed)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(
                entry.$2,
                key: ValueKey('ik-mobile-attempt-${entry.$1}'),
              ),
            ),
        ],
      ],
    );
  }
}
