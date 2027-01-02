import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:mconnect/features/local_music/data/local_lyrics_store.dart';
import 'package:mconnect/features/local_music/data/local_music_repository.dart';
import 'package:mconnect/features/local_music/data/local_track_store.dart';
import 'package:mconnect/features/local_music/presentation/providers/local_music_provider.dart';
import 'package:mconnect/features/player/data/player_playback_memory_store.dart';
import 'package:mconnect/features/player/presentation/providers/player_provider.dart';
import 'package:mconnect/features/player/presentation/providers/lyrics_provider.dart';
import 'package:mconnect/models/audio_quality.dart';
import 'package:mconnect/models/platform_type.dart';
import 'package:mconnect/models/playlist.dart';
import 'package:mconnect/models/song.dart';
import 'package:mconnect/video_app/ios/ios_local_music_picker.dart';
import 'package:path/path.dart' as p;

class _UnindexedLibrary extends IosFolderLibraryNotifier {
  _UnindexedLibrary(super.iosPicker) : super(changes: const Stream.empty());

  @override
  Future<void> loadFromIndex() async {}
}

class _PausedPlayer extends StateNotifier<PlayerState>
    implements PlayerNotifier {
  _PausedPlayer(Song song) : super(PlayerState(currentSong: song));

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const old =
      '/var/mobile/Containers/Data/Application/'
      '12345678-ABCD-4321-9876-123456789ABC/Documents/local_music';
  const nested = 'LukMusic-Folders/group/样本 1.wav';
  Song song(String id, [PlatformType platform = PlatformType.local]) =>
      Song(id: id, name: '样本', platform: platform, artists: const []);

  test('只迁移本应用曲库的完整相对路径，拒绝越界、外部及非音频路径', () {
    final docs = Directory('Documents');
    for (final path in [
      '$old/../x.wav',
      '$old/a/./x.wav',
      '$old//x.wav',
      '$old/a.lrc',
      '$old-other/a.wav',
      '/var/mobile/Documents/local_music/a.wav',
      'file://$old/x.wav',
      'content://media/a.wav',
      'local_music/a.wav',
    ]) {
      expect(IosLocalMusicPicker.restorePath(path, docs), path);
    }
    expect(
      IosLocalMusicPicker.restorePath('/private$old/a.MP3', docs),
      p.join(docs.path, 'local_music', 'a.MP3'),
    );
  });

  test('覆盖安装后从旧记忆恢复当前曲目、队列和当前目录中的同名歌词', () async {
    final temp = await Directory.systemTemp.createTemp('luk-restore-');
    Hive.init(temp.path);
    addTearDown(() async {
      await Hive.close();
      await temp.delete(recursive: true);
    });
    final documents = Directory(p.join(temp.path, 'Documents'));
    final root = p.join(documents.path, 'local_music');
    final track = File(p.joinAll([root, ...nested.split('/')]));
    final other = File(p.join(root, '样本 1.wav'));
    for (final file in [track, other]) {
      await file.create(recursive: true);
      await File(p.setExtension(file.path, '.lrc'))
          .writeAsString('[00:30.00]${file == track ? "甲行" : "其他"}');
    }
    final current = song('$old/$nested');
    final queue = PlaylistQueue([
      song('$old/样本 1.wav'),
      current,
      song(current.id, PlatformType.netease),
      current,
    ], '混合队列');
    final memory = PlayerPlaybackMemory(
      currentSong: current,
      playlist: queue,
      currentIndex: 1,
      position: const Duration(seconds: 43),
      duration: const Duration(seconds: 218),
      currentQuality: AudioLevel.low,
      playbackSpeed: 1.25,
      repeatMode: 'all',
    );
    final original = HivePlayerPlaybackMemoryStore();
    await original.save(memory);
    await Hive.close();
    final store = HivePlayerPlaybackMemoryStore(
      restoreLocalPath: (path) =>
          IosLocalMusicPicker.restorePath(path, documents),
    );
    final restored = (await store.load())!;
    final picker = IosFolderMusicPicker(
      LocalMusicRepository(
        trackStore: MemoryLocalTrackStore(),
        lyricsStore: MemoryLocalLyricsStore(),
        scanInIsolate: false,
      ),
      documentsDirectory: () async => documents,
    );
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(IosFolderMusicPicker.channel, (
      call,
    ) async {
      expect(call.method, 'rescanFolder');
      return null;
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(
        IosFolderMusicPicker.channel,
        null,
      ),
    );
    final library = _UnindexedLibrary(picker);
    final container = ProviderContainer(
      overrides: [
        playerProvider.overrideWith(
          (ref) => _PausedPlayer(restored.currentSong),
        ),
        localMusicProvider.overrideWith((ref) => library),
      ],
    );
    addTearDown(container.dispose);
    await library.initialize();
    final lyrics = await container.read(lyricsProvider.future);
    expect(lyrics?.lines.first.text, '甲行');
    expect(restored.currentSong.id, track.path);
    expect(restored.playlist.map((s) => s.id), [
      other.path,
      track.path,
      current.id,
      track.path,
    ]);
    expect((restored.playlist as PlaylistQueue).name, queue.name);
    expect(restored.currentIndex, 1);
    expect(restored.position, memory.position);
    expect(restored.playbackSpeed, 1.25);
    expect(restored.repeatMode, 'all');
    expect((await original.load())!.currentSong.id, current.id);
    await store.save(restored);
    expect((await store.load())!.toJson(), restored.toJson());
  });
}
