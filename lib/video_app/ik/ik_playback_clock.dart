import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../features/player/data/ik_playback_clock_backend.dart';

enum IkPlaybackClockStatus {
  waitingMedia,
  sampled,
  paused,
  buffering,
  pendingSeek,
  completed,
  unavailable,
}

class IkPlaybackClockSnapshot {
  const IkPlaybackClockSnapshot({
    this.songKey,
    this.mediaGeneration = 0,
    this.seekGeneration = 0,
    this.sequence = 0,
    this.position = Duration.zero,
    this.observedAt = Duration.zero,
    this.duration,
    this.speed,
    this.paused,
    this.buffering,
    this.pendingSeek = false,
    this.status = IkPlaybackClockStatus.waitingMedia,
  });

  static const extrapolationLimit = Duration(milliseconds: 250);

  final String? songKey;
  final int mediaGeneration;
  final int seekGeneration;
  final int sequence;
  final Duration position;
  final Duration observedAt;
  final Duration? duration;
  final double? speed;
  final bool? paused;
  final bool? buffering;
  final bool pendingSeek;
  final IkPlaybackClockStatus status;

  bool get _canExtrapolate =>
      status == IkPlaybackClockStatus.sampled &&
      songKey != null &&
      paused == false &&
      buffering == false &&
      !pendingSeek &&
      speed != null &&
      speed!.isFinite &&
      speed! > 0;

  bool motionEnabledAt(Duration elapsed) =>
      _canExtrapolate &&
      elapsed >= observedAt &&
      elapsed - observedAt < extrapolationLimit &&
      (duration == null || positionAt(elapsed) < duration!);

  bool canExtrapolateAt(Duration elapsed) => motionEnabledAt(elapsed);

  Duration positionAt(Duration elapsed) {
    var result = position;
    if (_canExtrapolate && elapsed > observedAt) {
      final difference = elapsed - observedAt;
      final bounded = difference > extrapolationLimit
          ? extrapolationLimit
          : difference;
      result += Duration(
        microseconds: (bounded.inMicroseconds * speed!).round(),
      );
    }
    if (result < Duration.zero) return Duration.zero;
    final maximum = duration;
    if (maximum != null && maximum >= Duration.zero && result > maximum) {
      return maximum;
    }
    return result;
  }
}

abstract interface class IkPlaybackClockSource {
  IkPlaybackClockSnapshot get snapshot;
  Stream<IkPlaybackClockSnapshot> get snapshots;
  Duration get elapsed;
}

final ikPlaybackClockProvider = Provider<IkPlaybackClockSource?>((ref) => null);
final ikAndroidLyricClockProvider = Provider<IkPlaybackClockSource?>(
  (ref) => null,
);
final ikMobilePlaybackClockProvider = Provider<IkPlaybackClockSource?>(
  (ref) => ref.watch(ikAndroidLyricClockProvider),
);

class IkPlaybackClockController implements IkPlaybackClockSource {
  IkPlaybackClockController({
    this._monotonicNow,
    this.sampleInterval = const Duration(milliseconds: 100),
  }) {
    _events = StreamController<IkPlaybackClockSnapshot>.broadcast(
      onListen: _listen,
      onCancel: _unlisten,
    );
  }

  final Duration Function()? _monotonicNow;
  final Duration sampleInterval;
  final Stopwatch _stopwatch = Stopwatch()..start();
  late final StreamController<IkPlaybackClockSnapshot> _events;
  Timer? _timer;
  Object? _owner;
  IkPlaybackClockBackend? _backend;
  IkPlaybackClockIdentity? _identity;
  IkPlaybackClockIdentity? _previousIdentity;
  String? _url;
  bool Function()? _isCurrent;
  bool _loaded = false;
  bool _disposed = false;
  Object? _samplingOwner;
  Object? _samplingOperation;
  bool _pausePending = false;
  bool _seekCommandPending = false;
  bool _sawSeeking = false;
  bool _acceptSettledSeek = false;
  Duration? _seekCandidate;
  int _pauseSequence = 0;
  int _observationGeneration = 0;
  Duration? _seekTarget;
  IkPlaybackClockSnapshot _snapshot = const IkPlaybackClockSnapshot();

  @override
  IkPlaybackClockSnapshot get snapshot => _snapshot;

  @override
  Stream<IkPlaybackClockSnapshot> get snapshots => _events.stream;

  @override
  Duration get elapsed => _monotonicNow?.call() ?? _stopwatch.elapsed;

  void enableSettledSeekReadings() => _acceptSettledSeek = true;

  IkPlaybackClockBinding attach(IkPlaybackClockBackend? backend) {
    final owner = Object();
    _owner = owner;
    _backend = backend;
    _previousIdentity = null;
    invalidateMedia();
    return IkPlaybackClockBinding._(this, owner);
  }

  void invalidateMedia() {
    if (_disposed) return;
    _observationGeneration++;
    _identity = null;
    _url = null;
    _isCurrent = null;
    _loaded = false;
    _pausePending = false;
    _seekCommandPending = false;
    _sawSeeking = false;
    _seekCandidate = null;
    _seekTarget = null;
    _stopTimer();
    _publish(
      IkPlaybackClockSnapshot(
        mediaGeneration: _snapshot.mediaGeneration + 1,
        sequence: _snapshot.sequence + 1,
        observedAt: elapsed,
      ),
    );
  }

  void _listen() {
    _observationGeneration++;
    _startTimer();
    unawaited(sampleNow());
  }

  void _unlisten() {
    _observationGeneration++;
    _stopTimer();
    _freeze(IkPlaybackClockStatus.unavailable);
  }

  void _startTimer() {
    if (_disposed || !_events.hasListener || !_loaded || _timer != null) {
      return;
    }
    if (sampleInterval > Duration.zero) {
      _timer = Timer.periodic(sampleInterval, (_) => unawaited(sampleNow()));
    }
  }

  void _stopTimer() {
    _timer?.cancel();
    _timer = null;
  }

  bool _valid(Object owner, int mediaGeneration) {
    if (_disposed ||
        !_events.hasListener ||
        !identical(_owner, owner) ||
        _snapshot.mediaGeneration != mediaGeneration ||
        !_loaded) {
      return false;
    }
    return _isCurrent?.call() == true;
  }

  // iOS 的 just_audio 没有独立的 seeking 信号。定位返回后连续两次
  // 读到一致的实际落点才采纳，避免一帧迟到的旧位置导致歌词回跳。
  bool _settledSeek(IkPlaybackClockReading reading) {
    if (!_acceptSettledSeek) return false;
    final previous = _seekCandidate;
    if (reading.idle != false ||
        reading.buffering != false ||
        (reading.coreIdle != false && reading.completed != true)) {
      _seekCandidate = null;
      return false;
    }
    _seekCandidate = reading.position;
    return previous != null &&
        (reading.position - previous).abs() <=
            IkPlaybackClockSnapshot.extrapolationLimit;
  }

  Future<void> sampleNow() async {
    final owner = _owner;
    final backend = _backend;
    final mediaGeneration = _snapshot.mediaGeneration;
    final observationGeneration = _observationGeneration;
    if (owner == null ||
        identical(_samplingOwner, owner) ||
        backend == null ||
        _pausePending ||
        _seekCommandPending ||
        !_valid(owner, mediaGeneration)) {
      return;
    }
    final operation = Object();
    _samplingOwner = owner;
    _samplingOperation = operation;
    try {
      final identity =
          _identity ?? await backend.readPlaybackClockIdentity(_url!);
      if (!_valid(owner, mediaGeneration) ||
          observationGeneration != _observationGeneration) {
        return;
      }
      if (identity == null ||
          (_identity == null && identity == _previousIdentity)) {
        _freeze(IkPlaybackClockStatus.unavailable);
        return;
      }
      _identity = identity;
      _previousIdentity = identity;
      final reading = await backend.readPlaybackClock(identity);
      if (!_valid(owner, mediaGeneration) ||
          observationGeneration != _observationGeneration) {
        return;
      }
      if (reading == null || reading.identity != identity) {
        _seekCandidate = null;
        _freeze(IkPlaybackClockStatus.unavailable);
        return;
      }
      final target = _seekTarget;
      if (target != null && reading.seeking == true) _sawSeeking = true;
      if (target != null &&
          (reading.seeking != false ||
              (!_sawSeeking &&
                  (reading.position - target).abs() >
                      IkPlaybackClockSnapshot.extrapolationLimit &&
                  !_settledSeek(reading)))) {
        _freeze(IkPlaybackClockStatus.pendingSeek);
        return;
      }
      _seekTarget = null;
      _seekCandidate = null;
      _sawSeeking = false;
      final status = reading.completed == true
          ? IkPlaybackClockStatus.completed
          : reading.idle == true
          ? IkPlaybackClockStatus.unavailable
          : reading.seeking == true
          ? IkPlaybackClockStatus.pendingSeek
          : reading.paused == true
          ? IkPlaybackClockStatus.paused
          : reading.buffering == true || reading.coreIdle == true
          ? IkPlaybackClockStatus.buffering
          : IkPlaybackClockStatus.sampled;
      _publish(
        IkPlaybackClockSnapshot(
          songKey: _snapshot.songKey,
          mediaGeneration: mediaGeneration,
          seekGeneration: _snapshot.seekGeneration,
          sequence: _snapshot.sequence + 1,
          position: reading.position,
          observedAt: elapsed,
          duration: reading.duration,
          speed:
              reading.seeking == false &&
                  reading.idle == false &&
                  reading.coreIdle == false &&
                  reading.completed == false
              ? reading.speed
              : null,
          paused: reading.paused,
          buffering: reading.buffering,
          pendingSeek: reading.seeking == true,
          status: status,
        ),
      );
    } catch (_) {
      if (_valid(owner, mediaGeneration) &&
          observationGeneration == _observationGeneration) {
        _seekCandidate = null;
        _freeze(IkPlaybackClockStatus.unavailable);
      }
    } finally {
      if (identical(_samplingOperation, operation)) {
        _samplingOwner = null;
        _samplingOperation = null;
      }
    }
  }

  void _freeze(IkPlaybackClockStatus status) {
    if (_disposed) return;
    _publish(
      IkPlaybackClockSnapshot(
        songKey: _snapshot.songKey,
        mediaGeneration: _snapshot.mediaGeneration,
        seekGeneration: _snapshot.seekGeneration,
        sequence: _snapshot.sequence + 1,
        position: _snapshot.positionAt(elapsed),
        observedAt: elapsed,
        duration: _snapshot.duration,
        speed: _snapshot.speed,
        paused: status == IkPlaybackClockStatus.paused
            ? true
            : _snapshot.paused,
        buffering: _snapshot.buffering,
        pendingSeek: _seekTarget != null,
        status: status,
      ),
    );
  }

  void _publish(IkPlaybackClockSnapshot value) {
    if (_disposed) return;
    _snapshot = value;
    if (!_events.isClosed) _events.add(value);
  }

  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    _observationGeneration++;
    _stopTimer();
    _stopwatch.stop();
    await _events.close();
  }
}

class IkPlaybackClockRequest {
  const IkPlaybackClockRequest(this.mediaGeneration, this.sequence);

  final int mediaGeneration;
  final int sequence;
}

class IkPlaybackClockBinding {
  IkPlaybackClockBinding._(this._clock, this._owner);

  final IkPlaybackClockController _clock;
  final Object _owner;

  bool get _current => !_clock._disposed && identical(_owner, _clock._owner);

  int beginMedia({
    required String? songKey,
    required String url,
    required bool Function() isCurrent,
  }) {
    if (!_current) return -1;
    _clock.invalidateMedia();
    _clock._url = url;
    _clock._isCurrent = isCurrent;
    _clock._publish(
      IkPlaybackClockSnapshot(
        songKey: songKey,
        mediaGeneration: _clock.snapshot.mediaGeneration,
        sequence: _clock.snapshot.sequence + 1,
        observedAt: _clock.elapsed,
      ),
    );
    return _clock.snapshot.mediaGeneration;
  }

  void loaded(int generation) {
    if (!_current || generation != _clock.snapshot.mediaGeneration) return;
    _clock._loaded = true;
    if (_clock._backend == null) {
      _clock._freeze(IkPlaybackClockStatus.unavailable);
      return;
    }
    _clock._startTimer();
    unawaited(_clock.sampleNow());
  }

  void failedMedia(int generation) {
    if (!_current || generation != _clock.snapshot.mediaGeneration) return;
    _clock._loaded = false;
    _clock._observationGeneration++;
    _clock._stopTimer();
    _clock._freeze(IkPlaybackClockStatus.unavailable);
  }

  IkPlaybackClockRequest? beginPause() {
    if (!_current) return null;
    _clock._observationGeneration++;
    _clock._pausePending = true;
    _clock._freeze(IkPlaybackClockStatus.paused);
    return IkPlaybackClockRequest(
      _clock.snapshot.mediaGeneration,
      ++_clock._pauseSequence,
    );
  }

  void finishPause(IkPlaybackClockRequest request, {bool succeeded = true}) {
    if (!_current ||
        request.mediaGeneration != _clock.snapshot.mediaGeneration ||
        request.sequence != _clock._pauseSequence) {
      return;
    }
    if (!succeeded) {
      _clock._freeze(IkPlaybackClockStatus.unavailable);
    }
    _clock._pausePending = false;
    unawaited(_clock.sampleNow());
  }

  IkPlaybackClockRequest? beginSeek(Duration target) {
    if (!_current) return null;
    _clock._observationGeneration++;
    _clock._seekTarget = target;
    _clock._seekCommandPending = true;
    _clock._sawSeeking = false;
    _clock._seekCandidate = null;
    final previous = _clock.snapshot;
    _clock._publish(
      IkPlaybackClockSnapshot(
        songKey: previous.songKey,
        mediaGeneration: previous.mediaGeneration,
        seekGeneration: previous.seekGeneration + 1,
        sequence: previous.sequence + 1,
        position: previous.positionAt(_clock.elapsed),
        observedAt: _clock.elapsed,
        duration: previous.duration,
        pendingSeek: true,
        status: IkPlaybackClockStatus.pendingSeek,
      ),
    );
    return IkPlaybackClockRequest(
      _clock.snapshot.mediaGeneration,
      _clock.snapshot.seekGeneration,
    );
  }

  void finishSeek(IkPlaybackClockRequest request, {required bool succeeded}) {
    if (!_current ||
        request.mediaGeneration != _clock.snapshot.mediaGeneration ||
        request.sequence != _clock.snapshot.seekGeneration) {
      return;
    }
    _clock._seekCommandPending = false;
    if (!succeeded) {
      _clock._seekTarget = null;
      _clock._freeze(IkPlaybackClockStatus.unavailable);
    }
    unawaited(_clock.sampleNow());
  }

  void invalidateMedia() {
    if (_current) _clock.invalidateMedia();
  }

  void dispose() {
    if (!_current) return;
    _clock.invalidateMedia();
    _clock._owner = null;
    _clock._backend = null;
  }
}
