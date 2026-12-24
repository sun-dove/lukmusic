import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hive_flutter/hive_flutter.dart';

import '../../core/widgets/music_color_picker.dart';
import '../../features/player/presentation/providers/lyrics_offset_provider.dart';
import '../../features/player/presentation/providers/lyrics_provider.dart';
import '../../features/player/presentation/providers/player_provider.dart';
import '../../lyrics/lyrics_progress.dart';
import '../../lyrics/models/lyrics_line.dart';
import '../ik/ik_estimated_word_preview.dart';
import '../ik/ik_impulse_runtime.dart';
import '../ik/ik_lyrics_render_mode.dart';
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

const _desktopColors = [
  Color(0xff291c24),
  Color(0xff000000),
  Color(0xff285895),
  Color(0xff7050ab),
  Color(0xffad4375),
  Color(0xff186a59),
];

typedef _DesktopStyle = ({Color background, double scale});

Map<String, num> _desktopArgs(_DesktopStyle style) => {
  'backgroundColor': style.background.toARGB32(),
  'scale': style.scale,
};

class IosSystemLyrics extends ChangeNotifier {
  IosSystemLyrics(this.ref) {
    _card = ref.read(iosNowPlayingLyricProvider);
    final settings = Hive.isBoxOpen('settings') ? Hive.box('settings') : null;
    _desktopWanted = _card != null && settings?.get(_desktopKey) != false;
    final saved = settings?.get(_desktopStyleKey);
    final color = saved is Map ? saved['backgroundColor'] : null;
    final scale = saved is Map ? saved['scale'] : null;
    _desktopStyle = (
      background: color is int && color >= 0xff000000 && color <= 0xffffffff
          ? Color(color)
          : _desktopColors.first,
      scale: scale is num && scale.isFinite
          ? scale.clamp(0.8, 1.3).toDouble()
          : 1.0,
    );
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
      final durationChanged =
          _sentTiming?.duration != null && previous?.duration != next.duration;
      if (changed || durationChanged || (_listening && _clock == null)) {
        unawaited(_sync(force: changed));
      }
    }, fireImmediately: true);
  }

  final Ref ref;
  static const _desktopKey = 'ik.ios.desktopLyrics';
  static const _desktopStyleKey = 'ik.ios.desktopLyricsStyle';
  late _DesktopStyle _desktopStyle;
  bool _applyingStyle = false;
  String? _styleIssue;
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
  double _inlineHeight = 0;
  bool lockAllowed = false, lockActive = false, busy = false;
  String pipPhase = 'idle';
  String message = '';
  VoidCallback? openPlayer;
  int _revision = 0;
  String? _sentKey;
  LyricsDocument? _sentDocument;
  ({IkLyricsRenderMode mode, Duration? duration})? _sentTiming;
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
        if (_card != null) 'inlineDesktopLyrics': true,
        if (_card != null) 'hideDesktopInPlayer': true,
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
    _desktopPicture = data['desktopLyrics'] == true;
    pipSupported = data['pipSupported'] == true;
    pipPrepared = data['pipPrepared'] == true;
    pipActive = data['pipActive'] == true;
    _inlineHeight = _desktopPicture && pipPrepared && !pipActive
        ? (data['inlineHeight'] as num?)?.toDouble() ?? 0
        : 0;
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
    if (newlyDismissed && Hive.isBoxOpen('settings')) {
      try {
        await Hive.box('settings').put(_desktopKey, false);
      } on Object {
        if (!_desktopWanted) _error('无法保存灵动岛歌词设置，请重试');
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
      _sentTiming = null;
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
    if (_card != null && ikWordLyricsPreview) {
      _listeners.add(
        ref.listen(
          ikLyricsRenderModeProvider,
          (_, _) => unawaited(_sync(force: true)),
        ),
      );
    }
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
          _card != null &&
          (lockActive ||
              (_desktopPicture && (pipActive || pipPhase == 'inline')));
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
    final mode = _listening && _card != null && ikWordLyricsPreview
        ? ref.read(ikLyricsRenderModeProvider)
        : null;
    final estimate =
        mode == IkLyricsRenderMode.estimated &&
        doc != null &&
        doc.format != LyricsFormat.unknown;
    final timing = mode == null
        ? null
        : (mode: mode, duration: estimate ? player.duration : null);
    final includeLines =
        _listening &&
        (resend ||
            key != _sentKey ||
            !identical(doc, _sentDocument) ||
            timing != _sentTiming ||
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
    final sampleTime = measured ? clock!.elapsed : Duration.zero;
    final expired =
        measured &&
        tick.status == IkPlaybackClockStatus.sampled &&
        sampleTime - tick.observedAt >=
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
    Map<String, Object> encodeLine(int index) {
      final original = timeline[index];
      final value = estimate
          ? ikEstimatedWordTimingLine(
              original,
              nextTimestamp: index + 1 < timeline.length
                  ? timeline[index + 1].timestamp
                  : null,
              trackDuration: player.duration,
            )
          : original;
      return {
        'time': seconds(value.timestamp),
        'text': value.text,
        'translation': value.translation ?? '',
        if (!identical(value, original)) 'estimated': true,
        if (value.hasWordTiming)
          'words': [
            for (final word in value.words!)
              {
                'word': word.word,
                'start': seconds(word.start),
                'duration': seconds(word.duration),
              },
          ],
      };
    }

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
      if (mode != null && measured && (running || expired) && player.isPlaying)
        'desktopPosition': seconds(tick.positionAt(sampleTime)),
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
      if (includeLines) ...{
        if (mode != null) 'desktopRenderMode': mode.name,
        'lines': List.generate(timeline.length, encodeLine, growable: false),
      },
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
        _sentTiming = timing;
        _sentStatus = status;
      }
      final lifecycle = WidgetsBinding.instance.lifecycleState;
      if (_desktopWanted &&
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
    final previous = _desktopWanted;
    _desktopWanted = enabled;
    _startFailed = false;
    busy = true;
    notifyListeners();
    try {
      if (Hive.isBoxOpen('settings')) {
        await Hive.box('settings').put(_desktopKey, enabled);
      }
    } on Object {
      _desktopWanted = previous;
      _error('无法保存灵动岛歌词设置，请重试');
      return;
    } finally {
      busy = false;
      if (!_closed) notifyListeners();
    }
    if (_closed || (enabled && _player?.currentSong == null)) return;
    await _changeActivity(
      enabled ? 'startLock' : 'stopLock',
      syncFirst: enabled,
    );
  }

  Future<void> action(String method) async {
    await _ready;
    await _changeActivity(method, syncFirst: true);
  }

  Future<bool> _applyDesktopStyle(_DesktopStyle style) async {
    try {
      return await channel.invokeMethod<bool>(
            'setDesktopLyricsStyle',
            _desktopArgs(style),
          ) ==
          true;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }

  Future<void> _setDesktopStyle({Color? background, double? scale}) async {
    if (_closed || !_desktopPicture) return;
    var saved = _desktopStyle;
    _desktopStyle = (
      background: background?.withValues(alpha: 1) ?? saved.background,
      scale: scale ?? saved.scale,
    );
    _styleIssue = null;
    notifyListeners();
    // 等上一笔完成再提交最新选择，避免快速拖动时旧结果覆盖新值。
    if (_applyingStyle) return;
    _applyingStyle = true;
    try {
      while (!_closed && saved != _desktopStyle) {
        final next = _desktopStyle;
        if (await _applyDesktopStyle(next)) {
          try {
            if (Hive.isBoxOpen('settings')) {
              await Hive.box('settings')
                  .put(_desktopStyleKey, _desktopArgs(next));
            }
            saved = next;
            continue;
          } on Object {
            if (!_closed && _desktopPicture) await _applyDesktopStyle(saved);
          }
        }
        if (!_closed && _desktopStyle == next) {
          _desktopStyle = saved;
          _styleIssue = '无法更新桌面歌词外观，请重试';
          notifyListeners();
        }
      }
    } finally {
      _applyingStyle = false;
    }
  }

  Future<void> _changeActivity(String method, {bool syncFirst = false}) async {
    if (!_connected || _closed || busy) return;
    busy = true;
    if (method == 'startDesktopLyrics') _styleIssue = null;
    message = '';
    _listen(true);
    notifyListeners();
    try {
      if (syncFirst) await _sync(force: true);
      if (_closed) return;
      final data = await channel.invokeMapMethod<String, dynamic>(
        method,
        method == 'startDesktopLyrics' ? _desktopArgs(_desktopStyle) : null,
      );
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

class IosDesktopLyricsInset extends ConsumerWidget {
  const IosDesktopLyricsInset({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final height = ref.watch(
      iosSystemLyricsProvider.select((s) => s._inlineHeight),
    );
    final media = MediaQuery.of(context);
    final visible = height > 0 && media.viewInsets.bottom == 0;
    final bottom = visible ? media.viewPadding.bottom + height + 16 : 0.0;
    return ColoredBox(
      color: visible
          ? Theme.of(context).scaffoldBackgroundColor
          : Colors.transparent,
      child: Padding(
        padding: EdgeInsets.only(bottom: bottom),
        child: MediaQuery(
          data: visible
              ? media
                    .removePadding(removeBottom: true)
                    .copyWith(
                      size: Size(media.size.width, media.size.height - bottom),
                    )
              : media,
          child: child,
        ),
      ),
    );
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
    final inline =
        lyrics._desktopPicture &&
        lyrics.pipPrepared &&
        !lyrics.pipActive &&
        (lyrics.pipPhase == 'inline' || lyrics.pipPhase == 'restoring');
    final preparing = lyrics.pipPrepared && !lyrics.pipActive && !inline;
    final style = lyrics._desktopStyle;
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
          SwitchListTile(
            title: const Text('桌面歌词'),
            value: lyrics.pipPrepared && !closing,
            subtitle: closing
                ? const Text('正在关闭')
                : preparing
                ? const Text('正在开启')
                : desktopIssue != null && lyrics.message.isEmpty
                ? Text(desktopIssue)
                : null,
            onChanged:
                lyrics.busy ||
                    closing ||
                    (!lyrics.pipPrepared && desktopIssue != null)
                ? null
                : (enabled) => lyrics.action(
                    enabled ? 'startDesktopLyrics' : 'stopPicture',
                  ),
          ),
          if (lyrics._desktopPicture && lyrics.pipPrepared && !closing) ...[
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: LyricsColorSection(
                children: [
                  MusicColorPalette(
                    label: '桌面歌词背景色',
                    value: style.background,
                    fallbackColor: _desktopColors.first,
                    presets: _desktopColors,
                    defaultColor: _desktopColors.first,
                    touchTargets: true,
                    compactTouchTargets: true,
                    onChanged: (color) =>
                        lyrics._setDesktopStyle(background: color),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Row(
                children: [
                  const Text('大小'),
                  Expanded(
                    child: Semantics(
                      label: '桌面歌词大小',
                      child: Slider(
                        min: 0.8,
                        max: 1.3,
                        divisions: 10,
                        value: style.scale,
                        semanticFormatterCallback: (v) =>
                            '${(v * 100).round()}%',
                        onChanged: (v) => lyrics._setDesktopStyle(
                          scale: (v * 100).round() / 100,
                        ),
                      ),
                    ),
                  ),
                  Text('${(style.scale * 100).round()}%'),
                ],
              ),
            ),
            if (lyrics._styleIssue case final issue?)
              Semantics(liveRegion: true, child: Text(issue)),
          ],
          SwitchListTile(
            title: const Text('灵动岛歌词'),
            subtitle: !lyrics.lockAllowed
                ? const Text('实时活动不可用')
                : !hasSong && lyrics.desktopEnabled
                ? const Text('等待播放')
                : null,
            value: lyrics.desktopEnabled,
            onChanged: !lyrics.busy && (lyrics.lockActive || lyrics.lockAllowed)
                ? lyrics.setDesktopEnabled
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
