import '../l10n/ik_song_comment_strings.dart';
import '../l10n/ik_library_revision_strings.dart';
import '../l10n/source_strings.dart';
import '../l10n/ik_source_catalog_strings.dart';

import '../l10n/video_strings.dart';

import 'dart:async';
import 'dart:io';

import 'ios/ios_download_folders.dart';

import 'package:flutter/material.dart' hide RepeatMode;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:dio/dio.dart';
import 'package:go_router/go_router.dart';

import '../l10n/app_localizations.dart';
import '../l10n/ik_strings.dart';
import '../l10n/ik_mobile_strings.dart';
import '../l10n/ik_workspace_strings.dart';
import '../l10n/ik_local_lx_strings.dart';
import '../l10n/ik_alignment_strings.dart';
import '../core/platform/platform_utils.dart';
import '../core/share/song_actions.dart';
import '../core/share/share_service.dart';
import '../core/widgets/song_actions_sheet.dart';
import '../features/discovery/presentation/providers/recommendations_provider.dart';
import '../features/library/presentation/providers/likes_provider.dart';
import '../features/search/presentation/providers/aggregated_search_provider.dart'
    show searchHistoryProvider;
import 'ik/ik_search.dart';
import 'ik/ik_catalog_pages.dart';
import 'ik/ik_home_page.dart';
import 'ik/ik_shell.dart';
import 'ik/ik_router.dart';
import 'ik/ik_workspace_navigation.dart';
import 'ik/ik_runtime.dart';
import 'ik/ik_theme.dart';
import 'ik/ik_windows_preview.dart';
import 'ik/ik_workspace.dart';
import 'ik/ik_glass.dart';
import 'ik/ik_settings_workspace.dart';
import 'ik/ik_playback_bar.dart';
import 'ik/ik_playback_shortcuts.dart';
import 'ik/ik_recent_page.dart';
import 'ik/ik_library_workspace.dart';
import 'ik/ik_search_workspace.dart';
import 'ik/ik_song_table.dart';
import 'ik/ik_song_comments.dart';
import 'ik/mobile/ik_mobile_scope.dart';
import 'ik/mobile/ik_mobile_lyric_fonts.dart';
import 'ik/mobile/ik_mobile_preview.dart';
import 'ios/ios_ui_capabilities.dart';
import 'ios/ios_share_inbox.dart';
import 'ik/ik_lyric_browse_list.dart';
import 'ik/mobile/ik_mobile_shell.dart';
import 'ik/mobile/ik_mobile_song_menu.dart';
import 'ik/mobile/ik_mobile_playback.dart';
import 'ik/ik_discovery_catalog_page.dart';
import 'ik/ik_download_submission.dart';
import 'ik/ik_download_folder.dart';
import 'ik/ik_downloads_workspace.dart';
import 'ik/ik_workspace_theme.dart';
import 'ik/ik_lyrics_action.dart';
import 'ik/ik_floating_lyrics.dart';
import 'ik/ik_player_lyrics_style.dart';
import 'ik/ik_estimated_word_preview.dart';
import 'ik/ik_lyrics_render_mode.dart';
import 'ik/ik_lyrics_frame.dart';
import 'ik/ik_lyrics_style_panel.dart';
import 'ik/ik_playback_clock.dart';
import '../features/floating_lyrics/presentation/providers/floating_lyrics_provider.dart';
import 'built_in/catalog_panel.dart';
import 'built_in/catalog_coordinator.dart';
import 'built_in/source_updater.dart';
import 'built_in/managed_settings.dart';
import 'built_in/source_update_panel.dart';
import 'built_in/local_lx_source_bridge.dart';

import '../features/auth/presentation/pages/login_page.dart';
import '../features/auth/presentation/providers/auth_provider.dart';
import '../features/download/data/download_directory_service.dart';
import '../features/download/domain/entities/download_task.dart';
import '../features/download/domain/entities/download_failure.dart';
import '../features/download/presentation/providers/download_provider.dart';
import '../features/local_music/presentation/providers/local_music_provider.dart';
import '../features/offline_cache/presentation/providers/offline_cache_provider.dart';
import '../features/player/presentation/providers/lyrics_provider.dart';
import '../features/player/presentation/providers/lyrics_offset_provider.dart';
import '../features/player/presentation/providers/player_provider.dart';
import '../models/audio_quality.dart';
import '../models/platform_type.dart';
import '../models/song.dart';
import 'custom_source/custom_source_client.dart';
import 'custom_source/custom_source_models.dart';
import 'custom_source/custom_source_storage.dart';
import 'data/video_auth_notifier.dart';
import 'data/video_catalog.dart';
import 'data/video_kugou_catalog.dart';
import 'lx_source/lx_source.dart';
import 'lx_source/lx_runtime.dart';
import 'lx_source/lx_http.dart';
import 'lx_source/lx_importer_v3.dart';
import 'multi_source/source_checks.dart';
import 'multi_source/source_collection.dart';
import 'multi_source/multi_source_player.dart';
import 'ui/source_manager_page.dart';
import 'ui/source_collection_page.dart';
import 'ui/kugou_playlists_page.dart';
import 'playback/video_stream_state.dart';
import 'ui/catalog_pages.dart';
import 'ui/custom_source_page.dart';
import 'ui/lx_source_page.dart';
import 'ui/my_page.dart';
import 'ui/player_page.dart';
import 'ui/video_shell.dart';
import 'ui/video_theme.dart';
import 'video_preferences.dart';
import '../l10n/windows_music_strings.dart';
import 'windows/windows_appearance.dart';
import 'windows/windows_appearance_dialogs.dart';
import 'windows/windows_music_preferences.dart';
import 'windows/windows_my_page.dart';
import 'windows/windows_player_page.dart';
import 'windows/windows_download.dart';

IkPlaybackBar _workspacePlaybackBar({
  required bool alignToDesign,
  required VoidCallback? onOpen,
  required VoidCallback onAudio,
  ValueChanged<Song>? onComments,
  bool contextualErrors = false,
  bool inlineLyrics = false,
  bool balancedLayout = false,
  bool noticeVisible = true,
}) {
  if (!alignToDesign) {
    return IkPlaybackBar(
      onOpen: onOpen,
      onAudio: onAudio,
      onComments: onComments,
    );
  }
  if (balancedLayout) {
    return IkPlaybackBar.responsive(
      onOpen: onOpen,
      onAudio: onAudio,
      onComments: onComments,
      contextualErrors: contextualErrors,
      inlineLyrics: inlineLyrics,
      noticeVisible: noticeVisible,
    );
  }
  return IkPlaybackBar.aligned(
    onOpen: onOpen,
    onAudio: onAudio,
    onComments: onComments,
    contextualErrors: contextualErrors,
    inlineLyrics: inlineLyrics,
  );
}

class VideoMusicApp extends StatefulWidget {
  const VideoMusicApp({
    super.key,
    required this.preferences,
    this.customSourceCredentials,
    this.customSourceDio,
    this.onCustomSourceChanged,
    this.sourceSettings,
    this.sourceEngine,
    this.catalog,
    this.expandedPlatforms = false,
    this.windowsAppearance,
    this.mobileAppearance,
    this.unifiedPreferences,
    this.redesign = false,
    this.workspace = false,
    this.alignToDesign = false,
    this.mobileKeyboardLayout = false,
    this.dismissSourceMenuOnBack = false,
    this.pageInteractionRefinements = false,
    this.workspacePageRefinements = false,
    this.quickExperienceRefinements = false,
  }) : mobileExperience = false;

  const VideoMusicApp.mobile({
    super.key,
    required this.preferences,
    this.customSourceCredentials,
    this.customSourceDio,
    this.onCustomSourceChanged,
    this.sourceSettings,
    this.sourceEngine,
    this.catalog,
    this.expandedPlatforms = true,
    this.windowsAppearance,
    this.mobileAppearance,
    this.unifiedPreferences,
    this.redesign = true,
    this.workspace = true,
    this.alignToDesign = true,
    this.mobileKeyboardLayout = true,
    this.dismissSourceMenuOnBack = true,
    this.pageInteractionRefinements = true,
    this.workspacePageRefinements = true,
    this.quickExperienceRefinements = true,
  }) : mobileExperience = true;
  final VideoPreferences preferences;
  final CustomSourceCredentialStore? customSourceCredentials;
  final Dio? customSourceDio;
  final VoidCallback? onCustomSourceChanged;
  final SourceSettings? sourceSettings;
  final LxSourceEngine? sourceEngine;
  final ExpandedVideoCatalog? catalog;
  final bool expandedPlatforms;
  final WindowsAppearance? windowsAppearance;
  final WindowsAppearance? mobileAppearance;
  final WindowsMusicPreferences? unifiedPreferences;
  final bool redesign;
  final bool workspace;
  final bool alignToDesign;
  final bool mobileKeyboardLayout;
  final bool dismissSourceMenuOnBack;
  final bool pageInteractionRefinements;
  final bool workspacePageRefinements;
  final bool quickExperienceRefinements;
  final bool mobileExperience;
  @override
  State<VideoMusicApp> createState() => _VideoMusicAppState();
}

class _VideoMusicAppState extends State<VideoMusicApp> {
  final _homeKey = GlobalKey<_VideoHomeState>();
  final _workspaceNavigator = GlobalKey<NavigatorState>();
  StreamSubscription<dynamic>? _mobileFontSubscription;
  bool get _newPages =>
      widget.workspace &&
      widget.alignToDesign &&
      widget.workspacePageRefinements;

  @override
  void initState() {
    super.initState();
    _listenForMobileAppFont();
    unawaited(_restoreMobileAppFont());
  }

  void _listenForMobileAppFont() {
    if (!widget.mobileExperience ||
        (!PlatformUtils.isAndroid && !ikIosUiEnabled)) {
      return;
    }
    _mobileFontSubscription = widget.preferences.box
        .watch(key: ikMobileAppFontPreference)
        .listen((_) {
          if (mounted) setState(() {});
        });
  }

  Future<void> _restoreMobileAppFont() async {
    if (!widget.mobileExperience ||
        (!PlatformUtils.isAndroid && !ikIosUiEnabled)) {
      return;
    }
    final fonts = IkMobileLyricFonts(widget.preferences.box);
    final family = fonts.appFamily;
    if (family == null || family.isEmpty) return;
    if (!fonts.manages(family)) return;
    try {
      await fonts.ensure(family);
    } catch (_) {
      return;
    }
    if (mounted) setState(() {});
  }

  late final _router = _newPages
      ? (widget.quickExperienceRefinements
            ? createIkRefinedWorkspaceRouter
            : createIkWorkspaceRouter)(
          navigatorKey: _workspaceNavigator,
          workspace: (_, child, path) =>
              _routeContent(_home(routeBody: child, routePath: path)),
          player: (_) => _routeContent(
            _homeKey.currentState?._playerPage() ?? const IkRouteError(),
          ),
          downloads: (_) =>
              _homeKey.currentState?._alignedDownloadsPage() ??
              const IkRouteError(),
          settings: (_, section) => widget.mobileExperience
              ? _homeKey.currentState?._mobileSettingsPage(section) ??
                    const IkRouteError()
              : Scaffold(
                  appBar: AppBar(leading: const BackButton()),
                  body:
                      _homeKey.currentState?._workspaceSettings(section) ??
                      const IkRouteError(),
                ),
        )
      : createIkRouter(
          alignToDesign: widget.workspace && widget.alignToDesign,
          home: (_) => _routeContent(_home()),
          player: (_) => _routeContent(
            _homeKey.currentState?._playerPage() ?? const IkRouteError(),
          ),
          downloads: widget.alignToDesign && widget.workspace
              ? (_) =>
                    _homeKey.currentState?._alignedDownloadsPage() ??
                    const IkRouteError()
              : null,
          settings: widget.workspace
              ? (_, section) => Scaffold(
                  appBar: AppBar(leading: const BackButton()),
                  body:
                      _homeKey.currentState?._workspaceSettings(section) ??
                      const IkRouteError(),
                )
              : null,
          detailShell: (context, page) => _routeContent(
            Scaffold(
              body: Column(
                children: [
                  Expanded(child: page),
                  Padding(
                    padding: const EdgeInsets.all(8),
                    child: Consumer(
                      builder: (context, ref, _) {
                        if (widget.workspace) {
                          return _workspacePlaybackBar(
                            alignToDesign: widget.alignToDesign,
                            contextualErrors: _newPages,
                            inlineLyrics:
                                widget.quickExperienceRefinements &&
                                PlatformUtils.isWindows,
                            balancedLayout:
                                widget.quickExperienceRefinements &&
                                PlatformUtils.isWindows,
                            onOpen: () => context.push('/player'),
                            onAudio: () => context.push('/settings/audio'),
                          );
                        }
                        final player = ref.watch(playerProvider);
                        return VideoMiniPlayer(
                          song: player.currentSong,
                          isPlaying: player.isPlaying,
                          isLoading: player.isTransitioning,
                          error: player.error,
                          onOpen: () => context.push('/player'),
                          onToggle: ref
                              .read(playerProvider.notifier)
                              .togglePlay,
                          onQueue: () => context.push('/queue'),
                        );
                      },
                    ),
                  ),
                ],
              ),
            ),
          ),
        );

  Widget _routeContent(Widget page) => widget.workspace && widget.alignToDesign
      ? Overlay.wrap(clipBehavior: Clip.none, child: page)
      : page;

  @override
  void dispose() {
    unawaited(_mobileFontSubscription?.cancel());
    if (widget.redesign) _router.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      (widget.mobileAppearance ?? widget.windowsAppearance) == null
      ? _app()
      : ListenableBuilder(
          listenable: (widget.mobileAppearance ?? widget.windowsAppearance)!,
          builder: (_, _) => _app(),
        );
  Widget _app() {
    if (widget.redesign) {
      return MaterialApp.router(
        title: VideoStrings.appName,
        debugShowCheckedModeBanner: false,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: const [Locale('zh')],
        theme: _workspaceTheme(
          widget.windowsAppearance?.theme(Brightness.light) ?? VideoTheme.light,
        ),
        darkTheme: _workspaceTheme(
          widget.windowsAppearance?.theme(Brightness.dark) ?? VideoTheme.dark,
        ),
        themeMode: switch (widget.preferences.theme) {
          'dark' => ThemeMode.dark,
          'system' => ThemeMode.system,
          _ => ThemeMode.light,
        },
        routerConfig: _router,
        builder: (context, child) {
          final metadataLinks =
              _newPages &&
              widget.quickExperienceRefinements &&
              PlatformUtils.isDesktop &&
              !widget.mobileExperience;
          final runtime = IkSongTableScope(
            desktopTrackInteraction: metadataLinks,
            enabled:
                widget.workspace &&
                widget.alignToDesign &&
                widget.quickExperienceRefinements &&
                (PlatformUtils.isDesktop || widget.mobileExperience),
            onDownload: (song) => _homeKey.currentState?._download([song]),
            onMenu: (menuContext, song, position) =>
                _homeKey.currentState?._unifiedSongMore(
                  song,
                  menuContext: menuContext,
                  position: position,
                ) ??
                Future<void>.value(),
            onMenuWithExtras: (menuContext, song, position, extraActions) =>
                _homeKey.currentState?._unifiedSongMore(
                  song,
                  menuContext: menuContext,
                  position: position,
                  extraActions: extraActions,
                ) ??
                Future<void>.value(),
            onArtist: metadataLinks
                ? (linkContext, song, artistId) => linkContext.push(
                    Uri(
                      pathSegments: [
                        '',
                        'artist',
                        song.platform.name,
                        artistId,
                      ],
                    ).toString(),
                  )
                : null,
            onAlbum: metadataLinks
                ? (linkContext, song, albumId) => linkContext.push(
                    Uri(
                      pathSegments: ['', 'album', song.platform.name, albumId],
                      queryParameters: {'name': song.album?.name ?? ''},
                    ).toString(),
                  )
                : null,
            child: IkRuntime(
              onNavigate: (path) => _router.push(path),
              child: widget.mobileExperience
                  ? Consumer(
                      builder: (context, ref, content) =>
                          IkMobileScope.configured(
                            refinedPages:
                                ikAndroidPagePreviewEnabled || ikIosUiEnabled,
                            compactDetails: ref.watch(
                              ikCompactMobileDetailsProvider,
                            ),
                            onRecent: () => unawaited(
                              _homeKey.currentState?._selectWorkspace(3) ??
                                  Future<void>.value(),
                            ),
                            child: content!,
                          ),
                      child: widget.mobileAppearance == null
                          ? child!
                          : WindowsBackground(
                              appearance: widget.mobileAppearance!,
                              mobile: true,
                              child: child!,
                            ),
                    )
                  : widget.windowsAppearance == null
                  ? child!
                  : WindowsBackground(
                      appearance: widget.windowsAppearance!,
                      child: child!,
                    ),
            ),
          );
          final shortcuts = IkPlaybackShortcuts(
            enabled: PlatformUtils.isDesktop && !widget.mobileExperience,
            child: ikIosUiEnabled && widget.mobileExperience
                ? ProviderScope(
                    overrides: [
                      iosShareSearchProvider.overrideWithValue((query) async {
                        final home = _homeKey.currentState;
                        if (home == null) throw StateError('搜索页尚未就绪，请稍后再试');
                        await home._searchWorkspace(query);
                      }),
                    ],
                    child: runtime,
                  )
                : runtime,
          );
          if (!widget.quickExperienceRefinements) return shortcuts;
          return IkFloatingLyricsSettingsBridge(
            onOpenSettings: () => unawaited(
              _homeKey.currentState?._openDesktopLyricsSettings() ??
                  Future<void>.value(),
            ),
            child: shortcuts,
          );
        },
      );
    }
    return MaterialApp(
      title: VideoStrings.appName,
      debugShowCheckedModeBanner: false,
      theme:
          widget.windowsAppearance?.theme(Brightness.light) ?? VideoTheme.light,
      darkTheme:
          widget.windowsAppearance?.theme(Brightness.dark) ?? VideoTheme.dark,
      builder: widget.windowsAppearance == null
          ? null
          : (context, child) => WindowsBackground(
              appearance: widget.windowsAppearance!,
              child: child!,
            ),
      themeMode: switch (widget.preferences.theme) {
        'dark' => ThemeMode.dark,
        'system' => ThemeMode.system,
        _ => ThemeMode.light,
      },
      home: _home(),
    );
  }

  ThemeData _workspaceTheme(ThemeData base) {
    if (widget.mobileExperience &&
        (PlatformUtils.isAndroid || ikIosUiEnabled)) {
      base = widget.mobileAppearance?.mobileBackgroundTheme(base) ?? base;
      final fonts = IkMobileLyricFonts(widget.preferences.box);
      final family = fonts.appFamily;
      if (family != null && family.isNotEmpty && fonts.manages(family)) {
        base = base.copyWith(
          textTheme: base.textTheme.apply(fontFamily: family),
          primaryTextTheme: base.primaryTextTheme.apply(fontFamily: family),
          appBarTheme: base.appBarTheme.copyWith(
            titleTextStyle: base.appBarTheme.titleTextStyle?.copyWith(
              fontFamily: family,
            ),
          ),
        );
      }
    }
    return widget.mobileExperience
        ? IkTheme.from(base).copyWith(
            visualDensity: VisualDensity.standard,
            materialTapTargetSize: MaterialTapTargetSize.padded,
            iconButtonTheme: IconButtonThemeData(
              style: IconButton.styleFrom(minimumSize: const Size(48, 48)),
            ),
            dialogTheme: ikAndroidPagePreviewEnabled || ikIosUiEnabled
                ? DialogThemeData(
                    backgroundColor: IkTheme.from(base).colorScheme.surface,
                    surfaceTintColor: Colors.transparent,
                    elevation: 3,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(24),
                    ),
                    insetPadding: const EdgeInsets.symmetric(
                      horizontal: 20,
                      vertical: 24,
                    ),
                    titleTextStyle: base.textTheme.titleLarge?.copyWith(
                      fontSize: 20,
                      fontWeight: FontWeight.w600,
                      color: IkTheme.from(base).colorScheme.onSurface,
                    ),
                    contentTextStyle: base.textTheme.bodyMedium?.copyWith(
                      fontSize: 14,
                      height: 1.5,
                      color: IkTheme.from(base).colorScheme.onSurfaceVariant,
                    ),
                    actionsPadding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
                  )
                : null,
            bottomSheetTheme: ikAndroidPagePreviewEnabled || ikIosUiEnabled
                ? BottomSheetThemeData(
                    backgroundColor: IkTheme.from(base).colorScheme.surface,
                    surfaceTintColor: Colors.transparent,
                    elevation: 2,
                    shape: const RoundedRectangleBorder(
                      borderRadius: BorderRadius.vertical(
                        top: Radius.circular(24),
                      ),
                    ),
                  )
                : null,
          )
        : widget.workspace
        ? widget.alignToDesign
              ? IkWorkspaceTheme.aligned(base)
              : IkWorkspaceTheme.from(base)
        : IkTheme.from(base);
  }

  Widget _home({Widget? routeBody, String routePath = '/'}) => _VideoHome(
    key: _homeKey,
    redesign: widget.redesign,
    workspace: widget.workspace,
    alignToDesign: widget.alignToDesign,
    mobileKeyboardLayout: widget.mobileKeyboardLayout,
    dismissSourceMenuOnBack: widget.dismissSourceMenuOnBack,
    pageInteractionRefinements: widget.pageInteractionRefinements,
    workspacePageRefinements: _newPages,
    quickExperienceRefinements: _newPages && widget.quickExperienceRefinements,
    mobileExperience: widget.mobileExperience,
    routeBody: routeBody,
    routePath: routePath,
    workspaceNavigator: _newPages ? _workspaceNavigator : null,
    preferences: widget.preferences,
    customSourceCredentials:
        widget.customSourceCredentials ??
        const SecureCustomSourceCredentialStore(),
    customSourceDio: widget.customSourceDio ?? Dio(),
    onCustomSourceChanged: widget.onCustomSourceChanged,
    sourceSettings: widget.sourceSettings,
    sourceEngine: widget.sourceEngine,
    catalog: widget.catalog,
    expandedPlatforms: widget.expandedPlatforms,
    windowsAppearance: widget.windowsAppearance,
    mobileAppearance: widget.mobileAppearance,
    unifiedPreferences: widget.unifiedPreferences,
    onThemeChanged: () => setState(() {}),
  );
}

class _VideoHome extends ConsumerStatefulWidget {
  const _VideoHome({
    super.key,
    required this.preferences,
    required this.customSourceCredentials,
    required this.customSourceDio,
    this.onCustomSourceChanged,
    required this.onThemeChanged,
    this.sourceSettings,
    this.sourceEngine,
    this.catalog,
    this.expandedPlatforms = false,
    this.windowsAppearance,
    this.mobileAppearance,
    this.unifiedPreferences,
    this.redesign = false,
    this.workspace = false,
    this.alignToDesign = false,
    this.mobileKeyboardLayout = false,
    this.dismissSourceMenuOnBack = false,
    this.pageInteractionRefinements = false,
    this.workspacePageRefinements = false,
    this.quickExperienceRefinements = false,
    this.mobileExperience = false,
    this.routeBody,
    this.routePath = '/',
    this.workspaceNavigator,
  });
  final VideoPreferences preferences;
  final CustomSourceCredentialStore customSourceCredentials;
  final Dio customSourceDio;
  final VoidCallback? onCustomSourceChanged;
  final VoidCallback onThemeChanged;
  final SourceSettings? sourceSettings;
  final LxSourceEngine? sourceEngine;
  final ExpandedVideoCatalog? catalog;
  final bool expandedPlatforms;
  final WindowsAppearance? windowsAppearance;
  final WindowsAppearance? mobileAppearance;
  final WindowsMusicPreferences? unifiedPreferences;
  final bool redesign;
  final bool workspace;
  final bool alignToDesign;
  final bool mobileKeyboardLayout;
  final bool dismissSourceMenuOnBack;
  final bool pageInteractionRefinements;
  final bool workspacePageRefinements;
  final bool quickExperienceRefinements;
  final bool mobileExperience;
  final Widget? routeBody;
  final String routePath;
  final GlobalKey<NavigatorState>? workspaceNavigator;
  @override
  ConsumerState<_VideoHome> createState() => _VideoHomeState();
}

class _VideoHomeState extends ConsumerState<_VideoHome>
    with WidgetsBindingObserver {
  IkPlayerLyricsPreferences? _playerLyricsPreferences;
  IkPlayerLyricsPreferences get _playerLyricsStyle =>
      _playerLyricsPreferences ??= IkPlayerLyricsPreferences(
        widget.preferences.box,
      );
  final _leaveChecks = <Object, Future<bool> Function()>{};
  bool _leavingWorkspacePage = false;
  bool _desktopLyricsSettingsOpen = false;
  int _imperativePages = 0;
  int _mobileReturnIndex = 0;

  Future<void> _openDesktopLyricsSettings() async {
    if (_windowsPagePreview) {
      await _selectWorkspace(4, section: 'lyrics');
      return;
    }
    if (!widget.quickExperienceRefinements ||
        _leavingWorkspacePage ||
        _desktopLyricsSettingsOpen) {
      return;
    }
    final router = GoRouter.of(context);
    final origin = router.routerDelegate.currentConfiguration;
    if (router.routerDelegate.state.uri.path == '/settings/lyrics') return;
    _desktopLyricsSettingsOpen = true;
    try {
      _leavingWorkspacePage = true;
      try {
        for (final check in List.of(_leaveChecks.values).reversed) {
          if (!await check() || !mounted) return;
          if (!identical(router.routerDelegate.currentConfiguration, origin)) {
            return;
          }
        }
      } finally {
        _leavingWorkspacePage = false;
      }
      if (mounted) await router.push<void>('/settings/lyrics');
    } finally {
      _desktopLyricsSettingsOpen = false;
    }
  }

  Future<bool> _returnToWorkspace() async {
    if (!widget.workspacePageRefinements) return true;
    if (_leavingWorkspacePage) return false;
    final router = GoRouter.of(context);
    final origin = router.routerDelegate.currentConfiguration;
    _leavingWorkspacePage = true;
    try {
      for (final check in List.of(_leaveChecks.values).reversed) {
        if (!await check() || !mounted) return false;
        if (!identical(router.routerDelegate.currentConfiguration, origin)) {
          return false;
        }
      }
      final navigator = widget.workspaceNavigator?.currentState;
      if (navigator == null) return false;
      navigator.popUntil((route) => route.isFirst);
      if (widget.routePath != '/') router.go('/');
      return mounted;
    } finally {
      _leavingWorkspacePage = false;
    }
  }

  Future<void> _selectWorkspace(int index, {String? section}) async {
    if (!await _returnToWorkspace() || !mounted) return;
    setState(() {
      if (widget.mobileExperience && _index < 3 && index >= 3) {
        _mobileReturnIndex = _index;
      }
      if (section != null) {
        _settingsSection = section;
        _settingsSectionRequest++;
      }
      _index = index;
    });
  }

  Future<void> _searchWorkspace(String query) async {
    if (!await _returnToWorkspace() || !mounted) return;
    if (!widget.mobileExperience && query.trim().isNotEmpty) {
      unawaited(ref.read(searchHistoryProvider.notifier).record(query.trim()));
    }
    unawaited(_ikSearch.submit(query));
    setState(() => _index = 1);
  }

  NavigatorState get _contentNavigator =>
      widget.workspaceNavigator?.currentState ?? Navigator.of(context);

  Future<T?> _pushContent<T>(WidgetBuilder builder) async {
    if (!widget.workspacePageRefinements) {
      return Navigator.of(context)
          .push<T>(MaterialPageRoute<T>(builder: builder));
    }
    setState(() => _imperativePages++);
    try {
      return await _contentNavigator.push<T>(
        MaterialPageRoute<T>(builder: builder),
      );
    } finally {
      if (mounted) setState(() => _imperativePages--);
    }
  }

  bool get _windowsPagePreview =>
      ikWindowsPagePreviewEnabled &&
      widget.quickExperienceRefinements &&
      !widget.mobileExperience;

  bool get _refinePageInteractions =>
      widget.workspace &&
      widget.alignToDesign &&
      widget.pageInteractionRefinements;

  WindowsMusicPreferences? get _unifiedPreferences =>
      widget.unifiedPreferences ?? widget.windowsAppearance?.preferences;
  AudioLevel _effectiveQuality(
    PlatformType platform, {
    bool download = false,
  }) =>
      _unifiedPreferences?.quality(platform, download: download) ??
      widget.preferences.quality(platform, download: download);
  late final VideoCatalog _catalog = widget.catalog ?? VideoCatalog();
  List<PlatformType> get _platforms => [
    PlatformType.qq,
    PlatformType.netease,
    if (widget.expandedPlatforms) PlatformType.kugou,
  ];
  final _query = LatestVideoQuery<VideoPage>();
  final _search = TextEditingController();
  final _libraries = <PlatformType, VideoLibrary>{};
  final _syncing = <PlatformType>{};
  final _libraryEpoch = <PlatformType, int>{};
  final _pendingLikes = <String>{};
  var _result = const VideoCatalogViewState();
  var _searchPlatform = PlatformType.qq;
  late var _index = widget.redesign
      ? 0
      : widget.expandedPlatforms
      ? 4
      : 3;
  late final _ikSearch = IkSearchController(
    search: (platform, query, page) async {
      if (platform == PlatformType.local) {
        await ref.read(localMusicProvider.notifier).initialize();
        final songs = ref
            .read(localMusicProvider)
            .songs
            .where(
              (song) =>
                  '${song.name} ${song.artistNames} ${song.album?.name ?? ''}'
                      .toLowerCase()
                      .contains(query.toLowerCase()),
            )
            .toList();
        return VideoPage(
          songs: songs,
          total: songs.length,
          page: 1,
          hasMore: false,
        );
      }
      return _catalog.search(platform, query, page: page);
    },
  );
  var _page = 0;
  var _submitted = false;
  var _localReady = false;
  var _committedQuery = '';
  var _hotTerms = <String>[];
  var _hotLoading = false;
  String? _hotError;
  var _settingsSection = 'audio';
  var _settingsSectionRequest = 0;
  Offset? _workspacePointer;
  final _totals = <PlatformType, int?>{};

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (widget.redesign) {
      widget.windowsAppearance?.addListener(_appearanceChanged);
      widget.sourceSettings?.addListener(_appearanceChanged);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(_initialize());
      });
    } else {
      unawaited(_initialize());
    }
  }

  void _appearanceChanged() {
    if (mounted) setState(() {});
  }

  @override
  void didUpdateWidget(covariant _VideoHome oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.sourceSettings != oldWidget.sourceSettings ||
        widget.redesign != oldWidget.redesign) {
      oldWidget.sourceSettings?.removeListener(_appearanceChanged);
      if (widget.redesign) {
        widget.sourceSettings?.addListener(_appearanceChanged);
      }
    }
    if (oldWidget.redesign != widget.redesign ||
        oldWidget.windowsAppearance != widget.windowsAppearance) {
      if (oldWidget.redesign) {
        oldWidget.windowsAppearance?.removeListener(_appearanceChanged);
      }
      if (widget.redesign) {
        widget.windowsAppearance?.addListener(_appearanceChanged);
      }
    }
  }

  Future<void> _initialize() async {
    unawaited(
      widget.workspace && widget.alignToDesign
          ? _loadAlignedHotTerms()
          : _loadHotTerms(),
    );
    unawaited(_initializeLocal());
    await ref.read(authProvider.notifier).init();
    if (!mounted) return;
    for (final platform in _platforms) {
      if (ref.read(authProvider).isLoggedIn(platform)) {
        unawaited(_sync(platform));
      }
    }
    await ref.read(offlineCacheSettingsProvider.notifier).ready;
    if (!mounted) return;
    if (widget.preferences.box.get('video.cacheInitialized') != true) {
      await ref
          .read(offlineCacheSettingsProvider.notifier)
          .setSizeLimitMb(10240);
      await widget.preferences.box.put('video.cacheInitialized', true);
    }
    await ref.read(downloadProvider.notifier).ready;
    if (!mounted) return;
    unawaited(ref.read(downloadProvider.notifier).refreshCacheUsage());
  }

  Future<void> _loadHotTerms() async {
    try {
      final words = await _catalog.hotSearch();
      if (mounted) setState(() => _hotTerms = words);
    } catch (_) {
      /* 热搜失败仍可手动输入并搜索。 */
    }
  }

  Future<void> _loadAlignedHotTerms() async {
    if (_hotLoading) return;
    setState(() {
      _hotLoading = true;
      _hotError = null;
    });
    try {
      final words = await _catalog.hotSearch();
      if (mounted) setState(() => _hotTerms = words);
    } catch (error) {
      if (mounted) setState(() => _hotError = VideoFailure.from(error).message);
    } finally {
      if (mounted) setState(() => _hotLoading = false);
    }
  }

  Future<void> _initializeLocal() async {
    await ref.read(localMusicProvider.notifier).initialize();
    if (mounted) setState(() => _localReady = true);
  }

  @override
  void dispose() {
    if (widget.redesign) {
      widget.sourceSettings?.removeListener(_appearanceChanged);
      widget.windowsAppearance?.removeListener(_appearanceChanged);
      _ikSearch.dispose();
    }
    _query.invalidate();
    WidgetsBinding.instance.removeObserver(this);
    _search.dispose();
    _playerLyricsPreferences?.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached) {
      unawaited(ref.read(playerProvider.notifier).flushPlaybackMemory());
      unawaited(ref.read(playerProvider.notifier).reassertBackgroundPlayback());
    }
  }

  void _notice(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _runSearch(String text, {bool more = false}) async {
    final keyword = more ? _committedQuery : text.trim();
    if (!more) {
      _query.invalidate();
      _page = 0;
      _committedQuery = keyword;
      setState(() {
        _submitted = keyword.isNotEmpty;
        _totals.clear();
        _result = VideoCatalogViewState(loading: keyword.isNotEmpty);
      });
    } else {
      if (_result.loading || _result.loadingMore || !_result.hasMore) return;
      setState(
        () => _result = VideoCatalogViewState(
          songs: _result.songs,
          total: _result.total,
          hasMore: true,
          loadingMore: true,
        ),
      );
    }
    if (keyword.isEmpty) return;
    FocusManager.instance.primaryFocus?.unfocus();
    final platform = _searchPlatform;
    final requestedPage = _page + 1;
    try {
      final response = await _query.run(() async {
        if (platform == PlatformType.local) {
          await ref.read(localMusicProvider.notifier).initialize();
          final words = keyword.toLowerCase();
          final songs = ref
              .read(localMusicProvider)
              .songs
              .where(
                (s) => '${s.name} ${s.artistNames} ${s.album?.name ?? ''}'
                    .toLowerCase()
                    .contains(words),
              )
              .toList();
          return VideoPage(
            songs: songs,
            total: songs.length,
            page: 1,
            hasMore: false,
          );
        }
        return _catalog.search(platform, keyword, page: requestedPage);
      });
      if (!mounted || response == null) return;
      final songs = <String, Song>{
        for (final song in more ? _result.songs : <Song>[])
          videoSongKey(song): song,
        for (final song in response.songs) videoSongKey(song): song,
      };
      setState(() {
        _page = response.page;
        _totals[platform] = response.total;
        _result = VideoCatalogViewState(
          songs: songs.values.toList(),
          total: response.total,
          hasMore: response.hasMore,
        );
      });
    } catch (error) {
      if (!mounted) return;
      final failure = VideoFailure.from(error);
      setState(
        () => _result = VideoCatalogViewState(
          songs: more ? _result.songs : const [],
          total: _result.total,
          hasMore: more,
          error: failure.message,
          canRetry: failure.canRetry,
        ),
      );
      if (failure.kind == VideoFailureKind.sessionExpired) {
        await ref.read(authProvider.notifier).handleSessionExpired(platform);
      }
    }
  }

  Future<void> _sync(PlatformType platform, {bool showResult = false}) async {
    final user = ref.read(authProvider).userFor(platform);
    if (user == null || _syncing.contains(platform)) return;
    final authEpoch = _authEpoch(platform);
    final epoch = (_libraryEpoch[platform] ?? 0) + 1;
    _libraryEpoch[platform] = epoch;
    bool isCurrent() =>
        mounted &&
        _libraryEpoch[platform] == epoch &&
        _authEpoch(platform) == authEpoch &&
        ref.read(authProvider).userFor(platform)?.id == user.id;
    final previous = _libraries[platform];
    setState(() => _syncing.add(platform));
    void update(VideoLibrary value) {
      if (!isCurrent()) return;
      var visible = value;
      if (platform == PlatformType.kugou &&
          !value.complete &&
          previous != null &&
          previous.songs.isNotEmpty) {
        // 只有完整结果才能确认一首歌已从云收藏移除。
        final known = {
          for (final song in previous.songs) videoSongKey(song): song,
          for (final song in value.songs) videoSongKey(song): song,
        };
        final total = value.total ?? previous.total;
        visible = VideoLibrary(
          songs: List.unmodifiable(known.values),
          total: total != null && total >= known.length ? total : null,
          error: value.error,
        );
      }
      setState(() => _libraries[platform] = visible);
      _pushLikes();
    }

    try {
      final library = await _catalog.syncLikes(
        platform,
        userId: user.id,
        onProgress: update,
      );
      update(library);
      if (isCurrent() &&
          library.error?.kind == VideoFailureKind.sessionExpired) {
        await ref.read(authProvider.notifier).handleSessionExpired(platform);
      } else if (isCurrent() && showResult) {
        if (library.error case final error?) {
          _notice(error.message);
        } else if (library.complete) {
          _notice(
            IkLibraryRevisionStrings.platformLikesSynced(
              videoPlatformLabel(platform),
              library.loaded,
            ),
          );
        }
      }
    } finally {
      if (isCurrent()) setState(() => _syncing.remove(platform));
    }
  }

  Future<void> _account(PlatformType platform) async {
    final user = ref.read(authProvider).userFor(platform);
    if (user == null) {
      await _pushContent<void>((_) => LoginPage(platform: platform));
      if (mounted && ref.read(authProvider).isLoggedIn(platform)) {
        await _sync(platform);
      }
      return;
    }
    if (widget.workspace && widget.alignToDesign) {
      final action = await showContextualDialog<String>(
        context,
        builder: (dialogContext) => SingleChildScrollView(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                ListTile(
                  title: Text(user.nickname),
                  subtitle: Text(videoPlatformLabel(platform)),
                  trailing: IconButton(
                    tooltip: IkStrings.close,
                    onPressed: () => Navigator.of(dialogContext).pop(),
                    icon: const Icon(Icons.close_rounded),
                  ),
                ),
                ListTile(
                  leading: const Icon(Icons.sync),
                  title: const Text(VideoStrings.resyncLikes),
                  onTap: () => Navigator.of(dialogContext).pop('sync'),
                ),
                ListTile(
                  leading: const Icon(Icons.logout),
                  title: const Text(VideoStrings.logout),
                  onTap: () => Navigator.of(dialogContext).pop('logout'),
                ),
              ],
            ),
          ),
        ),
      );
      if (!mounted || action == null) return;
      if (action == 'sync') {
        await _sync(platform);
      } else {
        _libraryEpoch[platform] = (_libraryEpoch[platform] ?? 0) + 1;
        _syncing.remove(platform);
        await ref.read(authProvider.notifier).logout(platform);
        if (mounted) {
          setState(() => _libraries.remove(platform));
          _pushLikes();
        }
      }
      return;
    }
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (sheet) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              title: Text(user.nickname),
              subtitle: Text(videoPlatformLabel(platform)),
            ),
            ListTile(
              leading: const Icon(Icons.sync),
              title: const Text(VideoStrings.resyncLikes),
              onTap: () {
                Navigator.pop(sheet);
                unawaited(_sync(platform));
              },
            ),
            ListTile(
              leading: const Icon(Icons.logout),
              title: const Text(VideoStrings.logout),
              onTap: () async {
                Navigator.pop(sheet);
                _libraryEpoch[platform] = (_libraryEpoch[platform] ?? 0) + 1;
                _syncing.remove(platform);
                await ref.read(authProvider.notifier).logout(platform);
                if (mounted) {
                  setState(() => _libraries.remove(platform));
                  _pushLikes();
                }
              },
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _toggleLike(Song song) async {
    if (song.platform == PlatformType.local) {
      _notice(VideoStrings.localLikeAtSource);
      return;
    }
    if (!ref.read(authProvider).isLoggedIn(song.platform)) {
      await _account(song.platform);
      return;
    }
    final key = videoSongKey(song);
    if (_syncing.contains(song.platform)) {
      _notice(VideoStrings.syncingPleaseWait);
      return;
    }
    final userId = ref.read(authProvider).userFor(song.platform)?.id;
    final authEpoch = _authEpoch(song.platform);
    final epoch = _libraryEpoch[song.platform];
    bool isCurrent() =>
        mounted &&
        ref.read(authProvider).userFor(song.platform)?.id == userId &&
        _authEpoch(song.platform) == authEpoch &&
        _libraryEpoch[song.platform] == epoch;
    if (!_pendingLikes.add(key)) return;
    final existing = _libraries[song.platform] ?? const VideoLibrary();
    final liked = existing.songs.any((s) => videoSongKey(s) == key);
    try {
      await _catalog.setLiked(song, !liked);
      if (!isCurrent()) return;
      final latest = _libraries[song.platform] ?? const VideoLibrary();
      final songs = [...latest.songs]
        ..removeWhere((s) => videoSongKey(s) == key);
      if (!liked) songs.insert(0, song);
      setState(
        () => _libraries[song.platform] = VideoLibrary(
          songs: songs,
          total: latest.total == null ? null : latest.total! + (liked ? -1 : 1),
          complete: latest.complete,
          error: latest.error,
        ),
      );
      ref
          .read(playerProvider.notifier)
          .updateLikedSongs(
            _libraries.values.expand((lib) => lib.songs).toList(),
          );
      _notice(liked ? VideoStrings.unliked : VideoStrings.liked);
    } catch (error) {
      if (isCurrent()) _notice(VideoFailure.from(error).message);
    } finally {
      _pendingLikes.remove(key);
    }
  }

  int? _authEpoch(PlatformType platform) {
    final notifier = ref.read(authProvider.notifier);
    return notifier is VideoAuthNotifier
        ? notifier.sessionEpoch(platform)
        : null;
  }

  void _pushLikes() => ref
      .read(playerProvider.notifier)
      .updateLikedSongs(_libraries.values.expand((lib) => lib.songs).toList());

  Future<void> _kugouPlaylists() async {
    const platform = PlatformType.kugou;
    final user = ref.read(authProvider).userFor(platform);
    if (user == null) {
      await _account(platform);
      return;
    }
    final epoch = _authEpoch(platform);
    final catalog = _catalog;
    if (catalog is! ExpandedVideoCatalog) return;
    bool current() =>
        mounted &&
        _authEpoch(platform) == epoch &&
        ref.read(authProvider).userFor(platform)?.id == user.id;
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => VideoKugouPlaylistsPage(
          isSessionCurrent: current,
          loadPlaylists: () => catalog.kugou.playlists(userId: user.id),
          loadSongs: (playlist) =>
              catalog.kugou.playlistSongs(playlist, userId: user.id),
          onPlay: (song, songs) => unawaited(_play(song, songs)),
          onDownload: (songs) => unawaited(_download(songs)),
        ),
      ),
    );
  }

  void _retrySearch() => unawaited(
    _runSearch(_committedQuery, more: _page > 0 && _result.hasMore),
  );

  Future<void> _play(
    Song song,
    List<Song> songs, {
    bool openPlayer = false,
  }) async {
    if (openPlayer ||
        (!ikWindowsPagePreviewEnabled &&
            !ikAndroidPagePreviewEnabled &&
            !ikIosUiEnabled)) {
      _openPlayer();
    }
    await ref
        .read(playerProvider.notifier)
        .playPlaylist(
          songs,
          startIndex: songs.indexOf(song).clamp(0, songs.length - 1),
        );
  }

  void _openPlayer() {
    if (widget.redesign) {
      if (widget.quickExperienceRefinements &&
          PlatformUtils.isWindows &&
          _leaveChecks.isNotEmpty) {
        unawaited(_openPlayerAfterSourceDraft());
        return;
      }
      context.push('/player');
      return;
    }
    Navigator.of(context)
        .push(MaterialPageRoute<void>(builder: (_) => _playerPage()));
  }

  Future<void> _openPlayerAfterSourceDraft() async {
    if (_leavingWorkspacePage) return;
    final router = GoRouter.of(context);
    final origin = router.routerDelegate.currentConfiguration;
    _leavingWorkspacePage = true;
    try {
      for (final check in List.of(_leaveChecks.values).reversed) {
        if (!await check() ||
            !mounted ||
            !identical(router.routerDelegate.currentConfiguration, origin)) {
          return;
        }
      }
      if (mounted) unawaited(router.push<void>('/player'));
    } finally {
      _leavingWorkspacePage = false;
    }
  }

  Widget _playerPage() => Consumer(
    builder: (context, ref, _) {
      if (widget.mobileExperience) {
        return IkMobilePlayerPage(
          preferCover: ikAndroidPagePreviewEnabled,
          lyricsPreferences: _playerLyricsStyle,
          systemFonts: widget.windowsAppearance?.fonts ?? const [],
          onAudio: () => context.push('/settings/audio'),
          onLyricsSettings: () => context.push('/settings/lyrics'),
          onSleepTimer: () => context.push('/settings/audio'),
          onSongMore: (song) => unawaited(_ikSongMore(song)),
        );
      }
      final player = ref.watch(playerProvider);
      final song = player.currentSong;
      if (song == null) {
        return Scaffold(
          appBar: AppBar(),
          body: const Center(child: Text(VideoStrings.chooseSong)),
        );
      }
      final lyrics = ref.watch(lyricsProvider);
      final info = ref.watch(videoStreamInfoProvider)[videoSongKey(song)];
      final notifier = ref.read(playerProvider.notifier);
      final source = ref.watch(sourcePlaybackViewProvider);
      final showActualSource =
          !source.automatic || (!source.busy && player.error == null);
      final multiSource =
          source.automatic ||
          source.message.isNotEmpty ||
          (notifier is MultiSourceVideoPlayerNotifier &&
              notifier.router.guarded);
      final currentSourceQuality = <String>[
        if (source.format?.isNotEmpty == true) source.format!.toUpperCase(),
        if (source.bitrate != null && source.bitrate! > 0)
          '${(source.bitrate! / 1000).round()} kbps',
      ];
      if (widget.windowsAppearance != null || widget.redesign) {
        final preciseLyrics =
            widget.quickExperienceRefinements &&
            PlatformUtils.isWindows &&
            ref.watch(ikPlaybackClockProvider) != null;
        final visibleLyrics =
            TickerMode.valuesOf(context).enabled &&
            (ModalRoute.isCurrentOf(context) ?? true);
        final timing = preciseLyrics && visibleLyrics
            ? ref.watch(
                ikLyricsFrameProvider.select(
                  (frame) => (
                    index: frame.index,
                    ready: frame.ready,
                    pendingSeek: frame.pendingSeek,
                    offset: frame.offset,
                    lineKey: frame.lineKey,
                    sessionKey: frame.sessionKey,
                  ),
                ),
              )
            : null;
        final document = lyrics.asData?.value;
        final albumId = [
          song.albumId,
          song.album?.id,
        ].whereType<String>().where((id) => id.trim().isNotEmpty).firstOrNull;
        final artistId = [
          song.artistId,
          ...song.artists.map((artist) => artist.id),
        ].whereType<String>().where((id) => id.trim().isNotEmpty).firstOrNull;
        final renderMode = ikWordLyricsPreview
            ? ref.watch(ikLyricsRenderModeProvider)
            : null;
        final page = WindowsPlayerPage(
          applicationFontLabel: widget.windowsAppearance?.activeFontName,
          playbackSpeed: player.playbackSpeed,
          stableLyrics: preciseLyrics,
          activeLyricsIndex: timing?.ready == true ? timing!.index : null,
          lyricsOffset: timing?.offset ?? Duration.zero,
          lyricsClock: preciseLyrics
              ? ref.watch(ikPlaybackClockProvider)
              : null,
          lyricsClockSongKey: lyricsOffsetSongKey(song),
          lyricsClockSessionKey: (timing?.sessionKey, timing?.pendingSeek),
          timingControl: preciseLyrics ? const IkLyricsTimingControl() : null,
          estimatedWordPreview: renderMode == IkLyricsRenderMode.estimated,
          renderMode: renderMode,
          wordPreviewControl: ikWordLyricsPreview
              ? const IkLyricsRenderModeControl()
              : null,
          refinedLayout: widget.quickExperienceRefinements,
          lyricsPreferences: widget.quickExperienceRefinements
              ? _playerLyricsStyle
              : null,
          systemFonts: widget.windowsAppearance?.fonts ?? const [],
          alignToDesign: widget.alignToDesign,
          compactLayout: widget.workspacePageRefinements,
          lyricsAutoResumeDelay: _refinePageInteractions
              ? const Duration(seconds: 3)
              : null,
          onAlbum:
              widget.alignToDesign &&
                  song.platform != PlatformType.local &&
                  albumId != null
              ? () => context.push(
                  Uri(
                    pathSegments: ['', 'album', song.platform.name, albumId],
                    queryParameters: {'name': song.album?.name ?? ''},
                  ).toString(),
                )
              : null,
          onArtist:
              widget.alignToDesign &&
                  song.platform != PlatformType.local &&
                  artistId != null
              ? () => context.push(
                  Uri(
                    pathSegments: ['', 'artist', song.platform.name, artistId],
                  ).toString(),
                )
              : null,
          playbackBar: widget.workspace
              ? _workspacePlaybackBar(
                  alignToDesign: widget.alignToDesign,
                  contextualErrors: widget.workspacePageRefinements,
                  inlineLyrics: false,
                  balancedLayout:
                      widget.quickExperienceRefinements &&
                      PlatformUtils.isDesktop,
                  onOpen: null,
                  onAudio: () => context.push('/settings/audio'),
                  onComments: _windowsPagePreview
                      ? (song) => unawaited(showIkSongComments(context, song))
                      : null,
                )
              : null,
          onDesktopLyrics:
              !_windowsPagePreview &&
                  widget.workspace &&
                  ref.watch(ikLyricsCapabilityProvider).supported &&
                  !ref.watch(ikLyricsActionProvider)
              ? () => ref
                    .read(ikLyricsActionProvider.notifier)
                    .setEnabled(!ref.read(floatingLyricsProvider).enabled)
              : null,
          desktopLyricsEnabled:
              widget.workspace && ref.watch(floatingLyricsProvider).enabled,
          onFloatingLyricsSettings:
              !_windowsPagePreview &&
                  widget.quickExperienceRefinements &&
                  widget.workspace &&
                  ref.watch(ikLyricsCapabilityProvider).supported
              ? () => unawaited(_openDesktopLyricsSettings())
              : null,
          song: song,
          position: player.position,
          duration: player.duration,
          isPlaying: player.isPlaying,
          isLoading: player.isTransitioning,
          error: source.automatic ? null : player.error,
          sourceStatus: source.automatic || source.message.isEmpty
              ? null
              : widget.alignToDesign
              ? _inlineSourceStatus(context, source, notifier)
              : _sourceStatus(context, source, notifier),
          qualityLabel: song.platform == PlatformType.local
              ? VideoStrings.localAudio
              : widget.redesign && multiSource
              ? currentSourceQuality.isEmpty
                    ? VideoStrings.qualityUnknown
                    : currentSourceQuality.join(' · ')
              : source.message.isNotEmpty
              ? SourceStrings.qualityAbove
              : player.error != null
              ? VideoStrings.requestedQuality(
                  WindowsMusicPreferences.qualityName(
                    _effectiveQuality(song.platform),
                  ),
                )
              : videoStreamLabel(info),
          isPreview:
              (widget.redesign ? !multiSource : source.message.isEmpty) &&
              info?.isPreview == true,
          sourceDetails: widget.redesign && showActualSource
              ? WindowsSourceDetails(
                  sourceName: multiSource
                      ? source.sourceName
                      : info?.customSourceName ??
                            videoPlatformLabel(song.platform),
                  format: multiSource ? source.format : info?.actualFormat,
                  bitrate: multiSource ? source.bitrate : info?.actualBitrate,
                  note: !source.automatic && source.message.isNotEmpty
                      ? source.message
                      : !multiSource && info?.isPreview == true
                      ? VideoStrings.previewSuffix
                      : null,
                )
              : null,
          lyrics: document?.lines ?? const [],
          timedLyrics: document?.format.name != 'unknown',
          lyricsLoading: lyrics.isLoading,
          lyricsError: lyrics.hasError ? VideoStrings.lyricsRetry : null,
          onLyricsRetry: () => ref.invalidate(lyricsProvider),
          modeLabel: _modeLabel(player),
          onToggle: notifier.togglePlay,
          onPrevious: notifier.previousFromControl,
          onNext: notifier.nextFromControl,
          onSeek: notifier.seek,
          onQueue: _queue,
          onMode: _mode,
          onQuality: widget.workspace
              ? () => context.push('/settings/audio')
              : () => _quality(song.platform, false),
        );
        return ref.watch(ikPlayerLyricBrowseTimeProvider)
            ? IkLyricBrowseScope(child: page)
            : page;
      }
      return VideoPlayerPage(
        song: song,
        enableArtworkBackdrop: true,
        position: player.position,
        duration: player.duration,
        isPlaying: player.isPlaying,
        isLoading: player.isTransitioning,
        error: player.error,
        sourceStatus: source.message.isEmpty
            ? null
            : _sourceStatus(context, source, notifier),
        qualityLabel: song.platform == PlatformType.local
            ? VideoStrings.localAudio
            : source.message.isNotEmpty
            ? SourceStrings.qualityAbove
            : player.error != null
            ? VideoStrings.requestedQuality(
                widget.preferences
                    .quality(song.platform)
                    .displayNameFor(song.platform),
              )
            : videoStreamLabel(info),
        isPreview: source.message.isEmpty && info?.isPreview == true,
        lyrics: lyrics.asData?.value?.lines ?? const [],
        lyricsLoading: lyrics.isLoading,
        lyricsError: lyrics.hasError ? VideoStrings.lyricsRetry : null,
        modeLabel: _modeLabel(player),
        onToggle: notifier.togglePlay,
        onPrevious: notifier.skipToPrevious,
        onNext: notifier.skipToNext,
        onSeek: notifier.seek,
        onQueue: _queue,
        onMode: _mode,
        onQuality: () => _quality(song.platform, false),
      );
    },
  );

  Widget _sourceStatus(
    BuildContext context,
    SourcePlaybackView source,
    PlayerNotifier notifier,
  ) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          source.message,
          maxLines: 3,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontSize: 12),
        ),
        Wrap(
          alignment: WrapAlignment.center,
          children: [
            if (source.details.isNotEmpty)
              TextButton(
                onPressed: () => showDialog<void>(
                  context: context,
                  builder: (dialog) => AlertDialog(
                    title: const Text(SourceStrings.attemptDetails),
                    content: SingleChildScrollView(child: Text(source.details)),
                    actions: [
                      TextButton(
                        onPressed: () => Navigator.pop(dialog),
                        child: const Text(SourceStrings.close),
                      ),
                    ],
                  ),
                ),
                child: const Text(SourceStrings.details),
              ),
            if (source.canContinue &&
                notifier is MultiSourceVideoPlayerNotifier)
              TextButton(
                onPressed: source.busy ? null : notifier.continueSources,
                child: const Text(SourceStrings.continueSources),
              ),
          ],
        ),
      ],
    ),
  );

  Widget _inlineSourceStatus(
    BuildContext context,
    SourcePlaybackView source,
    PlayerNotifier notifier,
  ) => Column(
    key: const ValueKey('ik-inline-source-status'),
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(source.message, style: const TextStyle(fontSize: 12)),
      if (source.busy)
        const Padding(
          padding: EdgeInsets.symmetric(vertical: 8),
          child: LinearProgressIndicator(),
        ),
      if (source.details.isNotEmpty) ...[
        const SizedBox(height: 12),
        const Text(
          SourceStrings.attemptDetails,
          style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 6),
        SelectableText(
          source.details,
          style: TextStyle(
            fontSize: 12,
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
        ),
      ],
      if (source.canContinue && notifier is MultiSourceVideoPlayerNotifier)
        TextButton(
          onPressed: source.busy ? null : notifier.continueSources,
          child: const Text(SourceStrings.continueSources),
        ),
    ],
  );

  String _modeLabel(PlayerState player) => player.isShuffle
      ? VideoStrings.shuffle
      : switch (player.repeatMode) {
          RepeatMode.off => VideoStrings.sequential,
          RepeatMode.all => VideoStrings.repeatAll,
          RepeatMode.one => VideoStrings.repeatOne,
        };
  void _mode() {
    final player = ref.read(playerProvider);
    final notifier = ref.read(playerProvider.notifier);
    if (player.isShuffle) {
      notifier.toggleShuffle();
    } else if (player.repeatMode == RepeatMode.one) {
      notifier.cycleRepeatMode();
      notifier.toggleShuffle();
    } else {
      notifier.cycleRepeatMode();
    }
  }

  void _queue() {
    if (widget.workspace) {
      showIkQueue(context);
      return;
    }
    if (widget.redesign && MediaQuery.sizeOf(context).width >= 840) {
      context.push('/queue');
      return;
    }
    _legacyQueue();
  }

  void _legacyQueue() => showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (_) => Consumer(
      builder: (context, ref, _) {
        final player = ref.watch(playerProvider);
        return SafeArea(
          child: SizedBox(
            height: MediaQuery.sizeOf(context).height * .65,
            child: Column(
              children: [
                ListTile(
                  title: Text(VideoStrings.queueCount(player.playlist.length)),
                  trailing: TextButton(
                    onPressed: player.playlist.isEmpty
                        ? null
                        : () => ref.read(playerProvider.notifier).clearQueue(),
                    child: const Text(VideoStrings.clear),
                  ),
                ),
                Expanded(
                  child: player.playlist.isEmpty
                      ? const Center(child: Text(VideoStrings.emptyQueue))
                      : ReorderableListView.builder(
                          itemCount: player.playlist.length,
                          onReorderItem: (from, to) => ref
                              .read(playerProvider.notifier)
                              .moveInQueue(from, to),
                          itemBuilder: (context, index) {
                            final song = player.playlist[index];
                            return ListTile(
                              key: ValueKey('$index:${videoSongKey(song)}'),
                              selected: index == player.currentIndex,
                              title: Text(
                                song.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                              subtitle: Text(song.artistNames, maxLines: 1),
                              onTap: () => ref
                                  .read(playerProvider.notifier)
                                  .playAtIndex(index),
                              trailing: IconButton(
                                tooltip: VideoStrings.removeFromQueue,
                                icon: const Icon(Icons.close, size: 18),
                                onPressed: () => ref
                                    .read(playerProvider.notifier)
                                    .removeFromQueue(song.dedupeKey),
                              ),
                            );
                          },
                        ),
                ),
              ],
            ),
          ),
        );
      },
    ),
  );

  Future<bool> _windowsQuality(bool download) async {
    if (widget.workspace && widget.alignToDesign) {
      return _alignedWindowsQuality(download);
    }
    final preferences = _unifiedPreferences!;
    final highest = preferences.sources?.value.highestQuality == true;
    final selected = await showModalBottomSheet<(AudioLevel?, bool)>(
      context: context,
      showDragHandle: true,
      builder: (sheet) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            ListTile(
              title: Text(
                download
                    ? WindowsMusicStrings.downloadQuality
                    : WindowsMusicStrings.playQuality,
              ),
            ),
            if (!download && preferences.sources != null)
              ListTile(
                title: const Text(WindowsMusicStrings.highest),
                trailing: highest ? const Icon(Icons.check) : null,
                onTap: () => Navigator.pop(sheet, (null, true)),
              ),
            for (final level in [
              AudioLevel.low,
              AudioLevel.high,
              AudioLevel.lossless,
              AudioLevel.hires,
              AudioLevel.master,
            ])
              ListTile(
                title: Text(WindowsMusicPreferences.qualityName(level)),
                trailing:
                    (download || !highest) &&
                        preferences.qualityLabel(download: download) ==
                            WindowsMusicPreferences.qualityName(level)
                    ? const Icon(Icons.check)
                    : null,
                onTap: () => Navigator.pop(sheet, (level, false)),
              ),
          ],
        ),
      ),
    );
    if (selected == null) return false;
    try {
      await preferences.setQuality(
        selected.$1,
        download: download,
        highest: selected.$2,
      );
    } on DesktopConfigurationException catch (error) {
      _notice(error.toString());
      return false;
    }
    if (!mounted) return true;
    setState(() {});
    final song = ref.read(playerProvider).currentSong;
    if (!download && song != null && song.platform != PlatformType.local) {
      await ref
          .read(playerProvider.notifier)
          .switchQuality(_effectiveQuality(song.platform));
    }
    return true;
  }

  Future<bool> _alignedWindowsQuality(bool download) async {
    final preferences = _unifiedPreferences!;
    final managed =
        preferences is IkManagedMusicPreferences &&
            preferences.supportsSmartBalanced
        ? preferences
        : null;
    final highest =
        preferences.sources?.value.highestQuality == true &&
        managed?.smartBalanced != true;
    final selected = await showContextualDialog<(AudioLevel?, bool)>(
      context,
      builder: (dialogContext) => SingleChildScrollView(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                title: Text(
                  download
                      ? WindowsMusicStrings.downloadQuality
                      : WindowsMusicStrings.playQuality,
                ),
                trailing: IconButton(
                  tooltip: IkStrings.close,
                  onPressed: () => Navigator.of(dialogContext).pop(),
                  icon: const Icon(Icons.close_rounded),
                ),
              ),
              if (!download && managed != null)
                ListTile(
                  title: const Text(WindowsMusicStrings.balanced),
                  trailing: managed.smartBalanced
                      ? const Icon(Icons.check)
                      : null,
                  onTap: () => Navigator.of(dialogContext).pop((null, false)),
                ),
              if (!download && preferences.sources != null)
                ListTile(
                  title: const Text(WindowsMusicStrings.highest),
                  trailing: highest ? const Icon(Icons.check) : null,
                  onTap: () => Navigator.of(dialogContext).pop((null, true)),
                ),
              for (final level in [
                AudioLevel.low,
                AudioLevel.high,
                AudioLevel.lossless,
                AudioLevel.hires,
                AudioLevel.master,
              ])
                ListTile(
                  title: Text(WindowsMusicPreferences.qualityName(level)),
                  trailing:
                      (download || !highest) &&
                          preferences.qualityLabel(download: download) ==
                              WindowsMusicPreferences.qualityName(level)
                      ? const Icon(Icons.check)
                      : null,
                  onTap: () => Navigator.of(dialogContext).pop((level, false)),
                ),
            ],
          ),
        ),
      ),
    );
    if (selected == null) return false;
    try {
      if (!download && selected == (null, false) && managed != null) {
        if (!managed.smartBalanced) await managed.setSmartBalanced(true);
        if (mounted) setState(() {});
        return true;
      }
      await preferences.setQuality(
        selected.$1,
        download: download,
        highest: selected.$2,
      );
    } on DesktopConfigurationException catch (error) {
      _notice(error.toString());
      return false;
    }
    if (!mounted) return true;
    setState(() {});
    final song = ref.read(playerProvider).currentSong;
    if (!download && song != null && song.platform != PlatformType.local) {
      await ref
          .read(playerProvider.notifier)
          .switchQuality(_effectiveQuality(song.platform));
    }
    return true;
  }

  Widget _settingsPage() {
    final auth = ref.watch(authProvider);
    final downloads = ref.watch(downloadProvider);
    final cache = ref.watch(offlineCacheSettingsProvider);
    return _myPage(
      VideoMyPage(
        platforms: _platforms,
        localSongCount: _localReady
            ? ref.watch(localMusicProvider).songs.length
            : null,
        accounts: {
          for (final platform in _platforms)
            if (auth.userFor(platform) case final user?)
              platform: VideoAccountSummary(
                nickname: user.nickname,
                avatarUrl: user.avatarUrl,
                loaded: _libraries[platform]?.loaded ?? 0,
                total: _libraries[platform]?.total,
                complete: _libraries[platform]?.complete ?? false,
              ),
        },
        cacheLabel:
            '${_mb(downloads.estimatedOfflineCacheBytes)} / ${cache.sizeLimitMb} MB',
        downloadLabel: VideoStrings.taskCount(downloads.tasks.length),
        themeLabel: switch (widget.preferences.theme) {
          'dark' => VideoStrings.darkTheme,
          'system' => VideoStrings.systemTheme,
          _ => VideoStrings.lightTheme,
        },
        qualityLabels: {
          for (final platform in _platforms) ...{
            '${platform.name}:play':
                widget.sourceSettings?.value.highestQuality == true
                ? SourceStrings.highest
                : widget.preferences.quality(platform).displayNameFor(platform),
            '${platform.name}:download': widget.preferences
                .quality(platform, download: true)
                .displayNameFor(platform),
          },
        },
        customSourceLabel: _customSourceLabel,
        onAccount: _account,
        onQuality: _quality,
        onCache: _cache,
        onDownloads: _downloads,
        onDirectory: widget.windowsAppearance == null
            ? _directory
            : _windowsDirectory,
        onTheme: _theme,
        onLocal: _local,
        onCustomSource: _customSource,
      ),
    );
  }

  Widget _myPage(VideoMyPage settings) {
    final appearance = widget.windowsAppearance;
    if (appearance == null && !widget.redesign) return settings;
    return WindowsMyPage(
      settings: settings,
      showBrandSubtitle: !widget.redesign,
      showDesktopAppearance: appearance != null || !widget.redesign,
      extraEntries: widget.redesign
          ? [
              for (final entry in [
                (IkStrings.stats, '/listening-stats', Icons.insights),
                (IkStrings.smart, '/smart-playlists', Icons.auto_awesome),
                (IkStrings.backup, '/backup', Icons.backup_outlined),
                (IkStrings.audio, '/settings/audio', Icons.equalizer),
                (
                  IkStrings.floating,
                  '/settings/floating-lyrics',
                  Icons.picture_in_picture_alt_outlined,
                ),
              ])
                ListTile(
                  leading: Icon(entry.$3),
                  title: Text(entry.$1),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => context.push(entry.$2),
                ),
            ]
          : const [],
      showWindowSettings: appearance != null,
      playQuality:
          _unifiedPreferences?.qualityLabel() ??
          _effectiveQuality(PlatformType.qq).displayNameFor(PlatformType.qq),
      downloadQuality:
          _unifiedPreferences?.qualityLabel(download: true) ??
          _effectiveQuality(
            PlatformType.qq,
            download: true,
          ).displayNameFor(PlatformType.qq),
      onQuality: (download) => _unifiedPreferences == null
          ? _quality(PlatformType.qq, download)
          : _windowsQuality(download),
      backgroundLabel: appearance?.backgroundFile == null
          ? WindowsMusicStrings.defaultBackground
          : WindowsMusicStrings.savedBackground,
      fontLabel:
          (widget.redesign
              ? appearance?.currentFontLabel
              : appearance?.fontLabel) ??
          WindowsMusicStrings.defaultFont,
      closeAction:
          appearance?.preferences.closeAction ?? WindowsCloseAction.minimize,
      nativeAvailable: appearance?.nativeAvailable ?? false,
      errors: [
        for (final error in [
          appearance?.preferences.loadError,
          appearance?.backgroundError,
          appearance?.fontError,
          appearance?.nativeError,
        ].whereType<DesktopFailure>().toSet())
          WindowsMusicStrings.failure(error),
      ],
      onBackground: appearance == null
          ? null
          : () => showWindowsBackgroundPicker(context, appearance),
      onFont: appearance == null
          ? null
          : () => showWindowsFontPicker(
              context,
              appearance,
              preserveTheme: widget.redesign,
            ),
      onClose: appearance == null
          ? null
          : () => showWindowsClosePicker(context, appearance),
      onRetryNative: appearance?.initialize,
      onExit: () async {
        try {
          await appearance?.window.exitApplication();
        } on DesktopConfigurationException catch (error) {
          _notice(error.toString());
        }
      },
    );
  }

  Widget _workspaceSettings([String? section]) => IkSettingsWorkspace(
    syncStatus: _windowsPagePreview
        ? (p) => _libraries[p]?.error?.message
        : null,
    syncingPlatforms: _windowsPagePreview ? _syncing : const {},
    alignToDesign: widget.alignToDesign,
    fixedNavigation:
        widget.quickExperienceRefinements && PlatformUtils.isWindows,
    active:
        section != null ||
        (_index == 4 && widget.routePath == '/' && _imperativePages == 0),
    sourceBuilder:
        widget.quickExperienceRefinements &&
            PlatformUtils.isWindows &&
            widget.sourceSettings != null &&
            widget.sourceEngine != null
        ? (_) => _embeddedSourceManager()
        : null,
    sourceWithQualityBuilder:
        widget.quickExperienceRefinements &&
            PlatformUtils.isWindows &&
            widget.sourceSettings != null &&
            widget.sourceEngine != null &&
            widget.sourceSettings is IkManagedSourceSettings &&
            (widget.sourceSettings! as IkManagedSourceSettings)
                .enableSmartBalanced
        ? (_, quality) => _embeddedSourceManager(qualityControl: quality)
        : null,
    refinedLyrics: widget.quickExperienceRefinements,
    preferences: widget.preferences,
    unified: _unifiedPreferences,
    appearance: widget.windowsAppearance,
    initialSection: section ?? _settingsSection,
    sectionRequest: section == null ? _settingsSectionRequest : 0,
    onThemeChanged: widget.onThemeChanged,
    onAccount: _account,
    onSync: (platform) =>
        _sync(platform, showResult: platform == PlatformType.kugou),
    onSources: _customSource,
    onDirectory: widget.windowsAppearance == null
        ? _directory
        : _windowsDirectory,
    onDownloads: _downloads,
    onCache: () => context.push('/offline-cache'),
  );

  Widget _mobileSettingsPage(String section) {
    return Builder(
      builder: (pageContext) => Theme(
        data: ikAndroidPagePreviewEnabled || ikIosUiEnabled
            ? IkTheme.mobileSettings(Theme.of(pageContext))
            : Theme.of(pageContext),
        child: Scaffold(
          key: ValueKey('ik-mobile-settings-section-$section'),
          appBar: AppBar(
            title: Text(
              IkMobileStrings.sections[section] ?? IkWorkspaceStrings.settings,
            ),
          ),
          body: SafeArea(
            top: false,
            child: IkSettingsWorkspace.mobile(
              preferences: widget.preferences,
              unified: _unifiedPreferences,
              appearance: widget.mobileAppearance ?? widget.windowsAppearance,
              initialSection: section,
              refinedLyrics: widget.quickExperienceRefinements,
              onThemeChanged: widget.onThemeChanged,
              onAccount: _account,
              onSync: (platform) =>
                  _sync(platform, showResult: platform == PlatformType.kugou),
              onSources: _customSource,
              onDirectory: _directory,
              onDownloads: _downloads,
              onOpenPlayer: ikIosUiEnabled
                  ? () => context.push('/player')
                  : null,
              onCache: () => context.push('/offline-cache'),
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _quality(PlatformType platform, bool download) async {
    if (platform == PlatformType.local) return;
    if (_unifiedPreferences != null) {
      await _windowsQuality(download);
      return;
    }
    if (widget.workspace && widget.alignToDesign) {
      await _alignedPlatformQuality(platform, download);
      return;
    }
    var highest = false;
    final selected = await showModalBottomSheet<AudioLevel>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            ListTile(
              title: Text(
                VideoStrings.qualityPickerTitle(
                  videoPlatformLabel(platform),
                  download,
                ),
              ),
              subtitle: const Text(VideoStrings.qualityPermissions),
            ),
            if (!download && widget.sourceSettings != null)
              ListTile(
                title: const Text(SourceStrings.highest),
                trailing: widget.sourceSettings!.value.highestQuality
                    ? const Icon(Icons.check)
                    : null,
                onTap: () {
                  highest = true;
                  Navigator.pop(context);
                },
              ),
            for (final level in [
              AudioLevel.low,
              AudioLevel.high,
              AudioLevel.lossless,
              AudioLevel.hires,
              AudioLevel.master,
            ])
              ListTile(
                title: Text(level.displayNameFor(platform)),
                trailing:
                    (download ||
                            widget.sourceSettings?.value.highestQuality !=
                                true) &&
                        widget.preferences.quality(
                              platform,
                              download: download,
                            ) ==
                            level
                    ? const Icon(Icons.check, color: VideoTheme.primary)
                    : null,
                onTap: () => Navigator.pop(context, level),
              ),
          ],
        ),
      ),
    );
    if (selected == null && !highest) return;
    final settings = widget.sourceSettings;
    if (!download && settings != null) {
      await settings.save(settings.value.copyWith(highestQuality: highest));
    }
    if (selected != null) {
      await widget.preferences.setQuality(
        platform,
        selected,
        download: download,
      );
    }
    if (!mounted) return;
    setState(() {});
    if (!download &&
        ref.read(playerProvider).currentSong?.platform == platform) {
      await ref
          .read(playerProvider.notifier)
          .switchQuality(selected ?? widget.preferences.quality(platform));
    }
  }

  Future<void> _alignedPlatformQuality(
    PlatformType platform,
    bool download,
  ) async {
    final selected = await showContextualDialog<(AudioLevel?, bool)>(
      context,
      builder: (dialogContext) => SingleChildScrollView(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                title: Text(
                  VideoStrings.qualityPickerTitle(
                    videoPlatformLabel(platform),
                    download,
                  ),
                ),
                subtitle: const Text(VideoStrings.qualityPermissions),
                trailing: IconButton(
                  tooltip: IkStrings.close,
                  onPressed: () => Navigator.of(dialogContext).pop(),
                  icon: const Icon(Icons.close_rounded),
                ),
              ),
              if (!download && widget.sourceSettings != null)
                ListTile(
                  title: const Text(SourceStrings.highest),
                  trailing: widget.sourceSettings!.value.highestQuality
                      ? const Icon(Icons.check)
                      : null,
                  onTap: () => Navigator.of(dialogContext).pop((null, true)),
                ),
              for (final level in [
                AudioLevel.low,
                AudioLevel.high,
                AudioLevel.lossless,
                AudioLevel.hires,
                AudioLevel.master,
              ])
                ListTile(
                  title: Text(level.displayNameFor(platform)),
                  trailing:
                      (download ||
                              widget.sourceSettings?.value.highestQuality !=
                                  true) &&
                          widget.preferences.quality(
                                platform,
                                download: download,
                              ) ==
                              level
                      ? const Icon(Icons.check)
                      : null,
                  onTap: () => Navigator.of(dialogContext).pop((level, false)),
                ),
            ],
          ),
        ),
      ),
    );
    if (selected == null) return;
    final settings = widget.sourceSettings;
    if (!download && settings != null) {
      await settings.save(settings.value.copyWith(highestQuality: selected.$2));
    }
    if (selected.$1 != null) {
      await widget.preferences.setQuality(
        platform,
        selected.$1!,
        download: download,
      );
    }
    if (!mounted) return;
    setState(() {});
    if (!download &&
        ref.read(playerProvider).currentSong?.platform == platform) {
      await ref
          .read(playerProvider.notifier)
          .switchQuality(selected.$1 ?? widget.preferences.quality(platform));
    }
  }

  Future<void> _download(List<Song> songs) async {
    if (songs.isEmpty) return;
    final notifier = ref.read(downloadProvider.notifier);
    if (widget.alignToDesign) {
      final report = await submitIkDownloads(
        songs: songs,
        qualityFor: (song) => _effectiveQuality(song.platform, download: true),
        readTasks: () => ref.read(downloadProvider).tasks,
        start: notifier.startDownload,
        ready: notifier.ready,
      );
      if (!mounted) return;
      _notice(
        IkAlignmentStrings.submission(
          added: report.added,
          existing: report.existing,
          retried: report.retried,
          failed: report.failed,
        ),
      );
      return;
    }
    for (final song in songs) {
      await notifier.startDownload(
        song,
        _effectiveQuality(song.platform, download: true),
      );
    }
    _notice(VideoStrings.downloadsSubmitted(songs.length));
  }

  void _songMore(Song song) => showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    builder: (sheet) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ListTile(title: Text(song.name), subtitle: Text(song.artistNames)),
          ListTile(
            leading: const Icon(Icons.favorite_outline),
            title: const Text(VideoStrings.toggleLike),
            onTap: () {
              Navigator.pop(sheet);
              unawaited(_toggleLike(song));
            },
          ),
          if (song.platform != PlatformType.local)
            ListTile(
              leading: const Icon(Icons.download_outlined),
              title: const Text(VideoStrings.downloadSong),
              onTap: () {
                Navigator.pop(sheet);
                unawaited(_download([song]));
              },
            ),
        ],
      ),
    ),
  );

  Future<void> _ikSongMore(Song song, {BuildContext? menuContext}) async {
    if (IkSongTableScope.isEnabled(context)) {
      await _unifiedSongMore(song, menuContext: menuContext ?? context);
      return;
    }
    final local = ref.read(likesProvider).songs.contains(song);
    final action = widget.workspace
        ? await _workspaceSongMenu(song, local, anchorContext: menuContext)
        : await showModalBottomSheet<String>(
            context: context,
            showDragHandle: true,
            builder: (sheet) => SafeArea(
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    ListTile(
                      title: Text(song.name),
                      subtitle: Text(song.artistNames),
                    ),
                    ListTile(
                      leading: const Icon(Icons.favorite_outline),
                      title: Text(
                        local ? IkStrings.removeLocal : IkStrings.saveLocal,
                      ),
                      onTap: () => Navigator.pop(sheet, 'local'),
                    ),
                    if (song.platform != PlatformType.local)
                      ListTile(
                        leading: const Icon(Icons.cloud_outlined),
                        title: const Text(VideoStrings.toggleLike),
                        onTap: () => Navigator.pop(sheet, 'like'),
                      ),
                    ListTile(
                      leading: const Icon(Icons.album_outlined),
                      title: const Text(IkStrings.album),
                      enabled:
                          (song.albumId ?? song.album?.id ?? '').isNotEmpty,
                      onTap: () => Navigator.pop(sheet, 'album'),
                    ),
                    for (final artist in song.artists.where(
                      (value) => value.id.isNotEmpty,
                    ))
                      ListTile(
                        leading: const Icon(Icons.person_outline),
                        title: Text('${IkStrings.artist} · ${artist.name}'),
                        onTap: () =>
                            Navigator.pop(sheet, 'artist:${artist.id}'),
                      ),
                    if (song.platform != PlatformType.local)
                      ListTile(
                        leading: const Icon(Icons.download_outlined),
                        title: const Text(VideoStrings.downloadSong),
                        onTap: () => Navigator.pop(sheet, 'download'),
                      ),
                  ],
                ),
              ),
            ),
          );
    if (!mounted || action == null) return;
    if (action == 'local') {
      await ref.read(likesProvider.notifier).toggleLike(song);
    } else if (action == 'like') {
      await _toggleLike(song);
    } else if (action == 'download') {
      await _download([song]);
    } else if (action == 'album') {
      await context.push<void>(
        Uri(
          pathSegments: [
            '',
            'album',
            song.platform.name,
            song.albumId ?? song.album!.id,
          ],
          queryParameters: {'name': song.album?.name ?? ''},
        ).toString(),
      );
    } else if (action.startsWith('artist:')) {
      await context.push<void>(
        Uri(
          pathSegments: ['', 'artist', song.platform.name, action.substring(7)],
        ).toString(),
      );
    }
  }

  Future<void> _unifiedSongMore(
    Song song, {
    required BuildContext menuContext,
    Offset? position,
    List<SongMenuExtraAction> extraActions = const [],
  }) async {
    final liked = ref
        .read(likesProvider)
        .songs
        .any((value) => value.id == song.id && value.platform == song.platform);
    final downloaded = ref
        .read(downloadProvider)
        .tasks
        .any(
          (task) =>
              task.song.id == song.id &&
              task.song.platform == song.platform &&
              task.status == DownloadStatus.completed,
        );
    final albumId = song.albumId ?? song.album?.id ?? '';
    await showIkMobileSongMenu(
      menuContext,
      ref,
      song: song,
      onDownload: () => _download([song]),
      position: position,
      isLiked: liked,
      isDownloaded: downloaded,
      isLocal: song.platform == PlatformType.local,
      extraActions: [
        if (song.platform != PlatformType.local &&
            (_windowsPagePreview ||
                (widget.mobileExperience &&
                    (ikAndroidPagePreviewEnabled || ikIosUiEnabled))))
          SongMenuExtraAction(
            label: IkSongCommentStrings.title,
            icon: Icons.sms_outlined,
            iconWidget: IkSongCommentIcon(
              size: widget.mobileExperience ? 24 : 18,
            ),
            onSelected: () async {
              await showIkSongComments(
                menuContext,
                song,
                mobile: widget.mobileExperience,
              );
              return const SongActionResult();
            },
          ),
        if (song.platform == PlatformType.local)
          SongMenuExtraAction(
            label: liked ? IkStrings.removeLocal : IkStrings.saveLocal,
            icon: Icons.favorite_outline,
            onSelected: () async {
              await ref.read(likesProvider.notifier).toggleLike(song);
              return const SongActionResult();
            },
          ),
        if (song.platform != PlatformType.local)
          SongMenuExtraAction(
            label: VideoStrings.toggleLike,
            icon: Icons.cloud_outlined,
            onSelected: () async {
              await _toggleLike(song);
              return const SongActionResult();
            },
          ),
        SongMenuExtraAction(
          label: IkStrings.album,
          icon: Icons.album_outlined,
          enabled: albumId.isNotEmpty,
          onSelected: () async {
            await context.push<void>(
              Uri(
                pathSegments: ['', 'album', song.platform.name, albumId],
                queryParameters: {'name': song.album?.name ?? ''},
              ).toString(),
            );
            return const SongActionResult();
          },
        ),
        for (final artist in song.artists.where((value) => value.id.isNotEmpty))
          SongMenuExtraAction(
            label: '${IkStrings.artist} · ${artist.name}',
            icon: Icons.person_outline,
            onSelected: () async {
              await context.push<void>(
                Uri(pathSegments: ['', 'artist', song.platform.name, artist.id])
                    .toString(),
              );
              return const SongActionResult();
            },
          ),
        ...extraActions,
      ],
    );
  }

  Future<String?> _workspaceSongMenu(
    Song song,
    bool local, {
    BuildContext? anchorContext,
  }) {
    final size = MediaQuery.sizeOf(context);
    final point = _workspacePointer ?? Offset(size.width / 2, size.height / 2);
    PopupMenuItem<String> item(
      String value,
      String label,
      IconData icon, {
      bool enabled = true,
    }) => PopupMenuItem(
      value: value,
      enabled: enabled,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          SizedBox(
            width: 22,
            height: 22,
            child: Center(child: Icon(icon, size: 18)),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(label, maxLines: 2, overflow: TextOverflow.ellipsis),
          ),
        ],
      ),
    );
    return showMenu<String>(
      context: context,
      useRootNavigator: anchorContext != null,
      position: anchorContext == null
          ? RelativeRect.fromLTRB(
              point.dx,
              point.dy,
              size.width - point.dx,
              size.height - point.dy,
            )
          : null,
      positionBuilder: anchorContext == null
          ? null
          : (_, _) {
              final overlay =
                  Navigator.of(
                        context,
                        rootNavigator: true,
                      ).overlay!.context.findRenderObject()!
                      as RenderBox;
              final box = anchorContext.mounted
                  ? anchorContext.findRenderObject()
                  : null;
              if (box is! RenderBox || !box.hasSize || !box.attached) {
                return RelativeRect.fromRect(
                  Rect.fromCenter(
                    center: overlay.size.center(Offset.zero),
                    width: 0,
                    height: 0,
                  ),
                  Offset.zero & overlay.size,
                );
              }
              final bottom = box.localToGlobal(
                box.size.bottomLeft(Offset.zero),
                ancestor: overlay,
              );
              return RelativeRect.fromRect(
                Rect.fromLTWH(bottom.dx, bottom.dy, box.size.width, 0),
                Offset.zero & overlay.size,
              );
            },
      constraints: const BoxConstraints(minWidth: 220, maxWidth: 300),
      items: [
        PopupMenuItem<String>(
          enabled: false,
          child: Text(song.name, maxLines: 1, overflow: TextOverflow.ellipsis),
        ),
        const PopupMenuDivider(),
        item(
          'local',
          local ? IkStrings.removeLocal : IkStrings.saveLocal,
          Icons.favorite_border,
        ),
        if (song.platform != PlatformType.local)
          item('like', VideoStrings.toggleLike, Icons.cloud_outlined),
        item(
          'album',
          IkStrings.album,
          Icons.album_outlined,
          enabled: (song.albumId ?? song.album?.id ?? '').isNotEmpty,
        ),
        for (final artist in song.artists.where((value) => value.id.isNotEmpty))
          item(
            'artist:${artist.id}',
            '${IkStrings.artist} · ${artist.name}',
            Icons.person_outline,
          ),
        if (song.platform != PlatformType.local)
          item('download', VideoStrings.downloadSong, Icons.download_outlined),
      ],
    );
  }

  void _downloads() {
    if (widget.alignToDesign && widget.workspace) {
      context.push('/downloads');
      return;
    }
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => Consumer(
          builder: (context, ref, _) {
            final state = ref.watch(downloadProvider);
            final notifier = ref.read(downloadProvider.notifier);
            return Scaffold(
              appBar: AppBar(
                title: const Text(VideoStrings.downloadManagement),
              ),
              body: state.tasks.isEmpty
                  ? const Center(child: Text(VideoStrings.noDownloads))
                  : ListView(
                      children: [
                        if (state.queueBlockedReason != null)
                          ListTile(title: Text(state.queueBlockedReason!)),
                        for (final task in state.tasks.reversed)
                          ListTile(
                            title: Text(task.song.name),
                            onTap: task.status == DownloadStatus.completed
                                ? () => _playDownload(task)
                                : null,
                            subtitle: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  task.error ??
                                      switch (task.status) {
                                        DownloadStatus.waiting =>
                                          VideoStrings.waitingDownload,
                                        DownloadStatus.downloading =>
                                          VideoStrings.downloadProgress(
                                            (task.progress * 100)
                                                .toStringAsFixed(0),
                                          ),
                                        DownloadStatus.paused =>
                                          VideoStrings.paused,
                                        DownloadStatus.completed =>
                                          VideoStrings.downloadedPath(
                                            task.filePath,
                                          ),
                                        DownloadStatus.failed =>
                                          VideoStrings.downloadFailed,
                                      },
                                  style: TextStyle(
                                    fontSize: VideoTheme.readableSize(
                                      context,
                                      11,
                                    ),
                                  ),
                                ),
                                if (widget.windowsAppearance != null)
                                  Text(
                                    WindowsMusicPreferences.qualityName(
                                      task.quality,
                                    ),
                                    style: TextStyle(
                                      fontSize: VideoTheme.readableSize(
                                        context,
                                        11,
                                      ),
                                    ),
                                  ),
                                if (task.status == DownloadStatus.downloading)
                                  LinearProgressIndicator(value: task.progress),
                              ],
                            ),
                            trailing: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                if (task.status == DownloadStatus.downloading)
                                  IconButton(
                                    tooltip: VideoStrings.pauseDownload,
                                    icon: const Icon(Icons.pause),
                                    onPressed: () =>
                                        notifier.pauseDownload(task.id),
                                  ),
                                if (task.status == DownloadStatus.failed ||
                                    task.status == DownloadStatus.paused)
                                  IconButton(
                                    tooltip:
                                        task.status == DownloadStatus.paused
                                        ? VideoStrings.resumeDownload
                                        : _downloadActionLabel(task),
                                    icon: const Icon(Icons.refresh),
                                    onPressed:
                                        task.status == DownloadStatus.paused
                                        ? () => notifier.resumeDownload(task.id)
                                        : _canActOnDownload(task)
                                        ? () => _resolveDownload(task)
                                        : null,
                                  ),
                                if (task.status != DownloadStatus.completed)
                                  IconButton(
                                    tooltip: VideoStrings.cancelDownload,
                                    icon: const Icon(Icons.close),
                                    onPressed: () =>
                                        notifier.cancelDownload(task.id),
                                  ),
                              ],
                            ),
                          ),
                      ],
                    ),
            );
          },
        ),
      ),
    );
  }

  Future<void> _playDownload(DownloadTask task) async {
    final path = await ref
        .read(downloadProvider.notifier)
        .localFilePathFor(task.song, quality: task.quality);
    if (!mounted) return;
    if (path == null) {
      _notice(VideoStrings.downloadMissing);
      return;
    }
    final song = task.song;
    final local = Song(
      id: path,
      platform: PlatformType.local,
      name: song.name,
      artists: song.artists,
      album: song.album,
      duration: song.duration,
      coverUrl: song.coverUrl,
    );
    await _play(local, [local]);
  }

  Widget _alignedDownloadsPage() =>
      Scaffold(appBar: AppBar(), body: _alignedDownloadsContent());

  Widget _alignedDownloadsContent({bool compactLibraryLayout = false}) =>
      Consumer(
        builder: (context, ref, _) {
          final state = ref.watch(downloadProvider);
          final notifier = ref.read(downloadProvider.notifier);
          return IkDownloadsWorkspace(
            compactLibraryLayout: compactLibraryLayout,
            tasks: state.tasks,
            queueBlockedReason: state.queueBlockedReason,
            onDirectory: widget.windowsAppearance == null
                ? _directory
                : _windowsDirectory,
            onPause: (task) async {
              notifier.pauseDownload(task.id);
            },
            onResume: (task) => notifier.resumeDownload(task.id),
            onResolve: _resolveDownload,
            onCancel: (task) async {
              notifier.cancelDownload(task.id);
            },
            onPlay: _playDownload,
            onOpenFolder: (task) => ikIosUiEnabled
                ? _iosDownloadLocation(task: task)
                : openIkDownloadFolder(
                    notifier.manager.directoryService,
                    task.filePath,
                  ),
            canResolve: _canActOnDownload,
            actionLabel: _downloadActionLabel,
          );
        },
      );

  bool _canActOnDownload(DownloadTask task) => ![
    DownloadFailureKind.notFound,
    DownloadFailureKind.unsupported,
    DownloadFailureKind.cancelled,
    DownloadFailureKind.unknown,
  ].contains(task.failureKind);
  String _downloadActionLabel(DownloadTask task) => switch (task.failureKind) {
    DownloadFailureKind.auth => VideoStrings.loginAgain,
    DownloadFailureKind.vip => VideoStrings.chooseDownloadQuality,
    DownloadFailureKind.storagePermission => VideoStrings.chooseStorageAgain,
    DownloadFailureKind.disk => VideoStrings.freeStorageRetry,
    DownloadFailureKind.notFound ||
    DownloadFailureKind.unsupported => VideoStrings.resourceCannotDownload,
    DownloadFailureKind.unknown ||
    DownloadFailureKind.cancelled => VideoStrings.taskCannotRetry,
    _ => VideoStrings.retryDownload,
  };
  Future<void> _resolveDownload(DownloadTask task) async {
    if (widget.windowsAppearance != null) {
      switch (task.failureKind) {
        case DownloadFailureKind.auth:
          await _account(task.song.platform);
        case DownloadFailureKind.vip:
          if (!await _windowsQuality(true)) return;
        case DownloadFailureKind.storagePermission:
          if (!await _windowsDirectory()) return;
        case DownloadFailureKind.disk:
          _notice(VideoStrings.freeDeviceSpace);
        default:
          break;
      }
      if (!mounted) return;
      await retryWindowsDownload(
        ref.read(downloadProvider.notifier),
        task,
        _effectiveQuality(task.song.platform, download: true),
        readState: () => ref.read(downloadProvider),
      );
      return;
    }
    switch (task.failureKind) {
      case DownloadFailureKind.auth:
        await _account(task.song.platform);
      case DownloadFailureKind.vip:
        await _quality(task.song.platform, true);
      case DownloadFailureKind.storagePermission:
        await _directory();
        if (!mounted || task.destinationId == null) return;
        final notifier = ref.read(downloadProvider.notifier);
        final manager = notifier.manager;
        if (manager is IosDownloadManager) {
          try {
            await manager.folders.check(task.destinationId!);
            if (mounted) await notifier.resumeDownload(task.id);
          } catch (error) {
            if (mounted) _notice(task.error ?? '请重新选择这项任务原先使用的文件夹');
          }
        }
      case DownloadFailureKind.disk:
        _notice(VideoStrings.freeDeviceSpace);
        await ref.read(downloadProvider.notifier).resumeDownload(task.id);
      default:
        await ref.read(downloadProvider.notifier).resumeDownload(task.id);
    }
  }

  Future<void> _directory() async {
    if (ikIosUiEnabled) {
      await _iosDownloadLocation();
      return;
    }
    final result = await DownloadDirectoryService().applySafTreeDirectory();
    if (!result.isCancelled) _notice(result.message);
  }

  Future<void> _iosDownloadLocation({DownloadTask? task}) async {
    String directory;
    File? file;
    String? published;
    final manager = ref.read(downloadProvider.notifier).manager;
    try {
      if (task == null) {
        directory = (await manager.directoryService.currentRootDirectory(
          create: false,
        )).path;
        if (manager is IosDownloadManager && mounted) {
          await showModalBottomSheet<void>(
            context: context,
            useRootNavigator: true,
            useSafeArea: true,
            showDragHandle: true,
            isScrollControlled: true,
            builder: (_) => IosDownloadFolderSheet(
              folders: manager.folders,
              defaultPath: directory,
            ),
          );
          return;
        }
      } else {
        final path = task.filePath;
        if (path == null || path.trim().isEmpty || !await File(path).exists()) {
          _notice(VideoStrings.downloadMissing);
          return;
        }
        file = File(path);
        directory = file.parent.path;
        if (task.destinationId != null && manager is IosDownloadManager) {
          published = await manager.folders.publishedLocation(path);
        }
      }
    } catch (_) {
      _notice('无法读取下载位置，请稍后重试');
      return;
    }
    if (!mounted) return;
    final origin = await showModalBottomSheet<Rect>(
      context: context,
      useRootNavigator: true,
      useSafeArea: true,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (sheetContext) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(24, 8, 24, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                VideoStrings.storageLocation,
                style: Theme.of(sheetContext).textTheme.titleLarge,
              ),
              const SizedBox(height: 16),
              if (task != null) ...[
                Text(task.song.name),
                const SizedBox(height: 8),
              ],
              SelectableText(published ?? directory),
              const SizedBox(height: 16),
              Text(
                published == null
                    ? '打开“文件”App → 浏览 → 我的 iPhone → LukMusic 查看应用文件。'
                          '下载文件默认在 downloads 文件夹，可长按文件移动或分享。'
                    : '在“文件”App 中打开上述授权位置。也可导出应用保留的播放副本。',
              ),
              if (file != null) ...[
                const SizedBox(height: 16),
                Builder(
                  builder: (buttonContext) => FilledButton.icon(
                    onPressed: () {
                      final box =
                          buttonContext.findRenderObject()! as RenderBox;
                      Navigator.of(sheetContext)
                          .pop(box.localToGlobal(Offset.zero) & box.size);
                    },
                    icon: const Icon(Icons.ios_share_rounded),
                    label: const Text('导出文件'),
                  ),
                ),
              ],
              const SizedBox(height: 8),
              TextButton(
                onPressed: () => Navigator.of(sheetContext).pop(),
                child: const Text('关闭'),
              ),
            ],
          ),
        ),
      ),
    );
    if (origin == null || file == null || !mounted) return;
    try {
      if (!await file.exists()) {
        _notice(VideoStrings.downloadMissing);
        return;
      }
      if (!mounted) return;
      await ref.read(shareServiceProvider).shareFiles([
        file.path,
      ], origin: origin);
    } catch (_) {
      _notice('文件导出失败，请稍后重试');
    }
  }

  Future<bool> _windowsDirectory() async {
    try {
      final result = await chooseWindowsDownloadDirectory(
        ref.read(downloadProvider.notifier),
      );
      if (!mounted || result == null) return false;
      _notice(result.message);
      return result.isOk;
    } catch (_) {
      _notice(WindowsMusicStrings.failure(DesktopFailure.readFailed));
      return false;
    }
  }

  void _cache() => showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (_) => Consumer(
      builder: (context, ref, _) {
        final settings = ref.watch(offlineCacheSettingsProvider);
        final notifier = ref.read(offlineCacheSettingsProvider.notifier);
        final download = ref.watch(downloadProvider);
        return SafeArea(
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                ListTile(
                  title: const Text(VideoStrings.cacheManagement),
                  subtitle: Text(
                    '${_mb(download.estimatedOfflineCacheBytes)} / ${settings.sizeLimitMb} MB',
                  ),
                ),
                ListTile(
                  title: const Text(VideoStrings.cacheLimit),
                  trailing: DropdownButton<int>(
                    value: settings.sizeLimitMb,
                    items: {1024, 5120, 10240, 20480, settings.sizeLimitMb}
                        .map(
                          (size) => DropdownMenuItem(
                            value: size,
                            child: Text('$size MB'),
                          ),
                        )
                        .toList(),
                    onChanged: (size) {
                      if (size != null) {
                        unawaited(notifier.setSizeLimitMb(size));
                      }
                    },
                  ),
                ),
                SwitchListTile(
                  title: const Text(VideoStrings.wifiCacheOnly),
                  value: settings.wifiOnly,
                  onChanged: notifier.setWifiOnly,
                ),
                SwitchListTile(
                  title: const Text(VideoStrings.autoRetry),
                  value: settings.autoRetry,
                  onChanged: notifier.setAutoRetry,
                ),
                SwitchListTile(
                  title: const Text(VideoStrings.autoCleanup),
                  value: settings.autoCleanup,
                  onChanged: notifier.setAutoCleanup,
                ),
                SwitchListTile(
                  title: const Text(VideoStrings.offlineMode),
                  value: settings.offlineMode,
                  onChanged: notifier.setOfflineMode,
                ),
                ListTile(
                  leading: const Icon(Icons.sync),
                  title: const Text(VideoStrings.cacheSyncedLikes),
                  onTap: () async {
                    final songs = _libraries.values
                        .expand((lib) => lib.songs)
                        .toList();
                    for (final platform in [
                      PlatformType.qq,
                      PlatformType.netease,
                      if (widget.windowsAppearance != null &&
                          widget.expandedPlatforms)
                        PlatformType.kugou,
                    ]) {
                      await ref
                          .read(downloadProvider.notifier)
                          .cacheSongs(
                            songs
                                .where((song) => song.platform == platform)
                                .toList(),
                            quality: _effectiveQuality(platform),
                          );
                    }
                    if (context.mounted) Navigator.pop(context);
                    _notice(
                      songs.isEmpty
                          ? VideoStrings.loginSyncFirst
                          : VideoStrings.cacheSubmitted,
                    );
                  },
                ),
                ListTile(
                  leading: const Icon(Icons.cleaning_services_outlined),
                  title: const Text(VideoStrings.cleanupToLimit),
                  onTap: () async {
                    final count = await ref
                        .read(downloadProvider.notifier)
                        .cleanupOfflineCache();
                    _notice(VideoStrings.cleanedCache(count));
                  },
                ),
              ],
            ),
          ),
        );
      },
    ),
  );
  Future<void> _theme() async {
    final value = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final entry in {
              'light': VideoStrings.lightTheme,
              'dark': VideoStrings.darkTheme,
              'system': VideoStrings.systemTheme,
            }.entries)
              ListTile(
                title: Text(entry.value),
                trailing: widget.preferences.theme == entry.key
                    ? const Icon(Icons.check)
                    : null,
                onTap: () => Navigator.pop(context, entry.key),
              ),
          ],
        ),
      ),
    );
    if (value != null) {
      await widget.preferences.setTheme(value);
      widget.onThemeChanged();
    }
  }

  String get _customSourceLabel {
    final collection = widget.sourceSettings?.value;
    if (collection != null && collection.entries.isNotEmpty) {
      return SourceStrings.sourceCount(
        collection.entries.length,
        collection.enabled.length,
      );
    }
    final lx = widget.preferences.lxSource;
    if (lx?.enabled == true) return VideoStrings.customSourceEnabled(lx!.name);
    final config = widget.preferences.customSource;
    if (config == null) {
      return lx == null
          ? VideoStrings.customSourceNotConfigured
          : VideoStrings.customSourceDisabled;
    }
    return config.enabled
        ? VideoStrings.customSourceEnabled(config.name)
        : VideoStrings.customSourceDisabled;
  }

  Future<VideoCustomSourceTestResult> _testCustomSource(
    VideoCustomSourceDraft draft,
  ) async {
    try {
      final config = _configFromDraft(draft, enabled: true);
      config.validate();
      final testCredentials = MemoryCustomSourceCredentialStore({
        if (draft.token.trim().isNotEmpty)
          config.credentialRef!: draft.token.trim(),
      });
      final requestPlatform = config.platforms.first;
      await HttpCustomSourceResolver(
        config: config,
        dio: widget.customSourceDio,
        credentialStore: testCredentials,
      ).resolve(
        CustomSourceRequest(
          requestId: 'connection-test',
          platform: requestPlatform,
          song: Song(
            id: 'connection-test',
            platform: requestPlatform,
            name: VideoStrings.customSourceConnectionTest,
            artists: const [],
          ),
          quality: AudioLevel.low,
          purpose: CustomSourcePurpose.play,
        ),
      );
      return const VideoCustomSourceTestResult.success();
    } on CustomSourceException catch (error) {
      return switch (error.code) {
        CustomSourceFailureCode.unauthorized =>
          const VideoCustomSourceTestResult.unauthorized(),
        CustomSourceFailureCode.timeout =>
          const VideoCustomSourceTestResult.timeout(),
        CustomSourceFailureCode.invalidResponse ||
        CustomSourceFailureCode.qualityUnavailable =>
          const VideoCustomSourceTestResult.incompatible(),
        _ => const VideoCustomSourceTestResult.unavailable(),
      };
    } on Object {
      return const VideoCustomSourceTestResult.incompatible();
    }
  }

  CustomSourceConfig _configFromDraft(
    VideoCustomSourceDraft draft, {
    bool? enabled,
  }) {
    final current = widget.preferences.customSource;
    final id = current?.id ?? 'primary';
    return CustomSourceConfig(
      id: id,
      name: draft.name,
      endpoint: Uri.parse(draft.endpoint),
      enabled: enabled ?? draft.enabled,
      platforms: draft.platforms,
      timeoutSeconds: draft.timeoutSeconds,
      allowForDownloads: draft.allowForDownloads,
      credentialRef: id,
    );
  }

  Future<void> _customSource() async {
    if (widget.quickExperienceRefinements &&
        PlatformUtils.isWindows &&
        widget.workspacePageRefinements) {
      await _selectWorkspace(4, section: 'sources');
      return;
    }
    if (widget.sourceSettings != null && widget.sourceEngine != null) {
      await _sourceCollection();
      return;
    }
    final engine = LxSourceRuntime();
    final importerDio = createLxDio();
    try {
      await _pushContent<void>(
        (_) => VideoLxSourcePage(
          initial: widget.preferences.lxSource,
          onImport: (link, token) => LxSourceImporter(
            dio: importerDio,
            engine: engine,
          ).importLink(link, cancelToken: token),
          onTest: (source) async {
            await engine.inspect(source.script);
          },
          onSave: (source) async {
            widget.onCustomSourceChanged?.call();
            if (source.enabled &&
                widget.preferences.customSource?.enabled == true) {
              await widget.preferences.setCustomSource(
                widget.preferences.customSource!.copyWith(enabled: false),
              );
            }
            await widget.preferences.setLxSource(source);
            if (mounted) {
              setState(() {});
              _contentNavigator.pop();
            }
          },
          onDelete: widget.preferences.lxSource == null
              ? null
              : () async {
                  widget.onCustomSourceChanged?.call();
                  await widget.preferences.deleteLxSource();
                  if (mounted) {
                    setState(() {});
                    _contentNavigator.pop();
                  }
                },
          onHttp: () async {
            _contentNavigator.pop();
            await _httpCustomSource();
          },
        ),
      );
    } finally {
      importerDio.close(force: true);
      engine.dio.close(force: true);
    }
  }

  bool _isRetainedUnavailable(SourceEntry entry) {
    final settings = widget.sourceSettings;
    if (settings is! IkManagedSourceSettings ||
        !entry.id.startsWith('bundled:') ||
        entry.config.sources.isNotEmpty) {
      return false;
    }
    final record = settings.managed.records[entry.id];
    return record != null &&
        record.entryId == entry.id &&
        record.scriptSha256 == entry.config.sha256 &&
        record.failureCode != null;
  }

  Future<void> _sourceCollection() async {
    final settings = widget.sourceSettings!;
    final engine = widget.sourceEngine!;
    final updater = ikAndroidPagePreviewEnabled || ikIosUiEnabled
        ? ref.read(ikSourceUpdaterProvider)
        : null;
    final localBridge = ikAndroidPagePreviewEnabled || ikIosUiEnabled
        ? ref.read(ikLocalLxSourceBridgeProvider)
        : null;
    final sourceCatalog = ikIosUiEnabled
        ? ref.read(ikSourceCatalogProvider)
        : null;
    final dio = createLxDio();
    try {
      await _pushContent<void>((_) {
        Widget buildPage() {
          final page = widget.expandedPlatforms
              ? IkSourceEditingScope(
                  child:
                      (widget.mobileExperience
                      ? SourceManagerPage.mobile
                      : SourceManagerPage.new)(
                        modernPolicyMenu: widget.workspacePageRefinements,
                        catalogPanel: ikIosUiEnabled
                            ? const IkSourceCatalogPanel.inSourceWorkspace()
                            : null,
                        maintenanceNotice: sourceCatalog == null
                            ? null
                            : [
                                IkSourceCatalogStrings.progress(
                                  sourceCatalog.readyCount,
                                  sourceCatalog.pendingCount,
                                  sourceCatalog.items.length,
                                ),
                                if (sourceCatalog.busy)
                                  IkSourceCatalogStrings.fetching,
                                if (sourceCatalog.pendingCount > 0)
                                  '准备结果已保留；退出音源编辑并到安全播放时机后生效。',
                                if (sourceCatalog.items.any(
                                  (item) => item.retryable,
                                ))
                                  '等待准备或失败的项目可在“音源维护”中查看原因并重试。',
                                if (sourceCatalog.error case final String error)
                                  error,
                              ].join('\n'),
                        updatePanel: ikIosUiEnabled
                            ? Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  if (updater != null)
                                    IkSourceUpdatePanel(updater: updater),
                                  const SizedBox(height: 12),
                                  const IkSourceCatalogPanel.inSourceWorkspace(),
                                ],
                              )
                            : updater == null
                            ? null
                            : IkSourceUpdatePanel(updater: updater),
                        onCheckUpdates: updater?.checkDraftUpdates,
                        onUpdateAll: updater?.updateAll,
                        onUpdateEntry: updater?.updateEntry,
                        updateStatus: updater?.statusFor,
                        canUpdateSource: updater?.canUpdateEntry,
                        isRetainedUnavailable: _isRetainedUnavailable,
                        initial: settings.value,
                        warning: settings.loadError,
                        localImportPanel: localBridge == null
                            ? null
                            : AnimatedBuilder(
                                animation: localBridge,
                                builder: (_, _) =>
                                    _localSourceMigrationPanel(localBridge),
                              ),
                        builtInSourceLabels:
                            _windowsPagePreview ||
                            ikAndroidPagePreviewEnabled ||
                            ikIosUiEnabled,
                        showReorderHandles:
                            _windowsPagePreview ||
                            ikAndroidPagePreviewEnabled ||
                            ikIosUiEnabled,
                        runtimeId: '${Theme.of(context).platform.name}-lx3',
                        initialChecks: SourceCheckStore(widget.preferences.box)
                            .load(),
                        onChecksChanged: SourceCheckStore(
                          widget.preferences.box,
                        ).save,
                        onImport: (link, token) => LxSourceImporterV3(
                          dio: dio,
                          engine: engine,
                        ).importLink(link, cancelToken: token),
                        onInspect: (config, token) async {
                          await engine.inspect(
                            config.script,
                            cancelToken: token,
                          );
                        },
                        onSave: (value) async {
                          if (updater == null) {
                            await settings.save(value);
                          } else {
                            await updater.saveDraft(value);
                          }
                          widget.onCustomSourceChanged?.call();
                          if (mounted) {
                            setState(() {});
                          }
                        },
                        onHttp: () {
                          _contentNavigator.pop();
                          unawaited(_httpCustomSource());
                        },
                      ),
                )
              : SourceCollectionPage(
                  initial: settings.value,
                  warning: settings.loadError,
                  onImport: (link, token) => LxSourceImporter(
                    dio: dio,
                    engine: engine,
                  ).importLink(link, cancelToken: token),
                  onInspect: (config, token) async {
                    await engine.inspect(config.script, cancelToken: token);
                  },
                  onSave: (value) async {
                    await settings.save(value);
                    widget.onCustomSourceChanged?.call();
                    if (mounted) {
                      setState(() {});
                      _contentNavigator.pop();
                    }
                  },
                  onHttp: () {
                    _contentNavigator.pop();
                    unawaited(_httpCustomSource());
                  },
                );
          return widget.mobileExperience &&
                  (ikAndroidPagePreviewEnabled || ikIosUiEnabled)
              ? Builder(
                  builder: (pageContext) => Theme(
                    data: IkTheme.mobileSettings(Theme.of(pageContext)),
                    child: page,
                  ),
                )
              : page;
        }

        return sourceCatalog == null
            ? buildPage()
            : AnimatedBuilder(
                animation: sourceCatalog,
                builder: (_, _) => buildPage(),
              );
      });
    } finally {
      dio.close(force: true);
    }
  }

  Widget _embeddedSourceManager({Widget? qualityControl}) {
    final updater = ref.read(ikSourceUpdaterProvider);
    final localBridge = ref.read(ikLocalLxSourceBridgeProvider);
    final settings = widget.sourceSettings!;
    final engine = widget.sourceEngine!;
    bool showImportNotice() =>
        localBridge != null &&
        (localBridge.busy ||
            localBridge.results.any((entry) => entry.retryable));
    Widget manager() => SourceManagerPage(
      key: const ValueKey('ik-embedded-source-manager'),
      embedded: true,
      refinedLayout: true,
      organizedLayout: qualityControl != null,
      modernWorkspace: qualityControl != null && PlatformUtils.isWindows,
      playbackQualityControl: qualityControl,
      updatePanel: updater == null
          ? null
          : IkSourceUpdatePanel(updater: updater),
      localImportPanel: localBridge == null
          ? null
          : _localSourceMigrationPanel(
              localBridge,
              organized: qualityControl != null,
            ),
      builtInSourceLabels: _windowsPagePreview || ikAndroidPagePreviewEnabled,
      showReorderHandles: _windowsPagePreview || ikAndroidPagePreviewEnabled,
      maintenanceNoticeIsImport: showImportNotice(),
      maintenanceNotice: showImportNotice()
          ? (qualityControl != null &&
                    !localBridge!.busy &&
                    !localBridge.retryQueued
                ? (_windowsPagePreview || ikAndroidPagePreviewEnabled
                      ? IkLocalLxStrings.builtInNeedsAttention
                      : IkLocalLxStrings.needsAttention)(
                    localBridge.results
                        .where((entry) => entry.retryable)
                        .length,
                  )
                : _localSourceDisplayMessage(localBridge!))
          : updater?.workspaceNotice,
      modernPolicyMenu: true,
      initial: updater?.workspaceDraft ?? settings.value,
      keepBackgroundDraft: updater != null,
      backgroundBusy: updater?.busy == true || localBridge?.busy == true,
      backgroundDirty: updater?.workspaceDirty ?? false,
      onDraftChanged: updater?.editWorkspace,
      onBackgroundCheck: updater?.checkWorkspaceUpdates,
      onBackgroundUpdateAll: updater?.updateWorkspaceSources,
      onBackgroundUpdateEntry: updater?.updateWorkspaceEntry,
      onCancelBackground: updater?.cancelWorkspaceOperation,
      warning: settings.loadError,
      runtimeId: '${Theme.of(context).platform.name}-lx3',
      initialChecks: SourceCheckStore(widget.preferences.box).load(),
      onChecksChanged: SourceCheckStore(widget.preferences.box).save,
      catalogPanel: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (qualityControl == null && updater != null)
            IkSourceUpdatePanel(updater: updater),
          if (qualityControl == null && localBridge != null)
            _localSourceMigrationPanel(localBridge),
          IgnorePointer(
            ignoring: updater?.busy == true || localBridge?.busy == true,
            child: qualityControl != null
                ? const IkSourceCatalogPanel.inSourceWorkspace()
                : const IkSourceCatalogPanel(
                    refinedLayout: true,
                    showCheckAction: false,
                  ),
          ),
        ],
      ),
      onCheckUpdates: updater?.checkDraftUpdates,
      onUpdateAll: updater?.updateAll,
      onUpdateEntry: updater?.updateEntry,
      updateStatus: updater?.statusFor,
      canUpdateSource: updater?.canUpdateEntry,
      isRetainedUnavailable: _isRetainedUnavailable,
      onImport: (link, token) async {
        final dio = createLxDio();
        try {
          return await LxSourceImporterV3(
            dio: dio,
            engine: engine,
          ).importLink(link, cancelToken: token);
        } finally {
          dio.close(force: true);
        }
      },
      onInspect: (config, token) async {
        await engine.inspect(config.script, cancelToken: token);
      },
      onSave: (value) async {
        final draft = qualityControl == null
            ? value
            : value.copyWith(highestQuality: settings.value.highestQuality);
        if (updater != null) {
          await updater.saveWorkspaceDraft(draft);
        } else {
          await settings.save(draft);
        }
        widget.onCustomSourceChanged?.call();
        if (mounted) setState(() {});
      },
      onHttp: () async {
        if (_leavingWorkspacePage) return;
        final router = GoRouter.of(context);
        final origin = router.routerDelegate.currentConfiguration;
        await _httpCustomSource(
          beforeOpen: () async {
            if (!mounted ||
                _leavingWorkspacePage ||
                !identical(
                  router.routerDelegate.currentConfiguration,
                  origin,
                )) {
              return false;
            }
            _leavingWorkspacePage = true;
            try {
              for (final check in List.of(_leaveChecks.values).reversed) {
                if (!await check() ||
                    !mounted ||
                    !identical(
                      router.routerDelegate.currentConfiguration,
                      origin,
                    )) {
                  return false;
                }
              }
              return mounted;
            } finally {
              _leavingWorkspacePage = false;
            }
          },
        );
      },
    );
    return updater == null
        ? IkSourceEditingScope(child: manager())
        : IkSourceWorkspaceScope(
            updater: updater,
            child: AnimatedBuilder(
              animation: Listenable.merge([updater, ?localBridge]),
              builder: (_, _) => manager(),
            ),
          );
  }

  String _localSourceDisplayMessage(IkLocalLxSourceBridge bridge) {
    if (!_windowsPagePreview &&
        !ikAndroidPagePreviewEnabled &&
        !ikIosUiEnabled) {
      return bridge.message ?? IkLocalLxStrings.loading;
    }
    final results = bridge.results;
    final imported = results.where((item) => item.state == 'imported').length;
    final existing = results.where((item) => item.state == 'existing').length;
    final failed = results.where((item) => item.state == 'failed').length;
    final deferred = results.where((item) => item.state == 'deferred').length;
    final removed = results.where((item) => item.state == 'removed').length;
    if (!bridge.busy &&
        !bridge.retryQueued &&
        bridge.message ==
            IkLocalLxStrings.summary(
              imported,
              existing,
              failed,
              deferred,
              removed,
            )) {
      return IkLocalLxStrings.builtInSummary(
        imported,
        existing,
        failed,
        deferred,
        removed,
      );
    }
    return IkLocalLxStrings.builtInMessage(bridge.message);
  }

  Widget _localSourceMigrationPanel(
    IkLocalLxSourceBridge bridge, {
    bool organized = false,
  }) {
    if (bridge.results.isEmpty &&
        !bridge.busy &&
        (bridge.message == null ||
            bridge.message == IkLocalLxStrings.noManifest)) {
      return const SizedBox.shrink();
    }
    final builtInLabels =
        _windowsPagePreview || ikAndroidPagePreviewEnabled || ikIosUiEnabled;
    final failures = bridge.results.where((item) => item.retryable);
    final others = bridge.results.where((item) => !item.retryable);
    Widget row(IkLocalLxSourceResult item) => ListTile(
      dense: true,
      title: Text(
        builtInLabels
            ? IkLocalLxStrings.builtInSourceTitle(item.name, item.version)
            : IkLocalLxStrings.sourceTitle(
                item.name,
                item.version,
                item.selected,
              ),
      ),
      subtitle: Text(
        builtInLabels
            ? IkLocalLxStrings.builtInMessage(item.status)
            : item.status,
      ),
    );
    final retry = Align(
      alignment: Alignment.centerLeft,
      child: TextButton.icon(
        onPressed: bridge.busy ? null : () => unawaited(bridge.retryFailures()),
        icon: const Icon(Icons.refresh_rounded, size: 18),
        label: Text(
          builtInLabels
              ? IkLocalLxStrings.builtInRetryFailed
              : IkLocalLxStrings.retryFailed,
        ),
      ),
    );
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: ExpansionTile(
        key: organized ? const PageStorageKey('manager-local-import') : null,
        initiallyExpanded: organized && failures.isNotEmpty,
        tilePadding: EdgeInsets.zero,
        title: Text(
          builtInLabels
              ? IkLocalLxStrings.builtInTitle
              : IkLocalLxStrings.title,
        ),
        subtitle: Text(
          _localSourceDisplayMessage(bridge),
          style: Theme.of(context).textTheme.bodySmall,
        ),
        children: [
          if (bridge.busy) const LinearProgressIndicator(minHeight: 2),
          if (organized && failures.isNotEmpty) ...[
            retry,
            ...failures.map(row),
            if (others.isNotEmpty)
              ExpansionTile(
                key: const PageStorageKey('manager-local-other-results'),
                title: Text(
                  builtInLabels
                      ? IkLocalLxStrings.builtInOtherResults(others.length)
                      : IkLocalLxStrings.otherResults(others.length),
                ),
                children: others.map(row).toList(),
              ),
          ] else ...[
            ...bridge.results.map(row),
            if (failures.isNotEmpty) retry,
          ],
        ],
      ),
    );
  }

  Future<void> _httpCustomSource({Future<bool> Function()? beforeOpen}) async {
    final current = widget.preferences.customSource;
    final token = current == null
        ? ''
        : await widget.customSourceCredentials.readToken(
                current.credentialRef ?? current.id,
              ) ??
              '';
    if (!mounted) return;
    if (beforeOpen != null && !await beforeOpen()) return;
    if (!mounted) return;
    await _pushContent<void>(
      (_) => VideoCustomSourcePage(
        protectWorkspaceDraft: widget.workspacePageRefinements,
        onCommit: widget.workspacePageRefinements ? _commitHttpSource : null,
        onRemove: widget.workspacePageRefinements && current != null
            ? () => _removeHttpSource(current)
            : null,
        initialDraft: current == null
            ? const VideoCustomSourceDraft()
            : VideoCustomSourceDraft(
                name: current.name,
                endpoint: current.endpoint.toString(),
                platforms: current.platforms,
                timeoutSeconds: current.timeoutSeconds,
                token: token,
                allowForDownloads: current.allowForDownloads,
                enabled: current.enabled,
              ),
        onTest: _testCustomSource,
        onSave: (draft) async {
          try {
            final config = _configFromDraft(draft);
            config.validate();
            final sources = widget.sourceSettings;
            if (config.enabled && sources != null) {
              await sources.save(
                sources.value.copyWith(
                  autoSwitch: false,
                  highestQuality: false,
                  sourceFirst: false,
                  entries: [
                    for (final e in sources.value.entries)
                      SourceEntry(e.id, e.config.copyWith(enabled: false)),
                  ],
                ),
              );
            }
            if (config.enabled &&
                widget.preferences.lxSource?.enabled == true) {
              await widget.preferences.setLxSource(
                widget.preferences.lxSource!.copyWith(enabled: false),
              );
            }
            await widget.preferences.setCustomSource(config);
            widget.onCustomSourceChanged?.call();
            if (draft.token.trim().isEmpty) {
              await widget.customSourceCredentials.deleteToken(config.id);
            } else {
              await widget.customSourceCredentials.writeToken(
                config.id,
                draft.token,
              );
            }
            if (mounted) {
              setState(() {});
              _contentNavigator.pop();
            }
          } on CustomSourceConfigurationException catch (error) {
            _notice(error.message);
          }
        },
        onDelete: current == null
            ? null
            : () async {
                await widget.customSourceCredentials.deleteToken(
                  current.credentialRef ?? current.id,
                );
                await widget.preferences.deleteCustomSource();
                widget.onCustomSourceChanged?.call();
                if (mounted) {
                  setState(() {});
                  _contentNavigator.pop();
                }
              },
      ),
    );
    if (mounted) setState(() {});
  }

  Future<bool> _commitHttpSource(VideoCustomSourceDraft draft) async {
    final config = _configFromDraft(draft);
    config.validate();
    final sources = widget.sourceSettings;
    if (config.enabled && sources != null) {
      await sources.save(
        sources.value.copyWith(
          autoSwitch: false,
          highestQuality: false,
          sourceFirst: false,
          entries: [
            for (final entry in sources.value.entries)
              SourceEntry(entry.id, entry.config.copyWith(enabled: false)),
          ],
        ),
      );
    }
    if (config.enabled && widget.preferences.lxSource?.enabled == true) {
      await widget.preferences.setLxSource(
        widget.preferences.lxSource!.copyWith(enabled: false),
      );
    }
    await widget.preferences.setCustomSource(config);
    widget.onCustomSourceChanged?.call();
    if (widget.quickExperienceRefinements && PlatformUtils.isWindows) {
      ref.read(ikSourceUpdaterProvider)?.acceptHttpPolicy();
    }
    if (draft.token.trim().isEmpty) {
      await widget.customSourceCredentials.deleteToken(config.id);
    } else {
      await widget.customSourceCredentials.writeToken(config.id, draft.token);
    }
    if (mounted) setState(() {});
    return true;
  }

  Future<bool> _removeHttpSource(CustomSourceConfig current) async {
    await widget.customSourceCredentials.deleteToken(
      current.credentialRef ?? current.id,
    );
    await widget.preferences.deleteCustomSource();
    widget.onCustomSourceChanged?.call();
    if (mounted) setState(() {});
    return true;
  }

  Future<void> _local() async {
    await ref.read(localMusicProvider.notifier).pickAndScanDirectory();
    if (!mounted) return;
    final local = ref.read(localMusicProvider);
    _notice(local.error ?? VideoStrings.loadedLocalSongs(local.songs.length));
    setState(() {
      _index = widget.redesign ? 1 : 0;
      _searchPlatform = PlatformType.local;
    });
    if (_search.text.trim().isNotEmpty) unawaited(_runSearch(_search.text));
  }

  String _mb(int bytes) => '${(bytes / 1048576).toStringAsFixed(1)} MB';

  @override
  Widget build(BuildContext context) {
    final auth = ref.watch(authProvider);
    final currentSong = ref.watch(
      playerProvider.select((state) => state.currentSong),
    );
    ref.listen(authProvider, (previous, next) {
      if (widget.redesign) {
        for (final platform in _platforms) {
          if (previous?.userFor(platform)?.id == next.userFor(platform)?.id) {
            continue;
          }
          _libraryEpoch[platform] = (_libraryEpoch[platform] ?? 0) + 1;
          _syncing.remove(platform);
          _libraries.remove(platform);
          _pushLikes();
          if (next.isLoggedIn(platform)) {
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (mounted) unawaited(_sync(platform));
            });
          }
        }
      }
      if (next.expiredPlatform != null &&
          previous?.expiryNoticeId != next.expiryNoticeId) {
        final platform = next.expiredPlatform!;
        _libraryEpoch[platform] = (_libraryEpoch[platform] ?? 0) + 1;
        setState(() => _libraries.remove(platform));
        _syncing.remove(platform);
        _pushLikes();
        _notice(VideoStrings.expiredPlatform(videoPlatformLabel(platform)));
      }
    });
    final liked = _libraries.values
        .expand((lib) => lib.songs)
        .map(videoSongKey)
        .toSet();
    VideoCatalogViewState libraryState(PlatformType platform) {
      final library = _libraries[platform] ?? const VideoLibrary();
      return VideoCatalogViewState(
        songs: library.songs,
        total: library.total,
        loading: _syncing.contains(platform),
        error: library.error?.message,
        canRetry: library.error?.canRetry ?? true,
      );
    }

    if (widget.redesign) {
      final localLikes = ref.watch(likesProvider);
      final pages = <Widget>[
        if (widget.mobileExperience)
          IkDiscoveryCatalogPage(
            key: const ValueKey('ik-mobile-discovery'),
            compactPlatformSelector: true,
            onNavigate: (path) => context.push(path),
            featuredBuilder: ikAndroidPagePreviewEnabled || ikIosUiEnabled
                ? (platform, selector) => IkDiscoveryHighlights(
                    platform: platform,
                    selector: selector,
                    onNavigate: (path) => context.push(path),
                    onPlay: _play,
                    onMore: _ikSongMore,
                  )
                : null,
            header: ikAndroidPagePreviewEnabled || ikIosUiEnabled
                ? null
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      IkDiscoveryHero(
                        daily: true,
                        title: IkMobileStrings.daily,
                        subtitle: IkMobileStrings.listen,
                        onExplore: () => context.push('/daily'),
                      ),
                      Wrap(
                        spacing: 12,
                        children: [
                          TextButton.icon(
                            onPressed: () => context.push('/new-songs'),
                            icon: const Icon(Icons.album_outlined),
                            label: const Text(IkMobileStrings.newSongs),
                          ),
                          TextButton.icon(
                            onPressed: () => context.push('/toplists'),
                            icon: const Icon(Icons.leaderboard_outlined),
                            label: const Text(IkMobileStrings.toplists),
                          ),
                        ],
                      ),
                    ],
                  ),
          )
        else
          IkHomePage(
            radioDiscovery: _windowsPagePreview,
            refinedRecommendations: widget.quickExperienceRefinements,
            workspace: widget.workspace,
            alignToDesign: widget.alignToDesign,
            recommendationsInDiscovery: widget.workspacePageRefinements,
            onNavigate: (path) => context.push(path),
            onPlayer: _openPlayer,
            onPlay: _play,
            onMore: _ikSongMore,
            onMoreWithContext: widget.workspace && widget.alignToDesign
                ? (buttonContext, song) =>
                      _ikSongMore(song, menuContext: buttonContext)
                : null,
          ),
        if (widget.workspace)
          IkSearchWorkspace(
            platformResultTabs: widget.quickExperienceRefinements,
            searchBelowTitle: _windowsPagePreview,
            alignToDesign: widget.alignToDesign,
            recommendationsInDiscovery: widget.workspacePageRefinements,
            fullRecommendations: _refinePageInteractions,
            compactDiscovery: widget.alignToDesign,
            useSharedSearch: widget.alignToDesign && !widget.mobileExperience,
            dismissSourceMenuOnBack: widget.dismissSourceMenuOnBack,
            search: _ikSearch,
            onPlay: _play,
            onLike: _toggleLike,
            onMore: _ikSongMore,
            onMoreWithContext: widget.alignToDesign
                ? (buttonContext, song) =>
                      _ikSongMore(song, menuContext: buttonContext)
                : null,
            hotTerms: widget.alignToDesign ? _hotTerms : const [],
            hotLoading: widget.alignToDesign && _hotLoading,
            hotError: widget.alignToDesign ? _hotError : null,
            onRetryHot: widget.alignToDesign
                ? () => unawaited(_loadAlignedHotTerms())
                : null,
            recommendations:
                widget.alignToDesign && !widget.workspacePageRefinements
                ? ref.watch(recommendationsProvider)
                : null,
            loggedIn: widget.alignToDesign
                ? {
                    for (final platform in _platforms)
                      if (auth.isLoggedIn(platform)) platform,
                  }
                : const {},
            onBrowseRecommendations:
                widget.alignToDesign && !widget.workspacePageRefinements
                ? () => context.push('/recommendations')
                : null,
            onRetryRecommendation:
                widget.alignToDesign && !widget.workspacePageRefinements
                ? (platform) => unawaited(
                    ref
                        .read(recommendationsProvider.notifier)
                        .retryLatestPlatform(platform),
                  )
                : null,
            onAccount: _account,
            likedKeys: liked,
            currentSong: currentSong,
          )
        else
          IkSearchPage(
            search: _ikSearch,
            onPlay: _play,
            onLike: _toggleLike,
            onMore: _ikSongMore,
            onAccount: _account,
            likedKeys: liked,
            currentSong: currentSong,
          ),
        if (widget.workspace)
          IkLibraryWorkspace(
            desktopLibraryLayout: _windowsPagePreview,
            playlistArtwork:
                widget.quickExperienceRefinements &&
                (PlatformUtils.isWindows ||
                    ikAndroidPagePreviewEnabled ||
                    ikIosUiEnabled),
            compactSyncStatus: widget.quickExperienceRefinements,
            alignToDesign: widget.alignToDesign,
            stableCategoryTabs: _refinePageInteractions,
            contextualErrors: widget.workspacePageRefinements,
            expiredPlatform: widget.workspacePageRefinements
                ? auth.expiredPlatform
                : null,
            simplifySources: widget.alignToDesign,
            libraries: _libraries,
            syncing: _syncing,
            loggedIn: {
              for (final platform in _platforms)
                if (auth.isLoggedIn(platform)) platform,
            },
            onSync: _sync,
            onPlay: _play,
            onMore: _ikSongMore,
            onMoreWithContext: widget.alignToDesign
                ? (buttonContext, song) =>
                      _ikSongMore(song, menuContext: buttonContext)
                : null,
            downloadsBuilder: widget.alignToDesign
                ? (_) => _alignedDownloadsContent(
                    compactLibraryLayout: _windowsPagePreview,
                  )
                : null,
            onNavigate: (path) => context.push(path),
            onDownloads: _downloads,
            onAccounts: widget.mobileExperience
                ? () => context.push('/settings/accounts')
                : widget.workspacePageRefinements
                ? () => unawaited(_selectWorkspace(4, section: 'accounts'))
                : () => setState(() {
                    _settingsSection = 'accounts';
                    _index = 4;
                  }),
            localLikes: localLikes.songs,
            localLoading: localLikes.isLoading,
            localError: localLikes.error,
            onRetryLocal: () =>
                unawaited(ref.read(likesProvider.notifier).loadAllLikes()),
            currentSong: currentSong,
          )
        else
          IkLibraryPage(
            libraries: _libraries,
            syncing: _syncing,
            loggedIn: {
              for (final platform in _platforms)
                if (auth.isLoggedIn(platform)) platform,
            },
            onAccount: _account,
            onSync: _sync,
            onPlay: _play,
            onLike: _toggleLike,
            onMore: _ikSongMore,
            onNavigate: (path) => context.push(path),
            onDownloads: _downloads,
            localLikes: localLikes.songs,
            localLoading: localLikes.isLoading,
            localError: localLikes.error,
            onRetryLocal: () =>
                unawaited(ref.read(likesProvider.notifier).loadAllLikes()),
            currentSong: currentSong,
          ),
        if (widget.workspace)
          IkRecentPage(
            key: widget.mobileExperience
                ? const ValueKey('ik-mobile-recent')
                : null,
            alignToDesign: widget.alignToDesign,
            contextActions:
                widget.quickExperienceRefinements &&
                (PlatformUtils.isWindows || widget.mobileExperience),
            onNavigate: (path) => context.push(path),
            onMore: _ikSongMore,
            onPlay: widget.mobileExperience
                ? (song, songs) =>
                      unawaited(_play(song, songs, openPlayer: true))
                : null,
            onMoreWithContext: widget.alignToDesign
                ? (buttonContext, song) =>
                      _ikSongMore(song, menuContext: buttonContext)
                : null,
          ),
        widget.mobileExperience
            ? IkMobileSettingsMenu(
                onSection: (section) {
                  if (section == 'sources' &&
                      widget.sourceSettings != null &&
                      widget.sourceEngine != null) {
                    unawaited(_sourceCollection());
                  } else {
                    context.push('/settings/$section');
                  }
                },
                onSourceCatalog: () => context.push('/settings/sources'),
              )
            : widget.workspace
            ? _workspaceSettings()
            : _settingsPage(),
      ];
      if (widget.mobileExperience) {
        final miniPlayer = IkMobileMiniPlayer(
          onOpen: _openPlayer,
          onSongMore: (song) => unawaited(_ikSongMore(song)),
        );
        return IkWorkspaceNavigation(
          register: (owner, check) => _leaveChecks[owner] = check,
          unregister: (owner) => _leaveChecks.remove(owner),
          child: IkMobileShell(
            index: _index,
            onSelect: (index) => unawaited(_selectWorkspace(index)),
            onBack: () => unawaited(_selectWorkspace(_mobileReturnIndex)),
            onSettings: () => unawaited(_selectWorkspace(4)),
            onAccount: () => context.push('/settings/accounts'),
            onRecent: ikAndroidPagePreviewEnabled || ikIosUiEnabled
                ? () => unawaited(_selectWorkspace(3))
                : null,
            pages: pages,
            miniPlayer: miniPlayer,
            secondaryMiniPlayer: _index == 3 && currentSong != null
                ? miniPlayer
                : null,
            routeMiniPlayer:
                ikMobileListRouteShowsMiniPlayer(widget.routePath) &&
                    currentSong != null
                ? miniPlayer
                : null,
            routeBody: widget.routeBody,
            showRouteBody: widget.routePath != '/' || _imperativePages > 0,
          ),
        );
      }
      if (widget.workspace) {
        return IkWorkspaceNavigation(
          register: (owner, check) => _leaveChecks[owner] = check,
          unregister: (owner) => _leaveChecks.remove(owner),
          child: Listener(
            onPointerDown: (event) => _workspacePointer = event.position,
            child: IkDesktopWorkspace(
              query: _ikSearch.query,
              onBack: () => _contentNavigator.maybePop(),
              onToggleTheme: () async {
                final dark = Theme.of(context).brightness == Brightness.dark;
                await widget.preferences.setTheme(dark ? 'light' : 'dark');
                if (mounted) widget.onThemeChanged();
              },
              sourceCount:
                  widget.sourceSettings?.value.enabled.length ??
                  (widget.preferences.customSource?.enabled == true ||
                          widget.preferences.lxSource?.enabled == true
                      ? 1
                      : 0),
              quality: Consumer(
                builder: (context, ref, child) {
                  final source = ref.watch(sourcePlaybackViewProvider);
                  return IkQualityBadge(
                    format: source.format,
                    bitrate: source.bitrate,
                    source: source.sourceName,
                  );
                },
              ),
              alignToDesign: widget.alignToDesign,
              routeBody: widget.routeBody,
              showRouteBody: widget.routePath != '/' || _imperativePages > 0,
              fullPage: widget.routePath == '/player',
              suspendHiddenPlaybackBar:
                  widget.quickExperienceRefinements && PlatformUtils.isWindows,
              mobileKeyboardLayout: widget.mobileKeyboardLayout,
              onSearch: widget.alignToDesign
                  ? widget.workspacePageRefinements
                        ? (query) => unawaited(_searchWorkspace(query))
                        : (query) {
                            unawaited(_ikSearch.submit(query));
                            setState(() => _index = 1);
                          }
                  : null,
              index: _index,
              onSelect: widget.workspacePageRefinements
                  ? (index) => unawaited(_selectWorkspace(index))
                  : (index) => setState(() => _index = index),
              onAccount: widget.workspacePageRefinements
                  ? () => unawaited(_selectWorkspace(4, section: 'accounts'))
                  : () => setState(() {
                      _settingsSection = 'accounts';
                      _index = 4;
                    }),
              pages: pages,
              playbackBar: _workspacePlaybackBar(
                alignToDesign: widget.alignToDesign,
                contextualErrors: widget.workspacePageRefinements,
                noticeVisible: widget.routePath != '/player',
                inlineLyrics:
                    widget.quickExperienceRefinements &&
                    PlatformUtils.isDesktop,
                balancedLayout:
                    widget.quickExperienceRefinements &&
                    PlatformUtils.isDesktop,
                onOpen: _openPlayer,
                onComments: (song) =>
                    unawaited(showIkSongComments(context, song)),
                onAudio: widget.workspacePageRefinements
                    ? () => unawaited(_selectWorkspace(4, section: 'audio'))
                    : () => setState(() {
                        _settingsSection = 'audio';
                        if (widget.alignToDesign) _settingsSectionRequest++;
                        _index = 4;
                      }),
              ),
            ),
          ),
        );
      }
      final player = ref.watch(playerProvider);
      return IkShell(
        index: _index,
        onSelect: (index) => setState(() => _index = index),
        pages: pages,
        queue: const IkQueuePanel(),
        miniPlayer: VideoMiniPlayer(
          song: player.currentSong,
          isPlaying: player.isPlaying,
          isLoading: player.isTransitioning,
          error: player.error,
          onOpen: _openPlayer,
          onToggle: ref.read(playerProvider.notifier).togglePlay,
          onQueue: _queue,
        ),
      );
    }
    final player = ref.watch(playerProvider);
    return VideoShell(
      expandedPlatforms: widget.expandedPlatforms,
      platformIcons: widget.windowsAppearance != null,
      index: _index,
      onSelect: (index) => setState(() => _index = index),
      pages: [
        VideoSearchPage(
          platforms: [PlatformType.local, ..._platforms],
          controller: _search,
          onSearch: (text) => _runSearch(text),
          platform: _searchPlatform,
          onPlatformChanged: (platform) {
            setState(() => _searchPlatform = platform);
            unawaited(_runSearch(_committedQuery));
          },
          result: _result,
          submitted: _submitted,
          hotTerms: _hotTerms,
          totals: _totals,
          onRetry: _retrySearch,
          onRefresh: () => _runSearch(_committedQuery),
          onLoadMore: () => _runSearch(_committedQuery, more: true),
          onSongTap: (song) => _play(song, _result.songs),
          onSongLike: _toggleLike,
          onSongMore: _songMore,
          likedKeys: liked,
          currentSong: player.currentSong,
        ),
        for (final platform in _platforms)
          VideoLibraryPage(
            platform: platform,
            onPlaylists: platform == PlatformType.kugou
                ? _kugouPlaylists
                : null,
            result: libraryState(platform),
            loggedIn: auth.isLoggedIn(platform),
            onLogin: () => _account(platform),
            onRefresh: () => _sync(platform),
            onRetry: () => _sync(platform),
            onPlayAll: () {
              final songs = _libraries[platform]?.songs ?? [];
              if (songs.isNotEmpty) unawaited(_play(songs.first, songs));
            },
            onDownloadAll: () => _download(_libraries[platform]?.songs ?? []),
            onSongTap: (song) =>
                _play(song, _libraries[platform]?.songs ?? [song]),
            onSongLike: _toggleLike,
            onSongMore: _songMore,
            likedKeys: liked,
            currentSong: player.currentSong,
            syncComplete: _libraries[platform]?.complete ?? false,
          ),
        _settingsPage(),
      ],
      miniPlayer: VideoMiniPlayer(
        song: player.currentSong,
        isPlaying: player.isPlaying,
        isLoading: player.isTransitioning,
        error: player.error,
        onOpen: _openPlayer,
        onToggle: ref.read(playerProvider.notifier).togglePlay,
        onQueue: _queue,
      ),
    );
  }
}
