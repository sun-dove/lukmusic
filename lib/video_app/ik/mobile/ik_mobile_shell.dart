import 'package:flutter/material.dart';

import '../../../l10n/ik_strings.dart';
import '../../../l10n/ik_mobile_strings.dart';
import '../../../l10n/ik_workspace_strings.dart';
import '../../../l10n/video_strings.dart';
import '../../ios/ios_ui_capabilities.dart';

import 'package:flutter/services.dart';

import '../ik_glass.dart';
import 'ik_mobile_scope.dart';

bool ikMobileListRouteShowsMiniPlayer(String path) {
  const listRoutes = {
    '/queue',
    '/recommendations',
    '/daily',
    '/toplists',
    '/new-songs',
    '/history',
    '/local-music',
    '/likes',
    '/platform-playlists',
    '/downloads',
    '/offline-cache',
    '/listening-stats',
    '/smart-playlists',
  };
  return listRoutes.contains(path) ||
      path.startsWith('/playlist/') ||
      path.startsWith('/album/') ||
      path.startsWith('/artist/') ||
      path.startsWith('/toplist/');
}

class IkMobileShell extends StatelessWidget {
  const IkMobileShell({
    super.key,
    required this.index,
    required this.onSelect,
    required this.onBack,
    required this.onSettings,
    required this.onAccount,
    this.onRecent,
    this.secondaryMiniPlayer,
    required this.pages,
    required this.miniPlayer,
    this.routeMiniPlayer,
    required this.showRouteBody,
    this.routeBody,
  });

  final int index;
  final ValueChanged<int> onSelect;
  final VoidCallback onBack;
  final VoidCallback onSettings, onAccount;
  final VoidCallback? onRecent;
  final Widget? secondaryMiniPlayer;
  final List<Widget> pages;
  final Widget miniPlayer;
  final Widget? routeMiniPlayer;
  final bool showRouteBody;
  final Widget? routeBody;

  @override
  Widget build(BuildContext context) => _MobileFrame(shell: this);
}

class _MobileFrame extends StatefulWidget {
  const _MobileFrame({required this.shell});
  final IkMobileShell shell;
  @override
  State<_MobileFrame> createState() => _MobileFrameState();
}

class _MobileFrameState extends State<_MobileFrame> {
  final _collapsed = <int>{};

  @override
  Widget build(BuildContext context) {
    final shell = widget.shell;
    final index = shell.index;
    final showRouteBody = shell.showRouteBody;
    final routeBody = shell.routeBody;
    final routeMiniPlayer = shell.routeMiniPlayer;
    final secondaryMiniPlayer = shell.secondaryMiniPlayer;
    final onBack = shell.onBack;
    final keyboard = MediaQuery.viewInsetsOf(context).bottom > 0;
    final primary = index < 3;
    final theme = Theme.of(context);
    final media = MediaQuery.of(context);
    // 悬浮胶囊外另留 12px，iPhone 手势区最多再保留 16px。
    final navigationMedia = ikIosUiEnabled
        ? media.copyWith(
            padding: media.padding.copyWith(
              bottom: media.padding.bottom.clamp(0.0, 16.0),
            ),
          )
        : media;
    final titles = [
      IkWorkspaceStrings.discovery,
      VideoStrings.search,
      IkWorkspaceStrings.library,
      IkStrings.history,
      IkWorkspaceStrings.settings,
    ];
    final icons = [
      Icons.explore_outlined,
      Icons.search_rounded,
      Icons.library_music_outlined,
    ];
    final collapsed = _collapsed.contains(index);
    final reduce = ikReduceEffects(context);
    final bottomInset = primary && !keyboard
        ? 152.0 + navigationMedia.padding.bottom
        : 0.0;
    final duration = reduce ? Duration.zero : AppMotion.tabIndicator;
    final overlay =
        (theme.brightness == Brightness.dark
                ? SystemUiOverlayStyle.light
                : SystemUiOverlayStyle.dark)
            .copyWith(
              statusBarColor: Colors.transparent,
              systemNavigationBarColor: Colors.transparent,
              systemNavigationBarDividerColor: Colors.transparent,
              systemNavigationBarContrastEnforced: false,
            );
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: overlay,
      child: IkMenuBackdrop(
        child: PopScope(
          canPop: showRouteBody || primary || keyboard,
          onPopInvokedWithResult: (didPop, result) {
            if (!didPop && !showRouteBody && !primary && !keyboard) {
              onBack();
            }
          },
          child: Stack(
            key: const ValueKey('ik-mobile-shell'),
            fit: StackFit.expand,
            children: [
              Offstage(
                offstage: showRouteBody,
                child: TickerMode(
                  enabled: !showRouteBody,
                  child: Scaffold(
                    body: SafeArea(
                      bottom: !primary || keyboard,
                      child: Stack(
                        children: [
                          Column(
                            children: [
                              AnimatedContainer(
                                duration: duration,
                                height: primary && !collapsed ? 68 : 52,
                              ),
                              Expanded(
                                child: MediaQuery(
                                  data: MediaQuery.of(context)
                                      .removePadding(removeTop: true)
                                      .copyWith(
                                        padding: EdgeInsets.only(
                                          bottom: bottomInset,
                                        ),
                                      ),
                                  child: IndexedStack(
                                    index: index,
                                    children: [
                                      for (
                                        var i = 0;
                                        i < shell.pages.length;
                                        i++
                                      )
                                        NotificationListener<
                                          ScrollNotification
                                        >(
                                          onNotification: (event) {
                                            if (i == index &&
                                                primary &&
                                                event.depth == 0 &&
                                                event.metrics.axis ==
                                                    Axis.vertical) {
                                              final compact =
                                                  event.metrics.pixels > 28;
                                              if (compact !=
                                                  _collapsed.contains(i)) {
                                                setState(() {
                                                  if (compact) {
                                                    _collapsed.add(i);
                                                  } else {
                                                    _collapsed.remove(i);
                                                  }
                                                });
                                              }
                                            }
                                            return false;
                                          },
                                          child: TweenAnimationBuilder<double>(
                                            tween: Tween(
                                              begin: 0,
                                              end: i == index ? 1 : 0,
                                            ),
                                            duration: reduce || i < 3
                                                ? Duration.zero
                                                : AppMotion.routeForward,
                                            curve: AppMotion.routeCurve,
                                            child: TickerMode(
                                              enabled: i == index,
                                              child: shell.pages[i],
                                            ),
                                            builder: (_, t, child) =>
                                                Transform.translate(
                                                  offset: Offset(
                                                    14 * (1 - t),
                                                    0,
                                                  ),
                                                  child: Transform.scale(
                                                    scale: .98 + .02 * t,
                                                    child: child,
                                                  ),
                                                ),
                                          ),
                                        ),
                                    ],
                                  ),
                                ),
                              ),
                            ],
                          ),
                          AnimatedContainer(
                            duration: duration,
                            height: primary && !collapsed ? 68 : 52,
                            child: Stack(
                              fit: StackFit.expand,
                              children: [
                                if (collapsed || !primary)
                                  const IkGlassSurface(
                                    radius: 0,
                                    child: SizedBox.expand(),
                                  ),
                                Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                  ),
                                  child: Row(
                                    children: [
                                      if (!primary)
                                        BackButton(onPressed: onBack),
                                      Expanded(
                                        child: AnimatedAlign(
                                          duration: duration,
                                          alignment: collapsed || !primary
                                              ? Alignment.center
                                              : Alignment.centerLeft,
                                          child: AnimatedDefaultTextStyle(
                                            duration: duration,
                                            style: (collapsed || !primary
                                                ? theme.textTheme.titleMedium
                                                : theme
                                                      .textTheme
                                                      .headlineMedium)!,
                                            child: Padding(
                                              padding: EdgeInsets.only(
                                                left: collapsed ? 48 : 4,
                                              ),
                                              child: Text(
                                                titles[index],
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                              ),
                                            ),
                                          ),
                                        ),
                                      ),
                                      if (primary) ...[
                                        if (index == 2 &&
                                            shell.onRecent != null)
                                          IkSpecularButton(
                                            key: const ValueKey(
                                              'ik-mobile-recent-entry',
                                            ),
                                            tooltip: IkStrings.history,
                                            onPressed: shell.onRecent,
                                            child: const Icon(
                                              Icons.history_rounded,
                                            ),
                                          ),
                                        IkSpecularButton(
                                          key: const ValueKey(
                                            'ik-mobile-settings',
                                          ),
                                          tooltip: IkWorkspaceStrings.settings,
                                          onPressed: shell.onSettings,
                                          child: const Icon(Icons.tune_rounded),
                                        ),
                                        if (IkMobileScope.of(context)
                                                ?.refinedPages !=
                                            true)
                                          IkSpecularButton(
                                            tooltip: IkMobileStrings.accounts,
                                            onPressed: shell.onAccount,
                                            child: const Icon(
                                              Icons.person_outline_rounded,
                                            ),
                                          ),
                                      ] else
                                        const SizedBox(width: 48),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                          if (primary &&
                              !keyboard &&
                              ikIosUiEnabled &&
                              !IkGlassTheme.wallpaper(theme))
                            Positioned(
                              left: 0,
                              right: 0,
                              bottom: 0,
                              height: 76 + navigationMedia.padding.bottom,
                              child: IgnorePointer(
                                child: DecoratedBox(
                                  decoration: BoxDecoration(
                                    gradient: LinearGradient(
                                      begin: Alignment.topCenter,
                                      end: Alignment.bottomCenter,
                                      stops: const [0, .90],
                                      colors: [
                                        theme.colorScheme.surface.withValues(
                                          alpha: 0,
                                        ),
                                        theme.colorScheme.surface,
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          if (primary && !keyboard)
                            Positioned(
                              left: 0,
                              right: 0,
                              bottom: navigationMedia.padding.bottom,
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  shell.miniPlayer,
                                  const SizedBox(height: 10),
                                  Padding(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 18,
                                    ),
                                    child: IkGlassSegments(
                                      key: const ValueKey(
                                        'ik-mobile-navigation',
                                      ),
                                      itemKey: (destination) => ValueKey(
                                        'ik-mobile-nav-$destination',
                                      ),
                                      floating: true,
                                      bottomHitExtension: 12,
                                      index: index,
                                      height: 64,
                                      onChanged: shell.onSelect,
                                      children: [
                                        for (var i = 0; i < 3; i++)
                                          Column(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              Icon(icons[i], size: 22),
                                              const SizedBox(height: 2),
                                              Flexible(
                                                child: Text(
                                                  titles[i],
                                                  style: const TextStyle(
                                                    fontSize: 11,
                                                  ),
                                                ),
                                              ),
                                            ],
                                          ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ),
                        ],
                      ),
                    ),
                    bottomNavigationBar:
                        index == 3 && !keyboard && secondaryMiniPlayer != null
                        ? MediaQuery(
                            data: navigationMedia,
                            child: SafeArea(
                              top: false,
                              child: secondaryMiniPlayer,
                            ),
                          )
                        : null,
                  ),
                ),
              ),
              if (routeBody != null)
                Offstage(
                  offstage: !showRouteBody,
                  child: routeMiniPlayer == null || keyboard
                      ? routeBody
                      : Column(
                          children: [
                            Expanded(child: routeBody),
                            MediaQuery(
                              data: navigationMedia,
                              child: SafeArea(
                                top: false,
                                child: routeMiniPlayer,
                              ),
                            ),
                          ],
                        ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class IkMobileSettingsMenu extends StatelessWidget {
  const IkMobileSettingsMenu({
    super.key,
    required this.onSection,
    required this.onSourceCatalog,
  });

  final ValueChanged<String> onSection;
  final VoidCallback onSourceCatalog;

  @override
  Widget build(BuildContext context) {
    const groups = [
      [
        (
          'accounts',
          IkMobileStrings.accounts,
          Icons.person_rounded,
          0xff2586ec,
          'QQ · 网易云 · 酷狗',
        ),
        (
          'sources',
          IkMobileStrings.sources,
          Icons.radio_rounded,
          0xff9057d9,
          'LX',
        ),
        (
          'catalog',
          IkMobileStrings.sourceCatalog,
          Icons.library_music_rounded,
          0xff506cef,
          '浏览',
        ),
      ],
      [
        (
          'audio',
          IkWorkspaceStrings.audio,
          Icons.graphic_eq_rounded,
          0xffed365a,
          '音效与空间声场',
        ),
      ],
      [
        (
          'appearance',
          IkWorkspaceStrings.appearance,
          Icons.palette_rounded,
          0xfff58a20,
          '主题与背景',
        ),
        (
          'lyrics',
          IkMobileStrings.lyrics,
          Icons.subtitles_rounded,
          0xff21ac89,
          '字体与颜色',
        ),
      ],
      [
        (
          'downloads',
          IkWorkspaceStrings.downloads,
          Icons.download_rounded,
          0xff2686eb,
          '存储',
        ),
        (
          'backup',
          IkMobileStrings.backup,
          Icons.backup_rounded,
          0xff677383,
          '导入与导出',
        ),
      ],
    ];
    final theme = Theme.of(context);
    return SingleChildScrollView(
      key: const ValueKey('ik-mobile-settings-page'),
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
      child: Column(
        children: [
          for (final group in groups)
            Padding(
              padding: const EdgeInsets.only(bottom: 18),
              child: IkGlassSurface(
                blur: false,
                noise: false,
                child: Column(
                  children: [
                    for (final entry in group) ...[
                      if (entry != group.first) const Divider(indent: 56),
                      ListTile(
                        key: ValueKey('ik-mobile-settings-${entry.$1}'),
                        minTileHeight: 54,
                        minLeadingWidth: 28,
                        horizontalTitleGap: 12,
                        leading: Container(
                          width: 28,
                          height: 28,
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(8),
                            gradient: LinearGradient(
                              begin: Alignment.topLeft,
                              end: Alignment.bottomRight,
                              colors: [
                                Color.alphaBlend(
                                  Colors.white24,
                                  Color(entry.$4),
                                ),
                                Color(entry.$4),
                              ],
                            ),
                          ),
                          child: Icon(entry.$3, color: Colors.white, size: 19),
                        ),
                        title: Row(
                          children: [
                            Expanded(
                              child: Text(
                                entry.$2,
                                style: theme.textTheme.bodyLarge,
                              ),
                            ),
                            Flexible(
                              child: ExcludeSemantics(
                                child: Text(
                                  entry.$5,
                                  style: theme.textTheme.bodySmall,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            ),
                          ],
                        ),
                        trailing: const Icon(
                          Icons.chevron_right_rounded,
                          size: 18,
                        ),
                        onTap: entry.$1 == 'catalog'
                            ? onSourceCatalog
                            : () => onSection(entry.$1),
                      ),
                    ],
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}
