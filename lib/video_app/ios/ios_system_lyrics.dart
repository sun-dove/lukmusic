import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hive_flutter/hive_flutter.dart';

import '../../features/player/presentation/providers/lyrics_offset_provider.dart';
import '../../features/player/presentation/providers/lyrics_provider.dart';
import '../../features/player/presentation/providers/player_provider.dart';
import '../../lyrics/lyrics_progress.dart';
import '../../lyrics/models/lyrics_line.dart';
import '../ik/ik_impulse_runtime.dart';
import '../ik/ik_playback_clock.dart';
import '../ik/ik_player_lyrics_style.dart';
import '../ik/ik_windows_preview.dart';
import '../ik/mobile/ik_mobile_lyric_fonts.dart';
import 'ios_playback_mix.dart';

final iosNowPlayingLyricProvider = Provider<void Function(String, String?)?>(
  (ref) => null,
);

final iosSystemLyricsProvider = ChangeNotifierProvider<IosSystemLyrics>(
  (ref) => IosSystemLyrics(ref),
);

class IosSystemLyrics extends ChangeNotifier {
  IosSystemLyrics(this.ref) {
    _card = ref.read(iosNowPlayingLyricProvider);
    final settings = Hive.isBoxOpen('settings') ? Hive.box('settings') : null;
    _desktopWanted = _card != null && settings?.get(_desktopKey) != false;
    channel.setMethodCallHandler(_incoming);
    _ready = _initialize();
    if (_card != null) {
      ref.listen(
        iosPlaybackMixProvider.select((mix) => mix?.enabled),
        (_, _) => unawaited(_sync(force: true)),
      );
    }
    ref.listen(playerProvider, (_, next) {
      final previous = _player;
      _player = next;
      _updateListening();
      final changed =
          previous == null ||
          previous.currentSong != next.currentSong ||
          previous.isPlaying != next.isPlaying ||
          (!next.isPlaying && previous.position != next.position) ||
          previous.isTransitioning != next.isTransitioning ||
          previous.playbackSpeed != next.playbackSpeed ||
          previous.error != next.error;
      if (changed || (_listening && _clock == null)) {
        unawaited(_sync(force: changed));
      }
    }, fireImmediately: true);
  }

  final Ref ref;
  static const _desktopKey = 'ik.ios.desktopLyrics';
  late final void Function(String, String?)? _card;
  (String, String?)? _lastCard;
  bool _desktopWanted = false;
  bool _waitingForUnlock = false;
  bool _resumeAfterUnlock = false;
  bool _dismissalHandled = false;
  bool _startFailed = false;
  bool _needsHandshake = false;
  Future<void>? _refreshing;
  bool get desktopEnabled =>
      lockActive || (_desktopWanted && lockAllowed && !_startFailed);
  static const channel = MethodChannel('ik.music/ios.systemLyrics');
  final _owner = DateTime.now().microsecondsSinceEpoch.toString();
  final _elapsed = Stopwatch()..start();
  late final Future<void> _ready;
  PlayerState? _player;
  bool _connected = false, _closed = false, _listening = false;
  bool pipSupported = false, pipPrepared = false, pipActive = false;
  bool _desktopPicture = false;
  bool lockAllowed = false, lockActive = false, busy = false;
  String pipPhase = 'idle';
  String message = '';
  VoidCallback? openPlayer;
  int _revision = 0;
  String? _sentKey;
  LyricsDocument? _sentDocument;
  String? _sentStatus;
  IkPlaybackClockSource? _clock;
  StreamSubscription<IkPlaybackClockSnapshot>? _clockSubscription;
  final _listeners = <ProviderSubscription<dynamic>>[];
  Object? _clockIdentity;
  Duration? _lastTick;
  StreamSubscription<BoxEvent>? _appearanceChanges;
  Map<String, Object?>? _appearance, _sentAppearance;

  Future<void> _initialize() async {
    await _connect();
    if (_closed) return;
    await _sync(force: true, resend: true);
  }

  Future<void> _connect() async {
    try {
      final result = await channel.invokeMapMethod<String, dynamic>('ready', {
        'owner': _owner,
        if (_card != null) 'keepLyricsOnLock': true,
      });
      if (_closed || result == null) return;
      _connected = true;
      _needsHandshake = false;
      final revision = result['revision'];
      if (revision is int && revision > _revision) _revision = revision;
      await _state(result);
      if (_card != null && !_desktopWanted && !busy) {
        await _changeActivity('stopLock');
      }
    } on MissingPluginException {
      _error('此安装包未包含 iPhone 系统歌词组件');
    } on PlatformException catch (e) {
      _error(e.message ?? '无法连接系统歌词');
    }
  }

  void _error(String value) {
    if (_closed) return;
    message = value;
    notifyListeners();
  }

  Future<dynamic> _incoming(MethodCall call) async {
    if (_closed) return false;
    if (call.method == 'refresh') {
      await refresh();
      return true;
    }
    final data = Map<String, dynamic>.from(call.arguments as Map);
    if (call.method == 'state') {
      await _state(data);
      return true;
    }
    if (call.method == 'sample') {
      final song = ref.read(playerProvider).currentSong;
      if (!lockActive ||
          song == null ||
          data['key'] != lyricsOffsetSongKey(song)) {
        return false;
      }
      final clock = _clock;
      if (clock is IkPlaybackClockController) await clock.sampleNow();
      if (_closed ||
          !lockActive ||
          ref.read(playerProvider).currentSong != song) {
        return false;
      }
      await _sync(force: false);
      return true;
    }
    if (call.method != 'command') return false;
    if (data['action'] == 'open') {
      openPlayer?.call();
      return openPlayer != null;
    }
    final state = ref.read(playerProvider);
    final song = state.currentSong;
    if (song == null || data['key'] != lyricsOffsetSongKey(song)) return false;
    final player = ref.read(playerProvider.notifier);
    switch (data['action']) {
      case 'toggle':
        await player.togglePlay();
      case 'play':
        if (!state.isPlaying) await player.togglePlay();
      case 'pause':
        if (state.isPlaying) await player.pause();
      case 'previous':
        await player.previousFromControl();
      case 'next':
        await player.nextFromControl();
      case 'seek':
        final seconds = data['position'];
        if (seconds is! num || !seconds.isFinite) return false;
        await player.seek(Duration(microseconds: (seconds * 1000000).round()));
      default:
        return false;
    }
    return true;
  }

  Future<void> _state(Map<dynamic, dynamic> data) async {
    if (_closed) return;
    final wasActive = pipActive;
    _desktopPicture = data['desktopLyrics'] == true;
    pipSupported = data['pipSupported'] == true;
    pipPrepared = data['pipPrepared'] == true;
    pipActive = data['pipActive'] == true;
    pipPhase =
        data['pipPhase'] as String? ??
        (pipActive
            ? 'active'
            : pipPrepared
            ? 'preparing'
            : 'idle');
    lockAllowed = data['lockAllowed'] == true;
    lockActive = data['lockActive'] == true;
    _waitingForUnlock = data['waitingForUnlock'] == true;
    _resumeAfterUnlock = data['resumeAfterUnlock'] == true;
    final dismissed = !lockActive && data['dismissed'] == true;
    final newlyDismissed = dismissed && !_dismissalHandled;
    if (lockActive) {
      _startFailed = false;
      _dismissalHandled = false;
    }
    if (newlyDismissed) {
      _dismissalHandled = true;
      _desktopWanted = false;
    }
    message = data['message'] as String? ?? '';
    _updateListening();
    notifyListeners();
    // 系统可能在启动请求返回之后才显示浮窗。原预览窗口不参与模式切换。
    if (!wasActive && _desktopPicture && pipActive && !busy) {
      unawaited(_finishDesktopSwitch());
    }
    if (newlyDismissed && Hive.isBoxOpen('settings')) {
      try {
        await Hive.box('settings').put(_desktopKey, false);
      } on Object {
        if (!_desktopWanted) _error('无法保存桌面歌词设置，请重试');
      }
    }
  }

  void _updateListening() {
    final hasCard = _card != null && _player?.currentSong != null;
    _listen(pipPrepared || lockActive || busy || hasCard);
  }

  void _listen(bool active) {
    if (_listening == active) return;
    _listening = active;
    if (!active) {
      for (final listener in _listeners) {
        listener.close();
      }
      _listeners.clear();
      unawaited(_clockSubscription?.cancel());
      _clockSubscription = null;
      _clock = null;
      _sentKey = null;
      _sentDocument = null;
      _sentStatus = null;
      unawaited(_appearanceChanges?.cancel());
      _appearanceChanges = null;
      _appearance = null;
      _sentAppearance = null;
      return;
    }
    _listeners.add(
      ref.listen(lyricsProvider, (_, _) => unawaited(_sync(force: true))),
    );
    _listeners.add(
      ref.listen(lyricsOffsetProvider, (_, _) => unawaited(_sync(force: true))),
    );
    if (ikClearImpulsePreviewEnabled) {
      _listeners.add(
        ref.listen(
          ikImpulseRuntimeProvider.select((s) => s.effectiveDelay),
          (_, _) => unawaited(_sync(force: true)),
        ),
      );
    }
    _clock = ref.read(ikMobilePlaybackClockProvider);
    _clockIdentity = null;
    _lastTick = null;
    var previousSample = _clock?.snapshot.observedAt;
    _clockSubscription = _clock?.snapshots.listen((tick) {
      // 回主屏未必收到解锁通知。采样恢复时只补发一次，平时仍按句更新。
      final interrupted =
          lockActive &&
          _refreshing == null &&
          previousSample != null &&
          tick.observedAt - previousSample! >= const Duration(seconds: 3);
      previousSample = tick.observedAt;
      final identity = (
        tick.songKey,
        tick.mediaGeneration,
        tick.seekGeneration,
        tick.status,
        tick.speed,
        tick.paused,
        tick.buffering,
      );
      final change = identity != _clockIdentity;
      final now = _elapsed.elapsed;
      // 只给正在显示的单行歌词补充句内位置，播放卡仍按句更新。
      final scrolling =
          _card != null && (lockActive || (_desktopPicture && pipActive));
      final interval = scrolling
          ? const Duration(milliseconds: 200)
          : const Duration(seconds: 1);
      if (!change &&
          !interrupted &&
          _lastTick != null &&
          now - _lastTick! < interval) {
        if (_card != null) unawaited(_sync(force: false, cardOnly: true));
        return;
      }
      _clockIdentity = identity;
      _lastTick = now;
      unawaited(_sync(force: change || interrupted, resend: interrupted));
    });
    if (_card == null && Hive.isBoxOpen('settings')) {
      final box = Hive.box('settings');
      _readAppearance(box);
      _appearanceChanges = box.watch().listen((event) {
        if (event.key == IkPlayerLyricsPreferences.key ||
            event.key == ikMobileAppFontPreference) {
          _readAppearance(box);
          unawaited(_sync(force: true));
        }
      });
    }
  }

  void _readAppearance(Box box) {
    final preferences = IkPlayerLyricsPreferences(box);
    final style = preferences.value;
    preferences.dispose();
    final fonts = IkMobileLyricFonts(box);
    final family = fonts.resolveFamily(style.fontFamily ?? fonts.appFamily);
    final appearance = <String, Object?>{
      ...style.toJson(),
      'fontFamily': ?family,
      if (family == _appearance?['fontFamily'] &&
          _appearance?['fontFile'] != null)
        'fontFile': _appearance!['fontFile'],
    };
    _appearance = appearance;
    if (family != null &&
        family != IkMobileLyricFonts.pingFangFamily &&
        fonts.manages(family) &&
        !appearance.containsKey('fontFile')) {
      unawaited(_resolveFont(fonts, family, appearance));
    }
  }

  Future<void> _resolveFont(
    IkMobileLyricFonts fonts,
    String family,
    Map<String, Object?> appearance,
  ) async {
    try {
      final file = await fonts.nativeFile(family);
      if (_closed || !identical(_appearance, appearance)) return;
      _appearance = {...appearance, 'fontFile': file.path};
      await _sync(force: true);
    } on Object {
      if (identical(_appearance, appearance)) _error('画中画无法读取所选字体，当前使用系统字体');
    }
  }

  String? _lineAt(List<LyricsLine> lines, Duration position) {
    var low = 0;
    var high = lines.length;
    while (low < high) {
      final middle = (low + high) ~/ 2;
      if (lines[middle].timestamp <= position) {
        low = middle + 1;
      } else {
        high = middle;
      }
    }
    if (low == 0) return null;
    final text = lines[low - 1].text.trim();
    return text.isEmpty ? null : text;
  }

  Future<void> _sync({
    required bool force,
    bool resend = false,
    bool cardOnly = false,
  }) async {
    if (_closed || (!_connected && _card == null)) return;
    if (_needsHandshake && !cardOnly) {
      await _connect();
      if (_closed) return;
      resend = true;
    }
    final player = ref.read(playerProvider);
    final song = player.currentSong;
    final key = song == null ? '' : lyricsOffsetSongKey(song);
    final raw = _listening && song != null ? ref.read(lyricsProvider) : null;
    final doc = raw != null && !raw.isLoading && !raw.hasError
        ? raw.valueOrNull
        : null;
    final status = player.error != null
        ? '播放失败'
        : player.isTransitioning || raw?.isLoading == true
        ? '正在载入歌词'
        : raw?.hasError == true
        ? '歌词暂不可用'
        : '暂无歌词';
    final includeLines =
        _listening &&
        (resend ||
            key != _sentKey ||
            !identical(doc, _sentDocument) ||
            _sentStatus != status);
    final clock = _clock;
    final tick = clock?.snapshot;
    final matching =
        tick != null &&
        tick.songKey == key &&
        tick.status != IkPlaybackClockStatus.unavailable &&
        tick.status != IkPlaybackClockStatus.waitingMedia;
    final restoredPaused =
        !player.isPlaying &&
        tick != null &&
        tick.songKey == null &&
        !tick.pendingSeek &&
        (tick.status == IkPlaybackClockStatus.waitingMedia ||
            tick.status == IkPlaybackClockStatus.unavailable);
    // 系统歌词等播放器报出新位置再换句。锁屏时旧样本的外推可能跨过句首。
    final measured = _card != null && matching;
    final expired =
        measured &&
        tick.status == IkPlaybackClockStatus.sampled &&
        clock!.elapsed - tick.observedAt >=
            IkPlaybackClockSnapshot.extrapolationLimit;
    if (expired) _lastTick = null;
    final position = matching
        ? tick.positionAt(measured ? tick.observedAt : clock!.elapsed)
        : player.position;
    final running =
        player.isPlaying &&
        !expired &&
        !player.isTransitioning &&
        player.error == null &&
        (clock == null ||
            (matching &&
                tick.status == IkPlaybackClockStatus.sampled &&
                tick.paused == false &&
                tick.buffering == false &&
                !tick.pendingSeek));
    final offset = !_listening
        ? Duration.zero
        : ref.read(lyricsOffsetProvider) -
              (ikClearImpulsePreviewEnabled
                  ? ref.read(ikImpulseRuntimeProvider).effectiveDelay
                  : Duration.zero);
    final lines = doc?.lines ?? const <LyricsLine>[];
    final untimed = doc?.format == LyricsFormat.unknown && lines.isNotEmpty;
    final timeline = untimed
        ? [
            LyricsLine(
              timestamp: Duration.zero,
              text: lines.first.text,
              translation: lines.first.translation,
            ),
          ]
        : lines;
    final line =
        _card != null &&
            !player.isTransitioning &&
            player.error == null &&
            (clock == null ||
                restoredPaused ||
                (matching && tick.status != IkPlaybackClockStatus.completed))
        ? _lineAt(timeline, applyLyricsOffset(position, offset))
        : null;
    final card = (key, line);
    final lineChanged = _lastCard != card;
    if (_card != null && (lineChanged || resend || force)) {
      _lastCard = card;
      _card(key, line);
    }
    if (!_connected || (cardOnly && !lineChanged)) return;
    double seconds(Duration duration) => duration.inMicroseconds / 1000000;
    final revision = ++_revision;
    final appearance = _appearance;
    final mixing =
        _card != null && ref.read(iosPlaybackMixProvider)?.enabled == true;
    final packet = <String, Object?>{
      'owner': _owner,
      'revision': revision,
      'key': key,
      'title': song?.name ?? '',
      'artist': song?.artistNames ?? '',
      'position': seconds(position),
      'playing':
          player.isPlaying &&
          !player.isTransitioning &&
          player.error == null &&
          !(matching && tick.status == IkPlaybackClockStatus.completed),
      'duration': seconds(
        matching ? tick.duration ?? player.duration : player.duration,
      ),
      'offset': seconds(offset),
      'speed': running
          ? (matching
                ? tick.speed ?? player.playbackSpeed
                : player.playbackSpeed)
          : 0.0,
      'statusText': status,
      'discontinuity': force,
      if (resend) 'forcePublish': true,
      if (_card != null) ...{
        'cardLyrics': line != null && !mixing,
        'showTransport': mixing,
        'measuredLyrics': clock != null,
      },
      if (appearance != null &&
          (resend || !identical(appearance, _sentAppearance)))
        'style': appearance,
      if (includeLines)
        'lines': [
          for (final line in timeline)
            {
              'time': seconds(line.timestamp),
              'text': line.text,
              'translation': line.translation ?? '',
              if (line.hasWordTiming)
                'words': [
                  for (final word in line.words!)
                    {
                      'word': word.word,
                      'start': seconds(word.start),
                      'duration': seconds(word.duration),
                    },
                ],
            },
        ],
    };
    try {
      final accepted = await channel.invokeMethod<bool>('sync', packet);
      if (_closed || revision != _revision) return;
      if (accepted != true) {
        _needsHandshake = true;
        _sentKey = null;
        _sentAppearance = null;
        return;
      }
      _sentAppearance = appearance;
      if (includeLines) {
        _sentKey = key;
        _sentDocument = doc;
        _sentStatus = status;
      }
      final lifecycle = WidgetsBinding.instance.lifecycleState;
      if (_desktopWanted &&
          !_desktopPicture &&
          !_waitingForUnlock &&
          !_startFailed &&
          lockAllowed &&
          !lockActive &&
          !busy &&
          (lifecycle == null || lifecycle == AppLifecycleState.resumed) &&
          song != null &&
          (player.isPlaying || _resumeAfterUnlock) &&
          !player.isTransitioning &&
          player.error == null) {
        await _changeActivity('startLock');
      }
    } on PlatformException catch (e) {
      if (revision == _revision) {
        _sentKey = null;
        _sentAppearance = null;
        _error(e.message ?? '歌词同步失败');
      }
    }
  }

  Future<void> refresh() =>
      _refreshing ??= _refresh().whenComplete(() => _refreshing = null);

  Future<void> _refresh() async {
    await _ready;
    if (_closed) return;
    _startFailed = false;
    await _connect();
    if (_closed) return;
    final clock = _clock;
    if (clock is IkPlaybackClockController) await clock.sampleNow();
    await _sync(force: true, resend: true);
  }

  Future<void> setDesktopEnabled(bool enabled) async {
    await _ready;
    if (_closed || busy || !_connected) return;
    if (!await _saveIslandChoice(enabled)) return;
    if (_closed || (enabled && _player?.currentSong == null)) return;
    await _changeActivity(
      enabled ? 'startLock' : 'stopLock',
      syncFirst: enabled,
    );
  }

  Future<bool> _saveIslandChoice(bool enabled) async {
    final previous = _desktopWanted;
    _desktopWanted = enabled;
    _startFailed = false;
    busy = true;
    notifyListeners();
    try {
      if (Hive.isBoxOpen('settings')) {
        await Hive.box('settings').put(_desktopKey, enabled);
      }
      return true;
    } on Object {
      _desktopWanted = previous;
      _error('无法保存灵动岛歌词设置，请重试');
      return false;
    } finally {
      busy = false;
      if (!_closed) notifyListeners();
    }
  }

  Future<void> _setIslandEnabled(bool enabled) async {
    if (!enabled || !_desktopPicture) return setDesktopEnabled(enabled);
    // 切换失败时仍由桌面横条显示，原有灵动岛偏好也可重试。
    await action('startLock');
    if (_closed || !lockActive) return;
    if (!await _saveIslandChoice(true)) {
      final error = message;
      await _changeActivity('stopLock');
      _error(error);
      return;
    }
    if (_desktopPicture) await _changeActivity('stopPicture');
  }

  Future<void> _finishDesktopSwitch() async {
    if (!_desktopWanted && !lockActive) return;
    await setDesktopEnabled(false);
    if (!_closed && _desktopPicture && (_desktopWanted || lockActive)) {
      final error = message;
      await _changeActivity('stopPicture');
      _error(error);
    }
  }

  Future<void> action(String method) async {
    await _ready;
    await _changeActivity(method, syncFirst: true);
    if (method == 'startDesktopLyrics' && _desktopPicture && pipActive) {
      await _finishDesktopSwitch();
    }
  }

  Future<void> _changeActivity(String method, {bool syncFirst = false}) async {
    if (!_connected || _closed || busy) return;
    busy = true;
    message = '';
    _listen(true);
    notifyListeners();
    try {
      if (syncFirst) await _sync(force: true);
      if (_closed) return;
      final data = await channel.invokeMapMethod<String, dynamic>(method);
      if (data != null) await _state(data);
      if (method == 'startLock') {
        _startFailed = !lockActive && !_waitingForUnlock;
      }
    } on PlatformException catch (e) {
      if (method == 'startLock') _startFailed = true;
      _error(e.message ?? '系统未能完成操作');
    } finally {
      if (!_closed) {
        busy = false;
        _updateListening();
        notifyListeners();
      }
    }
  }

  @override
  void dispose() {
    _closed = true;
    _listen(false);
    channel.setMethodCallHandler(null);
    super.dispose();
  }
}

class IosSystemLyricsControls extends ConsumerWidget {
  const IosSystemLyricsControls({super.key, this.onOpenPlayer});
  final VoidCallback? onOpenPlayer;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final lyrics = ref.watch(iosSystemLyricsProvider);
    final mix = ref.watch(iosPlaybackMixProvider);
    final hasSong = ref.watch(
      playerProvider.select((s) => s.currentSong != null),
    );
    final closing = lyrics.pipPhase == 'stopping';
    final preparing = lyrics.pipPrepared && !lyrics.pipActive;
    final desktopIssue = !lyrics.pipSupported
        ? '此设备不支持桌面歌词'
        : !hasSong
        ? '请先选择歌曲'
        : null;
    return Material(
      type: MaterialType.transparency,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          FilledButton.tonalIcon(
            onPressed:
                lyrics.busy ||
                    closing ||
                    (!lyrics.pipPrepared && desktopIssue != null)
                ? null
                : () => lyrics.action(
                    lyrics.pipPrepared ? 'stopPicture' : 'startDesktopLyrics',
                  ),
            icon: const Icon(Icons.subtitles_outlined),
            label: Text(
              closing
                  ? '正在关闭'
                  : preparing
                  ? '取消开启'
                  : lyrics.pipActive
                  ? '关闭桌面歌词'
                  : '桌面歌词',
            ),
          ),
          if (!lyrics.pipPrepared &&
              desktopIssue != null &&
              lyrics.message.isEmpty)
            Text(desktopIssue, textAlign: TextAlign.center),
          SwitchListTile(
            title: const Text('灵动岛歌词'),
            subtitle: !lyrics.lockAllowed
                ? const Text('实时活动不可用')
                : !hasSong && lyrics.desktopEnabled
                ? const Text('等待播放')
                : null,
            value: lyrics.desktopEnabled,
            onChanged:
                !lyrics.busy &&
                    !preparing &&
                    !closing &&
                    (lyrics.lockActive || lyrics.lockAllowed)
                ? lyrics._setIslandEnabled
                : null,
          ),
          if (mix != null && mix.enabled == true)
            TextButton(
              onPressed: mix.busy ? null : () => mix.setEnabled(false),
              child: const Text('使用系统锁屏播放器（关闭同时播放）'),
            ),
          if (mix?.issue != null)
            Semantics(liveRegion: true, child: Text(mix!.issue!)),
          if (lyrics.message.isNotEmpty)
            Padding(
              padding: const EdgeInsets.all(16),
              child: Semantics(liveRegion: true, child: Text(lyrics.message)),
            ),
          if (onOpenPlayer != null)
            OutlinedButton(
              onPressed: onOpenPlayer,
              child: const Text('打开正在播放'),
            ),
        ],
      ),
    );
  }
}
