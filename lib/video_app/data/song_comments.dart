import '../../l10n/ik_song_comment_strings.dart';

import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/network/platform_http.dart';
import '../../models/platform_type.dart';
import '../../models/song.dart';
import '../../platform/kugou/kugou_api.dart';
import 'video_catalog.dart';
import 'video_kugou_catalog.dart';
import 'video_qq_playback_api.dart';

enum SongCommentSort { hot, latest }

class SongCommentReply {
  const SongCommentReply({required this.nickname, required this.content});

  final String nickname;
  final String content;
}

class SongComment {
  const SongComment({
    required this.id,
    required this.nickname,
    required this.content,
    this.avatarUrl,
    this.createdAt,
    this.likeCount = 0,
    this.replies = const [],
  });

  final String id;
  final String nickname;
  final String content;
  final String? avatarUrl;
  final DateTime? createdAt;
  final int likeCount;
  final List<SongCommentReply> replies;
}

class SongCommentsPage {
  const SongCommentsPage({
    required this.items,
    required this.hasMore,
    this.total,
    this.nextCursor,
    this.notice,
  });

  final List<SongComment> items;
  final int? total;
  final bool hasMore;
  final String? nextCursor;
  final String? notice;
}

final songCommentsServiceProvider = Provider<SongCommentsService>((ref) {
  final service = SongCommentsService();
  ref.onDispose(service.dispose);
  return service;
});

/// 评论使用独立匿名连接，歌曲归属始终取原平台及精确 ID。
class SongCommentsService {
  SongCommentsService({Dio? dio, this.qqSongId, this.kugouMixSongId})
    : _ownsDio = dio == null,
      _dio =
          dio ??
          createPlatformDio(
            label: IkSongCommentStrings.title,
            headers: {
              'User-Agent': 'Mozilla/5.0',
              'Referer': 'https://y.qq.com/',
            },
            maxRetries: 1,
          ) {
    _qq = VideoQqPlaybackApi(dio: _dio);
    _kugou = KugouApi(dio: _dio);
    _kugouCatalog = VideoKugouCatalog(api: _kugou);
  }

  final Dio _dio;
  final bool _ownsDio;
  final Future<int?> Function(String, CancelToken)? qqSongId;
  final Future<String?> Function(String, CancelToken)? kugouMixSongId;
  late final VideoQqPlaybackApi _qq;
  late final KugouApi _kugou;
  late final VideoKugouCatalog _kugouCatalog;

  Future<SongCommentsPage> fetch(
    Song song, {
    required SongCommentSort sort,
    int page = 1,
    int limit = 20,
    String? cursor,
    CancelToken? cancelToken,
  }) async {
    if (page < 1 || limit < 1) {
      throw ArgumentError(IkSongCommentStrings.invalidPagination);
    }
    final token = cancelToken ?? CancelToken();
    try {
      if (token.isCancelled) throw token.cancelError!;
      if (song.id.trim().isEmpty) {
        throw const VideoFailure(
          VideoFailureKind.unavailable,
          IkSongCommentStrings.missingSong,
        );
      }
      final result = switch (song.platform) {
        PlatformType.netease => await _netease(
          song.id,
          sort,
          page,
          limit,
          token,
        ),
        PlatformType.qq => await _qqComments(song.id, sort, page, limit, token),
        PlatformType.kugou => await _kugouComments(
          song.id,
          sort,
          page,
          limit,
          token,
        ),
        PlatformType.local => throw const VideoFailure(
          VideoFailureKind.unavailable,
          IkSongCommentStrings.localUnavailable,
        ),
      };
      if (token.isCancelled) throw token.cancelError!;
      return result;
    } on DioException catch (error) {
      if (error.response?.statusCode == 401 ||
          error.response?.statusCode == 403) {
        throw const VideoFailure(
          VideoFailureKind.permission,
          IkSongCommentStrings.permissionUnavailable,
        );
      }
      throw VideoFailure.from(error);
    } catch (error) {
      throw VideoFailure.from(error);
    }
  }

  Future<SongCommentsPage> _netease(
    String id,
    SongCommentSort sort,
    int page,
    int limit,
    CancelToken token,
  ) async {
    final hot = sort == SongCommentSort.hot;
    final response = await _dio.get(
      'https://music.163.com/api/v1/resource/'
      '${hot ? 'hotcomments' : 'comments'}/R_SO_4_${Uri.encodeComponent(id)}',
      queryParameters: {'limit': limit, 'offset': (page - 1) * limit},
      options: Options(headers: {'Referer': 'https://music.163.com/'}),
      cancelToken: token,
    );
    final payload = _responseMap(response.data);
    _checkCode(payload['code'], success: 200);
    final rows = _rows(payload[hot ? 'hotComments' : 'comments']);
    final total = _int(payload['total']);
    return SongCommentsPage(
      items: rows.map(_neteaseComment).toList(growable: false),
      total: total,
      hasMore:
          rows.isNotEmpty &&
          (_bool(payload[hot ? 'hasMore' : 'more']) ??
              (total == null ? rows.length >= limit : page * limit < total)),
    );
  }

  Future<int?> _resolveQqId(String id, CancelToken token) async {
    final numeric = int.tryParse(id);
    if (numeric != null) return numeric;
    if (qqSongId != null) return qqSongId!(id, token);
    final cached = _qq.metadata.lookup(id)?.songId;
    if (cached != null) return cached;
    final details = await _qq.withCancellation(
      token,
      () => _qq.ensureMetadata(id),
    );
    return details?.songId;
  }

  Future<SongCommentsPage> _qqComments(
    String id,
    SongCommentSort sort,
    int page,
    int limit,
    CancelToken token,
  ) async {
    const hotNotice = IkSongCommentStrings.hotFirstPageOnly;
    if (sort == SongCommentSort.hot && page > 1) {
      return const SongCommentsPage(
        items: [],
        hasMore: false,
        notice: hotNotice,
      );
    }
    final numericId = await _resolveQqId(id, token);
    if (token.isCancelled) throw token.cancelError!;
    if (numericId == null || numericId <= 0) {
      throw const VideoFailure(
        VideoFailureKind.unavailable,
        IkSongCommentStrings.qqUnavailable,
        canRetry: true,
      );
    }
    // QQ 超过 20 条时会退回 10 条，分页和结束判断须使用实际请求上限。
    final pageSize = limit.clamp(1, 20);
    final response = await _dio.get(
      'https://c.y.qq.com/base/fcgi-bin/fcg_global_comment_h5.fcg',
      queryParameters: {
        'biztype': 1,
        'topid': numericId,
        'cmd': 8,
        'pagenum': page - 1,
        'pagesize': pageSize,
        'format': 'json',
        'inCharset': 'utf8',
        'outCharset': 'utf-8',
        'platform': 'yqq.json',
        'needNewCode': 0,
      },
      options: Options(headers: {'Referer': 'https://y.qq.com/'}),
      cancelToken: token,
    );
    final payload = _responseMap(response.data);
    _checkCode(payload['code'], success: 0);
    final hot = sort == SongCommentSort.hot;
    final section = hot ? 'hot_comment' : 'comment';
    final data = _map(payload[section]);
    final emptyHot =
        hot && payload.containsKey(section) && payload[section] == null;
    final emptyList =
        data['commentlist'] == null && _int(data['commenttotal']) == 0;
    final rows = emptyHot || emptyList ? <Map>[] : _rows(data['commentlist']);
    final reportedTotal = _int(_map(payload['comment'])['commenttotal']);
    // 部分新歌返回真实评论但总数仍为零，不能据此隐藏后续页。
    final total = reportedTotal == 0 && rows.isNotEmpty ? null : reportedTotal;
    return SongCommentsPage(
      items: rows.map(_qqComment).toList(growable: false),
      total: total,
      hasMore:
          !hot &&
          rows.isNotEmpty &&
          (_bool(payload['morecomment']) ??
              (total == null
                  ? rows.length >= pageSize
                  : page * pageSize < total)),
      notice: hot ? hotNotice : null,
    );
  }

  Future<SongCommentsPage> _kugouComments(
    String hash,
    SongCommentSort sort,
    int page,
    int limit,
    CancelToken token,
  ) async {
    final mixSongId = kugouMixSongId != null
        ? await kugouMixSongId!(hash, token)
        : _text((await _kugouCatalog.musicInfo(hash, token))['albumAudioId']);
    if (token.isCancelled) throw token.cancelError!;
    if (mixSongId == null || (_int(mixSongId) ?? 0) <= 0) {
      throw const VideoFailure(
        VideoFailureKind.unavailable,
        IkSongCommentStrings.kugouUnavailable,
        canRetry: true,
      );
    }
    final payload = await _kugou.getSongComments(
      mixSongId,
      latest: sort == SongCommentSort.latest,
      page: page,
      limit: limit,
      cancelToken: token,
    );
    _checkCode(payload['status'], success: 1);
    final errorCode = _int(payload['err_code'] ?? payload['error_code']);
    if (errorCode != null && errorCode != 0) _checkCode(errorCode, success: 0);
    final rows = _rows(payload['list']);
    final total = _int(payload['count']);
    return SongCommentsPage(
      items: rows.map(_kugouComment).toList(growable: false),
      total: total,
      hasMore:
          rows.isNotEmpty &&
          (total == null ? rows.length >= limit : page * limit < total),
    );
  }

  static SongComment _neteaseComment(Map row) {
    final user = _map(row['user']);
    return SongComment(
      id: _requiredId(row['commentId']),
      nickname: _text(user['nickname']) ?? IkSongCommentStrings.anonymousUser,
      content: _content(row['content']),
      avatarUrl: _text(user['avatarUrl']),
      createdAt: _epoch(row['time']),
      likeCount: _int(row['likedCount']) ?? 0,
      replies: [
        for (final reply in _optionalRows(row['beReplied']))
          if (reply['content'] is String)
            SongCommentReply(
              nickname:
                  _text(_map(reply['user'])['nickname']) ??
                  IkSongCommentStrings.anonymousUser,
              content: _content(reply['content']),
            ),
      ],
    );
  }

  static SongComment _qqComment(Map row) => SongComment(
    id: _requiredId(row['commentid']),
    nickname:
        _text(row['nick'] ?? row['rootcommentnick']) ??
        IkSongCommentStrings.anonymousUser,
    content: _qqContent(row['rootcommentcontent']),
    avatarUrl: _text(row['avatarurl']),
    createdAt: _epoch(row['time'], seconds: true),
    likeCount: _int(row['praisenum']) ?? 0,
    replies: [
      for (final reply in _optionalRows(row['middlecommentcontent']))
        if ((reply['subcommentcontent'] ?? reply['content']) is String)
          SongCommentReply(
            nickname:
                _text(reply['replynick'] ?? reply['nick']) ??
                IkSongCommentStrings.anonymousUser,
            content: _qqContent(reply['subcommentcontent'] ?? reply['content']),
          ),
    ],
  );

  static SongComment _kugouComment(Map row) {
    final date = _text(row['addtime']);
    final likes = _map(row['like']);
    return SongComment(
      id: _requiredId(row['id']),
      nickname: _text(row['user_name']) ?? IkSongCommentStrings.anonymousUser,
      content: _content(row['content']),
      avatarUrl: _text(row['user_pic']),
      createdAt: date == null ? null : DateTime.tryParse('$date+08:00'),
      likeCount: _int(likes['count'] ?? likes['likenum']) ?? 0,
      replies: [
        if (_text(row['pcontent']) case final String content)
          SongCommentReply(
            nickname:
                _text(row['puser_name'] ?? row['pusername']) ??
                IkSongCommentStrings.anonymousUser,
            content: content,
          ),
      ],
    );
  }

  static VideoFailure get _invalid => const VideoFailure(
    VideoFailureKind.invalidResponse,
    IkSongCommentStrings.invalidResponse,
    canRetry: true,
  );

  static void _checkCode(Object? value, {required int success}) {
    final code = _int(value);
    if (code == null) throw _invalid;
    if (code == success) return;
    throw VideoFailure(
      code == 401 || code == 403
          ? VideoFailureKind.permission
          : VideoFailureKind.unavailable,
      IkSongCommentStrings.serviceUnavailable,
      canRetry: code != 401 && code != 403 && code != 404,
    );
  }

  static Map _responseMap(Object? value) {
    final decoded = value is String ? jsonDecode(value) : value;
    if (decoded is! Map) throw _invalid;
    return decoded;
  }

  static Map _map(Object? value) => value is Map ? value : const {};

  static List<Map> _rows(Object? value) {
    if (value is! List || value.any((item) => item is! Map)) throw _invalid;
    return value.cast<Map>();
  }

  static Iterable<Map> _optionalRows(Object? value) =>
      value is List ? value.whereType<Map>() : const [];

  static int? _int(Object? value) =>
      value is num ? value.toInt() : int.tryParse('$value');

  static bool? _bool(Object? value) => switch (value) {
    bool value => value,
    1 || '1' => true,
    0 || '0' => false,
    _ => null,
  };

  static String? _text(Object? value) {
    final text = value?.toString().trim();
    return text == null || text.isEmpty ? null : text;
  }

  static String _requiredId(Object? value) {
    final id = _text(value);
    if (id == null) throw _invalid;
    return id;
  }

  static String _content(Object? value) {
    if (value is! String) throw _invalid;
    return value;
  }

  static String _qqContent(Object? value) =>
      _content(value)
          .replaceAll(r'\r\n', '\n')
          .replaceAll(r'\n', '\n')
          .replaceAll(r'\r', '\n');

  static DateTime? _epoch(Object? value, {bool seconds = false}) {
    final timestamp = _int(value);
    if (timestamp == null || timestamp <= 0) return null;
    return DateTime.fromMillisecondsSinceEpoch(
      timestamp * (seconds ? 1000 : 1),
      isUtc: true,
    );
  }

  void dispose() {
    if (_ownsDio) _dio.close(force: true);
  }
}
