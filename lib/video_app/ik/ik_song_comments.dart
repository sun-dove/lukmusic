import '../../l10n/ik_workspace_strings.dart';
import '../../l10n/ik_strings.dart';
import '../../l10n/ik_song_comment_strings.dart';
import '../../l10n/ik_recommendation_catalog_strings.dart';

import 'dart:async';

import 'ik_glass.dart';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../models/song.dart';
import '../data/song_comments.dart';
import '../data/video_catalog.dart';

final _totals = ValueNotifier(<Song, int>{});

class IkCommentBadge extends StatelessWidget {
  const IkCommentBadge({super.key, required this.song});
  final Song song;
  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: _totals,
    builder: (_, totals, child) {
      final total = totals[song];
      return total == null ? child! : Badge.count(count: total, child: child);
    },
    child: const IkSongCommentIcon(),
  );
}

class IkSongCommentIcon extends StatelessWidget {
  const IkSongCommentIcon({super.key, this.size = 24});

  final double size;

  @override
  Widget build(BuildContext context) {
    final theme = IconTheme.of(context);
    final color = theme.color ?? Theme.of(context).colorScheme.onSurface;
    return CustomPaint(
      size: Size.square(size),
      painter: _CommentBubble(
        color.withValues(alpha: color.a * (theme.opacity ?? 1)),
      ),
    );
  }
}

class _CommentBubble extends CustomPainter {
  const _CommentBubble(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 24, size.height / 24);
    final bubble = Path()
      ..moveTo(4, 2.5)
      ..lineTo(20, 2.5)
      ..quadraticBezierTo(22, 2.5, 22, 4.5)
      ..lineTo(22, 16)
      ..quadraticBezierTo(22, 18, 20, 18)
      ..lineTo(15.5, 18)
      ..lineTo(12, 21.5)
      ..lineTo(8.5, 18)
      ..lineTo(4, 18)
      ..quadraticBezierTo(2, 18, 2, 16)
      ..lineTo(2, 4.5)
      ..quadraticBezierTo(2, 2.5, 4, 2.5)
      ..close();
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeJoin = StrokeJoin.round
      ..strokeWidth = 2;
    canvas.drawPath(bubble, paint);
    paint.style = PaintingStyle.fill;
    for (final x in [7.5, 12.0, 16.5]) {
      canvas.drawCircle(Offset(x, 10.5), 1.05, paint);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_CommentBubble oldDelegate) => color != oldDelegate.color;
}

Future<void> showIkSongComments(
  BuildContext context,
  Song song, {
  bool mobile = false,
}) {
  if (mobile) {
    return showModalBottomSheet<void>(
      context: context,
      useRootNavigator: true,
      useSafeArea: true,
      isScrollControlled: true,
      showDragHandle: false,
      clipBehavior: Clip.antiAlias,
      constraints: const BoxConstraints(maxWidth: double.infinity),
      backgroundColor: Colors.transparent,
      elevation: 0,
      builder: (context) => IkGlassSurface(
        radius: 22,
        child: SafeArea(
          top: false,
          child: SizedBox(
            height: MediaQuery.sizeOf(context).height * .88,
            child: _SongCommentsPanel(song: song),
          ),
        ),
      ),
    );
  }
  return showIkGlassDrawer(
    context,
    label: IkStrings.close,
    child: _SongCommentsPanel(song: song),
  );
}

class _SongCommentsPanel extends ConsumerStatefulWidget {
  const _SongCommentsPanel({required this.song});

  final Song song;

  @override
  ConsumerState<_SongCommentsPanel> createState() => _SongCommentsPanelState();
}

class _SongCommentsPanelState extends ConsumerState<_SongCommentsPanel> {
  final _scroll = ScrollController();
  final _items = <SongComment>[];
  SongCommentSort _sort = SongCommentSort.hot;
  CancelToken? _request;
  VideoFailure? _failure;
  bool _loading = true;
  bool _loadingMore = false;
  bool _hasMore = false;
  int? _total;
  int _page = 0;
  int _generation = 0;
  String? _cursor;
  String? _notice;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  @override
  void dispose() {
    _generation++;
    _request?.cancel();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _load({bool more = false}) async {
    if (more && (_loading || _loadingMore || !_hasMore)) return;
    _request?.cancel();
    final token = CancelToken();
    _request = token;
    final generation = ++_generation;
    final page = more ? _page + 1 : 1;
    setState(() {
      _failure = null;
      _loading = !more;
      _loadingMore = more;
    });
    try {
      final result = await ref
          .read(songCommentsServiceProvider)
          .fetch(
            widget.song,
            sort: _sort,
            page: page,
            cursor: more ? _cursor : null,
            cancelToken: token,
          );
      if (!mounted || generation != _generation) return;
      setState(() {
        if (!more) _items.clear();
        final ids = _items.map((comment) => comment.id).toSet();
        for (final comment in result.items) {
          if (ids.add(comment.id)) _items.add(comment);
        }
        _page = page;
        _cursor = result.nextCursor;
        _hasMore = result.hasMore;
        _total = result.total;
        if (result.total case final count?) {
          final totals = {..._totals.value, widget.song: count};
          if (totals.length > 32) totals.remove(totals.keys.first);
          _totals.value = totals;
        }
        _notice = result.notice;
      });
    } catch (error) {
      if (!mounted || generation != _generation || token.isCancelled) return;
      setState(() => _failure = VideoFailure.from(error));
    } finally {
      if (mounted && generation == _generation) {
        setState(() {
          _loading = false;
          _loadingMore = false;
        });
      }
    }
  }

  void _select(SongCommentSort sort) {
    if (_sort == sort) return;
    setState(() {
      _sort = sort;
      _items.clear();
      _page = 0;
      _cursor = null;
      _total = null;
      _hasMore = false;
      _notice = null;
    });
    if (_scroll.hasClients) _scroll.jumpTo(0);
    unawaited(_load());
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Column(
      key: const ValueKey('ik-song-comments-panel'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 12, 8, 0),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  IkSongCommentStrings.title,
                  style: Theme.of(context).textTheme.titleLarge,
                ),
              ),
              IconButton(
                key: const ValueKey('ik-song-comments-close'),
                tooltip: IkStrings.close,
                onPressed: () => Navigator.pop(context),
                icon: const Icon(Icons.close_rounded),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: Text(
            '${widget.song.name} · ${widget.song.artistNames}',
            key: const ValueKey('ik-song-comments-song'),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 8),
          child: Text(
            IkSongCommentStrings.platformTotal(
              widget.song.platform.displayName,
              _total,
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 12, color: colors.onSurfaceVariant),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
          child: Row(
            children: [
              for (final sort in SongCommentSort.values)
                Padding(
                  padding: const EdgeInsets.only(right: 4),
                  child: TextButton(
                    key: ValueKey('ik-song-comments-${sort.name}'),
                    style: TextButton.styleFrom(
                      backgroundColor: _sort == sort
                          ? colors.primaryContainer
                          : Colors.transparent,
                      foregroundColor: _sort == sort
                          ? colors.onPrimaryContainer
                          : colors.onSurfaceVariant,
                      minimumSize: const Size(76, 44),
                    ),
                    onPressed: () => _select(sort),
                    child: Text(
                      sort == SongCommentSort.hot
                          ? IkSongCommentStrings.hot
                          : IkSongCommentStrings.latest,
                    ),
                  ),
                ),
            ],
          ),
        ),
        Divider(height: 1, color: colors.outlineVariant),
        Expanded(child: _body(context)),
      ],
    );
  }

  Widget _body(BuildContext context) {
    if (_loading) {
      return const Center(
        child: CircularProgressIndicator(
          key: ValueKey('ik-song-comments-loading'),
        ),
      );
    }
    if (_items.isEmpty) {
      return Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: _failure == null
              ? Text(
                  _sort == SongCommentSort.hot
                      ? IkSongCommentStrings.emptyHot
                      : IkSongCommentStrings.empty,
                  key: const ValueKey('ik-song-comments-empty'),
                )
              : _error(more: false),
        ),
      );
    }
    return Scrollbar(
      controller: _scroll,
      child: ListView.separated(
        key: const ValueKey('ik-song-comments-list'),
        controller: _scroll,
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 12),
        itemCount: _items.length + 1,
        separatorBuilder: (context, index) =>
            const Divider(height: 24, thickness: .5, indent: 42),
        itemBuilder: (context, index) {
          if (index < _items.length) {
            return _CommentItem(
              key: ValueKey('ik-song-comment-${_items[index].id}'),
              comment: _items[index],
            );
          }
          if (_loadingMore) {
            return const Center(
              child: Padding(
                padding: EdgeInsets.all(12),
                child: SizedBox.square(
                  dimension: 24,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
              ),
            );
          }
          if (_failure != null) return _error(more: true);
          if (!_hasMore) {
            return _notice == null
                ? const SizedBox(height: 8)
                : Text(
                    _notice!,
                    key: const ValueKey('ik-song-comments-notice'),
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 12,
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  );
          }
          return Center(
            child: TextButton(
              key: const ValueKey('ik-song-comments-load-more'),
              onPressed: () => _load(more: true),
              child: const Text(IkRecommendationCatalogStrings.loadMore),
            ),
          );
        },
      ),
    );
  }

  Widget _error({required bool more}) => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      Text(
        _failure!.message,
        key: const ValueKey('ik-song-comments-error'),
        textAlign: TextAlign.center,
      ),
      if (_failure!.canRetry) ...[
        const SizedBox(height: 8),
        TextButton.icon(
          key: const ValueKey('ik-song-comments-retry'),
          onPressed: () => _load(more: more),
          icon: const Icon(Icons.refresh_rounded),
          label: const Text(IkWorkspaceStrings.retry),
        ),
      ],
    ],
  );
}

class _CommentItem extends StatelessWidget {
  const _CommentItem({super.key, required this.comment});

  final SongComment comment;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final avatar = comment.avatarUrl;
    final date = comment.createdAt;
    final secondary = ikFigures.copyWith(
      fontSize: 12,
      color: colors.onSurfaceVariant,
    );
    final placeholder = Icon(
      Icons.person_outline_rounded,
      size: 22,
      color: colors.onSurfaceVariant,
    );
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ClipOval(
          child: SizedBox.square(
            dimension: 32,
            child: ColoredBox(
              color: colors.surfaceContainerHighest,
              child: avatar == null || avatar.isEmpty
                  ? placeholder
                  : Image.network(
                      avatar,
                      fit: BoxFit.cover,
                      excludeFromSemantics: true,
                      errorBuilder: (_, error, stack) => placeholder,
                    ),
            ),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                comment.nickname,
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 6),
              SelectableText(
                comment.content,
                style: const TextStyle(fontSize: 14, height: 1.5),
              ),
              if (comment.replies.isNotEmpty) ...[
                const SizedBox(height: 10),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: colors.surfaceContainerLow,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      for (final reply in comment.replies)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 3),
                          child: SelectableText(
                            '${reply.nickname}\n${reply.content}',
                            style: TextStyle(
                              fontSize: 12,
                              height: 1.4,
                              color: colors.onSurfaceVariant,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 8),
              Wrap(
                spacing: 14,
                runSpacing: 4,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  if (date != null)
                    Text(
                      DateFormat('yyyy-MM-dd HH:mm').format(date.toLocal()),
                      style: secondary,
                    ),
                  Semantics(
                    label: IkSongCommentStrings.likes(comment.likeCount),
                    child: ExcludeSemantics(
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.thumb_up_outlined,
                            size: 13,
                            color: colors.onSurfaceVariant,
                          ),
                          const SizedBox(width: 4),
                          Text('${comment.likeCount}', style: secondary),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }
}
