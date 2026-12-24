import '../../../../l10n/ik_library_revision_strings.dart';

import 'dart:async';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/share/song_actions.dart';
import '../../../../core/network/api_exception.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/snackbar_helper.dart';
import '../../../../core/widgets/app_scrollbar.dart';
import '../../../../core/widgets/async_state_view.dart';
import '../../../../core/widgets/song_actions_sheet.dart';
import '../../../../models/audio_quality.dart';
import '../../../../models/platform_type.dart';
import '../../../../models/playlist.dart';
import '../../../../models/song.dart';
import '../../../../platform/base/platform_registry.dart';
import '../../../../platform/kugou/kugou_platform.dart';
import '../../../../video_app/data/video_catalog.dart';
import '../../../../video_app/data/video_kugou_catalog.dart';
import '../../../../l10n/l10n.dart';
import '../../../../l10n/ik_strings.dart';
import '../../../../l10n/ik_alignment_strings.dart';
import '../../../../l10n/ik_playlist_table_strings.dart';
import '../../../../l10n/video_strings.dart';
import '../../../../video_app/ik/ik_song_table.dart';
import '../../../../video_app/ik/mobile/ik_mobile_scope.dart';
import '../../../../video_app/ui/catalog_pages.dart';
import '../../../../video_app/ui/video_shell.dart';
import '../../../../video_app/ui/playlist_artwork.dart';
import '../../../download/domain/entities/download_task.dart';
import '../../../download/presentation/providers/download_provider.dart';
import '../../../download/presentation/providers/download_quality_provider.dart';
import '../../../download/presentation/widgets/download_button.dart';
import '../../../player/presentation/providers/player_provider.dart';
import '../providers/my_playlists_provider.dart';
import '../providers/likes_provider.dart';

/// A playlist's songs, plus the interaction layer on top: long-press to select,
/// batch actions, drag-to-reorder for 自建歌单, and the shared song action menu.
class PlaylistDetailPage extends ConsumerStatefulWidget {
  final PlatformType platform;
  final String playlistId;
  final String playlistName;
  final String? cloudListId;
  final String? coverUrl;
  final bool desktopTable;
  final bool unifiedSongRows;

  const PlaylistDetailPage({
    super.key,
    required this.platform,
    required this.playlistId,
    required this.playlistName,
    this.cloudListId,
    this.coverUrl,
    this.desktopTable = false,
    this.unifiedSongRows = false,
  });

  @override
  ConsumerState<PlaylistDetailPage> createState() => _PlaylistDetailPageState();
}

class _PlaylistDetailPageState extends ConsumerState<PlaylistDetailPage> {
  List<Song>? _songs;
  Object? _error;
  bool _loading = true;
  int _loadGeneration = 0;

  bool _selectionMode = false;
  final Set<String> _selectedKeys = <String>{};
  bool _busy = false;
  String _trackQuery = '';
  final _trackFilterKey = GlobalKey();
  final _mobileSearchController = TextEditingController();
  bool _mobileSearchOpen = false;

  /// Only 自建歌单 can be reordered: a platform playlist's order belongs to the
  /// platform, and there is no API to push an order back to it.
  bool get _isLocalPlaylist => widget.platform == PlatformType.local;
  bool get _unifiedRows =>
      widget.unifiedSongRows || IkSongTableScope.isEnabled(context);

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<List<Song>> _fetchSongs() {
    if (_isLocalPlaylist) {
      return ref
          .read(myPlaylistsProvider.notifier)
          .getSongs(widget.playlistId)
          .timeout(const Duration(seconds: 8));
    }
    final platform = PlatformRegistry.get(widget.platform);
    return platform
        .getPlaylistDetail(widget.playlistId)
        .timeout(const Duration(seconds: 15));
  }

  Future<void> _load() async {
    final generation = ++_loadGeneration;
    if (mounted) setState(() => _loading = true);
    try {
      final adapter =
          widget.platform == PlatformType.kugou && widget.cloudListId != null
          ? PlatformRegistry.get(widget.platform)
          : null;
      VideoLibrary? cloudSongs;
      if (adapter is KugouPlatform) {
        cloudSongs = await adapter.readCloudPlaylist(
          Playlist(
            id: widget.playlistId,
            name: widget.playlistName,
            platform: widget.platform,
            editId: widget.cloudListId,
          ),
        );
      }
      final songs = cloudSongs?.songs ?? await _fetchSongs();
      if (!mounted || generation != _loadGeneration) return;
      setState(() {
        _songs = songs;
        _error = cloudSongs?.error;
        _loading = false;
        // Drop selections whose song is gone (e.g. after a batch removal).
        _selectedKeys.removeWhere(
          (key) => !songs.any((song) => _keyOf(song) == key),
        );
        if (_selectedKeys.isEmpty) _selectionMode = false;
      });
    } catch (e) {
      if (!mounted || generation != _loadGeneration) return;
      setState(() {
        _error = e;
        _loading = false;
      });
    }
  }

  @override
  void didUpdateWidget(PlaylistDetailPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.playlistId != widget.playlistId ||
        oldWidget.platform != widget.platform ||
        oldWidget.cloudListId != widget.cloudListId) {
      _songs = null;
      _trackQuery = '';
      _mobileSearchController.clear();
      _mobileSearchOpen = false;
      _selectedKeys.clear();
      _selectionMode = false;
      unawaited(_load());
    }
  }

  @override
  void dispose() {
    _mobileSearchController.dispose();
    super.dispose();
  }

  void _setTrackQuery(String value) {
    setState(() {
      _trackQuery = value;
      _selectedKeys.clear();
      _selectionMode = false;
    });
  }

  void _toggleMobileSearch() {
    setState(() {
      _mobileSearchOpen = !_mobileSearchOpen;
      if (!_mobileSearchOpen) {
        _mobileSearchController.clear();
        _trackQuery = '';
      }
    });
  }

  Widget _mobileSearchField() => IkMobileTrackSearchField(
    controller: _mobileSearchController,
    onChanged: _setTrackQuery,
  );

  String _keyOf(Song song) => '${song.platform.name}:${song.id}';

  List<Song> get _songsOrEmpty => _songs ?? const <Song>[];

  List<Song> get _selectedSongs => _songsOrEmpty
      .where((song) => _selectedKeys.contains(_keyOf(song)))
      .toList();

  void _enterSelection([Song? seed]) {
    setState(() {
      _selectionMode = true;
      if (seed != null) _selectedKeys.add(_keyOf(seed));
    });
  }

  void _toggleSelection(Song song) {
    setState(() {
      final key = _keyOf(song);
      if (!_selectedKeys.remove(key)) _selectedKeys.add(key);
      if (_selectedKeys.isEmpty) _selectionMode = false;
    });
  }

  void _exitSelection() {
    setState(() {
      _selectionMode = false;
      _selectedKeys.clear();
    });
  }

  void _selectAll(List<Song> visible) {
    setState(() {
      _selectedKeys.addAll(visible.map(_keyOf));
    });
  }

  /// Clears the selection and leaves selection mode.
  void _selectNone() {
    setState(() {
      _selectedKeys.clear();
      _selectionMode = false;
    });
  }

  void _playSongs(List<Song> songs, int index) {
    if (songs.isEmpty) return;
    final queue = IkMobileScope.playlist(context, songs, widget.playlistName);
    unawaited(
      ref.read(playerProvider.notifier).playPlaylist(queue, startIndex: index),
    );
  }

  Future<void> _openSongMenu(BuildContext menuContext, Song song) async {
    // The menu owns "what each action does"; this page only supplies the
    // context and whether the row is a local file. No reload afterwards: none of
    // the actions can change *this* playlist, and refetching a platform playlist
    // on every menu dismissal would be a surprising network call.
    await showSongActionsMenu(
      menuContext,
      ref,
      song: song,
      isLocal: song.platform == PlatformType.local,
    );
  }

  Future<void> _openContextualSongMenu(
    BuildContext buttonContext,
    Song song,
  ) async {
    if (IkMobileScope.of(buttonContext)?.refinedPages == true) {
      final menu = IkSongTableScope.of(buttonContext)?.onMenu;
      if (menu != null) {
        await menu(buttonContext, song, null);
        return;
      }
    }
    await showSongActionsMenu(
      buttonContext,
      ref,
      song: song,
      isLocal: song.platform == PlatformType.local,
    );
  }

  Future<void> _openDesktopSongMenu(
    BuildContext menuContext,
    Song song, {
    Offset? position,
  }) async {
    final menu = IkSongTableScope.of(menuContext)?.onMenu;
    if (_unifiedRows && menu != null) {
      await menu(menuContext, song, position);
      return;
    }
    await showSongActionsMenuAt(
      menuContext,
      ref,
      song: song,
      position: position,
      isLocal: song.platform == PlatformType.local,
      isLiked: ref
          .read(likesProvider)
          .songs
          .any((liked) => _keyOf(liked) == _keyOf(song)),
      isDownloaded: ref
          .read(downloadProvider)
          .tasks
          .any(
            (task) =>
                _keyOf(task.song) == _keyOf(song) &&
                task.status == DownloadStatus.completed,
          ),
    );
  }

  // --- batch actions -------------------------------------------------------

  Future<void> _batchDownload() async {
    final songs = _selectedSongs;
    if (songs.isEmpty || _busy) return;
    setState(() => _busy = true);

    final notifier = ref.read(downloadProvider.notifier);
    var queued = 0;
    for (final song in songs) {
      try {
        // The independent app supplies its configured quality; existing callers
        // retain standard quality and each row keeps its explicit picker.
        await notifier.startDownload(
          song,
          ref.read(downloadQualityProvider)?.call(song.platform) ??
              AudioLevel.low,
        );
        queued++;
      } catch (_) {
        // One song failing must not stop the batch.
      }
    }

    if (!mounted) return;
    setState(() => _busy = false);
    _exitSelection();
    if (queued == songs.length) {
      showSuccessSnackBar(
        context,
        ref.read(downloadQualityProvider) == null
            ? '已按标准音质加入下载队列：$queued 首'
            : IkStrings.downloadQueued(queued),
      );
    } else {
      showErrorSnackBar(context, '已加入 $queued/${songs.length} 首，其余失败');
    }
  }

  Future<void> _batchAddToPlaylist() async {
    final songs = _selectedSongs;
    if (songs.isEmpty || _busy) return;

    final target = ContextualActionTheme.isEnabled(context)
        ? await showContextualDialog<Playlist>(
            context,
            builder: (_) => _PlaylistTargetSheet(
              platform: widget.platform,
              songCount: songs.length,
            ),
          )
        : await showModalBottomSheet<Playlist>(
            context: context,
            useRootNavigator: true,
            isScrollControlled: true,
            builder: (_) => _PlaylistTargetSheet(
              platform: widget.platform,
              songCount: songs.length,
            ),
          );
    if (target == null || !mounted) return;

    setState(() => _busy = true);
    final notifier = ref.read(myPlaylistsProvider.notifier);
    var added = 0;
    for (final song in songs) {
      try {
        final bool ok;
        if (target.platform == PlatformType.local) {
          ok = await notifier.addSong(target.id, song);
        } else {
          // The TARGET playlist's platform, not the song's. A song from one
          // platform may be added to a playlist on another, and each platform has
          // its own write endpoint; using `song.platform` sent the request to the
          // wrong platform with a playlist id it does not recognise.
          ok = await PlatformRegistry.get(target.platform)
              .addSongToPlaylist(target.editableId, song);
        }
        if (ok) added++;
      } catch (_) {
        // Keep going; the summary reports the shortfall.
      }
    }

    if (!mounted) return;
    setState(() => _busy = false);
    _exitSelection();
    if (added == songs.length) {
      showSuccessSnackBar(context, '已添加 $added 首到「${target.name}」');
    } else {
      showErrorSnackBar(
        context,
        '已添加 $added/${songs.length} 首到「${target.name}」，其余失败',
      );
    }
  }

  Future<void> _batchRemove() async {
    final songs = _selectedSongs;
    if (songs.isEmpty || _busy) return;
    setState(() => _busy = true);

    // Route by the PLAYLIST's platform. This used to always go through the local
    // repository, so removing a song from a platform playlist never reached the
    // platform at all — the request was written to a local playlist id that does
    // not exist there, and the UI reported a failure (or worse, looked like it
    // worked and came back on the next load).
    final bool isLocal = widget.platform == PlatformType.local;
    final notifier = ref.read(myPlaylistsProvider.notifier);
    final platform = isLocal ? null : PlatformRegistry.get(widget.platform);

    var removed = 0;
    for (final song in songs) {
      final bool ok;
      if (isLocal) {
        ok = await notifier.removeSong(widget.playlistId, song);
      } else {
        ok = await platform!
            .removeSongFromPlaylist(widget.playlistId, song)
            .timeout(const Duration(seconds: 8), onTimeout: () => false);
      }
      if (ok) removed++;
    }

    if (!mounted) return;
    setState(() => _busy = false);
    _exitSelection();
    await _load();
    if (!mounted) return;
    if (removed == songs.length) {
      showInfoSnackBar(context, '已从歌单移除 $removed 首');
    } else if (removed == 0 && !isLocal) {
      // Distinguish "the platform refused / does not support this" from a partial
      // failure: on a platform playlist a total failure most often means the
      // platform has no such operation, and claiming otherwise would be a lie.
      showErrorSnackBar(context, context.l10n.libraryRemoveUnsupported);
    } else {
      showErrorSnackBar(context, '已移除 $removed/${songs.length} 首，其余失败');
    }
  }

  Future<void> _onReorder(List<Song> songs, int oldIndex, int newIndex) async {
    if (oldIndex == newIndex) return;

    final reordered = List<Song>.from(songs);
    final moved = reordered.removeAt(oldIndex);
    reordered.insert(newIndex, moved);

    // Optimistic: the row already moved on screen, so keep the model in step
    // and roll back from disk if the write fails.
    setState(() => _songs = reordered);

    final ok = await ref
        .read(myPlaylistsProvider.notifier)
        .reorderSongs(widget.playlistId, reordered);
    if (!mounted) return;
    if (!ok) {
      showErrorSnackBar(context, '保存歌单顺序失败，已恢复原顺序');
      await _load();
    }
  }

  @override
  Widget build(BuildContext context) {
    final songs = _songsOrEmpty;
    final filterTracks =
        (widget.desktopTable || IkMobileScope.isEnabled(context)) &&
        IkSongTableScope.trackFilteringEnabled(context);
    final mobileSearch =
        !widget.desktopTable &&
        filterTracks &&
        songs.isNotEmpty &&
        !_loading &&
        (_error == null || _error is VideoFailure);
    final searching = mobileSearch && _mobileSearchOpen && !_selectionMode;
    final matches = filterTracks
        ? ikMatchingTrackIndices(songs, _trackQuery)
        : null;
    if (widget.desktopTable ||
        IkMobileScope.of(context)?.refinedPages == true) {
      ref.watch(playerProvider.select((state) => state.currentSong));
    }

    final page = Scaffold(
      appBar: AppBar(
        leading: _selectionMode
            ? IconButton(
                icon: const Icon(Icons.close),
                tooltip: '退出多选',
                onPressed: _exitSelection,
              )
            : searching
            ? IconButton(
                icon: const BackButtonIcon(),
                tooltip: '收起搜索',
                onPressed: _toggleMobileSearch,
              )
            : null,
        title: searching
            ? _mobileSearchField()
            : Text(_selectionMode ? '已选 ${_selectedKeys.length} 首' : '歌单详情'),
        actions: _selectionMode
            ? _selectionActions(
                matches == null ? songs : [for (final i in matches) songs[i]],
              )
            : [
                if (mobileSearch && !searching)
                  IconButton(
                    tooltip: IkLibraryRevisionStrings.pageSearch,
                    icon: const Icon(Icons.search),
                    onPressed: _toggleMobileSearch,
                  ),
                if (songs.isNotEmpty)
                  IconButton(
                    icon: const Icon(Icons.checklist),
                    tooltip: '多选',
                    onPressed: () => _enterSelection(),
                  ),
              ],
      ),
      body: _buildBody(songs, matches: matches),
    );
    return SongActionPlaylistScope(
      name: widget.playlistName,
      child: PopScope(
        canPop: !searching,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop && searching) _toggleMobileSearch();
        },
        child: page,
      ),
    );
  }

  List<Widget> _selectionActions(List<Song> songs) {
    final allSelected = songs.every(
      (song) => _selectedKeys.contains(_keyOf(song)),
    );
    return [
      // Two explicit entries rather than one toggle: "全选 / 全不选" is what the
      // user asked for, and a single icon whose meaning flips is easy to
      // mis-tap. Each is disabled when it would do nothing.
      IconButton(
        icon: const Icon(Icons.select_all),
        tooltip: context.l10n.librarySelectAll,
        onPressed: _busy || allSelected ? null : () => _selectAll(songs),
      ),
      IconButton(
        icon: const Icon(Icons.deselect),
        tooltip: context.l10n.librarySelectNone,
        onPressed: _busy || _selectedKeys.isEmpty ? null : _selectNone,
      ),
      IconButton(
        icon: const Icon(Icons.download_outlined),
        tooltip: '批量下载',
        onPressed: _busy || _selectedKeys.isEmpty
            ? null
            : () => unawaited(_batchDownload()),
      ),
      IconButton(
        icon: const Icon(Icons.playlist_add),
        tooltip: '批量加入歌单',
        onPressed: _busy || _selectedKeys.isEmpty
            ? null
            : () => unawaited(_batchAddToPlaylist()),
      ),
      // Available for platform playlists too. It used to be local-only, which is
      // exactly why songs could not be removed from a platform playlist at all.
      // The platform path reports "unsupported" honestly when the platform has no
      // such operation, instead of offering nothing.
      IconButton(
        icon: const Icon(Icons.remove_circle_outline),
        tooltip: '批量移出',
        onPressed: _busy || _selectedKeys.isEmpty
            ? null
            : () => unawaited(_batchRemove()),
      ),
    ];
  }

  Widget _buildBody(List<Song> songs, {List<int>? matches}) {
    if (_loading) {
      return const AsyncStateView.loading();
    }
    if (_error case final VideoFailure failure when songs.isNotEmpty) {
      return Column(
        children: [
          ListTile(
            title: Text(
              IkLibraryRevisionStrings.partiallyLoaded(
                songs.length,
                failure.message,
              ),
            ),
            trailing: TextButton(
              onPressed: _load,
              child: Text(context.l10n.commonRetry),
            ),
          ),
          Expanded(child: _songList(songs, matches: matches)),
        ],
      );
    }
    if (_error != null) {
      return AsyncStateView.error(
        title: '加载歌单失败',
        message: _error is VideoFailure
            ? (_error as VideoFailure).message
            : _error is ApiException
            ? (_error as ApiException).message
            : null,
        onRetry: () => unawaited(_load()),
      );
    }
    if (songs.isEmpty) {
      if (widget.desktopTable) {
        return Column(
          children: [
            _header(songs),
            const Expanded(
              child: AsyncStateView.empty(title: IkPlaylistTableStrings.empty),
            ),
          ],
        );
      }
      return const AsyncStateView.empty(title: '歌单暂无歌曲');
    }

    return _songList(songs, matches: matches);
  }

  Widget _songList(List<Song> songs, {List<int>? matches}) {
    return AppScrollbar(
      builder: (controller) {
        // Drag-to-reorder only where it can be persisted, and never while the
        // rows are checkboxes (dragging a selected row is ambiguous).
        if (_isLocalPlaylist && !_selectionMode && matches == null) {
          return ReorderableListView.builder(
            scrollController: controller,
            header: widget.desktopTable
                ? _desktopHeader(songs)
                : _header(songs),
            buildDefaultDragHandles: false,
            itemCount: songs.length,
            proxyDecorator: (child, index, animation) =>
                Material(elevation: 4, color: Colors.transparent, child: child),
            // `onReorderItem` (not the deprecated `onReorder`): it already
            // adjusts `newIndex` for the item that was removed at `oldIndex`,
            // so [_onReorder] must not apply the classic `-1` correction again.
            onReorderItem: (oldIndex, newIndex) =>
                unawaited(_onReorder(songs, oldIndex, newIndex)),
            itemBuilder: (context, index) => widget.desktopTable
                ? _desktopSongRow(
                    songs[index],
                    index,
                    key: ValueKey('reorder-${_keyOf(songs[index])}-$index'),
                    dragHandleIndex: index,
                  )
                : _songTile(
                    songs[index],
                    index,
                    key: ValueKey('reorder-${_keyOf(songs[index])}-$index'),
                    dragHandleIndex: index,
                  ),
          );
        }
        return ListView.builder(
          controller: controller,
          // +1 keeps the header in the same place in both modes.
          itemCount: matches?.isEmpty == true
              ? 2
              : (matches?.length ?? songs.length) + 1,
          itemBuilder: (context, index) {
            if (index == 0) {
              return widget.desktopTable
                  ? _desktopHeader(songs, filtered: matches != null)
                  : _header(songs, matchCount: matches?.length);
            }
            if (matches?.isEmpty == true) {
              return const Padding(
                padding: EdgeInsets.all(24),
                child: Center(child: Text(IkTrackFilterField.noMatches)),
              );
            }
            final songIndex = matches?[index - 1] ?? index - 1;
            return widget.desktopTable
                ? _desktopSongRow(songs[songIndex], songIndex)
                : _songTile(songs[songIndex], songIndex);
          },
        );
      },
    );
  }

  Widget _header(List<Song> songs, {int? matchCount}) {
    return _PlaylistHeader(
      platform: widget.platform,
      name: widget.playlistName,
      coverUrl:
          widget.coverUrl ?? (songs.isNotEmpty ? songs.first.coverUrl : null),
      artwork:
          widget.desktopTable || IkMobileScope.of(context)?.refinedPages == true
          ? PlaylistArtwork(
              playlist: Playlist(
                id: widget.playlistId,
                name: widget.playlistName,
                platform: widget.platform,
                coverUrl: widget.coverUrl,
                songCount: songs.length,
              ),
              firstSong: songs.firstOrNull,
              size: 96,
              radius: 8,
            )
          : null,
      songCount: songs.length,
      matchCount: matchCount,
      isLoading: false,
      onPlayAll: songs.isEmpty ? null : () => _playSongs(songs, 0),
      horizontalPadding: widget.desktopTable && _unifiedRows ? 24 : 20,
      filter:
          songs.isNotEmpty &&
              widget.desktopTable &&
              IkSongTableScope.trackFilteringEnabled(context)
          ? IkTrackFilterField(
              key: _trackFilterKey,
              query: _trackQuery,
              onChanged: _setTrackQuery,
            )
          : null,
    );
  }

  double _desktopActionWidth(bool compact) =>
      (compact ? 40.0 : 48.0) *
      (IkSongTableScope.desktopTrackInteractionEnabled(context) ? 3 : 2);

  Widget _desktopHeader(List<Song> songs, {bool filtered = false}) => Column(
    children: [
      _header(songs),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 24),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
            final unified = _unifiedRows;
            final available = constraints.maxWidth / scale;
            if (!unified && available < 760) {
              return const SizedBox.shrink();
            }
            return Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: DefaultTextStyle(
                style: Theme.of(context).textTheme.bodySmall!,
                child: Row(
                  children: [
                    if (!unified)
                      const SizedBox(width: 40, child: Text('#'))
                    else if (_selectionMode || (_isLocalPlaylist && !filtered))
                      const SizedBox(width: 40),
                    const Expanded(
                      flex: 5,
                      child: Text(IkAlignmentStrings.song),
                    ),
                    if (!unified || available >= 560)
                      const Expanded(
                        flex: 3,
                        child: Text(IkPlaylistTableStrings.artist),
                      ),
                    if (!unified || available >= 760)
                      const Expanded(
                        flex: 3,
                        child: Text(IkAlignmentStrings.album),
                      ),
                    if (unified && available >= 900)
                      SizedBox(
                        width: 80 * scale,
                        child: const Text(IkAlignmentStrings.source),
                      ),
                    if (!unified || available >= 460)
                      SizedBox(
                        width: 64 * scale,
                        child: const Text(IkAlignmentStrings.duration),
                      ),
                    SizedBox(
                      width: _desktopActionWidth(unified && available < 420),
                      child: _selectionMode
                          ? null
                          : const Center(
                              child: Text(IkAlignmentStrings.actions),
                            ),
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    ],
  );

  Widget _desktopSongRow(
    Song song,
    int index, {
    Key? key,
    int? dragHandleIndex,
  }) {
    final doubleClick = IkSongTableScope.desktopTrackInteractionEnabled(
      context,
    );
    final queue = _songsOrEmpty;
    void play() => _playSongs(queue, index);
    final content = LayoutBuilder(
      builder: (context, constraints) {
        final colors = Theme.of(context).colorScheme;
        final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
        final available = constraints.maxWidth / scale;
        final unified = _unifiedRows;
        final wide = available >= 760;
        final showArtist = unified ? available >= 560 : wide;
        final showSource = unified && available >= 900;
        final compact = unified && available < 420;
        final actionWidth = _desktopActionWidth(compact);
        final actionStyle = compact
            ? IconButton.styleFrom(
                minimumSize: const Size.square(40),
                maximumSize: const Size.square(40),
                padding: const EdgeInsets.all(8),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              )
            : null;
        final selected = _selectedKeys.contains(_keyOf(song));
        final currentSong = ref.read(playerProvider).currentSong;
        final playing =
            currentSong != null && _keyOf(currentSong) == _keyOf(song);
        final duration = song.duration.inSeconds;
        final durationLabel = duration <= 0
            ? IkAlignmentStrings.unknownDuration
            : '${duration ~/ 60}:${(duration % 60).toString().padLeft(2, '0')}';
        final songCover = song.coverUrl?.trim();
        final coverUrl = songCover != null && songCover.isNotEmpty
            ? songCover
            : song.album?.coverUrl?.trim();
        final leading = SizedBox(
          width: 40,
          child: Center(
            child: _selectionMode
                ? Checkbox(
                    value: selected,
                    onChanged: (_) => _toggleSelection(song),
                  )
                : dragHandleIndex != null
                ? ReorderableDragStartListener(
                    index: dragHandleIndex,
                    child: Icon(
                      Icons.drag_handle,
                      size: 20,
                      color: colors.onSurfaceVariant,
                      semanticLabel: IkPlaylistTableStrings.reorder,
                    ),
                  )
                : Text(
                    '${index + 1}'.padLeft(2, '0'),
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
          ),
        );
        final download = song.platform == PlatformType.local
            ? null
            : DownloadButton(song: song, size: 22);
        final actions = _selectionMode
            ? SizedBox(width: actionWidth)
            : SizedBox(
                width: actionWidth,
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    if (doubleClick) ...[
                      SizedBox(
                        width: actionWidth / 3,
                        child: IconButton(
                          style: actionStyle,
                          tooltip: VideoStrings.play,
                          onPressed: play,
                          icon: Icon(
                            playing
                                ? Icons.graphic_eq_rounded
                                : Icons.play_arrow_rounded,
                            size: 21,
                          ),
                        ),
                      ),
                      SizedBox(
                        width: actionWidth / 3,
                        child: download == null
                            ? null
                            : Center(child: download),
                      ),
                    ] else
                      ?download,
                    SizedBox(
                      width: doubleClick ? actionWidth / 3 : null,
                      child: Builder(
                        builder: (buttonContext) => IconButton(
                          style: actionStyle,
                          icon: const Icon(Icons.more_horiz, size: 20),
                          tooltip: IkPlaylistTableStrings.songActions,
                          onPressed: () => unawaited(
                            _openDesktopSongMenu(buttonContext, song),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              );
        return GestureDetector(
          behavior: HitTestBehavior.translucent,
          onSecondaryTapDown: (details) => unawaited(
            _openDesktopSongMenu(
              context,
              song,
              position: details.globalPosition,
            ),
          ),
          child: Material(
            color: _selectionMode && selected
                ? colors.primaryContainer.withValues(alpha: .4)
                : playing
                ? colors.primary.withValues(alpha: .07)
                : Colors.transparent,
            child: InkWell(
              onTap: _selectionMode
                  ? () => _toggleSelection(song)
                  : doubleClick
                  ? null
                  : play,
              onDoubleTap: doubleClick && !_selectionMode ? play : null,
              onLongPress: _selectionMode ? null : () => _enterSelection(song),
              child: Container(
                padding: const EdgeInsets.symmetric(vertical: 10),
                decoration: BoxDecoration(
                  border: Border(
                    bottom: BorderSide(
                      color: colors.outlineVariant.withValues(alpha: .7),
                    ),
                  ),
                ),
                child: Row(
                  children: [
                    if (!unified || _selectionMode || dragHandleIndex != null)
                      leading,
                    Expanded(
                      flex: 5,
                      child: Row(
                        children: [
                          VideoCover(
                            url: coverUrl,
                            size: unified || wide ? 40 : 32,
                            radius: 7,
                            neteaseImageCompatibility: true,
                          ),
                          SizedBox(
                            width: (unified && !compact) || wide ? 12 : 8,
                          ),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  song.name,
                                  maxLines: compact ? 2 : 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 14,
                                    fontWeight: FontWeight.w500,
                                    color: playing ? colors.primary : null,
                                  ),
                                ),
                                if (!showArtist) ...[
                                  const SizedBox(height: 3),
                                  Text(
                                    song.artistNames,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: Theme.of(context)
                                        .textTheme
                                        .bodySmall,
                                  ),
                                ],
                                if (unified && !showSource && !showArtist)
                                  Text(
                                    videoPlatformLabel(song.platform),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: Theme.of(context)
                                        .textTheme
                                        .labelSmall,
                                  ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 12),
                        ],
                      ),
                    ),
                    if (showArtist)
                      Expanded(
                        flex: 3,
                        child: Padding(
                          padding: const EdgeInsets.only(right: 12),
                          child: Text(
                            song.artistNames,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                        ),
                      ),
                    if (wide)
                      Expanded(
                        flex: 3,
                        child: Padding(
                          padding: const EdgeInsets.only(right: 12),
                          child: Text(
                            song.album?.name ?? '',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                        ),
                      ),
                    if (showSource)
                      SizedBox(
                        width: 80 * scale,
                        child: Text(
                          videoPlatformLabel(song.platform),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ),
                    if (unified ? available >= 460 : wide)
                      SizedBox(
                        width: 64 * scale,
                        child: Text(
                          durationLabel,
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ),
                    actions,
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
    return Padding(
      key: key ?? ValueKey(_keyOf(song)),
      padding: const EdgeInsets.symmetric(horizontal: 24),
      child: doubleClick && !_selectionMode
          ? SongMenuPlayback(onPlay: play, child: content)
          : content,
    );
  }

  Widget _songTile(Song song, int index, {Key? key, int? dragHandleIndex}) {
    final cs = Theme.of(context).colorScheme;
    final matchSubtitle = ikTrackAlbumMatchSubtitle(song, _trackQuery);
    final selected = _selectedKeys.contains(_keyOf(song));
    final refinedMenu =
        !_selectionMode && IkMobileScope.of(context)?.refinedPages == true;
    final tileKey = key ?? ValueKey(_keyOf(song));
    void play() => _playSongs(_songsOrEmpty, index);

    if (refinedMenu) {
      return SongMenuPlayback(
        key: tileKey,
        onPlay: play,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: IkMobileSongRow.forPlaylist(
            song: song,
            matchSubtitle: matchSubtitle,
            playing: ref.read(playerProvider).currentSong == song,
            onPlay: play,
            onLongPress: () => _enterSelection(song),
            onMore: (buttonContext) =>
                unawaited(_openContextualSongMenu(buttonContext, song)),
            leading: dragHandleIndex == null
                ? null
                : ReorderableDragStartListener(
                    index: dragHandleIndex,
                    child: Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: Icon(
                        Icons.drag_handle,
                        size: 20,
                        color: cs.outline,
                        semanticLabel: IkPlaylistTableStrings.reorder,
                      ),
                    ),
                  ),
            primaryAction: song.platform == PlatformType.local
                ? null
                : DownloadButton(song: song, size: 22),
          ),
        ),
      );
    }

    return ListTile(
      key: tileKey,
      selected: _selectionMode && selected,
      selectedTileColor: cs.primaryContainer.withValues(alpha: 0.4),
      leading: SizedBox(
        width: 40,
        child: Center(
          child: _selectionMode
              ? Checkbox(
                  value: selected,
                  onChanged: (_) => _toggleSelection(song),
                )
              : dragHandleIndex != null
              ? ReorderableDragStartListener(
                  index: dragHandleIndex,
                  child: Icon(
                    Icons.drag_handle,
                    size: 20,
                    color: cs.outline,
                    semanticLabel: IkPlaylistTableStrings.reorder,
                  ),
                )
              : Text(
                  '${index + 1}',
                  style: TextStyle(color: cs.outline, fontSize: 13),
                ),
        ),
      ),
      title: Text(song.name, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: Text(
        matchSubtitle ?? song.artistNames,
        maxLines: matchSubtitle == null ? 1 : 2,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(color: cs.outline, fontSize: 13),
      ),
      trailing: _selectionMode
          ? null
          : Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (song.platform != PlatformType.local)
                  DownloadButton(song: song, size: 22),
                if (ContextualActionTheme.isEnabled(context))
                  Builder(
                    builder: (buttonContext) => IconButton(
                      icon: const Icon(Icons.more_vert, size: 20),
                      tooltip: '歌曲操作',
                      onPressed: () => unawaited(
                        _openContextualSongMenu(buttonContext, song),
                      ),
                    ),
                  )
                else
                  Builder(
                    builder: (buttonContext) => IconButton(
                      icon: const Icon(Icons.more_vert, size: 20),
                      tooltip: '歌曲操作',
                      onPressed: () =>
                          unawaited(_openSongMenu(buttonContext, song)),
                    ),
                  ),
              ],
            ),
      onTap: _selectionMode ? () => _toggleSelection(song) : play,
      // Long-press selects; the action menu lives on the ⋮ button, so the two
      // gestures stay unambiguous.
      onLongPress: _selectionMode ? null : () => _enterSelection(song),
    );
  }
}

/// Picks the playlist a batch should be added to: this app's own playlists
/// always, plus the current platform's when the account is signed in.
class _PlaylistTargetSheet extends ConsumerStatefulWidget {
  const _PlaylistTargetSheet({required this.platform, required this.songCount});

  final PlatformType platform;
  final int songCount;

  @override
  ConsumerState<_PlaylistTargetSheet> createState() =>
      _PlaylistTargetSheetState();
}

class _PlaylistTargetSheetState extends ConsumerState<_PlaylistTargetSheet> {
  late final Future<List<Playlist>> _remoteFuture = _loadRemotePlaylists();

  /// The platform's own playlists, when the account is signed in.
  ///
  /// The app's own playlists are **watched** from the provider state instead of
  /// being fetched here: `MyPlaylistsNotifier.load()` mutates the provider, and
  /// Riverpod forbids a provider mutation while the widget tree is building —
  /// which is exactly when `initState` runs.
  Future<List<Playlist>> _loadRemotePlaylists() async {
    if (widget.platform == PlatformType.local) return const <Playlist>[];
    try {
      final platform = PlatformRegistry.get(widget.platform);
      if (!platform.isLoggedIn) return const <Playlist>[];
      return await platform.getUserPlaylists().timeout(
        const Duration(seconds: 8),
      );
    } catch (_) {
      return const <Playlist>[];
    }
  }

  @override
  Widget build(BuildContext context) {
    final local = ref.watch(myPlaylistsProvider).playlists;
    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.7,
        ),
        child: FutureBuilder<List<Playlist>>(
          future: _remoteFuture,
          builder: (context, snapshot) {
            final playlists = <Playlist>[...local, ...?snapshot.data];
            final stillLoading =
                playlists.isEmpty &&
                snapshot.connectionState == ConnectionState.waiting;
            return Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                ListTile(
                  leading: const Icon(Icons.playlist_add),
                  title: Text('把 ${widget.songCount} 首加入歌单'),
                  trailing: IconButton(
                    icon: const Icon(Icons.close),
                    tooltip: '关闭',
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ),
                if (stillLoading)
                  const Padding(
                    padding: EdgeInsets.all(24),
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                else if (playlists.isEmpty)
                  // 空态走共享视图：原来的 `Text(style: color: outline)` 正是
                  // 契约点名的「用边框色当正文色」问题（M-73）。高度固定，
                  // 因为这是底部弹窗里的区块空态，不该撑满 70% 的弹窗。
                  const SizedBox(
                    height: 180,
                    child: AsyncStateView.empty(title: '暂无可编辑歌单，或当前平台暂不支持'),
                  )
                else
                  Flexible(
                    child: AppScrollbar(
                      builder: (controller) => ListView.builder(
                        controller: controller,
                        shrinkWrap: playlists.length < 6,
                        itemCount: playlists.length,
                        itemBuilder: (context, index) {
                          final playlist = playlists[index];
                          return ListTile(
                            leading: const Icon(Icons.queue_music),
                            title: Text(
                              playlist.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            subtitle: Text(
                              playlist.platform == PlatformType.local
                                  ? '我的歌单 · ${playlist.songCount} 首'
                                  : '${playlist.platform.displayName} · ${playlist.songCount} 首',
                            ),
                            onTap: () => Navigator.of(context).pop(playlist),
                          );
                        },
                      ),
                    ),
                  ),
                const SizedBox(height: 8),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _PlaylistHeader extends StatelessWidget {
  final PlatformType platform;
  final String name;
  final String? coverUrl;
  final int songCount;
  final int? matchCount;
  final bool isLoading;
  final VoidCallback? onPlayAll;
  final Widget? artwork;
  final double horizontalPadding;
  final Widget? filter;

  const _PlaylistHeader({
    required this.platform,
    required this.name,
    required this.coverUrl,
    required this.songCount,
    this.matchCount,
    required this.isLoading,
    required this.onPlayAll,
    this.artwork,
    this.horizontalPadding = 20,
    this.filter,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final count = matchCount == null
        ? '$songCount'
        : '$matchCount / $songCount';
    return Padding(
      padding: EdgeInsets.fromLTRB(
        horizontalPadding,
        16,
        horizontalPadding,
        20,
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final inlineFilter =
              constraints.maxWidth >=
              700 * MediaQuery.textScalerOf(context).scale(14) / 14;
          final play = FilledButton.icon(
            onPressed: onPlayAll,
            icon: const Icon(Icons.play_arrow),
            label: const Text('播放全部'),
          );
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  artwork ??
                      ClipRRect(
                        borderRadius: BorderRadius.circular(8),
                        child: coverUrl != null && coverUrl!.isNotEmpty
                            ? CachedNetworkImage(
                                imageUrl: coverUrl!,
                                width: 96,
                                height: 96,
                                fit: BoxFit.cover,
                                memCacheWidth: 192,
                                placeholder: (_, _) => _CoverPlaceholder(
                                  color: cs.primaryContainer,
                                ),
                                errorWidget: (_, _, _) => _CoverPlaceholder(
                                  color: cs.primaryContainer,
                                ),
                              )
                            : _CoverPlaceholder(color: cs.primaryContainer),
                      ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          name.isEmpty ? '未命名歌单' : name,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 20,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          '${platform.displayName} · ${isLoading ? '加载中' : '$count 首'}',
                          style: TextStyle(color: cs.outline),
                        ),
                        const SizedBox(height: 12),
                        if (filter != null && inlineFilter)
                          Row(
                            children: [
                              play,
                              const SizedBox(width: 16),
                              Expanded(
                                child: Align(
                                  alignment: Alignment.centerRight,
                                  child: filter!,
                                ),
                              ),
                            ],
                          )
                        else
                          play,
                      ],
                    ),
                  ),
                ],
              ),
              if (filter != null && !inlineFilter) ...[
                const SizedBox(height: 12),
                Align(alignment: Alignment.centerRight, child: filter!),
              ],
            ],
          );
        },
      ),
    );
  }
}

class _CoverPlaceholder extends StatelessWidget {
  final Color color;

  const _CoverPlaceholder({required this.color});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 96,
      height: 96,
      color: color,
      child: const Icon(Icons.queue_music),
    );
  }
}
