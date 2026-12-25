import 'dart:async';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:just_audio/just_audio.dart' show ProcessingState;
import 'package:mconnect/core/platform/platform_utils.dart';
import 'package:mconnect/features/local_music/data/local_music_repository.dart';
import 'package:mconnect/features/player/data/playback_keep_alive_service.dart';
import 'package:mconnect/features/player/data/playback_notification_service.dart';
import 'package:mconnect/features/player/data/player_playback_memory_store.dart';
import 'package:mconnect/features/player/presentation/providers/player_provider.dart';
import 'package:mconnect/l10n/ik_source_recovery_strings.dart';
import 'package:mconnect/models/audio_quality.dart';
import 'package:mconnect/models/platform_type.dart';
import 'package:mconnect/models/playlist.dart';
import 'package:mconnect/models/song.dart';
import 'package:mconnect/platform/base/music_platform.dart';
import 'package:mconnect/video_app/built_in/catalog_coordinator.dart';
import 'package:mconnect/video_app/built_in/catalog_player.dart';
import 'package:mconnect/video_app/ios/ios_local_music_picker.dart';
import 'package:mconnect/video_app/lx_source/lx_source.dart';
import 'package:mconnect/video_app/multi_source/multi_source_player.dart';
import 'package:mconnect/video_app/multi_source/source_collection.dart';
import 'package:mconnect/video_app/multi_source/source_coordinator.dart';
import 'package:path/path.dart' as p;

// 正式接线门：检查等待、取消和持久化契约；真实解码与系统文件授权另做真机验收。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  // 正式验收放在 ios/acceptance，分析器不把此目录识别为 test/。
  // 这里只调用专供测试的覆盖入口，并在每项用例后恢复。
  // ignore: invalid_use_of_visible_for_testing_member
  setUp(() => PlatformUtils.setDebugOverride(AppPlatform.ios));
  // ignore: invalid_use_of_visible_for_testing_member
  tearDown(() => PlatformUtils.setDebugOverride(null));

  const first = Song(
    id: '/music/first.mp3',
    platform: PlatformType.local,
    name: '第一首',
    artists: [],
    duration: Duration(minutes: 3),
  );
  const second = Song(
    id: '/music/second.mp3',
    platform: PlatformType.local,
    name: '第二首',
    artists: [],
    duration: Duration(minutes: 4),
  );

  const online = Song(
    id: 'online',
    platform: PlatformType.qq,
    name: '在线歌曲',
    artists: [],
    duration: Duration(seconds: 276),
  );
  const early = Duration(seconds: 60);
  _PlaybackHarness prepareOnline({
    bool autoSwitch = true,
    Duration quickResolveTimeout = const Duration(seconds: 3),
    MultiSourceResolve? resolve,
    void Function(SourcePlaybackView)? onProgress,
  }) {
    final harness = _PlaybackHarness(
      online: true,
      quickResolveTimeout: quickResolveTimeout,
      resolve: resolve,
      onProgress: onProgress,
    );
    addTearDown(harness.close);
    harness.settings.value = SourceCollection(
      autoSwitch: autoSwitch,
      sourceFirst: true,
      entries: [
        for (final id in ['first', 'backup'])
          SourceEntry(
            id,
            LxSourceConfig(
              name: id,
              enabled: true,
              origin: Uri.parse('https://example.invalid/$id'),
              version: '1',
              script: '',
              sha256: '',
              sources: const {
                'tx': ['128k'],
              },
            ),
          ),
      ],
    );
    return harness;
  }

  Future<_PlaybackHarness> startOnline({
    bool autoSwitch = true,
    bool recovery = true,
  }) async {
    final harness = prepareOnline(autoSwitch: autoSwitch);
    harness.player.enableAutomaticSourcePlayback();
    if (recovery) harness.player.enableIncompleteMediaRecovery();
    final request = harness.player.playPlaylist([online, second]);
    harness.catalog.pending.single.complete();
    await request;
    expect(harness.state.error, isNull);
    expect(harness.audio.urls.single, endsWith('/first'));
    return harness;
  }

  for (final platform in [AppPlatform.android, AppPlatform.ios]) {
    test('自动换源预算到期继续尝试后续候选直到成功 ${platform.name}', () async {
      // ignore: invalid_use_of_visible_for_testing_member
      PlatformUtils.setDebugOverride(platform);
      final attempted = <String>[];
      final notices = <SourcePlaybackView>[];
      var firstCancelled = false;
      final harness = prepareOnline(
        onProgress: notices.add,
        resolve: (_, candidate, token) {
          attempted.add(candidate.id);
          if (candidate.id == 'first') {
            token.whenCancel.then((_) => firstCancelled = true);
            return Completer<ResolvedSource>().future;
          }
          return Future.value(
            ResolvedSource(
              candidate,
              Uri.parse('https://example.invalid/${candidate.id}'),
            ),
          );
        },
      );
      harness.player.enableAutomaticSourcePlayback(
        searchTimeout: const Duration(seconds: 2),
        hedgeDelay: const Duration(seconds: 3),
      );
      final errors = <String>[];
      addTearDown(
        harness.player.addListener((state) {
          if (state.error != null) errors.add(state.error!);
        }, fireImmediately: false),
      );
      final request = harness.player.playSong(online);
      harness.catalog.pending.single.complete();
      await request.timeout(const Duration(seconds: 10));
      await Future<void>.delayed(Duration.zero);
      expect(attempted, ['first', 'backup']);
      expect(firstCancelled, isTrue);
      expect(harness.audio.urls.single, endsWith('/backup'));
      expect(harness.state.isPlaying, isTrue);
      expect(harness.state.error, isNull);
      expect(errors, isEmpty);
      expect(
        notices.any(
          (notice) => notice.message == IkSourceRecoveryStrings.searchTimedOut,
        ),
        isFalse,
      );
    });

    test('自动换源逐轮预算耗尽后遍历全部候选才提示失败 ${platform.name}', () async {
      // ignore: invalid_use_of_visible_for_testing_member
      PlatformUtils.setDebugOverride(platform);
      final attempted = <String>[];
      final countsAtFailure = <int>[];
      final harness = prepareOnline(
        resolve: (_, candidate, _) {
          attempted.add(candidate.id);
          if (candidate.id != 'official') {
            return Completer<ResolvedSource>().future;
          }
          throw const SourceFailure('unavailable', '无可用音频');
        },
      );
      harness.player.enableAutomaticSourcePlayback(
        searchTimeout: const Duration(milliseconds: 40),
      );
      addTearDown(
        harness.player.addListener((state) {
          if (state.error != null) countsAtFailure.add(attempted.length);
        }, fireImmediately: false),
      );
      final request = harness.player.playSong(online);
      harness.catalog.pending.single.complete();
      await request.timeout(const Duration(seconds: 3));
      expect(attempted, ['first', 'backup', 'official']);
      expect(countsAtFailure, [3]);
      expect(harness.state.isPlaying, isFalse);
      expect(harness.state.error, IkSourceRecoveryStrings.songUnavailable);
    });

    test('自动换源保留每个候选的独立超时 ${platform.name}', () async {
      // ignore: invalid_use_of_visible_for_testing_member
      PlatformUtils.setDebugOverride(platform);
      final attempted = <String>[];
      final harness = prepareOnline(
        quickResolveTimeout: const Duration(milliseconds: 20),
        resolve: (_, candidate, _) {
          attempted.add(candidate.id);
          return Completer<ResolvedSource>().future;
        },
      );
      harness.player.enableAutomaticSourcePlayback(
        searchTimeout: const Duration(seconds: 1),
      );
      final request = harness.player.playSong(online);
      harness.catalog.pending.single.complete();
      await request.timeout(const Duration(seconds: 3));
      expect(attempted, ['first', 'backup', 'official']);
      expect(harness.state.error, IkSourceRecoveryStrings.songUnavailable);
    });
  }

  test('切到新歌单缓冲时进入后台，重启恢复新歌单和当前歌曲', () async {
    final store = _PlaybackMemoryStore();
    final resolving = Completer<void>();
    final harness = _PlaybackHarness(
      online: true,
      playbackMemoryStore: store,
      resolve: (_, _, _) {
        resolving.complete();
        return Completer<ResolvedSource>().future;
      },
    );
    addTearDown(harness.close);
    harness.player.enableAutomaticSourcePlayback();
    final initial = harness.player.playPlaylist(const [first]);
    harness.catalog.pending.single.complete();
    await initial;
    expect(harness.state.currentSong, first);
    expect(harness.state.isPlaying, isTrue);

    const queue = PlaylistQueue([second, online], '晚间歌单');
    final pending = harness.player.playPlaylist(queue, startIndex: 1);
    harness.catalog.pending.last.complete();
    await resolving.future.timeout(const Duration(seconds: 3));
    expect(harness.state.currentSong, online);
    expect(harness.state.isTransitioning, isTrue);
    await harness.player.flushPlaybackMemory();
    harness.player.cancelSourceAttempts();
    await pending.timeout(const Duration(seconds: 3));

    final restored = _PlaybackHarness(online: true, playbackMemoryStore: store);
    addTearDown(restored.close);
    await Future<void>.delayed(Duration.zero);
    expect(restored.state.currentSong, online);
    expect(restored.state.currentIndex, 1);
    expect(restored.state.playlist, queue);
    expect((restored.state.playlist as PlaylistQueue).name, queue.name);
  });

  test('自动换源等待中取消后不跨预算继续请求候选', () async {
    final started = Completer<void>();
    final attempted = <String>[];
    var cancelled = false;
    final harness = prepareOnline(
      resolve: (_, candidate, token) {
        attempted.add(candidate.id);
        token.whenCancel.then((_) => cancelled = true);
        started.complete();
        return Completer<ResolvedSource>().future;
      },
    );
    harness.player.enableAutomaticSourcePlayback(
      searchTimeout: const Duration(milliseconds: 40),
    );
    final request = harness.player.playSong(online);
    harness.catalog.pending.single.complete();
    await started.future;
    await harness.player.pause();
    await request.timeout(const Duration(seconds: 3));
    await Future<void>.delayed(const Duration(milliseconds: 60));
    expect(attempted, ['first']);
    expect(cancelled, isTrue);
    expect(harness.state.isPlaying, isFalse);
    expect(harness.state.error, isNull);
  });

  for (final budget in [Duration.zero, const Duration(milliseconds: -1)]) {
    test('自动换源非正预算不进入无限续轮 ${budget.inMilliseconds}', () async {
      final attempted = <String>[];
      final harness = prepareOnline(
        resolve: (_, candidate, _) async {
          attempted.add(candidate.id);
          throw const SourceFailure('unavailable', '无可用音频');
        },
      );
      harness.player.enableAutomaticSourcePlayback(searchTimeout: budget);
      final request = harness.player.playSong(online);
      harness.catalog.pending.single.complete();
      await request.timeout(const Duration(seconds: 3));
      expect(attempted, isEmpty);
      expect(harness.state.error, IkSourceRecoveryStrings.searchTimedOut);
    });
  }

  test('自动换源致命错误结束后不请求后续候选', () async {
    final attempted = <String>[];
    final harness = prepareOnline(
      resolve: (_, candidate, _) async {
        attempted.add(candidate.id);
        throw const SourceFailure('fatal', '请求已终止', fatal: true);
      },
    );
    harness.player.enableAutomaticSourcePlayback(
      searchTimeout: const Duration(milliseconds: 40),
    );
    final request = harness.player.playSong(online);
    harness.catalog.pending.single.complete();
    await request.timeout(const Duration(seconds: 3));
    expect(attempted, ['first']);
    expect(harness.state.error, IkSourceRecoveryStrings.songUnavailable);
  });

  test('在线音源在 60/276 秒提前结束时切换同曲候选并续播', () async {
    final harness = await startOnline();
    harness.audio.completeAt(early);
    await Future<void>.delayed(Duration.zero);
    expect(harness.audio.urls, hasLength(2));
    expect(harness.audio.urls.last, endsWith('/backup'));
    expect(harness.audio.position, early);
    expect(harness.state.currentSong, online);
    expect(harness.state.currentIndex, 0);
    expect(harness.state.isPlaying, isTrue);
    expect(harness.state.error, isNull);
  });

  test('在线音源旧入口沿用原完成事件处理', () async {
    final harness = await startOnline(recovery: false);
    harness.audio.completeAt(early);
    await Future<void>.delayed(Duration.zero);
    expect(harness.audio.urls, hasLength(1));
    expect(harness.state.currentSong, online);
    expect(harness.state.error, isNull);
  });

  for (final autoSwitch in [false, true]) {
    test('在线音源自动切换${autoSwitch ? '开启' : '关闭'}，按设置尝试候选，耗尽后停止并提示', () async {
      final harness = await startOnline(autoSwitch: autoSwitch);
      final sources = ['first', if (autoSwitch) 'backup', 'official'];
      for (final id in sources) {
        expect(harness.audio.urls.last, endsWith('/$id'));
        harness.audio.completeAt(early);
        await Future<void>.delayed(Duration.zero);
      }
      expect(harness.audio.urls, hasLength(sources.length));
      expect(harness.state.currentSong, online);
      expect(harness.state.isPlaying, isFalse);
      expect(harness.state.error, IkSourceRecoveryStrings.songUnavailable);
      expect(harness.catalog.pending, hasLength(1));
    });
  }

  test('在线音源暂停时收到提前结束，用户继续后才换源', () async {
    final harness = await startOnline();
    await harness.player.pause();
    harness.audio.completeAt(early);
    await Future<void>.delayed(Duration.zero);
    expect(harness.audio.urls, hasLength(1));
    expect(harness.state.isPlaying, isFalse);
    await harness.player.togglePlay();
    await Future<void>.delayed(Duration.zero);
    expect(harness.audio.urls.last, endsWith('/backup'));
    expect(harness.state.isPlaying, isTrue);
  });

  test('在线音源正常曲尾按原队列切歌', () async {
    final harness = await startOnline();
    harness.audio.completeAt(const Duration(seconds: 274));
    expect(harness.catalog.pending, hasLength(2));
    harness.catalog.pending.last.complete();
    await Future<void>.delayed(Duration.zero);
    expect(harness.audio.urls, hasLength(2));
    expect(harness.state.currentSong, second);
    expect(harness.state.currentIndex, 1);
  });

  test('在线音源定位中的迟到完成事件遇到就绪读数应作废', () async {
    final harness = await startOnline();
    final seek = harness.audio.nextSeek = Completer<void>();
    const target = Duration(seconds: 194);
    final pending = harness.player.seek(target);
    harness.audio.completeAt(early);
    harness.audio.position = target;
    harness.audio._emit(ProcessingState.ready);
    seek.complete();
    await pending;
    await Future<void>.delayed(Duration.zero);
    expect(harness.audio.urls, hasLength(1));
    expect(harness.audio.position, target);
    expect(harness.state.isPlaying, isTrue);
    expect(harness.catalog.pending, hasLength(1));
  });

  test('在线音源定位已返回，随后的提前结束保留原续播位置', () async {
    final harness = await startOnline();
    const target = Duration(milliseconds: 194424);
    await harness.player.seek(target);
    harness.audio.completeAt(early);
    await Future<void>.delayed(Duration.zero);
    expect(harness.audio.urls.last, endsWith('/backup'));
    expect(harness.audio.position, target);
    expect(harness.state.position, target);
  });

  test('在线音源连续回拖，上一代定位完成事件不能误判新位置', () async {
    final harness = await startOnline();
    final seek = harness.audio.nextSeek = Completer<void>();
    final firstSeek = harness.player.seek(const Duration(seconds: 188));
    harness.audio.completeAt(early);
    const latest = Duration(seconds: 28);
    await harness.player.seek(latest);
    seek.complete();
    await firstSeek;
    await Future<void>.delayed(Duration.zero);
    expect(harness.audio.urls, hasLength(1));
    expect(harness.audio.position, latest);
    expect(harness.state.currentSong, online);
  });

  test('在线音源定位至曲尾却提前结束时以实际落点判定，换源后恢复目标', () async {
    final harness = await startOnline();
    final seek = harness.audio.nextSeek = Completer<void>();
    const target = Duration(seconds: 275);
    final pending = harness.player.seek(target);
    harness.audio.completeAt(early);
    seek.complete();
    await pending;
    await Future<void>.delayed(Duration.zero);
    expect(harness.audio.urls.last, endsWith('/backup'));
    expect(harness.audio.position, target);
    expect(harness.state.currentIndex, 0);
    expect(harness.catalog.pending, hasLength(1));
  });

  test('在线音源定位期间手动切歌，旧完成和定位回执无法触发换源', () async {
    final harness = await startOnline();
    final seek = harness.audio.nextSeek = Completer<void>();
    final pending = harness.player.seek(const Duration(seconds: 155));
    harness.audio.completeAt(early);
    final switchSong = harness.player.nextQueueEntry();
    harness.catalog.pending.last.complete();
    await switchSong;
    seek.complete();
    await pending;
    await Future<void>.delayed(Duration.zero);
    expect(harness.audio.urls, hasLength(2));
    expect(harness.state.currentSong, second);
    expect(harness.state.currentIndex, 1);
  });

  test('目录准备完成前不创建音频后端，完成后起播并更新通知', () async {
    final harness = _PlaybackHarness();
    addTearDown(harness.close);
    final playing = harness.player.playSong(first);
    expect(harness.catalog.pending, hasLength(1));
    expect(harness.created, 0);
    expect(harness.audio.urls, isEmpty);

    harness.catalog.pending.single.complete();
    await playing;
    expect(harness.created, 1);
    expect(harness.audio.urls, [Uri.file(first.id).toString()]);
    expect(harness.state.currentSong, first);
    expect(harness.state.error, isNull);
    expect(harness.state.isPlaying, isTrue);
    expect(harness.notifications.song, first);
    expect(harness.notifications.playing, isTrue);
    expect(harness.notifications.actions, isNotNull);
  });

  test('连续点两首时，较旧目录请求晚到不会覆盖新歌', () async {
    final harness = _PlaybackHarness();
    addTearDown(harness.close);
    final firstRequest = harness.player.playSong(first);
    final secondRequest = harness.player.playSong(second);
    expect(harness.catalog.pending, hasLength(2));
    harness.catalog.pending[1].complete();
    await secondRequest;
    harness.catalog.pending[0].complete();
    await firstRequest;

    expect(harness.audio.urls, [Uri.file(second.id).toString()]);
    expect(harness.state.currentSong, second);
    expect(harness.notifications.song, second);
    expect(harness.created, 1);
  });

  test('目录保存失败仍沿用已确认目录播放', () async {
    final harness = _PlaybackHarness();
    addTearDown(harness.close);
    final playing = harness.player.playSong(first);
    harness.catalog.pending.single.completeError(StateError('目录保存失败'));
    await playing;
    expect(harness.audio.urls, [Uri.file(first.id).toString()]);
    expect(harness.state.error, isNull);
    expect(harness.state.isPlaying, isTrue);
  });

  for (final legacy in [true, false]) {
    test('${legacy ? '原构造器' : '注入构造器'}销毁后不响应迟到的目录准备', () async {
      final harness = _PlaybackHarness(legacy: legacy);
      addTearDown(harness.close);
      final playing = harness.player.playSong(first);
      expect(harness.catalog.pending, hasLength(1));
      harness.disposePlayer();
      harness.catalog.pending.single.complete();
      await playing;
      expect(harness.created, 0);
      expect(harness.audio.urls, isEmpty);
    });
  }

  test('取消文件选择不建立库、不扫描，也不请求目录权限', () async {
    final scanner = _Scanner();
    final picker = IosLocalMusicPicker(
      scanner,
      selectFiles: () async => null,
      documentsDirectory: () async => throw StateError('取消后不应访问目录'),
    );
    expect(await picker.pickAndScanDirectory(), isNull);
    expect(scanner.paths, isEmpty);
  });

  test('文件复制进应用目录后，原文件消失仍能重扫已导入内容', () async {
    final root = await _ownedDirectory();
    final source = File(p.join(root.path, 'selected.mp3'));
    await source.writeAsBytes([1, 2, 3, 4]);
    final documents = Directory(p.join(root.path, 'documents'));
    final scanner = _Scanner();
    final picker = IosLocalMusicPicker(
      scanner,
      selectFiles: () async => FilePickerResult([
        PlatformFile(name: 'selected.mp3', size: 4, path: source.path),
      ]),
      documentsDirectory: () async => documents,
    );
    final result = await picker.pickAndScanDirectory();
    final library = p.join(documents.path, 'local_music');
    expect(result?.selectedDirectory, library);
    expect(result?.scanResult.rootPath, library);
    await source.delete();
    expect(await File(p.join(library, 'selected.mp3')).readAsBytes(), [
      1,
      2,
      3,
      4,
    ]);
    expect((await picker.rescanSavedRoot())?.rootPath, library);
    expect(scanner.paths, [library, library]);
    expect(scanner.names, [
      ['selected.mp3'],
      ['selected.mp3'],
    ]);
  });

  test('同名导入保留已有音乐，新增文件使用可见后缀', () async {
    final root = await _ownedDirectory();
    final documents = Directory(p.join(root.path, 'documents'));
    final library = Directory(p.join(documents.path, 'local_music'));
    await library.create(recursive: true);
    final existing = File(p.join(library.path, 'same.mp3'));
    await existing.writeAsBytes([7, 8]);
    final source = File(p.join(root.path, 'same.mp3'));
    await source.writeAsBytes([1, 2, 3]);
    final picker = IosLocalMusicPicker(
      _Scanner(),
      selectFiles: () async => FilePickerResult([
        PlatformFile(name: 'same.mp3', size: 3, path: source.path),
      ]),
      documentsDirectory: () async => documents,
    );
    final result = await picker.pickAndScanDirectory();
    expect(await existing.readAsBytes(), [7, 8]);
    expect(await File(p.join(library.path, 'same (2).mp3')).readAsBytes(), [
      1,
      2,
      3,
    ]);
    expect(result?.scanResult.skippedFiles, isEmpty);
  });

  test('同批音频和歌词遇到重名时一起改名，歌词先返回也保持配对', () async {
    final root = await _ownedDirectory();
    final documents = Directory(p.join(root.path, 'documents'));
    final library = Directory(p.join(documents.path, 'local_music'));
    await library.create(recursive: true);
    final oldAudio = File(p.join(library.path, 'same.mp3'));
    final oldLyrics = File(p.join(library.path, 'same (2).lrc'));
    await oldAudio.writeAsBytes([7, 8]);
    await oldLyrics.writeAsString('原有歌词');
    final picker = IosLocalMusicPicker(
      _Scanner(),
      selectFiles: () async => FilePickerResult([
        PlatformFile(
          name: 'same.lrc',
          size: 2,
          readStream: Stream.value([9, 10]),
        ),
        PlatformFile(
          name: 'same.mp3',
          size: 3,
          readStream: Stream.value([1, 2, 3]),
        ),
      ]),
      documentsDirectory: () async => documents,
    );
    final result = await picker.pickAndScanDirectory();
    expect(result?.scanResult.skippedFiles, isEmpty);
    expect(await oldAudio.readAsBytes(), [7, 8]);
    expect(await oldLyrics.readAsString(), '原有歌词');
    expect(await File(p.join(library.path, 'same (3).mp3')).readAsBytes(), [
      1,
      2,
      3,
    ]);
    expect(await File(p.join(library.path, 'same (3).lrc')).readAsBytes(), [
      9,
      10,
    ]);
    expect(await File(p.join(library.path, 'same.lrc')).exists(), isFalse);
  });

  test('单独补导歌词仍使用已有音频的主文件名', () async {
    final root = await _ownedDirectory();
    final documents = Directory(p.join(root.path, 'documents'));
    final library = Directory(p.join(documents.path, 'local_music'));
    await library.create(recursive: true);
    final audio = File(p.join(library.path, 'same.mp3'));
    await audio.writeAsBytes([1]);
    final picker = IosLocalMusicPicker(
      _Scanner(),
      selectFiles: () async => FilePickerResult([
        PlatformFile(
          name: 'same.lrc',
          size: 2,
          readStream: Stream.value([9, 10]),
        ),
      ]),
      documentsDirectory: () async => documents,
    );
    await picker.pickAndScanDirectory();
    expect(await File(p.join(library.path, 'same.lrc')).readAsBytes(), [9, 10]);
    expect(await audio.readAsBytes(), [1]);
  });
  test('混合空文件、不可读文件和异常流时完整处理，并清理半成品', () async {
    final root = await _ownedDirectory();
    final documents = Directory(p.join(root.path, 'documents'));
    final empty = File(p.join(root.path, 'empty.mp3'));
    await empty.writeAsBytes([]);
    final scanner = _Scanner(skippedFiles: const ['existing.mp3：元数据无法读取']);
    final picker = IosLocalMusicPicker(
      scanner,
      selectFiles: () async => FilePickerResult([
        PlatformFile(name: 'empty.mp3', size: 0, path: empty.path),
        PlatformFile(
          name: 'missing.mp3',
          size: 2,
          path: p.join(root.path, 'missing.mp3'),
        ),
        PlatformFile(name: 'unavailable.mp3', size: 2),
        PlatformFile(name: 'broken.mp3', size: 2, readStream: _brokenStream()),
        PlatformFile(name: 'notes.pdf', size: 2),
        PlatformFile(
          name: 'valid.mp3',
          size: 3,
          readStream: Stream.value([4, 5, 6]),
        ),
      ]),
      documentsDirectory: () async => documents,
    );
    final result = (await picker.pickAndScanDirectory())!;
    final skipped = result.scanResult.skippedFiles;
    expect(skipped, hasLength(6));
    for (final name in [
      'existing.mp3',
      'empty.mp3',
      'missing.mp3',
      'unavailable.mp3',
      'broken.mp3',
      'notes.pdf',
    ]) {
      expect(
        skipped.where((message) => message.startsWith('$name：')),
        hasLength(1),
      );
    }
    expect(skipped.last, 'notes.pdf：不支持的文件格式');
    expect(
      await File(p.join(result.selectedDirectory, 'valid.mp3')).readAsBytes(),
      [4, 5, 6],
    );
    final files = await Directory(result.selectedDirectory).list().toList();
    expect(files.map((file) => p.basename(file.path)), ['valid.mp3']);
    expect(scanner.names.single, ['valid.mp3']);
  });

  test('尚未导入时重扫返回空，不创建新目录', () async {
    final root = await _ownedDirectory();
    final documents = Directory(p.join(root.path, 'documents'));
    final scanner = _Scanner();
    final picker = IosLocalMusicPicker(
      scanner,
      documentsDirectory: () async => documents,
    );
    expect(await picker.rescanSavedRoot(), isNull);
    expect(await documents.exists(), isFalse);
    expect(scanner.paths, isEmpty);
  });
}

Future<Directory> _ownedDirectory() async {
  final root = await Directory.systemTemp.createTemp('lukmusic-ios-wiring-');
  addTearDown(() async {
    if (!await root.exists()) return;
    final temporaryRoot = await Directory.systemTemp.resolveSymbolicLinks();
    final target = await root.resolveSymbolicLinks();
    if (!p.isWithin(temporaryRoot, target) ||
        !p.basename(target).startsWith('lukmusic-ios-wiring-')) {
      throw StateError('拒绝清理验收目录之外的路径');
    }
    await Directory(target).delete(recursive: true);
  });
  return root;
}

Stream<List<int>> _brokenStream() async* {
  yield [1];
  throw const FileSystemException('读取中断');
}

class _Scanner implements LocalMusicScanner {
  _Scanner({this.skippedFiles = const []});
  final List<String> skippedFiles;
  final paths = <String>[];
  final names = <List<String>>[];

  @override
  Future<LocalMusicScanResult> scanDirectory(String rootPath) async {
    paths.add(rootPath);
    final files = await Directory(rootPath).list().toList();
    names.add(files.map((file) => p.basename(file.path)).toList()..sort());
    return LocalMusicScanResult(rootPath: rootPath, skippedFiles: skippedFiles);
  }
}

class _Settings extends ChangeNotifier implements SourceSettings {
  @override
  SourceCollection value = const SourceCollection();
  @override
  String? loadError;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Catalog implements IkSourceCatalogCoordinator {
  final pending = <Completer<void>>[];
  @override
  Future<void> commitAtPlaybackBoundary({bool idleOnly = false}) {
    final completer = Completer<void>();
    pending.add(completer);
    return completer.future;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _PlaybackMemoryStore extends NoopPlayerPlaybackMemoryStore {
  Map<String, dynamic>? _data;

  @override
  Future<PlayerPlaybackMemory?> load() async =>
      PlayerPlaybackMemory.fromJson(_data);

  @override
  Future<void> save(PlayerPlaybackMemory memory) async {
    _data = memory.toJson();
  }
}

class _PlaybackHarness {
  _PlaybackHarness({
    bool legacy = false,
    bool online = false,
    PlayerPlaybackMemoryStore playbackMemoryStore =
        const NoopPlayerPlaybackMemoryStore(),
    Duration quickResolveTimeout = const Duration(seconds: 3),
    MultiSourceResolve? resolve,
    void Function(SourcePlaybackView)? onProgress,
  }) {
    final router = PreparedSourceRouter(
      platformResolver: (_) =>
          online ? _OnlinePlatform() : throw StateError('本地播放不应请求网络平台'),
      fixedQuality: (_) => AudioLevel.low,
    );
    player = legacy
        ? IkCatalogPlayerNotifier(
            catalogCoordinator: catalog,
            settings: settings,
            router: router,
            resolve: (_, _, _) async => throw StateError('本地播放不应请求音源'),
          )
        : IkCatalogPlayerNotifier.withAudioBackend(
            catalogCoordinator: catalog,
            playbackMemoryStore: playbackMemoryStore,
            settings: settings,
            router: router,
            quickSourceRecovery: online,
            quickResolveTimeout: quickResolveTimeout,
            preservePlaybackOnSettingsChange: online,
            onProgress: onProgress,
            resolve:
                resolve ??
                (_, candidate, _) async => online
                    ? ResolvedSource(
                        candidate,
                        Uri.parse('https://example.invalid/${candidate.id}'),
                      )
                    : throw StateError('本地播放不应请求音源'),
            audioControllerFactory: () {
              created++;
              return audio;
            },
            notificationController: notifications,
            keepAliveController: const NoopPlaybackKeepAliveController(),
          );
    container.read(provider);
  }
  final settings = _Settings();
  final catalog = _Catalog();
  final audio = _Audio();
  final notifications = _Notifications();
  late final IkCatalogPlayerNotifier player;
  final container = ProviderContainer();
  late final provider =
      StateNotifierProvider<IkCatalogPlayerNotifier, PlayerState>(
        (ref) => player,
      );
  PlayerState get state => container.read(provider);
  int created = 0;
  bool _disposed = false;

  void disposePlayer() {
    if (_disposed) return;
    _disposed = true;
    container.dispose();
  }

  Future<void> close() async {
    disposePlayer();
    for (final request in catalog.pending) {
      if (!request.isCompleted) request.complete();
    }
    await Future<void>.delayed(Duration.zero);
    await audio.dispose();
    settings.dispose();
  }
}

class _OnlinePlatform extends Fake implements MusicPlatform {
  @override
  PlatformType get platformType => PlatformType.qq;
}

class _Audio implements PlayerAudioController {
  final urls = <String>[];
  final _states = StreamController<AudioPlaybackState>.broadcast(sync: true);
  final _positions = StreamController<Duration>.broadcast(sync: true);
  Completer<void>? nextSeek;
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

  void _emit(ProcessingState state) =>
      _states.add(AudioPlaybackState(playing: playing, processingState: state));

  void completeAt(Duration at) {
    position = at;
    _positions.add(position);
    _emit(ProcessingState.completed);
  }

  @override
  Future<void> setUrl(String url) async {
    urls.add(url);
    position = Duration.zero;
    _emit(ProcessingState.ready);
  }

  @override
  Future<void> play() async {
    playing = true;
    _emit(ProcessingState.ready);
  }

  @override
  Future<void> pause() async {
    playing = false;
    _emit(ProcessingState.ready);
  }

  @override
  Future<void> stop() async {
    playing = false;
    _emit(ProcessingState.idle);
  }

  @override
  Future<void> seek(Duration value) async {
    final pending = nextSeek;
    nextSeek = null;
    position = value;
    if (pending != null) await pending.future;
  }

  @override
  Future<void> setVolume(double value) async => volume = value;
  @override
  Future<void> applyEqualizer({
    required bool enabled,
    required List<double> bandGains,
  }) async {}
  @override
  Future<void> dispose() async {
    if (!_states.isClosed) await _states.close();
    if (!_positions.isClosed) await _positions.close();
  }
}

class _Notifications extends NoopPlaybackNotificationController {
  PlaybackNotificationActions? actions;
  Song? song;
  bool playing = false;
  @override
  void attach(PlaybackNotificationActions value) => actions = value;
  @override
  void detach() => actions = null;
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
    song = currentSong;
    playing = isPlaying;
  }
}
