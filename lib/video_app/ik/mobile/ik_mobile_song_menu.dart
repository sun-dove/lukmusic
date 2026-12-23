import '../../../l10n/ik_workspace_strings.dart';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/share/song_actions.dart';
import '../../../core/widgets/song_actions_sheet.dart';
import '../../../l10n/l10n.dart';
import '../../../l10n/ik_mobile_strings.dart';
import '../../../models/song.dart';
import 'ik_mobile_scope.dart';

Future<SongActionResult?> showIkMobileSongMenu(
  BuildContext context,
  WidgetRef ref, {
  required Song song,
  required Future<void> Function() onDownload,
  Offset? position,
  bool isLiked = false,
  bool isDownloaded = false,
  bool isLocal = false,
  List<SongMenuExtraAction> extraActions = const [],
}) async {
  final labels = context.l10n;
  final playback = IkMobileScope.of(context)?.refinedPages == true
      ? context.getInheritedWidgetOfExactType<SongMenuPlayback>()
      : null;
  final selected = await showModalBottomSheet<Object>(
    context: context,
    useRootNavigator: true,
    useSafeArea: true,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (sheet) => SafeArea(
      top: false,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(sheet).height * .8,
        ),
        child: SingleChildScrollView(
          key: const ValueKey('ik-mobile-song-menu'),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                title: Text(song.name),
                subtitle: Text(song.artistNames),
              ),
              if (playback != null)
                ListTile(
                  key: const ValueKey('ik-mobile-song-play'),
                  leading: const Icon(Icons.play_arrow_rounded),
                  title: const Text(IkWorkspaceStrings.play),
                  onTap: () => Navigator.pop(sheet, playback),
                ),
              for (final action in [
                (
                  SongAction.playNext,
                  labels.commonPlayNext,
                  Icons.playlist_play_rounded,
                ),
                if (!isLocal)
                  (
                    SongAction.addToPlaylist,
                    labels.commonAddToPlaylist,
                    Icons.playlist_add_rounded,
                  ),
                if (!isLocal)
                  (
                    SongAction.download,
                    isDownloaded
                        ? labels.commonDownloaded
                        : labels.commonDownload,
                    Icons.download_outlined,
                  ),
                if (!isLocal)
                  (
                    SongAction.toggleLike,
                    isLiked ? labels.commonUnlike : labels.commonLike,
                    Icons.favorite_border_rounded,
                  ),
                (
                  SongAction.copyLink,
                  labels.commonCopyLink,
                  Icons.link_rounded,
                ),
                if (!isLocal)
                  (SongAction.share, labels.share, Icons.share_outlined),
              ])
                ListTile(
                  leading: Icon(action.$3),
                  title: Text(action.$2),
                  enabled: action.$1 != SongAction.download || !isDownloaded,
                  onTap: () => Navigator.pop(sheet, action.$1),
                ),
              for (var index = 0; index < extraActions.length; index++)
                ListTile(
                  leading:
                      extraActions[index].iconWidget ??
                      Icon(extraActions[index].icon),
                  title: Text(extraActions[index].label),
                  enabled: extraActions[index].enabled,
                  onTap: () => Navigator.pop(sheet, index),
                ),
            ],
          ),
        ),
      ),
    ),
  );
  if (selected == null || !context.mounted) return null;
  SongActionResult result;
  try {
    if (selected is SongMenuPlayback) {
      selected.onPlay();
      result = const SongActionResult();
    } else if (selected == SongAction.download) {
      await onDownload();
      result = const SongActionResult();
    } else if (selected is SongAction) {
      result = await performSongAction(
        action: selected,
        song: song,
        deps: liveSongActionDeps(ref, context: context),
        isLiked: isLiked,
      );
    } else if (selected is int &&
        selected >= 0 &&
        selected < extraActions.length) {
      result = await extraActions[selected].onSelected();
    } else {
      return null;
    }
  } catch (error) {
    result = SongActionResult(
      success: false,
      message: IkMobileStrings.actionFailed(error),
    );
  }
  if (context.mounted && result.message != null) {
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(result.message!)));
  }
  return result;
}
