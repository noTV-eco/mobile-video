import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:video_player/video_player.dart';

import '../api/video_api.dart';
import '../models/video_models.dart';
import '../services/video_notifications.dart';

class PlayerScreen extends StatefulWidget {
  const PlayerScreen({super.key, required this.api, required this.video});

  final VideoApi api;
  final VideoItem video;

  @override
  State<PlayerScreen> createState() => _PlayerScreenState();
}

class _PlayerScreenState extends State<PlayerScreen> {
  VideoPlayerController? _controller;
  ResolvedVideo? _resolved;
  List<SponsorSegment> _segments = const [];
  List<CommentItem> _comments = const [];
  final _commentCtrl = TextEditingController();
  String? _rating;
  String? _error;
  bool _loading = true;
  bool _historySynced = false;
  Timer? _tick;

  @override
  void initState() {
    super.initState();
    _init();
  }

  Future<void> _init() async {
    try {
      final results = await Future.wait([
        widget.api.resolveVideo(widget.video.id),
        widget.api.sponsorSegments(widget.video.id),
        widget.api.rating(widget.video.id),
        widget.api.comments(widget.video.id).catchError((_) => <CommentItem>[]),
      ]);
      final resolved = results[0] as ResolvedVideo;
      final segments = results[1] as List<SponsorSegment>;
      final rating = results[2] as String?;
      final comments = results[3] as List<CommentItem>;

      final url = resolved.playbackUrl;
      if (url.isEmpty) throw Exception('No playable stream returned');

      final ctrl = VideoPlayerController.networkUrl(
        Uri.parse(url),
        httpHeaders: isTrustedPlaybackUrl(url) ? widget.api.authHeaders : const <String, String>{},
      );
      await ctrl.initialize();
      if (widget.video.positionSec > 2) {
        await ctrl.seekTo(Duration(seconds: widget.video.positionSec.round()));
      }
      await ctrl.play();

      final handler = VideoNotifications.instance.mediaHandler;
      if (handler != null) {
        handler.onPlayRequested = () => _controller?.play();
        handler.onPauseRequested = () => _controller?.pause();
        handler.onSeekRequested = (pos) => _controller?.seekTo(pos);
        handler.onStopRequested = () => _controller?.pause();
        handler.updateNowPlaying(
          widget.video,
          duration: ctrl.value.duration,
          position: ctrl.value.position,
          playing: true,
        );
      }

      _tick = Timer.periodic(const Duration(seconds: 1), (_) => _onPlaybackTick());

      if (!mounted) {
        await ctrl.dispose();
        return;
      }
      setState(() {
        _resolved = resolved;
        _segments = segments;
        _rating = rating;
        _comments = comments;
        _controller = ctrl;
        _loading = false;
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = e.toString();
          _loading = false;
        });
      }
    }
  }

  Future<void> _onPlaybackTick() async {
    final c = _controller;
    if (c == null || !c.value.isInitialized) return;
    final posSec = c.value.position.inMilliseconds / 1000.0;
    final durSec = c.value.duration.inMilliseconds / 1000.0;
    final playing = c.value.isPlaying;

    final sponsor = SponsorSegment.activeAt(_segments, posSec);
    if (sponsor != null && playing) {
      await c.seekTo(Duration(milliseconds: (sponsor.end * 1000).round()));
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Skipped ${sponsor.category} segment'), duration: const Duration(seconds: 2)),
        );
      }
    }

    VideoNotifications.instance.mediaHandler?.updateNowPlaying(
      widget.video,
      duration: c.value.duration,
      position: c.value.position,
      playing: playing,
    );

    if (playing && posSec >= 2.0) {
      await widget.api.reportWatchProgress(
        widget.video,
        positionSec: posSec,
        durationSec: durSec,
        state: 'playing',
      );
      if (!_historySynced && mounted) {
        setState(() => _historySynced = true);
      }
    }
  }

  Future<void> _flushPauseOrExit() async {
    final c = _controller;
    if (c == null || !c.value.isInitialized) return;
    final posSec = c.value.position.inMilliseconds / 1000.0;
    final durSec = c.value.duration.inMilliseconds / 1000.0;
    await widget.api.reportWatchProgress(
      widget.video,
      positionSec: posSec,
      durationSec: durSec,
      state: 'paused',
      isFinal: durSec > 0 && posSec >= durSec * 0.9,
    );
  }

  Future<void> _sendToTv() async {
    try {
      final devices = await widget.api.tvDevices();
      if (!mounted) return;
      if (devices.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('No paired TVs found')));
        return;
      }
      final chosen = await showDialog<TvTarget>(
        context: context,
        builder: (ctx) => SimpleDialog(
          title: const Text('Play on TV'),
          children: devices
              .map((d) => SimpleDialogOption(
                    onPressed: () => Navigator.pop(ctx, d),
                    child: Text('${d.name} (${d.online ? "online" : "offline"})'),
                  ))
              .toList(),
        ),
      );
      if (chosen != null) {
        await widget.api.sendVideoToTv(chosen.device, widget.video.id);
        await VideoNotifications.instance.notifyEvent('Sent to ${chosen.name}', widget.video.title);
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Send to TV failed: $e')));
      }
    }
  }

  @override
  void dispose() {
    _tick?.cancel();
    unawaited(_flushPauseOrExit());
    _controller?.dispose();
    _commentCtrl.dispose();
    super.dispose();
  }

  Widget _buildVideoStage() {
    if (_loading) {
      return const AspectRatio(
        aspectRatio: 16 / 9,
        child: Center(child: CircularProgressIndicator()),
      );
    }
    if (_error != null || _controller == null) {
      return AspectRatio(
        aspectRatio: 16 / 9,
        child: Container(
          color: Colors.black,
          alignment: Alignment.center,
          padding: const EdgeInsets.all(16),
          child: Text(_error ?? 'Playback failed', style: const TextStyle(color: Colors.white)),
        ),
      );
    }
    final c = _controller!;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        AspectRatio(
          aspectRatio: c.value.aspectRatio > 0 ? c.value.aspectRatio : 16 / 9,
          child: Stack(
            alignment: Alignment.bottomCenter,
            children: [
              VideoPlayer(c),
              VideoProgressIndicator(c, allowScrubbing: true),
            ],
          ),
        ),
        ValueListenableBuilder<VideoPlayerValue>(
          valueListenable: c,
          builder: (_, v, _) => Row(
            children: [
              IconButton(
                icon: Icon(v.isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded),
                onPressed: () {
                  if (v.isPlaying) {
                    c.pause();
                    unawaited(_flushPauseOrExit());
                  } else {
                    c.play();
                  }
                },
              ),
              Text('${_fmtDur(v.position)} / ${_fmtDur(v.duration)}'),
              const Spacer(),
              if (_historySynced)
                const Padding(
                  padding: EdgeInsets.only(right: 12),
                  child: Chip(label: Text('History synced'), visualDensity: VisualDensity.compact),
                ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildDetailsAndComments() {
    final title = (_resolved?.title.isNotEmpty == true) ? _resolved!.title : widget.video.title;
    final channel = (_resolved?.channel.isNotEmpty == true) ? _resolved!.channel : widget.video.channel;
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Text(title, style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
        const SizedBox(height: 4),
        Text(channel, style: Theme.of(context).textTheme.bodyMedium),
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          children: [
            ActionChip(
              avatar: Icon(_rating == 'like' ? Icons.thumb_up : Icons.thumb_up_outlined, size: 18),
              label: const Text('Like'),
              onPressed: () async {
                final next = _rating == 'like' ? 'none' : 'like';
                final updated = await widget.api.setRating(widget.video.id, next);
                if (mounted) setState(() => _rating = updated ?? next);
              },
            ),
            ActionChip(
              avatar: Icon(_rating == 'dislike' ? Icons.thumb_down : Icons.thumb_down_outlined, size: 18),
              label: const Text('Dislike'),
              onPressed: () async {
                final next = _rating == 'dislike' ? 'none' : 'dislike';
                final updated = await widget.api.setRating(widget.video.id, next);
                if (mounted) setState(() => _rating = updated ?? next);
              },
            ),
            ActionChip(
              avatar: const Icon(Icons.tv_rounded, size: 18),
              label: const Text('Send to TV'),
              onPressed: _sendToTv,
            ),
          ],
        ),
        const Divider(height: 28),
        Text('Comments (${_comments.length})', style: Theme.of(context).textTheme.titleSmall),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _commentCtrl,
                decoration: const InputDecoration(hintText: 'Add a comment…', isDense: true, border: OutlineInputBorder()),
              ),
            ),
            const SizedBox(width: 8),
            FilledButton(
              onPressed: () async {
                final text = _commentCtrl.text.trim();
                if (text.isEmpty) return;
                await widget.api.postComment(widget.video.id, text);
                _commentCtrl.clear();
                final fresh = await widget.api.comments(widget.video.id);
                if (mounted) setState(() => _comments = fresh);
              },
              child: const Text('Post'),
            ),
          ],
        ),
        const SizedBox(height: 12),
        for (final c in _comments)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('${c.author} · ${c.published}', style: Theme.of(context).textTheme.labelMedium),
                const SizedBox(height: 2),
                Text(c.text),
              ],
            ),
          ),
      ],
    );
  }

  String _fmtDur(Duration d) {
    final m = d.inMinutes;
    final s = (d.inSeconds % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  @override
  Widget build(BuildContext context) {
    final isWide = MediaQuery.sizeOf(context).width >= 820;
    return Scaffold(
      appBar: AppBar(title: Text(widget.video.title, maxLines: 1, overflow: TextOverflow.ellipsis)),
      body: isWide
          ? Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(flex: 3, child: SingleChildScrollView(child: _buildVideoStage())),
                const VerticalDivider(width: 1),
                Expanded(flex: 2, child: _buildDetailsAndComments()),
              ],
            )
          : Column(
              children: [
                _buildVideoStage(),
                Expanded(child: _buildDetailsAndComments()),
              ],
            ),
    );
  }
}
