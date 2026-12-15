import 'package:flutter_test/flutter_test.dart';
import 'package:noemt_video/models/video_models.dart';

void main() {
  const values = {
    'videoUrl': '/app/api/youtube/stream/video',
    'audioUrl': '/app/api/youtube/stream/audio',
    'adaptiveUrl': '/app/api/youtube/hls/ABC_123-x.m3u8',
  };

  test('automatic playback has one synchronized stream then a fixed fallback', () {
    final catalog = ResolvedVideo.fromJson('example1234', values);
    final sources = catalog.playbackSources(automatic: true);
    expect(sources.length, 2);
    expect(sources.first.adaptive, isTrue);
    expect(sources.first.hls, isTrue);
    expect(sources.first.separateAudio, isFalse);
    expect(sources.first.url, '$kMediaOrigin${values['adaptiveUrl']}');
    expect(sources.last.adaptive, isFalse);
    expect(sources.last.url, catalog.playbackUrl);
    expect(sources.last.audioUrl, catalog.playbackAudioUrl);
    expect(catalog.playbackSources(automatic: false).single.hls, isFalse);
  });

  test('legacy, incompatible and live catalogs preserve their existing playback', () {
    for (final path in [null, '', '/other', 'https://example.test/manifest.m3u8']) {
      final catalog = ResolvedVideo.fromJson('example1234', {...values, 'adaptiveUrl': path});
      final only = catalog.playbackSources(automatic: true).single;
      expect(only.url, catalog.playbackUrl);
      expect(only.separateAudio, isTrue);
    }
    final live = ResolvedVideo.fromJson('example1234', {...values, 'isLive': true});
    expect(live.playbackSources(automatic: true).every((p) => p.hls && !p.separateAudio), isTrue);
    const empty = ResolvedVideo(id: 'test', videoUrl: '');
    expect(empty.playbackSources(automatic: true), isEmpty);
  });
}
