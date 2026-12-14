import 'package:flutter/material.dart';

import '../../../l10n/ik_strings.dart';
import '../../../l10n/ik_mobile_strings.dart';
import '../../../l10n/ik_workspace_strings.dart';
import '../../../l10n/video_strings.dart';
import '../../ios/ios_ui_capabilities.dart';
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
  Widget build(BuildContext context) {
    final keyboard = MediaQuery.viewInsetsOf(context).bottom > 0;
    final primary = index < 3;
    final theme = Theme.of(context);
    final media = MediaQuery.of(context);
    // 导航文字自身还有 10px 底部内边距，iPhone 手势区再保留最多 16px。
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
    return PopScope(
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
                appBar: AppBar(
                  automaticallyImplyLeading: false,
                  leading: primary ? null : BackButton(onPressed: onBack),
                  title: Text(titles[index]),
                  titleTextStyle: theme.textTheme.headlineSmall?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                  actions: primary
                      ? [
                          if (index == 2 && onRecent != null)
                            IconButton(
                              key: const ValueKey('ik-mobile-recent-entry'),
                              tooltip: IkStrings.history,
                              onPressed: onRecent,
                              icon: const Icon(Icons.history_rounded),
                            ),
                          IconButton(
                            key: const ValueKey('ik-mobile-settings'),
                            tooltip: IkWorkspaceStrings.settings,
                            onPressed: onSettings,
                            icon: const Icon(Icons.tune_rounded),
                          ),
                          if (IkMobileScope.of(context)?.refinedPages != true)
                            IconButton(
                              tooltip: IkMobileStrings.accounts,
                              onPressed: onAccount,
                              icon: const Icon(Icons.person_outline_rounded),
                            ),
                          const SizedBox(width: 8),
                        ]
                      : null,
                ),
                body: SafeArea(
                  top: false,
                  bottom: !primary || keyboard,
                  child: IndexedStack(index: index, children: pages),
                ),
                bottomNavigationBar: primary && !keyboard
                    ? ColoredBox(
                        color: ikIosUiEnabled
                            ? theme.colorScheme.surface
                            : Colors.transparent,
                        child: MediaQuery(
                          data: navigationMedia,
                          child: SafeArea(
                            top: false,
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                miniPlayer,
                                Material(
                                  key: const ValueKey('ik-mobile-navigation'),
                                  color: theme.colorScheme.surface,
                                  child: Row(
                                    children: [
                                      for (
                                        var destination = 0;
                                        destination < 3;
                                        destination++
                                      )
                                        Expanded(
                                          child: Semantics(
                                            selected: index == destination,
                                            child: InkWell(
                                              key: ValueKey(
                                                'ik-mobile-nav-$destination',
                                              ),
                                              onTap: () =>
                                                  onSelect(destination),
                                              child: Padding(
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                      vertical: 10,
                                                    ),
                                                child: Column(
                                                  mainAxisSize:
                                                      MainAxisSize.min,
                                                  children: [
                                                    Container(
                                                      padding:
                                                          const EdgeInsets.symmetric(
                                                            horizontal: 16,
                                                            vertical: 5,
                                                          ),
                                                      decoration: BoxDecoration(
                                                        borderRadius:
                                                            BorderRadius.circular(
                                                              20,
                                                            ),
                                                        color:
                                                            index == destination
                                                            ? theme
                                                                  .colorScheme
                                                                  .primaryContainer
                                                            : Colors
                                                                  .transparent,
                                                      ),
                                                      child: Icon(
                                                        icons[destination],
                                                        size: 22,
                                                      ),
                                                    ),
                                                    const SizedBox(height: 3),
                                                    Text(
                                                      titles[destination],
                                                      style: theme
                                                          .textTheme
                                                          .labelMedium,
                                                    ),
                                                  ],
                                                ),
                                              ),
                                            ),
                                          ),
                                        ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      )
                    : index == 3 && !keyboard && secondaryMiniPlayer != null
                    ? ColoredBox(
                        color: theme.colorScheme.surface,
                        child: MediaQuery(
                          data: navigationMedia,
                          child: SafeArea(
                            top: false,
                            child: secondaryMiniPlayer!,
                          ),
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
                  ? routeBody!
                  : Column(
                      children: [
                        Expanded(child: routeBody!),
                        ColoredBox(
                          color: theme.colorScheme.surface,
                          child: MediaQuery(
                            data: navigationMedia,
                            child: SafeArea(
                              top: false,
                              child: routeMiniPlayer!,
                            ),
                          ),
                        ),
                      ],
                    ),
            ),
        ],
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
    const sections = [
      (
        'sources',
        IkMobileStrings.sources,
        IkMobileStrings.sourceHint,
        Icons.radio_rounded,
      ),
      (
        'audio',
        IkWorkspaceStrings.audio,
        IkMobileStrings.audioHint,
        Icons.graphic_eq_rounded,
      ),
      (
        'appearance',
        IkWorkspaceStrings.appearance,
        IkMobileStrings.appearanceHint,
        Icons.palette_outlined,
      ),
      (
        'lyrics',
        IkMobileStrings.lyrics,
        IkMobileStrings.lyricsHint,
        Icons.subtitles_outlined,
      ),
      (
        'accounts',
        IkMobileStrings.accounts,
        IkMobileStrings.accountsHint,
        Icons.person_outline_rounded,
      ),
      (
        'downloads',
        IkWorkspaceStrings.downloads,
        IkMobileStrings.downloadsHint,
        Icons.download_outlined,
      ),
      (
        'backup',
        IkMobileStrings.backup,
        IkMobileStrings.backupHint,
        Icons.backup_outlined,
      ),
    ];
    if (IkMobileScope.of(context)?.refinedPages == true) {
      final theme = Theme.of(context);
      final entries = [
        ...sections,
        (
          'catalog',
          IkMobileStrings.sourceCatalog,
          IkMobileStrings.sourceCatalogHint,
          Icons.library_music_outlined,
        ),
      ];
      return ListView.separated(
        key: const ValueKey('ik-mobile-settings-page'),
        padding: const EdgeInsets.fromLTRB(12, 4, 12, 12),
        itemCount: entries.length,
        separatorBuilder: (_, _) => const Divider(height: 1, indent: 50),
        itemBuilder: (context, index) {
          final entry = entries[index];
          return Semantics(
            hint: entry.$3,
            child: ListTile(
              key: ValueKey('ik-mobile-settings-${entry.$1}'),
              minTileHeight: 52,
              minVerticalPadding: 6,
              minLeadingWidth: 24,
              horizontalTitleGap: 12,
              contentPadding: const EdgeInsets.symmetric(horizontal: 12),
              leading: Icon(
                entry.$4,
                size: 21,
                color: theme.colorScheme.primary,
              ),
              title: Text(entry.$2, style: theme.textTheme.bodyLarge),
              trailing: const Icon(Icons.chevron_right_rounded, size: 20),
              onTap: entry.$1 == 'catalog'
                  ? onSourceCatalog
                  : () => onSection(entry.$1),
            ),
          );
        },
      );
    }
    return ListView(
      key: const ValueKey('ik-mobile-settings-page'),
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
      children: [
        for (final section in sections)
          Card(
            elevation: 0,
            margin: const EdgeInsets.only(bottom: 8),
            child: ListTile(
              key: ValueKey('ik-mobile-settings-${section.$1}'),
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 16,
                vertical: 8,
              ),
              leading: Icon(
                section.$4,
                color: Theme.of(context).colorScheme.primary,
              ),
              title: Text(section.$2),
              subtitle: Text(section.$3),
              trailing: const Icon(Icons.chevron_right_rounded),
              onTap: () => onSection(section.$1),
            ),
          ),
        ListTile(
          title: const Text(IkMobileStrings.sourceCatalog),
          subtitle: const Text(IkMobileStrings.sourceCatalogHint),
          trailing: const Icon(Icons.chevron_right_rounded),
          onTap: onSourceCatalog,
        ),
      ],
    );
  }
}
