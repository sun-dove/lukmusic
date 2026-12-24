import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mconnect/features/library/data/my_playlists_repository.dart';
import 'package:mconnect/features/library/presentation/pages/playlist_detail_page.dart';
import 'package:mconnect/features/library/presentation/providers/my_playlists_provider.dart';
import 'package:mconnect/features/player/presentation/providers/player_provider.dart';
import 'package:mconnect/l10n/app_localizations.dart';
import 'package:mconnect/l10n/ik_library_revision_strings.dart';
import 'package:mconnect/models/album.dart';
import 'package:mconnect/models/artist.dart';
import 'package:mconnect/models/platform_type.dart';
import 'package:mconnect/models/playlist.dart';
import 'package:mconnect/models/song.dart';
import 'package:mconnect/video_app/ik/ik_song_table.dart';
import 'package:mconnect/video_app/ik/ik_theme.dart';
import 'package:mconnect/video_app/ik/mobile/ik_mobile_scope.dart';
import 'package:mconnect/video_app/ui/video_theme.dart';

const tracks = [
  Song(id: 'a', platform: PlatformType.local, name: '晨曲', artists: []),
  Song(
    id: 'b',
    platform: PlatformType.local,
    name: '夜风',
    artists: [Artist(id: 'v', name: '北辰')],
    album: Album(id: 'al', name: '海湾'),
  ),
  Song(id: 'c', platform: PlatformType.local, name: '晚钟', artists: []),
];

class LibraryFixture extends MyPlaylistsRepository {
  @override
  Future<List<Playlist>> getPlaylists() async => [];

  @override
  Future<List<Song>> getSongs(String playlistId) async =>
      playlistId == 'empty' ? [] : tracks;
}

class SilentPlayer extends StateNotifier<PlayerState>
    implements PlayerNotifier {
  SilentPlayer([super.initial = const PlayerState()]);
  List<Song>? queue;
  int? index;
  final played = <Song>[];
  final playlistSources = <String>[];
  final legacyNextCalls = <Song>[];
  PlayerState get snapshot => state;

  @override
  Future<void> playPlaylist(List<Song> songs, {int startIndex = 0}) async {
    queue = songs;
    index = startIndex;
  }

  @override
  Future<void> playSong(Song song) async {
    played.add(song);
    state = state.copyWith(
      currentSong: song,
      playlist: [song],
      currentIndex: 0,
    );
  }

  @override
  void playNext(Song song) {
    legacyNextCalls.add(song);
    final playlist = List<Song>.from(state.playlist);
    final insertAt = state.currentIndex < 0
        ? playlist.length
        : state.currentIndex + 1;
    playlist.insert(insertAt, song);
    state = state.copyWith(playlist: playlist);
  }

  @override
  void playNextFromPlaylist(Song song, String playlistName) {
    if (state.playlist is! PlaylistQueue ||
        (state.playlist as PlaylistQueue).name != playlistName) {
      playNext(song);
      return;
    }
    playlistSources.add(playlistName);
    final playlist = List<Song>.from(state.playlist);
    final insertAt = state.currentIndex < 0
        ? playlist.length
        : state.currentIndex + 1;
    playlist.insert(insertAt, song);
    state = state.copyWith(playlist: PlaylistQueue(playlist, playlistName));
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Future<void> showPlaylist(
  WidgetTester t,
  SilentPlayer player, {
  required TargetPlatform platform,
  required double width,
  double scale = 1,
  String playlistId = 'one',
  String playlistName = '本地歌单',
  bool desktop = false,
  bool refined = true,
}) async {
  t.view.devicePixelRatio = 1;
  t.view.physicalSize = Size(width, 900);
  addTearDown(t.view.resetDevicePixelRatio);
  addTearDown(t.view.resetPhysicalSize);
  Widget page = PlaylistDetailPage(
    platform: PlatformType.local,
    playlistId: playlistId,
    playlistName: playlistName,
    desktopTable: desktop,
  );
  if (!desktop) {
    page = IkMobileScope.configured(
      onRecent: () {},
      compactDetails: true,
      refinedPages: refined,
      child: page,
    );
  }
  await t.pumpWidget(
    ProviderScope(
      overrides: [
        myPlaylistsProvider.overrideWith(
          (ref) => MyPlaylistsNotifier(repository: LibraryFixture()),
        ),
        playerProvider.overrideWith((ref) => player),
      ],
      child: MaterialApp(
        theme: IkTheme.from(VideoTheme.light).copyWith(
          platform: platform,
          visualDensity: VisualDensity.standard,
          materialTapTargetSize: MaterialTapTargetSize.padded,
          iconButtonTheme: IconButtonThemeData(
            style: IconButton.styleFrom(minimumSize: const Size(48, 48)),
          ),
        ),
        locale: const Locale('zh'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: const [Locale('zh')],
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(scale)),
          child: child!,
        ),
        home: IkSongTableScope(desktopTrackInteraction: desktop, child: page),
      ),
    ),
  );
  await t.pumpAndSettle();
}

void main() {
  testWidgets('普通移动歌单菜单的下一首保留当前歌单来源和新曲目', (t) async {
    final player = SilentPlayer(
      PlayerState(
        currentSong: tracks.first,
        playlist: PlaylistQueue([tracks.first], '本地歌单'),
        currentIndex: 0,
      ),
    );
    await showPlaylist(
      t,
      player,
      platform: TargetPlatform.iOS,
      width: 390,
      refined: false,
    );
    await _playNextFromSongRow(t, '夜风');
    expect(player.playlistSources, ['本地歌单']);
    expect(player.legacyNextCalls, isEmpty);
    expect(player.snapshot.playlist, isA<PlaylistQueue>());
    expect((player.snapshot.playlist as PlaylistQueue).name, '本地歌单');
    expect(player.snapshot.playlist.map((song) => song.id), ['a', 'b']);
    expect(t.takeException(), isNull);
  });

  testWidgets('无来源播放时下一首直接开始播放且不附带歌单名', (t) async {
    final player = SilentPlayer();
    await showPlaylist(
      t,
      player,
      platform: TargetPlatform.android,
      width: 390,
      refined: false,
    );
    await _playNextFromSongRow(t, '夜风');
    expect(player.played, [tracks[1]]);
    expect(player.playlistSources, isEmpty);
    expect(player.legacyNextCalls, isEmpty);
    expect(player.snapshot.playlist, isNot(isA<PlaylistQueue>()));
    expect(t.takeException(), isNull);
  });

  testWidgets('从另一歌单菜单插入时清除旧队列来源', (t) async {
    final player = SilentPlayer(
      PlayerState(
        currentSong: tracks.first,
        playlist: PlaylistQueue([tracks.first], '本地歌单'),
        currentIndex: 0,
      ),
    );
    await showPlaylist(
      t,
      player,
      platform: TargetPlatform.iOS,
      width: 390,
      playlistName: '另一个歌单',
      refined: false,
    );
    await _playNextFromSongRow(t, '夜风');
    expect(player.playlistSources, isEmpty);
    expect(player.legacyNextCalls, [tracks[1]]);
    expect(player.snapshot.playlist, isNot(isA<PlaylistQueue>()));
    expect(player.snapshot.playlist.map((song) => song.id), ['a', 'b']);
    expect(t.takeException(), isNull);
  });

  for (final platform in [TargetPlatform.android, TargetPlatform.iOS]) {
    testWidgets('$platform 歌单内搜索与原始队列', (t) async {
      final player = SilentPlayer();
      await showPlaylist(t, player, platform: platform, width: 390);
      expect(find.byType(TextField), findsNothing);
      final firstRowY = t.getTopLeft(find.text('晨曲')).dy;
      final search = find.byTooltip(IkLibraryRevisionStrings.pageSearch);
      expect(
        find.descendant(of: find.byType(AppBar), matching: search),
        findsOneWidget,
      );
      await t.tap(search);
      await t.pumpAndSettle();
      final field = find.byType(TextField);
      expect(
        find.descendant(of: find.byType(AppBar), matching: field),
        findsOneWidget,
      );
      expect(
        t.widget<EditableText>(find.byType(EditableText)).focusNode.hasFocus,
        isTrue,
      );
      expect(t.testTextInput.isVisible, isTrue);
      expect(t.getTopLeft(find.text('晨曲')).dy, firstRowY);
      final input = find.byType(EditableText);
      final clear = find.byTooltip(IkLibraryRevisionStrings.clearFilter);
      final barY = t.getCenter(find.byTooltip('收起搜索')).dy;
      expect(t.getCenter(input).dy, closeTo(barY, 2));
      for (final word in ['夜风', '北辰', '海湾']) {
        await t.enterText(field, word);
        await t.pumpAndSettle();
        expect(t.getCenter(input).dy, closeTo(t.getCenter(clear).dy, 2));
        expect(find.text('本地音乐 · 1 / 3 首'), findsOneWidget);
        expect(
          find.descendant(
            of: find.byType(IkMobileSongRow),
            matching: find.text(word == '海湾' ? '《海湾》 · 北辰' : '北辰'),
          ),
          findsOneWidget,
        );
        expect(find.text('晨曲'), findsNothing);
        expect(find.text('夜风'), findsAtLeastNWidgets(1));
        expect(find.text('晚钟'), findsNothing);
      }
      await t.testTextInput.receiveAction(TextInputAction.search);
      await t.pumpAndSettle();
      expect(t.testTextInput.isVisible, isFalse);
      expect(
        t.widget<EditableText>(find.byType(EditableText)).focusNode.hasFocus,
        isFalse,
      );
      expect(
        t.widget<EditableText>(find.byType(EditableText)).controller.text,
        '海湾',
      );
      expect(find.text('晨曲'), findsNothing);
      await t.tap(find.text('夜风'));
      await t.pump(const Duration(milliseconds: 70));
      await t.tap(find.text('夜风'));
      await t.pump();
      expect(player.index, 1);
      expect(player.queue?.map((song) => song.id), ['a', 'b', 'c']);
      await t.tap(find.byTooltip('多选'));
      await t.pumpAndSettle();
      expect(t.testTextInput.isVisible, isFalse);
      expect(find.text('《海湾》 · 北辰'), findsOneWidget);
      await t.tap(find.byTooltip('全选'));
      await t.pumpAndSettle();
      expect(find.text('已选 1 首'), findsOneWidget);
      await t.tap(find.byTooltip('退出多选'));
      await t.pumpAndSettle();
      expect(
        t.widget<EditableText>(find.byType(EditableText)).controller.text,
        '海湾',
      );
      expect(t.testTextInput.isVisible, isTrue);
      await t.enterText(field, '无匹配词');
      await t.pumpAndSettle();
      expect(find.text(IkTrackFilterField.noMatches), findsOneWidget);
      expect(find.text('本地音乐 · 0 / 3 首'), findsOneWidget);
      await t.tap(clear);
      await t.pumpAndSettle();
      expect(field, findsOneWidget);
      expect(t.getCenter(input).dy, closeTo(barY, 2));
      expect(find.text('本地音乐 · 3 首'), findsOneWidget);
      expect(find.text('《海湾》 · 北辰'), findsNothing);
      expect(find.text('晨曲'), findsOneWidget);
      await t.enterText(field, '北辰');
      await t.pumpAndSettle();
      await t.tap(find.byTooltip('收起搜索'));
      await t.pumpAndSettle();
      expect(field, findsNothing);
      expect(t.testTextInput.isVisible, isFalse);
      expect(find.text('晨曲'), findsOneWidget);
      expect(find.text('晚钟'), findsOneWidget);
      expect(find.byType(ReorderableListView), findsOneWidget);
      await t.tap(search);
      await t.pumpAndSettle();
      expect(
        t.widget<EditableText>(find.byType(EditableText)).controller.text,
        isEmpty,
      );
      await Navigator.maybePop(t.element(field));
      await t.pumpAndSettle();
      expect(field, findsNothing);
      expect(find.text('晨曲'), findsOneWidget);
      await t.tap(search);
      await t.pumpAndSettle();
      await t.enterText(field, '北辰');
      await t.pumpAndSettle();
      await showPlaylist(
        t,
        player,
        platform: platform,
        width: 390,
        playlistId: 'two',
      );
      expect(field, findsNothing);
      expect(find.text('晨曲'), findsOneWidget);
      expect(t.takeException(), isNull);
    }, variant: TargetPlatformVariant.only(platform));
    testWidgets('$platform 窄屏大字号、空列表与旧页面', (t) async {
      final player = SilentPlayer();
      await showPlaylist(t, player, platform: platform, width: 320, scale: 1.5);
      await t.tap(find.byTooltip(IkLibraryRevisionStrings.pageSearch));
      await t.pumpAndSettle();
      expect(find.byType(TextField), findsOneWidget);
      await t.enterText(find.byType(TextField), ' 海湾 ');
      await t.pumpAndSettle();
      expect(find.text('《海湾》 · 北辰'), findsOneWidget);
      expect(find.text('本地音乐 · 1 / 3 首'), findsOneWidget);
      await t.tap(find.byTooltip('收起搜索'));
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
      await showPlaylist(
        t,
        player,
        platform: platform,
        width: 320,
        playlistId: 'empty',
      );
      expect(find.byTooltip(IkLibraryRevisionStrings.pageSearch), findsNothing);
      await showPlaylist(
        t,
        player,
        platform: platform,
        width: 390,
        refined: false,
      );
      expect(find.byTooltip(IkLibraryRevisionStrings.pageSearch), findsNothing);
      expect(find.byType(TextField), findsNothing);
      expect(t.takeException(), isNull);
    }, variant: TargetPlatformVariant.only(platform));
  }
  testWidgets('桌面继续常驻原筛选', (t) async {
    final player = SilentPlayer();
    await showPlaylist(
      t,
      player,
      platform: TargetPlatform.windows,
      width: 980,
      desktop: true,
    );
    expect(find.byType(IkTrackFilterField), findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(AppBar),
        matching: find.byType(TextField),
      ),
      findsNothing,
    );
    expect(find.byTooltip(IkLibraryRevisionStrings.pageSearch), findsNothing);
    await t.enterText(find.byType(TextField), '北辰');
    await t.pumpAndSettle();
    expect(find.text('晨曲'), findsNothing);
    expect(find.text('夜风'), findsOneWidget);
    expect(t.takeException(), isNull);
  }, variant: TargetPlatformVariant.only(TargetPlatform.windows));
}

Future<void> _playNextFromSongRow(WidgetTester tester, String songName) async {
  final row = find.ancestor(
    of: find.text(songName),
    matching: find.byType(ListTile),
  );
  await tester.tap(find.descendant(of: row, matching: find.byTooltip('歌曲操作')));
  await tester.pumpAndSettle();
  await tester.tap(find.text('下一首播放').last);
  await tester.pumpAndSettle();
}
