import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:just_audio/just_audio.dart' show ProcessingState;
import 'package:mconnect/core/platform/platform_utils.dart';
import 'package:mconnect/features/library/presentation/providers/likes_provider.dart';
import 'package:mconnect/features/player/data/player_playback_memory_store.dart';
import 'package:mconnect/features/player/data/playback_keep_alive_service.dart';
import 'package:mconnect/features/player/data/playback_notification_service.dart';
import 'package:mconnect/features/player/presentation/providers/lyrics_offset_provider.dart';
import 'package:mconnect/features/player/presentation/providers/lyrics_provider.dart';
import 'package:mconnect/features/player/presentation/providers/player_provider.dart';
import 'package:mconnect/lyrics/models/lyrics_line.dart';
import 'package:mconnect/models/platform_type.dart';
import 'package:mconnect/models/playlist.dart';
import 'package:mconnect/models/song.dart';
import 'package:mconnect/video_app/ik/ik_playback_clock.dart';
import 'package:mconnect/video_app/ik/ik_timed_lyric_text.dart';
import 'package:mconnect/video_app/ik/mobile/ik_mobile_playback.dart';
import 'package:mconnect/video_app/ik/mobile/ik_mobile_scope.dart';
import 'package:mconnect/video_app/multi_source/multi_source_player.dart';

const _song = Song(
  id: 'history-east-wall',
  platform: PlatformType.local,
  name: '东方城墙',
  artists: [],
  duration: Duration(minutes: 6, seconds: 11),
);
const _nextSong = Song(
  id: 'history-second',
  platform: PlatformType.local,
  name: '第二首',
  artists: [],
  duration: Duration(minutes: 4),
);
const _insertedSong = Song(
  id: 'history-inserted',
  platform: PlatformType.local,
  name: '插入歌曲',
  artists: [],
  duration: Duration(minutes: 3),
);
const _mismatchedSourceSong = Song(
  id: 'history-other-source',
  platform: PlatformType.local,
  name: '其他来源歌曲',
  artists: [],
  duration: Duration(minutes: 3),
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    // ignore: invalid_use_of_visible_for_testing_member
    PlatformUtils.setDebugOverride(AppPlatform.android);
  });

  tearDown(() {
    // ignore: invalid_use_of_visible_for_testing_member
    PlatformUtils.setDebugOverride(null);
  });

  testWidgets('最近播放恢复到1:33后迟到的歌词首帧选中并滚到当前行', (tester) async {
    tester.view.physicalSize = const Size(393, 852);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final clock = _Clock(Duration(seconds: 93));
    final player = _Player(
      PlayerState(
        currentSong: _song,
        position: const Duration(seconds: 93),
        duration: _song.duration,
        isPlaying: true,
        playlist: const [_song],
      ),
    );
    final lyrics = Completer<LyricsDocument?>();
    final container = ProviderContainer(
      overrides: [
        playerProvider.overrideWith((ref) => player),
        likesProvider.overrideWith((ref) => _Likes()),
        lyricsProvider.overrideWith((ref) => lyrics.future),
        lyricsOffsetProvider.overrideWith((ref) => LyricsOffsetNotifier()),
        ikAndroidLyricClockProvider.overrideWithValue(clock),
        ikMobileVinylPlayerProvider.overrideWithValue(true),
        ikPlayerLyricBrowseTimeProvider.overrideWithValue(true),
      ],
    );
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MediaQuery(
          data: const MediaQueryData(disableAnimations: true),
          child: MaterialApp(
            home: IkMobileScope.configured(
              onRecent: () {},
              compactDetails: true,
              refinedPages: true,
              child: const IkMobilePlayerPage(onAudio: _ignore),
            ),
          ),
        ),
      ),
    );
    await tester.tap(
      find.byKey(const ValueKey('ik-mobile-player-show-lyrics')),
    );
    await tester.pump();
    expect(find.text('正在加载歌词…'), findsOneWidget);

    lyrics.complete(
      LyricsDocument(
        format: LyricsFormat.lrc,
        lines: [
          for (var second = 0; second < 220; second++)
            LyricsLine(
              timestamp: Duration(seconds: second),
              text: '歌词$second',
            ),
        ],
      ),
    );
    await tester.pump();
    await tester.pump();

    final activeLine = tester.widget<IkTimedLyricText>(
      find.byKey(const ValueKey('ik-mobile-lyric-text-93')),
    );
    expect(activeLine.active, isTrue);
    expect(
      tester
          .widget<IkTimedLyricText>(
            find.byKey(const ValueKey('ik-mobile-lyric-text-0')),
          )
          .active,
      isFalse,
    );

    final row = find.ancestor(
      of: find.byKey(const ValueKey('ik-mobile-lyric-text-93')),
      matching: find.byType(InkWell),
    );
    final rowBox = tester.renderObject<RenderBox>(row.first);
    final viewport = tester.renderObject<RenderBox>(
      find.byKey(const ValueKey('ik-mobile-lyrics-scroll')),
    );
    final rowCenter = rowBox.localToGlobal(rowBox.size.center(Offset.zero));
    final viewportCenter = viewport.localToGlobal(
      Offset(0, viewport.size.height / 2),
    );
    expect((rowCenter.dy - viewportCenter.dy).abs(), lessThan(24));
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    container.dispose();
    await clock.close();
  });

  testWidgets('歌单队列保存后重启可恢复来源，混入新歌或普通列表替换后清除来源', (tester) async {
    final store = _QueueStore();
    final audio = _DelayedStartAudio();
    PlayerNotifier createPlayer(_DelayedStartAudio controller) =>
        PlayerNotifier(
          audioController: controller,
          playbackMemoryStore: store,
          playbackMemorySaveInterval: Duration.zero,
          notificationController: const NoopPlaybackNotificationController(),
          keepAliveController: const NoopPlaybackKeepAliveController(),
          playbackHealthCheckInterval: Duration.zero,
          stuckWatchdogInterval: Duration.zero,
        );
    final player = createPlayer(audio);
    await tester.pump();
    const songs = [_song, _nextSong];
    await player.playPlaylist(const PlaylistQueue(songs, '晨间'));
    await player.flushPlaybackMemory();
    expect(store.data?['playlistName'], '晨间');
    await player.playPlaylist(const PlaylistQueue(songs, '傍晚'), startIndex: 1);
    player.moveInQueue(1, 0);
    player.toggleShuffle();
    await player.flushPlaybackMemory();
    final saved = Map.of(store.data!);
    expect(saved['playlistName'], '傍晚');
    for (final value in [null, 123, '  ']) {
      final old = Map.of(saved)..remove('playlistName');
      if (value != null) old['playlistName'] = value;
      final memory = PlayerPlaybackMemory.fromJson(old)!;
      expect(memory.playlist, hasLength(2));
      expect(memory.toJson(), isNot(contains('playlistName')));
    }
    player.dispose();
    await tester.pump();
    // PlayerNotifier.dispose() owns and closes its audio controller. Reusing
    // the first fake here makes the second instance publish into closed
    // streams and hang while recreating the player.
    final restoredAudio = _DelayedStartAudio();
    final restored = createPlayer(restoredAudio);
    await tester.pump();
    await restored.flushPlaybackMemory();
    expect(store.data?['playlistName'], '傍晚');
    await restored.removeFromQueue(_song.dedupeKey);
    await restored.flushPlaybackMemory();
    expect(store.data?['playlistName'], '傍晚');
    restored.playNext(_song);
    await restored.flushPlaybackMemory();
    expect(store.data, isNot(contains('playlistName')));
    await restored.playPlaylist(const PlaylistQueue(songs, '晨间'));
    await restored.playPlaylist(songs);
    await restored.flushPlaybackMemory();
    expect(store.data, isNot(contains('playlistName')));
    restored.dispose();
    await tester.pump();
    await restoredAudio.dispose();
    await audio.dispose();
  });

  testWidgets('下一首按当前歌单来源保留队列包装，来源不符沿用旧接口并清除来源', (tester) async {
    final store = _QueueStore();
    final audio = _DelayedStartAudio();
    final player = PlayerNotifier(
      audioController: audio,
      playbackMemoryStore: store,
      playbackMemorySaveInterval: Duration.zero,
      notificationController: const NoopPlaybackNotificationController(),
      keepAliveController: const NoopPlaybackKeepAliveController(),
      playbackHealthCheckInterval: Duration.zero,
      stuckWatchdogInterval: Duration.zero,
    );
    final container = ProviderContainer(
      overrides: [playerProvider.overrideWith((ref) => player)],
    );
    addTearDown(container.dispose);
    await tester.pump();
    await player.playPlaylist(const PlaylistQueue([_song, _nextSong], '晨间'));

    player.playNextFromPlaylist(_insertedSong, '晨间');
    await player.flushPlaybackMemory();
    final sameSource = container.read(playerProvider);
    expect(sameSource.playlist, isA<PlaylistQueue>());
    expect((sameSource.playlist as PlaylistQueue).name, '晨间');
    expect(sameSource.playlist, [_song, _insertedSong, _nextSong]);
    expect(store.data?['playlistName'], '晨间');

    player.playNextFromPlaylist(_mismatchedSourceSong, '其他歌单');
    await player.flushPlaybackMemory();
    final mismatchedSource = container.read(playerProvider);
    expect(mismatchedSource.playlist, isNot(isA<PlaylistQueue>()));
    expect(mismatchedSource.playlist, [
      _song,
      _mismatchedSourceSong,
      _insertedSong,
      _nextSong,
    ]);
    expect(store.data, isNot(contains('playlistName')));

    container.dispose();
    await tester.pump();
    await audio.dispose();
  });

  testWidgets('Android最近播放及快速连续切歌的瞬态false不会让迷你播放器闪成播放键', (tester) async {
    final audio = _DelayedStartAudio();
    final notifier = PlayerNotifier(
      audioController: audio,
      playbackMemoryStore: const NoopPlayerPlaybackMemoryStore(),
      playbackMemorySaveInterval: Duration.zero,
      notificationController: const NoopPlaybackNotificationController(),
      keepAliveController: const NoopPlaybackKeepAliveController(),
      playbackHealthCheckInterval: Duration.zero,
      stuckWatchdogInterval: Duration.zero,
    );
    final container = ProviderContainer(
      overrides: [
        playerProvider.overrideWith((ref) => notifier),
        sourcePlaybackViewProvider.overrideWith(
          (ref) => const SourcePlaybackView(),
        ),
      ],
    );
    addTearDown(container.dispose);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(
          home: Scaffold(body: IkMobileMiniPlayer(onOpen: _ignore)),
        ),
      ),
    );

    await notifier.playPlaylist(const [_song]);
    await notifier.playPlaylist(const [_nextSong]);
    expect(container.read(playerProvider).currentSong, _nextSong);
    await tester.pump();
    audio.emitTransientFalse();
    await tester.pump();
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('ik-mobile-mini-toggle')),
        matching: find.byIcon(Icons.play_arrow_rounded),
      ),
      findsNothing,
    );

    audio.emitPlaying();
    await tester.pump();
    expect(
      tester
          .widget<Icon>(
            find.descendant(
              of: find.byKey(const ValueKey('ik-mobile-mini-toggle')),
              matching: find.byType(Icon),
            ),
          )
          .icon,
      Icons.pause_rounded,
    );
    await notifier.pause();
    await tester.pump();
    expect(
      tester
          .widget<Icon>(
            find.descendant(
              of: find.byKey(const ValueKey('ik-mobile-mini-toggle')),
              matching: find.byType(Icon),
            ),
          )
          .icon,
      Icons.play_arrow_rounded,
    );
    await tester.pumpWidget(const SizedBox.shrink());
    notifier.dispose();
    await tester.pump();
    await audio.dispose();
  });

  testWidgets('Android未收到playing确认时12秒watchdog复位播放意图并显示错误入口', (tester) async {
    final audio = _DelayedStartAudio();
    final notifier = PlayerNotifier(
      audioController: audio,
      playbackMemoryStore: const NoopPlayerPlaybackMemoryStore(),
      playbackMemorySaveInterval: Duration.zero,
      notificationController: const NoopPlaybackNotificationController(),
      keepAliveController: const NoopPlaybackKeepAliveController(),
      playbackHealthCheckInterval: Duration.zero,
      stuckWatchdogInterval: Duration.zero,
    );
    final container = ProviderContainer(
      overrides: [
        playerProvider.overrideWith((ref) => notifier),
        sourcePlaybackViewProvider.overrideWith(
          (ref) => const SourcePlaybackView(),
        ),
      ],
    );

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(
          home: Scaffold(body: IkMobileMiniPlayer(onOpen: _ignore)),
        ),
      ),
    );
    await notifier.playPlaylist(const [_song]);
    expect(container.read(playerProvider).isTransitioning, isTrue);
    expect(container.read(playerProvider).isPlaying, isTrue);

    await tester.pump(const Duration(seconds: 12));

    expect(container.read(playerProvider).isTransitioning, isFalse);
    expect(container.read(playerProvider).isPlaying, isFalse);
    expect(
      container.read(playerProvider).error,
      'Playback is taking longer than expected.',
    );
    expect(
      find.byKey(const ValueKey('ik-mobile-mini-details')),
      findsOneWidget,
    );
    await tester.pumpWidget(const SizedBox.shrink());
    container.dispose();
    notifier.dispose();
    await tester.pump();
    await audio.dispose();
  });
}

void _ignore() {}

class _Player extends StateNotifier<PlayerState> implements PlayerNotifier {
  _Player(super.initial);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Likes extends StateNotifier<LikesState> implements LikesNotifier {
  _Likes() : super(const LikesState());

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Clock implements IkPlaybackClockSource {
  _Clock(this._position);

  final Duration _position;
  final StreamController<IkPlaybackClockSnapshot> _events =
      StreamController<IkPlaybackClockSnapshot>.broadcast();

  @override
  Duration get elapsed => Duration.zero;

  @override
  IkPlaybackClockSnapshot get snapshot => IkPlaybackClockSnapshot(
    songKey: 'local:${_song.id}',
    mediaGeneration: 1,
    sequence: 1,
    position: _position,
    duration: _song.duration,
    observedAt: Duration.zero,
    speed: 1,
    paused: false,
    buffering: false,
    status: IkPlaybackClockStatus.sampled,
  );

  @override
  Stream<IkPlaybackClockSnapshot> get snapshots => _events.stream;

  Future<void> close() => _events.close();
}

class _QueueStore implements PlayerPlaybackMemoryStore {
  Map<String, dynamic>? data;

  @override
  Future<PlayerPlaybackMemory?> load() async =>
      PlayerPlaybackMemory.fromJson(data);

  @override
  Future<void> save(PlayerPlaybackMemory memory) async {
    data = memory.toJson();
  }

  @override
  Future<void> clear() async {
    data = null;
  }
}

class _DelayedStartAudio implements PlayerAudioController {
  final StreamController<AudioPlaybackState> _states =
      StreamController<AudioPlaybackState>.broadcast(sync: true);
  final StreamController<Duration> _positions =
      StreamController<Duration>.broadcast(sync: true);
  final Completer<void> _releaseTransientFalse = Completer<void>();
  final Completer<void> _releasePlaying = Completer<void>();
  bool _disposed = false;

  @override
  bool playing = false;

  @override
  Duration position = Duration.zero;

  @override
  double volume = 1;

  @override
  Stream<Duration> get positionStream => _positions.stream;

  @override
  Stream<Duration?> get durationStream => const Stream.empty();

  @override
  Stream<AudioPlaybackState> get playerStateStream => _states.stream;

  void emitTransientFalse() {
    _releaseTransientFalse.complete();
  }

  void emitPlaying() {
    _releasePlaying.complete();
  }

  @override
  Future<void> stop() async {
    playing = false;
    _states.add(
      const AudioPlaybackState(
        playing: false,
        processingState: ProcessingState.idle,
      ),
    );
  }

  @override
  Future<void> setUrl(String url) async {
    position = Duration.zero;
    _states.add(
      const AudioPlaybackState(
        playing: false,
        processingState: ProcessingState.ready,
      ),
    );
  }

  @override
  Future<void> play() async {
    await _releaseTransientFalse.future;
    if (_disposed) return;
    _states.add(
      const AudioPlaybackState(
        playing: false,
        processingState: ProcessingState.ready,
      ),
    );
    await _releasePlaying.future;
    if (_disposed) return;
    playing = true;
    _states.add(
      const AudioPlaybackState(
        playing: true,
        processingState: ProcessingState.ready,
      ),
    );
  }

  @override
  Future<void> pause() async {
    playing = false;
    _states.add(
      const AudioPlaybackState(
        playing: false,
        processingState: ProcessingState.ready,
      ),
    );
  }

  @override
  Future<void> seek(Duration value) async {
    position = value;
    _positions.add(position);
  }

  @override
  Future<void> setVolume(double value) async {
    volume = value;
  }

  @override
  Future<void> applyEqualizer({
    required bool enabled,
    required List<double> bandGains,
  }) async {}

  @override
  Future<void> dispose() async {
    _disposed = true;
    if (!_releaseTransientFalse.isCompleted) {
      _releaseTransientFalse.complete();
    }
    if (!_releasePlaying.isCompleted) _releasePlaying.complete();
    if (!_states.isClosed) await _states.close();
    if (!_positions.isClosed) await _positions.close();
  }
}
