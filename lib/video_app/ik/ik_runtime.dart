import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/platform/platform_utils.dart';
import '../../features/audio_effects/presentation/providers/sleep_timer_provider.dart';
import '../../features/library/presentation/providers/history_provider.dart';
import '../../features/library/presentation/providers/likes_provider.dart';
import '../../features/player/presentation/providers/player_provider.dart';
import '../../features/stats/presentation/providers/listening_stats_provider.dart';
import '../../features/widget/widget_actions.dart';
import '../../features/widget/widget_bridge.dart';
import '../../features/widget/widget_state.dart';
import '../../l10n/ik_strings.dart';
import '../../l10n/ik_workspace_strings.dart';
import '../../models/playlist.dart';
import 'ik_catalog_pages.dart';
import 'ik_desktop.dart';
import 'ik_audio_runtime.dart';
import 'ik_account_runtime.dart';
import 'ik_link_runtime.dart';
import '../ios/ios_system_lyrics.dart';
import 'ik_floating_lyrics.dart';
import 'ik_playback_clock.dart';
import 'ik_precise_floating_lyrics.dart';
import 'ik_windows_preview.dart';

class IkRuntime extends ConsumerStatefulWidget {
  const IkRuntime({super.key, required this.child, required this.onNavigate});
  final Widget child;
  final ValueChanged<String> onNavigate;
  @override
  ConsumerState<IkRuntime> createState() => _IkRuntimeState();
}

class _IkRuntimeState extends ConsumerState<IkRuntime>
    with WidgetsBindingObserver {
  IkDesktopController? _desktop;
  ProviderContainer? _widgetContainer;
  IosSystemLyrics? _systemLyrics;

  void _openSystemPlayer() => widget.onNavigate('/player');

  @override
  void initState() {
    super.initState();
    if (PlatformUtils.isIos) {
      final lyrics = ref.read(iosSystemLyricsProvider);
      lyrics.openPlayer = _openSystemPlayer;
      _systemLyrics = lyrics;
    }
    WidgetsBinding.instance.addObserver(this);
    if (PlatformUtils.isWindows) {
      final createDesktop = ikWindowsPagePreviewEnabled
          ? IkDesktopController.closeToTray
          : IkDesktopController.backgroundTray;
      _desktop = createDesktop(
        onCommand: (command) async {
          final player = ref.read(playerProvider.notifier);
          switch (command) {
            case 'toggle':
              await player.togglePlay();
            case 'play':
              if (!ref.read(playerProvider).isPlaying) {
                await player.togglePlay();
              }
            case 'pause':
              await player.pause();
            case 'next':
              await player.nextFromControl();
            case 'previous':
              await player.previousFromControl();
          }
        },
      );
      unawaited(_desktop!.update(ref.read(playerProvider)));
      unawaited(_desktop!.connect());
    }
    ref.listenManual(playerProvider, (_, next) {
      unawaited(_desktop?.update(next) ?? Future<void>.value());
      if (PlatformUtils.isAndroid) {
        final song = next.currentSong;
        unawaited(
          WidgetBridge.publish(
            song == null
                ? const WidgetSnapshot.empty()
                : WidgetSnapshot(
                    songName: song.name,
                    artistNames: song.artistNames,
                    coverPath: song.coverUrl,
                    isPlaying: next.isPlaying,
                  ),
          ),
        );
      }
    }, fireImmediately: true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      unawaited(ref.read(likesProvider.notifier).loadAllLikes());
      unawaited(ref.read(historyProvider.notifier).loadAllHistory());
    });
    if (PlatformUtils.isAndroid) {
      WidgetBridge.navigationHandler = (action) => widget.onNavigate(
        action.kind == WidgetActionKind.openQueue ? '/queue' : '/player',
      );
      WidgetBridge.transportHandler = (action, container) {
        final player = container.read(playerProvider.notifier);
        final future = switch (action.kind) {
          WidgetActionKind.togglePlayPause => player.togglePlay(),
          WidgetActionKind.next => player.nextFromControl(),
          WidgetActionKind.previous => player.previousFromControl(),
          _ => Future<void>.value(),
        };
        unawaited(
          future.catchError((Object error, StackTrace stack) {
            WidgetBridge.reportNotifierMissing(action, error, stack);
          }),
        );
      };
      WidgetsBinding.instance.addPostFrameCallback((_) async {
        if (!mounted) return;
        _widgetContainer = ProviderScope.containerOf(context);
        WidgetBridge.attach(_widgetContainer!);
        await WidgetBridge.initialize();
        if (!mounted) return;
        await WidgetBridge.deliverInitial();
      });
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && PlatformUtils.isIos) {
      unawaited(_systemLyrics?.refresh());
    }
    if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.detached) {
      unawaited(ref.read(listeningStatsTrackerProvider).flush());
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    if (_systemLyrics?.openPlayer == _openSystemPlayer) {
      _systemLyrics?.openPlayer = null;
    }
    _desktop?.dispose();
    final container = _widgetContainer;
    if (container != null) WidgetBridge.detach(container);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(ikAccountRuntimeProvider);
    final preciseLyrics = ref.watch(ikPlaybackClockProvider) != null;
    if (!preciseLyrics) {
      ref.watch(ikFloatingSyncProvider);
    }
    ref.watch(listeningStatsTrackerProvider);
    ref.watch(historyProvider);
    ref.watch(sleepTimerProvider);
    ref.watch(ikAudioRuntimeProvider);
    final content = _systemLyrics == null
        ? widget.child
        : IosDesktopLyricsInset(child: widget.child);
    return ProviderScope(
      overrides: [ikDesktopProvider.overrideWithValue(_desktop)],
      child: preciseLyrics
          ? ProviderScope(
              overrides: [
                ikPreciseLyricsReduceMotionProvider.overrideWithValue(
                  MediaQuery.disableAnimationsOf(context),
                ),
              ],
              child: _PreciseLyricsRuntime(
                child: IkLinkRuntime(
                  onNavigate: widget.onNavigate,
                  child: content,
                ),
              ),
            )
          : IkLinkRuntime(onNavigate: widget.onNavigate, child: content),
    );
  }
}

class _PreciseLyricsRuntime extends ConsumerWidget {
  const _PreciseLyricsRuntime({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.watch(ikPreciseFloatingSyncProvider);
    return child;
  }
}

class IkQueuePanel extends ConsumerWidget {
  const IkQueuePanel({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final player = ref.watch(playerProvider);
    final notifier = ref.read(playerProvider.notifier);
    final playlistName = player.playlist is PlaylistQueue
        ? (player.playlist as PlaylistQueue).name
        : null;
    final secondaryStyle = Theme.of(context).textTheme.bodyMedium
        ?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant);
    return Column(
      children: [
        ListTile(
          title: Row(
            children: [
              const Text(IkStrings.nextUp),
              const SizedBox(width: 8),
              Text(
                IkWorkspaceStrings.tracks(player.playlist.length),
                style: secondaryStyle,
              ),
              if (playlistName != null) ...[
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    playlistName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.end,
                    style: secondaryStyle,
                  ),
                ),
              ],
            ],
          ),
        ),
        if (player.playlist.isEmpty)
          const Padding(
            padding: EdgeInsets.all(16),
            child: Text(IkStrings.emptyQueue),
          ),
        Expanded(
          child: ListView.builder(
            itemCount: player.playlist.length,
            itemBuilder: (context, index) => IkSongTile(
              song: player.playlist[index],
              playing: index == player.currentIndex,
              onTap: () =>
                  notifier.playPlaylist(player.playlist, startIndex: index),
            ),
          ),
        ),
      ],
    );
  }
}
