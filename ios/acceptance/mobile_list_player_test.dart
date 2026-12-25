import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:mconnect/core/platform/platform_utils.dart';
import 'package:mconnect/features/album/presentation/providers/album_provider.dart';
import 'package:mconnect/features/artist/presentation/providers/artist_provider.dart';
import 'package:mconnect/features/download/domain/entities/download_task.dart';
import 'package:mconnect/features/download/presentation/providers/download_provider.dart';
import 'package:mconnect/features/library/data/my_playlists_repository.dart';
import 'package:mconnect/features/library/presentation/providers/history_provider.dart';
import 'package:mconnect/features/library/presentation/providers/likes_provider.dart';
import 'package:mconnect/features/library/presentation/providers/my_playlists_provider.dart';
import 'package:mconnect/features/player/presentation/providers/player_provider.dart';
import 'package:mconnect/features/toplist/presentation/providers/toplist_detail_provider.dart';
import 'package:mconnect/features/toplist/presentation/providers/toplists_provider.dart';
import 'package:mconnect/l10n/app_localizations.dart';
import 'package:mconnect/models/audio_quality.dart';
import 'package:mconnect/models/platform_type.dart';
import 'package:mconnect/models/playlist.dart';
import 'package:mconnect/models/song.dart';
import 'package:mconnect/models/toplist.dart';
import 'package:mconnect/video_app/ik/ik_downloads_workspace.dart';
import 'package:mconnect/video_app/ik/ik_recent_page.dart';
import 'package:mconnect/video_app/ik/ik_song_table.dart';
import 'package:mconnect/video_app/ik/ik_workspace_navigation.dart';
import 'package:mconnect/video_app/ik/mobile/ik_mobile_shell.dart';
import 'package:mconnect/video_app/ik/mobile/ik_mobile_playback.dart';
import 'package:mconnect/video_app/ik/mobile/ik_mobile_scope.dart';
import 'package:mconnect/video_app/multi_source/multi_source_player.dart';

// 使用正式 refined router、shell 和真实列表，只替换数据与音频边界。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  tearDown(() {
    // ignore: invalid_use_of_visible_for_testing_member
    PlatformUtils.setDebugOverride(null);
  });

  for (final platform in [AppPlatform.android, AppPlatform.ios]) {
    testWidgets('${platform.name} 迷你播放器准备音源时用播放键转圈而不显示准备文案', (tester) async {
      await _show(
        tester,
        platform: platform,
        sourcePlayback: const SourcePlaybackView(automatic: true, busy: true),
        settle: false,
      );
      final toggle = find.byKey(const ValueKey('ik-mobile-mini-toggle'));
      expect(toggle, findsOneWidget);
      expect(
        find.descendant(
          of: toggle,
          matching: find.byType(CircularProgressIndicator),
        ),
        findsOneWidget,
      );
      expect(find.text('正在准备播放…'), findsNothing);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('${platform.name} 音乐库进入最近播放保留一个可操作的迷你播放器', (tester) async {
      final fixture = await _show(tester, platform: platform);
      expect(
        find.byKey(const ValueKey('ik-mobile-mini-player')),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const ValueKey('ik-mobile-nav-2')));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('ik-mobile-mini-player')),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const ValueKey('ik-mobile-recent-entry')));
      await tester.pumpAndSettle();
      expect(find.byType(IkRecentPage), findsOneWidget);
      expect(
        find.byKey(const ValueKey('ik-mobile-mini-player')),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('ik-mobile-navigation')), findsNothing);
      await tester.tap(find.byKey(const ValueKey('ik-mobile-mini-toggle')));
      await tester.pumpAndSettle();
      expect(fixture.player.isPlaying, isFalse);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    });

    for (final scene in [
      (name: '普通屏', size: const Size(393, 852), scale: 1.0, inset: 24.0),
      (name: '短屏大字', size: const Size(320, 568), scale: 1.8, inset: 0.0),
    ]) {
      testWidgets('${platform.name} ${scene.name} 真实歌单路由末行可滚到迷你播放器上方', (
        tester,
      ) async {
        final fixture = await _show(
          tester,
          platform: platform,
          size: scene.size,
          scale: scene.scale,
          inset: scene.inset,
        );
        final name = scene.scale > 1 ? '夜晚回家路上的轻音乐与舒缓钢琴曲精选' : '验收歌单';
        fixture.router.go('/playlist/local/gate?name=$name');
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('ik-mobile-mini-player')),
          findsOneWidget,
        );
        final lastSong = find.text('歌曲 29');
        expect(find.text(name), findsOneWidget);
        await tester.scrollUntilVisible(
          lastSong,
          300,
          scrollable: find.byType(Scrollable).last,
          maxScrolls: 30,
        );
        await tester.pumpAndSettle();
        expect(lastSong, findsOneWidget);
        expect(
          tester.getRect(lastSong).bottom,
          lessThanOrEqualTo(
            tester
                .getRect(find.byKey(const ValueKey('ik-mobile-mini-player')))
                .top,
          ),
        );
        await tester.tap(lastSong);
        await tester.pump(const Duration(milliseconds: 70));
        await tester.tap(lastSong);
        await tester.pumpAndSettle();
        expect(fixture.player.selections, [29]);
        await tester.tap(find.byKey(const ValueKey('ik-mobile-mini-queue')));
        await tester.pumpAndSettle();
        final sheet = find.byKey(const ValueKey('ik-mobile-queue-sheet'));
        Finder inQueue(String text) =>
            find.descendant(of: sheet, matching: find.text(text));
        final source = '来自 $name';
        expect(inQueue(source), findsOneWidget);
        expect(find.byTooltip(source), findsOneWidget);
        expect(inQueue('30 首'), findsOneWidget);
        final heading = tester.getRect(inQueue('接下来播放'));
        expect(
          tester.getCenter(inQueue('30 首')).dy,
          inInclusiveRange(heading.top, heading.bottom),
        );
        final sourceRect = tester.getRect(inQueue(source));
        if (scene.scale == 1) {
          expect(
            sourceRect.center.dy,
            inInclusiveRange(heading.top, heading.bottom),
          );
        } else {
          expect(sourceRect.width, greaterThan(180));
        }
        await fixture.player.playPlaylist(_songs);
        await tester.pumpAndSettle();
        expect(inQueue(source), findsNothing);
        await fixture.player.playPlaylist(_songs.sublist(0, 2));
        await tester.pumpAndSettle();
        expect(inQueue('2 首'), findsOneWidget);
        expect(inQueue('30 首'), findsNothing);
        await tester.tap(find.byKey(const ValueKey('ik-mobile-queue-close')));
        await tester.pumpAndSettle();
        expect(sheet, findsNothing);
        fixture.router.go('/queue');
        await tester.pumpAndSettle();
        expect(find.text('播放队列'), findsOneWidget);
        expect(find.text(source), findsNothing);
        await fixture.player.playPlaylist(PlaylistQueue(_songs, name));
        await tester.pumpAndSettle();
        expect(find.text(source), findsOneWidget);
        expect(find.byTooltip(source), findsOneWidget);
        await fixture.player.playPlaylist(_songs);
        await tester.pumpAndSettle();
        expect(find.text(source), findsNothing);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
      });
    }

    for (final route in [
      (path: '/history', lastRow: '歌曲 29', rowKey: null),
      (path: '/playlist/local/gate?name=验收歌单', lastRow: '歌曲 29', rowKey: null),
      (path: '/album/netease/gate?name=验收专辑', lastRow: '歌曲 29', rowKey: null),
      (path: '/artist/netease/gate?name=验收歌手', lastRow: '歌曲 29', rowKey: null),
      (path: '/toplist/netease/gate?name=验收榜单', lastRow: '歌曲 29', rowKey: null),
      (path: '/downloads', lastRow: null, rowKey: 'ik-download-row-task-0'),
    ]) {
      testWidgets('${platform.name} ${route.path} 路由迷你播放器单独出现且列表末行可达', (
        tester,
      ) async {
        final fixture = await _show(tester, platform: platform);
        fixture.router.go(route.path);
        await tester.pumpAndSettle();
        final mini = find.byKey(const ValueKey('ik-mobile-mini-player'));
        expect(mini, findsOneWidget);
        final lastRow = route.rowKey == null
            ? find.text(route.lastRow!)
            : find.byKey(ValueKey(route.rowKey!));
        await tester.scrollUntilVisible(
          lastRow,
          300,
          scrollable: find.byType(Scrollable).last,
          maxScrolls: 40,
        );
        await tester.pumpAndSettle();
        expect(
          tester.getRect(lastRow).bottom,
          lessThanOrEqualTo(tester.getRect(mini).top),
        );
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
      });
    }

    testWidgets('${platform.name} 播放器和设置路由不重复显示迷你播放器', (tester) async {
      final fixture = await _show(tester, platform: platform);
      fixture.router.go('/player');
      await tester.pumpAndSettle();
      expect(find.text('完整播放页'), findsOneWidget);
      expect(find.byKey(const ValueKey('ik-mobile-mini-player')), findsNothing);
      fixture.router.go('/settings/audio');
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('ik-mobile-mini-player')), findsNothing);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    });
  }

  test('只给移动列表路由显示迷你播放器', () {
    for (final route in [
      '/history',
      '/local-music',
      '/likes',
      '/playlist/local/1',
      '/album/netease/1',
      '/artist/netease/1',
      '/toplist/netease/1',
      '/downloads',
      '/toplists',
      '/new-songs',
      '/offline-cache',
      '/listening-stats',
      '/smart-playlists',
      '/queue',
    ]) {
      expect(ikMobileListRouteShowsMiniPlayer(route), isTrue, reason: route);
    }
    for (final route in [
      '/',
      '/player',
      '/settings/audio',
      '/login/qq',
      '/import-playlist',
      '/smart-playlists/editor',
    ]) {
      expect(ikMobileListRouteShowsMiniPlayer(route), isFalse, reason: route);
    }
  });
}

Future<_Fixture> _show(
  WidgetTester tester, {
  required AppPlatform platform,
  SourcePlaybackView sourcePlayback = const SourcePlaybackView(),
  bool settle = true,
  Size size = const Size(393, 852),
  double scale = 1,
  double inset = 24,
}) async {
  // ignore: invalid_use_of_visible_for_testing_member
  PlatformUtils.setDebugOverride(platform);
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final fixture = _Fixture();
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        playerProvider.overrideWith((ref) => fixture.player),
        sourcePlaybackViewProvider.overrideWith((ref) => sourcePlayback),
        historyProvider.overrideWith((ref) => _History()),
        likesProvider.overrideWith((ref) => _Likes()),
        downloadProvider.overrideWith((ref) => _Downloads()),
        myPlaylistsProvider.overrideWith(
          (ref) => MyPlaylistsNotifier(repository: _Playlists()),
        ),
        albumDetailProvider.overrideWith(
          (ref, key) async => AlbumDetailData(songs: _songs),
        ),
        artistPageProvider.overrideWith(
          (ref, key) async => ArtistPageData(topSongs: _songs),
        ),
        toplistSongsProvider.overrideWith(
          (ref, key) async => [
            for (var index = 0; index < _songs.length; index++)
              RankedSong(song: _songs[index], rank: index + 1),
          ],
        ),
        toplistsProvider.overrideWith(
          (ref) => ToplistsNotifier(supportedTypes: const []),
        ),
      ],
      child: IkMobileScope.configured(
        compactDetails: true,
        refinedPages: true,
        onRecent: () {},
        child: IkSongTableScope(
          child: MaterialApp.router(
            theme: ThemeData(
              platform: platform == AppPlatform.ios
                  ? TargetPlatform.iOS
                  : TargetPlatform.android,
            ),
            locale: const Locale('zh'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: const [Locale('zh')],
            routerConfig: fixture.router,
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context).copyWith(
                padding: EdgeInsets.only(top: 24, bottom: inset),
                viewPadding: EdgeInsets.only(top: 24, bottom: inset),
                textScaler: TextScaler.linear(scale),
                disableAnimations: true,
              ),
              child: child!,
            ),
          ),
        ),
      ),
    ),
  );
  if (settle) {
    await tester.pumpAndSettle();
  } else {
    await tester.pump();
  }
  addTearDown(fixture.dispose);
  return fixture;
}

final _songs = List.generate(
  30,
  (index) => Song(
    id: 'list-$index',
    platform: PlatformType.local,
    name: '歌曲 $index',
    artists: const [],
  ),
);

class _Fixture {
  final index = ValueNotifier(0);
  final player = _Player();
  late final GoRouter router = createIkRefinedWorkspaceRouter(
    navigatorKey: GlobalKey<NavigatorState>(),
    player: (_) => const Scaffold(body: Center(child: Text('完整播放页'))),
    settings: (_, section) => Scaffold(body: Text('设置 $section')),
    downloads: (_) => Scaffold(
      appBar: AppBar(),
      body: IkDownloadsWorkspace(
        tasks: _downloadTasks,
        onDirectory: () {},
        onPause: (_) async {},
        onResume: (_) async {},
        onResolve: (_) async {},
        onCancel: (_) async {},
        onPlay: (_) async {},
        onOpenFolder: (_) async {},
        canResolve: (_) => true,
        actionLabel: (_) => '重试',
      ),
    ),
    workspace: (_, child, path) => ValueListenableBuilder<int>(
      valueListenable: index,
      builder: (context, selected, _) {
        final mini = IkMobileMiniPlayer(onOpen: () => router.go('/player'));
        final routeMini =
            ikMobileListRouteShowsMiniPlayer(path) && player.currentSong != null
            ? mini
            : null;
        return IkMobileShell(
          index: selected,
          onSelect: (value) => index.value = value,
          onBack: () => index.value = 2,
          onSettings: () => index.value = 4,
          onAccount: () {},
          onRecent: () => index.value = 3,
          secondaryMiniPlayer: selected == 3 ? mini : null,
          pages: [
            const Center(child: Text('发现')),
            const TextField(),
            ListView.builder(
              itemCount: _songs.length,
              itemBuilder: (_, item) => ListTile(title: Text('音乐库 $item')),
            ),
            IkRecentPage(
              alignToDesign: true,
              contextActions: true,
              onNavigate: (path) => router.push(path),
              onMore: (_) {},
            ),
            const Center(child: Text('设置')),
          ],
          miniPlayer: mini,
          routeMiniPlayer: routeMini,
          routeBody: child,
          showRouteBody: path != '/',
        );
      },
    ),
  );

  void dispose() {
    router.dispose();
    index.dispose();
  }
}

final _downloadTasks = [
  for (var index = 0; index < _songs.length; index++)
    DownloadTask(
      id: 'task-$index',
      song: _songs[index],
      quality: AudioLevel.low,
      status: DownloadStatus.paused,
      createdAt: DateTime(2026, 12, 14),
    ),
];

class _Player extends StateNotifier<PlayerState> implements PlayerNotifier {
  _Player()
    : super(
        PlayerState(
          currentSong: _songs.first,
          playlist: _songs,
          isPlaying: true,
          position: const Duration(seconds: 93),
          duration: const Duration(seconds: 371),
        ),
      );
  final selections = <int>[];
  bool get isPlaying => state.isPlaying;
  Song? get currentSong => state.currentSong;

  @override
  Future<void> playPlaylist(List<Song> songs, {int startIndex = 0}) async {
    selections.add(startIndex);
    state = state.copyWith(
      playlist: songs,
      currentIndex: startIndex,
      currentSong: songs[startIndex],
    );
  }

  @override
  Future<void> togglePlay() async {
    state = state.copyWith(isPlaying: !state.isPlaying);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _History extends StateNotifier<HistoryState> implements HistoryNotifier {
  _History()
    : super(
        HistoryState(
          entries: [
            for (final song in _songs)
              HistoryEntry(song: song, listenedAt: DateTime(2026, 12, 14)),
          ],
        ),
      );

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Likes extends StateNotifier<LikesState> implements LikesNotifier {
  _Likes() : super(const LikesState());

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Downloads extends StateNotifier<DownloadState>
    implements DownloadNotifier {
  _Downloads() : super(DownloadState(tasks: _downloadTasks));

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Playlists extends MyPlaylistsRepository {
  @override
  Future<List<Playlist>> getPlaylists() async => [];

  @override
  Future<List<Song>> getSongs(String playlistId) async => _songs;
}
