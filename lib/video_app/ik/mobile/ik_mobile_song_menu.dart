import '../../../l10n/ik_workspace_strings.dart';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/share/song_actions.dart';
import '../../../core/widgets/song_actions_sheet.dart';
import '../../../l10n/l10n.dart';
import '../../../l10n/ik_mobile_strings.dart';
import '../../../models/song.dart';

import 'package:flutter/services.dart';

import '../../ui/video_shell.dart';
import '../../ui/catalog_pages.dart';
import '../ik_glass.dart';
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
  final mobile = IkMobileScope.of(context) != null || position == null;
  final playback = context.getInheritedWidgetOfExactType<SongMenuPlayback>();
  final reduce = ikReduceEffects(context);
  if (mobile && !reduce) await HapticFeedback.mediumImpact();
  if (!context.mounted) return null;
  final quick = [
    (SongAction.playNext, labels.commonPlayNext, Icons.playlist_play_rounded),
    if (!isLocal) ...[
      (
        SongAction.toggleLike,
        isLiked ? labels.commonUnlike : labels.commonLike,
        isLiked ? Icons.favorite_rounded : Icons.favorite_border_rounded,
      ),
      (
        SongAction.download,
        isDownloaded ? labels.commonDownloaded : labels.commonDownload,
        Icons.download_outlined,
      ),
    ],
  ];
  final actions = <(Object, String, Widget, bool)>[
    if (playback != null)
      (
        playback,
        IkWorkspaceStrings.play,
        const Icon(Icons.play_arrow_rounded),
        true,
      ),
    if (!isLocal)
      (
        SongAction.addToPlaylist,
        labels.commonAddToPlaylist,
        const Icon(Icons.playlist_add_rounded),
        true,
      ),
    (
      SongAction.copyLink,
      labels.commonCopyLink,
      const Icon(Icons.link_rounded),
      true,
    ),
    if (!isLocal)
      (SongAction.share, labels.share, const Icon(Icons.share_outlined), true),
    for (final (index, item) in extraActions.indexed)
      (index, item.label, item.iconWidget ?? Icon(item.icon), item.enabled),
  ];
  if (!mobile) IkMenuBackdrop.open.value = true;
  final Object? selected;
  try {
    selected = await showGeneralDialog<Object>(
      context: context,
      useRootNavigator: true,
      barrierDismissible: true,
      barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
      barrierColor: Colors.black38,
      transitionDuration: reduce
          ? Duration.zero
          : Duration(milliseconds: mobile ? 230 : 380),
      transitionBuilder: (_, animation, secondary, child) => FadeTransition(
        opacity: animation,
        child: ScaleTransition(
          scale: Tween(begin: .92, end: 1.0)
              .chain(
                CurveTween(curve: const IkSpringCurve(AppMotion.menuPopSpring)),
              )
              .animate(animation),
          child: child,
        ),
      ),
      pageBuilder: (sheet, _, _) {
        final theme = Theme.of(sheet);
        final menu = IkGlassSurface(
          shadow: true,
          radius: 22,
          capsule: mobile,
          blur: !mobile,
          noise: !mobile,
          color: mobile ? IkGlassTheme.of(sheet).cardSurface : null,
          padding: const EdgeInsets.all(12),
          child: SingleChildScrollView(
            key: const ValueKey('ik-mobile-song-menu'),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                ListTile(
                  contentPadding: const EdgeInsets.symmetric(horizontal: 4),
                  leading: VideoCover(url: song.coverUrl, size: 52, radius: 12),
                  title: Text(
                    song.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleSmall,
                  ),
                  subtitle: Text(
                    song.artistNames,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  trailing: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        videoPlatformLabel(song.platform),
                        style: theme.textTheme.labelSmall,
                      ),
                      if (song.availableQualities.isNotEmpty)
                        IkQualityBadge(
                          format: song.availableQualities.last.format,
                          bitrate: song.availableQualities.last.bitrate,
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    for (final item in quick)
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 3),
                          child: IkGlassSurface(
                            blur: false,
                            radius: 14,
                            noise: false,
                            child: TextButton(
                              onPressed:
                                  item.$1 == SongAction.download && isDownloaded
                                  ? null
                                  : () => Navigator.pop(sheet, item.$1),
                              style: TextButton.styleFrom(
                                padding: const EdgeInsets.symmetric(
                                  vertical: 12,
                                  horizontal: 2,
                                ),
                                foregroundColor:
                                    item.$1 == SongAction.toggleLike && isLiked
                                    ? const Color(0xfffa2d48)
                                    : theme.colorScheme.onSurface,
                              ),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(item.$3, size: 23),
                                  const SizedBox(height: 4),
                                  Text(
                                    item.$2,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(fontSize: 12),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 12),
                IkGlassSurface(
                  blur: false,
                  noise: false,
                  child: Column(
                    children: [
                      for (final action in actions) ...[
                        if (action != actions.first) const Divider(indent: 54),
                        ListTile(
                          key: action.$1 is SongMenuPlayback
                              ? const ValueKey('ik-mobile-song-play')
                              : null,
                          minTileHeight: 48,
                          leading: action.$3,
                          title: Text(action.$2),
                          enabled: action.$4,
                          onTap: () => Navigator.pop(sheet, action.$1),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: CustomSingleChildLayout(
              delegate: _SongMenuLayout(mobile ? null : position),
              child: menu,
            ),
          ),
        );
      },
    );
  } finally {
    if (!mobile) IkMenuBackdrop.open.value = false;
  }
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

class _SongMenuLayout extends SingleChildLayoutDelegate {
  const _SongMenuLayout(this.position);
  final Offset? position;
  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) =>
      BoxConstraints.tightFor(
        width: constraints.maxWidth.clamp(0, position == null ? 440.0 : 340.0),
      ).copyWith(
        maxHeight: constraints.maxHeight * (position == null ? .88 : 1),
      );
  @override
  Offset getPositionForChild(Size size, Size childSize) {
    final dx = size.width - childSize.width;
    final dy = size.height - childSize.height;
    final anchor = position;
    return anchor == null
        ? Offset(dx / 2, dy)
        : Offset(
            (anchor.dx - 12).clamp(0.0, dx),
            (anchor.dy - 12).clamp(0.0, dy),
          );
  }

  @override
  bool shouldRelayout(_SongMenuLayout oldDelegate) =>
      position != oldDelegate.position;
}
