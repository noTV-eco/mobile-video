const String kMediaOrigin = 'https://media.noemt.dev';
const String kAccountOrigin = 'https://account.noemt.dev';

final RegExp _videoIdRe = RegExp(r'^[A-Za-z0-9_-]{11}$');

bool isValidVideoId(String id) => _videoIdRe.hasMatch(id);

String resolveMediaUrl(String raw) {
  if (raw.isEmpty) return '';
  if (raw.startsWith('http://') || raw.startsWith('https://')) return raw;
  return raw.startsWith('/') ? '$kMediaOrigin$raw' : '$kMediaOrigin/$raw';
}

/// Only send session credentials to HTTPS endpoints on the platform domain.
bool isTrustedPlaybackUrl(String url) {
  final uri = Uri.tryParse(url);
  if (uri == null || uri.scheme != 'https') return false;
  return uri.host == 'noemt.dev' || uri.host.endsWith('.noemt.dev');
}

class VideoItem {
  const VideoItem({
    required this.id,
    required this.title,
    this.channel = '',
    this.thumbnail = '',
    this.duration = '',
    this.views = '',
    this.published = '',
    this.kind = 'youtube',
    this.positionSec = 0,
    this.durationSec = 0,
    this.progress = 0,
    this.isShort = false,
  });

  final String id;
  final String title;
  final String channel;
  final String thumbnail;
  final String duration;
  final String views;
  final String published;
  final String kind;
  final double positionSec;
  final double durationSec;
  final double progress;
  final bool isShort;

  bool get isPlayableVideo =>
      isValidVideoId(id) && !id.startsWith('playlist:') && !kind.toLowerCase().contains('playlist');

  String get bestThumbnail {
    if (thumbnail.isNotEmpty) return resolveMediaUrl(thumbnail);
    if (isValidVideoId(id)) return 'https://i.ytimg.com/vi/$id/hqdefault.jpg';
    return '';
  }

  double get progressFraction {
    if (durationSec > 0 && positionSec > 0) {
      return (positionSec / durationSec).clamp(0.0, 1.0);
    }
    if (progress > 0) {
      return progress.clamp(0.0, 1.0);
    }
    return 0;
  }

  VideoItem copyWith({
    String? title,
    String? channel,
    String? thumbnail,
    String? duration,
    double? positionSec,
    double? durationSec,
  }) {
    return VideoItem(
      id: id,
      title: title ?? this.title,
      channel: channel ?? this.channel,
      thumbnail: thumbnail ?? this.thumbnail,
      duration: duration ?? this.duration,
      views: views,
      published: published,
      kind: kind,
      positionSec: positionSec ?? this.positionSec,
      durationSec: durationSec ?? this.durationSec,
      progress: progress,
      isShort: isShort,
    );
  }

  factory VideoItem.fromJson(Map<String, dynamic> j) {
    final id = (j['id'] ?? j['videoId'] ?? '').toString().trim();
    final rawDuration = j['duration'];
    final durationText = rawDuration is num
        ? _formatSecondsShort(rawDuration.toInt())
        : (rawDuration ?? '').toString();
    final durationSec = (j['durationSec'] as num?)?.toDouble() ??
        (rawDuration is num ? rawDuration.toDouble() : 0.0);
    return VideoItem(
      id: id,
      title: (j['title'] ?? '').toString(),
      channel: (j['channel'] ?? j['author'] ?? j['uploader'] ?? '').toString(),
      thumbnail: (j['thumbnail'] ?? '').toString(),
      duration: durationText,
      views: (j['views'] ?? '').toString(),
      published: (j['published'] ?? '').toString(),
      kind: (j['kind'] ?? 'youtube').toString(),
      positionSec: (j['positionSec'] as num?)?.toDouble() ?? 0,
      durationSec: durationSec,
      progress: (j['progress'] as num?)?.toDouble() ?? 0,
      isShort: j['isShort'] == true,
    );
  }
}

String _formatSecondsShort(int totalSec) {
  if (totalSec <= 0) return '';
  final h = totalSec ~/ 3600;
  final m = (totalSec % 3600) ~/ 60;
  final s = totalSec % 60;
  if (h > 0) {
    return '$h:${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}';
  }
  return '$m:${s.toString().padLeft(2, '0')}';
}

class VideoChapter {
  const VideoChapter({
    required this.title,
    required this.startSec,
    this.endSec,
  });

  final String title;
  final double startSec;
  final double? endSec;

  factory VideoChapter.fromJson(Map<String, dynamic> j) {
    final start = ((j['startSec'] ?? j['start']) as num?)?.toDouble() ?? 0.0;
    final end = ((j['endSec'] ?? j['end']) as num?)?.toDouble();
    return VideoChapter(
      title: (j['title'] ?? '').toString().trim(),
      startSec: start < 0 ? 0.0 : start,
      endSec: end,
    );
  }

  static int activeIndexAt(List<VideoChapter> chapters, double posSec) {
    if (chapters.isEmpty) return -1;
    var active = -1;
    for (var i = 0; i < chapters.length; i++) {
      if (posSec >= chapters[i].startSec - 0.1) {
        active = i;
      } else {
        break;
      }
    }
    return active;
  }

  static VideoChapter? activeAt(List<VideoChapter> chapters, double posSec) {
    final idx = activeIndexAt(chapters, posSec);
    return idx >= 0 ? chapters[idx] : null;
  }
}

class CaptionTrack {
  const CaptionTrack({
    required this.language,
    required this.name,
    this.automatic = false,
  });

  final String language;
  final String name;
  final bool automatic;

  factory CaptionTrack.fromJson(Map<String, dynamic> j) {
    final lang = (j['language'] ?? '').toString();
    return CaptionTrack(
      language: lang,
      name: (j['name'] ?? lang).toString(),
      automatic: j['automatic'] == true,
    );
  }
}

class TranscriptCue {
  const TranscriptCue({
    required this.start,
    required this.end,
    required this.text,
  });

  final double start;
  final double end;
  final String text;

  factory TranscriptCue.fromJson(Map<String, dynamic> j) {
    final s = (j['start'] as num?)?.toDouble() ?? 0.0;
    final e = (j['end'] as num?)?.toDouble() ?? (s + 0.5);
    return TranscriptCue(
      start: s < 0 ? 0.0 : s,
      end: e > s ? e : s + 0.5,
      text: (j['text'] ?? '').toString().trim(),
    );
  }

  static int activeIndexAt(List<TranscriptCue> cues, double posSec) {
    if (cues.isEmpty) return -1;
    // Binary search for the last cue starting at or before posSec.
    var lo = 0;
    var hi = cues.length - 1;
    var candidate = -1;
    while (lo <= hi) {
      final mid = (lo + hi) >> 1;
      if (cues[mid].start <= posSec + 0.05) {
        candidate = mid;
        lo = mid + 1;
      } else {
        hi = mid - 1;
      }
    }
    if (candidate >= 0 && posSec <= cues[candidate].end + 0.15) {
      return candidate;
    }
    return -1;
  }

  static TranscriptCue? activeAt(List<TranscriptCue> cues, double posSec) {
    final idx = activeIndexAt(cues, posSec);
    return idx >= 0 ? cues[idx] : null;
  }
}

class AutoSubtitlesResult {
  const AutoSubtitlesResult({
    required this.videoId,
    this.language = '',
    this.vttUrl = '',
    this.vtt = '',
    this.cues = const [],
    this.chapters = const [],
    this.tracks = const [],
    this.source = 'whisper',
    this.chaptersSource = 'none',
    this.automatic = false,
  });

  final String videoId;
  final String language;
  final String vttUrl;
  final String vtt;
  final List<TranscriptCue> cues;
  final List<VideoChapter> chapters;
  final List<CaptionTrack> tracks;
  final String source;
  final String chaptersSource;
  final bool automatic;

  String get resolvedVttUrl => resolveMediaUrl(vttUrl);
  bool get hasAiChapters => chaptersSource == 'llm' && chapters.isNotEmpty;

  factory AutoSubtitlesResult.fromJson(String fallbackId, Map<String, dynamic> j) {
    final rawCues = (j['cues'] as List?) ?? const [];
    final rawChapters = (j['chapters'] as List?) ?? const [];
    final rawTracks = (j['tracks'] as List?) ?? const [];
    return AutoSubtitlesResult(
      videoId: (j['videoId'] ?? j['id'] ?? fallbackId).toString(),
      language: (j['language'] ?? '').toString(),
      vttUrl: (j['vttUrl'] ?? '').toString(),
      vtt: (j['vtt'] ?? '').toString(),
      cues: rawCues
          .whereType<Map<String, dynamic>>()
          .map(TranscriptCue.fromJson)
          .where((c) => c.text.isNotEmpty)
          .toList(),
      chapters: rawChapters
          .whereType<Map<String, dynamic>>()
          .map(VideoChapter.fromJson)
          .where((c) => c.title.isNotEmpty)
          .toList(),
      tracks: rawTracks
          .whereType<Map<String, dynamic>>()
          .map(CaptionTrack.fromJson)
          .where((t) => t.language.isNotEmpty)
          .toList(),
      source: (j['source'] ?? 'whisper').toString(),
      chaptersSource: (j['chaptersSource'] ?? 'none').toString(),
      automatic: j['automatic'] == true || j['autoGenerated'] == true,
    );
  }
}

// A master playlist carries its own audio. The original source pair remains
// available for manual quality selection and devices that cannot play fMP4 HLS.
class PlaybackSource {
  const PlaybackSource({
    required this.url,
    this.audioUrl = '',
    this.hls = false,
    this.adaptive = false,
  });

  final String url;
  final String audioUrl;
  final bool hls;
  final bool adaptive;
  bool get separateAudio => audioUrl.isNotEmpty;
}

final _masterPath = RegExp(r'^/app/api/youtube/hls/[A-Za-z0-9_-]+[.]m3u8$');

class ResolvedVideo {
  const ResolvedVideo({
    required this.id,
    required this.videoUrl,
    this.audioUrl = '',
    this.adaptiveUrl = '',
    this.transport = 'progressive',
    this.title = '',
    this.channel = '',
    this.description = '',
    this.uploadDate = '',
    this.durationSec = 0,
    this.height = 0,
    this.availableHeights = const [],
    this.viewCount,
    this.likeCount,
    this.commentCount,
    this.isLive = false,
    this.chapters = const [],
    this.captionTracks = const [],
  });

  final String id;
  final String videoUrl;
  final String audioUrl;
  final String adaptiveUrl;
  final String transport;
  final String title;
  final String channel;
  final String description;
  final String uploadDate;
  final double durationSec;
  final int height;
  final List<int> availableHeights;
  final int? viewCount;
  final int? likeCount;
  final int? commentCount;
  final bool isLive;
  final List<VideoChapter> chapters;
  final List<CaptionTrack> captionTracks;

  bool get isHls =>
      transport == 'hls' || isLive || videoUrl.contains('/youtube/hls/');

  String get playbackUrl => resolveMediaUrl(videoUrl);
  String get playbackAudioUrl =>
      (!isHls && audioUrl.isNotEmpty) ? resolveMediaUrl(audioUrl) : '';
  bool get hasSeparateAudio => playbackAudioUrl.isNotEmpty;

  List<PlaybackSource> playbackSources({required bool automatic}) => [
    if (automatic && _masterPath.hasMatch(adaptiveUrl))
      PlaybackSource(
        url: resolveMediaUrl(adaptiveUrl),
        hls: true,
        adaptive: true,
      ),
    if (playbackUrl.isNotEmpty)
      PlaybackSource(url: playbackUrl, audioUrl: playbackAudioUrl, hls: isHls),
  ];

  factory ResolvedVideo.fromJson(String fallbackId, Map<String, dynamic> j) {
    final rawVideo = (j['videoUrl'] ?? j['hlsUrl'] ?? j['streamUrl'] ?? j['url'] ?? '').toString();
    final rawAudio = (j['audioUrl'] ?? '').toString();
    final rawTransport = (j['transport'] ?? '').toString().toLowerCase();
    final isLive = j['isLive'] == true;
    final transport = rawTransport.isNotEmpty
        ? rawTransport
        : ((isLive || rawVideo.contains('/youtube/hls/')) ? 'hls' : 'progressive');
    final heights = ((j['availableHeights'] as List?) ?? const [])
        .whereType<num>()
        .map((n) => n.toInt())
        .where((h) => h >= 144 && h <= 2160)
        .toSet()
        .toList()
      ..sort((a, b) => b.compareTo(a));
    final chapters = ((j['chapters'] as List?) ?? const [])
        .whereType<Map<String, dynamic>>()
        .map(VideoChapter.fromJson)
        .where((c) => c.title.isNotEmpty)
        .toList();
    final tracks = ((j['captionTracks'] as List?) ?? const [])
        .whereType<Map<String, dynamic>>()
        .map(CaptionTrack.fromJson)
        .where((t) => t.language.isNotEmpty)
        .toList();

    return ResolvedVideo(
      id: (j['id'] ?? fallbackId).toString(),
      videoUrl: rawVideo,
      adaptiveUrl: (j['adaptiveUrl'] ?? '').toString(),
      audioUrl: rawAudio,
      transport: transport,
      title: (j['title'] ?? '').toString(),
      channel: (j['channel'] ?? j['uploader'] ?? '').toString(),
      description: (j['description'] ?? '').toString(),
      uploadDate: (j['uploadDate'] ?? '').toString(),
      durationSec: (j['duration'] as num?)?.toDouble() ??
          (j['durationSec'] as num?)?.toDouble() ??
          0,
      height: (j['height'] as num?)?.toInt() ?? 0,
      availableHeights: heights,
      viewCount: (j['viewCount'] as num?)?.toInt(),
      likeCount: (j['likeCount'] as num?)?.toInt(),
      commentCount: (j['commentCount'] as num?)?.toInt(),
      isLive: isLive,
      chapters: chapters,
      captionTracks: tracks,
    );
  }
}

class SponsorSegment {
  const SponsorSegment({
    required this.start,
    required this.end,
    required this.category,
  });

  final double start;
  final double end;
  final String category;

  factory SponsorSegment.fromJson(Map<String, dynamic> j) {
    final seg = (j['segment'] as List?) ?? const [];
    final s = seg.isNotEmpty ? (seg[0] as num).toDouble() : 0.0;
    final e = seg.length > 1 ? (seg[1] as num).toDouble() : 0.0;
    return SponsorSegment(
      start: s,
      end: e,
      category: (j['category'] ?? '').toString(),
    );
  }

  static SponsorSegment? activeAt(List<SponsorSegment> segments, double posSec) {
    for (final s in segments) {
      if (posSec >= s.start && posSec < s.end - 0.3) return s;
    }
    return null;
  }
}

class CommentItem {
  const CommentItem({
    required this.id,
    required this.author,
    required this.text,
    this.likeCount = 0,
    this.published = '',
    this.avatar = '',
    this.isUploader = false,
    this.isPinned = false,
    this.isHearted = false,
    this.replies = const [],
  });

  final String id;
  final String author;
  final String text;
  final int likeCount;
  final String published;
  final String avatar;
  final bool isUploader;
  final bool isPinned;
  final bool isHearted;
  final List<CommentItem> replies;

  factory CommentItem.fromJson(Map<String, dynamic> j) {
    final rawReplies = (j['replies'] as List?) ?? const [];
    return CommentItem(
      id: (j['id'] ?? '').toString(),
      author: (j['author'] ?? 'YouTube viewer').toString(),
      text: (j['text'] ?? '').toString(),
      likeCount: ((j['likes'] ?? j['likeCount']) as num?)?.toInt() ?? 0,
      published: (j['published'] ?? '').toString(),
      avatar: (j['avatar'] ?? '').toString(),
      isUploader: j['isUploader'] == true || j['owner'] == true,
      isPinned: j['isPinned'] == true || j['pinned'] == true,
      isHearted: j['isHearted'] == true || j['hearted'] == true,
      replies: rawReplies.whereType<Map<String, dynamic>>().map(CommentItem.fromJson).toList(),
    );
  }
}

class TvTarget {
  const TvTarget({required this.device, required this.name, required this.online});

  final String device;
  final String name;
  final bool online;

  factory TvTarget.fromJson(Map<String, dynamic> j) {
    return TvTarget(
      device: (j['device'] ?? '').toString(),
      name: (j['name'] ?? 'TV').toString(),
      online: j['online'] == true,
    );
  }
}

class ContinuityQueueItem {
  const ContinuityQueueItem({
    required this.mediaType,
    required this.itemId,
    required this.title,
    this.subtitle = '',
    this.artworkUrl = '',
  });

  final String mediaType;
  final String itemId;
  final String title;
  final String subtitle;
  final String artworkUrl;

  Map<String, dynamic> toJson() {
    final art = (artworkUrl.startsWith('https://') || artworkUrl.startsWith('/'))
        ? artworkUrl
        : '';
    return {
      'mediaType': mediaType,
      'itemId': itemId,
      'title': title.length > 300 ? title.substring(0, 300) : title,
      'subtitle': subtitle.length > 300 ? subtitle.substring(0, 300) : subtitle,
      'artworkUrl': art.length > 1000 ? art.substring(0, 1000) : art,
    };
  }
}

typedef VideoSessions = ({
  List<ContinuitySession> sessions,
  double serverTime,
  bool hasPlayback,
  ContinuitySnapshot? video,
});

class ContinuitySnapshot {
  const ContinuitySnapshot({
    this.mediaType = 'video',
    required this.itemId,
    required this.title,
    this.subtitle = '',
    this.artworkUrl = '',
    this.positionSec = 0,
    this.durationSec = 0,
    this.paused = false,
    this.userKey = '',
    this.sourceDeviceId = '',
    this.sourceDeviceName = '',
    this.updatedAt = 0,
  });

  final String mediaType;
  final String itemId;
  final String title;
  final String subtitle;
  final String artworkUrl;
  final double positionSec;
  final double durationSec;
  final bool paused;
  final String userKey;
  final String sourceDeviceId;
  final String sourceDeviceName;
  final double updatedAt;

  VideoItem videoAt(double now) => VideoItem(
    id: itemId,
    title: title,
    channel: subtitle,
    thumbnail: artworkUrl,
    positionSec: livePositionSec(now),
    durationSec: durationSec,
  );

  ContinuitySnapshot at(double now) => ContinuitySnapshot(
    itemId: itemId,
    title: title,
    subtitle: subtitle,
    artworkUrl: artworkUrl,
    positionSec: livePositionSec(now),
    durationSec: durationSec,
    paused: paused,
    userKey: userKey,
    sourceDeviceId: sourceDeviceId,
    sourceDeviceName: sourceDeviceName,
    updatedAt: now,
  );

  /// Estimates current playback position using the server clock.
  double livePositionSec(double serverNowSec) {
    final base = positionSec < 0 ? 0.0 : positionSec;
    if (paused || updatedAt <= 0 || serverNowSec <= 0) return base;
    final elapsed = serverNowSec - updatedAt;
    final est = base + (elapsed > 0 ? elapsed : 0.0);
    if (durationSec > 1) {
      return est.clamp(0.0, durationSec - 1.0);
    }
    return est;
  }

  Map<String, dynamic> toJson() {
    final art = (artworkUrl.startsWith('https://') || artworkUrl.startsWith('/'))
        ? artworkUrl
        : '';
    return {
      'mediaType': mediaType,
      'itemId': itemId,
      'title': title.length > 300 ? title.substring(0, 300) : title,
      'subtitle': subtitle.length > 300 ? subtitle.substring(0, 300) : subtitle,
      'artworkUrl': art.length > 1000 ? art.substring(0, 1000) : art,
      'positionSec': positionSec.clamp(0.0, 86400.0),
      'durationSec': durationSec.clamp(0.0, 86400.0),
      'paused': paused,
      'userKey': userKey,
      'sourceDeviceId': sourceDeviceId,
      'sourceDeviceName': sourceDeviceName,
    };
  }

  factory ContinuitySnapshot.fromJson(Map<String, dynamic> j) {
    return ContinuitySnapshot(
      mediaType: (j['mediaType'] ?? 'video').toString(),
      itemId: (j['itemId'] ?? '').toString(),
      title: (j['title'] ?? '').toString(),
      subtitle: (j['subtitle'] ?? '').toString(),
      artworkUrl: (j['artworkUrl'] ?? '').toString(),
      positionSec: (j['positionSec'] as num?)?.toDouble() ?? 0.0,
      durationSec: (j['durationSec'] as num?)?.toDouble() ?? 0.0,
      paused: j['paused'] == true,
      userKey: (j['userKey'] ?? '').toString(),
      sourceDeviceId: (j['sourceDeviceId'] ?? '').toString(),
      sourceDeviceName: (j['sourceDeviceName'] ?? '').toString(),
      updatedAt: (j['updatedAt'] as num?)?.toDouble() ?? 0.0,
    );
  }
}

class ContinuitySession {
  const ContinuitySession({
    required this.deviceId,
    required this.deviceName,
    required this.kind,
    required this.online,
    this.userKey = '',
    this.displayName = '',
    this.lastSeenSec,
    this.snapshot,
    this.queueLength = 0,
    this.isSelf = false,
  });

  final String deviceId;
  final String deviceName;
  final String kind;
  final bool online;
  final String userKey;
  final String displayName;
  final double? lastSeenSec;
  final ContinuitySnapshot? snapshot;
  final int queueLength;
  final bool isSelf;

  bool get isTv => kind == 'tv';

  factory ContinuitySession.fromJson(Map<String, dynamic> j) {
    final rawSnap = j['snapshot'];
    return ContinuitySession(
      deviceId: (j['deviceId'] ?? '').toString(),
      deviceName: (j['deviceName'] ?? 'Device').toString(),
      kind: (j['kind'] ?? 'web').toString(),
      online: j['online'] == true,
      userKey: (j['userKey'] ?? '').toString(),
      displayName: (j['displayName'] ?? '').toString(),
      lastSeenSec: (j['lastSeenSec'] as num?)?.toDouble(),
      snapshot: rawSnap is Map<String, dynamic>
          ? ContinuitySnapshot.fromJson(rawSnap)
          : null,
      queueLength: (j['queueLength'] as num?)?.toInt() ?? 0,
      isSelf: j['self'] == true,
    );
  }
}
