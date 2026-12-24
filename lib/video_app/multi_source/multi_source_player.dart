import '../../l10n/ik_impulse_strings.dart';
import '../../l10n/source_strings.dart';

import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:just_audio/just_audio.dart' show ProcessingState;

import '../../features/player/presentation/providers/player_provider.dart';
import '../../core/platform/platform_utils.dart';
import '../../features/player/data/ik_playback_clock_backend.dart';
import '../../features/player/data/impulse_audio_capability.dart';
import '../../features/player/data/media_kit_windows_audio_controller.dart';
import '../../features/player/data/playback_notification_service.dart';
import '../../features/player/data/spatial_audio_capability.dart';
import '../../models/audio_quality.dart';
import '../../models/platform_type.dart';
import '../../models/playlist.dart';
import '../../models/song.dart';
import '../../l10n/ik_source_recovery_strings.dart';
import '../../l10n/ik_media_completion_strings.dart';
import '../../platform/base/music_platform.dart';
import '../custom_source/custom_source_playback.dart';
import '../playback/video_platforms.dart';
import '../playback/video_player_notifier.dart';
import '../ik/ik_user_gain.dart';
import '../ik/ik_playback_clock.dart';
import 'balanced_source_planner.dart';
import 'source_candidates_v3.dart';
import 'source_collection.dart';
import 'source_coordinator.dart';
import 'quick_source_transport.dart';

class SourcePlaybackView {
  const SourcePlaybackView({
    this.message = '',
    this.details = '',
    this.busy = false,
    this.canContinue = false,
    this.automatic = false,
    this.sourceName,
    this.format,
    this.bitrate,
  });
  final String message, details;
  final bool busy, canContinue, automatic;
  final String? sourceName, format;
  final int? bitrate;
}

final sourcePlaybackViewProvider = StateProvider<SourcePlaybackView>(
  (ref) => const SourcePlaybackView(),
);

class _IncompleteMedia {
  _IncompleteMedia(
    this.token,
    this.expected,
    this.onFailure,
    this.playbackState,
    this.onSeekCompletion,
  );

  final CancelToken token;
  final Duration expected;
  final void Function(_IncompleteMedia) onFailure;
  final PlayerState Function() playbackState;
  final void Function(_IncompleteMedia) onSeekCompletion;
  SourceFailure? failure;
  Duration position = Duration.zero;
  Duration? seeking;
  Duration? iosResumeTarget;
  int seekGeneration = 0;
  bool completionDuringSeek = false;
  Duration? completionPosition;
  int? completionSeekGeneration;
  bool started = false, paused = false, stopped = false, reported = false;

  bool shorterThanExpected(Duration actual) {
    final tolerance = (expected.inMicroseconds ~/ 20).clamp(
      const Duration(seconds: 3).inMicroseconds,
      1 << 62,
    );
    return expected > Duration.zero &&
        actual >= Duration.zero &&
        expected.inMicroseconds - actual.inMicroseconds > tolerance;
  }

  bool endedBeforeTail({Duration? at}) {
    if (expected <= Duration.zero) return false;
    final state = playbackState();
    final duration = state.duration == Duration.zero
        ? expected
        : state.duration;
    final actual = at ?? state.position;
    const tolerance = Duration(seconds: 3);
    return duration > tolerance &&
        actual >= Duration.zero &&
        actual + tolerance < duration;
  }

  void reject(SourceFailure error, Duration at) {
    if (failure != null) return;
    failure = error;
    final target = iosResumeTarget;
    position = target != null && target > at ? target : at;
    report();
  }

  void report() {
    if (failure == null || stopped || reported || token.isCancelled) {
      return;
    }
    reported = true;
    onFailure(this);
  }

  void completeSeek(Duration at) {
    if (failure != null || completionPosition != null) return;
    completionPosition = at;
    completionSeekGeneration = seekGeneration;
    onSeekCompletion(this);
  }
}

class PreparedSourceRouter {
  PreparedSourceRouter({
    required this.platformResolver,
    required this.fixedQuality,
  });
  final MusicPlatform Function(PlatformType) platformResolver;
  final AudioLevel Function(PlatformType) fixedQuality;
  ResolvedSource? prepared;
  Song? song;
  bool guarded = false;
  bool _confirmWindowsPlay = false;
  void enableWindowsProgressConfirmedPlay() {
    if (PlatformUtils.isWindows) _confirmWindowsPlay = true;
  }

  IkPlaybackClockController? _playbackClock;
  IkPlaybackClockSource? get playbackClock => _playbackClock;
  void enableWindowsPlaybackClock() {
    if (PlatformUtils.isWindows) {
      _playbackClock ??= IkPlaybackClockController();
    }
  }

  void enableAndroidLyricClock() {
    if (PlatformUtils.isAndroid) {
      _playbackClock ??= IkPlaybackClockController();
    }
  }

  void enableIosPlaybackClock() {
    if (PlatformUtils.isIos) {
      _playbackClock ??= IkPlaybackClockController()
        ..enableSettledSeekReadings();
    }
  }

  CancelToken mediaToken = CancelToken();
  CancelToken? _loadedMediaToken;
  void Function(bool paused)? _onStableTransport;
  void Function(Duration)? _observePosition;
  _IncompleteMedia? _incompleteMedia;
  bool get _hasLoadedMedia =>
      _loadedMediaToken == mediaToken && !mediaToken.isCancelled;
  Duration Function()? timeLeft;
  final failedUrls = <String>{};
  bool seekFailed = false;
  void cancelMedia() {
    _playbackClock?.invalidateMedia();
    _observePosition = null;
    _incompleteMedia = null;
    mediaToken.cancel();
    mediaToken = CancelToken();
    _loadedMediaToken = null;
  }

  AudioLevel quality(PlatformType type) =>
      song?.platform == type && prepared != null
      ? prepared!.candidate.quality
      : fixedQuality(type);
  MusicPlatform platform(PlatformType type) =>
      _PreparedPlatform(platformResolver(type), this);
}

class _PreparedPlatform extends VideoPlaybackPlatform {
  _PreparedPlatform(super.platform, this.router)
    : super(requestedQuality: () => router.quality(platform.platformType));
  final PreparedSourceRouter router;
  @override
  Future<String> getSongUrl(
    String songId, {
    AudioLevel quality = AudioLevel.low,
  }) {
    if (router.song?.id == songId &&
        router.song?.platform == platformType &&
        router.prepared != null) {
      return Future.value(router.prepared!.url.toString());
    }
    if (router.guarded) {
      throw const SourceFailure('cancelled', SourceStrings.oldRequestCancelled);
    }
    return delegate.getSongUrl(songId, quality: quality);
  }
}

typedef MultiSourceResolve = Future<ResolvedSource> Function(
  Song,
  SourceCandidate,
  CancelToken,
);

PlayerAudioController _defaultSourceAudio() {
  if (PlatformUtils.isAndroid) return AudioServicePlayerController.instance;
  if (PlatformUtils.isWindows) return MediaKitWindowsAudioController();
  return JustAudioController();
}

/// 只作用于新增入口：拦截重复坏地址和取消后迟到的播放，保留底层重建能力。
class _SourceAudio
    implements
        PlayerAudioController,
        PlaybackSpeedCapable,
        SkipSilenceCapable,
        VerifiedEqualizerCapable,
        ImpulseAudioCapable,
        ImpulsePresetCapable,
        ImpulseImportCapable,
        VpfImportCapable,
        KugouBuiltinEffectCapable,
        SpatialAudioCapable {
  _SourceAudio(
    this.delegate,
    this.router, {
    IkUserGainController? userGain,
    this.isolateRequests = false,
    this.quickRecovery = false,
    this.loadTimeout = const Duration(seconds: 10),
  }) : _gain = userGain?.attach(
         delegate.setVolume,
         initialVolume: delegate.volume,
       ),
       _clock = router._playbackClock?.attach(
         delegate is IkPlaybackClockBackend
             ? delegate as IkPlaybackClockBackend
             : null,
       );
  final PlayerAudioController delegate;
  final PreparedSourceRouter router;
  final bool isolateRequests;
  final bool quickRecovery;
  final Duration loadTimeout;
  final IkGainBinding? _gain;
  final IkPlaybackClockBinding? _clock;
  int _gainPlayGeneration = 0;
  int? _preparingPlay;
  bool _disposed = false;
  Completer<void>? _pendingWindowsPlay;
  CancelToken? _startedWindowsToken;
  bool _windowsPaused = false;
  int _seekSequence = 0;
  int? _seeking;
  Duration _evidenceFloor = Duration.zero;
  bool get _checksWindowsPlay =>
      router._confirmWindowsPlay &&
      router.guarded &&
      quickRecovery &&
      delegate is MediaKitWindowsAudioController;

  void _interruptWindowsPlay() {
    _windowsPaused = _checksWindowsPlay;
    _pendingWindowsPlay?.complete();
    _pendingWindowsPlay = null;
  }

  @override
  Future<bool> supportsSpatialAudio() => delegate is SpatialAudioCapable
      ? (delegate as SpatialAudioCapable).supportsSpatialAudio()
      : Future.value(false);
  @override
  Future<void> applySpatialAudio(SpatialSettings settings, int requestId) {
    if (delegate is! SpatialAudioCapable) throw UnsupportedError('spatial');
    return (delegate as SpatialAudioCapable).applySpatialAudio(
      settings,
      requestId,
    );
  }

  @override
  Future<SpatialProcessingReport> readSpatialAudio() {
    if (delegate is! SpatialAudioCapable) throw UnsupportedError('spatial');
    return (delegate as SpatialAudioCapable).readSpatialAudio();
  }

  @override
  Future<bool> supportsImpulseAudio() => delegate is ImpulseAudioCapable
      ? (delegate as ImpulseAudioCapable).supportsImpulseAudio()
      : Future.value(false);

  @override
  Future<bool> supportsImpulsePresets() => delegate is ImpulsePresetCapable
      ? (delegate as ImpulsePresetCapable).supportsImpulsePresets()
      : Future.value(false);

  @override
  Future<bool> supportsImpulseImports() => delegate is ImpulseImportCapable
      ? (delegate as ImpulseImportCapable).supportsImpulseImports()
      : Future.value(false);

  @override
  Future<void> importImpulseFile(int presetId, String path) {
    if (delegate is! ImpulseImportCapable) {
      throw UnsupportedError(IkImpulseStrings.importsUnsupported);
    }
    return (delegate as ImpulseImportCapable).importImpulseFile(presetId, path);
  }

  @override
  Future<void> removeImportedImpulse(int presetId) {
    if (delegate is! ImpulseImportCapable) return Future.value();
    return (delegate as ImpulseImportCapable).removeImportedImpulse(presetId);
  }

  @override
  Future<bool> supportsVpfImports() => delegate is VpfImportCapable
      ? (delegate as VpfImportCapable).supportsVpfImports()
      : Future.value(false);

  @override
  Future<void> importVpfFile(int presetId, String path, {String? impulsePath}) {
    if (delegate is! VpfImportCapable) {
      throw UnsupportedError(IkImpulseStrings.vpfUnsupported);
    }
    return (delegate as VpfImportCapable).importVpfFile(
      presetId,
      path,
      impulsePath: impulsePath,
    );
  }

  @override
  Future<void> removeImportedVpf(int presetId) {
    if (delegate is! VpfImportCapable) return Future.value();
    return (delegate as VpfImportCapable).removeImportedVpf(presetId);
  }

  @override
  Future<void> importKugouBuiltin(int presetId, int effectType) {
    if (delegate is! KugouBuiltinEffectCapable) {
      throw UnsupportedError(IkImpulseStrings.kugou3dUnsupported);
    }
    return (delegate as KugouBuiltinEffectCapable).importKugouBuiltin(
      presetId,
      effectType,
    );
  }

  @override
  Future<void> applyImpulseAudio(ImpulseSettings settings, int requestId) {
    if (delegate is! ImpulseAudioCapable) throw UnsupportedError('impulse');
    return (delegate as ImpulseAudioCapable).applyImpulseAudio(
      settings,
      requestId,
    );
  }

  @override
  Future<ImpulseProcessingReport> readImpulseAudio() {
    if (delegate is! ImpulseAudioCapable) throw UnsupportedError('impulse');
    return (delegate as ImpulseAudioCapable).readImpulseAudio();
  }

  CancelToken? _loaded;
  CancelToken? _requestToken;
  bool get _current =>
      (!isolateRequests ||
          (!_disposed &&
              (_requestToken == null ||
                  (_requestToken == router.mediaToken &&
                      _requestToken?.isCancelled == false)))) &&
      (!router.guarded ||
          (_loaded == router.mediaToken && _loaded?.isCancelled == false));
  Stream<T> _events<T>(Stream<T> stream) => stream.transform(
    StreamTransformer<T, T>.fromHandlers(
      handleData: (value, sink) {
        if (_current) sink.add(value);
      },
      handleError: (Object error, StackTrace stack, EventSink<T> sink) {
        if (_current) sink.addError(error, stack);
      },
    ),
  );
  @override
  bool get playing =>
      delegate.playing || (_preparingPlay == _gainPlayGeneration && _current);
  @override
  Duration get position => delegate.position;
  @override
  double get volume => _gain?.volume ?? delegate.volume;
  @override
  Stream<Duration> get positionStream =>
      _events(delegate.positionStream).map((position) {
        if (router._observePosition != null &&
            _loaded == router.mediaToken &&
            delegate.playing) {
          router._observePosition!(position);
        }
        return position;
      });
  @override
  Stream<Duration?> get durationStream => _events(delegate.durationStream);
  @override
  Stream<AudioPlaybackState> get playerStateStream =>
      _events(delegate.playerStateStream).where(_acceptPlaybackState);

  _IncompleteMedia? get _incompleteMedia {
    final context = router._incompleteMedia;
    return (PlatformUtils.isIos ||
                delegate is MediaKitWindowsAudioController) &&
            context?.token == _loaded &&
            context?.token == router.mediaToken &&
            _current
        ? context
        : null;
  }

  bool _acceptPlaybackState(AudioPlaybackState event) {
    final context = _incompleteMedia;
    if (context != null &&
        PlatformUtils.isIos &&
        context.seeking != null &&
        event.processingState != ProcessingState.completed) {
      context.completionDuringSeek = false;
    }
    if (context != null &&
        !context.paused &&
        context.seeking == null &&
        event.playing &&
        event.processingState != ProcessingState.completed) {
      context.completionPosition = null;
      context.completionSeekGeneration = null;
    }
    if (context != null &&
        context.started &&
        !context.stopped &&
        event.processingState == ProcessingState.completed) {
      if (context.failure != null || context.completionPosition != null) {
        return false;
      }
      final target = context.seeking;
      if (target != null && context.expected > Duration.zero) {
        context.completionDuringSeek = true;
        return false;
      }
      // iOS 定位时界面进度可能仍是请求值，完成判定使用播放器实际落点。
      final actual = PlatformUtils.isIos ? delegate.position : null;
      if (context.endedBeforeTail(at: actual)) {
        context.reject(
          const SourceFailure(
            'incomplete',
            IkMediaCompletionStrings.endedEarly,
          ),
          actual ?? delegate.position,
        );
        return false;
      }
    }
    return !_checksWindowsPlay || !_windowsPaused || !event.playing;
  }

  @override
  Future<void> setUrl(String url) async {
    final requestedToken = router.mediaToken;
    _requestToken = requestedToken;
    final clockSong = router.song;
    final clockGeneration = _clock?.beginMedia(
      songKey: clockSong == null
          ? null
          : '${clockSong.platform.name}:${clockSong.id}',
      url: url,
      isCurrent: () =>
          !_disposed &&
          requestedToken == router.mediaToken &&
          !requestedToken.isCancelled &&
          _loaded == requestedToken &&
          _current,
    );
    if (isolateRequests &&
        (_disposed ||
            requestedToken.isCancelled ||
            (router.guarded &&
                (router.prepared?.url.toString() != url ||
                    router.failedUrls.contains(url))))) {
      throw const SourceFailure('load', SourceStrings.invalidAudio);
    }
    final initialRemaining = router.timeLeft?.call() ?? loadTimeout;
    final loadWindow = initialRemaining < loadTimeout
        ? initialRemaining
        : loadTimeout;
    final deadline = isolateRequests && router.guarded
        ? DateTime.now().add(loadWindow)
        : null;
    if (_gain != null) {
      _gainPlayGeneration++;
      if (deadline == null) {
        await _gain.preparePlayback();
      } else {
        try {
          await Future.any<void>([
            _gain.preparePlayback(),
            requestedToken.whenCancel.then(
              (_) => throw const SourceFailure(
                'cancelled',
                SourceStrings.loadCancelled,
              ),
            ),
          ]).timeout(loadWindow);
        } catch (_) {
          _failedLoad(url, requestedToken);
          rethrow;
        }
      }
    }
    if (isolateRequests &&
        (_disposed ||
            requestedToken.isCancelled ||
            requestedToken != router.mediaToken)) {
      throw const SourceFailure('cancelled', SourceStrings.loadCancelled);
    }
    if (!router.guarded) {
      _loaded = null;
      await delegate.setUrl(url);
      if (isolateRequests &&
          (_disposed ||
              requestedToken.isCancelled ||
              requestedToken != router.mediaToken)) {
        throw const SourceFailure('cancelled', SourceStrings.loadCancelled);
      }
      _loaded = requestedToken;
      router._loadedMediaToken = requestedToken;
      if (clockGeneration != null) _clock?.loaded(clockGeneration);
      return;
    }
    final token = router.mediaToken;
    if (router.prepared?.url.toString() != url ||
        router.failedUrls.contains(url)) {
      throw const SourceFailure('load', SourceStrings.invalidAudio);
    }
    final remaining = router.timeLeft?.call() ?? loadTimeout;
    final loadRemaining = deadline?.difference(DateTime.now()) ?? loadTimeout;
    if (remaining <= Duration.zero || loadRemaining <= Duration.zero) {
      if (isolateRequests) _failedLoad(url, token);
      throw const SourceFailure('timeout', SourceStrings.loadBudgetUsed);
    }
    try {
      await Future.any<void>([
        quickRecovery ? _loadWithFeedback(url, token) : delegate.setUrl(url),
        token.whenCancel.then(
          (_) => throw const SourceFailure(
            'cancelled',
            SourceStrings.loadCancelled,
          ),
        ),
      ]).timeout(remaining < loadRemaining ? remaining : loadRemaining);
      if (token.isCancelled) throw token.cancelError!;
      if (isolateRequests && (_disposed || token != router.mediaToken)) {
        throw const SourceFailure('cancelled', SourceStrings.loadCancelled);
      }
      _loaded = token;
      router._loadedMediaToken = token;
      if (clockGeneration != null) _clock?.loaded(clockGeneration);
    } catch (_) {
      if (clockGeneration != null) _clock?.failedMedia(clockGeneration);
      _failedLoad(url, token);
      rethrow;
    }
  }

  void _failedLoad(String url, CancelToken token) {
    if (!isolateRequests ||
        (!token.isCancelled && token == router.mediaToken)) {
      router.failedUrls.add(url);
    }
    if (isolateRequests) {
      token.cancel(SourceStrings.loadCancelled);
      _loaded = null;
      if (router._loadedMediaToken == token) {
        router._loadedMediaToken = null;
      }
    }
  }

  Future<void> _loadWithFeedback(String url, CancelToken token) async {
    final failure = Completer<void>();
    final ready = Completer<void>();
    final subscription = delegate.playerStateStream.listen(
      (_) {},
      onError: (Object error, StackTrace trace) {
        if (!failure.isCompleted) failure.completeError(error, trace);
      },
    );
    final durationSubscription = delegate is MediaKitWindowsAudioController
        ? delegate.durationStream.listen((duration) {
            if (duration != null &&
                duration > Duration.zero &&
                !ready.isCompleted) {
              final context = router._incompleteMedia;
              if (context?.token == token &&
                  !token.isCancelled &&
                  context!.shorterThanExpected(duration)) {
                const error = SourceFailure(
                  'incomplete',
                  IkMediaCompletionStrings.shortAudio,
                );
                context.reject(error, Duration.zero);
                if (!failure.isCompleted) failure.completeError(error);
                ready.complete();
              } else {
                ready.complete();
              }
            }
          })
        : null;
    try {
      Future<void> load() async {
        await delegate.setUrl(url);
        if (durationSubscription != null) await ready.future;
      }

      await Future.any<void>([
        load(),
        failure.future,
        token.whenCancel.then(
          (_) => throw const SourceFailure(
            'cancelled',
            SourceStrings.loadCancelled,
          ),
        ),
      ]);
    } finally {
      await subscription.cancel();
      await durationSubscription?.cancel();
    }
  }

  @override
  Future<void> play() {
    if (isolateRequests &&
        (_disposed ||
            _loaded != router.mediaToken ||
            !router._hasLoadedMedia)) {
      return Future.value();
    }
    if (router.guarded &&
        (_loaded != router.mediaToken || _loaded?.isCancelled != false)) {
      return Future.value();
    }
    router._onStableTransport?.call(false);
    final context = _incompleteMedia;
    if (context != null) {
      context.paused = false;
      if (context.failure != null) {
        context.report();
        return Future.value();
      }
      context.started = true;
      context.stopped = false;
      context.completionSeekGeneration = null;
    }
    final gain = _gain;
    final generation = _gainPlayGeneration;
    final token = router.mediaToken;
    if (quickRecovery &&
        router.guarded &&
        delegate is MediaKitWindowsAudioController) {
      return _playReadyForToken(token, generation);
    }
    return _playForToken(token, gain, generation);
  }

  Future<void> _playReadyForToken(CancelToken token, int generation) async {
    try {
      if (generation != _gainPlayGeneration || !_current) return;
      if (_checksWindowsPlay) _windowsPaused = false;
      if (_checksWindowsPlay && !identical(token, _startedWindowsToken)) {
        _startedWindowsToken = token;
        await _playWithPositionEvidence(token);
      } else if (_checksWindowsPlay && _incompleteMedia != null) {
        await _playWithPositionEvidence(token, resume: true);
      } else {
        await delegate.play().timeout(const Duration(seconds: 1));
      }
    } catch (_) {
      if (_disposed ||
          token.isCancelled ||
          token != router.mediaToken ||
          (_checksWindowsPlay && generation != _gainPlayGeneration)) {
        return;
      }
      rethrow;
    }
  }

  Future<void> _playWithPositionEvidence(
    CancelToken token, {
    bool resume = false,
  }) async {
    final remaining = resume
        ? loadTimeout
        : router.timeLeft?.call() ?? loadTimeout;
    final window = remaining < loadTimeout ? remaining : loadTimeout;
    if (window <= Duration.zero) {
      throw TimeoutException(SourceStrings.loadBudgetUsed);
    }
    _interruptWindowsPlay();
    _windowsPaused = false;
    _seeking = null;
    _evidenceFloor = resume ? delegate.position : Duration.zero;
    final interrupt = _pendingWindowsPlay = Completer<void>();
    final advanced = Completer<void>();
    final elapsed = Stopwatch()..start();
    var seekSequence = _seekSequence;
    Duration? previous;
    final subscription = delegate.positionStream.listen((position) {
      if (advanced.isCompleted ||
          interrupt.isCompleted ||
          !_current ||
          !delegate.playing) {
        return;
      }
      if (seekSequence != _seekSequence || position <= _evidenceFloor) {
        previous = null;
      }
      seekSequence = _seekSequence;
      if (_seeking == null && position > _evidenceFloor) {
        if (previous != null && position > previous!) advanced.complete();
        previous = position;
      }
    }, onError: (Object _, StackTrace _) {});
    try {
      final acknowledgment = delegate.play().then<void>((_) {
        if (elapsed.elapsed >= const Duration(seconds: 1)) {
          return advanced.future;
        }
      });
      await Future.any<void>([
        acknowledgment,
        advanced.future,
        interrupt.future,
        token.whenCancel.then<void>((_) {}),
      ]).timeout(window);
    } catch (_) {
      if (interrupt.isCompleted || !_current) return;
      rethrow;
    } finally {
      if (identical(_pendingWindowsPlay, interrupt)) _pendingWindowsPlay = null;
      await subscription.cancel();
    }
  }

  Future<void> _playForToken(
    CancelToken token,
    IkGainBinding? gain,
    int generation,
  ) async {
    try {
      if (gain != null) {
        // 安卓恢复时音量写入先于原生 play。此间再按暂停也要撤销这次播放。
        if (router._onStableTransport != null) _preparingPlay = generation;
        try {
          await gain.preparePlayback();
        } finally {
          if (_preparingPlay == generation) _preparingPlay = null;
        }
        if (generation != _gainPlayGeneration ||
            token != router.mediaToken ||
            !_current) {
          return;
        }
      }
      await delegate.play();
    } catch (_) {
      if (isolateRequests &&
          (_disposed || token.isCancelled || token != router.mediaToken)) {
        return;
      }
      rethrow;
    }
  }

  @override
  Future<void> stop() {
    _clock?.invalidateMedia();
    _incompleteMedia?.stopped = true;
    _interruptWindowsPlay();
    if (_gain != null || _checksWindowsPlay) _gainPlayGeneration++;
    final operation = delegate.stop();
    return quickRecovery &&
            router.guarded &&
            delegate is MediaKitWindowsAudioController
        ? operation.timeout(const Duration(seconds: 1))
        : operation;
  }

  @override
  Future<void> pause() {
    router._onStableTransport?.call(true);
    final clockPause = _clock?.beginPause();
    _incompleteMedia?.paused = true;
    _interruptWindowsPlay();
    if (_gain != null || _checksWindowsPlay) _gainPlayGeneration++;
    final operation = delegate.pause();
    if (clockPause != null) {
      unawaited(
        operation.then<void>(
          (_) => _clock?.finishPause(clockPause),
          onError: (Object _, StackTrace _) =>
              _clock?.finishPause(clockPause, succeeded: false),
        ),
      );
    }
    return quickRecovery &&
            router.guarded &&
            delegate is MediaKitWindowsAudioController
        ? operation.timeout(const Duration(seconds: 1))
        : operation;
  }

  @override
  Future<void> seek(Duration value) async {
    final clockSeek = _clock?.beginSeek(value);
    final context = _incompleteMedia;
    context?.seeking = value;
    if (context != null && PlatformUtils.isIos) {
      context.completionDuringSeek = false;
    }
    context?.completionSeekGeneration = null;
    final completionGeneration = context == null
        ? null
        : ++context.seekGeneration;
    var completedSeek = false;
    final sequence = _pendingWindowsPlay == null ? null : ++_seekSequence;
    if (sequence != null) {
      _seeking = sequence;
      _evidenceFloor = value;
    }
    final token = router.mediaToken;
    if (_loaded == token) router._observePosition = null;
    try {
      final operation = delegate.seek(value);
      await (context != null &&
              !PlatformUtils.isIos &&
              context.expected > Duration.zero
          ? operation.timeout(const Duration(seconds: 2))
          : operation);
      completedSeek = true;
    } catch (_) {
      if (isolateRequests &&
          (_disposed || token.isCancelled || token != router.mediaToken)) {
        return;
      }
      router.seekFailed = true;
      rethrow;
    } finally {
      if (clockSeek != null) {
        _clock?.finishSeek(clockSeek, succeeded: completedSeek);
      }
      if (context != null && completionGeneration == context.seekGeneration) {
        context.seeking = null;
        if (PlatformUtils.isIos) {
          context.iosResumeTarget = completedSeek ? value : null;
        }
        if (context.completionDuringSeek &&
            !context.stopped &&
            identical(context, _incompleteMedia)) {
          context.completionDuringSeek = false;
          final actual = delegate.position;
          final endedAt =
              !PlatformUtils.isIos && completedSeek && value > actual
              ? value
              : actual;
          if (context.endedBeforeTail(at: endedAt)) {
            context.reject(
              const SourceFailure(
                'incomplete',
                IkMediaCompletionStrings.endedEarly,
              ),
              endedAt,
            );
          } else {
            context.completeSeek(endedAt);
          }
        }
        if (completedSeek &&
            delegate.playing &&
            context.endedBeforeTail(at: delegate.position)) {
          context.completionPosition = null;
        }
      }
      if (_seeking == sequence) _seeking = null;
    }
  }

  @override
  Future<void> setVolume(double value) =>
      _gain?.setLogicalVolume(value) ?? delegate.setVolume(value);
  @override
  Future<void> applyEqualizer({
    required bool enabled,
    required List<double> bandGains,
  }) => delegate.applyEqualizer(enabled: enabled, bandGains: bandGains);
  @override
  Future<void> applyEqualizerVerified({
    required bool enabled,
    required List<double> bandGains,
  }) {
    final controller = delegate;
    if (controller is! VerifiedEqualizerCapable) {
      throw UnsupportedError('equalizer');
    }
    return (controller as VerifiedEqualizerCapable).applyEqualizerVerified(
      enabled: enabled,
      bandGains: bandGains,
    );
  }

  @override
  double get playbackSpeed => delegate is PlaybackSpeedCapable
      ? (delegate as PlaybackSpeedCapable).playbackSpeed
      : 1;
  @override
  Future<void> setPlaybackSpeed(double speed) async {
    if (delegate is PlaybackSpeedCapable) {
      await (delegate as PlaybackSpeedCapable).setPlaybackSpeed(speed);
    }
  }

  @override
  Future<void> setSkipSilence(bool enabled) async {
    if (delegate is SkipSilenceCapable) {
      await (delegate as SkipSilenceCapable).setSkipSilence(enabled);
    }
  }

  @override
  Future<void> dispose() {
    _clock?.dispose();
    _incompleteMedia?.stopped = true;
    _interruptWindowsPlay();
    _disposed = true;
    if (router._loadedMediaToken == _loaded) {
      router._loadedMediaToken = null;
    }
    if (_gain != null) _gainPlayGeneration++;
    _gain?.close();
    return delegate.dispose();
  }
}

/// 多源解析在旧播放器单次取流计时器外；每次只装载已准备好的候选。
class MultiSourceVideoPlayerNotifier extends VideoPlayerNotifier {
  MultiSourceVideoPlayerNotifier({
    required this.settings,
    required this.router,
    required this.resolve,
    this.onProgress,
    this.preservePlaybackOnSettingsChange = false,
    this.quickSourceRecovery = false,
    this.quickResolveTimeout = const Duration(seconds: 3),
    this.quickLoadTimeout = const Duration(seconds: 3),
    this.quickBudget = const Duration(seconds: 9),
    this.balancedPlanner,
    this.smartBalancedEnabled,
    CustomSourcePlaybackFallback? legacyFallback,
    PlayerAudioController? audioController,
    PlayerAudioController Function()? audioControllerFactory,
    IkUserGainController? userGain,
    super.playbackMemoryStore,
    super.notificationController,
    super.keepAliveController,
    super.isSongLiked,
    super.toggleSongLike,
    super.offlineFilePathResolver,
    super.isOfflineModeEnabled,
  }) : _offlinePath = offlineFilePathResolver,
       _offlineMode = isOfflineModeEnabled,
       _legacyFallback = legacyFallback,
       super(
         platformResolver: router.platform,
         requestedQuality: router.quality,
         audioDisposeTimeout: quickSourceRecovery && PlatformUtils.isWindows
             ? const Duration(milliseconds: 500)
             : const Duration(seconds: 3),
         audioController: audioController == null
             ? null
             : _SourceAudio(
                 audioController,
                 router,
                 userGain: userGain,
                 isolateRequests:
                     preservePlaybackOnSettingsChange || quickSourceRecovery,
                 quickRecovery: quickSourceRecovery,
                 loadTimeout: quickSourceRecovery
                     ? quickLoadTimeout
                     : const Duration(seconds: 10),
               ),
         audioControllerFactory: () => _SourceAudio(
           (audioControllerFactory ?? _defaultSourceAudio)(),
           router,
           userGain: userGain,
           isolateRequests:
               preservePlaybackOnSettingsChange || quickSourceRecovery,
           quickRecovery: quickSourceRecovery,
           loadTimeout: quickSourceRecovery
               ? quickLoadTimeout
               : const Duration(seconds: 10),
         ),
         customSourceFallback: legacyFallback,
       ) {
    settings.addListener(_settingsChanged);
    _unlisten = addListener((value) {
      if (preservePlaybackOnSettingsChange &&
          _settingsPending &&
          !_advancing &&
          !_paused &&
          !router.guarded &&
          _multiEnabled &&
          _song != null &&
          value.currentSong == _song &&
          value.error != null) {
        _advancing = true;
        final generation = _generation;
        scheduleMicrotask(() {
          if (mounted && generation == _generation && !_paused) {
            unawaited(_start(_song!, value.position));
          }
        });
        return;
      }
      final session = _session;
      if (_advancing ||
          _paused ||
          session == null ||
          session.cancelled ||
          _active == null ||
          value.error == null) {
        return;
      }
      if (value.currentSong != _song) return;
      final source = _active!;
      final incomplete = router._incompleteMedia?.failure;
      final renew = incomplete == null
          ? (!_sessionResilient && session is! AutomaticSourceSession) ||
                _activeHeard
          : !_incompleteRenewed &&
                (_activeHeard ||
                    (PlatformUtils.isIos && session.budgetExpired));
      if (incomplete != null) {
        balancedPlanner?.forgetSuccess(_song!, source.candidate);
        if (renew) _incompleteRenewed = true;
      }
      _active = null;
      _activeHeard = false;
      session.failed(
        source,
        incomplete ?? SourceFailure('playback', value.error!),
      );
      if (preservePlaybackOnSettingsChange || quickSourceRecovery) {
        router.failedUrls.add(source.url.toString());
        router.cancelMedia();
        router.prepared = null;
      }
      if (preservePlaybackOnSettingsChange && _settingsPending) {
        session.cancel();
        _createSession(_song!);
      }
      if (renew) _session?.renewBudget();
      _advancing = true;
      final generation = _generation;
      scheduleMicrotask(() => _advance(generation, value.position));
    }, fireImmediately: false);
  }
  final SourceSettings settings;
  final PreparedSourceRouter router;
  final MultiSourceResolve resolve;
  final bool preservePlaybackOnSettingsChange;
  final bool quickSourceRecovery;
  final Duration quickResolveTimeout, quickLoadTimeout, quickBudget;
  final BalancedSourcePlanner? balancedPlanner;
  final bool Function()? smartBalancedEnabled;
  bool get _balanced =>
      balancedPlanner != null && smartBalancedEnabled?.call() == true;
  Duration? _automaticSearchLimit;
  Duration _hedgeDelay = const Duration(seconds: 1);
  bool _adaptiveSourceHedging = false;
  final _automaticHeard = Expando<void Function()>();
  void Function(String, Map<String, Object?>)? _sourceTiming;

  void enableSourceTiming(
    void Function(String, Map<String, Object?>) callback,
  ) {
    _sourceTiming = callback;
  }

  void recordSourceTiming(String event, Map<String, Object?> fields) {
    try {
      _sourceTiming?.call(event, fields);
    } catch (_) {
      // 诊断回调失败不能中断正常取源和播放。
    }
  }

  void enableAdaptiveSourceHedging() => _adaptiveSourceHedging = true;

  void enableAutomaticSourcePlayback({
    Duration searchTimeout = const Duration(seconds: 30),
    Duration hedgeDelay = const Duration(seconds: 1),
  }) {
    _automaticSearchLimit = searchTimeout;
    _hedgeDelay = hedgeDelay;
  }

  void Function()? _attemptHeard;
  final void Function(SourcePlaybackView)? onProgress;
  final OfflineFilePathResolver? _offlinePath;
  final bool Function()? _offlineMode;
  final CustomSourcePlaybackFallback? _legacyFallback;
  late final void Function() _unlisten;
  SourceSession? _session;
  ResolvedSource? _active;
  Song? _song;
  int _generation = 0;
  bool _advancing = false, _paused = false;
  Future<void>? _loading;
  SourceCollection? _sessionPolicy;
  bool _sessionBalanced = false;
  bool _officialStandardOnTimeout = false;
  bool _resilientBalancedRecovery = false;
  bool _sessionResilient = false;
  bool _activeHeard = false;
  bool _incompleteRecovery = false;
  bool _sessionIncomplete = false;
  bool _incompleteRenewed = false;
  bool _settingsPending = false;
  Set<String> _failedHosts = {};

  void enableIncompleteMediaRecovery() => _incompleteRecovery = true;

  /// 安卓预览可在同一已装载音轨上暂停和恢复，音源设置的变更策略独立。
  void enableAndroidStableMediaResume() {
    if (!PlatformUtils.isAndroid) return;
    router._onStableTransport = (paused) {
      if (!_hasStableMedia) return;
      _paused = paused;
      if (paused) {
        router._observePosition = null;
        _attemptHeard = null;
      }
    };
  }

  void _reportIncomplete(
    _IncompleteMedia context,
    int generation,
    ResolvedSource source,
  ) {
    if (!mounted ||
        generation != _generation ||
        !identical(router._incompleteMedia, context) ||
        context.token != router.mediaToken ||
        context.token.isCancelled ||
        context.failure == null) {
      return;
    }
    final song = _song;
    if (song != null) balancedPlanner?.forgetSuccess(song, source.candidate);
    router._observePosition = null;
    _attemptHeard = null;
    if (_paused || _advancing || !identical(_active, source)) return;
    state = state.copyWith(
      isPlaying: false,
      position: context.position,
      error: () => context.failure!.message,
    );
  }

  void _reportSeekCompletion(
    _IncompleteMedia context,
    int generation,
    ResolvedSource source,
  ) {
    final seekGeneration = context.completionSeekGeneration;
    final position = context.completionPosition;
    if (_advancing || seekGeneration == null || position == null) return;
    bool current() =>
        mounted &&
        generation == _generation &&
        identical(router._incompleteMedia, context) &&
        context.token == router.mediaToken &&
        !context.token.isCancelled &&
        !context.stopped &&
        context.failure == null &&
        context.seekGeneration == seekGeneration &&
        context.completionSeekGeneration == seekGeneration &&
        context.completionPosition == position &&
        !_advancing &&
        identical(_active, source) &&
        state.currentSong == _song;
    scheduleMicrotask(() {
      if (!current()) return;
      state = state.copyWith(
        isPlaying: false,
        isTransitioning: false,
        position: position,
      );
      if (!current()) return;
      context.completionSeekGeneration = null;
      if (!_paused) unawaited(skipToNext());
    });
  }

  bool get _multiEnabled =>
      _balanced ||
      settings.value.autoSwitch ||
      settings.value.highestQuality ||
      settings.value.sourceFirst;

  bool get _hasStableMedia =>
      !_advancing &&
      _loading == null &&
      !state.isTransitioning &&
      state.error == null &&
      state.currentSong == _song &&
      router._hasLoadedMedia &&
      (!router.guarded || (_active != null && _session?.cancelled == false));

  bool get _usesManagedPlayback =>
      _multiEnabled ||
      (quickSourceRecovery &&
          state.currentSong?.platform != PlatformType.local) ||
      (preservePlaybackOnSettingsChange &&
          router.guarded &&
          state.currentSong == _song);

  /// 可由新版入口扩展平台；旧入口仍使用原候选规则。
  List<SourceCandidate> candidatesFor(Song song, AudioLevel quality) =>
      buildSourceCandidates(song, quality, settings.value);
  List<String> exclusionsFor(Song song, AudioLevel quality) =>
      sourceExclusions(song, quality, settings.value);
  void _settingsChanged() {
    balancedPlanner?.configure(settings.value);
    if (!_balanced &&
        !_sessionIncomplete &&
        _session is! AutomaticSourceSession) {
      router._observePosition = null;
    }
    if (preservePlaybackOnSettingsChange) {
      _settingsPending = true;
      if (_hasStableMedia) return;
    }
    final wasGuarded = router.guarded;
    cancelSourceAttempts();
    if (wasGuarded) unawaited(super.pause());
  }

  void cancelSourceAttempts() {
    _attemptHeard = null;
    _generation++;
    _session?.cancel();
    router.cancelMedia();
    _active = null;
    _activeHeard = false;
    _sessionResilient = false;
    _sessionIncomplete = false;
    _incompleteRenewed = false;
    _sessionPolicy = null;
    router.prepared = null;
    _advancing = false;
    if (mounted && state.isTransitioning) {
      state = state.copyWith(
        isTransitioning: false,
        isPlaying: false,
        error: () => null,
      );
    }
    onProgress?.call(
      SourcePlaybackView(automatic: _automaticSearchLimit != null),
    );
  }

  void enableOfficialStandardOnTimeout() => _officialStandardOnTimeout = true;

  void enableResilientBalancedRecovery() => _resilientBalancedRecovery = true;

  @override
  Future<void> playSong(Song song) => _start(song, Duration.zero);

  Future<void> _start(
    Song song,
    Duration position, {
    AudioLevel? qualityOverride,
    bool preferHighest = false,
  }) async {
    cancelSourceAttempts();
    final generation = _generation;
    final startWatch = Stopwatch()..start();
    recordSourceTiming('play_start', {
      'generation': generation,
      'song': song.id,
      'platform': song.platform.name,
    });
    await _loading;
    if (generation != _generation || !mounted) return;
    _paused = false;
    _settingsPending = false;
    _song = song;
    router.song = song;
    router.failedUrls.clear();
    _failedHosts = {};
    router.guarded =
        (_multiEnabled || quickSourceRecovery) &&
        song.platform != PlatformType.local;
    if (!router.guarded) {
      await super.playSong(song);
      if (preservePlaybackOnSettingsChange &&
          mounted &&
          generation == _generation &&
          state.error == null &&
          position > Duration.zero) {
        await super.seek(position);
      }
      return;
    }
    if (_offlineMode?.call() == true && _offlinePath != null) {
      final local = await _offlinePath(song);
      if (generation != _generation || !mounted) return;
      if (local != null) {
        router.guarded = false;
        await super.playSong(song);
        if (preservePlaybackOnSettingsChange &&
            mounted &&
            generation == _generation &&
            state.error == null &&
            position > Duration.zero) {
          await super.seek(position);
        }
        return;
      }
    }
    await super.pause();
    if (generation != _generation || !mounted) return;
    final previous = state.playlist;
    final queue = [...previous];
    var index = queue.indexWhere((s) => s == song);
    if (index < 0) {
      index = queue.length;
      queue.add(song);
    }
    state = state.copyWith(
      currentSong: song,
      playlist: queue.length == previous.length
          ? PlaylistQueue.preserveSource(previous, queue)
          : queue,
      currentIndex: index,
      position: position,
      duration: song.duration,
      isPlaying: false,
      isTransitioning: true,
      error: () => null,
    );
    _createSession(
      song,
      qualityOverride: qualityOverride,
      preferHighest: preferHighest,
    );
    recordSourceTiming('session_start', {
      'generation': generation,
      'elapsedMs': startWatch.elapsedMilliseconds,
    });
    await _advance(generation, position);
  }

  void _createSession(
    Song song, {
    AudioLevel? qualityOverride,
    bool preferHighest = false,
  }) {
    final automatic = _automaticSearchLimit != null;
    final policy = automatic && preferHighest
        ? settings.value.copyWith(highestQuality: true)
        : settings.value;
    _sessionPolicy = policy;
    _settingsPending = false;
    final failedHosts = _failedHosts;
    final planner = _balanced ? balancedPlanner : null;
    _sessionBalanced = planner != null;
    final resilient =
        _resilientBalancedRecovery &&
        PlatformUtils.isWindows &&
        quickSourceRecovery &&
        planner != null &&
        policy.autoSwitch &&
        qualityOverride == null;
    _sessionResilient = resilient;
    _sessionIncomplete =
        _incompleteRecovery &&
        quickSourceRecovery &&
        song.platform != PlatformType.local &&
        (PlatformUtils.isIos ||
            (PlatformUtils.isWindows &&
                policy.autoSwitch &&
                qualityOverride == null));
    _incompleteRenewed = false;
    _activeHeard = false;
    Duration resolveWindow(SourceCandidate candidate) =>
        Duration(seconds: candidate.official ? 5 : 8);
    final quality = qualityOverride ?? router.fixedQuality(song.platform);
    final allTiers = planner == null || (automatic && qualityOverride != null)
        ? null
        : policy.copyWith(highestQuality: true);
    final candidatePolicy =
        allTiers ?? (automatic && preferHighest ? policy : null);
    final useLegacyHttp =
        quickSourceRecovery &&
        !policy.autoSwitch &&
        !policy.highestQuality &&
        !policy.sourceFirst &&
        _legacyFallback?.config()?.id != 'lx';
    late final SourceSession session;
    final timingGeneration = _generation;
    final sessionWatch = Stopwatch()..start();
    final timedAttempts = <SourceAttempt, SourceStage>{};
    void trace(String event, SourceCandidate candidate) {
      recordSourceTiming(event, {
        'generation': timingGeneration,
        'elapsedMs': sessionWatch.elapsedMilliseconds,
        'source': candidate.name,
        'quality': candidate.quality.name,
        'official': candidate.official,
      });
    }

    final createSession =
        _officialStandardOnTimeout &&
            quickSourceRecovery &&
            planner != null &&
            policy.autoSwitch &&
            policy.sourceFirst
        ? OfficialStandardOnTimeoutSession.new
        : SourceSession.new;
    final exclusions = candidatePolicy == null
        ? exclusionsFor(song, quality)
        : sourceExclusionsV3(song, quality, candidatePolicy);
    var candidates = candidatePolicy == null
        ? candidatesFor(song, quality)
        : buildSourceCandidatesV3(song, quality, candidatePolicy);
    if (allTiers != null && planner != null) {
      candidates = (resilient ? planner.planResilient : planner.plan)(
        song,
        policy,
        candidates,
      );
    }
    final keepQualityOrder = planner == null || qualityOverride != null;
    Future<ResolvedSource> resolveCandidate(
      SourceCandidate candidate,
      CancelToken token,
    ) async {
      trace('resolve_start', candidate);
      final heard = (automatic ? balancedPlanner : planner)?.beginAttempt(
        song,
        candidate,
      );
      if (!automatic) _attemptHeard = heard;
      var transportTimeout = quickResolveTimeout;
      if (resilient) {
        final window = resolveWindow(candidate);
        final remaining = session.timeLeft;
        transportTimeout = remaining < window ? remaining : window;
      }
      final ResolvedSource result;
      try {
        result = quickSourceRecovery
            ? await QuickSourceTransport.run(
                token,
                () => _resolveQuickSource(
                  song,
                  candidate,
                  token,
                  useLegacyHttp: useLegacyHttp,
                ),
                failedHosts: failedHosts,
                timeout: transportTimeout,
              )
            : await resolve(song, candidate, token);
      } catch (error) {
        recordSourceTiming('resolve_error', {
          'generation': timingGeneration,
          'elapsedMs': sessionWatch.elapsedMilliseconds,
          'source': candidate.name,
          'quality': candidate.quality.name,
          'code': sourceFailure(error).code,
          'cancelled': token.isCancelled,
        });
        if (automatic &&
            _adaptiveSourceHedging &&
            identical(_session, session) &&
            !token.isCancelled) {
          balancedPlanner?.observeSourceFailure(
            song,
            candidate,
            sourceFailure(error),
          );
        }
        rethrow;
      }
      trace('resolve_done', candidate);
      if (automatic &&
          heard != null &&
          identical(result.candidate, candidate)) {
        _automaticHeard[result] = heard;
      }
      return result;
    }

    void report() {
      if (_sourceTiming != null) {
        for (final attempt in session.attempts) {
          if (timedAttempts[attempt] == attempt.stage) continue;
          timedAttempts[attempt] = attempt.stage;
          trace('candidate_${attempt.stage.name}', attempt.candidate);
        }
      }
      if (identical(_session, session)) _report();
    }

    final timeout = quickSourceRecovery
        ? quickResolveTimeout
        : const Duration(seconds: 15);
    if (automatic) {
      final automaticPlanner = balancedPlanner;
      if (automaticPlanner != null) {
        candidates =
            (_adaptiveSourceHedging
            ? automaticPlanner.orderAdaptiveBackups
            : automaticPlanner.orderBackups)(
              song,
              policy,
              candidates,
              keepQualityOrder: keepQualityOrder,
            );
      }
      session = AutomaticSourceSession(
        candidates: candidates,
        resolve: resolveCandidate,
        exclusions: exclusions,
        onChanged: report,
        allowParallel: policy.autoSwitch,
        sameQualityOnly: keepQualityOrder,
        promoteOfficialStandardOnTimeout:
            !keepQualityOrder &&
            policy.autoSwitch &&
            policy.sourceFirst &&
            _officialStandardOnTimeout,
        budget: _automaticSearchLimit!,
        hedgeDelay: _hedgeDelay,
        firstProbeTimeoutFor:
            _adaptiveSourceHedging && !keepQualityOrder && policy.autoSwitch
            ? (candidate) =>
                  candidate.official ||
                      automaticPlanner!.hasRecentSourceSuccess(song, candidate)
                  ? null
                  : const Duration(seconds: 5)
            : null,
        hedgeDelayFor: _adaptiveSourceHedging && automaticPlanner != null
            ? (active, backup) => automaticPlanner.adaptiveHedgeDelay(
                song,
                active,
                backup,
                fallback: _hedgeDelay,
              )
            : null,
        onHedge: _adaptiveSourceHedging && automaticPlanner != null
            ? (active, elapsed) =>
                  automaticPlanner.observeSlowSource(song, active, elapsed)
            : null,
        resolveTimeout: timeout,
        resolveTimeoutFor: resilient ? resolveWindow : null,
      );
    } else {
      session = createSession(
        candidates: candidates,
        resolve: resolveCandidate,
        exclusions: exclusions,
        onChanged: report,
        budget: resilient
            ? const Duration(seconds: 25)
            : quickSourceRecovery
            ? quickBudget
            : const Duration(seconds: 45),
        resolveTimeout: timeout,
        resolveTimeoutFor: resilient ? resolveWindow : null,
      );
    }
    _session = session;
    router.timeLeft = () => session.timeLeft;
  }

  Future<ResolvedSource> _resolveQuickSource(
    Song song,
    SourceCandidate candidate,
    CancelToken token, {
    required bool useLegacyHttp,
  }) async {
    try {
      return await resolve(song, candidate, token);
    } catch (error) {
      final fallback = _legacyFallback;
      if (!useLegacyHttp ||
          !candidate.official ||
          fallback == null ||
          token.isCancelled) {
        rethrow;
      }
      final result = await fallback.resolve(song, candidate.quality, error);
      if (result == null || token.isCancelled) rethrow;
      _attemptHeard = null;
      return ResolvedSource(
        SourceCandidate(
          id: candidate.id,
          name: result.sourceName,
          quality: candidate.quality,
        ),
        result.url,
        format: result.format,
        bitrate: result.bitrate,
      );
    }
  }

  void _report() {
    if (!mounted || _session?.cancelled == true) return;
    final session = _session;
    if (session == null) return;
    if (session is AutomaticSourceSession) {
      final active = _active;
      onProgress?.call(
        SourcePlaybackView(
          automatic: true,
          message: _advancing
              ? IkSourceRecoveryStrings.preparingPlayback
              : active?.candidate.quality.displayName ?? '',
          busy: _advancing,
          sourceName: active?.candidate.name,
          format: active?.format,
          bitrate: active?.bitrate,
        ),
      );
      return;
    }
    final last = session.attempts.lastOrNull;
    final downgraded =
        !_sessionBalanced &&
        (preservePlaybackOnSettingsChange
            ? (_sessionPolicy?.highestQuality ?? settings.value.highestQuality)
            : settings.value.highestQuality) &&
        last != null &&
        last.candidate.quality != AudioLevel.hires;
    final qualityNotice = downgraded ? SourceStrings.downshift : '';
    final evidence = _active?.bitrate != null
        ? SourceStrings.bitrate(_active!.bitrate! ~/ 1000)
        : SourceStrings.qualityUnverified;
    final message = last == null
        ? SourceStrings.preparing
        : switch (last.stage) {
            SourceStage.resolving => SourceStrings.trying(
              qualityNotice,
              last.candidate.label,
            ),
            SourceStage.resolved => SourceStrings.loading(last.candidate.label),
            SourceStage.playing => SourceStrings.playback(
              qualityNotice,
              _active?.candidate.name ?? last.candidate.name,
              last.candidate.quality.displayName,
              evidence,
              router.seekFailed,
            ),
            _ => SourceStrings.switching,
          };
    onProgress?.call(
      SourcePlaybackView(
        message: message,
        details: session.summary,
        busy: _advancing,
        canContinue:
            (!preservePlaybackOnSettingsChange || _active == null) &&
            session.budgetExpired &&
            session.canContinue,
        sourceName: _active?.candidate.name,
        format: _active?.format,
        bitrate: _active?.bitrate,
      ),
    );
  }

  Future<void> _advance(int generation, Duration position) async {
    if (!mounted || generation != _generation || _paused) return;
    final session = _session;
    final song = _song;
    if (session == null || song == null) return;
    _advancing = true;
    try {
      while (mounted && generation == _generation && !_paused) {
        _activeHeard = false;
        final resolved = await session.next();
        if (!mounted || generation != _generation || _paused) return;
        if (resolved == null) {
          if (session is AutomaticSourceSession &&
              session.budget > Duration.zero &&
              session.budgetExpired &&
              session.canContinue) {
            session.renewBudget();
            continue;
          }
          router.prepared = null;
          final canContinue = session.budgetExpired && session.canContinue;
          final automatic = session is AutomaticSourceSession;
          final failureMessage = automatic
              ? (session.budgetExpired
                    ? IkSourceRecoveryStrings.searchTimedOut
                    : IkSourceRecoveryStrings.songUnavailable)
              : quickSourceRecovery
              ? canContinue
                    ? IkSourceRecoveryStrings.budgetUsed(
                        session.attempts
                            .where(
                              (attempt) => attempt.stage != SourceStage.skipped,
                            )
                            .length,
                        session.remaining,
                      )
                    : session.remaining == 0
                    ? IkSourceRecoveryStrings.unavailable
                    : IkSourceRecoveryStrings.interrupted
              : canContinue
              ? SourceStrings.budgetUsed
              : SourceStrings.noPlayback;
          state = state.copyWith(
            isPlaying: false,
            isTransitioning: false,
            error: () => failureMessage,
          );
          onProgress?.call(
            SourcePlaybackView(
              message: state.error!,
              automatic: automatic,
              details: automatic ? '' : session.summary,
              canContinue: session.canContinue && session.budgetExpired,
            ),
          );
          return;
        }
        if (quickSourceRecovery || preservePlaybackOnSettingsChange) {
          router.cancelMedia();
        }
        router.prepared = resolved;
        final loadWatch = Stopwatch()..start();
        recordSourceTiming('media_load_start', {
          'generation': generation,
          'source': resolved.candidate.name,
          'quality': resolved.candidate.quality.name,
        });
        _IncompleteMedia? completion;
        if (_sessionIncomplete) {
          completion = _IncompleteMedia(
            router.mediaToken,
            song.duration,
            (context) => _reportIncomplete(context, generation, resolved),
            () => state,
            (context) => _reportSeekCompletion(context, generation, resolved),
          );
          router._incompleteMedia = completion;
        }
        if (_attemptHeard != null || session is AutomaticSourceSession) {
          router.seekFailed = false;
        }
        _loading = super.playSong(song);
        await _loading;
        _loading = null;
        recordSourceTiming('media_load_done', {
          'generation': generation,
          'elapsedMs': loadWatch.elapsedMilliseconds,
          'playing': state.isPlaying,
          'failed': state.error != null,
        });
        if (!mounted || generation != _generation || _paused) return;
        if (state.error != null ||
            !state.isPlaying ||
            completion?.failure != null) {
          session.failed(
            resolved,
            completion?.failure ??
                SourceFailure('load', state.error ?? SourceStrings.loadFailed),
          );
          router.prepared = null;
          state = state.copyWith(error: () => null, isTransitioning: true);
          continue;
        }
        if (position > Duration.zero) {
          router.seekFailed = false;
          await super.seek(position);
          if (!mounted || generation != _generation || _paused) return;
        }
        if (completion?.failure != null) {
          session.failed(resolved, completion!.failure!);
          router.prepared = null;
          state = state.copyWith(error: () => null, isTransitioning: true);
          continue;
        }
        _active = resolved;
        final automatic = session is AutomaticSourceSession;
        final heard = automatic ? _automaticHeard[resolved] : _attemptHeard;
        _attemptHeard = null;
        if ((automatic || (heard != null && _balanced) || _sessionIncomplete) &&
            !router.seekFailed) {
          final baseline = position > state.position
              ? position
              : state.position;
          router._observePosition = (progress) {
            if (progress <= baseline ||
                _paused ||
                !mounted ||
                (!automatic && !_balanced && !_sessionIncomplete) ||
                generation != _generation ||
                !identical(_active, resolved) ||
                state.error != null) {
              return;
            }
            router._observePosition = null;
            _activeHeard = true;
            recordSourceTiming('first_progress', {
              'generation': generation,
              'source': resolved.candidate.name,
              'quality': resolved.candidate.quality.name,
              'positionMs': progress.inMilliseconds,
            });
            if (automatic || _balanced) heard?.call();
          };
        }
        session.loaded(resolved);
        if (automatic) session.confirmPlayback();
        _advancing = false;
        _report();
        if (completion != null) {
          _reportSeekCompletion(completion, generation, resolved);
        }
        return;
      }
    } finally {
      if (generation == _generation) _advancing = false;
    }
  }

  Future<void> continueSources() async {
    if (_advancing || _session?.canContinue != true) return;
    if (preservePlaybackOnSettingsChange && _settingsPending && _song != null) {
      _session!.cancel();
      _createSession(_song!);
    }
    _session!.renewBudget();
    _paused = false;
    state = state.copyWith(error: () => null, isTransitioning: true);
    await _advance(_generation, state.position);
  }

  @override
  Future<void> pause() async {
    router._observePosition = null;
    _attemptHeard = null;
    if ((preservePlaybackOnSettingsChange ||
            router._onStableTransport != null) &&
        _hasStableMedia) {
      _paused = true;
      final generation = _generation;
      await super.pause();
      if (mounted && generation == _generation && _paused) {
        onProgress?.call(
          SourcePlaybackView(
            message: SourceStrings.paused,
            automatic: _automaticSearchLimit != null,
            sourceName: _active?.candidate.name,
            format: _active?.format,
            bitrate: _active?.bitrate,
          ),
        );
      }
      return;
    }
    if (!_usesManagedPlayback) {
      await super.pause();
      return;
    }
    _paused = true;
    _session?.cancel();
    router.cancelMedia();
    if (router._onStableTransport != null) router.prepared = null;
    final generation = ++_generation;
    final loading = _loading;
    _advancing = false;
    await super.pause();
    await loading;
    if (generation != _generation) return;
    if (mounted) {
      state = state.copyWith(
        isTransitioning: false,
        isPlaying: false,
        error: () => null,
      );
    }
    onProgress?.call(
      SourcePlaybackView(
        message: SourceStrings.paused,
        automatic: _automaticSearchLimit != null,
      ),
    );
  }

  @override
  Future<void> togglePlay() async {
    final completion = router._incompleteMedia;
    if (completion?.failure != null &&
        completion!.token == router.mediaToken &&
        !completion.token.isCancelled &&
        _active != null) {
      _paused = false;
      completion.paused = false;
      _reportIncomplete(completion, _generation, _active!);
      return;
    }
    if (preservePlaybackOnSettingsChange &&
        state.isPlaying &&
        _hasStableMedia) {
      await pause();
      return;
    }
    final androidStable = router._onStableTransport != null;
    if ((androidStable ||
            (preservePlaybackOnSettingsChange && !state.isPlaying)) &&
        _hasStableMedia) {
      // 安卓连续点按直接交给底层已有的音频互斥锁，按执行时的状态切换。
      if (!androidStable) _paused = false;
      final generation = _generation;
      await super.togglePlay();
      if (mounted && generation == _generation && state.error == null) {
        if (androidStable && _paused) {
          onProgress?.call(
            SourcePlaybackView(
              message: SourceStrings.paused,
              automatic: _automaticSearchLimit != null,
              sourceName: _active?.candidate.name,
              format: _active?.format,
              bitrate: _active?.bitrate,
            ),
          );
        } else if (router.guarded) {
          _report();
        } else {
          onProgress?.call(const SourcePlaybackView());
        }
      }
      return;
    }
    if (_usesManagedPlayback && (state.isPlaying || state.isTransitioning)) {
      await pause();
      return;
    }
    if (_usesManagedPlayback && state.currentSong != null && !state.isPlaying) {
      if (_session?.canContinue == true && _session!.budgetExpired) {
        await continueSources();
        return;
      }
      await _start(state.currentSong!, state.position);
      return;
    }
    if (preservePlaybackOnSettingsChange &&
        state.currentSong != null &&
        !state.isPlaying &&
        !state.isTransitioning &&
        !router._hasLoadedMedia) {
      await _start(state.currentSong!, state.position);
      return;
    }
    await super.togglePlay();
  }

  @override
  Future<void> switchQuality(
    AudioLevel quality, {
    bool preferHighest = false,
  }) async {
    if (!_usesManagedPlayback) {
      await _loading;
      router.guarded = false;
      router.prepared = null;
      await super.switchQuality(quality, preferHighest: preferHighest);
      return;
    }
    final song = state.currentSong;
    if (song == null) return;
    await _start(
      song,
      state.position,
      qualityOverride: quality,
      preferHighest: preferHighest,
    );
  }

  @override
  Future<void> clearQueue() async {
    cancelSourceAttempts();
    await super.clearQueue();
  }

  @override
  void dispose() {
    settings.removeListener(_settingsChanged);
    _unlisten();
    router._onStableTransport = null;
    _session?.cancel();
    router.cancelMedia();
    _generation++;
    super.dispose();
  }
}
