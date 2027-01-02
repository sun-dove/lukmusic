import 'dart:async';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../features/local_music/data/local_music_repository.dart';
import '../../features/local_music/presentation/providers/local_music_provider.dart';

/// 将系统“文件”选择结果复制到应用目录，后续播放不依赖临时授权。
class IosLocalMusicPicker implements LocalMusicPicker {
  IosLocalMusicPicker(
    this.scanner, {
    Future<FilePickerResult?> Function()? selectFiles,
    Future<Directory> Function()? documentsDirectory,
  }) : _selectFiles = selectFiles ?? _pickFiles,
       _documentsDirectory =
           documentsDirectory ?? getApplicationDocumentsDirectory;

  final LocalMusicScanner scanner;
  final Future<FilePickerResult?> Function() _selectFiles;
  final Future<Directory> Function() _documentsDirectory;

  static final _extensions = {
    ...LocalMusicRepository.supportedAudioExtensions,
    ...LocalMusicRepository.supportedLyricsExtensions,
  };

  // 覆盖安装会更换数据容器。只迁移应用曲库内的相对路径，保留授权目录层级。
  static final _containerLibrary = RegExp(
    r'^/(?:private/)?var/mobile/Containers/Data/Application/'
    r'[0-9a-fA-F]{8}(?:-[0-9a-fA-F]{4}){3}-[0-9a-fA-F]{12}/Documents/local_music/',
  );

  static String restorePath(String saved, Directory documents) {
    final match = _containerLibrary.firstMatch(saved);
    if (match == null) return saved;
    final parts = saved.substring(match.end).split('/');
    if (parts.any((part) => part.isEmpty || part == '.' || part == '..') ||
        !LocalMusicRepository.supportedAudioExtensions.contains(
          p.posix.extension(parts.last).toLowerCase(),
        )) {
      return saved;
    }
    return p.joinAll([documents.path, 'local_music', ...parts]);
  }

  Future<Directory> _library() async {
    final documents = await _documentsDirectory();
    return Directory(p.join(documents.path, 'local_music'));
  }

  static Future<FilePickerResult?> _pickFiles() => FilePicker.pickFiles(
    dialogTitle: '导入音乐或歌词文件',
    type: FileType.custom,
    allowedExtensions: [
      for (final extension in _extensions) extension.substring(1),
    ],
    allowMultiple: true,
    withReadStream: true,
  );

  @override
  Future<LocalMusicPickResult?> pickAndScanDirectory() async {
    final selection = await _selectFiles();
    if (selection == null || selection.files.isEmpty) return null;
    final library = await _library();
    await library.create(recursive: true);
    final importNames = await _importNames(library, selection.files);
    final skipped = <String>[];
    for (final selected in selection.files) {
      final name = p.basename(selected.name);
      if (!_extensions.contains(p.extension(name).toLowerCase())) {
        skipped.add('${selected.name}：不支持的文件格式');
        continue;
      }
      final destination = await _unusedFile(
        library,
        importNames[name.toLowerCase()] ?? name,
      );
      final partial = File('${destination.path}.importing');
      try {
        final path = selected.path;
        if (path != null) {
          await File(path).copy(partial.path);
        } else {
          final stream = selected.readStream;
          if (stream == null) throw const FileSystemException('无法读取所选文件');
          final sink = partial.openWrite();
          try {
            await sink.addStream(stream);
          } finally {
            await sink.close();
          }
        }
        if (await partial.length() == 0) {
          throw const FileSystemException('文件为空');
        }
        await partial.rename(destination.path);
      } catch (_) {
        skipped.add('${selected.name}：文件为空、尚未下载或无法读取');
      } finally {
        if (await partial.exists()) await partial.delete();
      }
    }
    final result = await scanner.scanDirectory(library.path);
    return LocalMusicPickResult(
      selectedDirectory: library.path,
      scanResult: LocalMusicScanResult(
        songs: result.songs,
        tracks: result.tracks,
        lyricsBySongId: result.lyricsBySongId,
        skippedFiles: [...result.skippedFiles, ...skipped],
        parsedCount: result.parsedCount,
        reusedCount: result.reusedCount,
        removedCount: result.removedCount,
        skippedLyrics: result.skippedLyrics,
        elapsed: result.elapsed,
        rootPath: result.rootPath,
      ),
    );
  }

  Future<Map<String, String>> _importNames(
    Directory library,
    List<PlatformFile> files,
  ) async {
    final reserved = <String>{
      await for (final entry in library.list())
        p.basename(entry.path).toLowerCase(),
    };
    final groups = <String, Set<String>>{};
    for (final file in files) {
      final name = p.basename(file.name);
      if (!_extensions.contains(p.extension(name).toLowerCase())) continue;
      groups
          .putIfAbsent(p.basenameWithoutExtension(name).toLowerCase(), () => {})
          .add(name);
    }
    final result = <String, String>{};
    for (final names in groups.values) {
      final stem = p.basenameWithoutExtension(names.first);
      var suffix = 1;
      while (true) {
        final candidate = suffix == 1 ? stem : '$stem ($suffix)';
        final renamed = [
          for (final name in names) '$candidate${p.extension(name)}',
        ];
        if (renamed.any((name) => reserved.contains(name.toLowerCase()))) {
          suffix++;
          continue;
        }
        // 同批音频和歌词共用新主文件名，防止重名时歌词关联到旧歌曲。
        for (final name in names) {
          final target = '$candidate${p.extension(name)}';
          result[name.toLowerCase()] = target;
          reserved.add(target.toLowerCase());
        }
        break;
      }
    }
    return result;
  }

  Future<File> _unusedFile(Directory directory, String name) async {
    var file = File(p.join(directory.path, name));
    var suffix = 2;
    while (await file.exists()) {
      file = File(
        p.join(
          directory.path,
          '${p.basenameWithoutExtension(name)} ($suffix)${p.extension(name)}',
        ),
      );
      suffix++;
    }
    return file;
  }

  @override
  Future<LocalMusicScanResult?> rescanSavedRoot() async {
    final library = await _library();
    if (!await library.exists()) return null;
    return scanner.scanDirectory(library.path);
  }
}

/// iOS 产品组合独立提供“授权文件夹”，旧文件多选入口由父类处理。
class IosFolderMusicPicker extends IosLocalMusicPicker {
  IosFolderMusicPicker(
    super.scanner, {
    super.selectFiles,
    super.documentsDirectory,
  });
  static const channel = MethodChannel('app.videomusic.player/files');
  static const events = EventChannel('app.videomusic.player/files/changes');
  static final _types = [
    for (final value in IosLocalMusicPicker._extensions) value.substring(1),
  ];

  Future<LocalMusicPickResult?> pickFolder() async {
    final selected = await channel.invokeMethod<bool>('pickFolder', _types);
    if (selected != true) return null;
    final library = await _library();
    final result = await scanner.scanDirectory(library.path);
    return LocalMusicPickResult(
      selectedDirectory: library.path,
      scanResult: result,
    );
  }

  @override
  Future<LocalMusicScanResult?> rescanSavedRoot() async {
    await channel.invokeMethod<void>('rescanFolder', _types);
    return super.rescanSavedRoot();
  }
}

class IosFolderLibraryNotifier extends LocalMusicNotifier {
  IosFolderLibraryNotifier(this.iosPicker, {Stream<Object?>? changes})
    : super(
        scanner: iosPicker.scanner,
        picker: iosPicker,
        mediaStoreChanges:
            changes ?? IosFolderMusicPicker.events.receiveBroadcastStream(),
      );
  final IosFolderMusicPicker iosPicker;
  Future<void> _tail = Future<void>.value();
  Future<void>? _refresh;
  bool _refreshRequested = false;

  Future<void> _enqueue(Future<void> Function() work) {
    final next = _tail.then((_) async {
      if (mounted) await work();
    });
    _tail = next.catchError((Object _) {});
    return next;
  }

  @override
  Future<void> initialize() async {
    await super.initialize();
    if (!mounted || state.selectedDirectory?.isNotEmpty == true) return;
    // 通过“文件”放入的本地曲库可能从未用选择器登记过扫描目录。
    final library = await iosPicker._library();
    if (await library.exists() && mounted) await rescan();
  }

  @override
  Future<void> pickAndScanDirectory() => _enqueue(super.pickAndScanDirectory);

  Future<void> chooseFolder() =>
      _enqueue(() => scanPickedDirectory(iosPicker.pickFolder));

  @override
  Future<void> rescan() {
    _refreshRequested = true;
    return _refresh ??= _enqueue(() async {
      do {
        _refreshRequested = false;
        await super.rescan();
      } while (mounted && _refreshRequested);
    }).whenComplete(() => _refresh = null);
  }
}
