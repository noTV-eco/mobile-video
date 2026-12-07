import 'package:audio_service/audio_service.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

import '../models/video_models.dart';

class VideoMediaHandler extends BaseAudioHandler {
  void Function()? onPlayRequested;
  void Function()? onPauseRequested;
  void Function(Duration pos)? onSeekRequested;
  void Function(Duration delta)? onSkipDeltaRequested;
  void Function()? onStopRequested;

  void updateNowPlaying(
    VideoItem item, {
    required Duration duration,
    required Duration position,
    required bool playing,
  }) {
    mediaItem.add(MediaItem(
      id: item.id,
      title: item.title,
      artist: item.channel,
      duration: duration > Duration.zero ? duration : null,
      artUri: item.bestThumbnail.isNotEmpty ? Uri.tryParse(item.bestThumbnail) : null,
    ));
    playbackState.add(PlaybackState(
      controls: [
        MediaControl.rewind,
        playing ? MediaControl.pause : MediaControl.play,
        MediaControl.fastForward,
        MediaControl.stop,
      ],
      systemActions: const {
        MediaAction.seek,
        MediaAction.seekForward,
        MediaAction.seekBackward,
        MediaAction.rewind,
        MediaAction.fastForward,
      },
      processingState: AudioProcessingState.ready,
      playing: playing,
      updatePosition: position,
    ));
  }

  void detachCallbacks() {
    onPlayRequested = null;
    onPauseRequested = null;
    onSeekRequested = null;
    onSkipDeltaRequested = null;
    onStopRequested = null;
    playbackState.add(playbackState.value.copyWith(
      playing: false,
      processingState: AudioProcessingState.idle,
    ));
  }

  @override
  Future<void> play() async => onPlayRequested?.call();

  @override
  Future<void> pause() async => onPauseRequested?.call();

  @override
  Future<void> seek(Duration position) async => onSeekRequested?.call(position);

  @override
  Future<void> rewind() async => onSkipDeltaRequested?.call(const Duration(seconds: -10));

  @override
  Future<void> fastForward() async => onSkipDeltaRequested?.call(const Duration(seconds: 10));

  @override
  Future<void> stop() async {
    onStopRequested?.call();
    playbackState.add(playbackState.value.copyWith(
      playing: false,
      processingState: AudioProcessingState.idle,
    ));
  }
}

class VideoNotifications {
  VideoNotifications._();
  static final VideoNotifications instance = VideoNotifications._();

  final FlutterLocalNotificationsPlugin _plugin = FlutterLocalNotificationsPlugin();
  VideoMediaHandler? mediaHandler;
  bool _initialized = false;

  Future<void> init() async {
    if (_initialized) return;
    _initialized = true;

    const androidInit = AndroidInitializationSettings('@mipmap/ic_launcher');
    const iosInit = DarwinInitializationSettings(
      requestAlertPermission: true,
      requestBadgePermission: true,
      requestSoundPermission: true,
    );
    try {
      await _plugin.initialize(const InitializationSettings(android: androidInit, iOS: iosInit));
      final android = _plugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
      await android?.requestNotificationsPermission();
    } catch (_) {}

    try {
      mediaHandler = await AudioService.init(
        builder: VideoMediaHandler.new,
        config: const AudioServiceConfig(
          androidNotificationChannelId: 'dev.noemt.noemt_video.playback',
          androidNotificationChannelName: 'noTV Video Playback',
          androidNotificationOngoing: true,
        ),
      );
    } catch (_) {}
  }

  Future<void> notifyUpload(VideoItem video, {String? title}) async {
    final heading = title ??
        (video.channel.isNotEmpty ? 'New from ${video.channel}' : 'New subscription video');
    try {
      await _plugin.show(
        video.id.hashCode & 0x7FFFFFFF,
        heading,
        video.title,
        const NotificationDetails(
          android: AndroidNotificationDetails(
            'noemt_video_uploads',
            'Subscription Uploads',
            channelDescription: 'Alerts when followed channels publish a new video',
            importance: Importance.defaultImportance,
            priority: Priority.defaultPriority,
          ),
          iOS: DarwinNotificationDetails(),
        ),
      );
    } catch (_) {}
  }

  Future<void> notifyEvent(String title, String body) async {
    try {
      await _plugin.show(
        DateTime.now().millisecondsSinceEpoch & 0x7FFFFFFF,
        title,
        body,
        const NotificationDetails(
          android: AndroidNotificationDetails(
            'noemt_video_events',
            'Playback & TV Events',
            channelDescription: 'Playback, watch history sync, and Send-to-TV confirmations',
            importance: Importance.low,
            priority: Priority.low,
          ),
          iOS: DarwinNotificationDetails(),
        ),
      );
    } catch (_) {}
  }
}
