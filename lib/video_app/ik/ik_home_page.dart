import '../../l10n/ik_recommendation_catalog_strings.dart';

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../features/auth/presentation/providers/auth_provider.dart';
import '../../features/discovery/presentation/providers/recommendations_provider.dart';
import '../../features/player/presentation/providers/player_provider.dart';
import '../../l10n/ik_alignment_shell_strings.dart';
import '../../l10n/ik_discovery_revision_strings.dart';
import '../../l10n/ik_personal_daily_strings.dart';
import '../../l10n/ik_strings.dart';
import '../../l10n/ik_workspace_strings.dart';
import '../../l10n/video_strings.dart';
import '../../models/recommendation_source.dart';
import '../../models/song.dart';
import '../../features/new_songs/presentation/providers/new_songs_provider.dart';
import '../../models/platform_type.dart';
import '../../models/personal_daily_result.dart';
import '../data/personal_daily_provider.dart';
import '../data/ik_public_recommendations.dart';
import '../ui/catalog_pages.dart';
import '../ui/video_shell.dart';
import '../ui/video_theme.dart';
import 'ik_glass.dart';
import 'ik_catalog_pages.dart';
import 'ik_discovery_catalog_page.dart';
import 'ik_song_table.dart';
import 'mobile/ik_mobile_scope.dart';

/// 仅由独立入口覆盖 provider，旧产品继续使用原刷新行为。
class IkRecommendationsNotifier extends RecommendationsNotifier {
  @override
  Future<void> loadRecommendations() => loadLatestRecommendations();
}

class IkHomePage extends ConsumerStatefulWidget {
  const IkHomePage({
    super.key,
    required this.onNavigate,
    required this.onPlayer,
    required this.onPlay,
    required this.onMore,
    this.onMoreWithContext,
    this.workspace = false,
    this.alignToDesign = false,
    this.recommendationsInDiscovery = false,
    this.refinedRecommendations = false,
    this.radioDiscovery = false,
  });
  final ValueChanged<String> onNavigate;
  final VoidCallback onPlayer;
  final void Function(Song, List<Song>) onPlay;
  final ValueChanged<Song> onMore;
  final void Function(BuildContext, Song)? onMoreWithContext;
  final bool workspace;
  final bool alignToDesign;
  final bool recommendationsInDiscovery;
  final bool refinedRecommendations;
  final bool radioDiscovery;
  @override
  ConsumerState<IkHomePage> createState() => _IkHomePageState();
}

class _IkHomePageState extends ConsumerState<IkHomePage> {
  @override
  void initState() {
    super.initState();
    ref.listenManual(authProvider.select((state) => state.loggedUsers), (_, _) {
      Future.microtask(() {
        if (mounted && !widget.refinedRecommendations) {
          ref.read(recommendationsProvider.notifier).loadRecommendations();
        }
      });
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && !widget.refinedRecommendations) {
        ref.read(recommendationsProvider.notifier).loadRecommendations();
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    if (widget.refinedRecommendations) {
      final player = widget.radioDiscovery ? null : ref.watch(playerProvider);
      return IkDiscoveryCatalogPage(
        onNavigate: widget.onNavigate,
        compactPlatformSelector: true,
        spaciousDesktopCards: widget.radioDiscovery,
        featuredBuilder: widget.radioDiscovery
            ? (platform, selector) => IkDiscoveryHighlights(
                platform: platform,
                selector: selector,
                onNavigate: widget.onNavigate,
                onPlay: widget.onPlay,
                onMore: widget.onMore,
                onMoreWithContext: widget.onMoreWithContext,
              )
            : null,
        header: widget.radioDiscovery
            ? null
            : Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _DiscoveryHeading(onNavigate: widget.onNavigate),
                  const SizedBox(height: 16),
                  _DiscoveryHero(
                    onExplore: () => widget.onNavigate('/new-songs'),
                  ),
                  if (player?.currentSong case final song?) ...[
                    const SizedBox(height: 12),
                    _ContinueCard(
                      song: song,
                      playing: player!.isPlaying,
                      onOpen: widget.onPlayer,
                      onToggle: ref.read(playerProvider.notifier).togglePlay,
                    ),
                  ],
                ],
              ),
      );
    }
    final aligned = widget.workspace && widget.alignToDesign;
    final publicRecommendations = aligned && widget.recommendationsInDiscovery;
    final player = ref.watch(playerProvider);
    final auth = ref.watch(authProvider);
    final recommendations = ref.watch(recommendationsProvider);
    final allPlatforms = {
      ...recommendations.songsByPlatform.keys,
      ...recommendations.errorsByPlatform.keys,
    };
    final platforms = publicRecommendations
        ? allPlatforms.where((platform) {
            final source = recommendations.sourceForPlatform(platform);
            return source?.platform == platform &&
                (source?.kind == RecommendationKind.fallbackToplist ||
                    source?.kind == RecommendationKind.fallbackHomepage);
          }).toSet()
        : allPlatforms;
    return RefreshIndicator(
      onRefresh: ref.read(recommendationsProvider.notifier).loadRecommendations,
      child: CustomScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: [
          SliverToBoxAdapter(
            child: Padding(
              padding: EdgeInsets.symmetric(
                horizontal: aligned ? 24 : 20,
                vertical: 20,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (aligned)
                    _DiscoveryHeading(onNavigate: widget.onNavigate)
                  else ...[
                    Text(
                      widget.workspace
                          ? IkWorkspaceStrings.discoveryTitle
                          : IkStrings.home,
                      style: Theme.of(context).textTheme.headlineSmall,
                    ),
                  ],
                  SizedBox(height: aligned ? 16 : 20),
                  if (widget.workspace) ...[
                    if (aligned)
                      _DiscoveryHero(
                        onExplore: () => widget.onNavigate('/new-songs'),
                      )
                    else
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(26),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(14),
                          gradient: LinearGradient(
                            colors: [
                              Theme.of(context).colorScheme.primary
                                  .withValues(alpha: .12),
                              Theme.of(context).colorScheme.primary
                                  .withValues(alpha: .22),
                            ],
                          ),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              IkWorkspaceStrings.discoveryFeature,
                              style: Theme.of(context).textTheme.headlineSmall
                                  ?.copyWith(fontWeight: FontWeight.w500),
                            ),
                            const SizedBox(height: 18),
                            FilledButton.icon(
                              onPressed: () => widget.onNavigate('/new-songs'),
                              icon: const Icon(
                                Icons.play_arrow_rounded,
                                size: 18,
                              ),
                              label: const Text(IkWorkspaceStrings.explore),
                            ),
                          ],
                        ),
                      ),
                    SizedBox(height: aligned ? 12 : 20),
                  ],
                  if (player.currentSong case final song?)
                    if (aligned)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 20),
                        child: _ContinueCard(
                          song: song,
                          playing: player.isPlaying,
                          onOpen: widget.onPlayer,
                          onToggle: ref
                              .read(playerProvider.notifier)
                              .togglePlay,
                        ),
                      )
                    else
                      Card(
                        child: ListTile(
                          contentPadding: const EdgeInsets.all(16),
                          leading: VideoCover(url: song.coverUrl, size: 56),
                          title: const Text(IkStrings.continuePlaying),
                          subtitle: Text('${song.name} · ${song.artistNames}'),
                          trailing: IconButton(
                            tooltip: player.isPlaying
                                ? VideoStrings.pause
                                : VideoStrings.play,
                            icon: Icon(
                              player.isPlaying ? Icons.pause : Icons.play_arrow,
                            ),
                            onPressed: ref
                                .read(playerProvider.notifier)
                                .togglePlay,
                          ),
                          onTap: widget.onPlayer,
                        ),
                      ),
                  if (!aligned)
                    Wrap(
                      spacing: 12,
                      runSpacing: 12,
                      children: [
                        for (final entry in [
                          (
                            IkStrings.recommendations,
                            '/recommendations',
                            Icons.favorite_outline,
                          ),
                          (
                            IkStrings.toplists,
                            '/toplists',
                            Icons.leaderboard_outlined,
                          ),
                          (
                            IkStrings.newSongs,
                            '/new-songs',
                            Icons.new_releases_outlined,
                          ),
                        ])
                          FilledButton.tonalIcon(
                            onPressed: () => widget.onNavigate(entry.$2),
                            icon: Icon(entry.$3),
                            label: Text(entry.$1),
                          ),
                      ],
                    ),
                  SizedBox(height: aligned ? 0 : 24),
                  if (!publicRecommendations ||
                      platforms.isNotEmpty ||
                      recommendations.isLoading)
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            aligned
                                ? IkDiscoveryRevisionStrings.recommendations
                                : IkStrings.recommendations,
                            style: aligned
                                ? const TextStyle(
                                    fontSize: 17,
                                    fontWeight: FontWeight.w600,
                                  )
                                : Theme.of(context).textTheme.titleLarge,
                          ),
                        ),
                        if (aligned && !publicRecommendations)
                          TextButton(
                            onPressed: () =>
                                widget.onNavigate('/recommendations'),
                            child: const Text(IkStrings.browse),
                          ),
                        IconButton(
                          tooltip: VideoStrings.retry,
                          onPressed: recommendations.isLoading
                              ? null
                              : ref
                                    .read(recommendationsProvider.notifier)
                                    .loadRecommendations,
                          icon: const Icon(Icons.refresh),
                        ),
                      ],
                    ),
                  if (recommendations.isLoading)
                    const LinearProgressIndicator(),
                  if (!publicRecommendations &&
                      recommendations.error != null &&
                      platforms.isEmpty)
                    Text(recommendations.error!),
                  if (!publicRecommendations &&
                      !recommendations.isLoading &&
                      platforms.isEmpty) ...[
                    if (recommendations.error == null)
                      const Text(IkStrings.noRecommendations),
                    if (!aligned)
                      TextButton(
                        onPressed: () => widget.onNavigate('/recommendations'),
                        child: const Text(IkStrings.browse),
                      ),
                  ],
                ],
              ),
            ),
          ),
          for (final platform in platforms) ...[
            SliverToBoxAdapter(
              child: ListTile(
                contentPadding: aligned
                    ? const EdgeInsets.symmetric(horizontal: 24)
                    : null,
                title: Text(
                  videoPlatformLabel(platform),
                  style: aligned
                      ? const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                        )
                      : null,
                ),
                subtitleTextStyle: aligned
                    ? Theme.of(context).textTheme.bodySmall?.copyWith(
                        fontSize: 12,
                        height: 1.6,
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      )
                    : null,
                subtitle: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      aligned
                          ? IkDiscoveryRevisionStrings.sourceLabel(
                              recommendations.sourceForPlatform(platform),
                              platform: platform,
                              loggedIn: auth.isLoggedIn(platform),
                            )
                          : recommendations
                                    .sourceForPlatform(platform)
                                    ?.label ??
                                IkStrings.recommendations,
                    ),
                    if (widget.workspace &&
                        !publicRecommendations &&
                        recommendations.songsForPlatform(platform).length > 6)
                      Text(IkWorkspaceStrings.previewTracks(6)),
                    if ((aligned
                            ? IkDiscoveryRevisionStrings.sourceNote(
                                recommendations.sourceForPlatform(platform),
                                platform: platform,
                              )
                            : recommendations.sourceForPlatform(platform)?.note)
                        case final String note)
                      Text(note),
                  ],
                ),
              ),
            ),
            if (recommendations.errorsByPlatform[platform] case final error?)
              SliverToBoxAdapter(
                child: Padding(
                  padding: EdgeInsets.symmetric(horizontal: aligned ? 24 : 20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        error,
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.error,
                        ),
                      ),
                      Wrap(
                        spacing: 8,
                        children: [
                          TextButton(
                            onPressed: recommendations.isLoading
                                ? null
                                : () {
                                    final notifier = ref.read(
                                      recommendationsProvider.notifier,
                                    );
                                    unawaited(
                                      notifier is IkRecommendationsNotifier
                                          ? notifier.retryLatestPlatform(
                                              platform,
                                            )
                                          : notifier.loadRecommendations(),
                                    );
                                  },
                            child: const Text(VideoStrings.retry),
                          ),
                          if (!auth.isLoggedIn(platform))
                            TextButton(
                              onPressed: () =>
                                  widget.onNavigate('/login/${platform.name}'),
                              child: Text(
                                VideoStrings.loginPlatform(
                                  videoPlatformLabel(platform),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            if (!recommendations.isLoading &&
                !recommendations.errorsByPlatform.containsKey(platform) &&
                recommendations.songsForPlatform(platform).isEmpty)
              SliverToBoxAdapter(
                child: Padding(
                  padding: EdgeInsets.symmetric(horizontal: aligned ? 24 : 20),
                  child: const Text(IkStrings.noRecommendations),
                ),
              ),
            if (aligned &&
                recommendations.songsForPlatform(platform).isNotEmpty)
              _DiscoverySongGrid(
                songs: recommendations.songsForPlatform(platform),
                fullList: publicRecommendations,
                onPlay: widget.onPlay,
                onMore: widget.onMore,
                onMoreWithContext: widget.onMoreWithContext,
              )
            else if (!aligned)
              SliverList.builder(
                itemCount: recommendations
                    .songsForPlatform(platform)
                    .length
                    .clamp(0, 6),
                itemBuilder: (context, index) {
                  final songs = recommendations.songsForPlatform(platform);
                  return IkSongTile(
                    song: songs[index],
                    onTap: () => widget.onPlay(songs[index], songs),
                    onMore: () => widget.onMore(songs[index]),
                  );
                },
              ),
            if (!publicRecommendations &&
                recommendations.songsForPlatform(platform).isNotEmpty)
              SliverToBoxAdapter(
                child: TextButton(
                  onPressed: () => widget.onNavigate('/recommendations'),
                  child: Text(
                    '${IkStrings.browse} · ${IkStrings.results(recommendations.songsForPlatform(platform).length, null)}',
                  ),
                ),
              ),
          ],
        ],
      ),
    );
  }
}

class _DiscoveryHeading extends StatelessWidget {
  const _DiscoveryHeading({required this.onNavigate});
  final ValueChanged<String> onNavigate;

  @override
  Widget build(BuildContext context) {
    final title = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          IkAlignmentShellStrings.discoveryEyebrow,
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w600,
            color: VideoTheme.textAccent(context),
          ),
        ),
        const SizedBox(height: 7),
        const Text(
          IkWorkspaceStrings.discoveryTitle,
          style: TextStyle(
            fontSize: 29,
            height: 1.4,
            fontWeight: FontWeight.w600,
          ),
        ),
      ],
    );
    final actions = Wrap(
      spacing: 10,
      runSpacing: 8,
      children: [
        FilledButton.tonalIcon(
          key: const Key('ik-personal-daily-entry'),
          onPressed: () => onNavigate('/daily'),
          icon: const Icon(Icons.wb_sunny_outlined, size: 17),
          label: const Text(IkPersonalDailyStrings.title),
        ),
        OutlinedButton.icon(
          onPressed: () => onNavigate('/new-songs'),
          icon: const Icon(Icons.new_releases_outlined, size: 17),
          label: const Text(IkStrings.newSongs),
        ),
        OutlinedButton.icon(
          onPressed: () => onNavigate('/toplists'),
          icon: const Icon(Icons.leaderboard_outlined, size: 17),
          label: const Text(IkStrings.toplists),
        ),
      ],
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
        return constraints.maxWidth >= 650 * scale
            ? Row(
                children: [
                  Expanded(child: title),
                  const SizedBox(width: 20),
                  actions,
                ],
              )
            : Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [title, const SizedBox(height: 12), actions],
              );
      },
    );
  }
}

/// 首屏曲目、播放队列和下方歌单始终使用同一个平台。
class IkDiscoveryHighlights extends ConsumerStatefulWidget {
  const IkDiscoveryHighlights({
    super.key,
    required this.platform,
    required this.selector,
    required this.onNavigate,
    required this.onPlay,
    required this.onMore,
    this.onMoreWithContext,
  });

  final PlatformType platform;
  final Widget selector;
  final ValueChanged<String> onNavigate;
  final void Function(Song, List<Song>) onPlay;
  final ValueChanged<Song> onMore;
  final void Function(BuildContext, Song)? onMoreWithContext;

  @override
  ConsumerState<IkDiscoveryHighlights> createState() =>
      _DiscoveryHighlightsState();
}

class _DiscoveryHighlightsState extends ConsumerState<IkDiscoveryHighlights> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final state = ref.read(newSongsProvider);
      if (!state.isLoading &&
          !state.hasAnyData &&
          state.errorsByPlatform.isEmpty &&
          state.noticesByPlatform.isEmpty) {
        unawaited(ref.read(newSongsProvider.notifier).load());
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final mobile = IkMobileScope.isEnabled(context);
    final platform = widget.platform;
    final state = ref.watch(newSongsProvider);
    final songs = state.songsForPlatform(platform);
    final current = ref.watch(
      playerProvider.select((value) => value.currentSong),
    );
    final error = state.errorForPlatform(platform);
    final notice = state.noticeForPlatform(platform);
    final label = IkPersonalDailyStrings.platformLabel(platform);
    final open = widget.onNavigate;
    final theme = Theme.of(context);
    final title = Text(
      IkRecommendationCatalogStrings.heading,
      style: theme.textTheme.headlineMedium?.copyWith(
        fontWeight: FontWeight.w700,
        letterSpacing: -.6,
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        LayoutBuilder(
          builder: (context, box) {
            if (mobile) return widget.selector;
            if (box.maxWidth < MediaQuery.textScalerOf(context).scale(550)) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [title, const SizedBox(height: 10), widget.selector],
              );
            }
            return Row(
              children: [
                Expanded(child: title),
                SizedBox(width: 340, child: widget.selector),
              ],
            );
          },
        ),
        const SizedBox(height: 12),
        IkDiscoveryHero(
          title: IkStrings.newSongs,
          subtitle: '$label  ·  ${newSongRegionLabels[state.region]}',
          onExplore: () => open('/new-songs'),
          onPlaySelection: songs.isEmpty
              ? null
              : () => widget.onPlay(songs.first, songs),
          featured: true,
        ),
        const SizedBox(height: 8),
        if (songs.isNotEmpty)
          for (final (index, song) in songs.take(mobile ? 3 : 4).indexed)
            IkSongTableRow(
              key: ValueKey((platform, song.id, index)),
              song: song,
              index: index,
              playing: current == song,
              onPlay: () => widget.onPlay(song, songs),
              onMore: () => widget.onMore(song),
              onMoreWithContext: widget.onMoreWithContext == null
                  ? null
                  : (context) => widget.onMoreWithContext!(context, song),
            )
        else if (state.isLoading)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 16),
            child: LinearProgressIndicator(minHeight: 2),
          )
        else
          Row(
            children: [
              Expanded(child: Text(error ?? notice ?? '这个平台暂无新歌')),
              if (notice == null)
                TextButton(
                  onPressed: () =>
                      ref.read(newSongsProvider.notifier).refresh(),
                  child: const Text(IkRecommendationCatalogStrings.retry),
                ),
            ],
          ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 4,
          children: [
            TextButton.icon(
              key: const Key('ik-personal-daily-entry'),
              onPressed: () => open('/daily'),
              icon: const Icon(Icons.wb_sunny_outlined, size: 17),
              label: const Text(IkPersonalDailyStrings.title),
            ),
            TextButton.icon(
              onPressed: () => open('/toplists'),
              icon: const Icon(Icons.leaderboard_outlined, size: 17),
              label: const Text(IkStrings.toplists),
            ),
            TextButton(
              onPressed: () => open('/new-songs'),
              child: const Text('全部新歌'),
            ),
          ],
        ),
        const SizedBox(height: 16),
        IkDiscoveryRadios(onPlay: widget.onPlay, onMore: widget.onMore),
      ],
    );
  }
}

class _DiscoveryHero extends StatelessWidget {
  const _DiscoveryHero({required this.onExplore});
  final VoidCallback onExplore;
  @override
  Widget build(BuildContext context) => IkDiscoveryHero(
    title: IkAlignmentShellStrings.heroTitle,
    subtitle: IkWorkspaceStrings.explore,
    onExplore: onExplore,
  );
}

class IkDiscoveryHero extends ConsumerStatefulWidget {
  const IkDiscoveryHero({
    super.key,
    required this.title,
    required this.subtitle,
    required this.onExplore,
    this.daily = false,
    this.onPlaySelection,
    this.featured = false,
  });
  final VoidCallback? onPlaySelection;
  final bool daily, featured;
  final String title, subtitle;
  final VoidCallback onExplore;
  @override
  ConsumerState<IkDiscoveryHero> createState() => _DiscoveryHeroState();
}

class _DiscoveryHeroState extends ConsumerState<IkDiscoveryHero> {
  bool _loading = false;

  Future<void> _start() async {
    if (_loading) return;
    setState(() => _loading = true);
    try {
      List<Song> songs;
      if (widget.daily) {
        final result = Completer<PersonalDailyResult?>();
        final subscription = ref.listenManual(
          personalDailyProvider(PlatformType.netease),
          (_, state) {
            if (!state.isLoading && !result.isCompleted) {
              result.complete(state.result);
            }
          },
          fireImmediately: true,
        );
        final collection = await result.future.timeout(
          const Duration(seconds: 14),
          onTimeout: () => null,
        );
        subscription.close();
        songs = collection?.status == PersonalDailyStatus.success
            ? collection!.songs
            : const [];
      } else {
        var state = ref.read(newSongsProvider);
        if (state.songsByPlatform.isEmpty && !state.isLoading) {
          await ref.read(newSongsProvider.notifier).load();
          if (!mounted) return;
          state = ref.read(newSongsProvider);
        }
        songs = state.songsByPlatform.values.expand((group) => group).toList();
      }
      if (!mounted ||
          !TickerMode.valuesOf(context).enabled ||
          !(ModalRoute.isCurrentOf(context) ?? true)) {
        return;
      }
      if (songs.isEmpty) {
        widget.onExplore();
        return;
      }
      await ref
          .read(playerProvider.notifier)
          .playPlaylist(songs, startIndex: 0);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final accent = Theme.of(context).colorScheme.primary;
    final browse = widget.featured && widget.onPlaySelection == null;
    return IkPress(
      card: true,
      child: IkGlassSurface(
        blur: false,
        radius: 22,
        noise: false,
        child: Ink(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [
                const Color(0xff342266),
                const Color(0xff7b285e),
                Color.alphaBlend(Colors.black26, accent),
              ],
            ),
          ),
          child: InkWell(
            onTap: widget.onExplore,
            child: Stack(
              children: [
                const Positioned(
                  top: -22,
                  right: 18,
                  child: Icon(
                    Icons.graphic_eq_rounded,
                    size: 160,
                    color: Colors.white12,
                  ),
                ),
                Padding(
                  padding: !widget.featured
                      ? const EdgeInsets.fromLTRB(20, 58, 18, 20)
                      : const EdgeInsets.symmetric(
                          horizontal: 20,
                          vertical: 26,
                        ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              widget.title,
                              style: Theme.of(context).textTheme.headlineMedium
                                  ?.copyWith(color: Colors.white, fontSize: 26),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              widget.subtitle,
                              style: const TextStyle(color: Colors.white),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 12),
                      IkGlassCapsule(
                        blur: false,
                        color: Colors.white24,
                        child: IconButton(
                          tooltip: browse ? '查看新歌' : '立即播放',
                          onPressed: _loading
                              ? null
                              : browse
                              ? widget.onExplore
                              : widget.onPlaySelection ?? _start,
                          icon: _loading
                              ? const SizedBox.square(
                                  dimension: 22,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: Colors.white,
                                  ),
                                )
                              : Icon(
                                  browse
                                      ? Icons.chevron_right_rounded
                                      : Icons.play_arrow_rounded,
                                  color: Colors.white,
                                  size: 30,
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
      ),
    );
  }
}

class IkDiscoveryRadios extends ConsumerWidget {
  const IkDiscoveryRadios({
    super.key,
    required this.onPlay,
    required this.onMore,
  });
  final void Function(Song, List<Song>) onPlay;
  final ValueChanged<Song> onMore;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final mobile = IkMobileScope.of(context)?.refinedPages == true;
    return _RadioList(
      stations: ref.watch(ikDiscoveryRadiosProvider),
      mobile: mobile,
      retry: () => ref.invalidate(ikDiscoveryRadiosProvider),
      onOpen: (station) => mobile
          ? showModalBottomSheet<void>(
              context: context,
              useRootNavigator: true,
              useSafeArea: true,
              isScrollControlled: true,
              showDragHandle: true,
              builder: (context) => SizedBox(
                height: MediaQuery.sizeOf(context).height * .8,
                child: _RadioPrograms(
                  station: station,
                  onPlay: onPlay,
                  onMore: onMore,
                  mobile: true,
                ),
              ),
            )
          : showDialog<void>(
              context: context,
              builder: (context) => _RadioPrograms(
                station: station,
                onPlay: onPlay,
                onMore: onMore,
              ),
            ),
    );
  }
}

class _RadioList extends StatefulWidget {
  const _RadioList({
    required this.stations,
    required this.mobile,
    required this.retry,
    required this.onOpen,
  });
  final AsyncValue<List<IkRadioStation>> stations;
  final bool mobile;
  final VoidCallback retry;
  final ValueChanged<IkRadioStation> onOpen;

  @override
  State<_RadioList> createState() => _RadioListState();
}

class _RadioListState extends State<_RadioList> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final radios = widget.stations;
    final mobile = widget.mobile;
    return LayoutBuilder(
      builder: (context, constraints) {
        final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
        final columns = constraints.maxWidth >= 840 * scale
            ? 3
            : constraints.maxWidth >= (mobile ? 328 : 490) * scale
            ? 2
            : 1;
        final visibleCount = columns == 1 ? 3 : 6;
        final total = radios.asData?.value.length ?? 0;
        final gap = mobile ? 8.0 : 12.0;
        final width = (constraints.maxWidth - gap * (columns - 1)) / columns;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 8,
              children: [
                Text(
                  IkRecommendationCatalogStrings.radios,
                  style: Theme.of(context).textTheme.titleMedium
                      ?.copyWith(fontSize: 18, fontWeight: FontWeight.w700),
                ),
                if (total > visibleCount)
                  TextButton.icon(
                    key: const ValueKey('ik-discovery-radio-expand'),
                    onPressed: () => setState(() => _expanded = !_expanded),
                    iconAlignment: IconAlignment.end,
                    icon: Icon(
                      _expanded ? Icons.expand_less : Icons.expand_more,
                      size: 18,
                    ),
                    label: Text(
                      _expanded
                          ? IkRecommendationCatalogStrings.collapse
                          : IkRecommendationCatalogStrings.allRadios,
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 6),
            radios.when(
              loading: () => const LinearProgressIndicator(minHeight: 2),
              error: (_, _) => Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  onPressed: widget.retry,
                  icon: const Icon(Icons.refresh, size: 16),
                  label: const Text(
                    IkRecommendationCatalogStrings.radioLoadFailed,
                  ),
                ),
              ),
              data: (stations) => stations.isEmpty
                  ? const Text(IkRecommendationCatalogStrings.noRadios)
                  : Wrap(
                      key: mobile
                          ? const ValueKey('ik-mobile-radio-list')
                          : null,
                      spacing: gap,
                      runSpacing: 6,
                      children: [
                        for (final station
                            in _expanded
                                ? stations
                                : stations.take(visibleCount))
                          SizedBox(
                            width: width,
                            child: _stationCard(
                              context,
                              station,
                              mobile: mobile,
                              compact: mobile && columns > 1,
                            ),
                          ),
                      ],
                    ),
            ),
          ],
        );
      },
    );
  }

  Widget _stationCard(
    BuildContext context,
    IkRadioStation station, {
    required bool mobile,
    required bool compact,
  }) => Material(
    color: Theme.of(context).colorScheme.surfaceContainerLow,
    borderRadius: BorderRadius.circular(16),
    child: InkWell(
      key: ValueKey('ik-discovery-radio-${station.id}'),
      borderRadius: BorderRadius.circular(16),
      onTap: () => widget.onOpen(station),
      child: Padding(
        padding: EdgeInsets.symmetric(
          horizontal: compact ? 8 : 10,
          vertical: 5,
        ),
        child: Row(
          children: [
            IkArtworkCard(
              compact: true,
              child: VideoCover(
                url: station.cover,
                size: compact
                    ? 38
                    : mobile
                    ? 42
                    : 48,
                radius: 16,
                neteaseImageCompatibility: true,
              ),
            ),
            SizedBox(width: compact ? 8 : 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  ConstrainedBox(
                    constraints: BoxConstraints(
                      minHeight: compact
                          ? 2 * 1.3 * MediaQuery.textScalerOf(context).scale(14)
                          : 0,
                    ),
                    child: Text(
                      station.name,
                      maxLines: mobile ? 2 : 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 14,
                        height: 1.3,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    station.category.isEmpty
                        ? IkRecommendationCatalogStrings.neteaseRadio
                        : station.category,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12,
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            if (!compact) ...[
              const SizedBox(width: 8),
              Icon(
                Icons.chevron_right_rounded,
                size: 18,
                color: Theme.of(context).colorScheme.outline,
              ),
            ],
          ],
        ),
      ),
    ),
  );
}

class _RadioPrograms extends ConsumerWidget {
  const _RadioPrograms({
    required this.station,
    required this.onPlay,
    required this.onMore,
    this.mobile = false,
  });
  final IkRadioStation station;
  final void Function(Song, List<Song>) onPlay;
  final ValueChanged<Song> onMore;
  final bool mobile;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final provider = ikRadioProgramsProvider(station);
    final current = ref.watch(
      playerProvider.select((state) => state.currentSong),
    );
    final title = Row(
      children: [
        Expanded(
          child: Text(
            station.name,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
        ),
        IconButton(
          tooltip: IkStrings.close,
          onPressed: () => Navigator.pop(context),
          icon: const Icon(Icons.close),
        ),
      ],
    );
    final content = ref
        .watch(provider)
        .when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (_, _) => Center(
            child: TextButton(
              onPressed: () => ref.invalidate(provider),
              child: const Text(
                IkRecommendationCatalogStrings.programLoadFailed,
              ),
            ),
          ),
          data: (songs) => songs.isEmpty
              ? const Center(
                  child: Text(IkRecommendationCatalogStrings.noPrograms),
                )
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      IkRecommendationCatalogStrings.recentPrograms(
                        songs.length,
                      ),
                    ),
                    Expanded(
                      child: IkFilterableTrackList(
                        songs: songs,
                        builder: (matches) => ListView.builder(
                          itemCount: matches?.length ?? songs.length,
                          itemBuilder: (context, index) {
                            final original = matches?[index] ?? index;
                            final song = songs[original];
                            return IkSongTableRow(
                              song: song,
                              index: original,
                              playing: song == current,
                              onPlay: () => onPlay(song, songs),
                              onMore: () => onMore(song),
                            );
                          },
                        ),
                      ),
                    ),
                  ],
                ),
        );
    if (mobile) {
      return SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
          child: Column(
            children: [
              title,
              const SizedBox(height: 8),
              Expanded(child: content),
            ],
          ),
        ),
      );
    }
    return AlertDialog(
      title: title,
      content: SizedBox(width: 680, height: 390, child: content),
    );
  }
}

class _ContinueCard extends StatelessWidget {
  const _ContinueCard({
    required this.song,
    required this.playing,
    required this.onOpen,
    required this.onToggle,
  });
  final Song song;
  final bool playing;
  final VoidCallback onOpen;
  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Material(
      color: colors.surface,
      borderRadius: BorderRadius.circular(11),
      child: InkWell(
        onTap: onOpen,
        borderRadius: BorderRadius.circular(11),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            children: [
              VideoCover(url: song.coverUrl, size: 48, radius: 8),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      IkStrings.continuePlaying,
                      style: TextStyle(
                        fontSize: 12,
                        color: VideoTheme.textAccent(context),
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      song.name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 13,
                        height: 1.4,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    Text(
                      song.artistNames,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12,
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              IconButton(
                tooltip: playing ? VideoStrings.pause : VideoStrings.play,
                onPressed: onToggle,
                icon: Icon(
                  playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _DiscoverySongGrid extends StatelessWidget {
  const _DiscoverySongGrid({
    required this.songs,
    required this.onPlay,
    required this.onMore,
    this.onMoreWithContext,
    this.fullList = false,
  });
  final List<Song> songs;
  final void Function(Song, List<Song>) onPlay;
  final ValueChanged<Song> onMore;
  final void Function(BuildContext, Song)? onMoreWithContext;
  final bool fullList;

  @override
  Widget build(BuildContext context) {
    final scale = MediaQuery.textScalerOf(context).scale(13) / 13;
    return SliverPadding(
      padding: const EdgeInsets.fromLTRB(24, 12, 24, 8),
      sliver: SliverLayoutBuilder(
        builder: (context, constraints) {
          const gap = 20.0;
          final columns =
              ((constraints.crossAxisExtent + gap) / (164 * scale + gap))
                  .floor()
                  .clamp(1, 4);
          final width =
              (constraints.crossAxisExtent - gap * (columns - 1)) / columns;
          final coverHeight = width / 1.15;
          return SliverGrid.builder(
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: columns,
              crossAxisSpacing: gap,
              mainAxisSpacing: 20,
              mainAxisExtent: coverHeight + 66 * scale + 22,
            ),
            itemCount: fullList ? songs.length : songs.length.clamp(0, 6),
            itemBuilder: (context, index) {
              final song = songs[index];
              final identity = '${song.platform.name}-$index';
              final colors = Theme.of(context).colorScheme;
              return Material(
                key: ValueKey('ik-discovery-song-$identity'),
                color: Colors.transparent,
                borderRadius: BorderRadius.circular(11),
                child: InkWell(
                  borderRadius: BorderRadius.circular(11),
                  onTap: () => onPlay(song, songs),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SizedBox(
                        key: ValueKey('ik-discovery-cover-$identity'),
                        width: width,
                        height: coverHeight,
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(11),
                          child: FittedBox(
                            fit: BoxFit.cover,
                            child: VideoCover(
                              url: song.coverUrl,
                              size: width,
                              radius: 0,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 10),
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  song.name,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontSize: 13,
                                    height: 1.4,
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  song.artistNames,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 12,
                                    height: 1.5,
                                    color: colors.onSurfaceVariant,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Builder(
                            builder: (buttonContext) => IconButton(
                              key: ValueKey('ik-discovery-more-$identity'),
                              tooltip: IkStrings.more,
                              onPressed: () => onMoreWithContext == null
                                  ? onMore(song)
                                  : onMoreWithContext!(buttonContext, song),
                              constraints: const BoxConstraints(
                                minWidth: 32,
                                minHeight: 40,
                              ),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 4,
                                vertical: 8,
                              ),
                              icon: const Icon(
                                Icons.more_horiz_rounded,
                                size: 18,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              );
            },
          );
        },
      ),
    );
  }
}
