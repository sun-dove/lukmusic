import 'package:collection/collection.dart';

import 'platform_type.dart';
import 'song.dart';

/// 来源跟随这一次播放的队列，同一首歌可以来自不同歌单。
class PlaylistQueue extends DelegatingList<Song> {
  const PlaylistQueue(super.songs, this.name);

  final String name;

  /// 切歌、重排、删除保留来源。混入外部歌曲时直接使用普通列表。
  static List<Song> preserveSource(List<Song> previous, List<Song> songs) =>
      previous is PlaylistQueue ? PlaylistQueue(songs, previous.name) : songs;
}

class Playlist {
  final String id;
  final String name;
  final PlatformType platform;
  final int songCount;
  final String? coverUrl;
  final String? creatorName;
  final bool editable;
  final bool collected;
  final String? editId;

  const Playlist({
    required this.id,
    required this.name,
    required this.platform,
    this.songCount = 0,
    this.coverUrl,
    this.creatorName,
    this.editable = false,
    this.collected = false,
    this.editId,
  });

  String get editableId => editId?.isNotEmpty == true ? editId! : id;
}
