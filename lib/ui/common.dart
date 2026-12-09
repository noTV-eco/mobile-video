import 'dart:async';
import 'dart:io' show SocketException, HandshakeException;
import 'dart:math' as math;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';

import '../api/video_api.dart';
import '../l10n/app_strings.dart';
import '../models/video_models.dart';
import '../theme.dart';

/// Turns an exception into a short, human sentence in the current language.
String friendlyError(Object error, AppStrings s) {
  if (error is UnauthorizedException) return s.tr('session_expired');
  if (error is TimeoutException) return s.tr('err_timeout');
  if (error is SocketException || error is HandshakeException || error is http.ClientException) {
    return s.tr('err_network');
  }
  if (error is ApiException) {
    if (error.statusCode >= 500) return s.tr('err_server');
    final msg = error.message.trim();
    if (msg.isNotEmpty && !msg.startsWith('HTTP ')) return msg;
    return s.tr('err_generic', {'error': '${error.statusCode}'});
  }
  var raw = error.toString().trim();
  if (raw.startsWith('Exception: ')) raw = raw.substring('Exception: '.length);
  if (raw.isEmpty) return s.tr('err_generic', {'error': '?'});
  return raw.length > 160 ? s.tr('err_generic', {'error': '${raw.substring(0, 157)}…'}) : raw;
}

/// Shows a floating snackbar, replacing the current one.
void showAppSnack(BuildContext context, String message, {SnackBarAction? action, Duration? duration}) {
  final messenger = ScaffoldMessenger.maybeOf(context);
  if (messenger == null) return;
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message), action: action, duration: duration ?? const Duration(seconds: 4)));
}

/// The noTV Video brand mark: a gold tile with a play glyph above a
/// progress line (watch anywhere, continue anywhere). Drawn, so it stays
/// crisp at every size and needs no bitmap.
class AppLogo extends StatelessWidget {
  const AppLogo({super.key, this.size = 72});

  final double size;

  @override
  Widget build(BuildContext context) {
    return ExcludeSemantics(
      child: SizedBox.square(
        dimension: size,
        child: const CustomPaint(painter: _LogoPainter()),
      ),
    );
  }
}

class _LogoPainter extends CustomPainter {
  const _LogoPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.shortestSide;
    final rect = Offset.zero & Size.square(s);
    final tile = RRect.fromRectAndRadius(rect, Radius.circular(s * 0.28));
    canvas.drawRRect(
      tile,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Cinema.goldBright, Cinema.gold, Color(0xFFD08A12)],
          stops: [0, 0.45, 1],
        ).createShader(rect),
    );
    // Play glyph with softened corners.
    final ink = Paint()
      ..color = Cinema.onGold
      ..style = PaintingStyle.fill
      ..strokeJoin = StrokeJoin.round;
    final play = Path()
      ..moveTo(s * 0.39, s * 0.24)
      ..lineTo(s * 0.70, s * 0.43)
      ..lineTo(s * 0.39, s * 0.62)
      ..close();
    canvas.drawPath(play, ink);
    canvas.drawPath(
      play,
      Paint()
        ..color = Cinema.onGold
        ..style = PaintingStyle.stroke
        ..strokeWidth = s * 0.06
        ..strokeJoin = StrokeJoin.round,
    );
    // Progress line: watched part solid, the rest faint.
    final y = s * 0.78;
    final h = s * 0.07;
    final track = RRect.fromLTRBR(s * 0.22, y - h / 2, s * 0.78, y + h / 2, Radius.circular(h / 2));
    canvas.drawRRect(track, Paint()..color = Cinema.onGold.withValues(alpha: 0.28));
    canvas.drawRRect(
      RRect.fromLTRBR(s * 0.22, y - h / 2, s * 0.56, y + h / 2, Radius.circular(h / 2)),
      Paint()..color = Cinema.onGold,
    );
  }

  @override
  bool shouldRepaint(_LogoPainter oldDelegate) => false;
}

/// Logo + "noTV VIDEO" wordmark for headers.
class BrandWordmark extends StatelessWidget {
  const BrandWordmark({super.key, this.logoSize = 30, this.color});

  final double logoSize;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final fg = color ?? theme.colorScheme.onSurface;
    final s = AppStrings.of(context);
    return Semantics(
      header: true,
      label: s.tr('app_title'),
      child: ExcludeSemantics(
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            AppLogo(size: logoSize),
            const SizedBox(width: Insets.sm + Insets.xxs),
            Flexible(
              child: Text.rich(
                TextSpan(
                  children: [
                    TextSpan(
                      text: 'noTV ',
                      style: TextStyle(color: fg, fontWeight: FontWeight.w800),
                    ),
                    TextSpan(
                      text: s.tr('wordmark_video'),
                      style: TextStyle(
                        // Dark text means a light page: use the deeper amber for contrast.
                        color: fg.computeLuminance() < 0.4 ? Cinema.amber : Cinema.gold,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 2.2,
                      ),
                    ),
                  ],
                ),
                maxLines: 1,
                overflow: TextOverflow.fade,
                softWrap: false,
                style: theme.textTheme.titleLarge?.copyWith(
                  fontFamily: Cinema.displayFamily,
                  fontFamilyFallback: Cinema.displayFallback,
                  fontSize: 21,
                  height: 1,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Centered icon + title + explanation + optional action. Used for empty and
/// error states. Scrolls when the space is too small (large text, landscape).
class StateMessage extends StatelessWidget {
  const StateMessage({
    super.key,
    required this.icon,
    required this.title,
    this.message,
    this.actionLabel,
    this.actionIcon,
    this.onAction,
    this.isError = false,
  });

  final IconData icon;
  final String title;
  final String? message;
  final String? actionLabel;
  final IconData? actionIcon;
  final VoidCallback? onAction;
  final bool isError;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final tint = isError ? scheme.error : scheme.primary;
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: Insets.xl, vertical: Insets.xxl),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: TweenAnimationBuilder<double>(
            tween: Tween(begin: 0, end: 1),
            duration: Motion.slow,
            curve: Motion.emphasized,
            builder: (context, t, child) => Opacity(
              opacity: t,
              child: Transform.translate(offset: Offset(0, 12 * (1 - t)), child: child),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                // A spotlight: soft glow, thin ring, icon.
                SizedBox.square(
                  dimension: 120,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: RadialGradient(
                        colors: [tint.withValues(alpha: 0.22), tint.withValues(alpha: 0)],
                        stops: const [0.25, 1],
                      ),
                    ),
                    child: Center(
                      child: Container(
                        width: 76,
                        height: 76,
                        decoration: BoxDecoration(
                          color: scheme.surfaceContainer,
                          shape: BoxShape.circle,
                          border: Border.all(color: tint.withValues(alpha: 0.45), width: 1.5),
                        ),
                        child: Icon(icon, size: 34, color: tint),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: Insets.md),
                Text(title, textAlign: TextAlign.center, style: theme.textTheme.headlineSmall),
                if (message != null && message!.isNotEmpty) ...[
                  const SizedBox(height: Insets.sm),
                  Text(
                    message!,
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
                  ),
                ],
                if (actionLabel != null && onAction != null) ...[
                  const SizedBox(height: Insets.xl),
                  isError
                      ? FilledButton.icon(
                          onPressed: onAction,
                          icon: Icon(actionIcon ?? Icons.refresh_rounded),
                          label: Text(actionLabel!),
                        )
                      : OutlinedButton.icon(
                          onPressed: onAction,
                          icon: Icon(actionIcon ?? Icons.arrow_forward_rounded),
                          label: Text(actionLabel!),
                        ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Lightweight shimmer: sweeps a soft highlight over its child's shape.
class Shimmer extends StatefulWidget {
  const Shimmer({super.key, required this.child});

  final Widget child;

  @override
  State<Shimmer> createState() => _ShimmerState();
}

class _ShimmerState extends State<Shimmer> with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl = AnimationController(vsync: this, duration: const Duration(milliseconds: 1500));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final reduceMotion = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (reduceMotion) {
      _ctrl.stop();
    } else if (!_ctrl.isAnimating) {
      _ctrl.repeat();
    }
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final base = scheme.surfaceContainerHigh;
    final highlight = Color.lerp(base, scheme.onSurface, 0.07)!;
    return AnimatedBuilder(
      animation: _ctrl,
      child: widget.child,
      builder: (context, child) {
        final t = _ctrl.value * 2 - 0.5;
        return ShaderMask(
          blendMode: BlendMode.srcATop,
          shaderCallback: (rect) => LinearGradient(
            begin: const Alignment(-1, -0.3),
            end: const Alignment(1, 0.3),
            colors: [base, highlight, base],
            stops: [(t - 0.25).clamp(0.0, 1.0), t.clamp(0.0, 1.0), (t + 0.25).clamp(0.0, 1.0)],
          ).createShader(rect),
          child: child,
        );
      },
    );
  }
}

/// A rounded placeholder block for skeletons.
class SkeletonBox extends StatelessWidget {
  const SkeletonBox({super.key, this.width, this.height = 12, this.radius = Radii.xs});

  final double? width;
  final double height;
  final double radius;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(radius),
      ),
    );
  }
}

/// Fades and lifts its child in once, staggered by [index]. Cheap: a single
/// controller, no timers, and nothing at all when animations are disabled.
class EntranceFade extends StatefulWidget {
  const EntranceFade({super.key, required this.index, required this.child});

  final int index;
  final Widget child;

  static const int maxStagger = 8;
  static const Duration step = Duration(milliseconds: 40);
  static const Duration duration = Duration(milliseconds: 260);

  @override
  State<EntranceFade> createState() => _EntranceFadeState();
}

class _EntranceFadeState extends State<EntranceFade> with SingleTickerProviderStateMixin {
  late final int _delayMs = EntranceFade.step.inMilliseconds * widget.index.clamp(0, EntranceFade.maxStagger);
  late final AnimationController _ctrl = AnimationController(
    vsync: this,
    duration: Duration(milliseconds: EntranceFade.duration.inMilliseconds + _delayMs),
  );
  late final Animation<double> _t = CurvedAnimation(
    parent: _ctrl,
    curve: Interval(_delayMs / (EntranceFade.duration.inMilliseconds + _delayMs), 1, curve: Motion.emphasized),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_ctrl.isAnimating || _ctrl.isCompleted) return;
    final reduceMotion = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (reduceMotion) {
      _ctrl.value = 1;
    } else {
      _ctrl.forward();
    }
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _t,
      child: widget.child,
      builder: (context, child) => Opacity(
        opacity: _t.value,
        child: Transform.translate(offset: Offset(0, 16 * (1 - _t.value)), child: child),
      ),
    );
  }
}

/// Grid geometry shared by the video grid and its skeleton.
class VideoGridLayout {
  const VideoGridLayout._(this.columns, this.itemExtent, this.padding);

  final int columns;
  final double itemExtent;
  final double padding;

  static const double spacing = Insets.lg;
  static const double runSpacing = Insets.xl;
  static const double minTileWidth = 280;

  /// Height of the text block below the thumbnail at the given text scale.
  static double textBlockHeight(TextScaler scaler) {
    final title = scaler.scale(14.5) * VideoCard.titleLineHeight * 2;
    final meta = scaler.scale(12.5) * VideoCard.metaLineHeight;
    return VideoCard.textGap + title + Insets.xs + meta + 2;
  }

  factory VideoGridLayout.of(BuildContext context, double width) {
    final padding = width >= 600 ? Insets.xl : Insets.lg;
    final usable = math.max(0.0, width - padding * 2);
    final columns = math.max(1, math.min(5, ((usable + spacing) / (minTileWidth + spacing)).floor()));
    final tileWidth = (usable - spacing * (columns - 1)) / columns;
    final extent = tileWidth * 9 / 16 + textBlockHeight(MediaQuery.textScalerOf(context)) + 2;
    return VideoGridLayout._(columns, extent, padding);
  }

  SliverGridDelegate get delegate => SliverGridDelegateWithFixedCrossAxisCount(
    crossAxisCount: columns,
    mainAxisSpacing: runSpacing,
    crossAxisSpacing: spacing,
    mainAxisExtent: itemExtent,
  );
}

/// Placeholder "poster" for videos without (or before) artwork: a muted,
/// stable per-video gradient so a grid never looks like a wall of grey.
class PosterPlaceholder extends StatelessWidget {
  const PosterPlaceholder({super.key, required this.seed, this.showIcon = true});

  final String seed;
  final bool showIcon;

  static Color tintFor(String seed, Brightness brightness) {
    var h = 0;
    for (final c in seed.codeUnits) {
      h = (h * 31 + c) & 0x7fffffff;
    }
    final hue = (h % 360).toDouble();
    final dark = brightness == Brightness.dark;
    return HSLColor.fromAHSL(1, hue, dark ? 0.30 : 0.28, dark ? 0.20 : 0.74).toColor();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final brightness = Theme.of(context).brightness;
    final tint = tintFor(seed, brightness);
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [tint, Color.lerp(tint, scheme.surfaceContainerHighest, 0.7)!],
        ),
      ),
      child: showIcon
          ? Center(
              child: Icon(Icons.movie_creation_outlined, size: 28, color: scheme.onSurface.withValues(alpha: 0.28)),
            )
          : null,
    );
  }
}

/// Thumbnail with duration badge and watch progress.
class VideoThumbnail extends StatelessWidget {
  const VideoThumbnail({super.key, required this.video, required this.headers, this.showOverlays = true});

  final VideoItem video;
  final Map<String, String> headers;
  final bool showOverlays;

  @override
  Widget build(BuildContext context) {
    final placeholder = PosterPlaceholder(seed: video.id);
    return Stack(
      fit: StackFit.expand,
      children: [
        if (video.bestThumbnail.isNotEmpty)
          CachedNetworkImage(
            imageUrl: video.bestThumbnail,
            // Only attach credentials to trusted platform hosts.
            httpHeaders: isTrustedPlaybackUrl(video.bestThumbnail) ? headers : null,
            fit: BoxFit.cover,
            fadeInDuration: Motion.medium,
            placeholder: (_, _) => PosterPlaceholder(seed: video.id, showIcon: false),
            errorWidget: (_, _, _) => placeholder,
          )
        else
          placeholder,
        if (showOverlays && video.duration.isNotEmpty)
          Positioned(
            right: Insets.sm - 2,
            bottom: Insets.sm - 2 + (video.progressFraction > 0 ? 4 : 0),
            child: DurationBadge(text: video.duration),
          ),
        if (showOverlays && video.progressFraction > 0)
          Positioned(left: 0, right: 0, bottom: 0, child: ArtProgressBar(value: video.progressFraction)),
      ],
    );
  }
}

/// Small dark pill with a duration, for use on top of artwork.
class DurationBadge extends StatelessWidget {
  const DurationBadge({super.key, required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    return MediaQuery.withClampedTextScaling(
      maxScaleFactor: 1.3,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
        decoration: const BoxDecoration(color: NoemtTheme.videoScrimStrong, borderRadius: Radii.xsAll),
        child: Text(
          text,
          style: const TextStyle(
            color: NoemtTheme.onVideo,
            fontSize: 11,
            fontWeight: FontWeight.w700,
            letterSpacing: 0.3,
            fontFeatures: [FontFeature.tabularFigures()],
          ),
        ),
      ),
    );
  }
}

/// Gold watch-progress line drawn on top of artwork.
class ArtProgressBar extends StatelessWidget {
  const ArtProgressBar({super.key, required this.value, this.height = 4});

  final double value;
  final double height;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: height,
      child: Stack(
        fit: StackFit.expand,
        children: [
          const ColoredBox(color: NoemtTheme.videoTrack),
          FractionallySizedBox(
            alignment: Alignment.centerLeft,
            widthFactor: value.clamp(0.0, 1.0),
            child: const DecoratedBox(
              decoration: BoxDecoration(gradient: LinearGradient(colors: [Cinema.gold, Cinema.goldBright])),
            ),
          ),
        ],
      ),
    );
  }
}

/// A poster-first video tile for grids: borderless 16:9 artwork, then the
/// title (2 lines) and a quiet meta line.
class VideoCard extends StatefulWidget {
  const VideoCard({
    super.key,
    required this.video,
    required this.headers,
    required this.heroTag,
    required this.onTap,
    this.menuItems = const [],
  });

  static const double titleLineHeight = 1.3;
  static const double metaLineHeight = 1.35;
  static const double textGap = 10;

  final VideoItem video;
  final Map<String, String> headers;
  final Object heroTag;
  final VoidCallback onTap;

  /// Optional overflow menu entries: (icon, label, action).
  final List<(IconData, String, VoidCallback)> menuItems;

  @override
  State<VideoCard> createState() => _VideoCardState();
}

class _VideoCardState extends State<VideoCard> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final v = widget.video;
    final meta = [v.channel, v.views, v.published].where((s) => s.isNotEmpty).join(' · ');
    return Semantics(
      button: true,
      child: AnimatedScale(
        scale: _pressed ? 0.97 : 1,
        duration: Motion.fast,
        curve: Motion.standard,
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            onTap: widget.onTap,
            onHighlightChanged: (h) => setState(() => _pressed = h),
            borderRadius: Radii.posterAll,
            splashColor: scheme.primary.withValues(alpha: 0.12),
            highlightColor: Colors.transparent,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                AspectRatio(
                  aspectRatio: 16 / 9,
                  child: DecoratedBox(
                    position: DecorationPosition.foreground,
                    decoration: BoxDecoration(
                      borderRadius: Radii.posterAll,
                      border: Border.all(color: scheme.onSurface.withValues(alpha: 0.06)),
                    ),
                    child: ClipRRect(
                      borderRadius: Radii.posterAll,
                      child: Hero(
                        tag: widget.heroTag,
                        child: VideoThumbnail(video: v, headers: widget.headers),
                      ),
                    ),
                  ),
                ),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.only(top: VideoCard.textGap, left: Insets.xxs),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                v.title,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.titleSmall?.copyWith(
                                  fontSize: 14.5,
                                  height: VideoCard.titleLineHeight,
                                  fontWeight: FontWeight.w600,
                                  letterSpacing: -0.1,
                                ),
                              ),
                              const SizedBox(height: Insets.xs),
                              Text(
                                meta,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.bodySmall?.copyWith(
                                  fontSize: 12.5,
                                  height: VideoCard.metaLineHeight,
                                  color: scheme.onSurfaceVariant,
                                ),
                              ),
                            ],
                          ),
                        ),
                        if (widget.menuItems.isNotEmpty)
                          PopupMenuButton<int>(
                            tooltip: AppStrings.of(context).tr('more_actions'),
                            icon: const Icon(Icons.more_vert_rounded, size: 20),
                            padding: EdgeInsets.zero,
                            onSelected: (i) => widget.menuItems[i].$3(),
                            itemBuilder: (_) => [
                              for (var i = 0; i < widget.menuItems.length; i++)
                                PopupMenuItem(
                                  value: i,
                                  child: Row(
                                    children: [
                                      Icon(widget.menuItems[i].$1, size: 20),
                                      const SizedBox(width: Insets.md),
                                      Flexible(child: Text(widget.menuItems[i].$2)),
                                    ],
                                  ),
                                ),
                            ],
                          ),
                      ],
                    ),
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

/// Placeholder tile mirroring [VideoCard].
class VideoCardSkeleton extends StatelessWidget {
  const VideoCardSkeleton({super.key});

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const AspectRatio(
          aspectRatio: 16 / 9,
          child: SkeletonBox(radius: Radii.poster),
        ),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.only(top: VideoCard.textGap + 2),
            child: LayoutBuilder(
              builder: (_, box) => Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SkeletonBox(width: box.maxWidth * 0.92, height: 13),
                  const SizedBox(height: Insets.sm),
                  SkeletonBox(width: box.maxWidth * 0.55, height: 13),
                  const SizedBox(height: Insets.sm),
                  SkeletonBox(width: box.maxWidth * 0.35, height: 10),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// "12 min left" / "1 h 5 min left" / "40% watched" for a partly watched video.
String? remainingLabel(VideoItem v, AppStrings s) {
  if (v.durationSec > 0 && v.positionSec > 0) {
    final rem = (v.durationSec - v.positionSec).clamp(0, double.infinity);
    final mins = math.max(1, (rem / 60).round());
    if (mins >= 60) {
      return s.tr('time_left_hm', {'h': '${mins ~/ 60}', 'min': '${mins % 60}'});
    }
    return s.tr('time_left_min', {'min': '$mins'});
  }
  final f = v.progressFraction;
  if (f > 0) return s.tr('percent_watched', {'percent': '${(f * 100).round()}'});
  return null;
}

/// Section title row above a rail or grid.
class SectionHeader extends StatelessWidget {
  const SectionHeader({super.key, required this.title, this.actionLabel, this.onAction});

  final String title;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Container(
          width: 4,
          height: 20,
          decoration: BoxDecoration(color: theme.colorScheme.primary, borderRadius: Radii.pillAll),
        ),
        const SizedBox(width: Insets.sm + Insets.xxs),
        Expanded(
          child: Semantics(
            header: true,
            child: Text(title, style: theme.textTheme.headlineSmall, maxLines: 1, overflow: TextOverflow.ellipsis),
          ),
        ),
        if (actionLabel != null && onAction != null)
          TextButton(
            onPressed: onAction,
            style: TextButton.styleFrom(foregroundColor: theme.colorScheme.primary),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [Text(actionLabel!), const Icon(Icons.chevron_right_rounded, size: 20)],
            ),
          ),
      ],
    );
  }
}
