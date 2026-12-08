import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:video_player/video_player.dart';

import '../api/video_api.dart';
import '../l10n/app_strings.dart';
import '../models/video_models.dart';
import '../services/video_notifications.dart';

class PlayerScreen extends StatefulWidget {
  const PlayerScreen({
    super.key,
    required this.api,
    required this.video,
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

  int _selectedHeight = 1080;
  double _speed = 1.0;
  double _positionSec = 0.0;
  double _durationSec = 0.0;
  double _bufferedSec = 0.0;
  bool _isPlaying = false;
  bool _isBuffering = false;

  String? _hudLabel;
  Timer? _hudTimer;
  Timer? _hideControlsTimer;
  Timer? _tick;

  DateTime _lastProgressSentAt = DateTime.fromMillisecondsSinceEpoch(0);
  DateTime _lastHeartbeatAt = DateTime.fromMillisecondsSinceEpoch(0);
  DateTime _lastAudioSyncAt = DateTime.fromMillisecondsSinceEpoch(0);
  final Set<int> _skippedSegmentStarts = {};
  int _loadGeneration = 0;

  @override
  void initState() {
    super.initState();
    _positionSec = widget.video.positionSec;
    _durationSec = widget.video.durationSec;
    _init();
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

  String get _effectiveTitle =>
      (_resolved?.title.isNotEmpty == true) ? _resolved!.title : widget.video.title;

  String get _effectiveChannel =>
      (_resolved?.channel.isNotEmpty == true) ? _resolved!.channel : widget.video.channel;

  Future<void> _init({int? height, bool refresh = false, double? resumeSec, bool autoPlay = true}) async {
    final gen = ++_loadGeneration;
    final targetHeight = height ?? _selectedHeight;
    final isInitial = _resolved == null;
    if (mounted) {
      setState(() {
        if (isInitial || refresh) {
          _loading = true;
          _error = null;
        } else {
          _qualityBusy = true;
        }
      });
    }

    try {
      final resolvedFuture = widget.api.resolveVideo(
        widget.video.id,
        height: targetHeight,
        refresh: refresh,
      );

      final Future<List<SponsorSegment>> segmentsFuture = isInitial
          ? widget.api.sponsorSegments(widget.video.id)
          : Future.value(_segments);
      final Future<String?> ratingFuture = isInitial
          ? widget.api.rating(widget.video.id)
          : Future.value(_rating);
      final Future<List<CommentItem>> commentsFuture = isInitial
          ? widget.api.comments(widget.video.id, sort: _commentSort).catchError((_) => <CommentItem>[])
          : Future.value(_comments);
      final Future<AutoSubtitlesResult?> transcriptFuture = isInitial
          ? widget.api.transcript(widget.video.id).catchError((_) => null)
          : Future.value(_subtitles);

      final resolved = await resolvedFuture;
      if (!mounted || gen != _loadGeneration) return;

      final url = resolved.playbackUrl;
      if (url.isEmpty) {
        throw Exception(AppStrings.of(context).tr('no_playable_stream'));
      }

      VideoPlayerController? nextCtrl;
      VideoPlayerController? nextAudioCtrl;

      if (widget.attachVideoPlayer) {
        final opts = VideoPlayerOptions(mixWithOthers: resolved.hasSeparateAudio);
        nextCtrl = VideoPlayerController.networkUrl(
          Uri.parse(url),
          formatHint: resolved.isHls ? VideoFormat.hls : null,
          httpHeaders: widget.api.trustedHeadersFor(url),
          videoPlayerOptions: opts,
        );
        if (resolved.hasSeparateAudio) {
          final aUrl = resolved.playbackAudioUrl;
          nextAudioCtrl = VideoPlayerController.networkUrl(
            Uri.parse(aUrl),
            httpHeaders: widget.api.trustedHeadersFor(aUrl),
            videoPlayerOptions: opts,
          );
        }

        await Future.wait([
          nextCtrl.initialize(),
          if (nextAudioCtrl != null) nextAudioCtrl.initialize(),
        ]);
        if (!mounted || gen != _loadGeneration) {
          await nextCtrl.dispose();
          await nextAudioCtrl?.dispose();
          return;
        }

        final seekTarget = resumeSec ?? (isInitial ? widget.video.positionSec : _positionSec);
        if (!resolved.isLive && seekTarget > 2.0) {
          final d = Duration(milliseconds: (seekTarget * 1000).round());
          await nextCtrl.seekTo(d);
          await nextAudioCtrl?.seekTo(d);
        }
        await nextCtrl.setPlaybackSpeed(_speed);
        await nextAudioCtrl?.setPlaybackSpeed(_speed);
        final vol = _muted ? 0.0 : 1.0;
        await nextCtrl.setVolume(resolved.hasSeparateAudio ? 0.0 : vol);
        await nextAudioCtrl?.setVolume(vol);

        if (autoPlay) {
          await nextCtrl.play();
          await nextAudioCtrl?.play();
        }
      }

      final oldCtrl = _controller;
      final oldAudio = _audioController;
      _controller = nextCtrl;
      _audioController = nextAudioCtrl;
      _heldForAudio = false;
      _heldForVideo = false;
      await oldCtrl?.dispose();
      await oldAudio?.dispose();

      final sideResults = await Future.wait([
        segmentsFuture,
        ratingFuture,
        commentsFuture,
        transcriptFuture,
      ]);
      if (!mounted || gen != _loadGeneration) return;

      final segments = sideResults[0] as List<SponsorSegment>;
      final rating = sideResults[1] as String?;
      final comments = sideResults[2] as List<CommentItem>;
      final existingTranscript = sideResults[3] as AutoSubtitlesResult?;

      if (nextCtrl != null) {
        _bindMediaHandler(nextCtrl);
      }

      _tick ??= Timer.periodic(const Duration(milliseconds: 500), (_) => _onPlaybackTick());

      setState(() {
        _resolved = resolved;
        _selectedHeight = resolved.height > 0 ? resolved.height : targetHeight;
        _segments = segments;
        _rating = rating;
        _comments = comments;
        if (existingTranscript != null) {
          _subtitles = existingTranscript;
          _selectedCaptionLang = existingTranscript.language;
        }
        if (resolved.durationSec > 0) {
          _durationSec = resolved.durationSec;
        } else if (nextCtrl != null && nextCtrl.value.duration > Duration.zero) {
          _durationSec = nextCtrl.value.duration.inMilliseconds / 1000.0;
        }
        _isPlaying = nextCtrl?.value.isPlaying ?? false;
        _loading = false;
        _qualityBusy = false;
        _error = null;
      });
      _scheduleHideControls();
      unawaited(_sendContinuityHeartbeat(force: true));
    } on UnauthorizedException {
      if (mounted) {
        widget.onUnauthorized?.call();
        Navigator.of(context).maybePop();
      }
    } catch (e) {
      if (!mounted || gen != _loadGeneration) return;
      setState(() {
        if (isInitial || refresh) {
          _error = e.toString();
        } else {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(e.toString())),
          );
        }
        _loading = false;
        _qualityBusy = false;
      });
    }
  }

  void _bindMediaHandler(VideoPlayerController ctrl) {
    final handler = VideoNotifications.instance.mediaHandler;
    if (handler == null) return;
    handler.onPlayRequested = () => unawaited(_play());
    handler.onPauseRequested = () => unawaited(_pause());
    handler.onSeekRequested = (pos) => unawaited(_seekTo(pos));
    handler.onSkipDeltaRequested = (delta) => unawaited(_seekBy(delta));
    handler.onStopRequested = () => unawaited(_pause());
    handler.updateNowPlaying(
      widget.video.copyWith(title: _effectiveTitle, channel: _effectiveChannel),
      duration: ctrl.value.duration,
      position: ctrl.value.position,
      playing: ctrl.value.isPlaying,
    );
  }

  Future<void> _play() async {
    final c = _controller;
    if (c == null || !c.value.isInitialized) return;
    _heldForAudio = false;
    _heldForVideo = false;
    await c.play();
    final a = _audioController;
    if (a != null && a.value.isInitialized) {
      await a.seekTo(c.value.position);
      await a.play();
    }
    if (mounted) setState(() => _isPlaying = true);
    _scheduleHideControls();
    unawaited(_sendContinuityHeartbeat(force: true));
  }

  Future<void> _pause() async {
    final c = _controller;
    if (c == null || !c.value.isInitialized) return;
    _heldForAudio = false;
    _heldForVideo = false;
    await c.pause();
    await _audioController?.pause();
    if (mounted) setState(() => _isPlaying = false);
    _hideControlsTimer?.cancel();
    if (mounted) setState(() => _controlsVisible = true);
    unawaited(_flushProgress(state: 'paused'));
    unawaited(_sendContinuityHeartbeat(force: true));
  }

  Future<void> _togglePlayPause() async {
    if (_isPlaying) {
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

  Future<void> _seekBy(Duration delta) async {
    final targetSec = _positionSec + delta.inMilliseconds / 1000.0;
    await _seekTo(Duration(milliseconds: (targetSec * 1000).round()));
    final secs = delta.inSeconds;
    _showHud(secs >= 0 ? '+${secs}s' : '${secs}s');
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
      if (mounted && _isPlaying) {
        setState(() => _controlsVisible = false);
      }
    });
  }

  Future<void> _setFullscreen(bool enabled) async {
    if (_fullscreen == enabled) return;
    setState(() => _fullscreen = enabled);
    if (enabled) {
      await SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
      await SystemChrome.setPreferredOrientations(const [
        DeviceOrientation.landscapeLeft,
        DeviceOrientation.landscapeRight,
      ]);
    } else {
      await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
      await SystemChrome.setPreferredOrientations(const [
        DeviceOrientation.portraitUp,
        DeviceOrientation.portraitDown,
        DeviceOrientation.landscapeLeft,
        DeviceOrientation.landscapeRight,
      ]);
    }
  }

  Future<void> _onPlaybackTick() async {
    final c = _controller;
    if (c == null || !c.value.isInitialized) return;
    final val = c.value;
    if (val.hasError && _error == null && mounted) {
      setState(() => _error = val.errorDescription ?? AppStrings.of(context).tr('playback_failed'));
      return;
    }

    final a = _audioController;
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
      final aVal = a.value;
      if (aVal.isBuffering && val.isPlaying && !_heldForAudio) {
        _heldForAudio = true;
        await c.pause();
      } else if (!aVal.isBuffering && _heldForAudio) {
        _heldForAudio = false;
        await a.seekTo(val.position);
        await c.play();
        if (!aVal.isPlaying) await a.play();
      } else if (val.isBuffering && aVal.isPlaying && !_heldForVideo) {
        _heldForVideo = true;
        await a.pause();
      } else if (!val.isBuffering && _heldForVideo) {
        _heldForVideo = false;
        await a.seekTo(val.position);
        if (val.isPlaying) await a.play();
      } else if (val.isPlaying && aVal.isPlaying && !val.isBuffering && !aVal.isBuffering) {
        final driftMs = (aVal.position - val.position).inMilliseconds.abs();
        final now = DateTime.now();
        if (driftMs > 350 && now.difference(_lastAudioSyncAt).inMilliseconds >= 1500) {
          _lastAudioSyncAt = now;
          await a.seekTo(val.position);
        }
      } else if (val.isPlaying && !aVal.isPlaying && !aVal.isBuffering && !_heldForVideo) {
        await a.seekTo(val.position);
        await a.play();
      }
    }

    final playing = val.isPlaying || _heldForAudio;
    final buffering = val.isBuffering || (a?.value.isBuffering ?? false);

    if (mounted) {
      setState(() {
        _positionSec = posSec;
        if (durSec > 0) _durationSec = durSec;
        _bufferedSec = bufferedSec;
        _isPlaying = playing;
        _isBuffering = buffering;
      });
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
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(s.tr('skipped_segment', {'category': s.segmentCategory(sponsor.category)})),
                duration: const Duration(seconds: 2),
              ),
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
    if (playing && posSec >= 2.0 && now.difference(_lastProgressSentAt).inSeconds >= 10) {
      await _flushProgress(state: 'playing');
    }
    if (playing && now.difference(_lastHeartbeatAt).inSeconds >= 10) {
      unawaited(_sendContinuityHeartbeat());
    }
  }

  Future<void> _flushProgress({required String state, bool isFinal = false}) async {
    if (_resolved?.isLive == true) return;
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
      paused: pausedOverride ?? !_isPlaying,
      userKey: widget.userKey,
      sourceDeviceId: widget.deviceId,
      sourceDeviceName: widget.deviceName,
    );
  }

  Future<void> _sendContinuityHeartbeat({bool force = false, bool clear = false}) async {
    if (widget.deviceId.length < 6) return;
    final now = DateTime.now();
    if (!force && now.difference(_lastHeartbeatAt).inSeconds < 8) return;
    _lastHeartbeatAt = now;
    try {
      await widget.api.continuityHeartbeat(
        deviceId: widget.deviceId,
        deviceName: widget.deviceName,
        kind: widget.deviceKind,
        snapshot: clear ? null : _currentSnapshot(),
      );
    } catch (_) {}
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
      final result = await widget.api.transcript(widget.video.id, language: language);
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
        _subtitlesError = e.toString();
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
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(s.tr('generating_captions')), duration: const Duration(seconds: 3)),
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
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(s.tr('captions_ready')), duration: const Duration(seconds: 2)),
      );
    } on UnauthorizedException {
      if (mounted) {
        widget.onUnauthorized?.call();
        Navigator.of(context).maybePop();
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _subtitlesError = e.toString();
        _subtitlesLoading = false;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(s.tr('captions_failed', {'error': e.toString()}))),
      );
    }
  }

  Future<void> _openTvSheet() async {
    final s = AppStrings.of(context);
    try {
      final results = await Future.wait([
        widget.api.continuitySessions(deviceId: widget.deviceId).catchError((_) => (sessions: <ContinuitySession>[], serverTime: 0.0)),
        widget.api.tvDevices().catchError((_) => <TvTarget>[]),
      ]);
      if (!mounted) return;
      final contSessions = (results[0] as ({List<ContinuitySession> sessions, double serverTime})).sessions
          .where((sess) => sess.isTv && !sess.isSelf)
          .toList();
      final legacyTvs = results[1] as List<TvTarget>;

      // Merge TVs by deviceId, preferring Continuity sessions (which support exact-position handoff + queue).
      final byId = <String, ({String id, String name, bool online, bool hasContinuity})>{};
      for (final tv in legacyTvs) {
        if (tv.device.isEmpty) continue;
        byId[tv.device] = (id: tv.device, name: tv.name, online: tv.online, hasContinuity: false);
      }
      for (final cs in contSessions) {
        if (cs.deviceId.isEmpty) continue;
        byId[cs.deviceId] = (
          id: cs.deviceId,
          name: cs.deviceName.isNotEmpty ? cs.deviceName : (byId[cs.deviceId]?.name ?? 'TV'),
          online: cs.online,
          hasContinuity: true,
        );
      }

      if (byId.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(s.tr('no_paired_tvs'))));
        return;
      }

      final targets = byId.values.toList()
        ..sort((a, b) => (a.online == b.online) ? a.name.compareTo(b.name) : (a.online ? -1 : 1));

      await showModalBottomSheet<void>(
        context: context,
        showDragHandle: true,
        builder: (ctx) => SafeArea(
          child: ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
            children: [
              Text(s.tr('continue_on_tv'), style: Theme.of(ctx).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
              const SizedBox(height: 8),
              for (final tv in targets) ...[
                ListTile(
                  leading: Icon(Icons.tv_rounded, color: tv.online ? Theme.of(ctx).colorScheme.primary : null),
                  title: Text(tv.name),
                  subtitle: Text(
                    '${tv.online ? s.tr('tv_online') : s.tr('tv_offline')} · '
                    '${tv.hasContinuity ? s.tr('tv_handoff_hint', {'time': formatSeconds(_positionSec)}) : s.tr('tv_open_hint')}',
                  ),
                  onTap: () {
                    Navigator.pop(ctx);
                    unawaited(_handoffToTv(tv.id, tv.name, preferContinuity: tv.hasContinuity));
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
                            PopupMenuItem(value: 'next', child: Text(s.tr('queue_next'))),
                            PopupMenuItem(value: 'later', child: Text(s.tr('queue_later'))),
                          ],
                        )
                      : null,
                ),
              ],
            ],
          ),
        ),
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(s.tr('send_to_tv_failed', {'error': e.toString()}))),
        );
      }
    }
  }

  Future<void> _handoffToTv(String tvId, String tvName, {required bool preferContinuity}) async {
    final s = AppStrings.of(context);
    try {
      if (preferContinuity) {
        try {
          await widget.api.continuityHandoff(
            targetDeviceId: tvId,
            snapshot: _currentSnapshot(pausedOverride: false),
          );
          await _pause();
          await VideoNotifications.instance.notifyEvent(s.tr('sent_to_tv', {'device': tvName}), _effectiveTitle);
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(content: Text(s.tr('sent_to_tv', {'device': tvName}))),
            );
          }
          return;
        } on ApiException catch (e) {
          // If continuity target didn't ack (e.g. TV launcher is open, not TV video app), fall back to launcher video open.
          if (e.statusCode != 404 && e.statusCode != 504 && e.statusCode != 409) rethrow;
        }
      }
      await widget.api.sendVideoToTv(tvId, widget.video.id);
      await _pause();
      await VideoNotifications.instance.notifyEvent(s.tr('sent_to_tv_fallback', {'device': tvName}), _effectiveTitle);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(s.tr('sent_to_tv_fallback', {'device': tvName}))),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(s.tr('send_to_tv_failed', {'error': e.toString()}))),
        );
      }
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
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(s.tr('queued_on_tv', {'device': tvName}))),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(s.tr('send_to_tv_failed', {'error': e.toString()}))),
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
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(s.tr('rating_failed', {'error': e.toString()}))),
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
      final fresh = await widget.api.comments(widget.video.id, sort: nextSort, refresh: sort == null);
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
      await widget.api.postComment(widget.video.id, text, parentId: _replyTarget?.id);
      _commentCtrl.clear();
      if (mounted) {
        setState(() => _replyTarget = null);
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(s.tr('comment_posted'))));
      }
      await _reloadComments();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(s.tr('comment_failed', {'error': e.toString()}))),
        );
      }
    } finally {
      if (mounted) setState(() => _postingComment = false);
    }
  }

  Future<void> _showQualityPicker() async {
    final s = AppStrings.of(context);
    final heights = (_resolved?.availableHeights.isNotEmpty == true)
        ? _resolved!.availableHeights
        : const [1080, 720, 480, 360];
    final chosen = await showModalBottomSheet<int>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 8),
              child: Text(s.tr('quality'), style: Theme.of(ctx).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
            ),
            for (final h in heights)
              ListTile(
                title: Text('${h}p${h >= 1080 ? ' HD' : ''}'),
                trailing: h == _selectedHeight ? const Icon(Icons.check_rounded) : null,
                onTap: () => Navigator.pop(ctx, h),
              ),
          ],
        ),
      ),
    );
    if (chosen != null && chosen != _selectedHeight) {
      await _init(height: chosen, resumeSec: _positionSec, autoPlay: _isPlaying);
    }
  }

  Future<void> _showSpeedPicker() async {
    final s = AppStrings.of(context);
    final chosen = await showModalBottomSheet<double>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 8),
              child: Text(s.tr('speed'), style: Theme.of(ctx).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
            ),
            for (final sp in _speeds)
              ListTile(
                title: Text('${sp == sp.roundToDouble() ? sp.toInt() : sp}×'),
                trailing: (sp - _speed).abs() < 0.01 ? const Icon(Icons.check_rounded) : null,
                onTap: () => Navigator.pop(ctx, sp),
              ),
          ],
        ),
      ),
    );
    if (chosen != null) {
      await _setSpeed(chosen);
    }
  }

  @override
  void dispose() {
    _tick?.cancel();
    _hudTimer?.cancel();
    _hideControlsTimer?.cancel();
    unawaited(_flushProgress(state: 'paused'));
    unawaited(_sendContinuityHeartbeat(force: true, clear: true));
    VideoNotifications.instance.mediaHandler?.detachCallbacks();
    if (_fullscreen) {
      unawaited(SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge));
      unawaited(SystemChrome.setPreferredOrientations(const [
        DeviceOrientation.portraitUp,
        DeviceOrientation.portraitDown,
        DeviceOrientation.landscapeLeft,
        DeviceOrientation.landscapeRight,
      ]));
    }
    _controller?.dispose();
    _audioController?.dispose();
    _commentCtrl.dispose();
    _transcriptFilterCtrl.dispose();
    super.dispose();
  }

  Widget _buildVideoStage({required bool fullscreen}) {
    final s = AppStrings.of(context);
    if (_loading) {
      return AspectRatio(
        aspectRatio: 16 / 9,
        child: Container(
          color: Colors.black,
          alignment: Alignment.center,
          child: const CircularProgressIndicator(),
        ),
      );
    }
    if (_error != null) {
      return AspectRatio(
        aspectRatio: 16 / 9,
        child: Container(
          color: Colors.black,
          alignment: Alignment.center,
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.error_outline_rounded, color: Colors.white70, size: 36),
              const SizedBox(height: 10),
              Text(
                _error!,
                style: const TextStyle(color: Colors.white),
                textAlign: TextAlign.center,
                maxLines: 4,
                overflow: TextOverflow.ellipsis,
              ),
              const SizedBox(height: 12),
              FilledButton.icon(
                onPressed: () => _init(height: _selectedHeight, refresh: true, resumeSec: _positionSec),
                icon: const Icon(Icons.refresh_rounded),
                label: Text(s.tr('retry')),
              ),
            ],
          ),
        ),
      );
    }

    final c = _controller;
    final activeCue = _captionsEnabled && _subtitles != null
        ? TranscriptCue.activeAt(_subtitles!.cues, _positionSec)
        : null;
    final chapters = _effectiveChapters;
    final activeChapter = VideoChapter.activeAt(chapters, _positionSec);

    final stageContent = LayoutBuilder(
      builder: (ctx, constraints) {
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () {
            if (_controlsVisible && _isPlaying) {
              setState(() => _controlsVisible = false);
            } else {
              _revealControls();
            }
          },
          onDoubleTapDown: (details) {
            final x = details.localPosition.dx;
            if (x < constraints.maxWidth * 0.35) {
              unawaited(_seekBy(const Duration(seconds: -10)));
            } else if (x > constraints.maxWidth * 0.65) {
              unawaited(_seekBy(const Duration(seconds: 10)));
            } else {
              unawaited(_togglePlayPause());
            }
          },
          child: Container(
            color: Colors.black,
            child: Stack(
              fit: StackFit.expand,
              children: [
                if (c != null && c.value.isInitialized)
                  Center(
                    child: AspectRatio(
                      aspectRatio: c.value.aspectRatio > 0 ? c.value.aspectRatio : 16 / 9,
                      child: VideoPlayer(c),
                    ),
                  )
                else
                  const Center(child: Icon(Icons.play_circle_outline_rounded, color: Colors.white38, size: 56)),

                if (_isBuffering || _qualityBusy)
                  const Center(child: CircularProgressIndicator(color: Colors.white)),

                if (_hudLabel != null)
                  Center(
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                      decoration: BoxDecoration(
                        color: Colors.black87,
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Text(
                        _hudLabel!,
                        style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 16),
                      ),
                    ),
                  ),

                // Live Closed Captions (CC) overlay
                if (activeCue != null)
                  Positioned(
                    left: 16,
                    right: 16,
                    bottom: _controlsVisible ? 74 : 18,
                    child: IgnorePointer(
                      child: Center(
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                          decoration: BoxDecoration(
                            color: Colors.black.withValues(alpha: 0.78),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            activeCue.text,
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: fullscreen ? 17 : 14,
                              height: 1.3,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),

                // Controls overlay
                if (_controlsVisible)
                  DecoratedBox(
                    decoration: const BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [Colors.black54, Colors.transparent, Colors.transparent, Colors.black87],
                        stops: [0.0, 0.25, 0.65, 1.0],
                      ),
                    ),
                    child: Column(
                      children: [
                        // Top bar inside fullscreen
                        if (fullscreen)
                          SafeArea(
                            bottom: false,
                            child: Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                              child: Row(
                                children: [
                                  IconButton(
                                    color: Colors.white,
                                    icon: const Icon(Icons.arrow_back_rounded),
                                    onPressed: () => _setFullscreen(false),
                                  ),
                                  Expanded(
                                    child: Text(
                                      _effectiveTitle,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600),
                                    ),
                                  ),
                                  if (_historySynced)
                                    Padding(
                                      padding: const EdgeInsets.only(right: 8),
                                      child: Icon(Icons.cloud_done_rounded, color: Colors.white70, size: 18, semanticLabel: s.tr('history_synced')),
                                    ),
                                ],
                              ),
                            ),
                          ),
                        const Spacer(),
                        // Center transport buttons
                        Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            IconButton(
                              color: Colors.white,
                              iconSize: 32,
                              icon: const Icon(Icons.replay_10_rounded),
                              onPressed: () => _seekBy(const Duration(seconds: -10)),
                            ),
                            const SizedBox(width: 20),
                            IconButton(
                              color: Colors.white,
                              iconSize: 44,
                              icon: Icon(_isPlaying ? Icons.pause_circle_filled_rounded : Icons.play_circle_filled_rounded),
                              onPressed: _togglePlayPause,
                            ),
                            const SizedBox(width: 20),
                            IconButton(
                              color: Colors.white,
                              iconSize: 32,
                              icon: const Icon(Icons.forward_10_rounded),
                              onPressed: () => _seekBy(const Duration(seconds: 10)),
                            ),
                          ],
                        ),
                        const Spacer(),
                        // Bottom scrubber & action strip
                        Padding(
                          padding: EdgeInsets.fromLTRB(12, 0, 12, fullscreen ? 12 : 4),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              if (!(_resolved?.isLive ?? false))
                                _ChapterScrubBar(
                                  positionSec: _positionSec,
                                  durationSec: _durationSec,
                                  bufferedSec: _bufferedSec,
                                  chapters: chapters,
                                  onSeek: (sec) => _seekTo(Duration(milliseconds: (sec * 1000).round())),
                                ),
                              Row(
                                children: [
                                  if (_resolved?.isLive == true)
                                    Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                                      decoration: BoxDecoration(
                                        color: Theme.of(context).colorScheme.primary,
                                        borderRadius: BorderRadius.circular(4),
                                      ),
                                      child: Text(
                                        s.tr('live_badge'),
                                        style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w700),
                                      ),
                                    )
                                  else
                                    Text(
                                      '${formatSeconds(_positionSec)} / ${formatSeconds(_durationSec)}',
                                      style: const TextStyle(color: Colors.white, fontSize: 12),
                                    ),
                                  if (activeChapter != null) ...[
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: Text(
                                        '· ${activeChapter.title}',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(color: Colors.white70, fontSize: 12),
                                      ),
                                    ),
                                  ] else
                                    const Spacer(),
                                  IconButton(
                                    visualDensity: VisualDensity.compact,
                                    color: Colors.white,
                                    iconSize: 20,
                                    icon: Icon(_muted ? Icons.volume_off_rounded : Icons.volume_up_rounded),
                                    onPressed: _toggleMute,
                                  ),
                                  IconButton(
                                    visualDensity: VisualDensity.compact,
                                    tooltip: s.tr('captions'),
                                    color: _captionsEnabled ? Theme.of(context).colorScheme.primary : Colors.white,
                                    iconSize: 20,
                                    icon: _subtitlesLoading
                                        ? const SizedBox(
                                            width: 16,
                                            height: 16,
                                            child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                                          )
                                        : Icon(_captionsEnabled ? Icons.closed_caption_rounded : Icons.closed_caption_off_rounded),
                                    onPressed: _toggleCaptions,
                                  ),
                                  TextButton(
                                    style: TextButton.styleFrom(
                                      foregroundColor: Colors.white,
                                      padding: const EdgeInsets.symmetric(horizontal: 6),
                                      minimumSize: const Size(36, 32),
                                    ),
                                    onPressed: _showQualityPicker,
                                    child: Text('${_selectedHeight}p', style: const TextStyle(fontSize: 12)),
                                  ),
                                  TextButton(
                                    style: TextButton.styleFrom(
                                      foregroundColor: Colors.white,
                                      padding: const EdgeInsets.symmetric(horizontal: 6),
                                      minimumSize: const Size(34, 32),
                                    ),
                                    onPressed: _showSpeedPicker,
                                    child: Text(
                                      '${_speed == _speed.roundToDouble() ? _speed.toInt() : _speed}×',
                                      style: const TextStyle(fontSize: 12),
                                    ),
                                  ),
                                  IconButton(
                                    visualDensity: VisualDensity.compact,
                                    tooltip: fullscreen ? s.tr('exit_fullscreen') : s.tr('fullscreen'),
                                    color: Colors.white,
                                    iconSize: 22,
                                    icon: Icon(fullscreen ? Icons.fullscreen_exit_rounded : Icons.fullscreen_rounded),
                                    onPressed: () => _setFullscreen(!fullscreen),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );

    if (fullscreen) return stageContent;
    return AspectRatio(aspectRatio: 16 / 9, child: stageContent);
  }

  Widget _buildOverviewSection() {
    final s = AppStrings.of(context);
    final res = _resolved;
    final chapters = _effectiveChapters;
    final activeChapterIdx = VideoChapter.activeIndexAt(chapters, _positionSec);

    final metaParts = <String>[
      if (_effectiveChannel.isNotEmpty) _effectiveChannel,
      if (res?.viewCount != null && res!.viewCount! > 0)
        s.tr('views_count', {'count': formatCompactCount(res.viewCount!, isDe: s.isDe)})
      else if (widget.video.views.isNotEmpty)
        widget.video.views,
      if (widget.video.published.isNotEmpty) widget.video.published,
    ];

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Text(
          _effectiveTitle,
          style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 4),
        if (metaParts.isNotEmpty)
          Text(metaParts.join(' · '), style: Theme.of(context).textTheme.bodySmall),
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            ActionChip(
              avatar: Icon(_rating == 'like' ? Icons.thumb_up_rounded : Icons.thumb_up_outlined, size: 18),
              label: Text(
                res?.likeCount != null && res!.likeCount! > 0
                    ? '${s.tr('like')} (${formatCompactCount(res.likeCount!, isDe: s.isDe)})'
                    : s.tr('like'),
              ),
              onPressed: () => _setRating('like'),
            ),
            ActionChip(
              avatar: Icon(_rating == 'dislike' ? Icons.thumb_down_rounded : Icons.thumb_down_outlined, size: 18),
              label: Text(s.tr('dislike')),
              onPressed: () => _setRating('dislike'),
            ),
            ActionChip(
              avatar: const Icon(Icons.tv_rounded, size: 18),
              label: Text(s.tr('continue_on_tv')),
              onPressed: _openTvSheet,
            ),
            FilterChip(
              avatar: Icon(_captionsEnabled ? Icons.closed_caption_rounded : Icons.closed_caption_off_rounded, size: 18),
              label: Text(s.tr('captions')),
              selected: _captionsEnabled,
              onSelected: (_) => _toggleCaptions(),
            ),
            FilterChip(
              avatar: const Icon(Icons.fast_forward_rounded, size: 18),
              label: Text(s.tr('segment_sponsor')),
              selected: _skipSponsors,
              onSelected: (v) => setState(() => _skipSponsors = v),
            ),
            if (_historySynced)
              Chip(
                avatar: const Icon(Icons.cloud_done_outlined, size: 16),
                label: Text(s.tr('history_synced')),
                visualDensity: VisualDensity.compact,
              ),
          ],
        ),
        if (chapters.isNotEmpty) ...[
          const Divider(height: 28),
          Row(
            children: [
              Text(
                s.tr('chapters_heading', {'count': '${chapters.length}'}),
                style: Theme.of(context).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
              ),
              const SizedBox(width: 8),
              if (_subtitles?.hasAiChapters == true)
                Chip(
                  avatar: const Icon(Icons.auto_awesome_rounded, size: 14),
                  label: Text(s.tr('ai_chapters_badge')),
                  visualDensity: VisualDensity.compact,
                ),
            ],
          ),
          const SizedBox(height: 8),
          for (var i = 0; i < chapters.length; i++)
            _ChapterTile(
              chapter: chapters[i],
              active: i == activeChapterIdx,
              onTap: () => _seekTo(
                Duration(milliseconds: (chapters[i].startSec * 1000).round()),
                showHudLabel: true,
              ),
            ),
        ] else ...[
          const Divider(height: 28),
          Text(s.tr('no_chapters'), style: Theme.of(context).textTheme.bodySmall),
          const SizedBox(height: 8),
          Align(
            alignment: Alignment.centerLeft,
            child: OutlinedButton.icon(
              onPressed: _subtitlesLoading ? null : () => _generateAutoSubtitles(enableCaptionsAfter: false),
              icon: _subtitlesLoading
                  ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Icons.auto_awesome_rounded, size: 18),
              label: Text(s.tr('generate_whisper')),
            ),
          ),
        ],
        if (res != null && res.description.trim().isNotEmpty) ...[
          const Divider(height: 28),
          Text(s.tr('description'), style: Theme.of(context).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
          const SizedBox(height: 6),
          Text(
            res.description.trim(),
            maxLines: _descriptionExpanded ? null : 4,
            overflow: _descriptionExpanded ? TextOverflow.visible : TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.bodySmall,
          ),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              onPressed: () => setState(() => _descriptionExpanded = !_descriptionExpanded),
              child: Text(_descriptionExpanded ? s.tr('show_less') : s.tr('show_more')),
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildTranscriptSection() {
    final s = AppStrings.of(context);
    final scheme = Theme.of(context).colorScheme;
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

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Wrap(
                spacing: 8,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  FilledButton.tonalIcon(
                    onPressed: _subtitlesLoading
                        ? null
                        : () => _generateAutoSubtitles(
                              enableCaptionsAfter: true,
                              force: sub != null && sub.cues.isNotEmpty,
                            ),
                    icon: _subtitlesLoading
                        ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                        : const Icon(Icons.auto_awesome_rounded, size: 18),
                    label: Text(
                      sub != null && sub.cues.isNotEmpty
                          ? s.tr('regenerate_whisper')
                          : s.tr('generate_whisper'),
                    ),
                  ),
                  if (sub != null && sub.cues.isNotEmpty)
                    Chip(
                      label: Text(
                        '${sub.source == 'whisper' ? s.tr('whisper_source') : s.tr('youtube_source')}'
                        '${sub.language.isNotEmpty ? ' · ${sub.language.toUpperCase()}' : ''}',
                      ),
                      visualDensity: VisualDensity.compact,
                    ),
                ],
              ),
              if (tracks.length > 1) ...[
                const SizedBox(height: 8),
                SizedBox(
                  height: 36,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    itemCount: tracks.length,
                    separatorBuilder: (_, _) => const SizedBox(width: 6),
                    itemBuilder: (_, i) {
                      final t = tracks[i];
                      return ChoiceChip(
                        label: Text(t.name),
                        selected: _selectedCaptionLang == t.language,
                        onSelected: _subtitlesLoading ? null : (_) => _loadTranscriptLanguage(t.language),
                      );
                    },
                  ),
                ),
              ],
              if (allCues.isNotEmpty) ...[
                const SizedBox(height: 8),
                TextField(
                  controller: _transcriptFilterCtrl,
                  decoration: InputDecoration(
                    hintText: s.tr('transcript_search_hint'),
                    prefixIcon: const Icon(Icons.search_rounded, size: 18),
                    suffixIcon: _transcriptFilter.isNotEmpty
                        ? IconButton(
                            icon: const Icon(Icons.clear_rounded, size: 18),
                            onPressed: () {
                              _transcriptFilterCtrl.clear();
                              setState(() => _transcriptFilter = '');
                            },
                          )
                        : null,
                    isDense: true,
                    border: const OutlineInputBorder(),
                  ),
                  onChanged: (v) => setState(() => _transcriptFilter = v),
                ),
                const SizedBox(height: 6),
                Text(s.tr('transcript_tap_hint'), style: Theme.of(context).textTheme.bodySmall),
              ],
              if (_subtitlesLoading) ...[
                const SizedBox(height: 10),
                LinearProgressIndicator(borderRadius: BorderRadius.circular(4)),
                const SizedBox(height: 4),
                Text(s.tr('generating_captions'), style: Theme.of(context).textTheme.bodySmall),
              ],
              if (_subtitlesError != null) ...[
                const SizedBox(height: 8),
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: scheme.errorContainer,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          _subtitlesError!,
                          style: TextStyle(color: scheme.onErrorContainer, fontSize: 12),
                        ),
                      ),
                      TextButton(
                        onPressed: () => _generateAutoSubtitles(enableCaptionsAfter: true),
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
          child: allCues.isEmpty
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(Icons.subtitles_outlined, size: 40),
                        const SizedBox(height: 10),
                        Text(s.tr('transcript_empty'), style: Theme.of(context).textTheme.titleSmall),
                        const SizedBox(height: 6),
                        Text(
                          s.tr('transcript_empty_hint'),
                          textAlign: TextAlign.center,
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ],
                    ),
                  ),
                )
              : filteredEntries.isEmpty
                  ? Center(child: Text(s.tr('transcript_no_matches')))
                  : ListView.builder(
                      padding: const EdgeInsets.fromLTRB(12, 0, 12, 16),
                      itemCount: filteredEntries.length,
                      itemBuilder: (_, idx) {
                        final (origIndex, cue) = filteredEntries[idx];
                        final isActive = origIndex == activeIdx;
                        return InkWell(
                          borderRadius: BorderRadius.circular(10),
                          onTap: () => _seekTo(
                            Duration(milliseconds: (cue.start * 1000).round()),
                            showHudLabel: true,
                          ),
                          child: Container(
                            margin: const EdgeInsets.symmetric(vertical: 2),
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                            decoration: BoxDecoration(
                              color: isActive ? scheme.primaryContainer.withValues(alpha: 0.45) : null,
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                  decoration: BoxDecoration(
                                    color: isActive ? scheme.primary : scheme.surfaceContainerHighest,
                                    borderRadius: BorderRadius.circular(6),
                                  ),
                                  child: Text(
                                    formatSeconds(cue.start),
                                    style: TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w600,
                                      color: isActive ? scheme.onPrimary : scheme.onSurfaceVariant,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Text(
                                    cue.text,
                                    style: TextStyle(
                                      fontWeight: isActive ? FontWeight.w600 : FontWeight.w400,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
        ),
      ],
    );
  }

  Widget _buildCommentsSection() {
    final s = AppStrings.of(context);
    final scheme = Theme.of(context).colorScheme;
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Text(
                    s.tr('comments_heading', {'count': '${_comments.length}'}),
                    style: Theme.of(context).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
                  ),
                  const Spacer(),
                  SegmentedButton<String>(
                    showSelectedIcon: false,
                    style: SegmentedButton.styleFrom(visualDensity: VisualDensity.compact),
                    segments: [
                      ButtonSegment(value: 'top', label: Text(s.tr('comments_sort_top'))),
                      ButtonSegment(value: 'new', label: Text(s.tr('comments_sort_new'))),
                    ],
                    selected: {_commentSort},
                    onSelectionChanged: (sel) => _reloadComments(sort: sel.first),
                  ),
                ],
              ),
              if (_replyTarget != null) ...[
                const SizedBox(height: 6),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        s.tr('reply_to_hint', {'author': _replyTarget!.author}),
                        style: TextStyle(fontSize: 12, color: scheme.primary),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      icon: const Icon(Icons.close_rounded, size: 16),
                      onPressed: () => setState(() => _replyTarget = null),
                    ),
                  ],
                ),
              ],
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _commentCtrl,
                      enabled: !_postingComment,
                      decoration: InputDecoration(
                        hintText: _replyTarget != null
                            ? s.tr('reply_to_hint', {'author': _replyTarget!.author})
                            : s.tr('add_comment_hint'),
                        isDense: true,
                        border: const OutlineInputBorder(),
                      ),
                      onSubmitted: (_) => _submitComment(),
                    ),
                  ),
                  const SizedBox(width: 8),
                  FilledButton(
                    onPressed: _postingComment ? null : _submitComment,
                    child: _postingComment
                        ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                        : Text(s.tr('post')),
                  ),
                ],
              ),
            ],
          ),
        ),
        if (_commentsLoading) const LinearProgressIndicator(minHeight: 2),
        Expanded(
          child: _comments.isEmpty
              ? Center(child: Text(s.tr('comments_empty')))
              : ListView.separated(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
                  itemCount: _comments.length,
                  separatorBuilder: (_, _) => const Divider(height: 20),
                  itemBuilder: (_, i) => _buildCommentTile(_comments[i], allowReply: true),
                ),
        ),
      ],
    );
  }

  Widget _buildCommentTile(CommentItem c, {required bool allowReply}) {
    final s = AppStrings.of(context);
    final scheme = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 6,
          runSpacing: 4,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(c.author, style: Theme.of(context).textTheme.labelMedium?.copyWith(fontWeight: FontWeight.w700)),
            if (c.isUploader)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                decoration: BoxDecoration(color: scheme.primaryContainer, borderRadius: BorderRadius.circular(6)),
                child: Text(s.tr('uploader_badge'), style: TextStyle(fontSize: 10, color: scheme.onPrimaryContainer)),
              ),
            if (c.isPinned)
              Text('· ${s.tr('pinned_badge')}', style: Theme.of(context).textTheme.labelSmall),
            if (c.published.isNotEmpty)
              Text('· ${c.published}', style: Theme.of(context).textTheme.labelSmall),
          ],
        ),
        const SizedBox(height: 4),
        Text(c.text),
        const SizedBox(height: 4),
        Row(
          children: [
            if (c.likeCount > 0) ...[
              const Icon(Icons.thumb_up_outlined, size: 14),
              const SizedBox(width: 4),
              Text(formatCompactCount(c.likeCount, isDe: s.isDe), style: Theme.of(context).textTheme.labelSmall),
              const SizedBox(width: 12),
            ],
            if (c.isHearted) ...[
              Icon(Icons.favorite_rounded, size: 14, color: scheme.primary),
              const SizedBox(width: 12),
            ],
            if (allowReply && c.id.isNotEmpty)
              TextButton(
                style: TextButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  minimumSize: const Size(0, 28),
                ),
                onPressed: () => setState(() => _replyTarget = c),
                child: Text(s.tr('reply'), style: const TextStyle(fontSize: 12)),
              ),
          ],
        ),
        if (c.replies.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(left: 16, top: 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final r in c.replies) ...[
                  _buildCommentTile(r, allowReply: false),
                  const SizedBox(height: 8),
                ],
              ],
            ),
          ),
      ],
    );
  }

  Widget _buildTabbedPanel() {
    final s = AppStrings.of(context);
    return DefaultTabController(
      length: 3,
      child: Column(
        children: [
          TabBar(
            tabs: [
              Tab(text: s.tr('tab_details')),
              Tab(text: s.tr('tab_transcript')),
              Tab(text: s.tr('tab_comments')),
            ],
          ),
          Expanded(
            child: TabBarView(
              children: [
                _buildOverviewSection(),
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
    final isWide = MediaQuery.sizeOf(context).width >= 840;
    return PopScope(
      canPop: !_fullscreen,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _fullscreen) {
          unawaited(_setFullscreen(false));
        }
      },
      child: _fullscreen
          ? Scaffold(
              backgroundColor: Colors.black,
              body: _buildVideoStage(fullscreen: true),
            )
          : Scaffold(
              appBar: AppBar(
                title: Text(_effectiveTitle, maxLines: 1, overflow: TextOverflow.ellipsis),
                actions: [
                  IconButton(
                    tooltip: AppStrings.of(context).tr('continue_on_tv'),
                    icon: const Icon(Icons.tv_rounded),
                    onPressed: _openTvSheet,
                  ),
                ],
              ),
              body: isWide
                  ? Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          flex: 3,
                          child: Column(
                            children: [
                              _buildVideoStage(fullscreen: false),
                              Expanded(child: _buildOverviewSection()),
                            ],
                          ),
                        ),
                        const VerticalDivider(width: 1),
                        Expanded(
                          flex: 2,
                          child: DefaultTabController(
                            length: 2,
                            child: Column(
                              children: [
                                TabBar(
                                  tabs: [
                                    Tab(text: AppStrings.of(context).tr('tab_transcript')),
                                    Tab(text: AppStrings.of(context).tr('tab_comments')),
                                  ],
                                ),
                                Expanded(
                                  child: TabBarView(
                                    children: [
                                      _buildTranscriptSection(),
                                      _buildCommentsSection(),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    )
                  : Column(
                      children: [
                        _buildVideoStage(fullscreen: false),
                        Expanded(child: _buildTabbedPanel()),
                      ],
                    ),
            ),
    );
  }
}

class _ChapterTile extends StatelessWidget {
  const _ChapterTile({
    required this.chapter,
    required this.active,
    required this.onTap,
  });

  final VideoChapter chapter;
  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return InkWell(
      borderRadius: BorderRadius.circular(10),
      onTap: onTap,
      child: Container(
        margin: const EdgeInsets.symmetric(vertical: 2),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: BoxDecoration(
          color: active ? scheme.primaryContainer.withValues(alpha: 0.45) : null,
          borderRadius: BorderRadius.circular(10),
        ),
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
              decoration: BoxDecoration(
                color: active ? scheme.primary : scheme.surfaceContainerHighest,
                borderRadius: BorderRadius.circular(6),
              ),
              child: Text(
                formatSeconds(chapter.startSec),
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  color: active ? scheme.onPrimary : scheme.onSurfaceVariant,
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                chapter.title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontWeight: active ? FontWeight.w700 : FontWeight.w500),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ChapterScrubBar extends StatefulWidget {
  const _ChapterScrubBar({
    required this.positionSec,
    required this.durationSec,
    required this.bufferedSec,
    required this.chapters,
    required this.onSeek,
  });

  final double positionSec;
  final double durationSec;
  final double bufferedSec;
  final List<VideoChapter> chapters;
  final void Function(double sec) onSeek;

  @override
  State<_ChapterScrubBar> createState() => _ChapterScrubBarState();
}

class _ChapterScrubBarState extends State<_ChapterScrubBar> {
  double? _draggingSec;

  @override
  Widget build(BuildContext context) {
    final dur = widget.durationSec > 0 ? widget.durationSec : 1.0;
    final current = (_draggingSec ?? widget.positionSec).clamp(0.0, dur);
    final bufferedFrac = (widget.bufferedSec / dur).clamp(0.0, 1.0);

    return SizedBox(
      height: 28,
      child: Stack(
        alignment: Alignment.center,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(2),
              child: Stack(
                children: [
                  Container(height: 4, color: Colors.white24),
                  FractionallySizedBox(
                    widthFactor: bufferedFrac,
                    child: Container(height: 4, color: Colors.white54),
                  ),
                  if (widget.durationSec > 0)
                    LayoutBuilder(
                      builder: (_, box) => Stack(
                        children: [
                          for (final ch in widget.chapters)
                            if (ch.startSec > 0 && ch.startSec < widget.durationSec)
                              Positioned(
                                left: (ch.startSec / widget.durationSec) * box.maxWidth,
                                top: 0,
                                bottom: 0,
                                child: Container(width: 2, height: 4, color: Colors.black87),
                              ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ),
          SliderTheme(
            data: SliderTheme.of(context).copyWith(
              trackHeight: 4,
              activeTrackColor: Theme.of(context).colorScheme.primary,
              inactiveTrackColor: Colors.transparent,
              thumbColor: Theme.of(context).colorScheme.primary,
              thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6),
              overlayShape: const RoundSliderOverlayShape(overlayRadius: 14),
            ),
            child: Slider(
              min: 0,
              max: dur,
              value: current,
              onChanged: (v) => setState(() => _draggingSec = v),
              onChangeEnd: (v) {
                setState(() => _draggingSec = null);
                widget.onSeek(v);
              },
            ),
          ),
        ],
      ),
    );
  }
}
