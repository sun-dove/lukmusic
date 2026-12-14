import 'dart:async';

import 'package:audio_service/audio_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:just_audio/just_audio.dart' as just_audio;
import 'package:mconnect/features/player/data/playback_notification_service.dart';
import 'package:mconnect/features/player/data/player_audio_controller.dart';
import 'package:mconnect/models/artist.dart';
import 'package:mconnect/models/platform_type.dart';
import 'package:mconnect/models/song.dart';
import 'package:mconnect/video_app/ios/ios_audio_service.dart';

// 此门验证锁屏与播放器接线；系统中断、真实有声和后台切歌另做真机验收。
void main() {
  const first = Song(
    id: 'first',
    platform: PlatformType.local,
    name: '本地歌曲',
    artists: [Artist(id: 'artist', name: '演奏者')],
    duration: Duration(minutes: 3),
    coverUrl: 'https://example.com/cover.jpg',
  );
  const second = Song(
    id: 'second',
    platform: PlatformType.qq,
    name: '下一首',
    artists: [],
    duration: Duration(minutes: 4),
  );
  const playlist = [first, second];

  test('换句同步当前进度，歌曲和封面仍按原队列发布，清空歌词恢复标题', () {
    final handler = IosPlaybackAudioHandler();
    final audio = _NativeAudio();
    addTearDown(() async {
      handler.unbindAudioController(audio);
      await audio.player.close();
    });
    handler.attach(_actions());
    _update(handler, first, playlist, 0);
    handler.bindAudioController(audio);
    audio.player.emit(
      playing: true,
      processing: just_audio.ProcessingState.ready,
    );
    final original = handler.mediaItem.value!;
    final originalQueue = handler.queue.value;
    audio.player.setPosition(const Duration(milliseconds: 800));
    handler.setNowPlayingLyric(original.id, '  第一句  ');
    final current = handler.mediaItem.value!;
    expect(current.title, '第一句');
    expect(current.artist, '演奏者/本地歌曲');
    expect(current.id, original.id);
    expect(current.duration, original.duration);
    expect(current.artUri, original.artUri);
    expect(current.extras, original.extras);
    expect(handler.queue.value, same(originalQueue));
    expect(handler.queue.value.first.title, first.name);
    expect(handler.queue.value.first.artist, '演奏者');
    expect(handler.playbackState.value.updatePosition, audio.player.position);
    final published = handler.playbackState.value;
    handler.setNowPlayingLyric(original.id, '第一句');
    expect(handler.mediaItem.value, same(current));
    expect(handler.playbackState.value, same(published));
    audio.player.setDuration(const Duration(seconds: 185));
    expect(handler.mediaItem.value?.duration, const Duration(seconds: 185));
    expect(handler.mediaItem.value?.title, '第一句');
    handler.setNowPlayingLyric(original.id, '第二句');
    expect(handler.mediaItem.value?.title, '第二句');
    expect(handler.mediaItem.value?.artist, '演奏者/本地歌曲');
    handler.setNowPlayingLyric(original.id, null);
    expect(handler.mediaItem.value?.title, first.name);
    expect(handler.mediaItem.value?.artist, '演奏者');
    handler.setNowPlayingLyric(original.id, '旧歌末句');
    _update(handler, second, playlist, 1);
    expect(handler.mediaItem.value?.title, second.name);
    handler.setNowPlayingLyric('qq:second', '新歌首句');
    handler.setNowPlayingLyric(original.id, '旧歌迟到');
    handler.setNowPlayingLyric(original.id, null);
    expect(handler.mediaItem.value?.title, '新歌首句');
    expect(handler.mediaItem.value?.artist, second.name);
    handler.setNowPlayingLyric('qq:second', '   ');
    expect(handler.mediaItem.value?.title, second.name);
    expect(handler.mediaItem.value?.artist, isNull);
    handler.detach();
  });

  test('恢复暂停队列时按已保存进度显示歌词，停止后拒收迟到歌词', () async {
    final handler = IosPlaybackAudioHandler();
    handler.attach(_actions());
    handler.updatePlayback(
      currentSong: first,
      playlist: playlist,
      currentIndex: 0,
      position: const Duration(seconds: 8),
      duration: first.duration,
    );
    handler.setNowPlayingLyric('local:first', '恢复的歌词');
    expect(handler.mediaItem.value?.title, '恢复的歌词');
    expect(handler.playbackState.value.playing, isFalse);
    expect(
      handler.playbackState.value.updatePosition,
      const Duration(seconds: 8),
    );
    await handler.stop();
    handler.setNowPlayingLyric('local:first', '迟到的歌词');
    expect(handler.mediaItem.value?.title, first.name);
    expect(
      handler.playbackState.value.processingState,
      AudioProcessingState.idle,
    );
    handler.detach();
  });

  test('播放出错、解绑和停止清除当前句，迟到的歌词无法恢复旧卡', () async {
    final handler = IosPlaybackAudioHandler();
    final audio = _NativeAudio();
    addTearDown(() async {
      handler.unbindAudioController(audio);
      await audio.player.close();
    });
    handler.attach(_actions());
    _update(handler, first, playlist, 0);
    audio.player.emit(
      playing: true,
      processing: just_audio.ProcessingState.ready,
    );
    handler.bindAudioController(audio);
    void showLine() {
      handler.setNowPlayingLyric('local:first', '有效歌词');
      expect(handler.mediaItem.value?.title, '有效歌词');
    }

    void checkCleared() {
      expect(handler.mediaItem.value?.title, first.name);
      handler.setNowPlayingLyric('local:first', '迟到的歌词');
      expect(handler.mediaItem.value?.title, first.name);
    }

    showLine();
    handler.reportError(audio, StateError('播放失败'), StackTrace.current);
    checkCleared();
    handler.clearError(audio);
    showLine();
    handler.unbindAudioController(audio);
    checkCleared();
    handler.bindAudioController(audio);
    showLine();
    await handler.stop();
    checkCleared();
    expect(
      handler.playbackState.value.processingState,
      AudioProcessingState.idle,
    );
    handler.detach();
    handler.setNowPlayingLyric('local:first', '迟到的歌词');
    expect(handler.mediaItem.value, isNull);
  });

  test('恢复播放队列与切歌后，锁屏显示对应歌曲、封面、时长和队列位置', () {
    final handler = IosPlaybackAudioHandler();
    handler.attach(_actions());
    _update(handler, first, playlist, 0);

    expect(handler.mediaItem.value?.id, 'local:first');
    expect(handler.mediaItem.value?.title, first.name);
    expect(handler.mediaItem.value?.artist, '演奏者');
    expect(handler.mediaItem.value?.artUri, Uri.parse(first.coverUrl!));
    expect(handler.mediaItem.value?.duration, first.duration);
    expect(handler.queue.value.map((item) => item.id), [
      'local:first',
      'qq:second',
    ]);
    expect(handler.playbackState.value.queueIndex, 0);
    expect(handler.playbackState.value.playing, isFalse);
    expect(handler.playbackState.value.controls.map((item) => item.action), [
      MediaAction.skipToPrevious,
      MediaAction.play,
      MediaAction.skipToNext,
    ]);
    expect(handler.playbackState.value.systemActions, {MediaAction.seek});

    _update(handler, second, playlist, 1);
    expect(handler.mediaItem.value?.id, 'qq:second');
    expect(handler.mediaItem.value?.title, second.name);
    expect(handler.playbackState.value.queueIndex, 1);
    handler.detach();
  });

  test('没有队列的单曲可显示，迟到的时长与标题能刷新锁屏', () {
    final handler = IosPlaybackAudioHandler();
    _update(handler, first, const [], -1);
    expect(handler.queue.value.single.id, 'local:first');
    expect(handler.playbackState.value.queueIndex, 0);
    const enriched = Song(
      id: 'first',
      platform: PlatformType.local,
      name: '读取标签后的歌曲',
      artists: [],
    );
    handler.updatePlayback(
      currentSong: enriched,
      playlist: const [],
      currentIndex: -1,
      position: Duration.zero,
      duration: const Duration(seconds: 185),
    );
    expect(handler.mediaItem.value?.title, enriched.name);
    expect(handler.mediaItem.value?.duration, const Duration(seconds: 185));
    handler.detach();
  });

  test('锁屏播放、暂停、切歌和拖动交给原播放器，解除绑定后不再响应', () async {
    final handler = IosPlaybackAudioHandler();
    final commands = <String>[];
    handler.attach(
      _actions(
        play: () async => commands.add('play'),
        pause: () async => commands.add('pause'),
        next: () async => commands.add('next'),
        previous: () async => commands.add('previous'),
        seek: (position) async => commands.add('seek:${position.inSeconds}'),
      ),
    );
    _update(handler, first, playlist, 0);
    await handler.play();
    await handler.pause();
    await handler.skipToNext();
    await handler.skipToPrevious();
    await handler.seek(const Duration(seconds: 42));
    await handler.stop();
    expect(commands, ['play', 'pause', 'next', 'previous', 'seek:42', 'pause']);
    expect(handler.playbackState.value.playing, isFalse);
    expect(
      handler.playbackState.value.processingState,
      AudioProcessingState.idle,
    );

    handler.detach();
    await handler.play();
    await handler.skipToNext();
    expect(commands.length, 6);
    expect(handler.mediaItem.value, isNull);
    expect(handler.queue.value, isEmpty);
    expect(handler.playbackState.value.controls, isEmpty);
    expect(handler.playbackState.value.systemActions, isEmpty);
    expect(
      handler.playbackState.value.processingState,
      AudioProcessingState.idle,
    );
  });

  test('系统暂停、缓冲和进度变化能及时反映到锁屏', () async {
    final handler = IosPlaybackAudioHandler();
    final audio = _NativeAudio();
    addTearDown(() async {
      handler.unbindAudioController(audio);
      await audio.player.close();
    });
    handler.attach(_actions());
    _update(handler, first, playlist, 0);
    handler.bindAudioController(audio);
    audio.player.emit(
      playing: true,
      processing: just_audio.ProcessingState.ready,
    );
    expect(handler.playbackState.value.playing, isTrue);
    expect(handler.playbackState.value.controls[1].action, MediaAction.pause);

    // 模拟系统中断/拔耳机令 just_audio 暂停，不另造第二套中断状态机。
    audio.player.emit(
      playing: false,
      processing: just_audio.ProcessingState.ready,
    );
    expect(handler.playbackState.value.playing, isFalse);
    expect(handler.playbackState.value.controls[1].action, MediaAction.play);
    audio.player.emit(
      playing: true,
      processing: just_audio.ProcessingState.buffering,
    );
    expect(
      handler.playbackState.value.processingState,
      AudioProcessingState.buffering,
    );
    audio.player.setPosition(const Duration(seconds: 37));
    expect(
      handler.playbackState.value.updatePosition,
      const Duration(seconds: 37),
    );
    audio.player.setDuration(const Duration(seconds: 190));
    expect(handler.mediaItem.value?.duration, const Duration(seconds: 190));
    audio.player.setPosition(const Duration(seconds: 60));
    audio.player.emit(
      playing: true,
      processing: just_audio.ProcessingState.completed,
    );
    expect(handler.playbackState.value.playing, isFalse);
    expect(handler.playbackState.value.controls[1].action, MediaAction.play);
    expect(
      handler.playbackState.value.updatePosition,
      const Duration(seconds: 60),
    );
    audio.player.emit(
      playing: true,
      processing: just_audio.ProcessingState.ready,
    );
    expect(handler.playbackState.value.controls[1].action, MediaAction.pause);
    handler.detach();
  });

  test('播放失败可恢复，播放器重建后旧实例的迟到事件不能覆盖新状态', () async {
    final handler = IosPlaybackAudioHandler();
    final previous = _NativeAudio();
    final current = _NativeAudio();
    addTearDown(() async {
      handler.unbindAudioController(current);
      await previous.player.close();
      await current.player.close();
    });
    handler.attach(_actions());
    _update(handler, first, playlist, 0);
    handler.bindAudioController(previous);
    previous.player.emit(
      playing: true,
      processing: just_audio.ProcessingState.ready,
    );
    previous.player.events.addError(just_audio.PlayerException(1004, '无法读取音频'));
    expect(
      handler.playbackState.value.processingState,
      AudioProcessingState.error,
    );
    expect(handler.playbackState.value.playing, isFalse);
    expect(handler.playbackState.value.errorCode, 1004);
    expect(handler.playbackState.value.errorMessage, '无法读取音频');

    handler.bindAudioController(current);
    current.player.emit(
      playing: true,
      processing: just_audio.ProcessingState.ready,
    );
    handler.unbindAudioController(previous);
    handler.reportError(previous, StateError('旧播放器失败'), StackTrace.current);
    previous.player.emit(
      playing: false,
      processing: just_audio.ProcessingState.idle,
    );
    expect(
      handler.playbackState.value.processingState,
      AudioProcessingState.ready,
    );
    expect(handler.playbackState.value.playing, isTrue);
    expect(handler.playbackState.value.errorCode, isNull);
    handler.detach();
  });
}

void _update(
  IosPlaybackAudioHandler handler,
  Song song,
  List<Song> playlist,
  int index,
) => handler.updatePlayback(
  currentSong: song,
  playlist: playlist,
  currentIndex: index,
  position: Duration.zero,
  duration: song.duration,
);

PlaybackNotificationActions _actions({
  PlaybackCommand? play,
  PlaybackCommand? pause,
  PlaybackCommand? next,
  PlaybackCommand? previous,
  PlaybackSeekCommand? seek,
}) => PlaybackNotificationActions(
  play: play ?? () async {},
  pause: pause ?? () async {},
  skipToNext: next ?? () async {},
  skipToPrevious: previous ?? () async {},
  seek: seek ?? (_) async {},
  toggleLikeCurrentSong: () async {},
  toggleFloatingLyrics: () async {},
);

/// 内存事件边界，不创建 AudioPlayer 或调用任何原生音频插件。
class _NativeAudio extends Fake implements JustAudioController {
  @override
  final _NativePlayer player = _NativePlayer();

  @override
  Future<void> stop() async =>
      player.emit(playing: false, processing: just_audio.ProcessingState.idle);
}

class _NativePlayer extends Fake implements just_audio.AudioPlayer {
  final events = StreamController<just_audio.PlaybackEvent>.broadcast(
    sync: true,
  );
  final _playing = StreamController<bool>.broadcast(sync: true);
  final _speed = StreamController<double>.broadcast(sync: true);
  final _positions = StreamController<Duration>.broadcast(sync: true);
  final _durations = StreamController<Duration?>.broadcast(sync: true);

  @override
  bool playing = false;
  @override
  just_audio.ProcessingState processingState = just_audio.ProcessingState.idle;
  @override
  Duration position = Duration.zero;
  @override
  Duration bufferedPosition = Duration.zero;
  @override
  double speed = 1;

  @override
  Stream<just_audio.PlaybackEvent> get playbackEventStream => events.stream;
  @override
  Stream<bool> get playingStream => _playing.stream;
  @override
  Stream<double> get speedStream => _speed.stream;
  @override
  Stream<Duration> get positionStream => _positions.stream;
  @override
  Stream<Duration?> get durationStream => _durations.stream;

  void emit({
    required bool playing,
    required just_audio.ProcessingState processing,
  }) {
    this.playing = playing;
    processingState = processing;
    events.add(just_audio.PlaybackEvent(processingState: processing));
    _playing.add(playing);
  }

  void setPosition(Duration value) {
    position = value;
    _positions.add(value);
  }

  void setDuration(Duration value) => _durations.add(value);

  Future<void> close() async {
    await events.close();
    await _playing.close();
    await _speed.close();
    await _positions.close();
    await _durations.close();
  }
}
