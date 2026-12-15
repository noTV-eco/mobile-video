import 'dart:async';

import 'package:flutter/rendering.dart' show ScrollDirection;
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:video_player/video_player.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import '../api/video_api.dart';
import '../l10n/app_strings.dart';
import '../models/video_models.dart';
import '../services/video_notifications.dart';
import '../services/video_continuity.dart';
import '../theme.dart';
import 'common.dart';
import 'player_widgets.dart';

class PlayerScreen extends StatefulWidget {
  const PlayerScreen({
    super.key,
    required this.api,
    required this.video,
    this.continuity,
    this.incoming,
    this.handoffId,
    this.userKey = '',
    this.deviceId = '',
    this.deviceName = 'Phone',
    this.deviceKind = 'phone',
    this.skipSponsors = true,
    this.attachVideoPlayer = true,
    this.onSeekForTest,
    this.onUnauthorized,
    this.heroTag,
  });

  final VideoApi api;
  final VideoItem video;
  final VideoContinuity? continuity;
  final ContinuitySnapshot? incoming;
  final String? handoffId;
  final String userKey;
  final String deviceId;
  final String deviceName;
  final String deviceKind;
  final bool skipSponsors;
  final bool attachVideoPlayer;
  final void Function(Duration target)? onSeekForTest;
  final VoidCallback? onUnauthorized;

  /// Hero tag of the thumbnail the player was opened from.
  final Object? heroTag;

  @override
  State<PlayerScreen> createState() => _PlayerScreenState();
}

class _PlayerScreenState extends State<PlayerScreen> {
  static const List<double> _speeds = [0.5, 0.75, 1.0, 1.25, 1.5, 1.75, 2.0];

  VideoPlayerController? _controller;
  VideoPlayerController? _audioController;
  ResolvedVideo? _resolved;
  AutoSubtitlesResult? _subtitles;
  List<SponsorSegment> _segments = const [];
  List<CommentItem> _comments = const [];

  final _commentCtrl = TextEditingController();
  final _transcriptFilterCtrl = TextEditingController();

  String? _rating;
  String? _error;
  String? _subtitlesError;
  String _commentSort = 'top';
  String _transcriptFilter = '';
  String _selectedCaptionLang = '';
  CommentItem? _replyTarget;

  bool _loading = true;
  bool _qualityBusy = false;
  bool _subtitlesLoading = false;
  bool _commentsLoading = false;
  bool _postingComment = false;
  bool _captionsEnabled = false;
  bool _historySynced = false;
  bool _descriptionExpanded = false;
  bool _fullscreen = false;
  bool _controlsVisible = true;
  bool _muted = false;
  bool _heldForAudio = false;
  bool _heldForVideo = false;
  late bool _skipSponsors = widget.skipSponsors;

  int _selectedHeight = 0; // Automatic, up to 1080p.
  bool _usingAdaptive = false;
  bool _wantsPlayback = true;
  int _extrasGeneration = 0;
  double _speed = 1.0;
  double _positionSec = 0.0;
  double _durationSec = 0.0;
  double _bufferedSec = 0.0;
  bool _isPlaying = false;
  bool _isBuffering = false;

  String? _hudLabel;
  Timer? _hudTimer;
  int _seekFlashDir = 0;
  int _seekFlashSeconds = 0;
  Timer? _seekFlashTimer;
  bool _scrubbing = false;
  bool _wakelockOn = false;
  bool _immersiveApplied = false;
  final _transcriptScroll = ScrollController();
  final _activeCueKey = GlobalKey();
  bool _followTranscript = true;
  bool _programmaticScroll = false;
  int _lastFollowedCue = -1;
  Timer? _hideControlsTimer;
  Timer? _tick;

  DateTime _lastProgressSentAt = DateTime.fromMillisecondsSinceEpoch(0);
  DateTime _lastHeartbeatAt = DateTime.fromMillisecondsSinceEpoch(0);
  DateTime _lastAudioSyncAt = DateTime.fromMillisecondsSinceEpoch(0);
  final Set<int> _skippedSegmentStarts = {};
  int _loadGeneration = 0;
  bool _sendingToTv = false;
  bool _finished = false;
  bool get _ownsPlayback => widget.continuity?.ownsPlayback ?? true;

  @override
  void initState() {
    super.initState();
    _positionSec = widget.video.positionSec;
    _durationSec = widget.video.durationSec;
    widget.continuity?.onDisplaced = _displaced;
    widget.continuity?.onReturn = _receiveBack;
    _init(autoPlay: widget.incoming?.paused != true);
  }

  List<VideoChapter> get _effectiveChapters {
    if (_subtitles != null && _subtitles!.chapters.isNotEmpty) {
      return _subtitles!.chapters;
    }
    return _resolved?.chapters ?? const [];
  }

  List<CaptionTrack> get _availableCaptionTracks {
    final fromSub = _subtitles?.tracks ?? const [];
    if (fromSub.isNotEmpty) return fromSub;
    return _resolved?.captionTracks ?? const [];
  }

  String get _effectiveTitle => (_resolved?.title.isNotEmpty == true)
      ? _resolved!.title
      : widget.video.title;

  String get _effectiveChannel => (_resolved?.channel.isNotEmpty == true)
      ? _resolved!.channel
      : widget.video.channel;

  // Playback is independent of slow comment, transcript and rating requests.
  // Never let a late response overwrite a newer sort, rating or caption choice.
  void _loadExtras() {
    final generation = ++_extrasGeneration;
    final id = widget.video.id;
    final sort = _commentSort;
    bool current() => mounted && generation == _extrasGeneration;
    unawaited(widget.api.sponsorSegments(id).then((value) {
      if (current()) setState(() => _segments = value);
    }));
    unawaited(widget.api.rating(id).then((value) {
      if (current() && _rating == null) setState(() => _rating = value);
    }));
    unawaited(widget.api.comments(id, sort: sort).then((value) {
      if (current() && sort == _commentSort && !_commentsLoading && _comments.isEmpty) {
        setState(() => _comments = value);
      }
    }).catchError((_) {}));
    unawaited(widget.api.transcript(id).then((value) {
      if (!current() || value == null || _subtitles != null || _subtitlesLoading) return;
      setState(() {
        _subtitles = value;
        _selectedCaptionLang = value.language;
      });
    }).catchError((_) {}));
  }

  Future<void> _init({
    int? height,
    bool refresh = false,
    double? resumeSec,
    bool autoPlay = true,
    ResolvedVideo? directFallback,
  }) async {
    final gen = ++_loadGeneration;
    final targetHeight = height ?? _selectedHeight;
    final isInitial = _resolved == null;
    final incoming = isInitial && !refresh ? widget.incoming : null;
    final service = widget.continuity;
    final automatic = targetHeight == 0;
    bool current() => mounted && gen == _loadGeneration;
    _wantsPlayback = autoPlay;
    setState(() {
      if (isInitial || refresh) {
        _loading = true;
        _error = null;
      } else {
        _qualityBusy = true;
      }
    });

    var interrupted = false;
    VideoPlayerController? prepared;
    VideoPlayerController? sound;
    try {
      final future = directFallback == null
          ? widget.api.resolveVideo(
              widget.video.id,
              height: automatic ? 1080 : targetHeight,
              refresh: refresh,
            )
          : Future.value(directFallback);
      if (isInitial) _loadExtras();
      final resolved = await future;
      if (!mounted || !current()) return;
      final sources = resolved.playbackSources(
        automatic: automatic && directFallback == null,
      );
      if (sources.isEmpty) {
        throw Exception(AppStrings.of(context).tr('no_playable_stream'));
      }

      var selected = sources.first;
      if (widget.attachVideoPlayer) {
        for (final source in sources) {
          if (!current()) return;
          final opts = VideoPlayerOptions(mixWithOthers: source.separateAudio);
          final video = VideoPlayerController.networkUrl(
            Uri.parse(source.url),
            formatHint: source.hls ? VideoFormat.hls : null,
            httpHeaders: widget.api.trustedHeadersFor(source.url),
            videoPlayerOptions: opts,
          );
          prepared = video;
          try {
            final audio = source.separateAudio
                ? VideoPlayerController.networkUrl(
                    Uri.parse(source.audioUrl),
                    httpHeaders: widget.api.trustedHeadersFor(source.audioUrl),
                    videoPlayerOptions: opts,
                  )
                : null;
            sound = audio;
            await Future.wait([
              video.initialize(),
              if (audio != null) audio.initialize(),
            ], eagerError: true).timeout(Duration(seconds: source.adaptive ? 12 : 40));
            if (!current()) return;

            // During a quality change the outgoing controller keeps advancing.
            final incomingPosition = incoming?.livePositionSec(service?.serverNow ?? 0);
            final seekTarget = isInitial || directFallback != null
                ? (incomingPosition ?? resumeSec ?? _positionSec)
                : (_controller?.value.position.inMilliseconds ?? (_positionSec * 1000).round()) / 1000;
            if (isInitial && !resolved.isLive) _positionSec = seekTarget;
            if (!resolved.isLive && seekTarget > 0) {
              final position = Duration(milliseconds: (seekTarget * 1000).round());
              await video.seekTo(position);
              await audio?.seekTo(position);
            }
            await video.setPlaybackSpeed(_speed);
            await audio?.setPlaybackSpeed(_speed);
            final vol = _muted ? 0.0 : 1.0;
            await video.setVolume(source.separateAudio ? 0.0 : vol);
            await audio?.setVolume(vol);
            selected = source;
            break;
          } catch (_) {
            await video.dispose();
            await sound?.dispose();
            prepared = null;
            sound = null;
            if (source == sources.last) rethrow;
          }
        }
      }
      if (!current()) return;
      final oldCtrl = _controller;
      final oldAudio = _audioController;
      final nextCtrl = prepared;
      final nextAudio = sound;
      if ((isInitial || refresh) && nextCtrl != null && service != null) {
        final accepted = await service.begin(
          _currentSnapshot(pausedOverride: !_wantsPlayback),
          handoffId: incoming == null ? null : widget.handoffId,
        );
        if (!mounted || !current()) return;
        if (!accepted) throw Exception(AppStrings.of(context).tr('playback_failed'));
      }
      if (oldCtrl != null && oldCtrl.value.isInitialized && !oldCtrl.value.hasError) {
        interrupted = oldCtrl.value.isPlaying;
        await oldCtrl.pause();
      }
      if (oldAudio != null && oldAudio.value.isInitialized && !oldAudio.value.hasError) {
        await oldAudio.pause();
      }
      if (!current()) return;
      if (_wantsPlayback && _ownsPlayback) {
        await nextCtrl?.play();
        if (!current()) return;
        if (_wantsPlayback) await nextAudio?.play();
        if (!_wantsPlayback) {
          await nextCtrl?.pause();
          await nextAudio?.pause();
        }
      }
      if (!current()) return;
      _controller = nextCtrl;
      _audioController = nextAudio;
      prepared = null;
      sound = null;
      _heldForAudio = false;
      _heldForVideo = false;
      _usingAdaptive = selected.adaptive;
      unawaited(oldCtrl?.dispose());
      unawaited(oldAudio?.dispose());
      if (nextCtrl != null) _bindMediaHandler(nextCtrl);
      _tick ??= Timer.periodic(
        const Duration(milliseconds: 500),
        (_) => _onPlaybackTick(),
      );
      setState(() {
        _resolved = resolved;
        _selectedHeight = automatic ? 0 : (resolved.height > 0 ? resolved.height : targetHeight);
        if (resolved.durationSec > 0) {
          _durationSec = resolved.durationSec;
        } else if (nextCtrl != null && nextCtrl.value.duration > Duration.zero) {
          _durationSec = nextCtrl.value.duration.inMilliseconds / 1000.0;
        }
        _bufferedSec = 0;
        _isBuffering = false;
        _isPlaying = nextCtrl?.value.isPlaying ?? false;
        _loading = false;
        _qualityBusy = false;
        _error = null;
      });
      _scheduleHideControls();
      unawaited(_sendContinuityHeartbeat(force: true));
    } on UnauthorizedException {
      if (mounted && current()) {
        widget.onUnauthorized?.call();
        if (mounted) Navigator.of(context).maybePop();
      }
    } catch (e) {
      if (!mounted || !current()) return;
      final failedSwitch = !isInitial && !refresh && directFallback == null;
      if (isInitial && service?.ownsPlayback == true) {
        unawaited(service?.release(stopped: false));
      }
      if (failedSwitch && interrupted && _wantsPlayback) {
        await prepared?.dispose();
        await sound?.dispose();
        prepared = null;
        sound = null;
        if (!mounted || !current()) return;
        if (_wantsPlayback) await _play(deliberate: false);
        if (!mounted || !current()) return;
      }
      setState(() {
        if (!failedSwitch) {
          _error = incoming != null && e is ApiException
              ? AppStrings.of(context).tr('playback_failed')
              : friendlyError(e, AppStrings.of(context));
        } else {
          showAppSnack(context, friendlyError(e, AppStrings.of(context)));
        }
        _loading = false;
        _qualityBusy = false;
      });
    } finally {
      // Aborted resolution changes and a closed screen own no player handles.
      await prepared?.dispose();
      await sound?.dispose();
    }
  }

  void _bindMediaHandler(VideoPlayerController ctrl) {
    final handler = VideoNotifications.instance.mediaHandler;
    if (handler == null) return;
    handler.onPlayRequested = () => unawaited(_play());
    handler.onPauseRequested = () => unawaited(_pause());
    handler.onSeekRequested = (pos) => unawaited(_seekTo(pos));
    handler.onSkipDeltaRequested = (delta) => unawaited(_seekBy(delta));
    handler.onStopRequested = () => unawaited(_stop());
    handler.updateNowPlaying(
      widget.video.copyWith(title: _effectiveTitle, channel: _effectiveChannel),
      duration: ctrl.value.duration,
      position: ctrl.value.position,
      playing: ctrl.value.isPlaying,
    );
  }

  /// A TV can send the video back while its original watch page is still
  /// open. Reuse its paused controllers, and never seek an active source.
  void _receiveBack(ContinuitySnapshot snapshot, String handoffId) async {
    final service = widget.continuity;
    final controller = _controller;
    if (!mounted || service == null || service.ownsPlayback || service.starting ||
        controller == null || snapshot.itemId != widget.video.id ||
        _qualityBusy || _loading || _error != null) {
      return;
    }
    try {
      if (_resolved?.isLive != true) {
        final seconds = snapshot.livePositionSec(service.serverNow);
        await _seekTo(Duration(milliseconds: (seconds * 1000).round()));
      }
      if (!mounted || _controller != controller || service.ownsPlayback) return;
      if (!await service.begin(snapshot, handoffId: handoffId)) return;
      if (!mounted || _controller != controller) return;
      _finished = false;
      if (snapshot.paused) {
        await _sendContinuityHeartbeat(force: true);
      } else {
        await _play(deliberate: false);
      }
    } catch (_) {
      if (mounted) showAppSnack(context, AppStrings.of(context).tr('playback_failed'));
    }
  }

  void _displaced() {
    if (!mounted) return;
    _wantsPlayback = false;
    unawaited(_pause());
  }

  Future<void> _stop() async {
    unawaited(widget.continuity?.release());
    await _pause();
  }

  Future<void> _play({bool deliberate = true}) async {
    final c = _controller;
    final service = widget.continuity;
    if (c == null || !c.value.isInitialized || service?.starting == true) return;
    if (_isPlaying && _wantsPlayback && deliberate) return;
    _wantsPlayback = true;
    if (deliberate && service != null) {
      try {
        final remote = service.remote.value;
        if (remote != null && remote.itemId == widget.video.id) {
          final pos = remote.livePositionSec(service.serverNow);
          await c.seekTo(Duration(milliseconds: (pos * 1000).round()));
          if (!mounted || !_wantsPlayback || _controller != c) return;
          _positionSec = pos;
        } else if (_finished) {
          _positionSec = 0;
        }
        final accepted = await service.begin(_currentSnapshot(pausedOverride: false));
        if (!mounted || !_wantsPlayback || _controller != c) return;
        if (!accepted) throw const ApiException(409, 'Playback changed');
      } catch (_) {
        _wantsPlayback = false;
        if (mounted) showAppSnack(context, AppStrings.of(context).tr('playback_failed'));
        return;
      }
    }
    if (!_ownsPlayback) return;
    _finished = false;
    _heldForAudio = false;
    _heldForVideo = false;
    await c.play();
    if (!mounted || !_wantsPlayback || _controller != c) return;
    final a = _audioController;
    if (a != null && a.value.isInitialized) {
      await a.seekTo(c.value.position);
      if (!mounted || !_wantsPlayback || _controller != c) return;
      await a.play();
    }
    if (!mounted || !_wantsPlayback || _controller != c) return;
    setState(() => _isPlaying = true);
    _setWakelock(true);
    _scheduleHideControls();
    unawaited(_sendContinuityHeartbeat(force: true));
  }

  Future<void> _pause() async {
    _wantsPlayback = false;
    final c = _controller;
    if (c == null || !c.value.isInitialized) return;
    _heldForAudio = false;
    _heldForVideo = false;
    final audio = _audioController;
    await Future.wait([c.pause(), if (audio != null) audio.pause()]);
    if (!mounted || _wantsPlayback || _controller != c) return;
    setState(() => _isPlaying = false);
    _setWakelock(false);
    _hideControlsTimer?.cancel();
    if (mounted) setState(() => _controlsVisible = true);
    unawaited(_flushProgress(state: 'paused'));
    unawaited(_sendContinuityHeartbeat(force: true));
  }

  Future<void> _togglePlayPause() async {
    if (_isPlaying || (_wantsPlayback && _isBuffering)) {
      await _pause();
    } else {
      await _play();
    }
  }

  Future<void> _seekTo(Duration target, {bool showHudLabel = false}) async {
    var sec = target.inMilliseconds / 1000.0;
    if (sec < 0) sec = 0;
    if (_durationSec > 0 && sec > _durationSec) sec = _durationSec;
    final clamped = Duration(milliseconds: (sec * 1000).round());

    widget.onSeekForTest?.call(clamped);

    final c = _controller;
    if (c != null && c.value.isInitialized) {
      await c.seekTo(clamped);
    }
    final a = _audioController;
    if (a != null && a.value.isInitialized) {
      await a.seekTo(clamped);
    }
    if (mounted) {
      setState(() {
        _positionSec = sec;
      });
    }
    if (showHudLabel) {
      _showHud(formatSeconds(sec));
    }
    unawaited(_flushProgress(state: _isPlaying ? 'playing' : 'paused'));
    unawaited(_sendContinuityHeartbeat(force: true));
  }

  Future<void> _seekBy(Duration delta, {bool showHud = true}) async {
    final targetSec = _positionSec + delta.inMilliseconds / 1000.0;
    await _seekTo(Duration(milliseconds: (targetSec * 1000).round()));
    final secs = delta.inSeconds;
    if (showHud) _showHud(secs >= 0 ? '+$secs s' : '−${-secs} s');
  }

  /// Double-tap on the left/right third: seek and show accumulating feedback.
  void _doubleTapSeek({required bool forward}) {
    HapticFeedback.selectionClick();
    final dir = forward ? 1 : -1;
    final sameSide =
        _seekFlashDir == dir && (_seekFlashTimer?.isActive ?? false);
    setState(() {
      _seekFlashDir = dir;
      _seekFlashSeconds = sameSide ? _seekFlashSeconds + 10 : 10;
    });
    _seekFlashTimer?.cancel();
    _seekFlashTimer = Timer(const Duration(milliseconds: 750), () {
      if (mounted) setState(() => _seekFlashDir = 0);
    });
    unawaited(_seekBy(Duration(seconds: 10 * dir), showHud: false));
  }

  /// Keeps the screen on only while a video is actually playing.
  void _setWakelock(bool on) {
    if (on == _wakelockOn || !widget.attachVideoPlayer) return;
    _wakelockOn = on;
    unawaited(
      (on ? WakelockPlus.enable() : WakelockPlus.disable()).catchError(
        (Object _) {},
      ),
    );
  }

  String _speedLabel(double sp, AppStrings s) {
    if ((sp - 1.0).abs() < 0.01) return s.tr('speed_normal');
    return '${sp == sp.roundToDouble() ? sp.toInt() : sp}×';
  }

  Future<void> _setSpeed(double speed) async {
    _speed = speed;
    await _controller?.setPlaybackSpeed(speed);
    await _audioController?.setPlaybackSpeed(speed);
    if (mounted) setState(() {});
    _showHud('${speed == speed.roundToDouble() ? speed.toInt() : speed}×');
  }

  Future<void> _toggleMute() async {
    _muted = !_muted;
    final vol = _muted ? 0.0 : 1.0;
    if (_audioController != null) {
      await _controller?.setVolume(0.0);
      await _audioController?.setVolume(vol);
    } else {
      await _controller?.setVolume(vol);
    }
    if (mounted) setState(() {});
  }

  void _showHud(String label) {
    _hudTimer?.cancel();
    if (!mounted) return;
    setState(() => _hudLabel = label);
    _hudTimer = Timer(const Duration(milliseconds: 700), () {
      if (mounted) setState(() => _hudLabel = null);
    });
  }

  void _revealControls() {
    if (!mounted) return;
    setState(() => _controlsVisible = true);
    _scheduleHideControls();
  }

  void _scheduleHideControls() {
    _hideControlsTimer?.cancel();
    if (!_isPlaying) return;
    _hideControlsTimer = Timer(const Duration(seconds: 3), () {
      if (mounted && _isPlaying && !_scrubbing) {
        setState(() => _controlsVisible = false);
      }
    });
  }

  static const _allOrientations = [
    DeviceOrientation.portraitUp,
    DeviceOrientation.portraitDown,
    DeviceOrientation.landscapeLeft,
    DeviceOrientation.landscapeRight,
  ];

  /// A phone held sideways shows the video full screen automatically.
  bool _isAutoLandscape(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    return size.width > size.height && size.shortestSide < 600;
  }

  bool _isTablet(BuildContext context) =>
      MediaQuery.sizeOf(context).shortestSide >= 600;

  /// Hides system bars while the video is full screen; restores them after.
  void _syncImmersive(bool immersive) {
    if (immersive == _immersiveApplied) return;
    _immersiveApplied = immersive;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      unawaited(
        SystemChrome.setEnabledSystemUIMode(
          immersive ? SystemUiMode.immersiveSticky : SystemUiMode.edgeToEdge,
        ),
      );
    });
  }

  Future<void> _setFullscreen(bool enabled) async {
    HapticFeedback.selectionClick();
    final tablet = _isTablet(context);
    if (!enabled && !_fullscreen && _isAutoLandscape(context)) {
      // Entered by rotating the phone: leave by pinning portrait for the rest
      // of this player session (restored when the player closes).
      await SystemChrome.setPreferredOrientations(const [
        DeviceOrientation.portraitUp,
      ]);
      return;
    }
    if (_fullscreen == enabled) return;
    setState(() => _fullscreen = enabled);
    _revealControls();
    if (tablet) {
      return; // Tablets keep their orientation; full screen only hides chrome.
    }
    if (enabled) {
      final ar = _controller?.value.aspectRatio ?? 16 / 9;
      await SystemChrome.setPreferredOrientations(
        ar >= 1
            ? const [
                DeviceOrientation.landscapeLeft,
                DeviceOrientation.landscapeRight,
              ]
            : const [DeviceOrientation.portraitUp],
      );
    } else {
      await SystemChrome.setPreferredOrientations(const [
        DeviceOrientation.portraitUp,
      ]);
    }
  }

  /// Scrolls the transcript so the active line stays in view, unless the
  /// user has scrolled away or filtered the list.
  void _maybeFollowTranscript(int idx) {
    if (!_followTranscript ||
        idx < 0 ||
        idx == _lastFollowedCue ||
        _transcriptFilter.isNotEmpty) {
      return;
    }
    if (!_transcriptScroll.hasClients) return;
    _lastFollowedCue = idx;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted || !_transcriptScroll.hasClients) return;
      final position = _transcriptScroll.position;
      _programmaticScroll = true;
      try {
        var box = _activeCueKey.currentContext?.findRenderObject();
        if (box == null) {
          // Not built yet (far away): jump close by estimate, then align.
          final count = _subtitles?.cues.length ?? 0;
          if (count == 0) return;
          final estimate =
              (position.maxScrollExtent + position.viewportDimension) *
                  idx /
                  count -
              position.viewportDimension * 0.3;
          position.jumpTo(estimate.clamp(0.0, position.maxScrollExtent));
          await WidgetsBinding.instance.endOfFrame;
          if (!mounted) return;
          box = _activeCueKey.currentContext?.findRenderObject();
        }
        if (box != null && _transcriptScroll.hasClients) {
          await _transcriptScroll.position.ensureVisible(
            box,
            alignment: 0.3,
            duration: Motion.slow,
            curve: Motion.standard,
          );
        }
      } finally {
        _programmaticScroll = false;
      }
    });
  }

  Future<void> _onPlaybackTick() async {
    final c = _controller;
    if (!mounted || c == null || _loading || _qualityBusy || _error != null) return;
    final val = c.value;
    final a = _audioController;
    if (val.hasError || (a?.value.hasError ?? false)) {
      if (_usingAdaptive && _resolved != null) {
        _usingAdaptive = false;
        await _init(
          directFallback: _resolved,
          resumeSec: _positionSec,
          autoPlay: _wantsPlayback,
        );
      } else {
        _setWakelock(false);
        setState(() => _error = AppStrings.of(context).tr('playback_failed'));
      }
      return;
    }
    if (!val.isInitialized) return;
    if (!_wantsPlayback && (val.isPlaying || a?.value.isPlaying == true)) {
      await _pause();
      return;
    }
    if (val.isCompleted && !_finished && _ownsPlayback && _resolved?.isLive != true) {
      _finished = true;
      _positionSec = val.position.inMilliseconds / 1000.0;
      unawaited(_flushProgress(state: 'paused', isFinal: true));
      await _stop();
      return;
    }

    final posSec = val.position.inMilliseconds / 1000.0;
    final durSec = val.duration > Duration.zero
        ? val.duration.inMilliseconds / 1000.0
        : (_resolved?.durationSec ?? _durationSec);
    var bufferedSec = _bufferedSec;
    if (val.buffered.isNotEmpty) {
      bufferedSec = val.buffered.last.end.inMilliseconds / 1000.0;
    }

    // Keep split video + audio controllers synchronized.
    if (a != null && a.value.isInitialized) {
      bool canResume() => mounted && _wantsPlayback && _controller == c && !_qualityBusy;
      final aVal = a.value;
      if (aVal.isBuffering && val.isPlaying && !_heldForAudio) {
        _heldForAudio = true;
        await c.pause();
      } else if (_wantsPlayback && !aVal.isBuffering && _heldForAudio) {
        _heldForAudio = false;
        await a.seekTo(val.position);
        if (!canResume()) return;
        await c.play();
        if (!aVal.isPlaying && canResume()) await a.play();
      } else if (val.isBuffering && aVal.isPlaying && !_heldForVideo) {
        _heldForVideo = true;
        await a.pause();
      } else if (!val.isBuffering && _heldForVideo) {
        _heldForVideo = false;
        await a.seekTo(val.position);
        if (val.isPlaying && canResume()) await a.play();
      } else if (val.isPlaying &&
          aVal.isPlaying &&
          !val.isBuffering &&
          !aVal.isBuffering) {
        final driftMs = (aVal.position - val.position).inMilliseconds.abs();
        final now = DateTime.now();
        if (driftMs > 350 &&
            now.difference(_lastAudioSyncAt).inMilliseconds >= 1500) {
          _lastAudioSyncAt = now;
          await a.seekTo(val.position);
        }
      } else if (val.isPlaying &&
          !aVal.isPlaying &&
          !aVal.isBuffering &&
          !_heldForVideo) {
        await a.seekTo(val.position);
        if (canResume()) await a.play();
      }
    }

    final playing = _wantsPlayback && (c.value.isPlaying || _heldForAudio);
    final buffering = val.isBuffering || (a?.value.isBuffering ?? false);

    if (!mounted || c != _controller || _qualityBusy) return;
    if (mounted) {
      setState(() {
        _positionSec = posSec;
        if (durSec > 0) _durationSec = durSec;
        _bufferedSec = bufferedSec;
        _isPlaying = playing;
        _isBuffering = buffering;
      });
      _setWakelock(playing);
      final cues = _subtitles?.cues;
      if (cues != null && cues.isNotEmpty) {
        _maybeFollowTranscript(TranscriptCue.activeIndexAt(cues, posSec));
      }
    }

    // SponsorBlock auto-skip (skip each segment once per session).
    if (_skipSponsors && playing) {
      final sponsor = SponsorSegment.activeAt(_segments, posSec);
      if (sponsor != null) {
        final key = (sponsor.start * 10).round();
        if (_skippedSegmentStarts.add(key)) {
          await _seekTo(Duration(milliseconds: (sponsor.end * 1000).round()));
          if (mounted) {
            final s = AppStrings.of(context);
            HapticFeedback.lightImpact();
            showAppSnack(
              context,
              s.tr('skipped_segment', {
                'category': s.segmentCategory(sponsor.category),
              }),
              duration: const Duration(seconds: 2),
            );
          }
        }
      }
    }

    VideoNotifications.instance.mediaHandler?.updateNowPlaying(
      widget.video.copyWith(title: _effectiveTitle, channel: _effectiveChannel),
      duration: val.duration,
      position: val.position,
      playing: playing,
    );

    // Throttled progress sync (every 10s while playing, instead of every tick).
    final now = DateTime.now();
    if (playing &&
        posSec >= 2.0 &&
        now.difference(_lastProgressSentAt).inSeconds >= 10) {
      await _flushProgress(state: 'playing');
    }
    if (mounted && _ownsPlayback) unawaited(_sendContinuityHeartbeat());
  }

  Future<void> _flushProgress({
    required String state,
    bool isFinal = false,
  }) async {
    if (!_ownsPlayback || _resolved?.isLive == true) return;
    final posSec = _positionSec;
    final durSec = _durationSec;
    if (posSec < 2.0 && !isFinal) return;
    _lastProgressSentAt = DateTime.now();
    await widget.api.reportWatchProgress(
      widget.video.copyWith(title: _effectiveTitle, channel: _effectiveChannel),
      positionSec: posSec,
      durationSec: durSec,
      state: state,
      isFinal: isFinal || (durSec > 0 && posSec >= durSec * 0.92),
    );
    if (!_historySynced && mounted) {
      setState(() => _historySynced = true);
    }
  }

  ContinuitySnapshot _currentSnapshot({bool? pausedOverride}) {
    return ContinuitySnapshot(
      mediaType: 'video',
      itemId: widget.video.id,
      title: _effectiveTitle,
      subtitle: _effectiveChannel,
      artworkUrl: widget.video.bestThumbnail,
      positionSec: _positionSec,
      durationSec: _durationSec,
      paused: pausedOverride ??
          (!_wantsPlayback || (!_isPlaying && !_isBuffering && !_heldForAudio && !_heldForVideo)),
      userKey: widget.userKey,
      sourceDeviceId: widget.deviceId,
      sourceDeviceName: widget.deviceName,
    );
  }

  Future<void> _sendContinuityHeartbeat({bool force = false}) async {
    final service = widget.continuity;
    if (service == null || !service.ownsPlayback || !mounted) return;
    final now = DateTime.now();
    if (!force && now.difference(_lastHeartbeatAt).inSeconds < 5) return;
    _lastHeartbeatAt = now;
    await service.report(_currentSnapshot());
  }

  Future<void> _toggleCaptions() async {
    final s = AppStrings.of(context);
    if (_captionsEnabled) {
      setState(() => _captionsEnabled = false);
      _showHud(s.tr('captions_off'));
      return;
    }
    if (_subtitles != null && _subtitles!.cues.isNotEmpty) {
      setState(() => _captionsEnabled = true);
      _showHud(s.tr('captions_on'));
      return;
    }
    await _generateAutoSubtitles(enableCaptionsAfter: true);
  }

  Future<void> _loadTranscriptLanguage(String language) async {
    setState(() {
      _subtitlesLoading = true;
      _subtitlesError = null;
      _selectedCaptionLang = language;
    });
    try {
      final result = await widget.api.transcript(
        widget.video.id,
        language: language,
      );
      if (!mounted) return;
      setState(() {
        if (result != null) {
          _subtitles = result;
        }
        _subtitlesLoading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _subtitlesError = friendlyError(e, AppStrings.of(context));
        _subtitlesLoading = false;
      });
    }
  }

  Future<void> _generateAutoSubtitles({
    bool enableCaptionsAfter = false,
    bool force = false,
  }) async {
    if (_subtitlesLoading) return;
    final s = AppStrings.of(context);
    setState(() {
      _subtitlesLoading = true;
      _subtitlesError = null;
    });
    if (enableCaptionsAfter && mounted) {
      showAppSnack(
        context,
        s.tr('generating_captions'),
        duration: const Duration(seconds: 3),
      );
    }
    try {
      final result = await widget.api.generateAutoSubtitles(
        widget.video.id,
        language: _selectedCaptionLang,
        force: force,
      );
      if (!mounted) return;
      setState(() {
        _subtitles = result;
        _selectedCaptionLang = result.language;
        _subtitlesLoading = false;
        if (enableCaptionsAfter && result.cues.isNotEmpty) {
          _captionsEnabled = true;
        }
      });
      showAppSnack(
        context,
        s.tr('captions_ready'),
        duration: const Duration(seconds: 2),
      );
    } on UnauthorizedException {
      if (mounted) {
        widget.onUnauthorized?.call();
        Navigator.of(context).maybePop();
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _subtitlesError = friendlyError(e, AppStrings.of(context));
        _subtitlesLoading = false;
      });
      showAppSnack(
        context,
        s.tr('captions_failed', {'error': friendlyError(e, s)}),
      );
    }
  }

  Future<void> _openTvSheet() async {
    final s = AppStrings.of(context);
    try {
      final results = await Future.wait([
        widget.api
            .continuitySessions(deviceId: widget.deviceId)
            .then((result) => result.sessions),
        widget.api.tvDevices().catchError((_) => <TvTarget>[]),
      ]);
      if (!mounted) return;
      final contSessions = (results[0] as List<ContinuitySession>)
          .where((sess) => sess.isTv && !sess.isSelf)
          .toList();
      final legacyTvs = results[1] as List<TvTarget>;

      // Merge TVs by deviceId, preferring Continuity sessions (which support exact-position handoff + queue).
      final byId =
          <
            String,
            ({String id, String name, bool online, bool hasContinuity})
          >{};
      for (final tv in legacyTvs) {
        if (tv.device.isEmpty) continue;
        byId[tv.device] = (
          id: tv.device,
          name: tv.name,
          online: tv.online,
          hasContinuity: false,
        );
      }
      for (final cs in contSessions) {
        if (cs.deviceId.isEmpty) continue;
        byId[cs.deviceId] = (
          id: cs.deviceId,
          name: cs.deviceName.isNotEmpty
              ? cs.deviceName
              : (byId[cs.deviceId]?.name ?? 'TV'),
          online: cs.online,
          hasContinuity: true,
        );
      }

      if (byId.isEmpty) {
        showAppSnack(context, s.tr('no_paired_tvs'));
        return;
      }

      final targets = byId.values.toList()
        ..sort(
          (a, b) => (a.online == b.online)
              ? a.name.compareTo(b.name)
              : (a.online ? -1 : 1),
        );

      await showModalBottomSheet<void>(
        context: context,
        useSafeArea: true,
        builder: (ctx) {
          final scheme = Theme.of(ctx).colorScheme;
          return ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.fromLTRB(
              Insets.sm,
              0,
              Insets.sm,
              Insets.lg,
            ),
            children: [
              SheetHeader(
                title: s.tr('continue_on_tv'),
                subtitle: s.tr('tv_sheet_hint'),
                icon: Icons.tv_rounded,
              ),
              for (final tv in targets)
                ListTile(
                  leading: Badge(
                    smallSize: 10,
                    backgroundColor: tv.online ? Colors.green : scheme.outline,
                    child: Icon(
                      Icons.tv_rounded,
                      color: tv.online
                          ? scheme.primary
                          : scheme.onSurfaceVariant,
                    ),
                  ),
                  title: Text(
                    tv.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  subtitle: Text(
                    '${tv.online ? s.tr('tv_online') : s.tr('tv_offline')} · '
                    '${tv.hasContinuity ? s.tr('tv_handoff_hint', {'time': formatSeconds(_positionSec)}) : s.tr('tv_open_hint')}',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  onTap: !tv.online ? null : () {
                    HapticFeedback.lightImpact();
                    Navigator.pop(ctx);
                    unawaited(
                      _handoffToTv(
                        tv.id,
                        tv.name,
                        preferContinuity: tv.hasContinuity,
                      ),
                    );
                  },
                  trailing: tv.hasContinuity
                      ? PopupMenuButton<String>(
                          tooltip: s.tr('add_to_tv_queue'),
                          icon: const Icon(Icons.queue_play_next_rounded),
                          onSelected: (mode) {
                            Navigator.pop(ctx);
                            unawaited(_queueOnTv(tv.id, tv.name, mode));
                          },
                          itemBuilder: (_) => [
                            PopupMenuItem(
                              value: 'next',
                              child: Text(s.tr('queue_next')),
                            ),
                            PopupMenuItem(
                              value: 'later',
                              child: Text(s.tr('queue_later')),
                            ),
                          ],
                        )
                      : null,
                ),
            ],
          );
        },
      );
    } catch (e) {
      if (mounted) {
        showAppSnack(
          context,
          s.tr('send_to_tv_failed', {'error': friendlyError(e, s)}),
        );
      }
    }
  }

  Future<void> _handoffToTv(
    String tvId,
    String tvName, {
    required bool preferContinuity,
  }) async {
    if (_sendingToTv) return;
    _sendingToTv = true;
    final s = AppStrings.of(context);
    try {
      if (preferContinuity) {
        final revision = widget.continuity?.revision;
        final latest = await widget.api.continuitySessions(deviceId: widget.deviceId);
        if (!mounted) return;
        final source = latest.video;
        if (!_ownsPlayback && (source == null || source.itemId != widget.video.id)) {
          throw Exception(s.tr('playback_failed'));
        }
        final snapshot = source != null && source.sourceDeviceId != widget.deviceId
            ? source.at(latest.serverTime)
            : _currentSnapshot();
        if (snapshot.itemId != widget.video.id) throw Exception(s.tr('playback_failed'));
        await widget.api.continuityHandoff(targetDeviceId: tvId, snapshot: snapshot);
        if (!mounted) return;
        // A timeout/conflict must never open the video twice or pause a source.
        if (snapshot.sourceDeviceId == widget.deviceId &&
            revision == widget.continuity?.revision) {
          widget.continuity?.movedAway();
        }
      } else {
        // Legacy launchers cannot ACK. Wait for the TV to claim playback.
        await widget.api.sendVideoToTv(tvId, widget.video.id);
      }
      final message = s.tr(preferContinuity ? 'sent_to_tv' : 'sent_to_tv_fallback', {'device': tvName});
      await VideoNotifications.instance.notifyEvent(message, _effectiveTitle);
      if (mounted) showAppSnack(context, message);
    } catch (e) {
      if (mounted) {
        final message = e is ApiException && (e.statusCode == 404 || e.statusCode == 409)
            ? s.tr('playback_failed')
            : friendlyError(e, s);
        showAppSnack(context, s.tr('send_to_tv_failed', {'error': message}));
      }
    } finally {
      _sendingToTv = false;
    }
  }

  Future<void> _queueOnTv(String tvId, String tvName, String mode) async {
    final s = AppStrings.of(context);
    try {
      await widget.api.continuityQueueAdd(
        targetDeviceId: tvId,
        mode: mode,
        item: ContinuityQueueItem(
          mediaType: 'video',
          itemId: widget.video.id,
          title: _effectiveTitle,
          subtitle: _effectiveChannel,
          artworkUrl: widget.video.bestThumbnail,
        ),
      );
      if (mounted) {
        showAppSnack(context, s.tr('queued_on_tv', {'device': tvName}));
      }
    } catch (e) {
      if (mounted) {
        showAppSnack(
          context,
          s.tr('send_to_tv_failed', {'error': friendlyError(e, s)}),
        );
      }
    }
  }

  Future<void> _setRating(String value) async {
    final s = AppStrings.of(context);
    final prev = _rating;
    final next = prev == value ? 'none' : value;
    setState(() => _rating = next);
    try {
      final updated = await widget.api.setRating(widget.video.id, next);
      if (mounted) setState(() => _rating = updated ?? next);
    } catch (e) {
      if (mounted) {
        setState(() => _rating = prev);
        showAppSnack(
          context,
          s.tr('rating_failed', {'error': friendlyError(e, s)}),
        );
      }
    }
  }

  Future<void> _reloadComments({String? sort}) async {
    final nextSort = sort ?? _commentSort;
    setState(() {
      _commentSort = nextSort;
      _commentsLoading = true;
    });
    try {
      final fresh = await widget.api.comments(
        widget.video.id,
        sort: nextSort,
        refresh: sort == null,
      );
      if (mounted) {
        setState(() {
          _comments = fresh;
          _commentsLoading = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _commentsLoading = false);
    }
  }

  Future<void> _submitComment() async {
    final text = _commentCtrl.text.trim();
    if (text.isEmpty || _postingComment) return;
    final s = AppStrings.of(context);
    setState(() => _postingComment = true);
    try {
      await widget.api.postComment(
        widget.video.id,
        text,
        parentId: _replyTarget?.id,
      );
      _commentCtrl.clear();
      if (mounted) {
        setState(() => _replyTarget = null);
        showAppSnack(context, s.tr('comment_posted'));
      }
      await _reloadComments();
    } catch (e) {
      if (mounted) {
        showAppSnack(
          context,
          s.tr('comment_failed', {'error': friendlyError(e, s)}),
        );
      }
    } finally {
      if (mounted) setState(() => _postingComment = false);
    }
  }

  String _qualityLabel(int h) =>
      h == 0 ? AppStrings.of(context).tr('quality_auto') : '${h}p${h >= 2160
          ? ' 4K'
          : h >= 1080
          ? ' HD'
          : ''}';

  /// One tidy sheet for quality, speed, captions and segment skipping.
  Future<void> _showPlaybackSettings() async {
    final s = AppStrings.of(context);
    HapticFeedback.selectionClick();
    _hideControlsTimer?.cancel();
    final action = await showModalBottomSheet<String>(
      context: context,
      useSafeArea: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheet) => ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.only(bottom: Insets.lg),
          children: [
            SheetHeader(
              title: s.tr('playback_settings'),
              icon: Icons.tune_rounded,
            ),
            ListTile(
              leading: const Icon(Icons.high_quality_outlined),
              title: Text(s.tr('quality')),
              subtitle: Text(_qualityLabel(_selectedHeight)),
              trailing: const Icon(Icons.chevron_right_rounded),
              onTap: () => Navigator.pop(ctx, 'quality'),
            ),
            ListTile(
              leading: const Icon(Icons.speed_rounded),
              title: Text(s.tr('speed')),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(_speedLabel(_speed, s)),
                  const Icon(Icons.chevron_right_rounded),
                ],
              ),
              onTap: () => Navigator.pop(ctx, 'speed'),
            ),
            SwitchListTile(
              secondary: const Icon(Icons.closed_caption_outlined),
              title: Text(s.tr('captions')),
              value: _captionsEnabled,
              onChanged: _subtitlesLoading
                  ? null
                  : (_) async {
                      await _toggleCaptions();
                      setSheet(() {});
                    },
            ),
            SwitchListTile(
              secondary: const Icon(Icons.fast_forward_outlined),
              title: Text(s.tr('segments_auto_skip')),
              subtitle: Text(s.tr('sponsorblock_subtitle')),
              value: _skipSponsors,
              onChanged: (v) {
                setState(() => _skipSponsors = v);
                setSheet(() {});
              },
            ),
          ],
        ),
      ),
    );
    if (!mounted) return;
    if (action == 'quality') {
      await _showQualityPicker();
    } else if (action == 'speed') {
      await _showSpeedPicker();
    } else {
      _scheduleHideControls();
    }
  }

  Future<void> _showQualityPicker() async {
    final s = AppStrings.of(context);
    final heights = (_resolved?.availableHeights.isNotEmpty == true)
        ? _resolved!.availableHeights
        : const [1080, 720, 480, 360];
    final chosen = await showModalBottomSheet<int>(
      context: context,
      useSafeArea: true,
      builder: (ctx) => ListView(
        shrinkWrap: true,
        padding: const EdgeInsets.only(bottom: Insets.lg),
        children: [
          SheetHeader(
            title: s.tr('quality'),
            icon: Icons.high_quality_outlined,
          ),
          for (final h in [0, ...heights])
            ListTile(
              selected: h == _selectedHeight,
              title: Text(_qualityLabel(h)),
              trailing: h == _selectedHeight
                  ? const Icon(Icons.check_rounded)
                  : null,
              onTap: () => Navigator.pop(ctx, h),
            ),
        ],
      ),
    );
    if (!mounted) return;
    if (chosen != null && chosen != _selectedHeight) {
      HapticFeedback.selectionClick();
      await _init(
        height: chosen,
        resumeSec: _positionSec,
        autoPlay: _wantsPlayback,
      );
    } else {
      _scheduleHideControls();
    }
  }

  Future<void> _showSpeedPicker() async {
    final s = AppStrings.of(context);
    final chosen = await showModalBottomSheet<double>(
      context: context,
      useSafeArea: true,
      builder: (ctx) => ListView(
        shrinkWrap: true,
        padding: const EdgeInsets.only(bottom: Insets.lg),
        children: [
          SheetHeader(title: s.tr('speed'), icon: Icons.speed_rounded),
          for (final sp in _speeds)
            ListTile(
              selected: (sp - _speed).abs() < 0.01,
              title: Text(_speedLabel(sp, s)),
              trailing: (sp - _speed).abs() < 0.01
                  ? const Icon(Icons.check_rounded)
                  : null,
              onTap: () => Navigator.pop(ctx, sp),
            ),
        ],
      ),
    );
    if (chosen != null) {
      HapticFeedback.selectionClick();
      await _setSpeed(chosen);
    }
    _scheduleHideControls();
  }

  @override
  void dispose() {
    _loadGeneration++;
    _extrasGeneration++;
    _tick?.cancel();
    _hudTimer?.cancel();
    _hideControlsTimer?.cancel();
    _seekFlashTimer?.cancel();
    if (_wakelockOn) {
      unawaited(WakelockPlus.disable().catchError((Object _) {}));
    }
    unawaited(_flushProgress(state: 'paused'));
    widget.continuity?.onDisplaced = null;
    widget.continuity?.onReturn = null;
    unawaited(widget.continuity?.release());
    VideoNotifications.instance.mediaHandler?.detachCallbacks();
    // Always restore system bars and free rotation for the rest of the app.
    unawaited(SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge));
    unawaited(SystemChrome.setPreferredOrientations(_allOrientations));
    _controller?.dispose();
    _audioController?.dispose();
    _commentCtrl.dispose();
    _transcriptFilterCtrl.dispose();
    _transcriptScroll.dispose();
    super.dispose();
  }

  Widget _poster({double dim = 0.45, bool hero = true}) {
    final thumb = VideoThumbnail(
      video: widget.video,
      headers: widget.api.authHeaders,
      showOverlays: false,
    );
    return Stack(
      fit: StackFit.expand,
      children: [
        if (hero && widget.heroTag != null)
          Hero(tag: widget.heroTag!, child: thumb)
        else
          thumb,
        ColoredBox(color: Colors.black.withValues(alpha: dim)),
      ],
    );
  }

  Widget _buildErrorView(AppStrings s, {required bool fullscreen}) {
    return Stack(
      fit: StackFit.expand,
      children: [
        _poster(dim: 0.8, hero: false),
        SafeArea(
          top: fullscreen,
          bottom: fullscreen,
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(Insets.lg),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(
                    Icons.error_outline_rounded,
                    color: NoemtTheme.onVideoMuted,
                    size: 32,
                  ),
                  const SizedBox(height: Insets.sm),
                  Text(
                    s.tr('playback_error_title'),
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      color: NoemtTheme.onVideo,
                      fontWeight: FontWeight.w700,
                      fontSize: 15,
                    ),
                  ),
                  const SizedBox(height: Insets.xs),
                  Text(
                    _error!,
                    textAlign: TextAlign.center,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: NoemtTheme.onVideoMuted,
                      fontSize: 13,
                    ),
                  ),
                  const SizedBox(height: Insets.md),
                  Wrap(
                    alignment: WrapAlignment.center,
                    spacing: Insets.sm,
                    runSpacing: Insets.sm,
                    children: [
                      FilledButton.icon(
                        onPressed: () {
                          HapticFeedback.lightImpact();
                          _init(
                            height: _selectedHeight,
                            refresh: true,
                            resumeSec: _positionSec,
                          );
                        },
                        icon: const Icon(Icons.refresh_rounded),
                        label: Text(s.tr('retry')),
                      ),
                      if (fullscreen)
                        TextButton(
                          style: TextButton.styleFrom(
                            foregroundColor: NoemtTheme.onVideo,
                          ),
                          onPressed: () => _setFullscreen(false),
                          child: Text(s.tr('exit_fullscreen')),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _overlayIconButton({
    required IconData icon,
    required String tooltip,
    required VoidCallback onPressed,
    double size = 24,
    Color color = NoemtTheme.onVideo,
  }) {
    return IconButton(
      tooltip: tooltip,
      color: color,
      iconSize: size,
      onPressed: onPressed,
      icon: Icon(icon),
    );
  }

  Widget _buildControlsOverlay(AppStrings s, {required bool fullscreen}) {
    return MediaQuery.withClampedTextScaling(
      maxScaleFactor: 1.4,
      child: LayoutBuilder(
        builder: (context, box) => _buildControlsOverlayContent(
          s,
          fullscreen: fullscreen,
          // Small phones: the 16:9 stage is too short for three rows.
          compact: !fullscreen && box.maxHeight < 200,
        ),
      ),
    );
  }

  Widget _buildControlsOverlayContent(
    AppStrings s, {
    required bool fullscreen,
    required bool compact,
  }) {
    final isLive = _resolved?.isLive ?? false;
    final chapters = _effectiveChapters;
    final activeChapter = VideoChapter.activeAt(chapters, _positionSec);
    const timeStyle = TextStyle(
      color: NoemtTheme.onVideo,
      fontSize: 12,
      fontWeight: FontWeight.w600,
      fontFeatures: [FontFeature.tabularFigures()],
    );

    final playButton = AnimatedSwitcher(
      duration: Motion.fast,
      transitionBuilder: (child, anim) => ScaleTransition(
        scale: anim,
        child: FadeTransition(opacity: anim, child: child),
      ),
      child: (_isBuffering || _qualityBusy)
          ? const SizedBox(
              key: ValueKey('buffering'),
              width: 64,
              height: 64,
              child: Padding(
                padding: EdgeInsets.all(14),
                child: CircularProgressIndicator(
                  color: NoemtTheme.onVideo,
                  strokeWidth: 3,
                ),
              ),
            )
          : Material(
              key: ValueKey(_isPlaying),
              color: NoemtTheme.videoScrim,
              shape: const CircleBorder(),
              child: IconButton(
                tooltip: _isPlaying ? s.tr('pause') : s.tr('play'),
                color: NoemtTheme.onVideo,
                iconSize: compact ? 32 : 40,
                padding: EdgeInsets.all(compact ? Insets.xs : Insets.sm),
                onPressed: () {
                  HapticFeedback.lightImpact();
                  _togglePlayPause();
                },
                icon: Icon(
                  _isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded,
                ),
              ),
            ),
    );

    // The scrim does not take touches: taps on empty areas reach the gesture
    // layer below (tap to hide, double-tap to seek); buttons react instantly.
    return Stack(
      fit: StackFit.expand,
      children: [
        // A flat dim behind the controls, for legibility only.
        const IgnorePointer(child: ColoredBox(color: NoemtTheme.videoScrim)),
        SafeArea(
          top: fullscreen,
          bottom: fullscreen,
          left: fullscreen,
          right: fullscreen,
          child: Column(
            children: [
              // Top bar
              if (!compact)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: Insets.xs),
                  child: Row(
                    children: [
                      if (fullscreen)
                        _overlayIconButton(
                          icon: Icons.arrow_back_rounded,
                          tooltip: s.tr('exit_fullscreen'),
                          onPressed: () => _setFullscreen(false),
                        ),
                      Expanded(
                        child: fullscreen
                            ? Text(
                                _effectiveTitle,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: NoemtTheme.onVideo,
                                  fontWeight: FontWeight.w600,
                                  fontSize: 15,
                                ),
                              )
                            : const SizedBox.shrink(),
                      ),
                      if (_historySynced && fullscreen)
                        Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: Insets.sm,
                          ),
                          child: Icon(
                            Icons.cloud_done_rounded,
                            color: NoemtTheme.onVideoMuted,
                            size: 18,
                            semanticLabel: s.tr('history_synced'),
                          ),
                        ),
                      _overlayIconButton(
                        icon: _muted
                            ? Icons.volume_off_rounded
                            : Icons.volume_up_rounded,
                        tooltip: _muted ? s.tr('unmute') : s.tr('mute'),
                        size: 22,
                        onPressed: () {
                          HapticFeedback.selectionClick();
                          _toggleMute();
                        },
                      ),
                    ],
                  ),
                ),
              const Spacer(),
              // Transport
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  if (!isLive)
                    _overlayIconButton(
                      icon: Icons.replay_10_rounded,
                      tooltip: s.tr('rewind_10'),
                      size: compact ? 28 : 32,
                      onPressed: () => _seekBy(const Duration(seconds: -10)),
                    ),
                  SizedBox(
                    width: fullscreen
                        ? Insets.xxl * 2
                        : (compact ? Insets.lg : Insets.xl),
                  ),
                  playButton,
                  SizedBox(
                    width: fullscreen
                        ? Insets.xxl * 2
                        : (compact ? Insets.lg : Insets.xl),
                  ),
                  if (!isLive)
                    _overlayIconButton(
                      icon: Icons.forward_10_rounded,
                      tooltip: s.tr('forward_10'),
                      size: compact ? 28 : 32,
                      onPressed: () => _seekBy(const Duration(seconds: 10)),
                    ),
                ],
              ),
              const Spacer(),
              // Bottom: time + actions, then scrubber
              Padding(
                padding: EdgeInsets.fromLTRB(
                  Insets.sm,
                  0,
                  Insets.xs,
                  fullscreen ? Insets.xs : 0,
                ),
                child: Row(
                  children: [
                    const SizedBox(width: Insets.xs),
                    if (isLive)
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: Insets.sm,
                          vertical: Insets.xxs,
                        ),
                        decoration: BoxDecoration(
                          color: Theme.of(context).colorScheme.primary,
                          borderRadius: Radii.xsAll,
                        ),
                        child: Text(
                          s.tr('live_badge'),
                          style: TextStyle(
                            color: Theme.of(context).colorScheme.onPrimary,
                            fontSize: 11,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      )
                    else
                      const SizedBox.shrink(),
                    Expanded(
                      child: Padding(
                        padding: EdgeInsets.only(left: isLive ? Insets.sm : 0),
                        child: Text.rich(
                          TextSpan(
                            children: [
                              if (!isLive) ...[
                                TextSpan(text: formatSeconds(_positionSec)),
                                TextSpan(
                                  text: ' / ${formatSeconds(_durationSec)}',
                                  style: const TextStyle(
                                    color: NoemtTheme.onVideoMuted,
                                  ),
                                ),
                              ],
                              if (activeChapter != null &&
                                  activeChapter.title.isNotEmpty)
                                TextSpan(
                                  text:
                                      '${isLive ? '' : '  ·  '}${activeChapter.title}',
                                  style: const TextStyle(
                                    color: NoemtTheme.onVideoMuted,
                                    fontWeight: FontWeight.w400,
                                  ),
                                ),
                            ],
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: timeStyle,
                        ),
                      ),
                    ),
                    IconButton(
                      tooltip: _captionsEnabled
                          ? s.tr('captions_off')
                          : s.tr('captions_on'),
                      color: _captionsEnabled
                          ? Theme.of(context).colorScheme.primary
                          : NoemtTheme.onVideo,
                      iconSize: 22,
                      icon: _subtitlesLoading
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: NoemtTheme.onVideo,
                              ),
                            )
                          : Icon(
                              _captionsEnabled
                                  ? Icons.closed_caption_rounded
                                  : Icons.closed_caption_off_outlined,
                            ),
                      onPressed: () {
                        HapticFeedback.selectionClick();
                        _toggleCaptions();
                      },
                    ),
                    _overlayIconButton(
                      icon: Icons.tune_rounded,
                      tooltip: '${s.tr('quality')} · ${s.tr('speed')}',
                      size: 22,
                      onPressed: _showPlaybackSettings,
                    ),
                    _overlayIconButton(
                      icon: fullscreen
                          ? Icons.fullscreen_exit_rounded
                          : Icons.fullscreen_rounded,
                      tooltip: fullscreen
                          ? s.tr('exit_fullscreen')
                          : s.tr('fullscreen'),
                      size: 26,
                      onPressed: () => _setFullscreen(!fullscreen),
                    ),
                  ],
                ),
              ),
              if (!isLive)
                Padding(
                  padding: EdgeInsets.fromLTRB(
                    Insets.xs,
                    0,
                    Insets.xs,
                    fullscreen ? Insets.sm : 0,
                  ),
                  child: SeekBar(
                    positionSec: _positionSec,
                    durationSec: _durationSec,
                    bufferedSec: _bufferedSec,
                    chapters: chapters,
                    segments: _segments,
                    semanticsLabel: s.tr('playback_position'),
                    onDragStart: () {
                      _scrubbing = true;
                      _hideControlsTimer?.cancel();
                    },
                    onDragEnd: () {
                      _scrubbing = false;
                      _scheduleHideControls();
                    },
                    onSeek: (sec) =>
                        _seekTo(Duration(milliseconds: (sec * 1000).round())),
                  ),
                )
              else
                const SizedBox(height: Insets.sm),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildPlayerSurface({required bool fullscreen}) {
    final s = AppStrings.of(context);
    final c = _controller;
    final activeCue = _captionsEnabled && _subtitles != null
        ? TranscriptCue.activeAt(_subtitles!.cues, _positionSec)
        : null;
    final captionBottom = _controlsVisible
        ? (fullscreen ? 120.0 : 96.0)
        : (fullscreen ? 28.0 : 14.0);

    return LayoutBuilder(
      builder: (ctx, constraints) {
        final gestureLayer = GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () {
            if (_controlsVisible && _isPlaying) {
              _hideControlsTimer?.cancel();
              setState(() => _controlsVisible = false);
            } else {
              _revealControls();
            }
          },
          onDoubleTapDown: (details) {
            final x = details.localPosition.dx;
            final isLive = _resolved?.isLive ?? false;
            if (!isLive && x < constraints.maxWidth * 0.35) {
              _doubleTapSeek(forward: false);
            } else if (!isLive && x > constraints.maxWidth * 0.65) {
              _doubleTapSeek(forward: true);
            } else {
              HapticFeedback.lightImpact();
              unawaited(_togglePlayPause());
            }
          },
          child: const SizedBox.expand(),
        );
        return Stack(
          fit: StackFit.expand,
          children: [
            if (c != null && c.value.isInitialized)
              Center(
                child: AspectRatio(
                  aspectRatio: c.value.aspectRatio > 0
                      ? c.value.aspectRatio
                      : 16 / 9,
                  child: VideoPlayer(c),
                ),
              )
            else
              _poster(dim: 0.3, hero: false),

            gestureLayer,

            // Buffering spinner when the controls (and their play button) are hidden.
            IgnorePointer(
              child: AnimatedOpacity(
                opacity: (_isBuffering || _qualityBusy) && !_controlsVisible
                    ? 1
                    : 0,
                duration: Motion.medium,
                child: const Center(
                  child: CircularProgressIndicator(
                    color: NoemtTheme.onVideo,
                    strokeWidth: 3,
                  ),
                ),
              ),
            ),

            // Double-tap seek feedback
            AnimatedSwitcher(
              duration: Motion.fast,
              child: _seekFlashDir == 0
                  ? const SizedBox.shrink()
                  : SeekFlash(
                      key: ValueKey('flash$_seekFlashDir'),
                      forward: _seekFlashDir > 0,
                      seconds: _seekFlashSeconds,
                    ),
            ),

            // Short HUD (speed, captions on/off, chapter jumps)
            IgnorePointer(
              child: Align(
                alignment: const Alignment(0, -0.45),
                child: AnimatedSwitcher(
                  duration: Motion.fast,
                  child: _hudLabel == null
                      ? const SizedBox.shrink()
                      : Container(
                          key: ValueKey(_hudLabel),
                          padding: const EdgeInsets.symmetric(
                            horizontal: Insets.lg,
                            vertical: Insets.sm,
                          ),
                          decoration: BoxDecoration(
                            color: NoemtTheme.videoScrimStrong,
                            borderRadius: BorderRadius.circular(Radii.xl),
                          ),
                          child: Text(
                            _hudLabel!,
                            style: const TextStyle(
                              color: NoemtTheme.onVideo,
                              fontWeight: FontWeight.w700,
                              fontSize: 15,
                            ),
                          ),
                        ),
                ),
              ),
            ),

            // Closed captions
            AnimatedPositioned(
              duration: Motion.medium,
              curve: Motion.standard,
              left: Insets.lg,
              right: Insets.lg,
              bottom: captionBottom,
              child: IgnorePointer(
                child: AnimatedSwitcher(
                  duration: Motion.fast,
                  child: activeCue == null
                      ? const SizedBox.shrink()
                      : Center(
                          key: ValueKey(activeCue.start),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: Insets.md,
                              vertical: 6,
                            ),
                            decoration: const BoxDecoration(
                              color: NoemtTheme.videoScrimStrong,
                              borderRadius: Radii.smAll,
                            ),
                            child: Text(
                              activeCue.text,
                              textAlign: TextAlign.center,
                              maxLines: 3,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: NoemtTheme.onVideo,
                                fontSize: fullscreen ? 18 : 14,
                                height: 1.3,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ),
                        ),
                ),
              ),
            ),

            // Controls (fade in/out; ignore touches while hidden)
            IgnorePointer(
              ignoring: !_controlsVisible,
              child: AnimatedOpacity(
                opacity: _controlsVisible ? 1 : 0,
                duration: Motion.medium,
                curve: Motion.standard,
                child: _buildControlsOverlay(s, fullscreen: fullscreen),
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _buildVideoStage({required bool fullscreen}) {
    final s = AppStrings.of(context);
    final Widget content;
    if (_loading) {
      content = Stack(
        key: const ValueKey('loading'),
        fit: StackFit.expand,
        children: [
          _poster(),
          const Center(
            child: CircularProgressIndicator(
              color: NoemtTheme.onVideo,
              strokeWidth: 3,
            ),
          ),
        ],
      );
    } else if (_error != null) {
      content = KeyedSubtree(
        key: const ValueKey('error'),
        child: _buildErrorView(s, fullscreen: fullscreen),
      );
    } else {
      content = KeyedSubtree(
        key: const ValueKey('ready'),
        child: _buildPlayerSurface(fullscreen: fullscreen),
      );
    }
    final stage = ColoredBox(
      color: NoemtTheme.videoBackground,
      child: AnimatedSwitcher(
        duration: Motion.medium,
        layoutBuilder: (current, previous) =>
            Stack(fit: StackFit.expand, children: [...previous, ?current]),
        child: content,
      ),
    );
    if (fullscreen) return stage;
    return AspectRatio(aspectRatio: 16 / 9, child: stage);
  }

  Widget _sectionTitle(String text, {Widget? trailing}) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: Insets.sm),
      child: Row(
        children: [
          Flexible(child: Text(text, style: theme.textTheme.titleMedium)),
          if (trailing != null) ...[const SizedBox(width: Insets.sm), trailing],
        ],
      ),
    );
  }

  Widget _buildOverviewSection() {
    final s = AppStrings.of(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final res = _resolved;
    final chapters = _effectiveChapters;
    final activeChapterIdx = VideoChapter.activeIndexAt(chapters, _positionSec);

    final metaParts = <String>[
      if (_effectiveChannel.isNotEmpty) _effectiveChannel,
      if (res?.viewCount != null && res!.viewCount! > 0)
        s.tr('views_count', {
          'count': formatCompactCount(res.viewCount!, isDe: s.isDe),
        })
      else if (widget.video.views.isNotEmpty)
        widget.video.views,
      if (widget.video.published.isNotEmpty) widget.video.published,
    ];

    return ListView(
      padding: const EdgeInsets.fromLTRB(
        Insets.lg,
        Insets.lg,
        Insets.lg,
        Insets.xxl,
      ),
      children: [
        Text(
          _effectiveTitle,
          style: theme.textTheme.headlineSmall?.copyWith(height: 1.15),
        ),
        const SizedBox(height: Insets.sm),
        if (metaParts.isNotEmpty)
          Text(
            metaParts.join(' · '),
            style: theme.textTheme.bodySmall?.copyWith(
              color: scheme.onSurfaceVariant,
            ),
          ),
        const SizedBox(height: Insets.lg),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          clipBehavior: Clip.none,
          child: Row(
            spacing: Insets.sm,
            children: [
              FilterChip(
                showCheckmark: false,
                avatar: Icon(
                  _rating == 'like'
                      ? Icons.thumb_up_rounded
                      : Icons.thumb_up_outlined,
                  size: 18,
                ),
                label: Text(
                  res?.likeCount != null && res!.likeCount! > 0
                      ? '${s.tr('like')} · ${formatCompactCount(res.likeCount!, isDe: s.isDe)}'
                      : s.tr('like'),
                ),
                selected: _rating == 'like',
                onSelected: (_) {
                  HapticFeedback.lightImpact();
                  _setRating('like');
                },
              ),
              FilterChip(
                showCheckmark: false,
                avatar: Icon(
                  _rating == 'dislike'
                      ? Icons.thumb_down_rounded
                      : Icons.thumb_down_outlined,
                  size: 18,
                ),
                label: Text(s.tr('dislike')),
                selected: _rating == 'dislike',
                onSelected: (_) {
                  HapticFeedback.lightImpact();
                  _setRating('dislike');
                },
              ),
              ActionChip(
                avatar: const Icon(Icons.tv_rounded, size: 18),
                label: Text(s.tr('continue_on_tv')),
                onPressed: _openTvSheet,
              ),
              FilterChip(
                showCheckmark: false,
                avatar: Icon(
                  _captionsEnabled
                      ? Icons.closed_caption_rounded
                      : Icons.closed_caption_off_outlined,
                  size: 18,
                ),
                label: Text(s.tr('captions')),
                selected: _captionsEnabled,
                onSelected: (_) {
                  HapticFeedback.selectionClick();
                  _toggleCaptions();
                },
              ),
              if (_historySynced)
                Chip(
                  avatar: const Icon(Icons.cloud_done_outlined, size: 16),
                  label: Text(s.tr('history_synced')),
                ),
            ],
          ),
        ),
        if (_segments.isNotEmpty) ...[
          const SizedBox(height: Insets.xl),
          _sectionTitle(
            s.tr('segments_heading', {'count': '${_segments.length}'}),
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(s.tr('segments_auto_skip')),
            subtitle: Text(s.tr('sponsorblock_subtitle')),
            value: _skipSponsors,
            onChanged: (v) {
              HapticFeedback.selectionClick();
              setState(() => _skipSponsors = v);
            },
          ),
          const SizedBox(height: Insets.xs),
          Wrap(
            spacing: Insets.sm,
            runSpacing: Insets.sm,
            children: [
              for (final seg in _segments)
                ActionChip(
                  avatar: CircleAvatar(
                    radius: 5,
                    backgroundColor: NoemtTheme.segmentColor(seg.category),
                  ),
                  label: Text(
                    '${s.segmentCategory(seg.category)} · ${formatSeconds(seg.start)}–${formatSeconds(seg.end)}',
                  ),
                  onPressed: () => _seekTo(
                    Duration(milliseconds: (seg.start * 1000).round()),
                    showHudLabel: true,
                  ),
                ),
            ],
          ),
        ],
        const SizedBox(height: Insets.xl),
        if (chapters.isNotEmpty) ...[
          _sectionTitle(
            s.tr('chapters_heading', {'count': '${chapters.length}'}),
            trailing: _subtitles?.hasAiChapters == true
                ? Chip(
                    visualDensity: VisualDensity.compact,
                    avatar: Icon(
                      Icons.auto_awesome_rounded,
                      size: 14,
                      color: scheme.primary,
                    ),
                    label: Text(s.tr('ai_chapters_badge')),
                  )
                : null,
          ),
          for (var i = 0; i < chapters.length; i++)
            SeekableRow(
              seconds: chapters[i].startSec,
              text: chapters[i].title,
              maxLines: 2,
              active: i == activeChapterIdx,
              onTap: () => _seekTo(
                Duration(milliseconds: (chapters[i].startSec * 1000).round()),
                showHudLabel: true,
              ),
            ),
        ] else ...[
          _sectionTitle(s.tr('tab_chapters')),
          Text(
            s.tr('no_chapters'),
            style: theme.textTheme.bodySmall?.copyWith(
              color: scheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: Insets.md),
          Align(
            alignment: Alignment.centerLeft,
            child: OutlinedButton.icon(
              onPressed: _subtitlesLoading
                  ? null
                  : () => _generateAutoSubtitles(enableCaptionsAfter: false),
              icon: _subtitlesLoading
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.auto_awesome_rounded, size: 18),
              label: Text(s.tr('generate_whisper')),
            ),
          ),
        ],
        if (res != null && res.description.trim().isNotEmpty) ...[
          const SizedBox(height: Insets.xl),
          _sectionTitle(s.tr('description')),
          AnimatedSize(
            duration: Motion.medium,
            curve: Motion.standard,
            alignment: Alignment.topCenter,
            child: Text(
              res.description.trim(),
              maxLines: _descriptionExpanded ? null : 4,
              overflow: _descriptionExpanded
                  ? TextOverflow.visible
                  : TextOverflow.ellipsis,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: scheme.onSurfaceVariant,
                height: 1.45,
              ),
            ),
          ),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: () =>
                  setState(() => _descriptionExpanded = !_descriptionExpanded),
              icon: Icon(
                _descriptionExpanded
                    ? Icons.expand_less_rounded
                    : Icons.expand_more_rounded,
              ),
              label: Text(
                _descriptionExpanded ? s.tr('show_less') : s.tr('show_more'),
              ),
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildTranscriptSection() {
    final s = AppStrings.of(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final sub = _subtitles;
    final tracks = _availableCaptionTracks;
    final allCues = sub?.cues ?? const <TranscriptCue>[];
    final activeIdx = TranscriptCue.activeIndexAt(allCues, _positionSec);
    final filter = _transcriptFilter.trim().toLowerCase();
    final filteredEntries = <(int, TranscriptCue)>[
      for (var i = 0; i < allCues.length; i++)
        if (filter.isEmpty || allCues[i].text.toLowerCase().contains(filter))
          (i, allCues[i]),
    ];

    final Widget list;
    if (allCues.isEmpty) {
      list = StateMessage(
        key: const ValueKey('empty'),
        icon: Icons.subtitles_outlined,
        title: s.tr('transcript_empty'),
        message: s.tr('transcript_empty_hint'),
      );
    } else if (filteredEntries.isEmpty) {
      list = StateMessage(
        key: const ValueKey('nomatch'),
        icon: Icons.search_off_rounded,
        title: s.tr('transcript_no_matches'),
        actionLabel: s.tr('clear_filter'),
        actionIcon: Icons.clear_rounded,
        onAction: () {
          _transcriptFilterCtrl.clear();
          setState(() => _transcriptFilter = '');
        },
      );
    } else {
      list = Stack(
        key: const ValueKey('list'),
        children: [
          NotificationListener<UserScrollNotification>(
            onNotification: (n) {
              if (n.depth == 0 &&
                  !_programmaticScroll &&
                  n.direction != ScrollDirection.idle &&
                  _followTranscript) {
                setState(() => _followTranscript = false);
              }
              return false;
            },
            child: Scrollbar(
              controller: _transcriptScroll,
              child: ListView.builder(
                controller: _transcriptScroll,
                padding: const EdgeInsets.fromLTRB(Insets.md, 0, Insets.md, 88),
                itemCount: filteredEntries.length,
                itemBuilder: (_, idx) {
                  final (origIndex, cue) = filteredEntries[idx];
                  final isActive = origIndex == activeIdx;
                  return SeekableRow(
                    key: isActive ? _activeCueKey : ValueKey(origIndex),
                    seconds: cue.start,
                    text: cue.text,
                    active: isActive,
                    onTap: () {
                      HapticFeedback.selectionClick();
                      setState(() {
                        _followTranscript = true;
                        _lastFollowedCue = origIndex;
                      });
                      _seekTo(
                        Duration(milliseconds: (cue.start * 1000).round()),
                        showHudLabel: true,
                      );
                    },
                  );
                },
              ),
            ),
          ),
          Positioned(
            left: 0,
            right: 0,
            bottom: Insets.lg,
            child: Center(
              child: AnimatedSlide(
                offset: !_followTranscript && filter.isEmpty && activeIdx >= 0
                    ? Offset.zero
                    : const Offset(0, 2),
                duration: Motion.medium,
                curve: Motion.standard,
                child: FilledButton.tonalIcon(
                  onPressed: () {
                    HapticFeedback.selectionClick();
                    setState(() {
                      _followTranscript = true;
                      _lastFollowedCue = -1;
                    });
                    _maybeFollowTranscript(activeIdx);
                  },
                  icon: const Icon(Icons.my_location_rounded, size: 18),
                  label: Text(s.tr('follow_playback')),
                ),
              ),
            ),
          ),
        ],
      );
    }

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(
            Insets.lg,
            Insets.md,
            Insets.lg,
            Insets.sm,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Wrap(
                spacing: Insets.sm,
                runSpacing: Insets.sm,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  FilledButton.tonalIcon(
                    onPressed: _subtitlesLoading
                        ? null
                        : () => _generateAutoSubtitles(
                            enableCaptionsAfter: true,
                            force: allCues.isNotEmpty,
                          ),
                    icon: _subtitlesLoading
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.auto_awesome_rounded, size: 18),
                    label: Text(
                      allCues.isNotEmpty
                          ? s.tr('regenerate_whisper')
                          : s.tr('generate_whisper'),
                    ),
                  ),
                  if (sub != null && allCues.isNotEmpty)
                    Chip(
                      visualDensity: VisualDensity.compact,
                      label: Text(
                        '${sub.source == 'whisper' ? s.tr('whisper_source') : s.tr('youtube_source')}'
                        '${sub.language.isNotEmpty ? ' · ${sub.language.toUpperCase()}' : ''}',
                      ),
                    ),
                ],
              ),
              if (tracks.length > 1) ...[
                const SizedBox(height: Insets.sm),
                SizedBox(
                  height: 48,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    itemCount: tracks.length,
                    separatorBuilder: (_, _) =>
                        const SizedBox(width: Insets.sm),
                    itemBuilder: (_, i) {
                      final t = tracks[i];
                      return Center(
                        child: ChoiceChip(
                          label: Text(t.name),
                          selected: _selectedCaptionLang == t.language,
                          onSelected: _subtitlesLoading
                              ? null
                              : (_) => _loadTranscriptLanguage(t.language),
                        ),
                      );
                    },
                  ),
                ),
              ],
              if (allCues.isNotEmpty) ...[
                const SizedBox(height: Insets.sm),
                TextField(
                  controller: _transcriptFilterCtrl,
                  textInputAction: TextInputAction.search,
                  decoration: InputDecoration(
                    hintText: s.tr('transcript_search_hint'),
                    prefixIcon: const Icon(Icons.search_rounded, size: 20),
                    isDense: true,
                    suffixIcon: _transcriptFilter.isNotEmpty
                        ? IconButton(
                            tooltip: s.tr('clear_filter'),
                            icon: const Icon(Icons.clear_rounded, size: 20),
                            onPressed: () {
                              _transcriptFilterCtrl.clear();
                              setState(() => _transcriptFilter = '');
                            },
                          )
                        : null,
                  ),
                  onChanged: (v) => setState(() => _transcriptFilter = v),
                ),
                const SizedBox(height: Insets.sm),
                Text(
                  s.tr('transcript_tap_hint'),
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ],
              AnimatedSize(
                duration: Motion.medium,
                curve: Motion.standard,
                child: _subtitlesLoading
                    ? Padding(
                        padding: const EdgeInsets.only(top: Insets.md),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            LinearProgressIndicator(borderRadius: Radii.xsAll),
                            const SizedBox(height: Insets.xs),
                            Text(
                              s.tr('generating_captions'),
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: scheme.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      )
                    : const SizedBox(width: double.infinity),
              ),
              if (_subtitlesError != null) ...[
                const SizedBox(height: Insets.sm),
                Container(
                  padding: const EdgeInsets.fromLTRB(
                    Insets.md,
                    Insets.xs,
                    Insets.xs,
                    Insets.xs,
                  ),
                  decoration: BoxDecoration(
                    color: scheme.errorContainer,
                    borderRadius: Radii.mdAll,
                  ),
                  child: Row(
                    children: [
                      Icon(
                        Icons.error_outline_rounded,
                        size: 18,
                        color: scheme.onErrorContainer,
                      ),
                      const SizedBox(width: Insets.sm),
                      Expanded(
                        child: Text(
                          _subtitlesError!,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: scheme.onErrorContainer,
                          ),
                        ),
                      ),
                      TextButton(
                        style: TextButton.styleFrom(
                          foregroundColor: scheme.onErrorContainer,
                        ),
                        onPressed: () =>
                            _generateAutoSubtitles(enableCaptionsAfter: true),
                        child: Text(s.tr('retry')),
                      ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
        Expanded(
          child: AnimatedSwitcher(duration: Motion.medium, child: list),
        ),
      ],
    );
  }

  Widget _buildCommentsSection() {
    final s = AppStrings.of(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(
            Insets.lg,
            Insets.md,
            Insets.lg,
            Insets.sm,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: Insets.sm,
                runSpacing: Insets.sm,
                children: [
                  Text(
                    s.tr('comments_heading', {'count': '${_comments.length}'}),
                    style: theme.textTheme.titleSmall,
                  ),
                  SegmentedButton<String>(
                    showSelectedIcon: false,
                    style: SegmentedButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                    ),
                    segments: [
                      ButtonSegment(
                        value: 'top',
                        label: Text(s.tr('comments_sort_top')),
                      ),
                      ButtonSegment(
                        value: 'new',
                        label: Text(s.tr('comments_sort_new')),
                      ),
                    ],
                    selected: {_commentSort},
                    onSelectionChanged: (sel) {
                      HapticFeedback.selectionClick();
                      _reloadComments(sort: sel.first);
                    },
                  ),
                ],
              ),
              AnimatedSize(
                duration: Motion.medium,
                curve: Motion.standard,
                child: _replyTarget == null
                    ? const SizedBox(width: double.infinity)
                    : Padding(
                        padding: const EdgeInsets.only(top: Insets.sm),
                        child: Row(
                          children: [
                            Icon(
                              Icons.reply_rounded,
                              size: 16,
                              color: scheme.primary,
                            ),
                            const SizedBox(width: Insets.xs),
                            Expanded(
                              child: Text(
                                s.tr('reply_to_hint', {
                                  'author': _replyTarget!.author,
                                }),
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: scheme.primary,
                                ),
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            IconButton(
                              tooltip: s.tr('cancel_reply'),
                              icon: const Icon(Icons.close_rounded, size: 18),
                              onPressed: () =>
                                  setState(() => _replyTarget = null),
                            ),
                          ],
                        ),
                      ),
              ),
              const SizedBox(height: Insets.sm),
              Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Expanded(
                    child: TextField(
                      controller: _commentCtrl,
                      enabled: !_postingComment,
                      minLines: 1,
                      maxLines: 4,
                      textCapitalization: TextCapitalization.sentences,
                      textInputAction: TextInputAction.send,
                      decoration: InputDecoration(
                        isDense: true,
                        hintText: _replyTarget != null
                            ? s.tr('reply_to_hint', {
                                'author': _replyTarget!.author,
                              })
                            : s.tr('add_comment_hint'),
                      ),
                      onSubmitted: (_) => _submitComment(),
                    ),
                  ),
                  const SizedBox(width: Insets.sm),
                  IconButton.filled(
                    tooltip: s.tr('post'),
                    onPressed: _postingComment ? null : _submitComment,
                    icon: _postingComment
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.send_rounded, size: 20),
                  ),
                ],
              ),
            ],
          ),
        ),
        SizedBox(
          height: 2,
          child: AnimatedOpacity(
            opacity: _commentsLoading ? 1 : 0,
            duration: Motion.fast,
            child: const LinearProgressIndicator(minHeight: 2),
          ),
        ),
        Expanded(
          child: AnimatedSwitcher(
            duration: Motion.medium,
            child: _comments.isEmpty
                ? StateMessage(
                    key: const ValueKey('empty'),
                    icon: Icons.forum_outlined,
                    title: s.tr('comments_empty'),
                  )
                : ListView.separated(
                    key: ValueKey('list-$_commentSort'),
                    padding: const EdgeInsets.fromLTRB(
                      Insets.lg,
                      Insets.sm,
                      Insets.lg,
                      Insets.xxl,
                    ),
                    itemCount: _comments.length,
                    separatorBuilder: (_, _) => const Padding(
                      padding: EdgeInsets.symmetric(vertical: Insets.md),
                      child: Divider(),
                    ),
                    itemBuilder: (_, i) =>
                        _buildCommentTile(_comments[i], allowReply: true),
                  ),
          ),
        ),
      ],
    );
  }

  Widget _buildCommentTile(CommentItem c, {required bool allowReply}) {
    final s = AppStrings.of(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final initial = c.author.trim().isNotEmpty
        ? c.author.trim().characters.first.toUpperCase()
        : '?';
    final small = !allowReply;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        CircleAvatar(
          radius: small ? 12 : 16,
          backgroundColor: c.isUploader
              ? scheme.primary.withValues(alpha: 0.16)
              : scheme.surfaceContainerHighest,
          foregroundColor: c.isUploader
              ? scheme.primary
              : scheme.onSurfaceVariant,
          child: Text(
            initial,
            style: TextStyle(
              fontSize: small ? 11 : 14,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
        const SizedBox(width: Insets.md),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: 6,
                runSpacing: Insets.xs,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(
                    c.author,
                    style: theme.textTheme.labelLarge?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  if (c.isUploader)
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 1,
                      ),
                      decoration: BoxDecoration(
                        color: scheme.primary.withValues(alpha: 0.14),
                        borderRadius: Radii.xsAll,
                      ),
                      child: Text(
                        s.tr('uploader_badge'),
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: scheme.primary,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  if (c.isPinned)
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.push_pin_rounded,
                          size: 12,
                          color: scheme.onSurfaceVariant,
                        ),
                        const SizedBox(width: 2),
                        Text(
                          s.tr('pinned_badge'),
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  if (c.published.isNotEmpty)
                    Text(
                      c.published,
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                ],
              ),
              const SizedBox(height: Insets.xs),
              Text(
                c.text,
                style: theme.textTheme.bodyMedium?.copyWith(height: 1.4),
              ),
              Row(
                children: [
                  if (c.likeCount > 0) ...[
                    Icon(
                      Icons.thumb_up_outlined,
                      size: 14,
                      color: scheme.onSurfaceVariant,
                    ),
                    const SizedBox(width: Insets.xs),
                    Text(
                      formatCompactCount(c.likeCount, isDe: s.isDe),
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(width: Insets.md),
                  ],
                  if (c.isHearted) ...[
                    Icon(
                      Icons.favorite_rounded,
                      size: 14,
                      color: scheme.primary,
                    ),
                    const SizedBox(width: Insets.md),
                  ],
                  if (allowReply && c.id.isNotEmpty)
                    TextButton(
                      style: TextButton.styleFrom(
                        padding: const EdgeInsets.symmetric(
                          horizontal: Insets.sm,
                        ),
                        minimumSize: const Size(48, 40),
                        textStyle: theme.textTheme.labelMedium,
                      ),
                      onPressed: () {
                        HapticFeedback.selectionClick();
                        setState(() => _replyTarget = c);
                      },
                      child: Text(s.tr('reply')),
                    )
                  else
                    const SizedBox(height: Insets.sm),
                ],
              ),
              if (c.replies.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: Insets.xs),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      for (final r in c.replies) ...[
                        _buildCommentTile(r, allowReply: false),
                        const SizedBox(height: Insets.sm),
                      ],
                    ],
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildTabbedPanel({required bool includeOverview}) {
    final s = AppStrings.of(context);
    final tabs = [
      if (includeOverview) Tab(text: s.tr('tab_details')),
      Tab(text: s.tr('tab_transcript')),
      Tab(text: s.tr('tab_comments')),
    ];
    return DefaultTabController(
      length: tabs.length,
      child: Column(
        children: [
          TabBar(tabs: tabs, isScrollable: false),
          Expanded(
            child: TabBarView(
              children: [
                if (includeOverview) _buildOverviewSection(),
                _buildTranscriptSection(),
                _buildCommentsSection(),
              ],
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = AppStrings.of(context);
    final width = MediaQuery.sizeOf(context).width;
    final isWide = width >= 840;
    final full = _fullscreen || _isAutoLandscape(context);
    _syncImmersive(full);

    return PopScope(
      canPop: !full,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && full) unawaited(_setFullscreen(false));
      },
      child: full
          ? AnnotatedRegion<SystemUiOverlayStyle>(
              value: SystemUiOverlayStyle.light,
              child: Scaffold(
                backgroundColor: NoemtTheme.videoBackground,
                body: _buildVideoStage(fullscreen: true),
              ),
            )
          : Scaffold(
              extendBodyBehindAppBar: true,
              appBar: AppBar(
                backgroundColor: Colors.transparent,
                actions: [
                  IconButton(
                    tooltip: s.tr('continue_on_tv'),
                    icon: const Icon(Icons.cast_rounded),
                    onPressed: _openTvSheet,
                  ),
                  const SizedBox(width: Insets.xs),
                ],
              ),
              body: Stack(
                children: [
                  SafeArea(
                    child: isWide
                        ? Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(
                                flex: 3,
                                child: Column(
                                  children: [
                                    Padding(
                                      padding: const EdgeInsets.fromLTRB(
                                        Insets.lg,
                                        0,
                                        Insets.lg,
                                        0,
                                      ),
                                      child: ClipRRect(
                                        borderRadius: Radii.lgAll,
                                        child: _buildVideoStage(
                                          fullscreen: false,
                                        ),
                                      ),
                                    ),
                                    Expanded(child: _buildOverviewSection()),
                                  ],
                                ),
                              ),
                              const VerticalDivider(width: 1),
                              Expanded(
                                flex: 2,
                                child: _buildTabbedPanel(
                                  includeOverview: false,
                                ),
                              ),
                            ],
                          )
                        : Column(
                            children: [
                              _buildVideoStage(fullscreen: false),
                              Expanded(
                                child: _buildTabbedPanel(includeOverview: true),
                              ),
                            ],
                          ),
                  ),
                ],
              ),
            ),
    );
  }
}
