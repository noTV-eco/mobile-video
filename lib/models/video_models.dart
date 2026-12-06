const String kMediaOrigin = 'https://media.noemt.dev';
const String kAccountOrigin = 'https://account.noemt.dev';

String resolveMediaUrl(String raw) {
  if (raw.isEmpty) return '';
  if (raw.startsWith('http://') || raw.startsWith('https://')) return raw;
  return raw.startsWith('/') ? '$kMediaOrigin$raw' : '$kMediaOrigin/$raw';
}

// Only send session credentials to HTTPS endpoints on the platform domain.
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

  bool get isPlayableVideo => id.length == 11 && !id.startsWith('playlist:');

  String get bestThumbnail {
    if (thumbnail.isNotEmpty) return resolveMediaUrl(thumbnail);
    if (id.length == 11) return 'https://i.ytimg.com/vi/$id/hqdefault.jpg';
    return '';
  }

  double get progressFraction {
    if (durationSec <= 0 || positionSec <= 0) return 0;
    return (positionSec / durationSec).clamp(0.0, 1.0);
  }

  factory VideoItem.fromJson(Map<String, dynamic> j) {
    final id = (j['id'] ?? j['videoId'] ?? '').toString();
    return VideoItem(
      id: id,
      title: (j['title'] ?? '').toString(),
      channel: (j['channel'] ?? j['author'] ?? '').toString(),
      thumbnail: (j['thumbnail'] ?? '').toString(),
      duration: (j['duration'] ?? '').toString(),
      views: (j['views'] ?? '').toString(),
      published: (j['published'] ?? '').toString(),
      kind: (j['kind'] ?? 'youtube').toString(),
      positionSec: (j['positionSec'] as num?)?.toDouble() ?? 0,
      durationSec: (j['durationSec'] as num?)?.toDouble() ?? 0,
    );
  }
}

class ResolvedVideo {
  const ResolvedVideo({
    required this.id,
    required this.streamUrl,
    this.hlsUrl = '',
    this.title = '',
    this.channel = '',
    this.durationSec = 0,
    this.isLive = false,
  });

  final String id;
  final String streamUrl;
  final String hlsUrl;
  final String title;
  final String channel;
  final double durationSec;
  final bool isLive;

  String get playbackUrl => isLive && hlsUrl.isNotEmpty ? resolveMediaUrl(hlsUrl) : resolveMediaUrl(streamUrl);

  factory ResolvedVideo.fromJson(String fallbackId, Map<String, dynamic> j) {
    final rawStream = (j['streamUrl'] ?? j['url'] ?? '').toString();
    final rawHls = (j['hlsUrl'] ?? '').toString();
    return ResolvedVideo(
      id: (j['id'] ?? fallbackId).toString(),
      streamUrl: rawStream,
      hlsUrl: rawHls,
      title: (j['title'] ?? '').toString(),
      channel: (j['channel'] ?? '').toString(),
      durationSec: (j['duration'] as num?)?.toDouble() ?? (j['durationSec'] as num?)?.toDouble() ?? 0,
      isLive: j['isLive'] == true || j['transport'] == 'hls',
    );
  }
}

class SponsorSegment {
  const SponsorSegment({required this.start, required this.end, required this.category});

  final double start;
  final double end;
  final String category;

  factory SponsorSegment.fromJson(Map<String, dynamic> j) {
    final seg = (j['segment'] as List?) ?? const [];
    final s = seg.isNotEmpty ? (seg[0] as num).toDouble() : 0.0;
    final e = seg.length > 1 ? (seg[1] as num).toDouble() : 0.0;
    return SponsorSegment(start: s, end: e, category: (j['category'] ?? '').toString());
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
    this.replies = const [],
  });

  final String id;
  final String author;
  final String text;
  final int likeCount;
  final String published;
  final List<CommentItem> replies;

  factory CommentItem.fromJson(Map<String, dynamic> j) {
    final rawReplies = (j['replies'] as List?) ?? const [];
    return CommentItem(
      id: (j['id'] ?? '').toString(),
      author: (j['author'] ?? 'User').toString(),
      text: (j['text'] ?? '').toString(),
      likeCount: (j['likeCount'] as num?)?.toInt() ?? 0,
      published: (j['published'] ?? '').toString(),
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
