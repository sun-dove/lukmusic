import '../../l10n/ik_library_revision_strings.dart';

import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/share/song_actions.dart';
import '../../core/widgets/song_actions_sheet.dart';
import '../../features/library/presentation/providers/likes_provider.dart';
import '../../features/player/presentation/providers/player_provider.dart';
import '../../l10n/ik_alignment_strings.dart';
import '../../l10n/ik_playlist_table_strings.dart';
import '../../l10n/ik_strings.dart';
import '../../l10n/video_strings.dart';
import '../../models/platform_type.dart';
import '../../models/song.dart';
import '../ui/catalog_pages.dart';
import '../ui/video_shell.dart';
import '../ui/video_theme.dart';
import 'ik_glass.dart';
import 'mobile/ik_mobile_scope.dart';

class IkSongTableScope extends InheritedWidget {
  const IkSongTableScope({
    super.key,
    this.enabled = true,
    this.desktopTrackInteraction = false,
    this.onDownload,
    this.onMenu,
    this.onMenuWithExtras,
    this.onArtist,
    this.onAlbum,
    required super.child,
  });

  final bool enabled;
  final bool desktopTrackInteraction;
  final ValueChanged<Song>? onDownload;
  final Future<void> Function(BuildContext, Song, Offset?)? onMenu;
  final Future<void> Function(
    BuildContext,
    Song,
    Offset?,
    List<SongMenuExtraAction>,
  )?
  onMenuWithExtras;
  final void Function(BuildContext, Song, String)? onArtist;
  final void Function(BuildContext, Song, String)? onAlbum;

  static IkSongTableScope? of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<IkSongTableScope>();

  static bool isEnabled(BuildContext context) => of(context)?.enabled ?? false;

  static bool desktopTrackInteractionEnabled(BuildContext context) =>
      of(context)?.desktopTrackInteraction == true &&
      !IkMobileScope.isEnabled(context);

  static bool trackFilteringEnabled(BuildContext context) =>
      desktopTrackInteractionEnabled(context) ||
      IkMobileScope.of(context)?.refinedPages == true;

  @override
  bool updateShouldNotify(IkSongTableScope oldWidget) =>
      enabled != oldWidget.enabled ||
      desktopTrackInteraction != oldWidget.desktopTrackInteraction ||
      onDownload != oldWidget.onDownload ||
      onMenu != oldWidget.onMenu ||
      onMenuWithExtras != oldWidget.onMenuWithExtras ||
      onArtist != oldWidget.onArtist ||
      onAlbum != oldWidget.onAlbum;
}

bool ikTrackMatches(Song song, String normalizedQuery) =>
    song.name.toLowerCase().contains(normalizedQuery) ||
    song.artistNames.toLowerCase().contains(normalizedQuery) ||
    (song.album?.name.toLowerCase().contains(normalizedQuery) ?? false);

String? ikTrackAlbumMatchSubtitle(Song song, String query) {
  final term = query.trim().toLowerCase();
  final album = song.album?.name;
  if (term.isEmpty || album == null || !album.toLowerCase().contains(term)) {
    return null;
  }
  final artists = song.artistNames;
  if (song.name.toLowerCase().contains(term) ||
      artists.toLowerCase().contains(term)) {
    return null;
  }
  return artists.isEmpty ? '《$album》' : '《$album》 · $artists';
}

class IkTrackQueryScope extends InheritedWidget {
  IkTrackQueryScope({
    super.key,
    required String query,
    bool splitWords = false,
    required super.child,
  }) : _terms = splitWords ? query.trim().split(RegExp(r'\s+')) : [query];

  final List<String> _terms;

  static String? albumSubtitle(BuildContext context, Song song) {
    final scope = context
        .dependOnInheritedWidgetOfExactType<IkTrackQueryScope>();
    if (scope == null) return null;
    for (final term in scope._terms) {
      final subtitle = ikTrackAlbumMatchSubtitle(song, term);
      if (subtitle != null) return subtitle;
    }
    return null;
  }

  @override
  bool updateShouldNotify(IkTrackQueryScope oldWidget) =>
      !listEquals(_terms, oldWidget._terms);
}

class IkMobileCollapsibleTrackSearch extends StatefulWidget {
  const IkMobileCollapsibleTrackSearch({
    super.key,
    required this.query,
    required this.onChanged,
    required this.child,
    this.trailing,
    this.hintText,
    this.resultCount,
  });

  final String query;
  final ValueChanged<String> onChanged;
  final Widget child;
  final Widget? trailing;
  final String? hintText;
  final Widget? resultCount;

  @override
  State<IkMobileCollapsibleTrackSearch> createState() =>
      _IkMobileCollapsibleTrackSearchState();
}

class _IkMobileCollapsibleTrackSearchState
    extends State<IkMobileCollapsibleTrackSearch> {
  late final _controller = TextEditingController(text: widget.query);
  final _focus = FocusNode();
  late bool _open = widget.query.isNotEmpty;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!Visibility.of(context) && _open) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && !Visibility.of(context) && _open) _close();
      });
    }
  }

  @override
  void didUpdateWidget(IkMobileCollapsibleTrackSearch oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.query != widget.query && _controller.text != widget.query) {
      _controller.text = widget.query;
      if (widget.query.isNotEmpty) _open = true;
    }
  }

  @override
  void dispose() {
    _focus.dispose();
    _controller.dispose();
    super.dispose();
  }

  void _openSearch() {
    setState(() => _open = true);
    _focus.requestFocus();
  }

  void _close() {
    _focus.unfocus();
    _controller.clear();
    setState(() => _open = false);
    if (widget.query.isNotEmpty) widget.onChanged('');
  }

  Widget _backButton(BuildContext context) {
    const tooltip = '收起搜索';
    final button = IconButton(
      tooltip: tooltip,
      onPressed: _close,
      icon: const BackButtonIcon(),
    );
    if (!Visibility.of(context) ||
        !TickerMode.valuesOf(context).enabled ||
        ModalRoute.isCurrentOf(context) != true) {
      return button;
    }
    // 最近播放和外层导航共用路由，优先消费本次返回，避免同时离页。
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _close();
      },
      child: Router.maybeOf(context)?.backButtonDispatcher == null
          ? button
          : BackButtonListener(
              onBackButtonPressed: () async {
                _close();
                return true;
              },
              child: button,
            ),
    );
  }

  @override
  Widget build(BuildContext context) => Row(
    children: [
      if (_open) ...[
        _backButton(context),
        Expanded(
          child: IkMobileTrackSearchField(
            controller: _controller,
            focusNode: _focus,
            onChanged: widget.onChanged,
            hintText: widget.hintText ?? IkStrings.searchHint,
          ),
        ),
        if (widget.resultCount != null)
          ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: MediaQuery.sizeOf(context).width * .35,
            ),
            child: Padding(
              padding: const EdgeInsets.only(left: 8),
              child: widget.resultCount,
            ),
          ),
      ] else ...[
        Expanded(child: widget.child),
        IconButton(
          tooltip: widget.hintText ?? IkLibraryRevisionStrings.pageSearch,
          onPressed: _openSearch,
          icon: const Icon(Icons.search),
        ),
      ],
      ?widget.trailing,
    ],
  );
}

class IkMobileTrackSearchField extends StatelessWidget {
  const IkMobileTrackSearchField({
    super.key,
    required this.controller,
    required this.onChanged,
    this.focusNode,
    this.hintText = IkStrings.searchHint,
  });

  final TextEditingController controller;
  final FocusNode? focusNode;
  final ValueChanged<String> onChanged;
  final String hintText;

  @override
  Widget build(BuildContext context) => TextField(
    controller: controller,
    focusNode: focusNode,
    autofocus: focusNode == null,
    textAlignVertical: TextAlignVertical.center,
    textInputAction: TextInputAction.search,
    onChanged: onChanged,
    style: Theme.of(context).textTheme.bodyMedium,
    decoration: InputDecoration(
      isDense: true,
      contentPadding: EdgeInsets.zero,
      hintText: hintText,
      suffixIconConstraints: const BoxConstraints(
        minHeight: kMinInteractiveDimension,
      ),
      suffixIcon: controller.text.isEmpty
          ? const SizedBox.shrink()
          : IconButton(
              tooltip: IkLibraryRevisionStrings.clearFilter,
              icon: const Icon(Icons.clear, size: 18),
              onPressed: () {
                controller.clear();
                onChanged('');
              },
            ),
    ),
  );
}

/// 保留原始序号，让播放、批量操作和榜单名次都能对应完整歌单。
List<int>? ikMatchingTrackIndices(List<Song> songs, String query) {
  final term = query.trim().toLowerCase();
  if (term.isEmpty) return null;
  return [
    for (var i = 0; i < songs.length; i++)
      if (ikTrackMatches(songs[i], term)) i,
  ];
}

class IkTrackFilterField extends StatefulWidget {
  const IkTrackFilterField({
    super.key,
    required this.query,
    required this.onChanged,
    this.hintText,
  });

  static const noMatches = IkLibraryRevisionStrings.noPageMatches;
  final String query;
  final String? hintText;
  final ValueChanged<String> onChanged;

  @override
  State<IkTrackFilterField> createState() => _IkTrackFilterFieldState();
}

class _IkTrackFilterFieldState extends State<IkTrackFilterField> {
  late final _controller = TextEditingController(text: widget.query);

  @override
  void didUpdateWidget(IkTrackFilterField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.query != widget.query && _controller.text != widget.query) {
      _controller.text = widget.query;
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SizedBox(
    width: IkMobileScope.of(context)?.refinedPages == true
        ? double.infinity
        : 304,
    child: TextField(
      controller: _controller,
      onChanged: widget.onChanged,
      style: Theme.of(context).textTheme.bodyMedium,
      decoration: InputDecoration(
        isDense: true,
        hintText: widget.hintText ?? IkLibraryRevisionStrings.pageSearch,
        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
        prefixIcon: const Icon(Icons.search, size: 18),
        prefixIconConstraints: const BoxConstraints(minWidth: 36),
        suffixIconConstraints: const BoxConstraints(
          minWidth: 32,
          minHeight: 32,
        ),
        suffixIcon: _controller.text.isEmpty
            ? null
            : IconButton(
                tooltip: IkLibraryRevisionStrings.clearFilter,
                padding: EdgeInsets.zero,
                icon: const Icon(Icons.close, size: 16),
                onPressed: () {
                  _controller.clear();
                  widget.onChanged('');
                },
              ),
      ),
    ),
  );
}

class IkFilterableTrackList extends StatefulWidget {
  const IkFilterableTrackList({
    super.key,
    required this.songs,
    required this.builder,
    this.enableFilter = true,
  });

  final List<Song> songs;
  final Widget Function(List<int>? matches) builder;
  final bool enableFilter;

  @override
  State<IkFilterableTrackList> createState() => _IkFilterableTrackListState();
}

/// 发现页把输入框和表头放在同一个滚动区内，已有的平台操作和加载提示保持可见。
class IkTrackTableSliver extends StatefulWidget {
  const IkTrackTableSliver({
    super.key,
    required this.songs,
    required this.rowBuilder,
    this.inset = 16,
    this.filterLeading,
    this.enableFilter = true,
  }) : _mobileLibrary = false;

  const IkTrackTableSliver.mobileLibrary({
    super.key,
    required this.songs,
    required this.rowBuilder,
    required Widget controls,
    this.inset = 16,
  }) : filterLeading = controls,
       enableFilter = true,
       _mobileLibrary = true;

  final List<Song> songs;
  final IndexedWidgetBuilder rowBuilder;
  final double inset;
  final Widget? filterLeading;
  final bool enableFilter;
  final bool _mobileLibrary;

  @override
  State<IkTrackTableSliver> createState() => _IkTrackTableSliverState();
}

class _IkTrackTableSliverState extends State<IkTrackTableSliver> {
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final filterTracks =
        widget.enableFilter && IkSongTableScope.trackFilteringEnabled(context);
    final matches = filterTracks
        ? ikMatchingTrackIndices(widget.songs, _query)
        : null;
    void changeQuery(String value) => setState(() => _query = value);
    final filter = IkTrackFilterField(query: _query, onChanged: changeQuery);
    final content = SliverPadding(
      padding: EdgeInsets.symmetric(horizontal: widget.inset),
      sliver: SliverMainAxisGroup(
        slivers: [
          if (filterTracks)
            SliverToBoxAdapter(
              child: widget._mobileLibrary
                  ? IkMobileCollapsibleTrackSearch(
                      query: _query,
                      onChanged: changeQuery,
                      resultCount: matches == null
                          ? null
                          : Text(
                              '${matches.length} / ${widget.songs.length} 首',
                              style: Theme.of(context).textTheme.bodySmall,
                            ),
                      child: widget.filterLeading!,
                    )
                  : widget.filterLeading == null
                  ? Align(alignment: Alignment.centerRight, child: filter)
                  : Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: SizedBox(
                        width: double.infinity,
                        child: Wrap(
                          alignment: WrapAlignment.spaceBetween,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          spacing: 24,
                          runSpacing: 12,
                          children: [widget.filterLeading!, filter],
                        ),
                      ),
                    ),
            ),
          if (matches?.isEmpty == true)
            const SliverToBoxAdapter(
              child: Padding(
                padding: EdgeInsets.symmetric(vertical: 24),
                child: Center(child: Text(IkTrackFilterField.noMatches)),
              ),
            )
          else ...[
            const SliverToBoxAdapter(child: IkSongTableHeader()),
            SliverList.builder(
              itemCount: matches?.length ?? widget.songs.length,
              itemBuilder: (context, index) =>
                  widget.rowBuilder(context, matches?[index] ?? index),
            ),
          ],
        ],
      ),
    );
    return widget._mobileLibrary
        ? IkTrackQueryScope(query: _query, child: content)
        : content;
  }
}

class _IkFilterableTrackListState extends State<IkFilterableTrackList> {
  String _query = '';

  @override
  Widget build(BuildContext context) {
    if (!widget.enableFilter ||
        !IkSongTableScope.trackFilteringEnabled(context) ||
        widget.songs.isEmpty) {
      return widget.builder(null);
    }
    final matches = ikMatchingTrackIndices(widget.songs, _query);
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 6),
          child: Align(
            alignment: Alignment.centerRight,
            child: IkTrackFilterField(
              query: _query,
              onChanged: (value) => setState(() => _query = value),
            ),
          ),
        ),
        Expanded(
          child: matches?.isEmpty == true
              ? const Center(child: Text(IkTrackFilterField.noMatches))
              : widget.builder(matches),
        ),
      ],
    );
  }
}

/// 新工作区的响应式歌曲列；原 IkSongTile 契约与默认布局保持。
class IkSongTableHeader extends StatelessWidget {
  const IkSongTableHeader({super.key});
  @override
  Widget build(BuildContext context) => IkMobileScope.isEnabled(context)
      ? const SizedBox.shrink()
      : _SongColumns(
          builder: (layout) => Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: DefaultTextStyle(
              style: Theme.of(context).textTheme.bodySmall!,
              child: Row(
                children: [
                  if (layout.number)
                    const SizedBox(width: 30, child: Text('#')),
                  const Expanded(flex: 5, child: Text(IkAlignmentStrings.song)),
                  if (layout.artist)
                    const Expanded(
                      flex: 3,
                      child: Text(IkPlaylistTableStrings.artist),
                    ),
                  if (layout.album)
                    const Expanded(
                      flex: 3,
                      child: Text(IkAlignmentStrings.album),
                    ),
                  if (layout.source)
                    SizedBox(
                      width: layout.sourceWidth,
                      child: const Text(IkAlignmentStrings.source),
                    ),
                  if (layout.duration)
                    SizedBox(
                      width: layout.durationWidth,
                      child: const Text(IkAlignmentStrings.duration),
                    ),
                  SizedBox(
                    width: layout.actionWidth,
                    child: const Center(
                      child: Text(IkAlignmentStrings.actions),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
}

class IkSongTableRow extends StatelessWidget {
  const IkSongTableRow({
    super.key,
    required this.song,
    required this.index,
    required this.onPlay,
    required this.onMore,
    this.onMoreWithContext,
    this.onMenu,
    this.onLike,
    this.playing = false,
    this.liked = false,
    this.detail,
    this.cover,
    this.primaryAction,
    this.leading,
  });
  final Song song;
  final int index;
  final VoidCallback onPlay, onMore;
  final ValueChanged<BuildContext>? onMoreWithContext;
  final Future<void> Function(BuildContext, Offset?)? onMenu;
  final VoidCallback? onLike;
  final bool playing, liked;
  final String? detail;
  final Widget? cover, primaryAction, leading;

  @override
  Widget build(BuildContext context) {
    final scope = IkSongTableScope.of(context);
    final mobile = IkMobileScope.of(context);
    if (mobile != null) {
      final row = IkMobileSongRow.forPlaylist(
        song: song,
        onPlay: onPlay,
        playing: playing,
        leading: leading,
        matchSubtitle: IkTrackQueryScope.albumSubtitle(context, song),
        onMore: (menuContext) {
          if (onMenu != null) {
            onMenu!(menuContext, null);
          } else if (scope?.onMenu != null) {
            scope!.onMenu!(menuContext, song, null);
          } else if (onMoreWithContext != null) {
            onMoreWithContext!(menuContext);
          } else {
            onMore();
          }
        },
      );
      return mobile.refinedPages
          ? SongMenuPlayback(onPlay: onPlay, child: row)
          : row;
    }
    if (IkSongTableScope.desktopTrackInteractionEnabled(context)) {
      return SongMenuPlayback(
        onPlay: onPlay,
        child: Builder(builder: (rowContext) => _desktopRow(rowContext, scope)),
      );
    }
    return _desktopRow(context, scope);
  }

  Widget _desktopRow(BuildContext context, IkSongTableScope? scope) {
    if (scope?.enabled != true) return _buildRow(context, null);
    if (onMenu != null) return _buildRow(context, onMenu);
    if (scope?.onMenu != null) {
      return _buildRow(
        context,
        (menuContext, position) => scope!.onMenu!(menuContext, song, position),
      );
    }
    return Consumer(
      builder: (context, ref, child) =>
          _buildRow(context, (menuContext, position) async {
            await showSongActionsMenuAt(
              menuContext,
              ref,
              song: song,
              position: position,
              isLiked: ref.read(likesProvider).songs.contains(song),
              isLocal: song.platform == PlatformType.local,
            );
          }),
    );
  }

  Widget _buildRow(
    BuildContext context,
    Future<void> Function(BuildContext, Offset?)? openMenu,
  ) => _SongColumns(
    builder: (layout) {
      final colors = Theme.of(context).colorScheme;
      final doubleClick = IkSongTableScope.desktopTrackInteractionEnabled(
        context,
      );
      final number = index + 1;
      final seconds = song.duration.inSeconds;
      final duration = seconds <= 0
          ? IkAlignmentStrings.unknownDuration
          : '${seconds ~/ 60}:${(seconds % 60).toString().padLeft(2, '0')}';
      final download = IkSongTableScope.of(context)?.onDownload;
      final durationHover = ikReduceEffects(context)
          ? Duration.zero
          : const Duration(milliseconds: 200);
      return _TrackHover(
        builder: (context, hovered) {
          final reveal =
              hovered ||
              !doubleClick ||
              MediaQuery.accessibleNavigationOf(context);
          return Material(
            borderRadius: BorderRadius.circular(14),
            animationDuration: durationHover,
            color: hovered
                ? (colors.brightness == Brightness.dark
                      ? Colors.white.withValues(alpha: .06)
                      : const Color(0x0a0f172a))
                : playing
                ? colors.primary.withValues(alpha: .07)
                : Colors.transparent,
            child: InkWell(
              hoverColor: Colors.transparent,
              borderRadius: BorderRadius.circular(14),
              onTap: doubleClick ? null : onPlay,
              onDoubleTap: doubleClick ? onPlay : null,
              onSecondaryTapDown: openMenu == null
                  ? null
                  : (details) => openMenu(context, details.globalPosition),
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
                    ?leading,
                    if (layout.number)
                      SizedBox(
                        width: 30,
                        child: AnimatedSwitcher(
                          duration: durationHover,
                          transitionBuilder: (child, animation) =>
                              ScaleTransition(
                                scale: animation,
                                child: FadeTransition(
                                  opacity: animation,
                                  child: child,
                                ),
                              ),
                          child: doubleClick && (reveal || playing)
                              ? _TrackPlayButton(
                                  playing: playing,
                                  onPlay: onPlay,
                                )
                              : Text(
                                  '$number'.padLeft(2, '0'),
                                  style: Theme.of(context).textTheme.bodySmall
                                      ?.merge(ikFigures),
                                ),
                        ),
                      ),
                    Expanded(
                      flex: 5,
                      child: Row(
                        children: [
                          cover ??
                              VideoCover(
                                url: song.coverUrl,
                                size: 44,
                                radius: 10,
                              ),
                          SizedBox(width: layout.compact ? 8 : 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  song.name,
                                  maxLines: layout.compact ? 2 : 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 14,
                                    fontWeight: FontWeight.w500,
                                    color: playing
                                        ? VideoTheme.textAccent(context)
                                        : null,
                                  ),
                                ),
                                if (!layout.artist) ...[
                                  const SizedBox(height: 3),
                                  _artistText(context),
                                ],
                                if (!layout.source && !layout.artist)
                                  Text(
                                    videoPlatformLabel(song.platform),
                                    style: Theme.of(context)
                                        .textTheme
                                        .labelSmall,
                                  ),
                                if (detail != null)
                                  Text(
                                    detail!,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: Theme.of(context)
                                        .textTheme
                                        .bodySmall,
                                  ),
                              ],
                            ),
                          ),
                          SizedBox(width: layout.compact ? 8 : 12),
                        ],
                      ),
                    ),
                    if (layout.artist)
                      Expanded(
                        flex: 3,
                        child: Padding(
                          padding: const EdgeInsets.only(right: 12),
                          child: _artistText(context),
                        ),
                      ),
                    if (layout.album)
                      Expanded(
                        flex: 3,
                        child: Padding(
                          padding: const EdgeInsets.only(right: 12),
                          child: _albumText(context),
                        ),
                      ),
                    if (layout.source)
                      SizedBox(
                        width: layout.sourceWidth,
                        child: Text(
                          videoPlatformLabel(song.platform),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ),
                    if (layout.duration)
                      SizedBox(
                        width: layout.durationWidth,
                        child: Text(
                          duration,
                          style: Theme.of(context).textTheme.bodySmall
                              ?.merge(ikFigures),
                        ),
                      ),
                    SizedBox(
                      width: layout.actionWidth,
                      child: IgnorePointer(
                        ignoring: !reveal,
                        child: AnimatedOpacity(
                          opacity: reveal ? 1 : 0,
                          duration: durationHover,
                          child: Row(
                            mainAxisAlignment: doubleClick
                                ? MainAxisAlignment.center
                                : MainAxisAlignment.start,
                            children: [
                              if (doubleClick) ...[
                                if (download != null &&
                                    song.platform != PlatformType.local)
                                  SizedBox(
                                    width: layout.actionWidth / 3,
                                    child: IconButton(
                                      style: layout.actionStyle,
                                      tooltip: VideoStrings.downloadSong,
                                      onPressed: () => download(song),
                                      icon: const Icon(
                                        Icons.download_rounded,
                                        size: 19,
                                      ),
                                    ),
                                  ),
                                if (primaryAction != null || onLike != null)
                                  SizedBox(
                                    width: layout.actionWidth / 3,
                                    child: primaryAction != null
                                        ? Center(child: primaryAction)
                                        : IconButton(
                                            style: layout.actionStyle,
                                            tooltip: liked
                                                ? VideoStrings.unlike
                                                : VideoStrings.like,
                                            onPressed: onLike,
                                            icon: Icon(
                                              liked
                                                  ? Icons.favorite_rounded
                                                  : Icons
                                                        .favorite_border_rounded,
                                              size: 19,
                                            ),
                                          ),
                                  ),
                              ] else if (primaryAction != null)
                                primaryAction!
                              else if (onLike != null)
                                IconButton(
                                  style: layout.actionStyle,
                                  tooltip: liked
                                      ? VideoStrings.unlike
                                      : VideoStrings.like,
                                  onPressed: onLike,
                                  icon: Icon(
                                    liked
                                        ? Icons.favorite_rounded
                                        : Icons.favorite_border_rounded,
                                    size: 19,
                                  ),
                                )
                              else
                                IconButton(
                                  style: layout.actionStyle,
                                  tooltip: VideoStrings.play,
                                  onPressed: onPlay,
                                  icon: Icon(
                                    playing
                                        ? Icons.graphic_eq_rounded
                                        : Icons.play_arrow_rounded,
                                    size: 21,
                                  ),
                                ),
                              SizedBox(
                                width: doubleClick
                                    ? layout.actionWidth / 3
                                    : null,
                                child: Builder(
                                  builder: (buttonContext) => IconButton(
                                    style: layout.actionStyle,
                                    tooltip: IkStrings.more,
                                    onPressed: openMenu != null
                                        ? () => openMenu(
                                            buttonContext,
                                            _menuPosition(buttonContext),
                                          )
                                        : onMoreWithContext == null
                                        ? onMore
                                        : () =>
                                              onMoreWithContext!(buttonContext),
                                    icon: const Icon(
                                      Icons.more_horiz,
                                      size: 20,
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      );
    },
  );

  Widget _artistText(BuildContext context) {
    final scope = IkSongTableScope.of(context);
    final onArtist =
        scope?.enabled == true && song.platform != PlatformType.local
        ? scope?.onArtist
        : null;
    if (onArtist == null || song.artists.isEmpty) {
      return _metadataText(context, song.artistNames);
    }
    final children = <Widget>[];
    for (final artist in song.artists) {
      if (children.isNotEmpty) {
        children.add(Flexible(child: _metadataText(context, ', ')));
      }
      final artistId =
          _metadataId(artist.id) ??
          (song.artists.length == 1 ? _metadataId(song.artistId) : null);
      children.add(
        Flexible(
          flex: 4,
          child: artistId == null || artist.name.trim().isEmpty
              ? _metadataText(context, artist.name)
              : _SongMetadataLink(
                  label: artist.name,
                  onTap: () => onArtist(context, song, artistId),
                ),
        ),
      );
    }
    return Row(mainAxisSize: MainAxisSize.min, children: children);
  }

  Widget _albumText(BuildContext context) {
    final scope = IkSongTableScope.of(context);
    final onAlbum =
        scope?.enabled == true && song.platform != PlatformType.local
        ? scope?.onAlbum
        : null;
    final name = song.album?.name ?? '';
    final albumId = _metadataId(song.albumId) ?? _metadataId(song.album?.id);
    if (onAlbum == null || albumId == null || name.trim().isEmpty) {
      return _metadataText(context, name);
    }
    return _SongMetadataLink(
      label: name,
      onTap: () => onAlbum(context, song, albumId),
    );
  }
}

String? _metadataId(String? value) =>
    value?.trim().isNotEmpty == true ? value : null;

Widget _metadataText(BuildContext context, String value) => Text(
  value,
  maxLines: 1,
  overflow: TextOverflow.ellipsis,
  style: Theme.of(context).textTheme.bodySmall,
);

class _SongMetadataLink extends StatefulWidget {
  const _SongMetadataLink({required this.label, required this.onTap});

  final String label;
  final VoidCallback onTap;

  @override
  State<_SongMetadataLink> createState() => _SongMetadataLinkState();
}

class _SongMetadataLinkState extends State<_SongMetadataLink> {
  bool _hovered = false;
  bool _focused = false;

  @override
  Widget build(BuildContext context) => Semantics(
    link: true,
    child: InkWell(
      onTap: widget.onTap,
      onHover: (value) => setState(() => _hovered = value),
      onFocusChange: (value) => setState(() => _focused = value),
      borderRadius: BorderRadius.circular(3),
      child: Text(
        widget.label,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: Theme.of(context).textTheme.bodySmall?.copyWith(
          color: VideoTheme.textAccent(context),
          decoration: _hovered || _focused ? TextDecoration.underline : null,
        ),
      ),
    ),
  );
}

Offset? _menuPosition(BuildContext context) {
  final box = context.findRenderObject();
  return box is RenderBox && box.hasSize
      ? box.localToGlobal(Offset(box.size.width, box.size.height))
      : null;
}

class _SongColumns extends StatelessWidget {
  const _SongColumns({required this.builder});
  final Widget Function(_ColumnLayout) builder;
  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, size) => builder(
      _ColumnLayout(
        size.maxWidth,
        MediaQuery.textScalerOf(context).scale(14) / 14,
        IkSongTableScope.isEnabled(context),
        IkSongTableScope.desktopTrackInteractionEnabled(context),
      ),
    ),
  );
}

class _ColumnLayout {
  _ColumnLayout(double width, this.scale, this.unified, this.desktopActions)
    : available = width / scale;
  final double available, scale;
  final bool unified;
  final bool desktopActions;
  bool get compact => available < 420;
  bool get number => desktopActions || (!unified && available >= 420);
  bool get artist => unified && available >= 560;
  bool get duration => available >= 460;
  bool get album => available >= (unified ? 760 : 650);
  bool get source => available >= (unified ? 900 : 820);
  double get sourceWidth => 80 * scale;
  double get durationWidth => 64 * scale;
  double get actionWidth => (compact ? 40 : 48) * (desktopActions ? 3 : 2);
  ButtonStyle? get actionStyle => compact
      ? IconButton.styleFrom(
          minimumSize: const Size.square(40),
          maximumSize: const Size.square(40),
          padding: const EdgeInsets.all(8),
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        )
      : null;
}

class _TrackHover extends StatefulWidget {
  const _TrackHover({required this.builder});
  final Widget Function(BuildContext, bool) builder;
  @override
  State<_TrackHover> createState() => _TrackHoverState();
}

class _TrackHoverState extends State<_TrackHover> {
  bool _hover = false, _focus = false;
  @override
  Widget build(BuildContext context) => Focus(
    canRequestFocus: false,
    onFocusChange: (value) => setState(() => _focus = value),
    child: MouseRegion(
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: widget.builder(context, _hover || _focus),
    ),
  );
}

class _TrackPlayButton extends ConsumerWidget {
  const _TrackPlayButton({required this.playing, required this.onPlay});
  final bool playing;
  final VoidCallback onPlay;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pause =
        playing && ref.watch(playerProvider.select((state) => state.isPlaying));
    return IconButton.filledTonal(
      tooltip: pause ? VideoStrings.pause : VideoStrings.play,
      onPressed: playing
          ? ref.read(playerProvider.notifier).togglePlay
          : onPlay,
      style: IconButton.styleFrom(
        padding: EdgeInsets.zero,
        minimumSize: const Size.square(26),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      ),
      icon: Icon(
        pause ? Icons.pause_rounded : Icons.play_arrow_rounded,
        size: 18,
      ),
    );
  }
}
