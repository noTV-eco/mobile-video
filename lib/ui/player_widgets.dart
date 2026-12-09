import 'dart:ui' show ImageFilter;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../l10n/app_strings.dart';
import '../models/video_models.dart';
import '../theme.dart';
import 'common.dart';

/// Seek bar for the video overlay: played / buffered range, chapter gaps,
/// colored segment ranges, a time bubble while dragging, and slider semantics.
class SeekBar extends StatefulWidget {
  const SeekBar({
    super.key,
    required this.positionSec,
    required this.durationSec,
    required this.bufferedSec,
    required this.onSeek,
    this.chapters = const [],
    this.segments = const [],
    this.onDragStart,
    this.onDragEnd,
    this.semanticsLabel,
  });

  final double positionSec;
  final double durationSec;
  final double bufferedSec;
  final List<VideoChapter> chapters;
  final List<SponsorSegment> segments;
  final void Function(double sec) onSeek;
  final VoidCallback? onDragStart;
  final VoidCallback? onDragEnd;
  final String? semanticsLabel;

  static const double inset = 8;

  @override
  State<SeekBar> createState() => _SeekBarState();
}

class _SeekBarState extends State<SeekBar> {
  double? _dragSec;

  double get _dur => widget.durationSec > 0 ? widget.durationSec : 0;

  double _secAt(double dx, double width) {
    final usable = width - SeekBar.inset * 2;
    if (usable <= 0 || _dur <= 0) return 0;
    return ((dx - SeekBar.inset) / usable).clamp(0.0, 1.0) * _dur;
  }

  void _start(double sec) {
    widget.onDragStart?.call();
    HapticFeedback.selectionClick();
    setState(() => _dragSec = sec);
  }

  void _end() {
    final target = _dragSec;
    setState(() => _dragSec = null);
    if (target != null) widget.onSeek(target);
    widget.onDragEnd?.call();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final pos = (_dragSec ?? widget.positionSec).clamp(0.0, _dur > 0 ? _dur : 0.0);
    final chapter = _dragSec == null ? null : VideoChapter.activeAt(widget.chapters, pos);

    return LayoutBuilder(
      builder: (context, box) {
        final width = box.maxWidth;
        final frac = _dur > 0 ? pos / _dur : 0.0;
        final thumbX = SeekBar.inset + frac * (width - SeekBar.inset * 2);
        return Semantics(
          slider: true,
          label: widget.semanticsLabel,
          value: '${formatSeconds(pos)} / ${formatSeconds(_dur)}',
          increasedValue: formatSeconds((pos + 10).clamp(0, _dur)),
          decreasedValue: formatSeconds((pos - 10).clamp(0, _dur)),
          onIncrease: _dur > 0 ? () => widget.onSeek((pos + 10).clamp(0, _dur)) : null,
          onDecrease: _dur > 0 ? () => widget.onSeek((pos - 10).clamp(0, _dur)) : null,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onHorizontalDragStart: (d) => _start(_secAt(d.localPosition.dx, width)),
            onHorizontalDragUpdate: (d) => setState(() => _dragSec = _secAt(d.localPosition.dx, width)),
            onHorizontalDragEnd: (_) => _end(),
            onHorizontalDragCancel: () {
              setState(() => _dragSec = null);
              widget.onDragEnd?.call();
            },
            onTapDown: (d) => _start(_secAt(d.localPosition.dx, width)),
            onTapUp: (_) => _end(),
            onTapCancel: () {
              if (_dragSec != null) _end();
            },
            child: SizedBox(
              height: 36,
              width: width,
              child: Stack(
                clipBehavior: Clip.none,
                children: [
                  Positioned.fill(
                    child: TweenAnimationBuilder<double>(
                      tween: Tween(end: _dragSec != null ? 1 : 0),
                      duration: Motion.fast,
                      builder: (_, t, _) => CustomPaint(
                        painter: _ScrubPainter(
                          frac: frac,
                          bufferedFrac: _dur > 0 ? (widget.bufferedSec / _dur).clamp(0.0, 1.0) : 0,
                          durationSec: _dur,
                          chapters: widget.chapters,
                          segments: widget.segments,
                          played: scheme.primary,
                          emphasis: t,
                        ),
                      ),
                    ),
                  ),
                  if (_dragSec != null)
                    Positioned(
                      left: (thumbX - 80).clamp(0.0, (width - 160).clamp(0.0, double.infinity)),
                      bottom: 34,
                      width: 160,
                      child: IgnorePointer(
                        child: Center(
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: Insets.md, vertical: 6),
                            decoration: const BoxDecoration(
                              color: NoemtTheme.videoScrimStrong,
                              borderRadius: Radii.smAll,
                            ),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  formatSeconds(pos),
                                  style: const TextStyle(
                                    color: NoemtTheme.onVideo,
                                    fontWeight: FontWeight.w700,
                                    fontSize: 14,
                                    fontFeatures: [FontFeature.tabularFigures()],
                                  ),
                                ),
                                if (chapter != null && chapter.title.isNotEmpty)
                                  Text(
                                    chapter.title,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(color: NoemtTheme.onVideoMuted, fontSize: 11),
                                  ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class _ScrubPainter extends CustomPainter {
  _ScrubPainter({
    required this.frac,
    required this.bufferedFrac,
    required this.durationSec,
    required this.chapters,
    required this.segments,
    required this.played,
    required this.emphasis,
  });

  final double frac;
  final double bufferedFrac;
  final double durationSec;
  final List<VideoChapter> chapters;
  final List<SponsorSegment> segments;
  final Color played;
  final double emphasis;

  @override
  void paint(Canvas canvas, Size size) {
    const inset = SeekBar.inset;
    final w = size.width - inset * 2;
    if (w <= 0) return;
    final h = 4 + 2 * emphasis;
    final cy = size.height / 2;
    final top = cy - h / 2;
    RRect bar(double from, double to) => RRect.fromLTRBR(
      inset + from.clamp(0.0, 1.0) * w,
      top,
      inset + to.clamp(0.0, 1.0) * w,
      top + h,
      Radius.circular(h / 2),
    );

    final paint = Paint();
    canvas.drawRRect(bar(0, 1), paint..color = NoemtTheme.videoTrack);
    if (bufferedFrac > 0) canvas.drawRRect(bar(0, bufferedFrac), paint..color = NoemtTheme.videoBuffered);
    if (durationSec > 0) {
      for (final seg in segments) {
        canvas.drawRect(
          Rect.fromLTRB(
            inset + (seg.start / durationSec).clamp(0.0, 1.0) * w,
            top,
            inset + (seg.end / durationSec).clamp(0.0, 1.0) * w,
            top + h,
          ),
          paint..color = NoemtTheme.segmentColor(seg.category).withValues(alpha: 0.9),
        );
      }
    }
    if (frac > 0) canvas.drawRRect(bar(0, frac), paint..color = played);
    if (durationSec > 0) {
      // Chapter boundaries as small gaps.
      paint
        ..color = NoemtTheme.videoBackground
        ..blendMode = BlendMode.srcOver;
      for (final ch in chapters) {
        if (ch.startSec <= 0 || ch.startSec >= durationSec) continue;
        final x = inset + (ch.startSec / durationSec) * w;
        canvas.drawRect(Rect.fromLTRB(x - 1, top, x + 1, top + h), paint);
      }
    }
    final thumbR = 6 + 2 * emphasis;
    canvas.drawCircle(Offset(inset + frac.clamp(0.0, 1.0) * w, cy), thumbR, Paint()..color = played);
  }

  @override
  bool shouldRepaint(_ScrubPainter old) =>
      old.frac != frac ||
      old.bufferedFrac != bufferedFrac ||
      old.durationSec != durationSec ||
      old.emphasis != emphasis ||
      old.played != played ||
      !identical(old.chapters, chapters) ||
      !identical(old.segments, segments);
}

/// Feedback bubble for double-tap seeking on the left or right side.
class SeekFlash extends StatelessWidget {
  const SeekFlash({super.key, required this.forward, required this.seconds});

  final bool forward;
  final int seconds;

  @override
  Widget build(BuildContext context) {
    const radius = Radius.circular(400);
    return IgnorePointer(
      child: Align(
        alignment: forward ? Alignment.centerRight : Alignment.centerLeft,
        child: FractionallySizedBox(
          widthFactor: 0.4,
          heightFactor: 1,
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: NoemtTheme.onVideo.withValues(alpha: 0.12),
              borderRadius: forward
                  ? const BorderRadius.only(topLeft: radius, bottomLeft: radius)
                  : const BorderRadius.only(topRight: radius, bottomRight: radius),
            ),
            child: Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    forward ? Icons.fast_forward_rounded : Icons.fast_rewind_rounded,
                    color: NoemtTheme.onVideo,
                    size: 32,
                  ),
                  const SizedBox(height: Insets.xs),
                  Text(
                    '${forward ? '+' : '−'}$seconds s',
                    style: const TextStyle(color: NoemtTheme.onVideo, fontWeight: FontWeight.w700),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Title row for the player's bottom sheets.
class SheetHeader extends StatelessWidget {
  const SheetHeader({super.key, required this.title, this.subtitle, this.icon});

  final String title;
  final String? subtitle;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(Insets.xl, 0, Insets.xl, Insets.md),
      child: Row(
        children: [
          if (icon != null) ...[Icon(icon, color: theme.colorScheme.primary), const SizedBox(width: Insets.md)],
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: theme.textTheme.titleMedium),
                if (subtitle != null)
                  Text(
                    subtitle!,
                    style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Small time pill used in chapter and transcript rows.
class TimePill extends StatelessWidget {
  const TimePill({super.key, required this.seconds, required this.active});

  final double seconds;
  final bool active;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return AnimatedContainer(
      duration: Motion.medium,
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
      decoration: BoxDecoration(
        color: active ? scheme.primary : scheme.surfaceContainerHighest,
        borderRadius: Radii.smAll,
      ),
      child: Text(
        formatSeconds(seconds),
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w700,
          fontFeatures: const [FontFeature.tabularFigures()],
          color: active ? scheme.onPrimary : scheme.onSurfaceVariant,
        ),
      ),
    );
  }
}

/// A tappable row (chapter / transcript line) with active highlight.
class SeekableRow extends StatelessWidget {
  const SeekableRow({
    super.key,
    required this.seconds,
    required this.text,
    required this.active,
    required this.onTap,
    this.maxLines,
  });

  final double seconds;
  final String text;
  final bool active;
  final VoidCallback onTap;
  final int? maxLines;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: Insets.xxs),
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          borderRadius: Radii.mdAll,
          onTap: onTap,
          child: AnimatedContainer(
            duration: Motion.medium,
            curve: Motion.standard,
            constraints: const BoxConstraints(minHeight: 48),
            padding: const EdgeInsets.symmetric(horizontal: Insets.md, vertical: Insets.sm + Insets.xxs),
            decoration: BoxDecoration(
              color: active ? scheme.primary.withValues(alpha: 0.12) : Colors.transparent,
              borderRadius: Radii.mdAll,
              border: Border.all(color: active ? scheme.primary.withValues(alpha: 0.35) : Colors.transparent),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.only(top: 1),
                  child: TimePill(seconds: seconds, active: active),
                ),
                const SizedBox(width: Insets.md),
                Expanded(
                  child: AnimatedDefaultTextStyle(
                    duration: Motion.medium,
                    style: (textTheme.bodyMedium ?? const TextStyle()).copyWith(
                      fontWeight: active ? FontWeight.w600 : FontWeight.w400,
                      color: active ? scheme.onSurface : scheme.onSurface.withValues(alpha: 0.85),
                    ),
                    child: Text(text, maxLines: maxLines, overflow: maxLines == null ? null : TextOverflow.ellipsis),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Edge-to-edge ambience for the watch page: the video's artwork, heavily
/// blurred and dimmed, fading into the page background.
class BlurredBackdrop extends StatelessWidget {
  const BlurredBackdrop({super.key, required this.video, required this.headers, this.height = 420});

  final VideoItem video;
  final Map<String, String> headers;
  final double height;

  @override
  Widget build(BuildContext context) {
    final bg = Theme.of(context).scaffoldBackgroundColor;
    return IgnorePointer(
      child: ExcludeSemantics(
        child: SizedBox(
          height: height,
          child: Stack(
            fit: StackFit.expand,
            children: [
              Opacity(
                opacity: 0.5,
                child: ImageFiltered(
                  imageFilter: ImageFilter.blur(sigmaX: 48, sigmaY: 48, tileMode: TileMode.decal),
                  child: VideoThumbnail(video: video, headers: headers, showOverlays: false),
                ),
              ),
              DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [bg.withValues(alpha: 0.1), bg.withValues(alpha: 0.55), bg],
                    stops: const [0, 0.55, 1],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
