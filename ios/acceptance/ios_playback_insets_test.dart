import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart' hide RepeatMode;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mconnect/core/platform/platform_utils.dart';
import 'package:mconnect/features/audio_effects/presentation/providers/audio_effects_provider.dart';
import 'package:mconnect/features/library/presentation/providers/likes_provider.dart';
import 'package:mconnect/features/local_music/data/local_track_store.dart';
import 'package:mconnect/features/local_music/presentation/providers/local_music_provider.dart';
import 'package:mconnect/features/player/presentation/providers/lyrics_offset_provider.dart';
import 'package:mconnect/features/player/presentation/providers/lyrics_provider.dart';
import 'package:mconnect/features/player/presentation/providers/player_provider.dart';
import 'package:mconnect/l10n/ik_mobile_playback_strings.dart';
import 'package:mconnect/l10n/ik_lyrics_style_strings.dart';
import 'package:mconnect/l10n/ik_impulse_strings.dart';
import 'package:mconnect/l10n/video_strings.dart';
import 'package:mconnect/models/platform_type.dart';
import 'package:mconnect/models/song.dart';
import 'package:mconnect/video_app/data/song_comments.dart';
import 'package:mconnect/video_app/ik/ik_artwork_backdrop.dart';
import 'package:mconnect/video_app/ik/ik_song_comments.dart';
import 'package:mconnect/video_app/ik/ik_audio_runtime.dart';
import 'package:mconnect/video_app/ik/ik_spatial_runtime.dart';
import 'package:mconnect/video_app/ik/mobile/ik_mobile_playback.dart';
import 'package:mconnect/video_app/ik/mobile/ik_mobile_scope.dart';
import 'package:mconnect/video_app/multi_source/multi_source_player.dart';
import 'package:mconnect/video_app/ui/video_shell.dart';

// 正式布局门：真实播放页和底部面板，只替换播放/歌词数据边界。
// 运行时沿用 ios/lukmusic-defines.json，并传 IK_ANDROID_PAGE_PREVIEW=true，
// 以同一份组件验证 iOS 调整和 Android 原有几何。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  tearDown(() {
    // ignore: invalid_use_of_visible_for_testing_member
    PlatformUtils.setDebugOverride(null);
  });

  test('QQ 热门评论读取全部评论数并保留未知总数的分页行为', () async {
    for (final total in [123, 0, null]) {
      final dio = _qqCommentsDio(total: total);
      addTearDown(() => dio.close(force: true));
      final service = SongCommentsService(
        dio: dio,
        qqSongId: (_, _) async => 1,
      );
      const song = Song(
        id: 'qq-comment-gate',
        platform: PlatformType.qq,
        name: '评论验收歌曲',
        artists: [],
      );
      final hot = await service.fetch(song, sort: SongCommentSort.hot);
      expect(hot.total, total == 0 ? null : total);
      expect(hot.items.single.id, 'hot-1');
      expect(hot.hasMore, isFalse);
      final latest = await service.fetch(song, sort: SongCommentSort.latest);
      expect(latest.total, total == 0 ? null : total);
      expect(latest.items.single.id, 'latest-1');
      expect(latest.hasMore, isTrue);
    }
  });

  testWidgets('QQ 评论面板在默认热门页显示全部评论数量', (tester) async {
    final dio = _qqCommentsDio(total: 123);
    addTearDown(() => dio.close(force: true));
    final service = SongCommentsService(dio: dio, qqSongId: (_, _) async => 1);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [songCommentsServiceProvider.overrideWithValue(service)],
        child: MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () => showIkSongComments(
                  context,
                  const Song(
                    id: 'qq-comment-gate',
                    platform: PlatformType.qq,
                    name: '评论验收歌曲',
                    artists: [],
                  ),
                  mobile: true,
                ),
                child: const Text('打开评论验收'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('打开评论验收'));
    await tester.pumpAndSettle();
    expect(find.text('QQ音乐 · 123 条'), findsOneWidget);
    expect(find.text('热门验收评论'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('ik-song-comments-latest')));
    await tester.pumpAndSettle();
    expect(find.text('QQ音乐 · 123 条'), findsOneWidget);
    expect(find.text('最新验收评论'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  for (final platform in [AppPlatform.ios, AppPlatform.android]) {
    testWidgets('${platform.name} 完整播放页准备音源时显示转圈且隐藏准备文案', (tester) async {
      await _showPlayer(
        tester,
        platform: platform,
        sourcePlayback: const SourcePlaybackView(automatic: true, busy: true),
        settle: false,
      );
      final toggle = find.byKey(const ValueKey('ik-mobile-player-toggle'));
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

    for (final inset in [34.0, 0.0]) {
      for (final scene in [
        (name: '普通屏', size: const Size(393, 852), scale: 1.0, extra: 8.0),
        (name: '短屏', size: const Size(320, 568), scale: 1.0, extra: 0.0),
        (name: '大字', size: const Size(393, 852), scale: 1.8, extra: 8.0),
        (name: '横向短屏大字', size: const Size(852, 393), scale: 1.8, extra: 0.0),
      ]) {
        testWidgets('${platform.name} ${scene.name} inset=$inset 播放末排与更多贴底且可点击', (
          tester,
        ) async {
          final actions = <String>[];
          await _showPlayer(
            tester,
            platform: platform,
            size: scene.size,
            inset: inset,
            textScale: scene.scale,
            actions: actions,
          );
          final controls = find.byKey(
            const ValueKey('ik-mobile-player-shortcuts'),
          );
          final close = find.byKey(const ValueKey('ik-mobile-player-close'));
          final playerGap = scene.size.height - tester.getRect(controls).bottom;
          final closeTop = tester.getRect(close).top;
          final safeBottom = platform == AppPlatform.ios && inset > 16
              ? 16.0
              : inset;
          await _tap(
            tester,
            find.byKey(const ValueKey('ik-mobile-player-more')),
          );
          final sheet = find.byKey(
            const ValueKey('ik-mobile-player-more-sheet'),
          );
          final scroll = find.byKey(
            const ValueKey('ik-mobile-player-more-scroll'),
          );
          final lastAction = find.widgetWithText(
            ListTile,
            IkMobilePlaybackStrings.songActions,
          );
          await tester.drag(scroll, const Offset(0, -1200));
          await tester.pumpAndSettle();
          final moreGap = scene.size.height - tester.getRect(lastAction).bottom;
          debugPrint(
            '${platform.name} ${scene.name} inset=$inset '
            'playerBottomGap=$playerGap moreBottomGap=$moreGap closeTop=$closeTop',
          );
          expect(tester.getRect(sheet).bottom, scene.size.height);
          expect(playerGap, closeTo(safeBottom + 16 + scene.extra, .01));
          expect(closeTop, closeTo(59 + scene.extra, .01));
          expect(moreGap, closeTo(safeBottom + 8, .01));
          expect(tester.getRect(lastAction).height, greaterThanOrEqualTo(48));
          if (scene.name == '普通屏') {
            expect(
              tester.getSize(sheet).height,
              lessThan(scene.size.height * .86),
            );
          }
          if (scene.name == '横向短屏大字') {
            final state = tester.state<ScrollableState>(
              find.descendant(of: scroll, matching: find.byType(Scrollable)),
            );
            expect(state.position.maxScrollExtent, greaterThan(0));
            expect(state.position.extentAfter, closeTo(0, .01));
          }
          await _tap(tester, lastAction);
          expect(actions, ['song']);
          expect(sheet, findsNothing);
          await _tap(tester, close);
          expect(actions, ['song', 'close']);
          expect(tester.takeException(), isNull);
          await tester.pumpWidget(const SizedBox());
        });
      }

      testWidgets('${platform.name} inset=$inset 队列与播放详情保留顶部并可滚到底', (
        tester,
      ) async {
        final player = await _showPlayer(
          tester,
          platform: platform,
          inset: inset,
          textScale: 1.8,
        );
        final safeBottom = platform == AppPlatform.ios && inset > 16
            ? 16.0
            : inset;
        await _tap(
          tester,
          find.byKey(const ValueKey('ik-mobile-player-queue')),
        );
        final queueSheet = find.byKey(const ValueKey('ik-mobile-queue-sheet'));
        expect(find.text(VideoStrings.queueCount(30)), findsNothing);
        final count = find.descendant(
          of: queueSheet,
          matching: find.text('30 首'),
        );
        expect(count, findsOneWidget);
        final heading = tester.getRect(find.text('接下来播放'));
        expect(
          tester.getCenter(count).dy,
          inInclusiveRange(heading.top, heading.bottom),
        );
        final queueScroll = find.byKey(
          const ValueKey('ik-mobile-queue-scroll'),
        );
        expect(tester.getRect(queueSheet).top, closeTo(852 * .14, .01));
        expect(
          tester.getRect(queueScroll).bottom,
          closeTo(852 - safeBottom, .01),
        );
        await tester.drag(queueScroll, const Offset(0, -5000));
        await tester.pumpAndSettle();
        final lastRow = find.byKey(const ValueKey('ik-mobile-queue-row-29'));
        expect(
          tester.getRect(lastRow).bottom,
          lessThanOrEqualTo(852 - safeBottom),
        );
        await _tap(
          tester,
          find.descendant(
            of: lastRow,
            matching: find.byTooltip(VideoStrings.play),
          ),
        );
        expect(player.queueSelections, [29]);
        await _tap(tester, find.byKey(const ValueKey('ik-mobile-queue-close')));
        await _tap(tester, find.byKey(const ValueKey('ik-mobile-player-more')));
        await _tap(
          tester,
          find.widgetWithText(ListTile, IkMobilePlaybackStrings.sourceDetails),
        );
        final details = find.byKey(
          const ValueKey('ik-mobile-playback-details'),
        );
        final detailsScroll = find.byKey(
          const ValueKey('ik-mobile-playback-details-scroll'),
        );
        expect(tester.getRect(details).top, closeTo(852 * .14, .01));
        expect(
          tester.getRect(detailsScroll).bottom,
          closeTo(852 - safeBottom, .01),
        );
        final lastAttempt = find.byKey(const ValueKey('ik-mobile-attempt-29'));
        await tester.scrollUntilVisible(
          lastAttempt,
          300,
          scrollable: find.descendant(
            of: detailsScroll,
            matching: find.byType(Scrollable),
          ),
          maxScrolls: 30,
        );
        await tester.drag(detailsScroll, const Offset(0, -300));
        await tester.pumpAndSettle();
        expect(lastAttempt, findsOneWidget);
        expect(
          tester.getRect(lastAttempt).bottom,
          closeTo(852 - safeBottom - 28, .01),
        );
        await _tap(
          tester,
          find.byKey(const ValueKey('ik-mobile-playback-details-close')),
        );
        expect(details, findsNothing);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
      });
    }
  }

  for (final platform in [AppPlatform.ios, AppPlatform.android]) {
    testWidgets('${platform.name} 本地曲库恢复后唱片和配色共用同一张封面', (tester) async {
      final library = _Library();
      final player = await _showPlayer(
        tester,
        platform: platform,
        library: library,
      );
      final backdrop = find.byType(IkArtworkBackdrop);
      expect(tester.widget<IkArtworkBackdrop>(backdrop).cover, isNull);
      final file = File('assets/icon/app_icon.png').absolute;
      library.setCover(file.path);
      await tester.pump();
      final cover = tester.widget<IkArtworkBackdrop>(backdrop).cover;
      expect(cover, FileImage(file));
      final label = find.descendant(
        of: find.byKey(const ValueKey('ik-mobile-vinyl-record')),
        matching: find.byType(Image),
      );
      expect(label, findsOneWidget);
      expect(
        tester
            .widget<VideoCover>(
              find.ancestor(of: label, matching: find.byType(VideoCover)),
            )
            .image,
        cover,
      );
      player.nextTrack();
      await tester.pump();
      expect(tester.widget<IkArtworkBackdrop>(backdrop).cover, isNull);
      expect(label, findsNothing);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('${platform.name} 黑胶页评论按钮和详情歌词调色板可用', (tester) async {
      await _showPlayer(tester, platform: platform);
      expect(
        find.byKey(const ValueKey('ik-mobile-vinyl-record')),
        findsOneWidget,
      );
      final comment = find.descendant(
        of: find.byKey(const ValueKey('ik-mobile-player-comments')),
        matching: find.byType(IkSongCommentIcon),
      );
      final heart = find.descendant(
        of: find.byKey(const ValueKey('ik-mobile-player-like')),
        matching: find.byIcon(Icons.favorite_border),
      );
      expect(tester.getSize(comment), tester.getSize(heart));
      expect(
        comment,
        paints..path(
          color: IconTheme.of(tester.element(heart)).color,
          strokeWidth: 2,
        ),
      );
      await _tap(
        tester,
        find.byKey(const ValueKey('ik-mobile-player-artwork-lyrics')),
      );
      await _tap(
        tester,
        find.byKey(const ValueKey('ik-mobile-lyrics-style-toggle')),
      );
      final colors = find.text(IkLyricsStyleStrings.colors);
      expect(find.text(IkLyricsStyleStrings.currentLine), findsNothing);
      await _tap(tester, colors);
      expect(find.text(IkLyricsStyleStrings.currentLine), findsOneWidget);
      expect(find.text(IkLyricsStyleStrings.otherLines), findsOneWidget);
      final customButtons = find.descendant(
        of: find.byKey(const ValueKey('ik-lyrics-style-colors')),
        matching: find.byTooltip(IkLyricsStyleStrings.customColor),
      );
      expect(customButtons, findsNWidgets(3));
      for (final index in [1, 2]) {
        expect(
          tester.getCenter(customButtons.at(index)).dx,
          tester.getCenter(customButtons.first).dx,
        );
      }
      await _tap(tester, colors);
      expect(find.text(IkLyricsStyleStrings.currentLine), findsNothing);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('${platform.name} 播放页更多菜单仅有一个对应的歌词设置入口', (tester) async {
      final actions = <String>[];
      await _showPlayer(tester, platform: platform, actions: actions);
      await _tap(tester, find.byKey(const ValueKey('ik-mobile-player-more')));
      final title = platform == AppPlatform.ios ? '桌面歌词' : '悬浮歌词';
      final lyrics = find.widgetWithText(ListTile, title);
      expect(lyrics, findsOneWidget);
      expect(find.textContaining('画中画'), findsNothing);
      expect(find.textContaining('锁屏歌词'), findsNothing);
      await _tap(tester, lyrics);
      expect(actions, ['lyrics']);
      expect(
        find.byKey(const ValueKey('ik-mobile-player-more-sheet')),
        findsNothing,
      );
      await tester.pumpWidget(const SizedBox());
    });
  }

  testWidgets('iOS 快捷音效面板末尾设置入口可见可点，沿用 16px 手势间距', (tester) async {
    final audio = IkAudioCoordinator(
      setFade: (_, _) {},
      applyEqualizer: (_) async => throw UnsupportedError('equalizer'),
    );
    final spatial = IkSpatialCoordinator(
      capability: () => null,
      initial: const SpatialSettings(),
      save: (_) async {},
      pollAutomatically: false,
    );
    await audio.apply(const AudioEffectsSettings());
    await spatial.initialize();
    final actions = <String>[];
    await _showPlayer(
      tester,
      platform: AppPlatform.ios,
      textScale: 1.8,
      actions: actions,
      audio: audio,
      spatial: spatial,
    );
    await _tap(tester, find.byKey(const ValueKey('ik-mobile-player-effects')));
    final sheet = find.byKey(const ValueKey('ik-mobile-effects-sheet'));
    final scroll = find.descendant(
      of: sheet,
      matching: find.byType(SingleChildScrollView),
    );
    await tester.drag(scroll, const Offset(0, -3000));
    await tester.pumpAndSettle();
    final last = find.widgetWithText(ListTile, '系统音效面板说明');
    expect(tester.getRect(sheet).bottom, 852);
    expect(tester.getRect(last).bottom, closeTo(852 - 16 - 8, .01));
    expect(tester.widget<ListTile>(last).enabled, isTrue);
    final settings = find.widgetWithText(
      ListTile,
      IkImpulseStrings.audioSettings,
    );
    expect(tester.widget<ListTile>(settings).enabled, isTrue);
    await _tap(tester, settings);
    expect(actions, ['audio']);
    expect(sheet, findsNothing);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });
}

Future<_Player> _showPlayer(
  WidgetTester tester, {
  required AppPlatform platform,
  SourcePlaybackView? sourcePlayback,
  bool settle = true,
  Size size = const Size(393, 852),
  double inset = 34,
  double textScale = 1,
  List<String>? actions,
  IkAudioCoordinator? audio,
  IkSpatialCoordinator? spatial,
  _Library? library,
}) async {
  // ignore: invalid_use_of_visible_for_testing_member
  PlatformUtils.setDebugOverride(platform);
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final player = _Player();
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        playerProvider.overrideWith((ref) => player),
        localMusicProvider.overrideWith((ref) => library ?? _Library()),
        likesProvider.overrideWith((ref) => _Likes()),
        lyricsProvider.overrideWith((ref) async => null),
        lyricsOffsetProvider.overrideWith((ref) => LyricsOffsetNotifier()),
        ikMobileGramophoneProvider.overrideWithValue(true),
        ikMobileVinylPlayerProvider.overrideWithValue(true),
        if (audio != null) ...[
          audioEffectsSettingsStoreProvider.overrideWithValue(
            MemoryAudioEffectsSettingsStore(),
          ),
          ikAudioRuntimeProvider.overrideWith((ref) => audio),
        ],
        if (spatial != null)
          ikSpatialRuntimeProvider.overrideWith((ref) => spatial),
        sourcePlaybackViewProvider.overrideWith(
          (ref) =>
              sourcePlayback ??
              SourcePlaybackView(
                details: List.generate(
                  30,
                  (index) => '播放尝试记录 $index',
                ).join('\n'),
              ),
        ),
      ],
      child: IkMobileScope.configured(
        onRecent: () {},
        compactDetails: true,
        refinedPages: true,
        child: MaterialApp(
          theme: ThemeData(
            platform: platform == AppPlatform.ios
                ? TargetPlatform.iOS
                : TargetPlatform.android,
          ),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              padding: EdgeInsets.only(top: 59, bottom: inset),
              viewPadding: EdgeInsets.only(top: 59, bottom: inset),
              textScaler: TextScaler.linear(textScale),
              disableAnimations: true,
            ),
            child: child!,
          ),
          home: IkMobilePlayerPage(
            onAudio: () => actions?.add('audio'),
            onBack: () => actions?.add('close'),
            onLyricsSettings: () => actions?.add('lyrics'),
            onSongMore: (_) => actions?.add('song'),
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
  expect(tester.takeException(), isNull);
  return player;
}

Future<void> _tap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

Dio _qqCommentsDio({required int? total}) => Dio()
  ..interceptors.add(
    InterceptorsWrapper(
      onRequest: (options, handler) => handler.resolve(
        Response<Object?>(
          requestOptions: options,
          statusCode: 200,
          data: {
            'code': 0,
            'hot_comment': {
              'commenttotal': 1,
              'commentlist': [
                {'commentid': 'hot-1', 'rootcommentcontent': '热门验收评论'},
              ],
            },
            'comment': {
              'commenttotal': total,
              'commentlist': [
                {'commentid': 'latest-1', 'rootcommentcontent': '最新验收评论'},
              ],
            },
            'morecomment': 1,
          },
        ),
      ),
    ),
  );

class _Player extends StateNotifier<PlayerState> implements PlayerNotifier {
  _Player() : super(PlayerState(currentSong: _songs.first, playlist: _songs));

  static final _songs = List.generate(
    30,
    (index) => Song(
      id: '/gate/$index.mp3',
      platform: PlatformType.local,
      name: '验收歌曲 $index',
      artists: const [],
    ),
  );
  final queueSelections = <int>[];

  void nextTrack() =>
      state = PlayerState(currentSong: _songs[1], playlist: _songs);

  @override
  Future<void> playPlaylist(List<Song> songs, {int startIndex = 0}) async {
    queueSelections.add(startIndex);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Library extends StateNotifier<LocalMusicState>
    implements LocalMusicNotifier {
  _Library() : super(const LocalMusicState());

  void setCover(String path) {
    state = LocalMusicState(
      tracks: [
        LocalTrackEntry(
          path: _Player._songs.first.id,
          mtime: 1,
          size: 1,
          coverPath: path,
        ),
      ],
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Likes extends StateNotifier<LikesState> implements LikesNotifier {
  _Likes() : super(const LikesState());

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
