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
import 'features/download/domain/entities/download_failure.dart';
import 'features/offline_cache/presentation/providers/offline_cache_provider.dart';
import 'platform/base/platform_registry.dart';
import 'platform/netease/netease_api.dart';
import 'platform/netease/netease_endpoints.dart';
import 'platform/kugou/kugou_api.dart';
import 'platform/kugou/kugou_platform.dart';
import 'core/share/share_service.dart';
import 'video_app/ik/ik_share.dart';
import 'video_app/ik/ik_spatial_runtime.dart';
import 'video_app/ik/ik_impulse_runtime.dart';
import 'video_app/ik/ik_lyrics_action.dart';
import 'video_app/ik/ik_strict_settings.dart';
import 'video_app/ik/ik_user_gain.dart';
import 'video_app/ik/mobile/ik_mobile_scope.dart';
import 'models/audio_quality.dart';
import 'models/platform_type.dart';
import 'models/song.dart';
import 'l10n/video_strings.dart';
import 'video_app/data/video_auth_notifier.dart';
import 'video_app/data/ik_qq_authenticated_playback_api.dart';
import 'video_app/data/ik_qq_guest_standard_recovery.dart';
import 'video_app/data/ik_public_recommendations.dart';
import 'video_app/data/video_session_http.dart';
import 'video_app/data/video_kugou_catalog.dart';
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
import 'video_app/built_in/fixed_importer.dart';
import 'video_app/built_in/managed_settings.dart';
import 'video_app/built_in/local_lx_source_bridge.dart';
import 'video_app/built_in/source_updater.dart';
import 'video_app/multi_source/source_candidates_v3.dart';
import 'video_app/multi_source/balanced_source_planner.dart';
import 'video_app/playback/video_platforms.dart';
import 'video_app/playback/video_stream_state.dart';
import 'video_app/video_app.dart';
import 'video_app/video_preferences.dart';

import 'features/player/data/playback_keep_alive_service.dart';
import 'features/local_music/data/local_music_repository.dart';
import 'features/local_music/presentation/providers/local_music_provider.dart';
import 'video_app/ios/ios_audio_service.dart';
import 'video_app/ios/ios_system_lyrics.dart';
import 'video_app/ios/ios_favorite_command.dart';
import 'video_app/ios/ios_download_folders.dart';
import 'video_app/ios/ios_playback_mix.dart';
import 'video_app/ik/ik_playback_clock.dart';
import 'video_app/ios/ios_local_music_picker.dart';
import 'video_app/ios/ios_lx_sandbox.dart';
import 'video_app/windows/windows_appearance.dart';

/// iPhone 独立组合入口；Android、Windows 继续使用 main_video.dart。
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  try {
    await _startIos();
  } catch (error, stack) {
    debugPrint('LukMusic iOS 启动失败：$error\n$stack');
    runApp(
      const MaterialApp(
        title: 'LukMusic',
        debugShowCheckedModeBanner: false,
        home: Scaffold(
          body: SafeArea(
            child: Center(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: Text('LukMusic 启动失败\n请关闭应用后重试。问题持续时，请反馈此版本的启动情况。'),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

Future<void> _startIos() async {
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
  await Hive.initFlutter();
  final settings = await Hive.openBox('settings');
  final diagnostics = DiagnosticsService.instance;
  await diagnostics.initialize();
  final preferences = VideoPreferences(settings);
  final mix = IosPlaybackMix(
    readPreference: () => preferences.allowConcurrentPlayback,
    save: preferences.setAllowConcurrentPlayback,
  );
  final iosAudio = IosAudioService.withPlaybackMix(mix);
  await iosAudio.initialize(diagnostics: diagnostics);
  await preferences.loadCustomSource();
  await preferences.loadLxSource();
  final balancedPlanner = BalancedSourcePlanner(rotateColdSources: true);
  final sourceSettings = IkManagedSourceSettings(
    preferences,
    enableSmartBalanced: true,
  );
  sourceSettings.load();

  late IkQqAuthenticatedPlaybackApi qqApi;
  late IkQqGuestStandardRecovery qqGuestRecovery;
  final kugouCatalog = VideoKugouCatalog();
  final catalog = ExpandedVideoCatalog(kugou: kugouCatalog);

  final sourceEngine = LxSourceRuntimeV3(
    sandbox: const IosLxSandbox(),
    environment: 'mobile',
    kugouInfo: kugouCatalog.musicInfo,
    qqInfoCancellable: (id, token) => qqApi.withCancellation(
      token,
      () async => (await qqApi.ensureMetadata(id))?.lxInfo ?? {},
    ),
  );
  sourceEngine.enablePlaybackHttpClassification();
  sourceEngine.enableNetworkDiagnostics(
    (event, fields) =>
        diagnostics.record('source_network', event, data: fields),
  );
  if (const bool.fromEnvironment('IK_SOURCE_TIMING')) {
    sourceEngine.enablePlaybackTiming(
      (event, fields) =>
          diagnostics.record('source_timing', event, data: fields),
    );
  }
  late final ProviderContainer container;
  final sourceCatalog = await IkSourceCatalog.load();
  final sourceImporter = IkFixedSourceImporter(engine: sourceEngine)
    ..enablePreparationDiagnostics(
      (event, fields) =>
          diagnostics.record('source_prepare', event, data: fields),
    );
  final catalogCoordinator = IkSourceCatalogCoordinator(
    catalog: sourceCatalog,
    settings: sourceSettings,
    importer: sourceImporter,
    runtimeId: 'ios-lx3',
    isPlaybackActive: () {
      final state = container.read(playerProvider);
      return state.currentSong != null || state.isTransitioning;
    },
  );
  late final IkLocalLxSourceBridge localSourceBridge;
  final sourceUpdater = IkSourceUpdater(
    coordinator: catalogCoordinator,
    engine: sourceEngine,
    isResolving: () => container.read(playerProvider).isTransitioning,
    isLocalImportBusy: () => localSourceBridge.busy,
  );
  final documents = await getApplicationDocumentsDirectory();
  final support = await getApplicationSupportDirectory();
  localSourceBridge = IkLocalLxSourceBridge.bundled(
    settings: sourceSettings,
    engine: sourceEngine,
    directory: Directory('${support.path}/bundled-lx-sources'),
    runtimeId: 'ios-lx3',
    catalog: sourceCatalog,
    retainUnavailableSources: true,
    isSourceWorkBusy: () {
      final playback = container.read(playerProvider);
      return catalogCoordinator.busy ||
          sourceUpdater.busy ||
          playback.isPlaying ||
          playback.isTransitioning;
    },
  );
  await localSourceBridge.reconcileStartup();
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
  final unifiedPreferences = IkManagedMusicPreferences(
    preferences,
    sources: sourceSettings,
  )..load();
  final mobileAppearance = WindowsAppearance(
    preferences: unifiedPreferences,
    directory: Directory('${support.path}/appearance'),
    backgroundCacheWidth: 1440,
  );
  await mobileAppearance.initializeMobileBackground();
  final effectiveQuality = unifiedPreferences.quality;
  final sourceRouter = PreparedSourceRouter(
    platformResolver: PlatformRegistry.get,
    fixedQuality: effectiveQuality,
  )..enableIosPlaybackClock();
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
      if (candidate.quality == AudioLevel.low &&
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
  QuickSourceTransport.install(customSourceDio);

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
      iosPlaybackMixProvider.overrideWith((ref) => mix),
      iosNowPlayingLyricProvider.overrideWithValue(iosAudio.setNowPlayingLyric),
      ikCompactMobileDetailsProvider.overrideWithValue(true),
      ikMobileGramophoneProvider.overrideWithValue(true),
      ikMobileVinylPlayerProvider.overrideWithValue(true),
      ikPlayerLyricBrowseTimeProvider.overrideWithValue(true),
      ikMobilePlaybackClockProvider.overrideWithValue(
        sourceRouter.playbackClock,
      ),
      ikSourceCatalogProvider.overrideWithValue(catalogCoordinator),
      ikSourceUpdaterProvider.overrideWithValue(sourceUpdater),
      ikLocalLxSourceBridgeProvider.overrideWithValue(localSourceBridge),
      floatingLyricsProvider.overrideWith(
        (ref) => IkStrictFloatingLyricsNotifier(),
      ),
      localMusicProvider.overrideWith((ref) {
        final scanner = LocalMusicRepository();
        final notifier = IosFolderLibraryNotifier(
          IosFolderMusicPicker(scanner),
        );
        unawaited(notifier.initialize());
        return notifier;
      }),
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
      ikDiscoveryRadiosProvider.overrideWith(
        (ref) => ref
            .watch(ikPublicRecommendationsProvider)
            .recommendedRadioCatalog(),
      ),
      authProvider.overrideWith((ref) => VideoAuthNotifier()),
      downloadProvider.overrideWith(
        (ref) => DownloadNotifier(
          manager: IosDownloadManager(
            folders: IosDownloadFolders(settings),
            supportDirectory: support,
            freeSpaceProbe: (_) async => null,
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
            IkCatalogPlayerNotifier.withAudioBackend(
                audioControllerFactory: iosAudio.createAudioController,
                notificationController: iosAudio,
                keepAliveController: const NoopPlaybackKeepAliveController(),
                balancedPlanner: balancedPlanner,
                smartBalancedEnabled: () => sourceSettings.smartBalanced,
                preservePlaybackOnSettingsChange: true,
                quickSourceRecovery: true,
                quickResolveTimeout: const Duration(seconds: 5),
                quickLoadTimeout: const Duration(seconds: 5),
                quickBudget: const Duration(seconds: 15),
                userGain: ref.read(ikUserGainProvider.notifier),
                catalogCoordinator: catalogCoordinator,
                settings: sourceSettings,
                router: sourceRouter,
                // windows 是沿用的标准取流能力开关，原 Android 入口同样启用。
                // iOS 使用相同的纯 Dart 会话校验与标准音质恢复。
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
                            windows: true,
                            smartBalanced: sourceSettings.smartBalanced,
                          ),
                          windows: true,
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
                playbackMemoryStore: HivePlayerPlaybackMemoryStore(
                  restoreLocalPath: (path) =>
                      IosLocalMusicPicker.restorePath(path, documents),
                ),
                isOfflineModeEnabled: () =>
                    ref.read(offlineCacheSettingsProvider).offlineMode,
                offlineFilePathResolver: (song) =>
                    ref.read(downloadProvider.notifier).localFilePathFor(song),
              )
              ..enableOfficialStandardOnTimeout()
              ..enableResilientBalancedRecovery()
              ..enableIncompleteMediaRecovery();
        player
          ..enableAutomaticSourcePlayback()
          ..enableAdaptiveSourceHedging();

        player.enableQueueTransportForNotifications();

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
  for (final dio in [qqDio, neteaseDio, kugouDio, sourceEngine.dio]) {
    QuickSourceTransport.install(dio);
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
      dailyThirtyRecommendations: true,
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
  IosFavoriteCommand.connect(container);
  runApp(
    UncontrolledProviderScope(
      container: container,
      child: VideoMusicApp.mobile(
        redesign: true,
        workspace: true,
        alignToDesign: true,
        pageInteractionRefinements: true,
        workspacePageRefinements: true,
        quickExperienceRefinements: true,
        mobileKeyboardLayout: true,
        dismissSourceMenuOnBack: true,
        expandedPlatforms: true,
        catalog: catalog,
        preferences: preferences,
        customSourceCredentials: customSourceCredentials,
        customSourceDio: customSourceDio,
        sourceSettings: sourceSettings,
        sourceEngine: sourceEngine,
        unifiedPreferences: unifiedPreferences,
        mobileAppearance: mobileAppearance,
        onCustomSourceChanged: () {
          playbackCustomSourceFallback.cancel();
          downloadCustomSourceFallback.cancel();
        },
      ),
    ),
  );
  WidgetsBinding.instance.addPostFrameCallback((_) {
    unawaited(() async {
      await localSourceBridge.importOnce();
      await catalogCoordinator.prepareOnce();
      sourceUpdater.start();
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
