import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../l10n/ik_contextual_error_strings.dart';
import '../../features/download/presentation/providers/download_provider.dart';
import '../../features/download/presentation/providers/download_quality_provider.dart';
import '../../features/library/presentation/providers/likes_provider.dart';
import '../../features/player/presentation/providers/player_provider.dart';
import '../../features/player/presentation/widgets/playlist_picker_sheet.dart';
import '../../models/audio_quality.dart';
import '../../models/song.dart';
import '../theme/app_theme.dart';
import '../utils/snackbar_helper.dart';
import '../widgets/song_actions_sheet.dart';
import 'share_links.dart';
import 'share_service.dart';

/// What a menu action produced, ready to be shown to the user.
///
/// A null [message] means "no feedback needed" (the system share sheet is its
/// own feedback).
class SongActionResult {
  const SongActionResult({this.message, this.success = true});

  final String? message;
  final bool success;
}

class SongActionPlaylistScope extends InheritedWidget {
  const SongActionPlaylistScope({
    super.key,
    required this.name,
    required super.child,
  });

  final String name;

  static String? of(BuildContext context) {
    final name = context
        .getInheritedWidgetOfExactType<SongActionPlaylistScope>()
        ?.name
        .trim();
    return name?.isEmpty == true ? null : name;
  }

  @override
  bool updateShouldNotify(SongActionPlaylistScope oldWidget) =>
      name != oldWidget.name;
}

/// The effects [performSongAction] needs, so the dispatch logic — which is
/// where the bugs live — can be unit-tested without a widget tree, a player or
/// a network.
class SongActionDeps {
  const SongActionDeps({
    required this.playNext,
    required this.pickPlaylist,
    required this.download,
    required this.toggleLike,
    required this.copyText,
    required this.shareText,
  });

  /// Queues [song] to play right after the current one; returns the message.
  final Future<String> Function(Song song) playNext;

  /// Lets the user choose a playlist and adds [song]; true when it was added.
  final Future<bool> Function(Song song) pickPlaylist;

  /// Enqueues a download and returns the quality it was queued at.
  final Future<AudioLevel> Function(Song song) download;

  /// Toggles the like state; returns the new state.
  final Future<bool> Function(Song song) toggleLike;

  final Future<void> Function(String text) copyText;

  final Future<void> Function(Song song) shareText;
}

/// Wires the deps to the live providers.
///
/// [context] (optional) is only needed by the "添加到歌单" action, which opens
/// the playlist picker sheet.
SongActionDeps liveSongActionDeps(WidgetRef ref, {BuildContext? context}) {
  final playlistName = context == null
      ? null
      : SongActionPlaylistScope.of(context);
  return SongActionDeps(
    playNext: (song) async {
      final player = ref.read(playerProvider.notifier);
      if (ref.read(playerProvider).currentSong == null) {
        // Nothing is playing, so "next" would be a queue nobody hears: start it.
        await player.playSong(song);
        return '开始播放：${song.name}';
      }
      // Pure queue rewrite — the current track keeps playing.
      if (playlistName == null) {
        player.playNext(song);
      } else {
        player.playNextFromPlaylist(song, playlistName);
      }
      return '下一首播放：${song.name}';
    },
    pickPlaylist: (song) async {
      if (context == null || !context.mounted) return false;
      final added = ContextualActionTheme.isEnabled(context)
          ? await showContextualDialog<bool>(
              context,
              builder: (_) => PlaylistPickerSheet.contextual(song: song),
            )
          : await showModalBottomSheet<bool>(
              context: context,
              useRootNavigator: true,
              isScrollControlled: true,
              builder: (_) => PlaylistPickerSheet(song: song),
            );
      return added ?? false;
    },
    download: (song) async {
      final notifier = ref.read(downloadProvider.notifier);
      final selected = ref.read(downloadQualityProvider)?.call(song.platform);
      if (selected != null) {
        await notifier.startDownload(song, selected);
        return selected;
      }
      // Pick the best quality the account is entitled to instead of silently
      // downloading 128k: the menu has no room for the quality picker the
      // download button shows.
      var level = AudioLevel.low;
      if (await notifier.checkVipForDownload(song, AudioLevel.lossless)) {
        level = AudioLevel.lossless;
      } else if (await notifier.checkVipForDownload(song, AudioLevel.medium)) {
        level = AudioLevel.medium;
      }
      await notifier.startDownload(song, level);
      return level;
    },
    toggleLike: (song) => ref.read(likesProvider.notifier).toggleLike(song),
    copyText: (text) => Clipboard.setData(ClipboardData(text: text)),
    shareText: (song) => ref.read(shareServiceProvider).shareSong(song),
  );
}

/// Runs one choice from the song menu.
///
/// Never throws: a platform failure becomes a failed [SongActionResult] so the
/// menu can report it instead of leaking an exception into the UI.
Future<SongActionResult> performSongAction({
  required SongAction action,
  required Song song,
  required SongActionDeps deps,
  bool isLiked = false,
}) async {
  try {
    switch (action) {
      case SongAction.playNext:
        return SongActionResult(message: await deps.playNext(song));
      case SongAction.addToPlaylist:
        final added = await deps.pickPlaylist(song);
        return added
            ? const SongActionResult(message: '已添加到歌单')
            : const SongActionResult(message: '未添加到歌单', success: false);
      case SongAction.download:
        final level = await deps.download(song);
        return SongActionResult(
          message: '已开始下载：${song.name}（${level.displayNameFor(song.platform)}）',
        );
      case SongAction.toggleLike:
        final liked = await deps.toggleLike(song);
        return SongActionResult(message: liked ? '已添加到我喜欢' : '已取消喜欢');
      case SongAction.copyLink:
        await deps.copyText(ShareLinks.songLink(song));
        return const SongActionResult(message: '已复制歌曲链接');
      case SongAction.share:
        await deps.shareText(song);
        return const SongActionResult();
    }
  } catch (e) {
    return SongActionResult(message: '操作失败：$e', success: false);
  }
}

/// Shows the frozen [showSongActionsSheet] and performs whatever was chosen,
/// reporting the result through the shared snackbar helpers.
///
/// This is the entry point long-press callers should use — it keeps the
/// "what does each action do" logic in one place instead of duplicating a
/// switch in every song list.
Future<SongActionResult?> showSongActionsMenu(
  BuildContext context,
  WidgetRef ref, {
  required Song song,
  bool isLiked = false,
  bool isDownloaded = false,
  bool isLocal = false,
}) async {
  final action = await showSongActionsSheet(
    context,
    song: song,
    isLiked: isLiked,
    isDownloaded: isDownloaded,
    isLocal: isLocal,
  );
  if (action == null || !context.mounted) return null;

  final result = await performSongAction(
    action: action,
    song: song,
    deps: liveSongActionDeps(ref, context: context),
    isLiked: isLiked,
  );

  if (!context.mounted) return result;
  final message = result.message;
  if (message != null) {
    if (result.success) {
      showSuccessSnackBar(context, message);
    } else {
      showErrorSnackBar(context, message);
    }
  }
  return result;
}

/// 新版页面可附加自己拥有的数据操作，不扩展既有SongAction契约。
class SongMenuExtraAction {
  const SongMenuExtraAction({
    required this.label,
    required this.icon,
    required this.onSelected,
    this.enabled = true,
    this.iconWidget,
  });
  final String label;
  final IconData icon;
  final Widget? iconWidget;
  final Future<SongActionResult> Function() onSelected;
  final bool enabled;
}

/// 定点桌面菜单；更多按钮与鼠标右键共用原歌曲动作和反馈。
Future<SongActionResult?> showSongActionsMenuAt(
  BuildContext context,
  WidgetRef ref, {
  required Song song,
  Offset? position,
  bool isLiked = false,
  bool isDownloaded = false,
  bool isLocal = false,
  List<SongMenuExtraAction> extraActions = const [],
}) => _showSongActionsMenuAt(
  context,
  ref,
  song: song,
  position: position,
  isLiked: isLiked,
  isDownloaded: isDownloaded,
  isLocal: isLocal,
  extraActions: extraActions,
);

Future<SongActionResult?> showSongActionsMenuAtWithDownload(
  BuildContext context,
  WidgetRef ref, {
  required Song song,
  required Future<void> Function() onDownload,
  Offset? position,
  bool isLiked = false,
  bool isDownloaded = false,
  bool isLocal = false,
  List<SongMenuExtraAction> extraActions = const [],
}) => _showSongActionsMenuAt(
  context,
  ref,
  song: song,
  position: position,
  isLiked: isLiked,
  isDownloaded: isDownloaded,
  isLocal: isLocal,
  extraActions: extraActions,
  onDownload: onDownload,
);

Future<SongActionResult?> _showSongActionsMenuAt(
  BuildContext context,
  WidgetRef ref, {
  required Song song,
  Offset? position,
  bool isLiked = false,
  bool isDownloaded = false,
  bool isLocal = false,
  List<SongMenuExtraAction> extraActions = const [],
  Future<void> Function()? onDownload,
}) async {
  final selected = await showSongActionsPopup(
    context,
    song: song,
    position: position,
    isLiked: isLiked,
    isDownloaded: isDownloaded,
    isLocal: isLocal,
    extraEntries: [
      for (var index = 0; index < extraActions.length; index++)
        PopupMenuItem<Object>(
          value: index,
          enabled: extraActions[index].enabled,
          child: Row(
            children: [
              SizedBox(
                width: 22,
                height: 22,
                child: Center(
                  child:
                      extraActions[index].iconWidget ??
                      Icon(extraActions[index].icon, size: 18),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(child: Text(extraActions[index].label)),
            ],
          ),
        ),
    ],
  );
  if (selected == null || !context.mounted) return null;
  SongActionResult result;
  if (selected is SongMenuPlayback) {
    selected.onPlay();
    return const SongActionResult();
  } else if (selected == SongAction.download && onDownload != null) {
    try {
      await onDownload();
      result = const SongActionResult();
    } catch (error) {
      result = SongActionResult(
        message: IkContextualErrorStrings.operationFailed(error),
        success: false,
      );
    }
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
    try {
      result = await extraActions[selected].onSelected();
    } catch (error) {
      result = SongActionResult(
        message: IkContextualErrorStrings.operationFailed(error),
        success: false,
      );
    }
  } else {
    return null;
  }
  if (!context.mounted) return result;
  final message = result.message;
  if (message != null) {
    if (result.success) {
      showSuccessSnackBar(context, message);
    } else {
      showErrorSnackBar(context, message);
    }
  }
  return result;
}
