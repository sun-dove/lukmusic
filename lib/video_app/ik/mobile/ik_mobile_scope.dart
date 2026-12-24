import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../features/player/presentation/providers/player_provider.dart';
import '../../../models/playlist.dart';
import '../../../models/song.dart';
import '../../../l10n/ik_strings.dart';
import '../../../l10n/video_strings.dart';
import '../../ui/video_shell.dart';

final ikCompactMobileDetailsProvider = Provider<bool>((ref) => false);
final ikMobileGramophoneProvider = Provider<bool>((ref) => false);
final ikMobileVinylPlayerProvider = Provider<bool>((ref) => false);
final ikPlayerLyricBrowseTimeProvider = Provider<bool>((ref) => false);

class IkMobileScope extends InheritedWidget {
  const IkMobileScope({super.key, required this.onRecent, required super.child})
    : compactDetails = false,
      refinedPages = false;

  const IkMobileScope.configured({
    super.key,
    required this.onRecent,
    required this.compactDetails,
    this.refinedPages = false,
    required super.child,
  });

  final VoidCallback onRecent;
  final bool compactDetails;
  final bool refinedPages;

  static IkMobileScope? of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<IkMobileScope>();

  static bool isEnabled(BuildContext context) => of(context) != null;

  static List<Song> playlist(
    BuildContext context,
    List<Song> songs,
    String? name,
  ) {
    final title = name?.trim();
    if (title == null || title.isEmpty) {
      return songs;
    }
    return PlaylistQueue(songs, title);
  }

  @override
  bool updateShouldNotify(IkMobileScope oldWidget) =>
      onRecent != oldWidget.onRecent ||
      compactDetails != oldWidget.compactDetails ||
      refinedPages != oldWidget.refinedPages;
}

class IkMobileSongRow extends StatelessWidget {
  const IkMobileSongRow({
    super.key,
    required this.song,
    required this.onPlay,
    required this.onMore,
    this.playing = false,
    this.leading,
    this.primaryAction,
    this.onLongPress,
    this.moreKey,
    this.showMore = true,
  }) : matchSubtitle = null;

  const IkMobileSongRow.forPlaylist({
    super.key,
    required this.song,
    required this.onPlay,
    required this.onMore,
    this.playing = false,
    this.leading,
    this.primaryAction,
    this.onLongPress,
    this.matchSubtitle,
  }) : moreKey = null,
       showMore = true;

  final Song song;
  final String? matchSubtitle;
  final VoidCallback onPlay;
  final ValueChanged<BuildContext> onMore;
  final bool playing;
  final Widget? leading;
  final Widget? primaryAction;
  final VoidCallback? onLongPress;
  final Key? moreKey;
  final bool showMore;

  @override
  Widget build(BuildContext context) {
    if (IkMobileScope.of(context)?.refinedPages == true) {
      return _RefinedMobileSongRow(this, key: ValueKey(song));
    }
    final theme = Theme.of(context);
    return Material(
      color: playing
          ? theme.colorScheme.primary.withValues(alpha: .07)
          : Colors.transparent,
      child: Row(
        children: [
          ?leading,
          Expanded(
            child: InkWell(
              onTap: onPlay,
              onLongPress: () => onMore(context),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Row(
                  children: [
                    VideoCover(url: song.coverUrl, size: 48, radius: 10),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            song.name,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.bodyLarge?.copyWith(
                              fontSize: 15,
                              fontWeight: FontWeight.w600,
                              color: playing ? theme.colorScheme.primary : null,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            song.artistNames,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.bodySmall,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          Builder(
            builder: (buttonContext) => IconButton(
              key: ValueKey(
                'ik-mobile-song-more-${song.platform.name}-${song.id}',
              ),
              constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
              tooltip: '${song.name} · ${IkStrings.more}',
              onPressed: () => onMore(buttonContext),
              icon: const Icon(Icons.more_horiz_rounded),
            ),
          ),
        ],
      ),
    );
  }
}

class _RefinedMobileSongRow extends StatefulWidget {
  const _RefinedMobileSongRow(this.row, {super.key});

  final IkMobileSongRow row;

  @override
  State<_RefinedMobileSongRow> createState() => _RefinedMobileSongRowState();
}

class _RefinedMobileSongRowState extends State<_RefinedMobileSongRow> {
  final _focusNode = FocusNode();
  bool _selected = false;

  @override
  void dispose() {
    _focusNode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final row = widget.row;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final coverUrl = row.song.coverUrl?.trim();
    return Semantics(
      selected: _selected,
      child: Material(
        color: _selected
            ? colors.primary.withValues(alpha: .12)
            : row.playing
            ? colors.primary.withValues(alpha: .07)
            : Colors.transparent,
        child: Row(
          children: [
            ?row.leading,
            Expanded(
              child: InkWell(
                focusNode: _focusNode,
                onFocusChange: (value) => setState(() => _selected = value),
                onTap: _focusNode.requestFocus,
                onDoubleTap: () {
                  _focusNode.requestFocus();
                  row.onPlay();
                },
                onLongPress: row.onLongPress ?? () => row.onMore(context),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Row(
                    children: [
                      VideoCover(
                        url: coverUrl?.isNotEmpty == true
                            ? coverUrl
                            : row.song.album?.coverUrl,
                        size: 48,
                        radius: 10,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              row.song.name,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.bodyLarge?.copyWith(
                                fontSize: 15,
                                fontWeight: FontWeight.w600,
                                color: row.playing ? colors.primary : null,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              row.matchSubtitle ?? row.song.artistNames,
                              maxLines: row.matchSubtitle == null ? 1 : 2,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.bodySmall,
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            if (row.playing)
              Consumer(
                builder: (context, ref, child) {
                  final isPlaying = ref.watch(
                    playerProvider.select((state) => state.isPlaying),
                  );
                  return IconButton(
                    constraints: const BoxConstraints(
                      minWidth: 48,
                      minHeight: 48,
                    ),
                    tooltip: isPlaying ? VideoStrings.pause : VideoStrings.play,
                    onPressed: ref.read(playerProvider.notifier).togglePlay,
                    icon: Icon(
                      isPlaying
                          ? Icons.pause_rounded
                          : Icons.play_arrow_rounded,
                    ),
                  );
                },
              )
            else
              IconButton(
                constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
                tooltip: VideoStrings.play,
                onPressed: row.onPlay,
                icon: const Icon(Icons.play_arrow_rounded),
              ),
            ?row.primaryAction,
            if (row.showMore)
              Builder(
                builder: (buttonContext) => IconButton(
                  key:
                      row.moreKey ??
                      ValueKey(
                        'ik-mobile-song-more-${row.song.platform.name}-${row.song.id}',
                      ),
                  constraints: const BoxConstraints(
                    minWidth: 48,
                    minHeight: 48,
                  ),
                  tooltip: '${row.song.name} · ${IkStrings.more}',
                  onPressed: () => row.onMore(buttonContext),
                  icon: const Icon(Icons.more_horiz_rounded),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
