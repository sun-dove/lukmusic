import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:mconnect/features/player/presentation/providers/lyrics_offset_provider.dart';
import 'package:mconnect/features/player/presentation/providers/lyrics_provider.dart';
import 'package:mconnect/features/player/presentation/providers/player_provider.dart';
import 'package:mconnect/lyrics/models/lyrics_line.dart';
import 'package:mconnect/models/song.dart';
import 'package:mconnect/models/platform_type.dart';
import 'package:mconnect/video_app/ik/ik_estimated_word_preview.dart';
import 'package:mconnect/video_app/ik/ik_lyrics_render_mode.dart';
import 'package:mconnect/video_app/ik/ik_playback_clock.dart';
import 'package:mconnect/video_app/ik/ik_player_lyrics_style.dart';
import 'package:mconnect/video_app/ios/ios_playback_mix.dart';
import 'package:mconnect/video_app/ios/ios_system_lyrics.dart';

const _chan = IosSystemLyrics.channel;
const _song = Song(
  id: 'one',
  platform: PlatformType.local,
  name: '第一首',
  artists: [],
);
const _second = Song(
  id: 'two',
  platform: PlatformType.local,
  name: '第二首',
  artists: [],
);

class _Player extends StateNotifier<PlayerState> implements PlayerNotifier {
  _Player()
    : super(
        const PlayerState(currentSong: _song, duration: Duration(minutes: 5)),
      );
  int pauses = 0;
  int toggles = 0;
  final skips = <String>[];

  @override
  Future<void> skipToPrevious() async => skips.add('previous');
  @override
  Future<void> skipToNext() async => skips.add('next');
  @override
  Future<void> previousQueueEntry() => skipToPrevious();
  @override
  Future<void> nextQueueEntry() => skipToNext();

  @override
  Future<void> togglePlay() async {
    toggles++;
    state = state.copyWith(isPlaying: !state.isPlaying);
  }

  void switchTo(Song song) =>
      state = PlayerState(currentSong: song, isPlaying: true);
  void setDuration(Duration duration) =>
      state = state.copyWith(duration: duration);
  void restore(Song song, Duration position) =>
      state = PlayerState(currentSong: song, position: position);
  void clear() => state = const PlayerState();
  @override
  Future<void> pause() async {
    pauses++;
    state = state.copyWith(isPlaying: false);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Clock implements IkPlaybackClockSource {
  final events = StreamController<IkPlaybackClockSnapshot>.broadcast(
    sync: true,
  );
  @override
  Stream<IkPlaybackClockSnapshot> get snapshots => events.stream;
  @override
  Duration elapsed = Duration.zero;
  @override
  IkPlaybackClockSnapshot snapshot = const IkPlaybackClockSnapshot();

  void sample(
    int seconds, {
    int milliseconds = 0,
    bool notify = true,
    Song song = _second,
    IkPlaybackClockStatus status = IkPlaybackClockStatus.sampled,
  }) {
    elapsed = Duration(seconds: seconds, milliseconds: milliseconds);
    snapshot = IkPlaybackClockSnapshot(
      songKey: lyricsOffsetSongKey(song),
      mediaGeneration: 2,
      sequence: snapshot.sequence + 1,
      status: status,
      position: elapsed,
      observedAt: elapsed,
      speed: 1,
      paused: status == IkPlaybackClockStatus.paused,
      buffering: status == IkPlaybackClockStatus.buffering,
      duration: const Duration(minutes: 5),
    );
    if (notify) events.add(snapshot);
  }
}

void main() {
  final messenger =
      TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger;
  late _Player player;
  late ProviderContainer container;
  late Map<String, Object?> status;
  late List<Map<dynamic, dynamic>> packets;
  late List<String> calls;
  late List<Object?> desktopStyles;
  Completer<bool>? pendingStyle;
  late bool keepLyricsOnLock;
  late bool decline;
  late bool rejectLyrics;
  late _Clock clock;
  late List<(String, String?)> card;
  late int lyricsLoads;
  late Completer<LyricsDocument?> oldLyrics;
  setUp(() {
    player = _Player();
    decline = false;
    keepLyricsOnLock = false;
    rejectLyrics = false;
    clock = _Clock();
    card = [];
    packets = [];
    calls = [];
    desktopStyles = [];
    pendingStyle = null;
    lyricsLoads = 0;
    oldLyrics = Completer();
    status = {
      'pipSupported': true,
      'pipActive': false,
      'pipPrepared': false,
      'lockActive': false,
      'lockAllowed': true,
      'message': '',
    };
    messenger.setMockMethodCallHandler(_chan, (call) async {
      calls.add(call.method);
      switch (call.method) {
        case 'ready':
          keepLyricsOnLock =
              (call.arguments as Map)['keepLyricsOnLock'] == true;
          expect(
            (call.arguments as Map)['inlineDesktopLyrics'] == true,
            keepLyricsOnLock,
          );
          expect(
            (call.arguments as Map)['hideDesktopInPlayer'] == true,
            keepLyricsOnLock,
          );
        case 'startDesktopLyrics':
          desktopStyles.add(call.arguments);
          if (decline) {
            throw PlatformException(code: 'unavailable', message: '桌面歌词启动失败');
          }
          status['pipPrepared'] = true;
          status['desktopLyrics'] = true;
        case 'setDesktopLyricsStyle':
          desktopStyles.add(call.arguments);
          if (pendingStyle != null) return pendingStyle!.future;
          return !decline;
        case 'stopPicture':
          status['pipActive'] = false;
          status['pipPrepared'] = false;
          status['desktopLyrics'] = false;
        case 'sync':
          packets.add(Map.from(call.arguments as Map));
          if (rejectLyrics &&
              (packets.last['lines'] as List?)?.isNotEmpty == true) {
            return false;
          }
          return true;
        case 'startLock':
          if (decline) {
            throw PlatformException(code: 'live_disabled', message: '系统未授权');
          }
          status['lockActive'] = true;
          status['dismissed'] = false;
          status['resumeAfterUnlock'] = false;
        case 'stopLock':
          status['lockActive'] = false;
          status['resumeAfterUnlock'] = false;
      }
      return Map.of(status);
    });
  });
  tearDown(() async {
    container.dispose();
    await clock.events.close();
    messenger.setMockMethodCallHandler(_chan, null);
    if (Hive.isBoxOpen('settings')) await Hive.box('settings').close();
  });

  ProviderContainer makeContainer({
    bool withCard = false,
    IosPlaybackMix? mix,
  }) {
    return ProviderContainer(
      overrides: [
        if (mix != null) iosPlaybackMixProvider.overrideWith((ref) => mix),
        if (withCard)
          iosNowPlayingLyricProvider.overrideWithValue(
            (key, line) => card.add((key, line)),
          ),
        ikMobilePlaybackClockProvider.overrideWithValue(clock),
        playerProvider.overrideWith((ref) => player),
        lyricsOffsetProvider.overrideWith((ref) => LyricsOffsetNotifier()),
        lyricsProvider.overrideWith((ref) async {
          lyricsLoads++;
          final song = ref.watch(playerProvider.select((s) => s.currentSong));
          if (song == _song) return oldLyrics.future;
          return const LyricsDocument(
            format: LyricsFormat.lrc,
            lines: [
              LyricsLine(
                timestamp: Duration(milliseconds: 125),
                text: '新歌首句',
                translation: '翻译',
                words: [
                  WordTiming(
                    word: '新歌',
                    start: Duration(milliseconds: 150),
                    duration: Duration(milliseconds: 375),
                  ),
                ],
              ),
              LyricsLine(timestamp: Duration(seconds: 6), text: '新歌尾句'),
            ],
          );
        }),
      ],
    );
  }

  setUp(() {
    container = makeContainer();
  });

  Future<dynamic> incoming(String method, Map<String, dynamic> args) async {
    final response = Completer<ByteData?>();
    const codec = StandardMethodCodec();
    await messenger.handlePlatformMessage(
      _chan.name,
      codec.encodeMethodCall(MethodCall(method, args)),
      response.complete,
    );
    final data = await response.future;
    return data == null ? null : codec.decodeEnvelope(data);
  }

  Future<IosSystemLyrics> beginSong({
    bool withCard = false,
    IosPlaybackMix? mix,
  }) async {
    if (withCard) {
      container.dispose();
      player = _Player();
      container = makeContainer(withCard: true, mix: mix);
    }
    final service = container.read(iosSystemLyricsProvider);
    await service.refresh();
    if (!withCard) await service.action('startLock');
    clock.sample(2, notify: false);
    player.switchTo(_second);
    await container.read(lyricsProvider.future);
    await Future<void>.delayed(Duration.zero);
    expect(
      packets.any(
        (packet) =>
            packet['position'] == 2.0 &&
            packet['speed'] == 1.0 &&
            (packet['lines'] as List?)?.length == 2,
      ),
      isTrue,
    );
    return service;
  }

  test('同曲复前台从2秒到8秒，立即重发整份歌词并复用原活动', () async {
    final service = await beginSong();
    calls.clear();
    packets.clear();
    clock.sample(8, notify: false);
    await service.refresh();
    expect(calls, isNot(contains('startLock')));
    expect(packets.last['position'], 8.0);
    expect(packets.last['speed'], 1.0);
    expect(packets.last['lines'], hasLength(2));
    expect(packets.last['forcePublish'], true);
  });

  test('主屏采样中断后无解锁通知，第一帧补发一次完整时间轴', () async {
    await beginSong(withCard: true);
    clock.sample(2);
    await Future<void>.delayed(Duration.zero);
    calls.clear();
    packets.clear();
    clock.sample(8);
    await Future<void>.delayed(Duration.zero);
    expect(packets.single['position'], 8.0);
    expect(packets.single['forcePublish'], isTrue);
    expect(packets.single['lines'], hasLength(2));
    expect(card.last, ('local:two', '新歌尾句'));
    clock.sample(9);
    await Future<void>.delayed(Duration.zero);
    expect(packets.where((p) => p['forcePublish'] == true), hasLength(1));
    expect(calls, isNot(contains('startLock')));
    expect(calls, isNot(contains('ready')));
  });

  test('灵动岛和桌面横条同句滚动仅补发实测位置，不重发播放卡和时间轴', () async {
    final service = await beginSong(withCard: true);
    clock.sample(2);
    await Future<void>.delayed(Duration.zero);
    Future<void> checkPosition(int milliseconds) async {
      packets.clear();
      card.clear();
      await Future<void>.delayed(const Duration(milliseconds: 210));
      clock.sample(2, milliseconds: milliseconds);
      await Future<void>.delayed(Duration.zero);
      expect(packets.single['position'], 2 + milliseconds / 1000);
      expect(packets.single['measuredLyrics'], isTrue);
      expect(packets.single.containsKey('lines'), isFalse);
      expect(card, isEmpty);
    }

    expect(service.lockActive, isTrue);
    await checkPosition(200);
    await service.action('startDesktopLyrics');
    status['pipActive'] = true;
    await incoming('state', Map.of(status));
    await Future<void>.delayed(Duration.zero);
    expect(service.lockActive, isTrue);
    expect(service.pipActive, isTrue);
    await checkPosition(400);
    await service.setDesktopEnabled(false);
    expect(service.pipActive, isTrue);
    await checkPosition(600);
  });

  if (ikWordLyricsPreview) {
    test('桌面横条复用播放页估算，按曲长更新尾句，切换模式保留真实字时', () async {
      await Hive.openBox('settings', bytes: Uint8List(0));
      container.dispose();
      player = _Player()..switchTo(_song);
      clock.sample(2, song: _song, notify: false);
      container = makeContainer(withCard: true);
      const plain = LyricsLine(timestamp: Duration.zero, text: '长句后的间奏');
      const tail = LyricsLine(timestamp: Duration(seconds: 13), text: '最后一行');
      const document = LyricsDocument(
        format: LyricsFormat.lrc,
        lines: [
          plain,
          LyricsLine(
            timestamp: Duration(seconds: 12),
            text: '真实',
            words: [
              WordTiming(
                word: '真实',
                start: Duration(milliseconds: 12100),
                duration: Duration(milliseconds: 650),
              ),
            ],
          ),
          tail,
        ],
      );
      final service = container.read(iosSystemLyricsProvider);
      oldLyrics.complete(document);
      await container.read(lyricsProvider.future);
      await service.refresh();
      List rows() => packets.last['lines'] as List;
      void checkTiming(int index, LyricsLine expected) {
        expect(rows()[index]['words'], [
          for (final word in expected.words!)
            {
              'word': word.word,
              'start': word.start.inMicroseconds / 1000000,
              'duration': word.duration.inMicroseconds / 1000000,
            },
        ]);
      }

      checkTiming(
        0,
        ikEstimatedWordTimingLine(
          plain,
          nextTimestamp: const Duration(seconds: 12),
        ),
      );
      checkTiming(1, document.lines[1]);
      checkTiming(2, ikEstimatedWordTimingLine(tail));
      expect(rows().first['estimated'], isTrue);
      expect(rows()[1]['estimated'], isNull);
      expect(plain.words, isNull);
      for (final age in [180, 400]) {
        clock.elapsed = clock.snapshot.observedAt + Duration(milliseconds: age);
        await service.refresh();
        expect(packets.last['position'], 2.0);
        expect(packets.last['desktopPosition'], age == 180 ? 2.18 : 2.25);
        expect(packets.last['speed'], age == 180 ? 1.0 : 0.0);
      }
      packets.clear();
      const length = Duration(milliseconds: 13600);
      player.setDuration(length);
      await Future<void>.delayed(Duration.zero);
      checkTiming(2, ikEstimatedWordTimingLine(tail, trackDuration: length));
      final mode = container.read(ikLyricsRenderModeProvider.notifier);
      for (final value in [IkLyricsRenderMode.timed, IkLyricsRenderMode.line]) {
        packets.clear();
        await mode.setMode(value);
        await Future<void>.delayed(Duration.zero);
        expect(packets.single['desktopRenderMode'], value.name);
        expect(rows().first['words'], isNull);
        checkTiming(1, document.lines[1]);
      }
      await mode.setMode(IkLyricsRenderMode.estimated);
      await Future<void>.delayed(Duration.zero);
      checkTiming(2, ikEstimatedWordTimingLine(tail, trackDuration: length));
      expect(lyricsLoads, 1);
    });
  }

  test('同时播放时显示带控制的歌词卡，切换系统混音立即同步并保留播放卡数据', () async {
    var system = true;
    final mix = IosPlaybackMix(
      readPreference: () => true,
      save: (_) async {},
      configure: (value) async => system = value,
      readSystem: () async => system,
    );
    await mix.restore();
    await beginSong(withCard: true, mix: mix);
    expect(packets.last['cardLyrics'], isFalse);
    expect(packets.last['showTransport'], isTrue);
    expect(packets.last['duration'], 300.0);
    expect(packets.last['position'], 2.0);
    expect(packets.last['measuredLyrics'], isTrue);
    expect(card.last, ('local:two', '新歌首句'));
    calls.clear();
    packets.clear();
    await mix.setEnabled(false);
    await Future<void>.delayed(Duration.zero);
    expect(packets.single['cardLyrics'], isTrue);
    expect(packets.single['showTransport'], isFalse);
    await mix.setEnabled(true);
    await Future<void>.delayed(Duration.zero);
    expect(packets.last['cardLyrics'], isFalse);
    expect(packets.last['showTransport'], isTrue);
    expect(packets, hasLength(2));
    expect(calls, isNot(contains('startLock')));
    expect(player.pauses, 0);
  });

  test('锁屏的暂停、续播和前后曲走原播放器，旧歌曲的通道命令失效', () async {
    await beginSong(withCard: true);
    expect(
      await incoming('command', {'action': 'toggle', 'key': 'local:one'}),
      isFalse,
    );
    expect(player.toggles, 0);
    expect(
      await incoming('command', {'action': 'toggle', 'key': 'local:two'}),
      isTrue,
    );
    expect(player.toggles, 1);
    expect(packets.last['speed'], 0.0);
    expect(
      await incoming('command', {'action': 'toggle', 'key': 'local:two'}),
      isTrue,
    );
    expect(player.toggles, 2);
    expect(packets.last['speed'], 1.0);
    for (final action in ['previous', 'next']) {
      expect(
        await incoming('command', {'action': action, 'key': 'local:two'}),
        isTrue,
      );
    }
    expect(player.skips, ['previous', 'next']);
  });

  test('锁屏缺少新读数时保留5.9秒首句，收到6秒样本才换句', () async {
    await beginSong(withCard: true);
    clock.sample(5, milliseconds: 900);
    clock.elapsed = const Duration(milliseconds: 6300);
    await incoming('sample', {'key': 'local:two'});
    expect(card.last, ('local:two', '新歌首句'));
    expect(packets.last['position'], 5.9);
    expect(packets.last['speed'], 0.0);
    clock.sample(6);
    await Future<void>.delayed(Duration.zero);
    expect(card.last, ('local:two', '新歌尾句'));
    expect(packets.last['position'], 6.0);
    expect(packets.last['speed'], 1.0);
  });

  test('活动到期只向播放器取样，缓冲、回拖和跨句后锁屏与岛同步', () async {
    final service = await beginSong(withCard: true);
    packets.clear();
    calls.clear();
    clock.sample(3, notify: false, status: IkPlaybackClockStatus.buffering);
    expect(await incoming('sample', {'key': 'local:one'}), isFalse);
    expect(packets, isEmpty);
    expect(await incoming('sample', {'key': 'local:two'}), isTrue);
    expect(packets.last['position'], 3.0);
    expect(packets.last['speed'], 0.0);
    expect(card.last, ('local:two', '新歌首句'));
    clock.sample(8, notify: false);
    await incoming('sample', {'key': 'local:two'});
    expect(card.last, ('local:two', '新歌尾句'));
    clock.sample(2, notify: false, status: IkPlaybackClockStatus.paused);
    await incoming('sample', {'key': 'local:two'});
    expect(card.last, ('local:two', '新歌首句'));
    expect(packets.last['position'], 2.0);
    expect(packets.last['speed'], 0.0);
    expect(calls, isNot(contains('ready')));
    expect(calls, isNot(contains('startLock')));
    await service.setDesktopEnabled(false);
    expect(await incoming('sample', {'key': 'local:two'}), isFalse);
  });

  test('播放器提前完成时系统卡收起歌词，混音卡停止计时并显示播放按钮', () async {
    await beginSong(withCard: true);
    clock.sample(60, status: IkPlaybackClockStatus.completed);
    await Future<void>.delayed(Duration.zero);
    expect(card.last, ('local:two', null));
    expect(packets.last['position'], 60.0);
    expect(packets.last['speed'], 0.0);
    expect(packets.last['playing'], isFalse);
    clock.sample(61);
    await Future<void>.delayed(Duration.zero);
    expect(packets.last['playing'], isTrue);
    expect(packets.last['speed'], 1.0);
  });

  test('完整歌词同步被拒后，同一首歌下次同步重发', () async {
    rejectLyrics = true;
    await beginSong();
    rejectLyrics = false;
    packets.clear();
    clock.sample(8);
    await Future<void>.delayed(Duration.zero);
    expect(packets.last['position'], 8.0);
    expect(packets.last['lines'], hasLength(2));
  });

  test('播放自动开启灵动岛，解锁停留桌面仍能补发，手动关闭后播放卡独立更新', () async {
    await Hive.openBox('settings', bytes: Uint8List(0));
    final service = await beginSong(withCard: true);
    expect(calls.where((method) => method == 'startLock'), hasLength(1));
    expect(card.last, ('local:two', '新歌首句'));
    clock.sample(3);
    final count = card.length;
    clock.sample(4);
    expect(card, hasLength(count));
    clock.sample(8, notify: false);
    await incoming('refresh', {});
    expect(card.last, ('local:two', '新歌尾句'));
    expect(packets.last['lines'], hasLength(2));
    expect(packets.last['forcePublish'], isTrue);
    expect(packets.last['cardLyrics'], isTrue);
    await service.setDesktopEnabled(false);
    expect(service.lockActive, isFalse);
    await service.refresh();
    clock.sample(2);
    expect(card.last, ('local:two', '新歌首句'));
    expect(calls.where((method) => method == 'startLock'), hasLength(1));
    container.dispose();
    player = _Player()..switchTo(_second);
    container = makeContainer(withCard: true);
    final restored = container.read(iosSystemLyricsProvider);
    await restored.refresh();
    await container.read(lyricsProvider.future);
    await Future<void>.delayed(Duration.zero);
    expect(restored.desktopEnabled, isFalse);
    expect(card.last, ('local:two', '新歌首句'));
    expect(calls.where((method) => method == 'startLock'), hasLength(1));
    await restored.setDesktopEnabled(true);
    expect(restored.lockActive, isTrue);
    expect(player.pauses, 0);
  });

  test('已关闭桌面歌词时重连即使没有当前句柄也清理旧活动', () async {
    final box = await Hive.openBox('settings', bytes: Uint8List(0));
    await box.put('ik.ios.desktopLyrics', false);
    final service = await beginSong(withCard: true);
    expect(service.desktopEnabled, isFalse);
    expect(calls, isNot(contains('startLock')));
    calls.clear();
    await service.refresh();
    expect(calls, containsAllInOrder(['ready', 'stopLock', 'sync']));
    expect(calls.where((method) => method == 'stopLock'), hasLength(1));
    clock.sample(8);
    expect(card.last, ('local:two', '新歌尾句'));
    expect(calls, isNot(contains('startLock')));
    expect(player.pauses, 0);
  });

  Future<void> showControls(WidgetTester tester, {bool compact = false}) async {
    container.dispose();
    clock.sample(2, notify: false);
    player = _Player()..switchTo(_second);
    container = makeContainer(withCard: true);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: compact ? ThemeData.dark() : ThemeData.light(),
          home: MediaQuery(
            data: MediaQueryData(
              textScaler: TextScaler.linear(compact ? 1.8 : 1),
            ),
            child: const Scaffold(
              body: SingleChildScrollView(
                key: PageStorageKey('ik-mobile-settings-scroll-lyrics'),
                child: IosSystemLyricsControls(),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  bool switchedOn(WidgetTester tester, String title) => tester
      .widget<SwitchListTile>(find.widgetWithText(SwitchListTile, title))
      .value;

  testWidgets('关闭灵动岛歌词直接撤出活动，系统卡继续换句', (tester) async {
    await showControls(tester);
    expect(keepLyricsOnLock, isTrue);
    expect(switchedOn(tester, '灵动岛歌词'), isTrue);
    expect(switchedOn(tester, '桌面歌词'), isFalse);
    calls.clear();
    await tester.tap(find.text('灵动岛歌词'));
    await tester.pumpAndSettle();
    expect(calls.first, 'stopLock');
    expect(switchedOn(tester, '灵动岛歌词'), isFalse);
    clock.sample(8);
    await tester.pumpAndSettle();
    expect(card.last, ('local:two', '新歌尾句'));
    expect(calls, isNot(contains('startLock')));
    expect(player.pauses, 0);
    await tester.tap(find.text('灵动岛歌词'));
    await tester.pumpAndSettle();
    expect(switchedOn(tester, '灵动岛歌词'), isTrue);
    expect(calls.where((method) => method == 'startLock'), hasLength(1));
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('两种歌词能同时开启，关岛和重新授权不影响横条，关横条保留岛', (tester) async {
    await showControls(tester);
    expect(calls, isNot(contains('startDesktopLyrics')));
    expect(status['lockActive'], isTrue);
    calls.clear();
    decline = true;
    await tester.tap(find.text('桌面歌词'));
    await tester.pumpAndSettle();
    expect(find.text('桌面歌词启动失败'), findsOneWidget);
    expect(status['lockActive'], isTrue);
    decline = false;
    await tester.tap(find.text('桌面歌词'));
    await tester.pumpAndSettle();
    expect(calls.where((m) => m == 'startDesktopLyrics'), hasLength(2));
    expect(calls, isNot(contains('stopLock')));
    status['pipActive'] = true;
    await incoming('state', Map.of(status));
    await tester.pumpAndSettle();
    expect(calls, isNot(contains('stopLock')));
    expect(status['lockActive'], isTrue);
    expect(switchedOn(tester, '桌面歌词'), isTrue);
    expect(switchedOn(tester, '灵动岛歌词'), isTrue);
    clock.sample(8);
    await tester.pumpAndSettle();
    expect(card.last, ('local:two', '新歌尾句'));
    expect(calls, isNot(contains('startLock')));
    await tester.tap(find.text('灵动岛歌词'));
    await tester.pumpAndSettle();
    expect(calls.where((m) => m == 'stopLock'), hasLength(1));
    expect(status['lockActive'], isFalse);
    expect(status['pipActive'], isTrue);
    decline = true;
    await tester.tap(find.text('灵动岛歌词'));
    await tester.pumpAndSettle();
    expect(find.text('系统未授权'), findsOneWidget);
    expect(calls, isNot(contains('stopPicture')));
    decline = false;
    await tester.tap(find.text('灵动岛歌词'));
    await tester.pumpAndSettle();
    expect(calls, isNot(contains('stopPicture')));
    expect(status['pipActive'], isTrue);
    expect(status['lockActive'], isTrue);
    await tester.tap(find.text('桌面歌词'));
    await tester.pumpAndSettle();
    expect(calls.where((m) => m == 'stopPicture'), hasLength(1));
    expect(status['pipActive'], isFalse);
    expect(status['lockActive'], isTrue);
    expect(switchedOn(tester, '桌面歌词'), isFalse);
    expect(switchedOn(tester, '灵动岛歌词'), isTrue);
    expect(player.pauses, 0);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('桌面横条外观可调，短屏大字下双开即时生效并恢复独立偏好', (tester) async {
    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final box = await Hive.openBox('settings', bytes: Uint8List(0));
    await box.put('ik.ios.desktopLyrics', true);
    await showControls(tester, compact: true);
    expect(find.byType(Slider), findsNothing);
    await tester.tap(find.text('桌面歌词'));
    await tester.pumpAndSettle();
    expect(desktopStyles.single, {'backgroundColor': 0xff291c24, 'scale': 1.0});
    status['pipActive'] = true;
    await incoming('state', Map.of(status));
    await tester.pumpAndSettle();
    calls.clear();
    final slider = find.byType(Slider);
    final size = tester.widget<Slider>(slider);
    expect((size.min, size.value, size.max), (0.8, 1.0, 1.3));
    expect(find.text('大小'), findsOneWidget);
    final black = find.bySemanticsLabel(RegExp('背景色.*#000000'));
    expect(black, findsNothing);
    await tester.tap(find.text('歌词颜色'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await tester.tap(black);
    await tester.pumpAndSettle();
    expect(desktopStyles.last, {'backgroundColor': 0xff000000, 'scale': 1.0});
    await tester.tap(find.byKey(const ValueKey('桌面歌词背景色-default-color')));
    await tester.pumpAndSettle();
    expect(desktopStyles.last, {'backgroundColor': 0xff291c24, 'scale': 1.0});
    await tester.tap(find.text('歌词颜色'));
    await tester.pumpAndSettle();
    expect(black, findsNothing);
    await tester.drag(slider, const Offset(300, 0));
    await tester.pumpAndSettle();
    final expected = {'backgroundColor': 0xff291c24, 'scale': 1.3};
    expect(desktopStyles.last, expected);
    expect(box.get('ik.ios.desktopLyricsStyle'), expected);
    expect(box.get('ik.ios.desktopLyrics'), isTrue);
    expect(calls, everyElement('setDesktopLyricsStyle'));
    expect(switchedOn(tester, '桌面歌词'), isTrue);
    expect(switchedOn(tester, '灵动岛歌词'), isTrue);
    expect(tester.takeException(), isNull);
    await tester.tap(find.text('桌面歌词'));
    await tester.pumpAndSettle();
    expect(slider, findsNothing);
    await tester.pumpWidget(const SizedBox());
    await showControls(tester);
    await tester.tap(find.text('桌面歌词'));
    await tester.pumpAndSettle();
    expect(desktopStyles.last, expected);
    expect(tester.widget<Slider>(slider).value, 1.3);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('桌面横条外观合并连续拖动，失败恢复上次成功值并允许重试', (tester) async {
    final box = await Hive.openBox('settings', bytes: Uint8List(0));
    await box.put('ik.ios.desktopLyricsStyle', {
      'backgroundColor': '旧色值',
      'scale': double.nan,
    });
    await showControls(tester);
    await tester.tap(find.text('桌面歌词'));
    await tester.pumpAndSettle();
    expect(desktopStyles.single, {'backgroundColor': 0xff291c24, 'scale': 1.0});
    status['pipActive'] = true;
    await incoming('state', Map.of(status));
    await tester.pumpAndSettle();
    final slider = find.byType(Slider);
    final change = tester.widget<Slider>(slider).onChanged!;
    desktopStyles.clear();
    pendingStyle = Completer<bool>();
    change(1.1);
    change(1.2);
    change(1.3);
    await tester.pump();
    expect(desktopStyles, hasLength(1));
    pendingStyle!.complete(true);
    pendingStyle = null;
    await tester.pumpAndSettle();
    expect(desktopStyles, hasLength(2));
    expect(desktopStyles.last, {'backgroundColor': 0xff291c24, 'scale': 1.3});
    decline = true;
    change(0.8);
    await tester.pumpAndSettle();
    expect(tester.widget<Slider>(slider).value, 1.3);
    expect(box.get('ik.ios.desktopLyricsStyle')['scale'], 1.3);
    expect(find.text('无法更新桌面歌词外观，请重试'), findsOneWidget);
    decline = false;
    change(0.8);
    await tester.pumpAndSettle();
    expect(tester.widget<Slider>(slider).value, 0.8);
    expect(find.text('无法更新桌面歌词外观，请重试'), findsNothing);
    expect(status['lockActive'], isTrue);
    await tester.pumpWidget(const SizedBox());
  });

  test('双开时下拉和锁屏保留活动，系统收起横条后仍继续换句', () async {
    final settings = await Hive.openBox('settings', bytes: Uint8List(0));
    await settings.put('ik.ios.desktopLyrics', true);
    final service = await beginSong(withCard: true);
    await service.action('startDesktopLyrics');
    status['pipActive'] = true;
    await incoming('state', Map.of(status));
    await Future<void>.delayed(Duration.zero);
    expect(keepLyricsOnLock, isTrue);
    expect(settings.get('ik.ios.desktopLyrics'), isTrue);
    expect(calls, isNot(contains('stopLock')));
    calls.clear();
    final binding = TestWidgetsFlutterBinding.ensureInitialized();
    try {
      for (final state in [
        AppLifecycleState.inactive,
        AppLifecycleState.paused,
      ]) {
        binding.handleAppLifecycleStateChanged(state);
        await incoming('refresh', {});
        expect(service.lockActive, isTrue);
        expect(service.pipActive, isTrue);
      }
    } finally {
      binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    }
    status.addAll({
      'pipPrepared': false,
      'desktopLyrics': false,
      'pipActive': false,
    });
    await incoming('state', Map.of(status));
    clock.sample(8);
    await service.refresh();
    expect(card.last, ('local:two', '新歌尾句'));
    expect(service.lockActive, isTrue);
    expect(service.pipActive, isFalse);
    expect(settings.get('ik.ios.desktopLyrics'), isTrue);
    expect(calls.where((m) => m != 'ready' && m != 'sync'), isEmpty);
  });

  testWidgets('前台横条给底部操作留出空间，弹出与关闭恢复高度', (tester) async {
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    tester.view.devicePixelRatio = 1;
    await showControls(tester);
    var taps = 0;
    for (final size in [const Size(393, 852), const Size(320, 568)]) {
      tester.view.physicalSize = size;
      final safe = EdgeInsets.only(bottom: size.width == 393 ? 34 : 0);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            home: MediaQuery(
              data: MediaQueryData(
                size: size,
                padding: safe,
                viewPadding: safe,
              ),
              child: IosDesktopLyricsInset(
                child: Scaffold(
                  body: Align(
                    alignment: Alignment.bottomCenter,
                    child: TextButton(
                      onPressed: () => taps++,
                      child: const Text('更多'),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      final button = find.byType(TextButton);
      for (final height in [33.0, 43.0]) {
        await incoming('state', {
          ...status,
          'pipPrepared': true,
          'desktopLyrics': true,
          'pipPhase': 'inline',
          'inlineHeight': height,
        });
        await tester.pumpAndSettle();
        final rect = tester.getRect(button);
        expect(
          rect.bottom,
          lessThanOrEqualTo(size.height - safe.bottom - height - 8),
        );
        final before = taps;
        await tester.tap(button);
        expect(taps, before + 1);
      }
      await incoming('state', {
        ...status,
        'pipPrepared': true,
        'desktopLyrics': true,
        'pipActive': true,
        'inlineHeight': 0.0,
      });
      await tester.pumpAndSettle();
      expect(tester.getRect(button).bottom, size.height);
      await incoming('state', {
        ...status,
        'pipPrepared': true,
        'desktopLyrics': true,
        'pipActive': false,
        'pipPhase': 'inline',
        'inlineHeight': 0.0,
      });
      await tester.pumpAndSettle();
      expect(tester.getRect(button).bottom, size.height);
      await incoming('state', Map.of(status));
      await tester.pumpAndSettle();
      expect(tester.getRect(button).bottom, size.height);
    }
    await tester.pumpWidget(const SizedBox());
  });

  test('桌面歌词保留旧版主动弹出通道', () async {
    final service = await beginSong(withCard: true);
    await service.action('startDesktopLyrics');
    status['pipPhase'] = 'inline';
    await incoming('state', Map.of(status));
    calls.clear();
    await service.action('presentDesktopLyrics');
    expect(calls.where((m) => m == 'presentDesktopLyrics'), hasLength(1));
    expect(calls, isNot(contains('stopLock')));
    expect(player.pauses, 0);
  });

  testWidgets('桌面歌词只用一个开关，收回预览时仍可关闭和重开', (tester) async {
    await showControls(tester, compact: true);
    calls.clear();
    await tester.tap(find.text('桌面歌词'));
    await tester.pumpAndSettle();
    status['pipPhase'] = 'inline';
    await incoming('state', Map.of(status));
    await tester.pump(const Duration(seconds: 9));
    expect(switchedOn(tester, '桌面歌词'), isTrue);
    expect(find.text('正在开启'), findsNothing);
    expect(calls, isNot(contains('presentDesktopLyrics')));
    final present = find.text('立即弹出');
    expect(present, findsNothing);
    await incoming('state', {
      ...status,
      'pipPhase': 'active',
      'pipActive': true,
    });
    await tester.pumpAndSettle();
    expect(present, findsNothing);
    await incoming('state', {...status, 'pipPhase': 'restoring'});
    await tester.pumpAndSettle();
    expect(switchedOn(tester, '桌面歌词'), isTrue);
    expect(find.text('正在关闭'), findsNothing);
    expect(find.text('正在开启'), findsNothing);
    expect(switchedOn(tester, '灵动岛歌词'), isTrue);
    await incoming('state', {
      ...status,
      'pipPhase': 'inline',
      'inlineHeight': 0.0,
    });
    await tester.pumpAndSettle();
    expect(switchedOn(tester, '桌面歌词'), isTrue);
    await incoming('state', {
      ...status,
      'pipPhase': 'active',
      'pipActive': true,
    });
    await tester.pumpAndSettle();
    expect(switchedOn(tester, '桌面歌词'), isTrue);
    expect(calls.where((m) => m == 'startDesktopLyrics'), hasLength(1));
    expect(calls, isNot(contains('stopPicture')));
    await tester.tap(find.text('桌面歌词'));
    await tester.pumpAndSettle();
    expect(switchedOn(tester, '桌面歌词'), isFalse);
    await tester.tap(find.text('桌面歌词'));
    await tester.pumpAndSettle();
    expect(switchedOn(tester, '桌面歌词'), isTrue);
    expect(present, findsNothing);
    expect(calls, isNot(contains('presentDesktopLyrics')));
    expect(calls, isNot(contains('stopLock')));
    expect(player.pauses, 0);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('桌面歌词准备中取消、系统异步失败、关闭均可重试', (tester) async {
    await showControls(tester);
    calls.clear();
    await tester.tap(find.text('桌面歌词'));
    await tester.pumpAndSettle();
    expect(find.text('正在开启'), findsOneWidget);
    await tester.tap(find.text('桌面歌词'));
    await tester.pumpAndSettle();
    expect(status['pipPrepared'], isFalse);
    await tester.tap(find.text('桌面歌词'));
    await tester.pumpAndSettle();
    status['pipPrepared'] = false;
    status['desktopLyrics'] = false;
    await incoming('state', {...status, 'message': '桌面歌词启动超时'});
    await tester.pumpAndSettle();
    expect(find.text('桌面歌词启动超时'), findsOneWidget);
    expect(calls, isNot(contains('stopLock')));
    await tester.tap(find.text('桌面歌词'));
    await tester.pumpAndSettle();
    status['pipActive'] = true;
    await incoming('state', Map.of(status));
    await tester.pumpAndSettle();
    await tester.tap(find.text('桌面歌词'));
    await tester.pumpAndSettle();
    expect(status['pipActive'], isFalse);
    expect(status['lockActive'], isTrue);
    expect(calls, isNot(contains('stopLock')));
    expect(calls.where((m) => m == 'stopPicture'), hasLength(2));
    expect(player.pauses, 0);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('桌面歌词未选歌或设备不支持时提示原因并禁用', (tester) async {
    await showControls(tester);
    player.clear();
    await tester.pumpAndSettle();
    final button = find.widgetWithText(SwitchListTile, '桌面歌词');
    expect(tester.widget<SwitchListTile>(button).onChanged, isNull);
    expect(find.text('请先选择歌曲'), findsOneWidget);
    status['pipSupported'] = false;
    await incoming('state', Map.of(status));
    await tester.pumpAndSettle();
    expect(tester.widget<SwitchListTile>(button).onChanged, isNull);
    expect(find.text('此设备不支持桌面歌词'), findsOneWidget);
    expect(calls, isNot(contains('startDesktopLyrics')));
    await tester.pumpWidget(const SizedBox());
  });

  test('兼容旧组件锁定时只保留系统播放卡，解锁回前台恢复原先暂停的灵动岛', () async {
    final service = await beginSong(withCard: true);
    calls.clear();
    status.addAll({
      'lockActive': false,
      'waitingForUnlock': true,
      'resumeAfterUnlock': true,
    });
    await incoming('state', Map.of(status));
    expect(service.desktopEnabled, isTrue);
    clock.sample(8);
    await Future<void>.delayed(Duration.zero);
    expect(card.last, ('local:two', '新歌尾句'));
    expect(calls, isNot(contains('startLock')));
    await player.pause();
    clock.sample(8, status: IkPlaybackClockStatus.paused);
    final binding = TestWidgetsFlutterBinding.ensureInitialized();
    binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    try {
      status['waitingForUnlock'] = false;
      await incoming('refresh', {});
      expect(calls, isNot(contains('startLock')));
      expect(service.desktopEnabled, isTrue);
    } finally {
      binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    }
    await Future.wait([service.refresh(), service.refresh()]);
    expect(calls.where((method) => method == 'startLock'), hasLength(1));
    expect(service.lockActive, isTrue);
    expect(player.toggles, 0);
    expect(player.pauses, 1);
  });

  test('解锁后手动关闭桌面歌词优先于锁屏前的恢复标记', () async {
    final service = await beginSong(withCard: true);
    status.addAll({'lockActive': false, 'resumeAfterUnlock': true});
    await incoming('state', Map.of(status));
    calls.clear();
    await service.setDesktopEnabled(false);
    await service.refresh();
    expect(service.desktopEnabled, isFalse);
    expect(calls, isNot(contains('startLock')));
  });

  test('实时活动禁用时自动显示播放卡歌词，前奏和切歌恢复歌曲信息', () async {
    status['lockAllowed'] = false;
    await beginSong(withCard: true);
    expect(card.last, ('local:two', '新歌首句'));
    clock.sample(0);
    expect(card.last, ('local:two', null));
    clock.sample(7);
    expect(card.last, ('local:two', '新歌尾句'));
    player.switchTo(_song);
    oldLyrics.complete(null);
    await container.read(lyricsProvider.future);
    expect(card.last, ('local:one', null));
    expect(calls, isNot(contains('startLock')));
  });

  test('活动意外结束，重复恢复只重建一次并同步最新歌词', () async {
    final service = await beginSong(withCard: true);
    status['lockActive'] = false;
    await incoming('state', {...status, 'dismissed': false});
    expect(service.desktopEnabled, isTrue);
    calls.clear();
    clock.sample(8, notify: false);
    await Future.wait([service.refresh(), service.refresh()]);
    expect(calls.where((method) => method == 'ready'), hasLength(1));
    expect(calls.where((method) => method == 'startLock'), hasLength(1));
    expect(service.lockActive, isTrue);
    expect(card.last, ('local:two', '新歌尾句'));
    expect(packets.last['position'], 8.0);
    expect(packets.last['lines'], hasLength(2));
  });

  test('在系统移除活动后重开应用仍保持关闭，播放卡继续换句', () async {
    await Hive.openBox('settings', bytes: Uint8List(0));
    final service = await beginSong(withCard: true);
    status['lockActive'] = false;
    await incoming('state', {...status, 'dismissed': true});
    await service.refresh();
    clock.sample(8);
    expect(card.last, ('local:two', '新歌尾句'));
    expect(calls.where((method) => method == 'startLock'), hasLength(1));
    expect(service.lockActive, isFalse);
    container.dispose();
    player = _Player()..switchTo(_second);
    container = makeContainer(withCard: true);
    final restored = container.read(iosSystemLyricsProvider);
    await restored.refresh();
    expect(restored.desktopEnabled, isFalse);
    expect(calls.where((method) => method == 'startLock'), hasLength(1));
  });

  test('移除活动后在空队列重新开启，旧关闭通知不覆盖新选择', () async {
    await Hive.openBox('settings', bytes: Uint8List(0));
    final service = await beginSong(withCard: true);
    status['lockActive'] = false;
    status['dismissed'] = true;
    await incoming('state', Map.of(status));
    expect(service.desktopEnabled, isFalse);
    player.clear();
    await service.setDesktopEnabled(true);
    await service.refresh();
    expect(service.desktopEnabled, isTrue);
    player.switchTo(_second);
    await container.read(lyricsProvider.future);
    await Future<void>.delayed(Duration.zero);
    expect(service.lockActive, isTrue);
    expect(calls.where((method) => method == 'startLock'), hasLength(2));
  });

  test('暂停启动时按保存进度选句，恢复媒体后使用真实位置和手动偏移', () async {
    container.dispose();
    player = _Player()..restore(_second, const Duration(seconds: 2));
    container = makeContainer(withCard: true);
    final service = container.read(iosSystemLyricsProvider);
    await service.refresh();
    expect(lyricsLoads, 1);
    await container.read(lyricsProvider.future);
    expect(card.last, ('local:two', '新歌首句'));
    expect(packets.last['position'], 2.0);
    player.restore(_second, const Duration(seconds: 8));
    await Future<void>.delayed(Duration.zero);
    expect(card.last, ('local:two', '新歌尾句'));
    expect(packets.last['position'], 8.0);
    expect(packets.last['speed'], 0.0);
    clock.sample(5, status: IkPlaybackClockStatus.paused);
    expect(card.last, ('local:two', '新歌首句'));
    await container
        .read(lyricsOffsetProvider.notifier)
        .setOffset(const Duration(seconds: 2));
    expect(card.last, ('local:two', '新歌尾句'));
    expect(packets.last['speed'], 0.0);
    expect(calls, isNot(contains('startLock')));
  });

  test('无时间戳时播放卡和灵动岛都显示播放栏首句', () async {
    container.dispose();
    player = _Player()..switchTo(_song);
    clock.sample(8, song: _song, notify: false);
    container = makeContainer(withCard: true);
    final service = container.read(iosSystemLyricsProvider);
    oldLyrics.complete(
      const LyricsDocument(
        lines: [
          LyricsLine(timestamp: Duration.zero, text: '第一行'),
          LyricsLine(timestamp: Duration.zero, text: '第二行'),
        ],
      ),
    );
    await container.read(lyricsProvider.future);
    await service.refresh();
    expect(card.last, ('local:one', '第一行'));
    expect(packets.last['lines'], [
      {'time': 0.0, 'text': '第一行', 'translation': ''},
    ]);
  });

  test('主屏元数据无需启动歌词解析，兼容接收旧预览窗口状态', () async {
    final service = container.read(iosSystemLyricsProvider);
    await service.refresh();
    expect(packets.last['title'], '第一首');
    expect(lyricsLoads, 0);
    await incoming('state', {...status, 'pipPrepared': true});
    expect(service.pipPrepared, isTrue);
    expect(service.pipActive, isFalse);
    await incoming('state', {
      ...status,
      'pipPrepared': true,
      'pipActive': true,
    });
    expect(service.pipActive, isTrue);
    await incoming('state', Map.of(status));
    expect(service.pipPrepared, isFalse);
    expect(player.pauses, 0);
  });

  test('换歌丢弃迟到的旧时间轴，完整发送新歌词、翻译与真实开始时间', () async {
    final service = container.read(iosSystemLyricsProvider);
    await service.refresh();
    await service.action('startLock');
    player.switchTo(_second);
    await container.read(lyricsProvider.future);
    await Future<void>.delayed(Duration.zero);
    oldLyrics.complete(
      const LyricsDocument(
        format: LyricsFormat.lrc,
        lines: [LyricsLine(timestamp: Duration.zero, text: '迟到的旧歌')],
      ),
    );
    await Future<void>.delayed(Duration.zero);
    final data = packets.where((m) => m['title'] == '第二首').toList();
    expect(data, isNotEmpty);
    expect(data.toString(), isNot(contains('迟到的旧歌')));
    final rows = data
        .map((m) => m['lines'])
        .whereType<List>()
        .lastWhere((a) => a.isNotEmpty);
    expect(rows, [
      {
        'time': 0.125,
        'text': '新歌首句',
        'translation': '翻译',
        'words': [
          {'word': '新歌', 'start': 0.15, 'duration': 0.375},
        ],
      },
      {'time': 6.0, 'text': '新歌尾句', 'translation': ''},
    ]);
    expect(
      await incoming('command', {
        'action': 'pause',
        'key': lyricsOffsetSongKey(_song),
      }),
      false,
    );
    expect(
      await incoming('command', {
        'action': 'pause',
        'key': lyricsOffsetSongKey(_second),
      }),
      true,
    );
    expect(player.pauses, 1);
    await service.action('stopLock');
    expect(service.lockActive, false);
  });

  test('来自旧预览窗口的状态仍能同步原字号与颜色', () async {
    final box = await Hive.openBox('settings', bytes: Uint8List(0));
    final preferences = IkPlayerLyricsPreferences(box);
    try {
      await preferences.save(
        const IkPlayerLyricsStyle(
          fontSize: 31,
          currentLineColor: Color(0xffc84539),
          otherLineColor: Color(0xffaabbcc),
          backgroundColor: Color(0xff123456),
          shadowOpacity: .5,
        ),
      );
      final service = container.read(iosSystemLyricsProvider);
      await service.refresh();
      expect(packets.any((m) => m.containsKey('style')), isFalse);
      status['pipPrepared'] = true;
      await service.refresh();
      final style =
          packets.lastWhere((m) => m.containsKey('style'))['style'] as Map;
      expect(style, containsPair('fontSize', 31.0));
      expect(style, containsPair('currentLineColor', 0xffc84539));
      expect(style, containsPair('otherLineColor', 0xffaabbcc));
      expect(style, containsPair('backgroundColor', 0xff123456));
      expect(style, containsPair('shadowOpacity', .5));
      await preferences.reset();
      await Future<void>.delayed(Duration.zero);
      final restored =
          packets.lastWhere((m) => m.containsKey('style'))['style'] as Map;
      expect(restored.containsKey('fontSize'), isFalse);
      expect(restored.containsKey('currentLineColor'), isFalse);
      status['pipPrepared'] = false;
      await incoming('state', Map.of(status));
    } finally {
      preferences.dispose();
      await box.close();
    }
  });

  testWidgets('小屏大字可直接切换到系统锁屏播放器，保存失败仍可重试', (tester) async {
    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    var system = true;
    var stored = true;
    var refused = true;
    final mix = IosPlaybackMix(
      readPreference: () => stored,
      save: (value) async {
        if (refused) throw StateError('未保存');
        stored = value;
      },
      configure: (value) async => system = value,
      readSystem: () async => system,
    );
    await mix.restore();
    container.dispose();
    clock.sample(2, notify: false);
    player = _Player()..switchTo(_second);
    container = makeContainer(withCard: true, mix: mix);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(
          home: MediaQuery(
            data: MediaQueryData(textScaler: TextScaler.linear(1.8)),
            child: Scaffold(
              body: SingleChildScrollView(child: IosSystemLyricsControls()),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final control = find.text('使用系统锁屏播放器（关闭同时播放）');
    expect(control.hitTestable(), findsOneWidget);
    expect(find.byType(SwitchListTile), findsNWidgets(2));
    await tester.tap(control);
    await tester.pumpAndSettle();
    expect(find.textContaining('未能保存'), findsOneWidget);
    expect((system, stored), (true, true));
    refused = false;
    await tester.tap(control);
    await tester.pumpAndSettle();
    expect((system, stored), (false, false));
    expect(control, findsNothing);
    expect(find.textContaining('未能保存'), findsNothing);
    expect(packets.last['showTransport'], isFalse);
    expect(packets.last['cardLyrics'], isTrue);
    expect(status['lockActive'], isTrue);
    expect(player.pauses, 0);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('灵动岛歌词开启失败保留可重试操作并显示系统原因', (tester) async {
    decline = true;
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(
          home: Scaffold(body: IosSystemLyricsControls()),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('画中画歌词'), findsNothing);
    expect(find.text('锁屏歌词'), findsNothing);
    expect(find.byType(SwitchListTile), findsNWidgets(2));
    expect(keepLyricsOnLock, isFalse);
    await tester.tap(find.text('灵动岛歌词'));
    await tester.pumpAndSettle();
    expect(find.text('系统未授权'), findsOneWidget);
    expect(container.read(iosSystemLyricsProvider).lockActive, false);
    decline = false;
    await tester.tap(find.text('灵动岛歌词'));
    await tester.pumpAndSettle();
    expect(switchedOn(tester, '灵动岛歌词'), isTrue);
    expect(calls.where((m) => m == 'startLock'), hasLength(2));
    expect(calls, isNot(contains('startPicture')));
    expect(calls, isNot(contains('stopPicture')));
    await tester.pumpWidget(const SizedBox());
  });
}
