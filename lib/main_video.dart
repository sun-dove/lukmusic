import 'l10n/ik_impulse_strings.dart';
import 'l10n/source_strings.dart';

import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:dio/dio.dart';
import 'package:path_provider/path_provider.dart';

import 'core/diagnostics/diagnostics_service.dart';
import 'core/network/platform_http.dart';
import 'features/player/data/background_audio_initializer.dart';
import 'features/player/data/playback_notification_service.dart';
import 'features/player/data/player_playback_memory_store.dart';
import 'features/player/presentation/providers/player_provider.dart';
import 'features/floating_lyrics/presentation/providers/floating_lyrics_provider.dart';
import 'features/audio_effects/presentation/providers/audio_effects_provider.dart';
import 'features/auth/presentation/providers/auth_provider.dart';
import 'features/download/presentation/providers/download_provider.dart';
import 'features/download/presentation/providers/download_quality_provider.dart';
import 'features/discovery/presentation/providers/recommendations_provider.dart';
import 'features/library/presentation/providers/my_playlists_provider.dart';
import 'features/library/presentation/providers/library_metadata_provider.dart';
import 'l10n/ik_strings.dart';
import 'video_app/ik/ik_home_page.dart';
import 'features/download/data/repositories/download_manager.dart';
import 'features/download/domain/entities/download_failure.dart';
import 'features/offline_cache/presentation/providers/offline_cache_provider.dart';
import 'platform/base/platform_registry.dart';
import 'platform/netease/netease_api.dart';
import 'platform/netease/netease_endpoints.dart';
import 'platform/kugou/kugou_api.dart';
import 'platform/kugou/kugou_platform.dart';
import 'core/platform/platform_utils.dart';
import 'core/share/share_service.dart';
import 'video_app/ik/ik_share.dart';
import 'video_app/ik/ik_spatial_runtime.dart';
import 'video_app/ik/ik_impulse_runtime.dart';
import 'video_app/ik/ik_lyrics_action.dart';
import 'video_app/ik/ik_playback_clock.dart';
import 'video_app/ik/ik_desktop_lyrics_style.dart';
import 'video_app/ik/ik_strict_settings.dart';
import 'video_app/ik/ik_user_gain.dart';
import 'video_app/ik/ik_windows_preview.dart';
import 'video_app/ik/ik_single_font_preview.dart';
import 'video_app/ik/mobile/ik_mobile_scope.dart';
import 'video_app/ik/mobile/ik_mobile_preview.dart';
import 'video_app/ik/mobile/ik_mobile_lyric_fonts.dart';
import 'models/audio_quality.dart';
import 'models/platform_type.dart';
import 'models/song.dart';
import 'l10n/video_strings.dart';
import 'video_app/data/video_auth_notifier.dart';
import 'video_app/data/ik_qq_authenticated_playback_api.dart';
import 'video_app/data/ik_qq_guest_standard_recovery.dart';
import 'video_app/data/video_session_http.dart';
import 'video_app/data/video_kugou_catalog.dart';
import 'video_app/data/video_windows_storage.dart';
import 'video_app/custom_source/custom_source_client.dart';
import 'video_app/custom_source/custom_source_models.dart';
import 'video_app/custom_source/custom_source_playback.dart';
import 'video_app/custom_source/custom_source_storage.dart';
import 'video_app/lx_source/lx_source.dart';
import 'video_app/lx_source/lx_runtime.dart';
import 'video_app/lx_source/lx_runtime_v3.dart';
import 'video_app/multi_source/source_coordinator.dart';
import 'video_app/multi_source/source_service.dart';
import 'video_app/multi_source/quick_source_transport.dart';
import 'video_app/multi_source/multi_source_player.dart';
import 'video_app/built_in/catalog.dart';
import 'video_app/built_in/catalog_coordinator.dart';
import 'video_app/built_in/catalog_player.dart';
import 'video_app/built_in/catalog_sandbox.dart';
import 'video_app/built_in/fixed_importer.dart';
import 'video_app/built_in/managed_settings.dart';
import 'video_app/built_in/source_updater.dart';
import 'video_app/built_in/local_lx_source_bridge.dart';
import 'video_app/multi_source/source_candidates_v3.dart';
import 'video_app/multi_source/balanced_source_planner.dart';
import 'video_app/playback/video_platforms.dart';
import 'video_app/playback/video_stream_state.dart';
import 'video_app/ik/ik_glass.dart';
import 'video_app/video_app.dart';
import 'video_app/video_preferences.dart';
import 'video_app/windows/ik_serialized_windows_lx_sandbox.dart';
import 'video_app/windows/ik_prewarmed_windows_lx_sandbox.dart';
import 'video_app/windows/managed_windows_lx_sandbox.dart';
import 'video_app/windows/windows_appearance.dart';
import 'video_app/windows/windows_window_controller.dart';

Future<void> _refreshGlassQuality() async {
  try {
    IkGlassSurface.powerSaving.value =
        await const MethodChannel('lukmusic/glass')
            .invokeMethod<bool>('reduceBlur') ??
        false;
  } on PlatformException {
    IkGlassSurface.powerSaving.value = true;
  } on MissingPluginException {
    IkGlassSurface.powerSaving.value = true;
  }
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  LicenseRegistry.addLicense(() async* {
    yield LicenseEntryWithLineBreaks([
      'node-forge 1.3.1',
    ], await rootBundle.loadString('assets/lx-runtime/forge-LICENSE'));
    yield LicenseEntryWithLineBreaks([
      'pako 2.1.0',
    ], await rootBundle.loadString('assets/lx-runtime/pako-LICENSE'));
    yield LicenseEntryWithLineBreaks([
      IkImpulseStrings.aospLicenseName,
    ], await rootBundle.loadString('assets/audio-effects/AOSP-LICENSE'));
    if (ikClearImpulsePreviewEnabled) {
      yield LicenseEntryWithLineBreaks(
        [IkImpulseStrings.clearLicenseName],
        await rootBundle.loadString(
          'assets/audio-effects/Clear-impulse-NOTICE',
        ),
      );
      yield LicenseEntryWithLineBreaks(
        ['FFTConvolver · HiFi-LoFi'],
        await rootBundle.loadString(
          'assets/audio-effects/FFTConvolver-LICENSE',
        ),
      );
    }
  });
  final windowsStorage = PlatformUtils.isWindows
      ? await initializeWindowsVideoHive()
      : null;
  if (windowsStorage != null) {
    await initializeWindowsVideoDatabase(windowsStorage);
  }
  if (windowsStorage == null) await Hive.initFlutter();
  final settings = await Hive.openBox('settings');
  final diagnostics = windowsStorage == null
      ? DiagnosticsService.instance
      : DiagnosticsService(directoryProvider: () async => windowsStorage);
  await diagnostics.initialize();
  final preferences = VideoPreferences(settings);
  if (PlatformUtils.isAndroid) {
    await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    await _refreshGlassQuality();
    AppLifecycleListener(onResume: _refreshGlassQuality);
    await AudioServicePlayerController.instance.setAllowConcurrentPlayback(
      preferences.allowConcurrentPlayback,
    );
  }
  await BackgroundAudioInitializer.initializeVideoMusic(
    diagnostics: diagnostics,
  );
  await preferences.loadCustomSource();
  await preferences.loadLxSource();
  final useBalancedPlayback =
      PlatformUtils.isWindows || PlatformUtils.isAndroid;
  final balancedPlanner = useBalancedPlayback
      ? BalancedSourcePlanner(rotateColdSources: true)
      : null;
  final sourceSettings = IkManagedSourceSettings(
    preferences,
    enableSmartBalanced: useBalancedPlayback,
  );
  sourceSettings.load();
  late IkQqAuthenticatedPlaybackApi qqApi;
  late IkQqGuestStandardRecovery qqGuestRecovery;
  final kugouCatalog = VideoKugouCatalog();
  final catalog = ExpandedVideoCatalog(kugou: kugouCatalog);
  final windowsSandbox = PlatformUtils.isWindows
      ? ManagedWindowsLxSandbox()
      : null;
  final prewarmedSandbox = windowsSandbox == null
      ? null
      : IkPrewarmedWindowsLxSandbox(windowsSandbox);
  final sourceEngine = LxSourceRuntimeV3(
    sandbox: prewarmedSandbox == null
        ? null
        : IkCatalogSandbox(IkSerializedWindowsLxSandbox(prewarmedSandbox)),
    environment: PlatformUtils.isDesktop ? 'desktop' : 'mobile',
    kugouInfo: kugouCatalog.musicInfo,
    qqInfoCancellable: (id, token) => qqApi.withCancellation(
      token,
      () async => (await qqApi.ensureMetadata(id))?.lxInfo ?? {},
    ),
  );
  if (useBalancedPlayback) sourceEngine.enablePlaybackHttpClassification();
  if (const bool.fromEnvironment('IK_SOURCE_TIMING')) {
    sourceEngine.enablePlaybackTiming(
      (event, fields) =>
          diagnostics.record('source_timing', event, data: fields),
    );
  }
  late final ProviderContainer container;
  final sourceCatalog = await IkSourceCatalog.load();
  final catalogCoordinator = IkSourceCatalogCoordinator(
    catalog: sourceCatalog,
    settings: sourceSettings,
    importer: IkFixedSourceImporter(engine: sourceEngine),
    runtimeId: '${Platform.operatingSystem}-lx3',
    isPlaybackActive: () {
      final state = container.read(playerProvider);
      return state.currentSong != null || state.isTransitioning;
    },
  );
  IkLocalLxSourceBridge? localSourceBridge;
  final sourceUpdater = useBalancedPlayback
      ? IkSourceUpdater(
          coordinator: catalogCoordinator,
          engine: sourceEngine,
          isResolving: () => container.read(playerProvider).isTransitioning,
          isLocalImportBusy: () => localSourceBridge?.busy == true,
        )
      : null;
  if (PlatformUtils.isWindows || PlatformUtils.isAndroid) {
    final sourceSupport =
        windowsStorage ?? await getApplicationSupportDirectory();
    localSourceBridge = IkLocalLxSourceBridge.bundled(
      settings: sourceSettings,
      engine: sourceEngine,
      directory: Directory('${sourceSupport.path}/bundled-lx-sources'),
      runtimeId: '${Platform.operatingSystem}-lx3',
      catalog: sourceCatalog,
      retainUnavailableSources: true,
      isSourceWorkBusy: () {
        final playback = container.read(playerProvider);
        return catalogCoordinator.busy ||
            sourceUpdater?.busy == true ||
            playback.isPlaying ||
            playback.isTransitioning;
      },
    );
    await localSourceBridge.reconcileStartup();
  }
  if (balancedPlanner != null) {
    const historyKey = 'ik.playback.sourceSuccess.v1';
    Future<void> historyWrites = Future.value();
    balancedPlanner.enablePersistentHistory(
      settings.get(historyKey),
      sourceSettings.value,
      (snapshot) {
        historyWrites = historyWrites.then((_) async {
          try {
            await settings.put(historyKey, snapshot);
          } catch (_) {
            // 保存失败只影响下次启动的来源顺序。
          }
        });
      },
    );
  }
  final previewFont =
      ikSingleFontPreview ||
      ikWindowsPagePreviewEnabled ||
      ikAndroidPagePreviewEnabled;
  final lyricFonts = IkMobileLyricFonts(settings);
  final defaultNativeFont = previewFont
      ? await lyricFonts.nativeFile(IkMobileLyricFonts.pingFangFamily)
      : null;
  final windowsAppearance = windowsStorage == null
      ? null
      : WindowsAppearance(
          preferences: IkManagedMusicPreferences(
            preferences,
            sources: sourceSettings,
          )..load(),
          directory: Directory('${windowsStorage.path}/appearance'),
          useBundledPingFang: ikWindowsPagePreviewEnabled,
          window: WindowsWindowController(
            beforeExit: () async {
              localSourceBridge?.dispose();
              sourceUpdater?.dispose();
              catalogCoordinator.dispose();
              await prewarmedSandbox?.shutdown();
              await windowsSandbox!.shutdown();
            },
          ),
        );
  if (windowsAppearance != null) await windowsAppearance.initialize();
  final floatingStyle = settings.get('floating_lyrics_settings');
  final floatingFamily = floatingStyle is Map
      ? floatingStyle['fontFamily']
      : null;
  if (floatingFamily is String && lyricFonts.manages(floatingFamily)) {
    try {
      await lyricFonts.ensure(floatingFamily);
    } catch (_) {
      // 字体文件缺失时由系统回退，设置页提供重新导入入口。
    }
  }
  final unifiedPreferences =
      windowsAppearance?.preferences ??
      (IkManagedMusicPreferences(preferences, sources: sourceSettings)..load());
  WindowsAppearance? mobileAppearance;
  if (ikAndroidPagePreviewEnabled) {
    final support = await getApplicationSupportDirectory();
    mobileAppearance = WindowsAppearance(
      preferences: unifiedPreferences,
      directory: Directory('${support.path}/appearance'),
      backgroundCacheWidth: 1440,
    );
    await mobileAppearance.initializeMobileBackground();
  }
  final effectiveQuality = unifiedPreferences.quality;
  final sourceRouter = PreparedSourceRouter(
    platformResolver: PlatformRegistry.get,
    fixedQuality: effectiveQuality,
  )..enableWindowsProgressConfirmedPlay();
  if (PlatformUtils.isWindows) sourceRouter.enableWindowsPlaybackClock();
  if (ikAndroidPagePreviewEnabled) sourceRouter.enableAndroidLyricClock();
  final streamInfos = <String, VideoStreamInfo>{};
  final balancedEvidenceKey = Object();
  final sourceService = MultiSourceService(
    platformResolver: PlatformRegistry.get,
    engine: sourceEngine,
    officialResolve: (song, candidate, token) {
      Future<String> request() =>
          PlatformRegistry.get(song.platform)
              .getSongUrl(song.id, quality: candidate.quality);
      if (song.platform != PlatformType.qq) return request();
      if (useBalancedPlayback &&
          candidate.quality == AudioLevel.low &&
          Zone.current[balancedEvidenceKey] != null) {
        return qqApi.withPublicStandardPlayback(token, request);
      }
      return qqApi.withCancellation(token, request);
    },
    streamInfo: (song) =>
        ((Zone.current[balancedEvidenceKey] as Map<String, VideoStreamInfo>?) ??
        streamInfos)['${song.platform.name}:${song.id}'],
  );
  const customSourceCredentials = SecureCustomSourceCredentialStore();
  final customSourceDio = Dio();
  if (PlatformUtils.isWindows || PlatformUtils.isAndroid) {
    QuickSourceTransport.install(customSourceDio);
  }
  void Function(Song, CustomSourceResult)? customSourceResolved;
  final customSourceResolver = _PreferenceCustomSourceResolver(
    preferences: preferences,
    dio: customSourceDio,
    credentials: customSourceCredentials,
    lxEngine: sourceEngine,
  );
  final playbackCustomSourceFallback = CustomSourcePlaybackFallback(
    resolver: customSourceResolver,
    config: () => preferences.activeExpandedSourceConfig,
    onResolved: (song, result) => customSourceResolved?.call(song, result),
  );
  final downloadCustomSourceFallback = CustomSourcePlaybackFallback(
    resolver: customSourceResolver,
    config: () => preferences.activeExpandedSourceConfig,
  );
  container = ProviderContainer(
    overrides: [
      ikCompactMobileDetailsProvider.overrideWithValue(PlatformUtils.isAndroid),
      ikMobileGramophoneProvider.overrideWithValue(PlatformUtils.isAndroid),
      ikMobileVinylPlayerProvider.overrideWithValue(PlatformUtils.isAndroid),
      ikPlayerLyricBrowseTimeProvider.overrideWithValue(
        PlatformUtils.isAndroid || PlatformUtils.isWindows,
      ),
      ikCompactLyricsEnabledProvider.overrideWithValue(PlatformUtils.isWindows),
      if (PlatformUtils.isWindows)
        ikPlaybackClockProvider.overrideWithValue(sourceRouter.playbackClock),
      if (ikAndroidPagePreviewEnabled)
        ikAndroidLyricClockProvider.overrideWithValue(
          sourceRouter.playbackClock,
        ),
      ikSourceCatalogProvider.overrideWithValue(catalogCoordinator),
      ikSourceUpdaterProvider.overrideWithValue(sourceUpdater),
      ikLocalLxSourceBridgeProvider.overrideWithValue(localSourceBridge),
      floatingLyricsProvider.overrideWith(
        (ref) => IkStrictFloatingLyricsNotifier(
          defaultFontFamily: previewFont
              ? IkMobileLyricFonts.pingFangFamily
              : null,
          defaultNativeFontFile: defaultNativeFont?.path,
        ),
      ),
      audioEffectsSettingsProvider.overrideWith(
        (ref) => IkStrictAudioSettings(),
      ),
      offlineCacheSettingsProvider.overrideWith(
        (ref) => IkStrictCacheSettings(),
      ),
      libraryMetadataProvider.overrideWithValue(true),
      shareServiceProvider.overrideWithValue(
        const IkShareService(SharePlusChannel()),
      ),
      myPlaylistsProvider.overrideWith(
        (ref) => MyPlaylistsNotifier(
          invalidShareMessage: IkStrings.invalidPlaylistLink,
          importFailureLabel: IkStrings.importPlaylistFailed,
        ),
      ),
      downloadQualityProvider.overrideWithValue(
        (platform) => effectiveQuality(platform, download: true),
      ),
      recommendationsProvider.overrideWith(
        (ref) => IkRecommendationsNotifier(),
      ),
      authProvider.overrideWith((ref) => VideoAuthNotifier()),
      downloadProvider.overrideWith(
        (ref) => DownloadNotifier(
          manager: DownloadManager(
            urlResolver: (song, quality) async {
              final policy = sourceSettings.value;
              if (policy.autoSwitch || policy.sourceFirst) {
                final session = SourceSession(
                  exclusions: sourceExclusionsV3(
                    song,
                    quality,
                    policy,
                    download: true,
                  ),
                  candidates: buildSourceCandidatesV3(
                    song,
                    quality,
                    policy,
                    download: true,
                  ),
                  resolve: (candidate, token) => sourceService.resolve(
                    song,
                    candidate,
                    token,
                    purpose: CustomSourcePurpose.download,
                  ),
                );
                try {
                  final resolved = await session.next();
                  if (resolved != null) return resolved.url.toString();
                  throw DownloadFailure(
                    kind: session.budgetExpired
                        ? DownloadFailureKind.network
                        : DownloadFailureKind.unknown,
                    message: session.budgetExpired
                        ? SourceStrings.downloadTimeout(
                            session.remaining,
                            session.summary,
                          )
                        : SourceStrings.downloadFailed(session.summary),
                  );
                } finally {
                  session.cancel();
                }
              }
              final platform = PlatformRegistry.get(song.platform);
              try {
                return await platform.getSongUrl(song.id, quality: quality);
              } on Object catch (error) {
                final result = await downloadCustomSourceFallback.resolve(
                  song,
                  quality,
                  error,
                  purpose: CustomSourcePurpose.download,
                );
                if (result == null) rethrow;
                return result.url.toString();
              }
            },
          ),
          policy: () => ref.read(offlineCacheSettingsProvider).toQueuePolicy(),
        ),
      ),
      playerProvider.overrideWith((ref) {
        final player =
            IkCatalogPlayerNotifier(
                balancedPlanner: balancedPlanner,
                smartBalancedEnabled: () => sourceSettings.smartBalanced,
                preservePlaybackOnSettingsChange: useBalancedPlayback,
                quickSourceRecovery:
                    PlatformUtils.isWindows || PlatformUtils.isAndroid,
                quickResolveTimeout: const Duration(seconds: 5),
                quickLoadTimeout: const Duration(seconds: 5),
                quickBudget: const Duration(seconds: 15),
                userGain: ref.read(ikUserGainProvider.notifier),
                catalogCoordinator: catalogCoordinator,
                settings: sourceSettings,
                router: sourceRouter,
                resolve: (song, candidate, token) =>
                    sourceSettings.smartBalanced && candidate.official
                    ? runZoned(
                        () => qqApi.withAuthenticatedStandardPlayback(
                          song,
                          candidate,
                          token,
                          () => qqGuestRecovery.resolveStandard(
                            song,
                            candidate,
                            token,
                            windows: useBalancedPlayback,
                            smartBalanced: sourceSettings.smartBalanced,
                          ),
                          windows: useBalancedPlayback,
                          smartBalanced: sourceSettings.smartBalanced,
                        ),
                        zoneValues: {
                          balancedEvidenceKey: <String, VideoStreamInfo>{},
                        },
                      )
                    : sourceService.resolve(song, candidate, token),
                onProgress: (value) =>
                    ref.read(sourcePlaybackViewProvider.notifier).state = value,
                legacyFallback: playbackCustomSourceFallback,
                playbackMemoryStore: HivePlayerPlaybackMemoryStore(),
                isOfflineModeEnabled: () =>
                    ref.read(offlineCacheSettingsProvider).offlineMode,
                offlineFilePathResolver: (song) =>
                    ref.read(downloadProvider.notifier).localFilePathFor(song),
              )
              ..enableOfficialStandardOnTimeout()
              ..enableResilientBalancedRecovery()
              ..enableIncompleteMediaRecovery()
              ..enableAndroidStableMediaResume();
        if (useBalancedPlayback) {
          player
            ..enableAutomaticSourcePlayback()
            ..enableAdaptiveSourceHedging();
        }
        if (ikAndroidPagePreviewEnabled) {
          player.enableQueueTransportForNotifications();
        }
        if (const bool.fromEnvironment('IK_SOURCE_TIMING')) {
          player.enableSourceTiming(
            (event, fields) =>
                diagnostics.record('source_timing', event, data: fields),
          );
        }
        return player;
      }),
    ],
  );
  void onResolved(VideoStreamInfo info) {
    final key = '${info.platform.name}:${info.songId}';
    final evidence =
        Zone.current[balancedEvidenceKey] as Map<String, VideoStreamInfo>?;
    evidence?[key] = info;
    qqApi.publishAuthenticatedResolution(() {
      streamInfos[key] = info;
      container
          .read(videoStreamInfoProvider.notifier)
          .update(
            (values) => {
              ...values,
              '${info.platform.name}:${info.songId}': info,
            },
          );
    });
  }

  final auth = container.read(authProvider.notifier) as VideoAuthNotifier;
  if (balancedPlanner != null) {
    auth.personalDailyAuthChanges.addListener(balancedPlanner.clear);
    container.listen(authProvider, (previous, next) {
      if (PlatformType.musicServices.any(
        (platform) =>
            previous?.userFor(platform)?.id != next.userFor(platform)?.id &&
            (auth.sessionEpoch(platform) > 0 ||
                previous?.userFor(platform) != null),
      )) {
        balancedPlanner.clear();
      }
    });
  }
  customSourceResolved = (song, result) => container
      .read(videoStreamInfoProvider.notifier)
      .update(
        (values) => {
          ...values,
          '${song.platform.name}:${song.id}': VideoStreamInfo(
            platform: song.platform,
            songId: song.id,
            requestedQuality: effectiveQuality(song.platform),
            actualQuality: result.actualQuality,
            actualFormat: result.format,
            actualBitrate: result.bitrate,
            customSourceName: result.sourceName,
          ),
        },
      );
  final qqDio = createPlatformDio(
    platform: PlatformType.qq,
    headers: {
      'User-Agent':
          'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36',
      'Referer': 'https://y.qq.com/',
      'Origin': 'https://y.qq.com',
    },
  );
  final neteaseDio = createPlatformDio(
    platform: PlatformType.netease,
    baseUrl: NeteaseEndpoints.baseUrl,
    headers: {
      'User-Agent': 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Safari/537.36 Chrome/125.0.0.0 NeteaseMusicDesktop/3.0.18.203152',
      'Referer': '${NeteaseEndpoints.baseUrl}/',
      'Origin': NeteaseEndpoints.baseUrl,
    },
  );
  final kugouDio = createPlatformDio(
    platform: PlatformType.kugou,
    headers: {
      'User-Agent': 'Mozilla/5.0 (Linux; Android 11) AppleWebKit/537.36',
    },
  );
  attachVideoSessionGuard(qqDio, PlatformType.qq, auth);
  attachVideoSessionGuard(neteaseDio, PlatformType.netease, auth);
  attachVideoSessionGuard(kugouDio, PlatformType.kugou, auth);
  if (PlatformUtils.isWindows || PlatformUtils.isAndroid) {
    for (final dio in [qqDio, neteaseDio, kugouDio, sourceEngine.dio]) {
      QuickSourceTransport.install(dio);
    }
  }
  qqApi = IkQqAuthenticatedPlaybackApi(
    dio: qqDio,
    session: () {
      final state = container.read(authProvider);
      return IkQqGuestSession(
        authenticated: state.isLoggedIn(PlatformType.qq),
        complete: qqApi.hasCompleteMusicSession,
        busy:
            state.isLoading ||
            auth.isPersonalDailyAuthChanging(PlatformType.qq),
        epoch: auth.sessionEpoch(PlatformType.qq),
        revision: qqApi.personalDailySessionChanges.value,
      );
    },
  );
  qqGuestRecovery = IkQqGuestStandardRecovery(
    resolve: (song, candidate, token) =>
        sourceService.resolve(song, candidate, token),
    session: () {
      final state = container.read(authProvider);
      return IkQqGuestSession(
        authenticated: state.isLoggedIn(PlatformType.qq),
        complete: qqApi.hasCompleteMusicSession,
        busy:
            state.isLoading ||
            auth.isPersonalDailyAuthChanging(PlatformType.qq),
        epoch: auth.sessionEpoch(PlatformType.qq),
        revision: qqApi.personalDailySessionChanges.value,
      );
    },
    onResolved: onResolved,
  );
  PlatformRegistry.register(
    VideoQqPlatform(
      api: qqApi,
      onResolved: onResolved,
      dailyThirtyRecommendations:
          PlatformUtils.isWindows || PlatformUtils.isAndroid,
    ),
  );
  PlatformRegistry.register(
    VideoNeteasePlatform(
      api: NeteaseApi(dio: neteaseDio),
      onResolved: onResolved,
    ),
  );
  PlatformRegistry.register(
    KugouPlatform(api: KugouApi(dio: kugouDio), enableNewSongs: true),
  );
  container.read(ikSpatialRuntimeProvider);
  if (ikClearImpulsePreviewEnabled) {
    container.read(ikImpulseRuntimeProvider);
  }
  runApp(
    UncontrolledProviderScope(
      container: container,
      child:
          (PlatformUtils.isAndroid ? VideoMusicApp.mobile : VideoMusicApp.new)(
            redesign: true,
            workspace: true,
            alignToDesign: true,
            pageInteractionRefinements: true,
            workspacePageRefinements: true,
            quickExperienceRefinements: true,
            mobileKeyboardLayout: !PlatformUtils.isDesktop,
            dismissSourceMenuOnBack: !PlatformUtils.isDesktop,
            expandedPlatforms: true,
            catalog: catalog,
            preferences: preferences,
            customSourceCredentials: customSourceCredentials,
            customSourceDio: customSourceDio,
            sourceSettings: sourceSettings,
            sourceEngine: sourceEngine,
            windowsAppearance: windowsAppearance,
            mobileAppearance: mobileAppearance,
            unifiedPreferences: unifiedPreferences,
            onCustomSourceChanged: () {
              playbackCustomSourceFallback.cancel();
              downloadCustomSourceFallback.cancel();
            },
          ),
    ),
  );
  WidgetsBinding.instance.addPostFrameCallback((_) {
    prewarmedSandbox?.warmUp();
    unawaited(() async {
      await localSourceBridge?.importOnce();
      await catalogCoordinator.prepareOnce();
      sourceUpdater?.start();
    }());
  });
}

class _PreferenceCustomSourceResolver implements CustomSourceResolver {
  _PreferenceCustomSourceResolver({
    required this.preferences,
    required this.dio,
    required this.credentials,
    LxSourceEngine? lxEngine,
  }) : _lxEngine = lxEngine ?? LxSourceRuntime();

  final VideoPreferences preferences;
  final Dio dio;
  final CustomSourceCredentialStore credentials;
  final LxSourceEngine _lxEngine;

  @override
  Future<CustomSourceResult> resolve(
    CustomSourceRequest request, {
    CancelToken? cancelToken,
  }) {
    final lx = preferences.lxSource;
    if (lx?.enabled == true) {
      return LxCustomSourceResolver(
        config: lx!,
        engine: _lxEngine,
      ).resolve(request, cancelToken: cancelToken);
    }
    final config = preferences.customSource;
    if (config == null) {
      throw const CustomSourceException(
        code: CustomSourceFailureCode.sourceUnavailable,
        message: VideoStrings.customSourceMissing,
        retryable: false,
      );
    }
    return HttpCustomSourceResolver(
      config: config,
      dio: dio,
      credentialStore: credentials,
    ).resolve(request, cancelToken: cancelToken);
  }
}
