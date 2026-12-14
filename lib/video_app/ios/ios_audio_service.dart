import 'dart:async';

import 'package:audio_service/audio_service.dart';
import 'package:audio_session/audio_session.dart';
import 'package:just_audio/just_audio.dart' as just_audio;

import '../../core/diagnostics/diagnostics_service.dart';
import '../../features/player/data/impulse_audio_capability.dart';
import '../../features/player/data/ik_playback_clock_backend.dart';
import '../../features/player/data/playback_notification_service.dart';
import '../../features/player/data/player_audio_controller.dart';
import '../../features/player/data/spatial_audio_capability.dart';
import '../../models/song.dart';
import 'ios_effects_bridge.dart';
import 'ios_playback_mix.dart';

/// iOS 独立音频入口：锁屏处理器持久存在，播放后端可按原恢复流程重建。
class IosAudioService implements PlaybackNotificationController {
  IosAudioService() : _mix = null;
  IosAudioService.withPlaybackMix(this._mix);

  final IosPlaybackMix? _mix;
  final _handler = IosPlaybackAudioHandler();
  Future<void>? _initializing;
  bool _initialized = false;

  @override
  Future<void> initialize({DiagnosticsService? diagnostics}) async {
    if (_initialized) return;
    final pending = _initializing;
    if (pending != null) return pending;
    final initialization = _initialize(diagnostics);
    _initializing = initialization;
    try {
      await initialization;
      _initialized = true;
    } finally {
      _initializing = null;
    }
  }

  Future<void> _initialize(DiagnosticsService? diagnostics) async {
    _handler.diagnostics = diagnostics;
    try {
      await AudioService.init(
        builder: () => _handler,
        config: const AudioServiceConfig(),
      );
      final mix = _mix;
      if (mix != null) {
        await mix.restore();
      } else {
        final session = await AudioSession.instance;
        await session.configure(const AudioSessionConfiguration.music());
      }
    } catch (error, stack) {
      diagnostics?.recordError('ios_audio.initialize', error, stack);
      rethrow;
    }
  }

  PlayerAudioController createAudioController() {
    final audio = JustAudioController();
    _handler.bindAudioController(audio);
    return _IosPlayerAudioController(audio, _handler);
  }

  @override
  void attach(PlaybackNotificationActions actions) => _handler.attach(actions);

  @override
  void detach() => _handler.detach();

  void setNowPlayingLyric(String key, String? line) =>
      _handler.setNowPlayingLyric(key, line);

  @override
  void update({
    required Song? currentSong,
    required List<Song> playlist,
    required int currentIndex,
    required bool isCurrentSongLiked,
    required bool isFloatingLyricsEnabled,
    required bool isPlaying,
    required Duration position,
    required Duration duration,
  }) {
    _handler.updatePlayback(
      currentSong: currentSong,
      playlist: playlist,
      currentIndex: currentIndex,
      position: position,
      duration: duration,
    );
  }
}

/// 仅发布 iOS 可执行的锁屏操作，歌曲与播放队列仍由原播放器管理。
class IosPlaybackAudioHandler extends BaseAudioHandler {
  DiagnosticsService? diagnostics;
  PlaybackNotificationActions? _actions;
  JustAudioController? _audio;
  final _subscriptions = <StreamSubscription<dynamic>>[];
  Song? _song;
  String? _nowPlayingLyric;
  bool _restoredQueue = false;
  List<Song>? _playlist;
  int _sourceIndex = -1;
  int? _queueIndex;
  Duration _position = Duration.zero;
  Duration _duration = Duration.zero;
  Duration _publishedPosition = Duration.zero;
  Object? _error;

  void attach(PlaybackNotificationActions actions) {
    _actions = actions;
    _publishState();
  }

  void detach() {
    _actions = null;
    _song = null;
    _nowPlayingLyric = null;
    _restoredQueue = false;
    _playlist = null;
    _queueIndex = null;
    queue.add(const []);
    mediaItem.add(null);
    _publishState();
  }

  void bindAudioController(JustAudioController? controller) {
    for (final subscription in _subscriptions) {
      unawaited(subscription.cancel());
    }
    _subscriptions.clear();
    _restoredQueue = false;
    if (!identical(_audio, controller)) _clearNowPlayingLyric();
    _audio = controller;
    _error = null;
    if (controller != null) {
      final player = controller.player;
      bool isCurrent() => identical(_audio, controller);
      _subscriptions.add(
        player.playbackEventStream.listen(
          (_) {
            if (isCurrent()) _publishState();
          },
          onError: (Object error, StackTrace stack) {
            reportError(controller, error, stack);
          },
        ),
      );
      _subscriptions.add(
        player.playingStream.listen((_) {
          if (isCurrent()) _publishState();
        }),
      );
      _subscriptions.add(
        player.speedStream.listen((_) {
          if (isCurrent()) _publishState();
        }),
      );
      _subscriptions.add(
        player.positionStream.listen((position) {
          if (!isCurrent()) return;
          _position = position;
          // 锁屏根据时间自行推进进度；常规位置回传最多每秒一次。
          if (position < _publishedPosition ||
              position - _publishedPosition >= const Duration(seconds: 1)) {
            _publishState();
          }
        }),
      );
      _subscriptions.add(
        player.durationStream.listen((duration) {
          if (!isCurrent()) return;
          _duration = duration ?? Duration.zero;
          _publishMediaItem();
          _publishState();
        }),
      );
    }
    _publishState();
  }

  void unbindAudioController(JustAudioController controller) {
    if (identical(_audio, controller)) bindAudioController(null);
  }

  void clearError(JustAudioController controller) {
    if (!identical(_audio, controller)) return;
    _error = null;
    _publishState();
  }

  void reportError(
    JustAudioController controller,
    Object error,
    StackTrace stack,
  ) {
    if (!identical(_audio, controller)) return;
    if (!identical(_error, error)) {
      diagnostics?.recordError('ios_audio.playback', error, stack);
    }
    _error = error;
    _publishState();
  }

  void updatePlayback({
    required Song? currentSong,
    required List<Song> playlist,
    required int currentIndex,
    required Duration position,
    required Duration duration,
  }) {
    final songChanged =
        currentSong?.id != _song?.id ||
        currentSong?.platform != _song?.platform;
    final structureChanged =
        songChanged ||
        !identical(playlist, _playlist) ||
        currentIndex != _sourceIndex;
    if (songChanged) {
      _nowPlayingLyric = null;
      _restoredQueue =
          currentSong != null && _audio == null && _actions != null;
    }
    _song = currentSong;
    _position = position;
    _duration = duration;
    if (structureChanged) {
      _playlist = playlist;
      _sourceIndex = currentIndex;
      final songs = currentSong == null
          ? const <Song>[]
          : playlist.isEmpty
          ? [currentSong]
          : playlist;
      queue.add(songs.map(createPlaybackMediaItem).toList(growable: false));
      final index = currentSong == null
          ? -1
          : currentIndex >= 0 &&
                currentIndex < songs.length &&
                _sameSong(songs[currentIndex], currentSong)
          ? currentIndex
          : songs.indexWhere((song) => _sameSong(song, currentSong));
      _queueIndex = index < 0 ? null : index;
    }
    _publishMediaItem();
    _publishState();
  }

  void setNowPlayingLyric(String key, String? line) {
    if (key != mediaItem.value?.id) return;
    final text = line?.trim();
    final next = text == null || text.isEmpty ? null : text;
    if (next == _nowPlayingLyric) return;
    final ready =
        _audio?.player.processingState == just_audio.ProcessingState.ready;
    if (next != null && (_error != null || (!ready && !_restoredQueue))) return;
    _nowPlayingLyric = next;
    _publishState();
    _publishMediaItem();
  }

  void _clearNowPlayingLyric() {
    if (_nowPlayingLyric == null) return;
    _nowPlayingLyric = null;
    _publishMediaItem();
  }

  void _publishMediaItem() {
    final song = _song;
    var item = song == null
        ? null
        : createPlaybackMediaItem(song, duration: _duration);
    final line = _nowPlayingLyric;
    if (item != null && line != null) {
      final subtitle = [
        if (item.artist != null) item.artist!,
        item.title,
      ].join('/');
      item = item.copyWith(title: line, artist: subtitle);
    }
    final previous = mediaItem.value;
    // MediaItem 的相等判断只比较 id，迟到的标签与时长需逐字段判断。
    if (item?.id != previous?.id ||
        item?.title != previous?.title ||
        item?.album != previous?.album ||
        item?.artist != previous?.artist ||
        item?.duration != previous?.duration ||
        item?.artUri != previous?.artUri) {
      mediaItem.add(item);
    }
  }

  void _publishState() {
    final player = _audio?.player;
    final hasSong = _song != null;
    final error = _error;
    if (error != null ||
        player?.processingState == just_audio.ProcessingState.idle ||
        player?.processingState == just_audio.ProcessingState.completed ||
        player?.processingState == just_audio.ProcessingState.loading) {
      _clearNowPlayingLyric();
    }
    final playing =
        hasSong &&
        error == null &&
        player?.playing == true &&
        player?.processingState != just_audio.ProcessingState.completed;
    final position = player?.position ?? _position;
    _publishedPosition = position;
    playbackState.add(
      PlaybackState(
        controls: hasSong && _actions != null
            ? [
                MediaControl.skipToPrevious,
                playing ? MediaControl.pause : MediaControl.play,
                MediaControl.skipToNext,
              ]
            : const [],
        systemActions: hasSong && _actions != null
            ? const {MediaAction.seek}
            : const {},
        processingState: !hasSong
            ? AudioProcessingState.idle
            : error != null
            ? AudioProcessingState.error
            : switch (player?.processingState) {
                just_audio.ProcessingState.idle => AudioProcessingState.idle,
                just_audio.ProcessingState.loading =>
                  AudioProcessingState.loading,
                just_audio.ProcessingState.buffering =>
                  AudioProcessingState.buffering,
                just_audio.ProcessingState.completed =>
                  AudioProcessingState.completed,
                just_audio.ProcessingState.ready ||
                null => AudioProcessingState.ready,
              },
        playing: playing,
        updatePosition: position,
        bufferedPosition: player?.bufferedPosition ?? Duration.zero,
        speed: player?.speed ?? 1,
        queueIndex: _queueIndex,
        errorCode: error == null
            ? null
            : error is just_audio.PlayerException
            ? error.code
            : -1,
        errorMessage: error == null
            ? null
            : error is just_audio.PlayerException
            ? error.message ?? '播放失败'
            : '播放失败，请重新选择歌曲',
      ),
    );
  }

  static bool _sameSong(Song first, Song second) =>
      first.id == second.id && first.platform == second.platform;

  @override
  Future<void> play() async => _actions?.play();

  @override
  Future<void> pause() async => _actions?.pause();

  @override
  Future<void> skipToNext() async => _actions?.skipToNext();

  @override
  Future<void> skipToPrevious() async => _actions?.skipToPrevious();

  @override
  Future<void> seek(Duration position) async => _actions?.seek(position);

  @override
  Future<void> stop() async {
    await _actions?.pause();
    await _audio?.stop();
    _restoredQueue = false;
    _clearNowPlayingLyric();
    // 恢复歌曲后可能尚无原生播放器，也必须完成系统停止状态。
    await super.stop();
  }
}

class _IosPlayerAudioController
    implements
        PlayerAudioController,
        PlaybackSpeedCapable,
        SkipSilenceCapable,
        VerifiedEqualizerCapable,
        IosEqualizerPlaybackGate,
        IkPlaybackClockBackend,
        SpatialAudioCapable,
        ImpulseAudioCapable,
        ImpulsePresetCapable,
        ImpulseImportCapable {
  _IosPlayerAudioController(this._audio, this._handler)
    : _effects = IosEffectsBridge(_audio.player);

  final JustAudioController _audio;
  final IosPlaybackAudioHandler _handler;
  final IosEffectsBridge _effects;
  int _loadRequest = 0;

  @override
  bool get playing => _audio.playing;
  @override
  Duration get position => _audio.position;
  @override
  double get volume => _audio.volume;
  @override
  Stream<Duration> get positionStream => _audio.positionStream;
  @override
  Stream<Duration?> get durationStream => _audio.durationStream;
  @override
  Stream<AudioPlaybackState> get playerStateStream => _audio.playerStateStream;
  @override
  double get playbackSpeed => _audio.playbackSpeed;

  @override
  Future<IkPlaybackClockIdentity?> readPlaybackClockIdentity(
    String expectedUrl,
  ) async {
    final source = _audio.player.audioSource;
    if (source is! just_audio.UriAudioSource ||
        source.uri != Uri.tryParse(expectedUrl)) {
      return null;
    }
    return IkPlaybackClockIdentity(owner: source, entryId: expectedUrl);
  }

  @override
  Future<IkPlaybackClockReading?> readPlaybackClock(
    IkPlaybackClockIdentity identity,
  ) async {
    final player = _audio.player;
    if (!identical(player.audioSource, identity.owner)) return null;
    final state = player.processingState;
    return IkPlaybackClockReading(
      identity: identity,
      position: player.position,
      duration: player.duration,
      speed: player.speed,
      paused: !player.playing,
      buffering:
          state == just_audio.ProcessingState.loading ||
          state == just_audio.ProcessingState.buffering,
      seeking: false,
      completed: state == just_audio.ProcessingState.completed,
      idle: state == just_audio.ProcessingState.idle,
      coreIdle: state != just_audio.ProcessingState.ready,
    );
  }

  @override
  Future<void> setUrl(String url) async {
    final request = ++_loadRequest;
    _handler.clearError(_audio);
    try {
      await _effects.preparePlayback();
      if (request != _loadRequest) {
        throw just_audio.PlayerInterruptedException('加载已被更新的播放请求替换');
      }
      await _audio.setUrl(url);
    } catch (error, stack) {
      if (request == _loadRequest &&
          error is! just_audio.PlayerInterruptedException) {
        _handler.reportError(_audio, error, stack);
      }
      rethrow;
    }
  }

  @override
  Future<void> play() => _audio.play();
  @override
  Future<void> pause() => _audio.pause();
  @override
  Future<void> stop() {
    _loadRequest++;
    return _audio.stop();
  }

  @override
  Future<void> seek(Duration position) => _audio.seek(position);
  @override
  Future<void> setVolume(double volume) => _audio.setVolume(volume);
  @override
  Future<void> setPlaybackSpeed(double speed) => _audio.setPlaybackSpeed(speed);

  @override
  Future<void> applyEqualizer({
    required bool enabled,
    required List<double> bandGains,
  }) => _effects.applyEqualizer(enabled: enabled, bandGains: bandGains);

  @override
  Future<void> applyEqualizerVerified({
    required bool enabled,
    required List<double> bandGains,
  }) => _effects.applyEqualizer(
    enabled: enabled,
    bandGains: bandGains,
    verify: true,
  );

  @override
  Future<bool> supportsIosEqualizer() => _effects.supportsIosEqualizer();
  @override
  Future<bool> supportsSpatialAudio() => _effects.supportsSpatialAudio();
  @override
  Future<bool> supportsImpulseAudio() => _effects.supportsImpulseAudio();
  @override
  Future<bool> supportsImpulsePresets() => _effects.supportsImpulsePresets();
  @override
  Future<bool> supportsImpulseImports() => _effects.supportsImpulseImports();
  @override
  Future<void> applySpatialAudio(SpatialSettings settings, int requestId) =>
      _effects.applySpatialAudio(settings, requestId);
  @override
  Future<SpatialProcessingReport> readSpatialAudio() =>
      _effects.readSpatialAudio();
  @override
  Future<void> applyImpulseAudio(ImpulseSettings settings, int requestId) =>
      _effects.applyImpulseAudio(settings, requestId);
  @override
  Future<ImpulseProcessingReport> readImpulseAudio() =>
      _effects.readImpulseAudio();
  @override
  Future<void> importImpulseFile(int presetId, String path) =>
      _effects.importImpulseFile(presetId, path);
  @override
  Future<void> removeImportedImpulse(int presetId) =>
      _effects.removeImportedImpulse(presetId);

  @override
  Future<void> setSkipSilence(bool enabled) async =>
      throw UnsupportedError('skip_silence');

  @override
  Future<void> dispose() async {
    _loadRequest++;
    _handler.unbindAudioController(_audio);
    try {
      await _audio.dispose();
    } finally {
      await _effects.dispose();
    }
  }
}
