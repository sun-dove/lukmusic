import '../../l10n/ik_song_comment_strings.dart';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart' hide RepeatMode;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../features/floating_lyrics/presentation/providers/floating_lyrics_provider.dart';
import '../../features/library/presentation/providers/likes_provider.dart';
import '../../features/player/presentation/providers/player_provider.dart';
import '../../l10n/ik_contextual_error_strings.dart';
import '../../l10n/ik_playback_notice_strings.dart';
import '../../l10n/ik_source_recovery_strings.dart';
import '../../l10n/ik_strings.dart';
import '../../l10n/ik_runtime_strings.dart';
import '../../l10n/ik_workspace_strings.dart';
import '../../l10n/video_strings.dart';
import '../../models/song.dart';
import '../ui/video_shell.dart';
import '../multi_source/multi_source_player.dart';
import 'ik_floating_lyrics.dart';
import 'ik_glass.dart';
import 'ik_lyrics_action.dart';
import 'ik_like_action.dart';
import 'ik_song_comments.dart';
import 'ik_playback_lyrics.dart';
import 'ik_lyrics_frame.dart';
import 'ik_playback_clock.dart';
import 'ik_playback_progress.dart';
import 'ik_playback_notice.dart';
import 'ik_quick_effects_button.dart';
import 'ik_queue_sheet.dart';
import 'ik_user_gain.dart';
import 'ik_runtime.dart';
import 'ik_windows_preview.dart';

Future<void> showIkQueue(BuildContext context) => showGeneralDialog<void>(
  context: context,
  barrierDismissible: true,
  barrierLabel: IkStrings.close,
  barrierColor: Colors.black.withValues(alpha: .12),
  transitionDuration: const Duration(milliseconds: 160),
  pageBuilder: (context, _, _) => Align(
    alignment: Alignment.centerRight,
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: SizedBox(
        width: 360,
        height: MediaQuery.sizeOf(context).height - 120,
        child: Material(
          borderRadius: BorderRadius.circular(14),
          clipBehavior: Clip.antiAlias,
          child: Column(
            children: [
              Align(
                alignment: Alignment.centerRight,
                child: IconButton(
                  tooltip: IkStrings.close,
                  onPressed: () => Navigator.pop(context),
                  icon: const Icon(Icons.close),
                ),
              ),
              const Expanded(child: IkQueuePanel()),
            ],
          ),
        ),
      ),
    ),
  ),
);

class IkPlaybackBar extends ConsumerWidget {
  const IkPlaybackBar({
    super.key,
    required this.onOpen,
    required this.onAudio,
    this.onComments,
    this.inlineLyrics = false,
    this.balancedLayout = false,
  }) : _adaptiveAuxiliary = false,
       _seekPreview = false,
       seekSessionKey = null,
       noticeVisible = true,
       _anchorSongStart = false,
       _stableSeekSemantics = false,
       contentAdaptive = false,
       windowEdges = false,
       contextualErrors = false,
       _responsiveLayout = false;
  const IkPlaybackBar.aligned({
    super.key,
    required this.onOpen,
    required this.onAudio,
    this.onComments,
    this.contextualErrors = false,
    this.inlineLyrics = false,
    this.balancedLayout = false,
    this.contentAdaptive = false,
    this.windowEdges = false,
  }) : _adaptiveAuxiliary = false,
       _seekPreview = false,
       seekSessionKey = null,
       noticeVisible = true,
       _anchorSongStart = false,
       _stableSeekSemantics = true,
       _responsiveLayout = false;
  const IkPlaybackBar.anchoredSong({
    super.key,
    required this.onOpen,
    required this.onAudio,
    this.onComments,
    this.contextualErrors = false,
    this.inlineLyrics = false,
  }) : _adaptiveAuxiliary = false,
       _seekPreview = false,
       seekSessionKey = null,
       noticeVisible = true,
       _anchorSongStart = true,
       _stableSeekSemantics = true,
       balancedLayout = true,
       contentAdaptive = true,
       windowEdges = true,
       _responsiveLayout = false;
  const IkPlaybackBar.adaptiveAuxiliary({
    super.key,
    required this.onOpen,
    required this.onAudio,
    this.onComments,
    this.contextualErrors = false,
    this.inlineLyrics = false,
    this.noticeVisible = true,
  }) : _adaptiveAuxiliary = true,
       _seekPreview = false,
       seekSessionKey = null,
       _anchorSongStart = true,
       _stableSeekSemantics = true,
       balancedLayout = true,
       contentAdaptive = true,
       windowEdges = true,
       _responsiveLayout = false;
  const IkPlaybackBar.seekPreview({
    super.key,
    required this.onOpen,
    required this.onAudio,
    this.onComments,
    this.contextualErrors = false,
    this.inlineLyrics = false,
    this.noticeVisible = true,
    this.seekSessionKey,
  }) : _adaptiveAuxiliary = true,
       _seekPreview = true,
       _anchorSongStart = true,
       _stableSeekSemantics = true,
       balancedLayout = true,
       contentAdaptive = true,
       windowEdges = true,
       _responsiveLayout = false;
  const IkPlaybackBar.responsive({
    super.key,
    required this.onOpen,
    required this.onAudio,
    this.onComments,
    this.contextualErrors = false,
    this.inlineLyrics = false,
    this.noticeVisible = true,
    this.seekSessionKey,
  }) : _adaptiveAuxiliary = true,
       _seekPreview = true,
       _anchorSongStart = true,
       _stableSeekSemantics = true,
       balancedLayout = true,
       contentAdaptive = true,
       windowEdges = true,
       _responsiveLayout = true;
  final VoidCallback? onOpen;
  final VoidCallback onAudio;
  final ValueChanged<Song>? onComments;
  final bool _adaptiveAuxiliary;
  final bool _seekPreview;
  final Object? seekSessionKey;
  final bool noticeVisible;
  final bool _anchorSongStart;
  final bool _stableSeekSemantics;
  final bool _responsiveLayout;
  final bool contextualErrors;
  final bool inlineLyrics;
  final bool balancedLayout;
  final bool contentAdaptive;
  final bool windowEdges;
  Widget _seekSemantics(Slider slider) =>
      _stableSeekSemantics ? Semantics(container: true, child: slider) : slider;
  String _time(Duration value) =>
      '${value.inMinutes}:${(value.inSeconds % 60).toString().padLeft(2, '0')}';
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final previewControls = ikWindowsPagePreviewEnabled;
    final stableTools = previewControls && _seekPreview && inlineLyrics;
    // 可见时提示按整窗定位，进入独立播放器时一起移除主栏的滑块和提示浮层。
    if (previewControls && !Visibility.of(context)) {
      return const SizedBox.shrink();
    }
    final preciseLyrics =
        _seekPreview && ref.watch(ikPlaybackClockProvider) != null;
    final clockSession = preciseLyrics && TickerMode.valuesOf(context).enabled
        ? ref.watch(ikLyricsFrameProvider.select((frame) => frame.sessionKey))
        : null;
    final player = ref.watch(playerProvider);
    final notifier = ref.read(playerProvider.notifier);
    final song = player.currentSong;
    final lyrics = ref.watch(floatingLyricsProvider).enabled;
    final busy = ref.watch(ikLyricsActionProvider);
    final failed = ref.watch(ikFloatingFailureProvider);
    final lyricsCapability = ref.watch(ikLyricsCapabilityProvider);
    final lyricsIssue = ref.watch(ikLyricsIssueProvider);
    final likes = ref.watch(likesProvider);
    final likeAction = ref.watch(ikLikeActionProvider);
    final gain = ref.watch(ikUserGainProvider);
    final source = balancedLayout && contextualErrors
        ? ref.watch(sourcePlaybackViewProvider)
        : null;
    final preparing = source?.automatic == true && source!.busy;
    final showCompactFailure =
        source != null &&
        (player.error?.isNotEmpty ?? false) &&
        !player.isPlaying &&
        !player.isTransitioning &&
        !source.busy;
    final reset = player.error == IkContextualErrorStrings.playerResetReason;
    final canContinue =
        !reset &&
        source?.canContinue == true &&
        notifier is MultiSourceVideoPlayerNotifier;
    final noticeBuilder = _adaptiveAuxiliary
        ? IkPlaybackNotice.viewport
        : IkPlaybackNotice.new;
    final Widget? compactNotice;
    if (!noticeVisible ||
        (preparing && _adaptiveAuxiliary) ||
        (!preparing && !showCompactFailure)) {
      compactNotice = null;
    } else if (source.automatic) {
      compactNotice = IkPlaybackNotice.summary(
        title: preparing
            ? IkSourceRecoveryStrings.preparingPlayback
            : reset
            ? IkContextualErrorStrings.playbackRecoveryIncomplete
            : source.message,
        actionLabel: reset
            ? IkContextualErrorStrings.replay
            : VideoStrings.retry,
        onAction: preparing || song == null
            ? null
            : canContinue
            ? notifier.continueSources
            : () => notifier.playSong(song),
      );
    } else {
      compactNotice = noticeBuilder(
        key: ValueKey(
          'ik-notice-${song?.platform.name}-${song?.id}-${player.error}',
        ),
        title: reset
            ? IkContextualErrorStrings.playbackRecoveryIncomplete
            : canContinue
            ? IkPlaybackNoticeStrings.pending
            : IkPlaybackNoticeStrings.failed,
        reason: player.error!,
        details: source.details,
        actionLabel: canContinue
            ? IkPlaybackNoticeStrings.continueTrying
            : reset
            ? IkContextualErrorStrings.replay
            : IkRuntimeStrings.retry,
        onAction: canContinue
            ? () => notifier.continueSources()
            : song == null
            ? null
            : () => notifier.playSong(song),
      );
    }
    final liked =
        song != null &&
        likes.songs.any(
          (entry) => entry.id == song.id && entry.platform == song.platform,
        );
    final scheme = Theme.of(context).colorScheme;
    final songInformation = InkWell(
      key: const ValueKey('ik-bar-song-information'),
      onTap: song == null ? null : onOpen,
      borderRadius: BorderRadius.circular(8),
      child: Padding(
        padding: const EdgeInsets.all(4),
        child: Row(
          children: [
            _DockArtwork(
              url: song?.coverUrl,
              expandable: song != null && onOpen != null,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    song?.name ?? IkWorkspaceStrings.noTrack,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  if (song != null)
                    Text(
                      song.artistNames,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
    final likeButton = song == null
        ? null
        : IconButton(
            key: const ValueKey('ik-bar-like'),
            tooltip: liked ? VideoStrings.unlike : VideoStrings.like,
            onPressed: likeAction.busy
                ? null
                : () => ref.read(ikLikeActionProvider.notifier).toggle(song),
            icon: Icon(
              liked ? Icons.favorite : Icons.favorite_border,
              size: 19,
              color: liked ? scheme.primary : null,
            ),
          );
    final commentsButton = song == null || onComments == null
        ? null
        : IconButton(
            key: const ValueKey('ik-bar-comments'),
            tooltip: IkSongCommentStrings.title,
            onPressed: () => onComments!(song),
            icon: const IkSongCommentIcon(size: 19),
          );
    const commentsGap = 8.0;
    final title = Row(
      children: [
        Expanded(child: songInformation),
        ?likeButton,
        if (commentsButton != null) ...[
          const SizedBox(width: commentsGap),
          commentsButton,
        ],
      ],
    );
    Widget wideTitle() => !inlineLyrics || song == null
        ? title
        : LayoutBuilder(
            builder: (context, constraints) {
              final scale = MediaQuery.textScalerOf(context).scale(13) / 13;
              // 大字或紧凑宽度时保留原歌曲信息，不挤占播放控制。
              if (constraints.maxWidth < 400 * scale) return title;
              return Row(
                children: [
                  SizedBox(
                    width: (constraints.maxWidth * .3)
                        .clamp(180.0, 208.0)
                        .toDouble(),
                    child: songInformation,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: IkPlaybackLyrics(
                      key: ValueKey(
                        'ik-bar-lyrics-${song.platform.name}-${song.id}',
                      ),
                      position: player.position,
                      isPlaying: player.isPlaying,
                      isTransitioning: player.isTransitioning,
                      onOpen: onOpen,
                    ),
                  ),
                  const SizedBox(width: 8),
                  ?likeButton,
                  if (commentsButton != null) ...[
                    const SizedBox(width: commentsGap),
                    commentsButton,
                  ],
                ],
              );
            },
          );
    final (repeatLabel, repeatIcon) = switch (player.repeatMode) {
      RepeatMode.off => (VideoStrings.sequential, Icons.playlist_play_rounded),
      RepeatMode.all => (VideoStrings.repeatAll, Icons.repeat_rounded),
      RepeatMode.one => (VideoStrings.repeatOne, Icons.repeat_one_rounded),
    };
    void cyclePlaybackMode() {
      final current = ref.read(playerProvider);
      if (current.isShuffle) {
        notifier.toggleShuffle();
        return;
      }
      notifier.cycleRepeatMode();
      if (current.repeatMode == RepeatMode.one) notifier.toggleShuffle();
    }

    final queueButton = IconButton(
      key: const ValueKey('ik-bar-queue'),
      tooltip: IkStrings.nextUp,
      onPressed: () =>
          balancedLayout ? showIkQueueRefined(context) : showIkQueue(context),
      icon: Icon(Icons.queue_music_rounded, size: previewControls ? 20 : 23),
    );
    final transportButtons = <Widget>[
      if (previewControls && !_responsiveLayout)
        IconButton(
          key: const ValueKey('ik-bar-mode'),
          tooltip: !player.isShuffle
              ? repeatLabel
              : player.repeatMode == RepeatMode.off
              ? VideoStrings.shuffle
              : '${VideoStrings.shuffle} · $repeatLabel',
          onPressed: cyclePlaybackMode,
          color: player.isShuffle || player.repeatMode != RepeatMode.off
              ? scheme.primary
              : null,
          icon: Icon(
            player.isShuffle ? Icons.shuffle_rounded : repeatIcon,
            size: 18,
          ),
        )
      else
        IconButton(
          key: const ValueKey('ik-bar-mode'),
          tooltip: VideoStrings.shuffle,
          onPressed: notifier.toggleShuffle,
          color: player.isShuffle ? scheme.primary : null,
          icon: const Icon(Icons.shuffle_rounded, size: 18),
        ),
      IconButton(
        tooltip: VideoStrings.previousSong,
        onPressed: song == null ? null : notifier.previousFromControl,
        icon: const Icon(Icons.skip_previous_rounded),
      ),
      IconButton.filled(
        style: IconButton.styleFrom(
          fixedSize: const Size.square(40),
          elevation: 3,
          shadowColor: scheme.primary.withValues(alpha: .38),
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        ),
        tooltip: preparing
            ? IkPlaybackNoticeStrings.cancel
            : player.isPlaying
            ? VideoStrings.pause
            : VideoStrings.play,
        onPressed: preparing
            ? notifier.pause
            : song == null || player.isTransitioning
            ? null
            : notifier.togglePlay,
        icon: preparing || player.isTransitioning
            ? SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: preparing ? scheme.onPrimary : null,
                ),
              )
            : Icon(
                player.isPlaying
                    ? Icons.pause_rounded
                    : Icons.play_arrow_rounded,
              ),
      ),
      IconButton(
        tooltip: VideoStrings.nextSong,
        onPressed: song == null ? null : notifier.nextFromControl,
        icon: const Icon(Icons.skip_next_rounded),
      ),
      if (previewControls && !_responsiveLayout)
        queueButton
      else
        IconButton(
          tooltip: VideoStrings.repeatAll,
          onPressed: notifier.cycleRepeatMode,
          icon: Icon(
            player.repeatMode == RepeatMode.one
                ? Icons.repeat_one_rounded
                : Icons.repeat_rounded,
            size: 18,
          ),
          color: player.repeatMode == RepeatMode.off ? null : scheme.primary,
        ),
    ];
    final transport = _responsiveLayout
        ? LayoutBuilder(
            builder: (context, constraints) {
              final span = MediaQuery.sizeOf(context).width * .46;
              final spacing =
                  ((constraints.maxWidth.clamp(0.0, span) - 280) / 64)
                      .clamp(0.0, 20.0)
                      .toDouble();
              return Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  for (
                    var index = 0;
                    index < transportButtons.length;
                    index++
                  ) ...[
                    if (index > 0) SizedBox(width: spacing),
                    transportButtons[index],
                  ],
                ],
              );
            },
          )
        : Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: transportButtons,
          );
    final progress = IkPlaybackProgress(
      clock: ref.watch(ikPlaybackClockProvider),
      songKey: song == null ? null : '${song.platform.name}:${song.id}',
      fallback: player.position,
      duration: player.duration,
      sliderKey: const ValueKey('ik-bar-seek'),
      onSeek:
          song == null ||
              player.isTransitioning ||
              player.duration <= Duration.zero
          ? null
          : notifier.seek,
      builder: (position, seekSlider) => Row(
        key: const ValueKey('ik-bar-progress-row'),
        children: [
          Text(_time(position), style: ikFigures.copyWith(fontSize: 12)),
          Expanded(
            child: SliderTheme(
              data: SliderTheme.of(context).copyWith(
                trackHeight: 4,
                thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 4),
                overlayShape: const RoundSliderOverlayShape(overlayRadius: 10),
              ),
              child: _seekPreview
                  ? _IkSeekPreview(
                      sessionKey: (
                        song?.platform,
                        song?.id,
                        seekSessionKey,
                        clockSession,
                      ),
                      slider: seekSlider,
                    )
                  : _seekSemantics(seekSlider),
            ),
          ),
          Text(_time(player.duration), style: ikFigures.copyWith(fontSize: 12)),
        ],
      ),
    );
    final controls = Column(
      mainAxisSize: MainAxisSize.min,
      children: [transport, progress],
    );
    Widget volumeControl({double width = 104}) => SizedBox(
      width: width,
      child: Row(
        children: [
          IconButton(
            key: const ValueKey('ik-bar-volume-toggle'),
            tooltip:
                '${IkWorkspaceStrings.volume} ${(gain.gain * 100).round()}%',
            onPressed: () => ref.read(ikUserGainProvider.notifier).toggleMute(),
            icon: Icon(
              gain.gain == 0
                  ? Icons.volume_off_outlined
                  : Icons.volume_up_outlined,
              size: 20,
            ),
          ),
          Expanded(
            child: _VolumeTrack(
              theme: SliderTheme.of(context).copyWith(
                valueIndicatorTextStyle: ikFigures.copyWith(
                  color: scheme.onInverseSurface,
                ),
                trackHeight: 3,
                thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 4),
                overlayShape: const RoundSliderOverlayShape(overlayRadius: 8),
                showValueIndicator: previewControls
                    ? ShowValueIndicator.onlyForContinuous
                    : SliderTheme.of(context).showValueIndicator,
              ),
              child: Slider(
                key: const ValueKey('ik-bar-volume'),
                value: gain.gain,
                label: previewControls ? '${(gain.gain * 100).round()}%' : null,
                padding: const EdgeInsets.symmetric(horizontal: 4),
                semanticFormatterCallback: (value) =>
                    '${(value * 100).round()}%',
                onChanged: (value) =>
                    ref.read(ikUserGainProvider.notifier).setGain(value),
              ),
            ),
          ),
        ],
      ),
    );
    final volume = volumeControl();
    final toolButtons = <Widget>[
      Tooltip(
        message: !lyricsCapability.supported
            ? lyricsCapability.message
            : lyricsIssue ??
                  (failed
                      ? IkRuntimeStrings.floatingFailed
                      : IkStrings.floating),
        child: TextButton(
          key: const ValueKey('ik-bar-lyrics'),
          onPressed: busy || !lyricsCapability.supported
              ? null
              : () => ref
                    .read(ikLyricsActionProvider.notifier)
                    .setEnabled(!lyrics),
          style: TextButton.styleFrom(
            minimumSize: const Size(44, 44),
            foregroundColor: failed
                ? scheme.error
                : lyrics
                ? scheme.primary
                : scheme.onSurfaceVariant,
          ),
          child: const Text(IkWorkspaceStrings.lyricsShort),
        ),
      ),
      IconButton(
        tooltip: IkWorkspaceStrings.audio,
        onPressed: onAudio,
        icon: const Icon(Icons.tune_rounded, size: 21),
      ),
      if (previewControls)
        IkQuickEffectsButton(onAudioSettings: onAudio)
      else
        queueButton,
    ];
    if (_responsiveLayout && previewControls) toolButtons.add(queueButton);
    final tools = Row(mainAxisSize: MainAxisSize.min, children: toolButtons);
    final toolTextSize = MediaQuery.textScalerOf(context).scale(14);
    final toolButtonWidth = (toolTextSize + 32).clamp(48.0, 100.0).toDouble();
    final toolButtonHeight = (toolTextSize * 1.5 + 20)
        .clamp(48.0, 100.0)
        .toDouble();
    final roomyToolsWidth =
        144 + toolButtons.length * toolButtonWidth + toolButtons.length * 12;
    Widget roomyTools() {
      return Wrap(
        alignment: WrapAlignment.end,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 12,
        runSpacing: 4,
        children: [
          volumeControl(width: 144),
          for (final button in toolButtons)
            SizedBox(
              width: toolButtonWidth,
              height: toolButtonHeight,
              child: button,
            ),
        ],
      );
    }

    double naturalSongWidth(BuildContext context) {
      double measure(String text, TextStyle style) {
        var effectiveStyle = DefaultTextStyle.of(context).style.merge(style);
        if (MediaQuery.boldTextOf(context)) {
          effectiveStyle = effectiveStyle.copyWith(fontWeight: FontWeight.bold);
        }
        final painter = TextPainter(
          text: TextSpan(text: text, style: effectiveStyle),
          textDirection: Directionality.of(context),
          textScaler: MediaQuery.textScalerOf(context),
          locale: Localizations.maybeLocaleOf(context),
          maxLines: 1,
        )..layout();
        final width = painter.width;
        painter.dispose();
        return width;
      }

      final nameWidth = measure(
        song?.name ?? IkWorkspaceStrings.noTrack,
        const TextStyle(fontSize: 13, fontWeight: FontWeight.w500),
      );
      final artistWidth = song == null
          ? 0.0
          : measure(song.artistNames, const TextStyle(fontSize: 12));
      return 70 +
          (nameWidth > artistWidth ? nameWidth : artistWidth).ceilToDouble();
    }

    Widget leftSongAndLyrics({
      Widget? playbackNotice,
      bool hugContent = false,
      double? inlineLyricsWidth,
    }) {
      final currentSong = song;
      return LayoutBuilder(
        builder: (context, size) {
          final textScaler = MediaQuery.textScalerOf(context);
          final scale = textScaler.scale(13) / 13;
          final heartWidth = likeButton == null ? 0.0 : 40.0;
          final heartGap = likeButton == null ? 0.0 : 6.0;
          final commentsWidth = commentsButton == null ? 0.0 : 40.0;
          final naturalWidth = naturalSongWidth(context);
          final maximumSongWidth =
              (size.maxWidth -
                      heartWidth -
                      heartGap -
                      (commentsButton == null ? 0 : commentsGap) -
                      commentsWidth)
                  .clamp(64.0, 70 + 148 * scale)
                  .toDouble();
          final songWidth = naturalWidth < maximumSongWidth
              ? naturalWidth
              : maximumSongWidth;
          final songGroup = Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox(width: songWidth, child: songInformation),
              if (likeButton != null) ...[
                SizedBox(width: heartGap),
                SizedBox(width: heartWidth, height: 40, child: likeButton),
              ],
              if (commentsButton != null) ...[
                const SizedBox(width: commentsGap),
                SizedBox(
                  width: commentsWidth,
                  height: 40,
                  child: commentsButton,
                ),
              ],
            ],
          );
          final Widget? supplement =
              playbackNotice ??
              (inlineLyrics && currentSong != null
                  ? (preciseLyrics
                        ? IkPlaybackLyrics.precise
                        : IkPlaybackLyrics.new)(
                      key: ValueKey(
                        'ik-bar-lyrics-${currentSong.platform.name}-${currentSong.id}',
                      ),
                      position: player.position,
                      isPlaying: player.isPlaying,
                      isTransitioning: player.isTransitioning,
                      compact: true,
                      onOpen: onOpen,
                    )
                  : null);
          if (supplement == null) {
            return hugContent
                ? songGroup
                : Align(alignment: Alignment.centerLeft, child: songGroup);
          }
          final supplementLimit =
              playbackNotice == null && inlineLyricsWidth != null
              ? inlineLyricsWidth
              : 260 * scale.clamp(1.0, 1.35);
          final availableSupplement =
              size.maxWidth -
              songWidth -
              heartWidth -
              heartGap -
              (commentsButton == null ? 0 : commentsGap) -
              commentsWidth -
              12;
          final supplementMinimum = playbackNotice == null
              ? inlineLyricsWidth ?? 120 * scale
              : 160 * scale;
          Widget fitSupplement(double width) =>
              hugContent && playbackNotice != null
              ? ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: width),
                  child: supplement,
                )
              : SizedBox(width: width, child: supplement);
          // 按同一窗口能容纳的最长歌手信息决定换行，避免切歌改变底栏高度。
          final extraSongWidth = stableTools && !hugContent
              ? maximumSongWidth - songWidth
              : 0;
          if (availableSupplement >= supplementMinimum + extraSongWidth) {
            return Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                songGroup,
                const SizedBox(width: 12),
                fitSupplement(
                  availableSupplement < supplementLimit
                      ? availableSupplement
                      : supplementLimit.toDouble(),
                ),
              ],
            );
          }
          return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              songGroup,
              const SizedBox(height: 4),
              fitSupplement(
                size.maxWidth < supplementLimit
                    ? size.maxWidth
                    : supplementLimit.toDouble(),
              ),
            ],
          );
        },
      );
    }

    final bar = LayoutBuilder(
      builder: (context, constraints) => IkGlassSurface(
        radius: 22,
        capsule: true,
        shadow: true,
        padding: EdgeInsets.symmetric(
          horizontal: constraints.maxWidth < 360
              ? 12
              : windowEdges
              ? 20 - 8 * ((constraints.maxWidth - 1440) / 360).clamp(0.0, 1.0)
              : 20,
          vertical: _responsiveLayout ? 5 : 10,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (gain.error != null)
              Text(
                gain.error!,
                style: TextStyle(fontSize: 12, color: scheme.error),
              ),
            if (likeAction.issue != null)
              Text(
                likeAction.issue!,
                style: TextStyle(fontSize: 12, color: scheme.error),
              ),
            if (contextualErrors &&
                !balancedLayout &&
                (player.error?.isNotEmpty ?? false))
              _errorNotice(context, player, notifier)
            else if (!contextualErrors && player.error != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Text(
                  player.error!,
                  style: TextStyle(fontSize: 12, color: scheme.error),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            LayoutBuilder(
              builder: (context, size) {
                final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
                if (balancedLayout) {
                  const groupGap = 16.0;
                  final contentWidth = contentAdaptive
                      ? size.maxWidth
                      : size.maxWidth.clamp(0.0, 1560.0).toDouble();
                  final minimumCenterWidth = 240 + 40 * scale;
                  if (_responsiveLayout &&
                      contentWidth >= 790 &&
                      scale <= 1.35) {
                    final side = (contentWidth * .28).clamp(260.0, 400.0);
                    final buttonWidth = side < 300 ? 34.0 : 40.0;
                    final quality = source?.format;
                    final showQuality = quality != null && side > 380;
                    final showLine =
                        inlineLyrics && song != null && side >= 316;
                    final tools = <Widget>[
                      toolButtons.first,
                      if (showQuality)
                        Tooltip(
                          message: IkWorkspaceStrings.audio,
                          child: InkWell(
                            onTap: onAudio,
                            child: IkQualityBadge(
                              format: quality,
                              bitrate: source?.bitrate,
                              source: source?.sourceName,
                            ),
                          ),
                        )
                      else
                        toolButtons[1],
                      if (previewControls) toolButtons[2],
                      if (onOpen != null && commentsButton != null)
                        commentsButton,
                      queueButton,
                    ];
                    return Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        ?compactNotice,
                        SizedBox(
                          height: 68,
                          child: Row(
                            key: const ValueKey('ik-bar-fluid-layout'),
                            children: [
                              SizedBox(
                                width: side,
                                child: Row(
                                  children: [
                                    Expanded(child: songInformation),
                                    if (likeButton != null)
                                      SizedBox(
                                        width: buttonWidth,
                                        child: IkPress(child: likeButton),
                                      ),
                                    if (onOpen == null &&
                                        commentsButton != null) ...[
                                      const SizedBox(width: commentsGap),
                                      SizedBox(
                                        width: buttonWidth,
                                        child: commentsButton,
                                      ),
                                    ],
                                    if (showLine)
                                      SizedBox(
                                        width: 150,
                                        child:
                                            (preciseLyrics
                                            ? IkPlaybackLyrics.precise
                                            : IkPlaybackLyrics.new)(
                                              key: ValueKey((
                                                song.platform,
                                                song.id,
                                              )),
                                              position: player.position,
                                              isPlaying: player.isPlaying,
                                              isTransitioning:
                                                  player.isTransitioning,
                                              compact: true,
                                              onOpen: onOpen,
                                            ),
                                      ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                key: const ValueKey('ik-bar-centered-controls'),
                                child: Column(
                                  children: [
                                    SizedBox(height: 40, child: transport),
                                    SizedBox(height: 28, child: progress),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 12),
                              SizedBox(
                                width: side,
                                child: Row(
                                  children: [
                                    Expanded(child: volumeControl()),
                                    for (final (i, button) in tools.indexed)
                                      SizedBox(
                                        width: i == 1 && showQuality
                                            ? 80
                                            : buttonWidth,
                                        child: FittedBox(
                                          fit: BoxFit.scaleDown,
                                          child: button,
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    );
                  }
                  var centerWidth =
                      (contentWidth - 2 * (roomyToolsWidth + groupGap))
                          .clamp(0.0, 680.0)
                          .toDouble();
                  if (!_responsiveLayout && centerWidth >= minimumCenterWidth) {
                    if (_adaptiveAuxiliary && inlineLyrics && song != null) {
                      final songScale =
                          MediaQuery.textScalerOf(context).scale(13) / 13;
                      final songWidth = stableTools
                          ? 64 + 148 * songScale
                          : naturalSongWidth(context)
                                .clamp(64.0, 64 + 148 * songScale)
                                .toDouble();
                      final requiredLeft =
                          songWidth +
                          (likeButton == null ? 0 : 46) +
                          (commentsButton == null ? 0 : commentsGap) +
                          (commentsButton == null ? 0 : 40) +
                          12 +
                          120 * songScale +
                          1;
                      final sideWidth = requiredLeft > roomyToolsWidth
                          ? requiredLeft
                          : roomyToolsWidth;
                      final reservedGap =
                          (groupGap + (sideWidth - roomyToolsWidth) / 19).clamp(
                            groupGap,
                            28.0,
                          );
                      centerWidth =
                          (contentWidth - 2 * (sideWidth + reservedGap))
                              .clamp(minimumCenterWidth, centerWidth)
                              .toDouble();
                    }
                    final outward = windowEdges
                        ? ((constraints.maxWidth - 1440) / 360).clamp(0.0, 1.0)
                        : 0.0;
                    final sideSlack =
                        (contentWidth - centerWidth) / 2 -
                        roomyToolsWidth -
                        groupGap;
                    final gap = contentAdaptive
                        ? (groupGap + sideSlack * .05)
                              .clamp(groupGap, 28.0)
                              .toDouble()
                        : groupGap;
                    final left = leftSongAndLyrics(
                      playbackNotice: compactNotice,
                      hugContent: contentAdaptive,
                    );
                    return Center(
                      child: SizedBox(
                        width: contentWidth,
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.center,
                          children: [
                            Expanded(
                              child: contentAdaptive
                                  ? Align(
                                      alignment: _anchorSongStart
                                          ? Alignment.centerLeft
                                          : Alignment(1 - 2 * outward, 0),
                                      child: left,
                                    )
                                  : left,
                            ),
                            SizedBox(width: gap),
                            SizedBox(
                              key: const ValueKey('ik-bar-centered-controls'),
                              width: centerWidth,
                              child: controls,
                            ),
                            SizedBox(width: gap),
                            Expanded(
                              child: contentAdaptive
                                  ? Align(
                                      alignment:
                                          _responsiveLayout && inlineLyrics
                                          ? Alignment.center
                                          : stableTools
                                          ? Alignment.centerRight
                                          : Alignment(2 * outward - 1, 0),
                                      child: roomyTools(),
                                    )
                                  : roomyTools(),
                            ),
                          ],
                        ),
                      ),
                    );
                  }
                  final sideBySide =
                      size.maxWidth >= roomyToolsWidth + 20 + 280 * scale;
                  final responsiveControls = size.maxWidth >= 240
                      ? controls
                      : Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Wrap(
                              alignment: WrapAlignment.center,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: transportButtons,
                            ),
                            progress,
                          ],
                        );
                  return Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: _adaptiveAuxiliary
                        ? CrossAxisAlignment.start
                        : CrossAxisAlignment.center,
                    children: [
                      if (sideBySide)
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.center,
                          children: [
                            Expanded(
                              child: leftSongAndLyrics(
                                playbackNotice: compactNotice,
                              ),
                            ),
                            const SizedBox(width: 20),
                            SizedBox(
                              width: roomyToolsWidth,
                              child: roomyTools(),
                            ),
                          ],
                        )
                      else ...[
                        leftSongAndLyrics(playbackNotice: compactNotice),
                        const SizedBox(height: 6),
                        Align(
                          alignment: Alignment.centerRight,
                          child: roomyTools(),
                        ),
                      ],
                      const SizedBox(height: 4),
                      Align(
                        alignment: Alignment.center,
                        child: ConstrainedBox(
                          key: const ValueKey('ik-bar-centered-controls'),
                          constraints: const BoxConstraints(maxWidth: 680),
                          child: SizedBox(
                            width: double.infinity,
                            child: responsiveControls,
                          ),
                        ),
                      ),
                    ],
                  );
                }
                return size.maxWidth >= 850
                    ? Row(
                        children: [
                          Expanded(
                            flex: 10,
                            child: balancedLayout ? title : wideTitle(),
                          ),
                          const SizedBox(width: 24),
                          Expanded(flex: 12, child: controls),
                          const SizedBox(width: 24),
                          volume,
                          tools,
                        ],
                      )
                    : Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Row(
                            children: [
                              Expanded(child: title),
                              if (size.maxWidth >= 470) tools,
                            ],
                          ),
                          controls,
                          Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [volume, if (size.maxWidth < 470) tools],
                          ),
                        ],
                      );
              },
            ),
          ],
        ),
      ),
    );
    return previewControls
        ? TooltipTheme(
            data: TooltipTheme.of(context).copyWith(preferBelow: false),
            child: bar,
          )
        : bar;
  }

  Widget _errorNotice(
    BuildContext context,
    PlayerState player,
    PlayerNotifier notifier, {
    bool canContinue = false,
  }) {
    final colors = Theme.of(context).colorScheme;
    final reset = player.error == IkContextualErrorStrings.playerResetReason;
    final song = player.currentSong;
    return Container(
      key: const ValueKey('ik-playback-error'),
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: colors.surfaceContainerLow,
        border: Border.all(color: colors.outlineVariant),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  reset
                      ? IkContextualErrorStrings.playbackRecoveryIncomplete
                      : IkContextualErrorStrings.playbackNotice,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: colors.error,
                  ),
                ),
              ),
              if (reset && song != null) ...[
                const SizedBox(width: 8),
                TextButton(
                  onPressed: player.isTransitioning
                      ? null
                      : () => notifier.playSong(song),
                  child: const Text(IkContextualErrorStrings.replay),
                ),
              ],
              if (canContinue && notifier is MultiSourceVideoPlayerNotifier)
                TextButton(
                  onPressed: player.isTransitioning
                      ? null
                      : notifier.continueSources,
                  child: const Text(IkPlaybackNoticeStrings.continueTrying),
                ),
            ],
          ),
          const SizedBox(height: 4),
          ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 96),
            child: SingleChildScrollView(
              key: const ValueKey('ik-playback-error-reason-scroll'),
              primary: false,
              child: Text(
                player.error!,
                key: const ValueKey('ik-playback-error-reason'),
                style: TextStyle(fontSize: 12, color: colors.onSurfaceVariant),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _IkSeekPreview extends StatefulWidget {
  const _IkSeekPreview({required this.sessionKey, required this.slider});

  final Object sessionKey;
  final Slider slider;

  @override
  State<_IkSeekPreview> createState() => _IkSeekPreviewState();
}

class _IkSeekPreviewState extends State<_IkSeekPreview> {
  final _overlay = OverlayPortalController()..show();
  RenderBox? _trackBox;
  Rect? _trackRect, _globalTrack;
  Offset? _pointer;
  double? _dragValue;
  bool _hovering = false;
  bool _dragging = false;
  bool _visible = true;
  bool _geometryScheduled = false;

  bool get _enabled => widget.slider.onChanged != null && _visible;

  void _clear() {
    _pointer = null;
    _dragValue = null;
    _hovering = false;
    _dragging = false;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _visible =
        TickerMode.valuesOf(context).enabled &&
        (ModalRoute.isCurrentOf(context) ?? true);
    if (!_visible) _clear();
  }

  @override
  void didUpdateWidget(_IkSeekPreview oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.sessionKey != oldWidget.sessionKey ||
        widget.slider.onChanged == null ||
        widget.slider.min != oldWidget.slider.min ||
        widget.slider.max != oldWidget.slider.max) {
      _clear();
    }
  }

  void _geometry(RenderBox box, Rect rectangle) {
    final global = MatrixUtils.transformRect(
      box.getTransformTo(null),
      rectangle,
    );
    if (identical(_trackBox, box) &&
        _trackRect == rectangle &&
        _globalTrack == global) {
      return;
    }
    _trackBox = box;
    _trackRect = rectangle;
    _globalTrack = global;
    if (_pointer == null || _geometryScheduled) return;
    _geometryScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _geometryScheduled = false;
      if (mounted && _pointer != null) setState(() {});
    });
  }

  void _hover(PointerEvent event) {
    if (!_enabled || event.kind != PointerDeviceKind.mouse) return;
    setState(() {
      _hovering = true;
      _pointer = event.position;
    });
  }

  void _leave(PointerExitEvent event) {
    setState(() {
      _hovering = false;
      if (!_dragging) _pointer = null;
    });
  }

  void _start(double value) {
    setState(() {
      _dragging = true;
      _dragValue = value;
    });
    widget.slider.onChangeStart?.call(value);
  }

  void _changed(double value) {
    if (_dragging) setState(() => _dragValue = value);
    widget.slider.onChanged!(value);
  }

  void _end(double value) {
    setState(() {
      _dragging = false;
      _dragValue = null;
      if (!_hovering) _pointer = null;
    });
    widget.slider.onChangeEnd?.call(value);
  }

  Widget _preview(BuildContext context) {
    final box = _trackBox;
    final rectangle = _trackRect;
    final pointer = _pointer;
    if (!_enabled ||
        pointer == null ||
        box == null ||
        !box.attached ||
        rectangle == null ||
        rectangle.width <= 0) {
      return const SizedBox.shrink();
    }
    final local = box.globalToLocal(pointer);
    if (!_dragging &&
        (local.dx < rectangle.left || local.dx > rectangle.right)) {
      return const SizedBox.shrink();
    }
    final visual = ((local.dx - rectangle.left) / rectangle.width).clamp(
      0.0,
      1.0,
    );
    final fraction = Directionality.of(context) == TextDirection.rtl
        ? 1 - visual
        : visual;
    final slider = widget.slider;
    final value =
        _dragValue ?? slider.min + fraction * (slider.max - slider.min);
    final position = Duration(milliseconds: value.round());
    final text =
        '${position.inMinutes}:${(position.inSeconds % 60).toString().padLeft(2, '0')}';
    final colors = Theme.of(context).colorScheme;
    final style = ikFigures.copyWith(
      fontSize: 12,
      height: 1.3,
      color: colors.onSurface,
    );
    final overlay =
        Overlay.of(this.context).context.findRenderObject()! as RenderBox;
    final painter = TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
      maxLines: 1,
    )..layout(maxWidth: (overlay.size.width - 24).clamp(0.0, double.infinity));
    final width = painter.width + 16;
    final height = painter.height + 8;
    painter.dispose();
    final anchor = overlay.globalToLocal(
      box.localToGlobal(
        Offset(local.dx.clamp(rectangle.left, rectangle.right), rectangle.top),
      ),
    );
    final left = (anchor.dx - width / 2).clamp(
      4.0,
      (overlay.size.width - width - 4).clamp(4.0, double.infinity),
    );
    final top = (anchor.dy - height - 10).clamp(
      4.0,
      (overlay.size.height - height - 4).clamp(4.0, double.infinity),
    );
    return Positioned(
      left: left,
      top: top,
      child: IgnorePointer(
        child: ExcludeSemantics(
          child: IkGlassCapsule(
            key: const ValueKey('ik-bar-seek-preview'),
            shadow: true,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              child: Text(text, maxLines: 1, style: style),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final slider = widget.slider;
    final theme = SliderTheme.of(context);
    return MouseRegion(
      onEnter: _hover,
      onHover: _hover,
      onExit: _leave,
      child: Listener(
        onPointerMove: (event) {
          if (_dragging && event.kind == PointerDeviceKind.mouse) {
            setState(() => _pointer = event.position);
          }
        },
        onPointerCancel: (_) => setState(_clear),
        child: OverlayPortal(
          controller: _overlay,
          overlayChildBuilder: _preview,
          child: TweenAnimationBuilder<double>(
            duration: ikReduceEffects(context)
                ? Duration.zero
                : AppMotion.progressExpand,
            curve: Curves.easeOut,
            tween: Tween(end: _hovering || _dragging ? 7.0 : 4.0),
            builder: (_, height, child) => SliderTheme(
              data: theme.copyWith(
                trackHeight: height,
                trackShape: _IkSeekTrack(
                  theme.trackShape ?? const RoundedRectSliderTrackShape(),
                  _geometry,
                ),
              ),
              child: child!,
            ),
            child: Semantics(
              container: true,
              child: Slider(
                key: slider.key,
                value: slider.value,
                min: slider.min,
                max: slider.max,
                onChanged: slider.onChanged == null ? null : _changed,
                onChangeStart: _start,
                onChangeEnd: _end,
                semanticFormatterCallback: slider.semanticFormatterCallback,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _IkSeekTrack extends SliderTrackShape {
  const _IkSeekTrack(this.delegate, this.onGeometry);

  final SliderTrackShape delegate;
  final void Function(RenderBox, Rect) onGeometry;

  @override
  bool get isRounded => delegate.isRounded;

  @override
  Rect getPreferredRect({
    required RenderBox parentBox,
    Offset offset = Offset.zero,
    required SliderThemeData sliderTheme,
    bool isEnabled = false,
    bool isDiscrete = false,
  }) {
    final rectangle = delegate.getPreferredRect(
      parentBox: parentBox,
      offset: offset,
      sliderTheme: sliderTheme,
      isEnabled: isEnabled,
      isDiscrete: isDiscrete,
    );
    onGeometry(parentBox, rectangle.shift(-offset));
    return rectangle;
  }

  @override
  void paint(
    PaintingContext context,
    Offset offset, {
    required RenderBox parentBox,
    required SliderThemeData sliderTheme,
    required Animation<double> enableAnimation,
    required Offset thumbCenter,
    Offset? secondaryOffset,
    bool isEnabled = false,
    bool isDiscrete = false,
    required TextDirection textDirection,
  }) => delegate.paint(
    context,
    offset,
    parentBox: parentBox,
    sliderTheme: sliderTheme,
    enableAnimation: enableAnimation,
    thumbCenter: thumbCenter,
    secondaryOffset: secondaryOffset,
    isEnabled: isEnabled,
    isDiscrete: isDiscrete,
    textDirection: textDirection,
  );
}

class _DockArtwork extends StatefulWidget {
  const _DockArtwork({required this.url, required this.expandable});
  final String? url;
  final bool expandable;
  @override
  State<_DockArtwork> createState() => _DockArtworkState();
}

class _DockArtworkState extends State<_DockArtwork> {
  bool _hover = false;
  @override
  Widget build(BuildContext context) => MouseRegion(
    onEnter: (_) => setState(() => _hover = true),
    onExit: (_) => setState(() => _hover = false),
    child: Stack(
      children: [
        VideoCover(url: widget.url, size: 50, radius: 10),
        Positioned(
          right: 2,
          bottom: 2,
          child: AnimatedOpacity(
            opacity: _hover && widget.expandable ? 1 : 0,
            duration: ikReduceEffects(context)
                ? Duration.zero
                : AppMotion.pressScale,
            child: const CircleAvatar(
              radius: 10,
              backgroundColor: Colors.black54,
              child: Icon(
                Icons.open_in_full_rounded,
                color: Colors.white,
                size: 13,
              ),
            ),
          ),
        ),
      ],
    ),
  );
}

class _VolumeTrack extends StatefulWidget {
  const _VolumeTrack({required this.theme, required this.child});
  final SliderThemeData theme;
  final Widget child;
  @override
  State<_VolumeTrack> createState() => _VolumeTrackState();
}

class _VolumeTrackState extends State<_VolumeTrack> {
  bool _hover = false;
  @override
  Widget build(BuildContext context) => MouseRegion(
    onEnter: (_) => setState(() => _hover = true),
    onExit: (_) => setState(() => _hover = false),
    child: TweenAnimationBuilder<double>(
      tween: Tween(end: _hover ? 7.0 : 4.0),
      duration: ikReduceEffects(context)
          ? Duration.zero
          : AppMotion.progressExpand,
      curve: Curves.easeOut,
      child: widget.child,
      builder: (_, height, child) => SliderTheme(
        data: widget.theme.copyWith(trackHeight: height),
        child: child!,
      ),
    ),
  );
}
