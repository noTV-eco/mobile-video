import 'dart:convert';

import 'package:http/http.dart' as http;

import '../auth/sso_client.dart';
import '../models/video_models.dart';

class UnauthorizedException implements Exception {
  const UnauthorizedException();
}

class ApiException implements Exception {
  const ApiException(this.statusCode, this.message);

  final int statusCode;
  final String message;

  @override
  String toString() => message;
}

class VideoApi {
  VideoApi({required SsoClient sso, http.Client? httpClient})
      : this._(sso, httpClient ?? http.Client());

  VideoApi._(this._sso, this._http);

  final SsoClient _sso;
  final http.Client _http;
  int _lastSentAt = 0;
  final Map<String, (DateTime, double)> _watchReported = {};

  Map<String, String> get authHeaders => _sso.authHeaders();

  /// Returns auth headers only for HTTPS noemt.dev URLs so cookies never leak to third parties.
  Map<String, String> trustedHeadersFor(String url) =>
      isTrustedPlaybackUrl(url) ? _sso.authHeaders() : const <String, String>{};

  static String _extractErrorMessage(http.Response r) {
    try {
      final decoded = jsonDecode(r.body);
      if (decoded is Map<String, dynamic>) {
        final msg = (decoded['detail'] ?? decoded['error'] ?? decoded['message'])?.toString().trim();
        if (msg != null && msg.isNotEmpty) return msg;
      }
    } catch (_) {}
    return 'HTTP ${r.statusCode}';
  }

  Future<Map<String, dynamic>> _getJson(
    String path, {
    Duration timeout = const Duration(seconds: 45),
  }) async {
    final uri = Uri.parse(path.startsWith('http') ? path : '$kMediaOrigin$path');
    final r = await _http.get(uri, headers: _sso.authHeaders()).timeout(timeout);
    if (r.statusCode == 401) throw const UnauthorizedException();
    if (r.statusCode >= 400) {
      throw ApiException(r.statusCode, _extractErrorMessage(r));
    }
    return jsonDecode(r.body) as Map<String, dynamic>;
  }

  Future<Map<String, dynamic>> _postJson(
    String path,
    Map<String, dynamic> body, {
    Duration timeout = const Duration(seconds: 45),
  }) async {
    final uri = Uri.parse(path.startsWith('http') ? path : '$kMediaOrigin$path');
    final r = await _http
        .post(
          uri,
          headers: _sso.mutatingMediaHeaders({'Content-Type': 'application/json'}),
          body: jsonEncode(body),
        )
        .timeout(timeout);
    if (r.statusCode == 401) throw const UnauthorizedException();
    if (r.statusCode >= 400) {
      throw ApiException(r.statusCode, _extractErrorMessage(r));
    }
    if (r.body.trim().isEmpty) return const {'ok': true};
    return jsonDecode(r.body) as Map<String, dynamic>;
  }

  Future<Map<String, dynamic>> _deleteJson(
    String path, {
    Duration timeout = const Duration(seconds: 30),
  }) async {
    final uri = Uri.parse(path.startsWith('http') ? path : '$kMediaOrigin$path');
    final r = await _http
        .delete(uri, headers: _sso.mutatingMediaHeaders())
        .timeout(timeout);
    if (r.statusCode == 401) throw const UnauthorizedException();
    if (r.statusCode >= 400) {
      throw ApiException(r.statusCode, _extractErrorMessage(r));
    }
    if (r.body.trim().isEmpty) return const {'ok': true};
    return jsonDecode(r.body) as Map<String, dynamic>;
  }

  Future<List<VideoItem>> feed({String query = '', bool refresh = false}) async {
    final params = <String>[];
    if (query.trim().isNotEmpty) {
      params.add('q=${Uri.encodeQueryComponent(query.trim())}');
    }
    if (refresh) {
      params.add('refresh=1');
    }
    final qs = params.isEmpty ? '' : '?${params.join('&')}';
    final d = await _getJson('/app/api/feed$qs');
    final items = (d['items'] as List? ?? const [])
        .whereType<Map<String, dynamic>>()
        .map(VideoItem.fromJson);
    return items.where((v) => v.isPlayableVideo).toList();
  }

  Future<List<VideoItem>> feedMore() async {
    final d = await _postJson('/app/api/feed/more', const {});
    final items = (d['items'] as List? ?? const [])
        .whereType<Map<String, dynamic>>()
        .map(VideoItem.fromJson);
    return items.where((v) => v.isPlayableVideo).toList();
  }

  Future<List<VideoItem>> subscriptions({bool refresh = false}) async {
    if (refresh) {
      await _postJson('/app/api/feed/aggregated/refresh', const {}, timeout: const Duration(seconds: 60));
    }
    final d = await _getJson('/app/api/feed/aggregated?limit=80');
    final items = (d['items'] as List? ?? const [])
        .whereType<Map<String, dynamic>>()
        .map(VideoItem.fromJson);
    return items.where((v) => v.isPlayableVideo).toList();
  }

  Future<List<VideoItem>> continueWatching() async {
    final d = await _getJson('/app/api/video/progress');
    final items = (d['items'] as List? ?? const [])
        .whereType<Map<String, dynamic>>()
        .map(VideoItem.fromJson);
    return items.where((v) => v.isPlayableVideo).toList();
  }

  Future<void> removeContinueWatching(String videoId) async {
    await _deleteJson('/app/api/video/progress/${Uri.encodeComponent(videoId)}');
  }

  Future<ResolvedVideo> resolveVideo(
    String id, {
    int height = 1080,
    bool refresh = false,
  }) async {
    final safeHeight = height.clamp(144, 1080);
    final refreshParam = refresh ? '&refresh=1' : '';
    final d = await _getJson(
      '/app/api/youtube/resolve?id=${Uri.encodeQueryComponent(id)}&height=$safeHeight$refreshParam',
      timeout: const Duration(seconds: 65),
    );
    return ResolvedVideo.fromJson(id, d);
  }

  /// Fetches cached auto-subtitles or YouTube transcript. Returns `null` when unavailable (HTTP 404).
  Future<AutoSubtitlesResult?> transcript(String videoId, {String language = ''}) async {
    final langParam = language.trim().isNotEmpty
        ? '&language=${Uri.encodeQueryComponent(language.trim())}'
        : '';
    try {
      final d = await _getJson(
        '/app/api/youtube/transcript?videoId=${Uri.encodeQueryComponent(videoId)}$langParam',
        timeout: const Duration(seconds: 35),
      );
      return AutoSubtitlesResult.fromJson(videoId, d);
    } on ApiException catch (e) {
      if (e.statusCode == 404) return null;
      rethrow;
    }
  }

  /// Triggers on-demand Whisper transcription & optional AI chaptering.
  Future<AutoSubtitlesResult> generateAutoSubtitles(
    String videoId, {
    String language = '',
    bool force = false,
  }) async {
    final payload = <String, dynamic>{
      'videoId': videoId,
      'force': force,
      if (language.trim().isNotEmpty) 'language': language.trim(),
    };
    final d = await _postJson(
      '/app/api/youtube/auto-subtitles',
      payload,
      timeout: const Duration(seconds: 185),
    );
    return AutoSubtitlesResult.fromJson(videoId, d);
  }

  Future<List<SponsorSegment>> sponsorSegments(String id) async {
    try {
      final d = await _getJson(
        '/app/api/youtube/segments?id=${Uri.encodeQueryComponent(id)}&categories=sponsor,intro,outro,selfpromo',
        timeout: const Duration(seconds: 15),
      );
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
      final d = await _getJson(
        '/app/api/youtube/rating?videoId=${Uri.encodeQueryComponent(id)}',
        timeout: const Duration(seconds: 25),
      );
      return d['rating']?.toString();
    } catch (_) {
      return null;
    }
  }

  Future<String?> setRating(String id, String rating) async {
    final d = await _postJson(
      '/app/api/youtube/rating',
      {'videoId': id, 'rating': rating},
      timeout: const Duration(seconds: 65),
    );
    return d['rating']?.toString();
  }

  Future<List<CommentItem>> comments(
    String id, {
    String sort = 'top',
    int limit = 20,
    bool refresh = false,
  }) async {
    final safeSort = sort == 'new' ? 'new' : 'top';
    final safeLimit = limit.clamp(20, 100);
    final refreshParam = refresh ? '&refresh=1' : '';
    final d = await _getJson(
      '/app/api/youtube/comments?id=${Uri.encodeQueryComponent(id)}&sort=$safeSort&limit=$safeLimit$refreshParam',
      timeout: const Duration(seconds: 55),
    );
    return (d['comments'] as List? ?? const [])
        .whereType<Map<String, dynamic>>()
        .map(CommentItem.fromJson)
        .toList();
  }

  Future<void> postComment(String videoId, String text, {String? parentId}) async {
    final body = <String, dynamic>{
      'videoId': videoId,
      'text': text.trim(),
      if (parentId != null && parentId.isNotEmpty) 'parentId': parentId,
    };
    await _postJson('/app/api/youtube/comment', body, timeout: const Duration(seconds: 65));
  }

  bool shouldReportWatch(
    String videoId,
    double positionSec,
    double durationSec, {
    String state = 'playing',
    bool isFinal = false,
    DateTime? now,
  }) {
    if (!isValidVideoId(videoId)) return false;
    final t = now ?? DateTime.now();
    final prev = _watchReported[videoId];
    var trigger = false;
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

  // ---- noTV Continuity (/app/api/continuity/*) ----

  Future<bool> continuityHeartbeat({
    required String deviceId,
    required String deviceName,
    String kind = 'phone',
    ContinuitySnapshot? snapshot,
    bool play = false,
    bool stopped = false,
  }) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    _lastSentAt = now > _lastSentAt ? now : _lastSentAt + 1;
    final result = await _postJson('/app/api/continuity/heartbeat', {
      'mediaType': 'video',
      'sentAt': _lastSentAt,
      if (stopped && snapshot == null) 'stopped': true,
      if (play && snapshot != null && !snapshot.paused) 'intent': 'play',
      'deviceId': deviceId,
      'deviceName': deviceName,
      'kind': kind,
      'snapshot': snapshot?.toJson(),
    }, timeout: const Duration(seconds: 15));
    if (result['pending'] == true || result['stale'] == true) return !play;
    return result['granted'] != false;
  }

  Future<VideoSessions> continuitySessions({
    String deviceId = '',
  }) async {
    final qs = deviceId.isNotEmpty
        ? '?deviceId=${Uri.encodeQueryComponent(deviceId)}'
        : '';
    final d = await _getJson('/app/api/continuity/sessions$qs', timeout: const Duration(seconds: 15));
    final list = (d['sessions'] as List? ?? const [])
        .whereType<Map<String, dynamic>>()
        .map(ContinuitySession.fromJson)
        .toList();
    final serverTime = (d['serverTime'] as num?)?.toDouble() ?? 0.0;
    final playback = d['playback'];
    final raw = playback is Map ? playback['video'] : null;
    final video = raw is Map<String, dynamic> &&
            raw['mediaType'] == 'video' &&
            isValidVideoId(raw['itemId']?.toString() ?? '')
        ? ContinuitySnapshot.fromJson(raw)
        : null;
    return (
      sessions: list,
      serverTime: serverTime,
      video: video,
      hasPlayback: playback is Map && playback.containsKey('video'),
    );
  }

  Future<Map<String, dynamic>> continuityHandoff({
    required String targetDeviceId,
    required ContinuitySnapshot snapshot,
  }) async {
    final result = await _postJson('/app/api/continuity/handoff', {
      'targetDeviceId': targetDeviceId,
      'snapshot': snapshot.toJson(),
    }, timeout: const Duration(seconds: 32));
    if (result['ok'] != true) throw const ApiException(409, 'Handoff failed');
    return result;
  }

  Future<void> continuityQueueAdd({
    required String targetDeviceId,
    required ContinuityQueueItem item,
    String mode = 'later',
  }) async {
    await _postJson('/app/api/continuity/queue/add', {
      'targetDeviceId': targetDeviceId,
      'item': item.toJson(),
      'mode': mode == 'next' ? 'next' : 'later',
    }, timeout: const Duration(seconds: 15));
  }

  Future<void> continuityAck({
    required String handoffId,
    required String deviceId,
  }) async {
    final result = await _postJson('/app/api/continuity/ack', {
      'handoffId': handoffId,
      'deviceId': deviceId,
    }, timeout: const Duration(seconds: 10));
    if (result['ok'] != true) throw const ApiException(409, 'Handoff expired');
  }

  // ---- TV Launcher remote fallback (/api/tv-launcher/*) ----

  Future<List<TvTarget>> tvDevices() async {
    final d = await _getJson('/api/tv-launcher/mine', timeout: const Duration(seconds: 15));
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
    }, timeout: const Duration(seconds: 15));
  }
}
