import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mconnect/core/platform/platform_utils.dart';
import 'package:mconnect/features/floating_lyrics/data/floating_lyrics_models.dart';
import 'package:mconnect/features/floating_lyrics/presentation/providers/floating_lyrics_provider.dart';
import 'package:mconnect/features/library/presentation/providers/likes_provider.dart';
import 'package:mconnect/features/player/data/ik_playback_clock_backend.dart';
import 'package:mconnect/features/player/presentation/providers/lyrics_offset_provider.dart';
import 'package:mconnect/features/player/presentation/providers/lyrics_provider.dart';
import 'package:mconnect/features/player/presentation/providers/player_provider.dart';
import 'package:mconnect/lyrics/models/lyrics_line.dart';
import 'package:mconnect/models/platform_type.dart';
import 'package:mconnect/models/playlist.dart';
import 'package:mconnect/models/song.dart';
import 'package:mconnect/video_app/ik/ik_impulse_runtime.dart';
import 'package:mconnect/video_app/ik/ik_playback_bar.dart';
import 'package:mconnect/video_app/ik/ik_playback_clock.dart';
import 'package:mconnect/video_app/ik/ik_playback_progress.dart';
import 'package:mconnect/video_app/ik/ik_queue_sheet.dart';
import 'package:mconnect/video_app/ik/ik_song_comments.dart';
import 'package:mconnect/video_app/ik/ik_timed_lyric_text.dart';
import 'package:mconnect/video_app/ik/ik_workspace.dart';
import 'package:mconnect/video_app/ik/ik_workspace_theme.dart';
import 'package:mconnect/video_app/ik/mobile/ik_mobile_playback.dart';
import 'package:mconnect/video_app/ik/mobile/ik_mobile_scope.dart';
import 'package:mconnect/video_app/multi_source/multi_source_player.dart';
import 'package:mconnect/video_app/windows/windows_player_page.dart';

const _duration = Duration(seconds: 60);
final _song = Song(
  id: 'gate-a',
  platform: PlatformType.local,
  name: '合成 A',
  artists: const [],
);
const _key = 'local:gate-a';
final _lyrics = LyricsDocument.parse(
  '[10000,100]<0,100,0>A\n[10100,250]<0,250,0>B\n'
  '[10350,350]<0,350,0>C\n[10700,500]<0,500,0>D',
  LyricsFormat.krc,
);
Duration _ms(int value) => Duration(milliseconds: value);

void main() {
  for (final platform in [AppPlatform.ios, AppPlatform.android]) {
    testWidgets('${platform.name} 黑胶、整页逐字歌词、歌曲进度共享同一媒体位置', (tester) async {
      // ignore: invalid_use_of_visible_for_testing_member
      PlatformUtils.setDebugOverride(platform);
      addTearDown(() {
        // ignore: invalid_use_of_visible_for_testing_member
        PlatformUtils.setDebugOverride(null);
      });
      tester.view.physicalSize = const Size(393, 852);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final clock = _Clock()..publish(10000);
      final player = _Player();
      final offset = LyricsOffsetNotifier();
      final impulse = _Impulse();
      final container = ProviderContainer(
        overrides: [
          playerProvider.overrideWith((ref) => player),
          likesProvider.overrideWith((ref) => _Likes()),
          lyricsProvider.overrideWith((ref) async => _lyrics),
          lyricsOffsetProvider.overrideWith((ref) => offset),
          ikImpulseRuntimeProvider.overrideWith((ref) => impulse),
          ikMobileVinylPlayerProvider.overrideWithValue(true),
          if (platform == AppPlatform.ios)
            ikMobilePlaybackClockProvider.overrideWithValue(clock)
          else
            ikAndroidLyricClockProvider.overrideWithValue(clock),
          sourcePlaybackViewProvider.overrideWith(
            (ref) => const SourcePlaybackView(),
          ),
        ],
      );
      addTearDown(container.dispose);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: IkMobileScope.configured(
            onRecent: () {},
            compactDetails: true,
            refinedPages: true,
            child: MaterialApp(home: IkMobilePlayerPage(onAudio: () {})),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(_ms(300));
      final slider = find.byKey(const ValueKey('ik-mobile-player-seek'));
      clock.publish(10200);
      await tester.pump();
      await tester.pump();
      expect(tester.widget<Slider>(slider).value, 10200);
      expect(
        find.byKey(const ValueKey('ik-mobile-vinyl-line-1')),
        findsOneWidget,
      );
      await tester.tap(
        find.byKey(const ValueKey('ik-mobile-player-show-lyrics')),
      );
      await tester.pump();
      await tester.pump(_ms(300));
      String active() => tester
          .widgetList<IkTimedLyricText>(find.byType(IkTimedLyricText))
          .singleWhere((line) => line.active == true)
          .line
          .text;
      for (var position = 10000; position <= 11000; position += 50) {
        clock.publish(position);
        await tester.pump();
        await tester.pump();
        final index = _lyrics.lines.lastIndexWhere(
          (line) => line.timestamp <= _ms(position),
        );
        expect(active(), _lyrics.lines[index].text, reason: '$position ms');
        expect(tester.widget<Slider>(slider).value, position);
        if (position == 10600) {
          // 固定媒体位置，让行激活动画完成后读取实际绘制的字色。
          await tester.pump(_ms(450));
          final line = find.byWidgetPredicate(
            (w) => w is IkTimedLyricText && w.active == true,
          );
          final text = tester.widget<Text>(
            find.descendant(of: line, matching: find.byType(Text)),
          );
          final span = (text.textSpan! as TextSpan).children!.first as TextSpan;
          final timed = tester.widget<IkTimedLyricText>(line);
          final part = 250 / 350;
          final progress = timed.renderMode != null || timed.wordPreview
              ? part * part * (3 - 2 * part)
              : part;
          expect(span.text, 'C');
          expect(
            span.style!.color,
            Color.lerp(timed.pendingColor, timed.sungColor, progress),
          );
        }
      }
      await offset.setOffset(_ms(500));
      if (ikClearImpulsePreviewEnabled) impulse.delay(150);
      clock.publish(10000);
      await tester.pump();
      await tester.pump();
      expect(active(), 'C');
      expect(tester.widget<Slider>(slider).value, 10000);
      if (ikClearImpulsePreviewEnabled) {
        impulse.delay(350);
        await tester.pump();
        await tester.pump();
        expect(active(), 'B');
        expect(tester.widget<Slider>(slider).value, 10000);
      }
      await tester.pumpWidget(const SizedBox());
      container.dispose();
      await clock.close();
    });
  }

  testWidgets('无歌词时进度仍响应倍速、缓冲、拖动、确认、暂停续播记忆、换歌和不可见', (tester) async {
    final clock = _Clock()..publish(10000, speed: 2);
    final seeks = <Duration>[];
    Future<void> mount(String songKey, {bool visible = true}) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: TickerMode(
              enabled: visible,
              child: IkPlaybackProgress(
                clock: clock,
                songKey: songKey,
                fallback: _ms(9000),
                duration: _duration,
                onSeek: seeks.add,
                builder: (_, slider) => slider,
              ),
            ),
          ),
        ),
      );
      await tester.pump();
    }

    Slider slider() => tester.widget<Slider>(find.byType(Slider));
    await mount(_key);
    expect(clock.events.hasListener, isTrue);
    clock.elapsed += _ms(100);
    await tester.pump(_ms(100));
    expect(slider().value, 10200);
    clock.publish(10400, status: IkPlaybackClockStatus.buffering);
    await tester.pump();
    clock.elapsed += _ms(300);
    await tester.pump(_ms(300));
    expect(slider().value, 10400);
    slider().onChangeStart!(10400);
    slider().onChanged!(2500);
    clock.publish(10400, seek: 1, status: IkPlaybackClockStatus.pendingSeek);
    await tester.pump();
    expect(slider().value, 2500);
    slider().onChangeEnd!(2500);
    await tester.pump();
    expect(slider().value, 2500);
    clock.publish(2510, seek: 1, status: IkPlaybackClockStatus.paused);
    await tester.pump();
    expect(slider().value, 2510);
    expect(seeks, [_ms(2500)]);
    clock.publish(0, key: null, status: IkPlaybackClockStatus.waitingMedia);
    await tester.pump();
    expect(slider().value, 9000);
    await mount('local:gate-b');
    clock.publish(5050, media: 2, key: 'local:gate-b');
    await tester.pump();
    expect(slider().value, 5050);
    clock.publish(19500, key: _key);
    await tester.pump();
    expect(slider().value, 9000);
    await mount('local:gate-b', visible: false);
    expect(clock.events.hasListener, isFalse);
    await tester.pumpWidget(const SizedBox());
    await clock.close();
  });

  testWidgets('Windows 播放页两种布局用媒体子秒位置并保留定位', (tester) async {
    tester.view.physicalSize = const Size(1280, 850);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final clock = _Clock()..publish(10950);
    final seeks = <Duration>[];
    for (final aligned in [false, true]) {
      await tester.pumpWidget(
        MaterialApp(
          home: WindowsPlayerPage(
            song: _song,
            position: _ms(10000),
            duration: _duration,
            isPlaying: false,
            onToggle: () {},
            onPrevious: () {},
            onNext: () {},
            onSeek: seeks.add,
            onQueue: () {},
            onMode: () {},
            alignToDesign: aligned,
            lyricsClock: clock,
            lyricsClockSongKey: _key,
          ),
        ),
      );
      await tester.pump();
      final slider = tester.widget<Slider>(
        find.descendant(
          of: find.byType(IkPlaybackProgress),
          matching: find.byType(Slider),
        ),
      );
      expect(slider.value, 10950);
      slider.onChanged!(250);
    }
    expect(seeks, [_ms(250), _ms(250)]);
    await tester.pumpWidget(const SizedBox());
    await clock.close();
  });

  testWidgets('Windows 常驻控制栏显示当前媒体子秒位置', (tester) async {
    final clock = _Clock()..publish(10950);
    Song? commented;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          playerProvider.overrideWith((ref) => _Player()),
          likesProvider.overrideWith((ref) => _Likes()),
          ikPlaybackClockProvider.overrideWithValue(clock),
          floatingLyricsProvider.overrideWith((ref) => _Floating()),
          lyricsProvider.overrideWith((ref) async => null),
          lyricsOffsetProvider.overrideWith((ref) => LyricsOffsetNotifier()),
          ikImpulseRuntimeProvider.overrideWith((ref) => _Impulse()),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: IkPlaybackBar(
              onOpen: () {},
              onAudio: () {},
              onComments: (song) => commented = song,
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    expect(
      tester.widget<Slider>(find.byKey(const ValueKey('ik-bar-seek'))).value,
      10950,
    );
    final comment = find.descendant(
      of: find.byKey(const ValueKey('ik-bar-comments')),
      matching: find.byType(IkSongCommentIcon),
    );
    expect(comment, findsOneWidget);
    final heart = find.descendant(
      of: find.byKey(const ValueKey('ik-bar-like')),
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
    await tester.tap(comment);
    expect(commented, _song);
    await tester.pumpWidget(const SizedBox());
    await clock.close();
  });

  testWidgets('Windows 普通与精致待播放队列显示歌单来源，临时列表清除来源', (tester) async {
    final player = _Player();
    const name = '夜晚回家路上的轻音乐与舒缓钢琴曲精选';
    const source = '来自 $name';
    await tester.pumpWidget(
      ProviderScope(
        overrides: [playerProvider.overrideWith((ref) => player)],
        child: const MaterialApp(home: Scaffold()),
      ),
    );
    final context = tester.element(find.byType(Scaffold));
    for (final show in [showIkQueue, showIkQueueRefined]) {
      player.setQueue(PlaylistQueue([_song], name));
      final closed = show(context);
      await tester.pumpAndSettle();
      expect(find.text('接下来播放'), findsOneWidget);
      expect(find.text('1 首'), findsOneWidget);
      expect(find.text(source), findsOneWidget);
      expect(find.byTooltip(source), findsOneWidget);
      player.setQueue([_song]);
      await tester.pumpAndSettle();
      expect(find.text(source), findsNothing);
      await tester.tap(find.byTooltip('关闭'));
      await tester.pumpAndSettle();
      await closed;
    }
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  for (final (responsive, textScale, size) in [
    (false, 1.0, const Size(1280, 850)),
    (false, 1.0, const Size(1388, 741)),
    (false, 1.0, const Size(1920, 1032)),
    (false, 1.0, const Size(2560, 1440)),
    (true, 1.0, const Size(1280, 850)),
    (true, 1.0, const Size(1388, 741)),
    (true, 1.0, const Size(1920, 1032)),
    (true, 1.0, const Size(2560, 1440)),
    (true, 2.0, const Size(1280, 850)),
    (true, 2.0, const Size(1388, 741)),
    (true, 2.0, const Size(1920, 1032)),
    (true, 2.0, const Size(2560, 1440)),
  ]) {
    for (final fullPage in [false, true]) {
      testWidgets(
        'Windows ${responsive ? "自适应" : "原"} ${fullPage ? "全页播放器" : "主工作区"} ${size.width.toInt()} ${(textScale * 100).round()}% 缓冲与失败保持播放栏布局',
        (tester) async {
          // ignore: invalid_use_of_visible_for_testing_member
          PlatformUtils.setDebugOverride(AppPlatform.windows);
          addTearDown(() {
            // ignore: invalid_use_of_visible_for_testing_member
            PlatformUtils.setDebugOverride(null);
          });
          tester.view.physicalSize = size;
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.resetPhysicalSize);
          addTearDown(tester.view.resetDevicePixelRatio);
          final clock = _Clock()..publish(10000);
          final player = _Player();
          final container = ProviderContainer(
            overrides: [
              playerProvider.overrideWith((ref) => player),
              likesProvider.overrideWith((ref) => _Likes()),
              ikPlaybackClockProvider.overrideWithValue(clock),
              floatingLyricsProvider.overrideWith((ref) => _Floating()),
              lyricsProvider.overrideWith((ref) async => null),
              lyricsOffsetProvider.overrideWith(
                (ref) => LyricsOffsetNotifier(),
              ),
              ikImpulseRuntimeProvider.overrideWith((ref) => _Impulse()),
              sourcePlaybackViewProvider.overrideWith(
                (ref) => const SourcePlaybackView(automatic: true),
              ),
            ],
          );
          addTearDown(container.dispose);
          await tester.pumpWidget(
            UncontrolledProviderScope(
              container: container,
              child: MaterialApp(
                theme: IkWorkspaceTheme.aligned(ThemeData.light()),
                builder: (context, child) => MediaQuery(
                  data: MediaQuery.of(context)
                      .copyWith(textScaler: TextScaler.linear(textScale)),
                  child: child!,
                ),
                home: Consumer(
                  builder: (context, ref, _) {
                    final state = ref.watch(playerProvider);
                    final bar =
                        (responsive
                        ? IkPlaybackBar.responsive
                        : IkPlaybackBar.seekPreview)(
                          key: const ValueKey('windows-layout-playback-bar'),
                          onOpen: fullPage ? null : () {},
                          onAudio: () {},
                          onComments: fullPage ? (_) {} : null,
                          contextualErrors: true,
                          inlineLyrics: !fullPage,
                        );
                    if (fullPage) {
                      return WindowsPlayerPage(
                        song: _song,
                        position: state.position,
                        duration: state.duration,
                        isPlaying: state.isPlaying,
                        isLoading: state.isTransitioning,
                        onToggle: () {},
                        onPrevious: () {},
                        onNext: () {},
                        onSeek: (_) {},
                        onQueue: () {},
                        onMode: () {},
                        alignToDesign: true,
                        compactLayout: true,
                        refinedLayout: true,
                        lyricsClock: clock,
                        lyricsClockSongKey: _key,
                        playbackBar: bar,
                      );
                    }
                    return IkDesktopWorkspace(
                      index: 0,
                      onSelect: (_) {},
                      onAccount: () {},
                      pages: const [
                        SizedBox.expand(),
                        SizedBox.expand(),
                        SizedBox.expand(),
                        SizedBox.expand(),
                        SizedBox.expand(),
                      ],
                      alignToDesign: true,
                      playbackBar: bar,
                    );
                  },
                ),
              ),
            ),
          );
          await tester.pump();
          await tester.pump(_ms(300));
          final bar = find.byKey(const ValueKey('windows-layout-playback-bar'));
          final controls = find.byKey(
            const ValueKey('ik-bar-centered-controls'),
          );
          final normalControls = tester.getRect(controls);
          final normalBar = tester.getRect(bar);
          final normalSeek = tester.getRect(
            find.byKey(const ValueKey('ik-bar-seek')),
          );
          final progressRow = find.byKey(const ValueKey('ik-bar-progress-row'));
          final normalProgressRow = tester.getRect(progressRow);
          final volumeToggle = find.byKey(
            const ValueKey('ik-bar-volume-toggle'),
          );
          expect(volumeToggle, findsOneWidget);
          final transportButtons = find.descendant(
            of: controls,
            matching: find.byType(IconButton),
          );
          expect(transportButtons, findsNWidgets(5));
          final normalTransport = [
            for (var index = 0; index < 5; index++)
              tester.getRect(transportButtons.at(index)),
          ];
          final playButton = find.ancestor(
            of: find.descendant(
              of: controls,
              matching: find.byIcon(Icons.pause_rounded),
            ),
            matching: find.byType(IconButton),
          );
          final normalButton = tester.getRect(playButton);
          Rect rightmostLeftContent() {
            final rects = <Rect>[];
            for (final key in [
              const ValueKey('ik-bar-song-information'),
              const ValueKey('ik-bar-like'),
              const ValueKey('ik-bar-comments'),
              const ValueKey('ik-bar-current-lyrics'),
              const ValueKey('ik-playback-compact-status'),
            ]) {
              final finder = find.byKey(key);
              if (finder.evaluate().isNotEmpty) {
                rects.add(tester.getRect(finder));
              }
            }
            return rects.reduce(
              (left, right) => left.right >= right.right ? left : right,
            );
          }

          final normalLeftContent = rightmostLeftContent();
          final normalVolume = tester.getRect(volumeToggle);
          final fluidLayout = find.byKey(const ValueKey('ik-bar-fluid-layout'));
          if (!responsive) {
            expect(normalControls.center.dx, closeTo(size.width / 2, .01));
          }
          if (responsive && textScale == 1) {
            expect(fluidLayout, findsOneWidget);
            if (!fullPage) {
              expect(
                tester
                    .getRect(
                      find.byKey(const ValueKey('ik-bar-current-lyrics')),
                    )
                    .width,
                closeTo(150, .01),
                reason: '主工作区内嵌歌词应有足够宽度显示当前歌词',
              );
            }
            expect(
              normalProgressRow.left - normalLeftContent.right,
              lessThan(32),
              reason: '左侧内容与整行进度之间不应保留大块空白',
            );
            expect(
              normalVolume.left - normalProgressRow.right,
              lessThan(32),
              reason: '整行进度与音量工具之间不应保留大块空白',
            );
          }
          expect(tester.takeException(), isNull);

          Future<void> checkLayout({
            required bool preparing,
            String? error,
          }) async {
            container
                .read(sourcePlaybackViewProvider.notifier)
                .state = SourcePlaybackView(
              automatic: true,
              busy: preparing,
              message: error ?? '',
            );
            player.updatePlayback(preparing: preparing, error: error);
            await tester.pump();
            await tester.pump(_ms(300));
            final currentControls = tester.getRect(controls);
            final currentBar = tester.getRect(bar);
            final currentSeek = tester.getRect(
              find.byKey(const ValueKey('ik-bar-seek')),
            );
            final currentProgressRow = tester.getRect(progressRow);
            final currentTransport = [
              for (var index = 0; index < 5; index++)
                tester.getRect(transportButtons.at(index)),
            ];
            if (responsive && fluidLayout.evaluate().isNotEmpty) {
              final currentLeftContent = rightmostLeftContent();
              final currentVolume = tester.getRect(volumeToggle);
              expect(
                currentProgressRow.left - currentLeftContent.right,
                lessThan(32),
                reason: '准备或失败状态下左侧内容到进度行不应出现空带',
              );
              expect(
                currentVolume.left - currentProgressRow.right,
                lessThan(32),
                reason: '准备或失败状态下进度行到音量工具不应出现空带',
              );
            }
            if (error == null) {
              expect(
                [currentControls, currentBar, currentSeek, currentTransport],
                [normalControls, normalBar, normalSeek, normalTransport],
                reason:
                    'centered controls or playback bar changed after preparing=$preparing',
              );
            } else {
              if (!responsive || fluidLayout.evaluate().isEmpty) {
                expect(currentSeek.left, normalSeek.left);
                expect(currentSeek.right, normalSeek.right);
                expect(currentSeek.size, normalSeek.size);
                expect(currentControls.left, normalControls.left);
                expect(currentControls.right, normalControls.right);
              }
              for (var index = 0; index < 5; index++) {
                expect(
                  currentTransport[index].size,
                  normalTransport[index].size,
                );
              }
              expect(currentControls.height, normalControls.height);
              expect(currentBar.left, normalBar.left);
              expect(currentBar.right, normalBar.right);
              expect(currentBar.bottom, normalBar.bottom);
              expect(
                currentControls.left,
                greaterThanOrEqualTo(currentBar.left),
              );
              expect(
                currentControls.right,
                lessThanOrEqualTo(currentBar.right),
              );
              expect(currentControls.top, greaterThanOrEqualTo(currentBar.top));
              expect(
                currentControls.bottom,
                lessThanOrEqualTo(currentBar.bottom),
              );
            }
            final spinner = find.descendant(
              of: controls,
              matching: find.byType(CircularProgressIndicator),
            );
            expect(spinner, preparing ? findsOneWidget : findsNothing);
            if (preparing) {
              final busyButton = find.ancestor(
                of: spinner,
                matching: find.byType(IconButton),
              );
              expect(tester.getRect(busyButton), normalButton);
              expect(tester.getRect(spinner).center, normalButton.center);
            }
            if (error != null) {
              final failureText = find.text(error);
              expect(failureText, findsOneWidget);
              final failureRect = tester.getRect(failureText);
              final retry = find.descendant(
                of: bar,
                matching: find.widgetWithText(TextButton, '重试'),
              );
              expect(retry.hitTestable(), findsOneWidget);
              expect(tester.widget<TextButton>(retry).onPressed, isNotNull);
              final retryRect = tester.getRect(retry);
              for (final rect in [failureRect, retryRect]) {
                expect(rect.left, greaterThanOrEqualTo(currentBar.left));
                expect(rect.right, lessThanOrEqualTo(currentBar.right));
                expect(rect.top, greaterThanOrEqualTo(currentBar.top));
                expect(rect.bottom, lessThanOrEqualTo(currentBar.bottom));
                expect(rect.overlaps(currentControls), isFalse);
              }
              await tester.tap(retry);
              await tester.pump();
              expect(player.replays, [_song]);
            }
            expect(tester.takeException(), isNull);
          }

          await checkLayout(preparing: true);
          await checkLayout(preparing: false);
          await checkLayout(preparing: false, error: '全部音源尝试失败');
          await checkLayout(preparing: true);
          await checkLayout(preparing: false);
          if (fullPage) {
            final like = tester.getRect(
              find.byKey(const ValueKey('ik-bar-like')),
            );
            final comments = tester.getRect(
              find.byKey(const ValueKey('ik-bar-comments')),
            );
            expect(comments.left - like.right, closeTo(8, .01));
          }
          if (responsive && size.width == 1280) {
            final controlRects = <Rect>[];
            final transportSpans = <double>[];
            for (final resizedSize in [
              const Size(1280, 850),
              const Size(1388, 741),
              const Size(1920, 1032),
              const Size(2560, 1440),
              const Size(1280, 850),
            ]) {
              tester.view.physicalSize = resizedSize;
              await tester.pump();
              await tester.pump(_ms(300));
              final resizedControls = tester.getRect(controls);
              final resizedSeek = tester.getRect(
                find.byKey(const ValueKey('ik-bar-seek')),
              );
              final resizedProgressRow = tester.getRect(progressRow);
              final resizedVolumeToggle = tester.getRect(volumeToggle);
              final resizedLeftContent = rightmostLeftContent();
              final resizedFluidLayout = find.byKey(
                const ValueKey('ik-bar-fluid-layout'),
              );
              final resizedTransport = [
                for (var index = 0; index < 5; index++)
                  tester.getRect(transportButtons.at(index)),
              ];
              controlRects.add(resizedControls);
              transportSpans.add(
                resizedTransport.last.center.dx -
                    resizedTransport.first.center.dx,
              );
              expect(
                resizedSeek.left,
                greaterThanOrEqualTo(resizedControls.left),
              );
              expect(
                resizedSeek.right,
                lessThanOrEqualTo(resizedControls.right),
              );
              if (textScale == 1) {
                expect(resizedFluidLayout, findsOneWidget);
                expect(
                  resizedProgressRow.left - resizedLeftContent.right,
                  lessThan(32),
                  reason: '左侧内容与整行进度之间不应保留大块空白',
                );
                expect(
                  resizedVolumeToggle.left - resizedProgressRow.right,
                  lessThan(32),
                  reason: '整行进度与右侧工具组之间不应保留大块空白',
                );
              }
              for (var index = 0; index < 5; index++) {
                expect(
                  resizedTransport[index].width,
                  closeTo(normalTransport[index].width, .01),
                );
                expect(
                  resizedTransport[index].height,
                  closeTo(normalTransport[index].height, .01),
                );
                if (index > 0) {
                  expect(
                    resizedTransport[index].left,
                    greaterThanOrEqualTo(resizedTransport[index - 1].right),
                  );
                }
              }
              if (resizedSize.width == 1920 && textScale == 1) {
                expect(resizedControls.width, greaterThan(1000));
                expect(resizedSeek.width, greaterThan(900));
              }
              expect(tester.takeException(), isNull);
            }
            expect(controlRects.first, normalControls);
            expect(controlRects.last, normalControls);
            expect(
              transportSpans[2],
              greaterThan(transportSpans.first),
              reason: '最大化窗口应增加播放按钮间距并保持按钮本身尺寸',
            );
          }
          clock.publish(10000, status: IkPlaybackClockStatus.paused);
          await tester.pump();
          await tester.pumpWidget(const SizedBox());
          await tester.pump();
          await clock.close();
          if (!responsive) {
            expect(normalControls.width, lessThanOrEqualTo(680));
          } else if (size.width >= 1920 && textScale == 1) {
            expect(
              normalControls.width,
              greaterThan(1000),
              reason: '最大化窗口的播放区应利用两侧内容之外的可用宽度',
            );
            expect(
              normalSeek.width,
              greaterThan(900),
              reason: '最大化窗口的进度轨道应随可用宽度扩展',
            );
          }
        },
      );
    }
  }

  for (final platform in [
    AppPlatform.ios,
    AppPlatform.android,
    AppPlatform.windows,
  ]) {
    testWidgets('${platform.name} 定位落点偏离时按后端能力确认进度', (tester) async {
      // ignore: invalid_use_of_visible_for_testing_member
      PlatformUtils.setDebugOverride(platform);
      addTearDown(() {
        // ignore: invalid_use_of_visible_for_testing_member
        PlatformUtils.setDebugOverride(null);
      });
      final router =
          PreparedSourceRouter(
              platformResolver: (_) => throw StateError('无需解析'),
              fixedQuality: (_) => throw StateError('无需取流'),
            )
            ..enableIosPlaybackClock()
            ..enableAndroidLyricClock()
            ..enableWindowsPlaybackClock();
      final clock = router.playbackClock! as IkPlaybackClockController;
      final backend = _Backend();
      final binding = clock.attach(backend);
      final media = binding.beginMedia(
        songKey: _key,
        url: 'a',
        isCurrent: () => true,
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: IkPlaybackProgress(
              clock: _DelayedDisplayClock(clock),
              songKey: _key,
              fallback: _ms(60000),
              duration: _ms(276000),
              onSeek: (target) => binding.finishSeek(
                binding.beginSeek(target)!,
                succeeded: true,
              ),
              builder: (_, slider) => slider,
            ),
          ),
        ),
      );
      Slider slider() => tester.widget<Slider>(find.byType(Slider));
      binding.loaded(media);
      await tester.pump();
      backend.complete(60000);
      await tester.pump();
      await tester.pump();
      expect(clock.snapshot.position, _ms(60000));
      expect(slider().value, 60001);
      Future<void> sample(
        int ms, {
        bool completed = false,
        bool buffering = false,
      }) async {
        await tester.pump(const Duration(milliseconds: 100));
        backend.complete(ms, completed: completed, buffering: buffering);
        await tester.pump();
        await tester.pump();
      }

      slider().onChanged!(192000);
      backend.complete(60000);
      await tester.pump();
      await tester.pump();
      expect(clock.snapshot.pendingSeek, isTrue);
      expect(slider().value, 192000);
      await sample(60000, buffering: true);
      expect(clock.snapshot.pendingSeek, isTrue);
      await sample(192400);
      await sample(192500);
      final ios = platform == AppPlatform.ios;
      expect(clock.snapshot.pendingSeek, !ios);
      if (ios) expect(clock.snapshot.position, _ms(192500));
      expect(slider().value, ios ? 192501 : 192000);
      slider().onChanged!(192000);
      backend.complete(60000, completed: true);
      await tester.pump();
      await sample(60000, completed: true);
      expect(
        clock.snapshot.status,
        ios
            ? IkPlaybackClockStatus.completed
            : IkPlaybackClockStatus.pendingSeek,
      );
      expect(slider().value, ios ? 60000 : 192000);
      slider().onChanged!(2000);
      backend.complete(2000);
      await tester.pump();
      await tester.pump();
      expect(clock.snapshot.position, _ms(2000));
      expect(slider().value, 2001);
      expect(clock.snapshot.pendingSeek, isFalse);
      await tester.pumpWidget(const SizedBox());
      await clock.dispose();
    });
  }

  test('定位及换歌后丢弃迟到的媒体读取', () async {
    final backend = _Backend();
    final clock = IkPlaybackClockController(sampleInterval: Duration.zero);
    final binding = clock.attach(backend);
    final stream = clock.snapshots.listen((_) {});
    final first = binding.beginMedia(
      songKey: _key,
      url: 'a',
      isCurrent: () => true,
    );
    binding.loaded(first);
    await Future<void>.delayed(Duration.zero);
    expect(backend.reads, hasLength(1));
    final previousSeek = binding.beginSeek(_ms(5000))!;
    final latestSeek = binding.beginSeek(_ms(250))!;
    binding.finishSeek(previousSeek, succeeded: true);
    backend.complete(6000);
    await Future<void>.delayed(Duration.zero);
    expect(clock.snapshot.pendingSeek, isTrue);
    binding.finishSeek(latestSeek, succeeded: true);
    await Future<void>.delayed(Duration.zero);
    backend.complete(250);
    await Future<void>.delayed(Duration.zero);
    expect(clock.snapshot.position, _ms(250));
    final late = clock.sampleNow();
    await Future<void>.delayed(Duration.zero);
    final second = binding.beginMedia(
      songKey: 'local:gate-b',
      url: 'b',
      isCurrent: () => true,
    );
    binding.loaded(second);
    backend.complete(19000);
    await late;
    expect(clock.snapshot.songKey, 'local:gate-b');
    expect(clock.snapshot.position, Duration.zero);
    final fresh = clock.sampleNow();
    await Future<void>.delayed(Duration.zero);
    backend.complete(500);
    await fresh;
    expect(clock.snapshot.position, _ms(500));
    await stream.cancel();
    await clock.dispose();
  });
}

// 保留各平台实际的定位确认逻辑，将显示端读数固定在采样后 1 毫秒。
class _DelayedDisplayClock implements IkPlaybackClockSource {
  _DelayedDisplayClock(this.source);
  final IkPlaybackClockSource source;

  @override
  IkPlaybackClockSnapshot get snapshot => source.snapshot;
  @override
  Stream<IkPlaybackClockSnapshot> get snapshots => source.snapshots;
  @override
  Duration get elapsed => snapshot.observedAt + _ms(1);
}

class _Clock implements IkPlaybackClockSource {
  final events = StreamController<IkPlaybackClockSnapshot>.broadcast(
    sync: true,
  );
  @override
  Duration elapsed = Duration.zero;
  @override
  IkPlaybackClockSnapshot snapshot = const IkPlaybackClockSnapshot();
  @override
  Stream<IkPlaybackClockSnapshot> get snapshots => events.stream;
  void publish(
    int ms, {
    String? key = _key,
    int media = 1,
    int seek = 0,
    double speed = 1,
    IkPlaybackClockStatus status = IkPlaybackClockStatus.sampled,
  }) {
    snapshot = IkPlaybackClockSnapshot(
      songKey: key,
      mediaGeneration: media,
      seekGeneration: seek,
      sequence: snapshot.sequence + 1,
      position: _ms(ms),
      duration: _duration,
      observedAt: elapsed,
      speed: speed,
      status: status,
      paused: status == IkPlaybackClockStatus.paused,
      buffering: status == IkPlaybackClockStatus.buffering,
      pendingSeek: status == IkPlaybackClockStatus.pendingSeek,
    );
    events.add(snapshot);
  }

  Future<void> close() => events.close();
}

class _Backend implements IkPlaybackClockBackend {
  final reads =
      <(IkPlaybackClockIdentity, Completer<IkPlaybackClockReading?>)>[];
  @override
  Future<IkPlaybackClockIdentity?> readPlaybackClockIdentity(
    String url,
  ) async => IkPlaybackClockIdentity(owner: Object(), entryId: url);
  @override
  Future<IkPlaybackClockReading?> readPlaybackClock(
    IkPlaybackClockIdentity id,
  ) {
    final next = Completer<IkPlaybackClockReading?>();
    reads.add((id, next));
    return next.future;
  }

  void complete(int ms, {bool completed = false, bool buffering = false}) {
    final (id, request) = reads.removeAt(0);
    request.complete(
      IkPlaybackClockReading(
        identity: id,
        position: _ms(ms),
        speed: 1,
        paused: false,
        buffering: buffering,
        seeking: false,
        completed: completed,
        idle: false,
        coreIdle: buffering || completed,
      ),
    );
  }
}

class _Player extends StateNotifier<PlayerState> implements PlayerNotifier {
  _Player()
    : super(
        PlayerState(
          currentSong: _song,
          position: _ms(10000),
          duration: _duration,
          isPlaying: true,
          playlist: [_song],
        ),
      );
  final replays = <Song>[];

  void setQueue(List<Song> songs) => state = state.copyWith(playlist: songs);

  @override
  Future<void> playSong(Song song) async => replays.add(song);

  void updatePlayback({required bool preparing, String? error}) {
    state = state.copyWith(
      isPlaying: !preparing && error == null,
      isTransitioning: preparing,
      error: () => error,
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

class _Floating extends StateNotifier<FloatingLyricsSettings>
    implements FloatingLyricsNotifier {
  _Floating() : super(const FloatingLyricsSettings());
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Impulse extends StateNotifier<IkImpulseState>
    implements IkImpulseCoordinator {
  _Impulse() : super(const IkImpulseState());
  void delay(int ms) => state = IkImpulseState(effectiveDelay: _ms(ms));
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
