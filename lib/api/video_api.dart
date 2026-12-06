import 'dart:convert';

import 'package:http/http.dart' as http;

import '../auth/sso_client.dart';
import '../models/video_models.dart';

class UnauthorizedException implements Exception {
  const UnauthorizedException();
}

class VideoApi {
  VideoApi({required SsoClient sso, http.Client? httpClient})
      : this._(sso, httpClient ?? http.Client());

  VideoApi._(this._sso, this._http);

  final SsoClient _sso;
  final http.Client _http;
  final Map<String, (DateTime, double)> _watchReported = {};

  Map<String, String> get authHeaders => _sso.authHeaders();

  Future<Map<String, dynamic>> _getJson(String path) async {
    final uri = Uri.parse(path.startsWith('http') ? path : '$kMediaOrigin$path');
    final r = await _http.get(uri, headers: _sso.authHeaders());
    if (r.statusCode == 401) throw const UnauthorizedException();
    if (r.statusCode >= 400) {
      throw Exception('HTTP ${r.statusCode}: ${r.body}');
    }
    return jsonDecode(r.body) as Map<String, dynamic>;
  }

  Future<Map<String, dynamic>> _postJson(String path, Map<String, dynamic> body) async {
    final uri = Uri.parse(path.startsWith('http') ? path : '$kMediaOrigin$path');
    final r = await _http.post(
      uri,
      headers: _sso.authHeaders({'Content-Type': 'application/json'}),
      body: jsonEncode(body),
    );
    if (r.statusCode == 401) throw const UnauthorizedException();
    if (r.statusCode >= 400) {
      throw Exception('HTTP ${r.statusCode}: ${r.body}');
    }
    return jsonDecode(r.body) as Map<String, dynamic>;
  }

  Future<List<VideoItem>> feed({String query = ''}) async {
    final q = query.trim().isEmpty ? '' : '?q=${Uri.encodeQueryComponent(query.trim())}';
    final d = await _getJson('/app/api/feed$q');
    final items = (d['items'] as List? ?? const []).whereType<Map<String, dynamic>>().map(VideoItem.fromJson);
    return items.where((v) => v.isPlayableVideo).toList();
  }

  Future<List<VideoItem>> feedMore() async {
    final d = await _postJson('/app/api/feed/more', const {});
    final items = (d['items'] as List? ?? const []).whereType<Map<String, dynamic>>().map(VideoItem.fromJson);
    return items.where((v) => v.isPlayableVideo).toList();
  }

  Future<List<VideoItem>> subscriptions({bool refresh = false}) async {
    if (refresh) {
      await _postJson('/app/api/feed/aggregated/refresh', const {});
    }
    final d = await _getJson('/app/api/feed/aggregated?limit=80');
    final items = (d['items'] as List? ?? const []).whereType<Map<String, dynamic>>().map(VideoItem.fromJson);
    return items.where((v) => v.isPlayableVideo).toList();
  }

  Future<List<VideoItem>> continueWatching() async {
    final d = await _getJson('/app/api/video/progress');
    final items = (d['items'] as List? ?? const []).whereType<Map<String, dynamic>>().map(VideoItem.fromJson);
    return items.where((v) => v.isPlayableVideo).toList();
  }

  Future<ResolvedVideo> resolveVideo(String id, {int height = 1080}) async {
    final d = await _getJson('/app/api/youtube/resolve?id=$id&height=$height');
    return ResolvedVideo.fromJson(id, d);
  }

  Future<List<SponsorSegment>> sponsorSegments(String id) async {
    try {
      final d = await _getJson('/app/api/youtube/segments?id=$id&categories=sponsor,intro,outro,selfpromo');
      return (d['segments'] as List? ?? const [])
          .whereType<Map<String, dynamic>>()
          .map(SponsorSegment.fromJson)
          .toList();
    } catch (_) {
      return const [];
    }
  }

  Future<String?> rating(String id) async {
    try {
      final d = await _getJson('/app/api/youtube/rating?videoId=$id');
      return d['rating']?.toString();
    } catch (_) {
      return null;
    }
  }

  Future<String?> setRating(String id, String rating) async {
    final d = await _postJson('/app/api/youtube/rating', {'videoId': id, 'rating': rating});
    return d['rating']?.toString();
  }

  Future<List<CommentItem>> comments(String id) async {
    final d = await _getJson('/app/api/youtube/comments?id=$id');
    return (d['comments'] as List? ?? const [])
        .whereType<Map<String, dynamic>>()
        .map(CommentItem.fromJson)
        .toList();
  }

  Future<void> postComment(String videoId, String text) async {
    await _postJson('/app/api/youtube/comment', {'videoId': videoId, 'text': text.trim()});
  }

  bool shouldReportWatch(String videoId, double positionSec, double durationSec, {String state = 'playing', bool isFinal = false, DateTime? now}) {
    if (videoId.length != 11) return false;
    final t = now ?? DateTime.now();
    final prev = _watchReported[videoId];
    bool trigger = false;
    if (prev == null) {
      trigger = positionSec >= 2.0 || isFinal;
    } else if (isFinal || (state == 'paused' && positionSec - prev.$2 >= 2.0)) {
      trigger = true;
    } else if (t.difference(prev.$1).inSeconds >= 20 && positionSec - prev.$2 >= 2.0) {
      trigger = true;
    }
    if (trigger) _watchReported[videoId] = (t, positionSec);
    return trigger;
  }

  /// Persists progress to noemt-video AND reports real playback/watchtime to YouTube
  /// so recommendations on the YouTube account stay fresh.
  Future<void> reportWatchProgress(
    VideoItem item, {
    required double positionSec,
    required double durationSec,
    String state = 'playing',
    bool isFinal = false,
  }) async {
    final finished = isFinal || (durationSec > 0 && positionSec >= durationSec * 0.9);
    try {
      await _postJson('/app/api/video/progress', {
        'videoId': item.id,
        'title': item.title,
        'channel': item.channel,
        'thumbnail': item.bestThumbnail,
        'positionSec': positionSec,
        'durationSec': durationSec,
        'state': state,
        'final': finished,
      });
    } catch (_) {}

    if (shouldReportWatch(item.id, positionSec, durationSec, state: state, isFinal: finished)) {
      try {
        await _postJson('/app/api/youtube/watch-history', {
          'videoId': item.id,
          'positionSec': positionSec,
          'durationSec': durationSec,
          'state': state,
          'final': finished,
        });
      } catch (_) {}
    }
  }

  Future<List<TvTarget>> tvDevices() async {
    final d = await _getJson('/api/tv-launcher/mine');
    return (d['devices'] as List? ?? const [])
        .whereType<Map<String, dynamic>>()
        .map(TvTarget.fromJson)
        .toList();
  }

  Future<void> sendVideoToTv(String deviceId, String videoId) async {
    await _postJson('/api/tv-launcher/remote/input', {
      'device': deviceId,
      'action': 'video',
      'value': videoId,
    });
  }
}
