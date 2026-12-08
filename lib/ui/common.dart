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

/// The noTV Video brand mark.
class AppLogo extends StatelessWidget {
  const AppLogo({super.key, this.size = 72});

  final double size;

  @override
  Widget build(BuildContext context) {
    return ExcludeSemantics(
      child: Image.asset(
        'assets/brand/app_icon.png',
        width: size,
        height: size,
        filterQuality: FilterQuality.medium,
        errorBuilder: (_, _, _) =>
            Icon(Icons.play_circle_fill_rounded, size: size, color: Theme.of(context).colorScheme.primary),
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
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 72,
                height: 72,
                decoration: BoxDecoration(color: tint.withValues(alpha: 0.12), shape: BoxShape.circle),
                child: Icon(icon, size: 34, color: tint),
              ),
              const SizedBox(height: Insets.lg),
              Text(title, textAlign: TextAlign.center, style: theme.textTheme.titleMedium),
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
                    : FilledButton.tonalIcon(
                        onPressed: onAction,
                        icon: Icon(actionIcon ?? Icons.arrow_forward_rounded),
                        label: Text(actionLabel!),
                      ),
              ],
            ],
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
  late final AnimationController _ctrl = AnimationController(vsync: this, duration: const Duration(milliseconds: 1400));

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
    final base = scheme.surfaceContainerHighest;
    final highlight = Color.lerp(base, scheme.surface, 0.6)!;
    return AnimatedBuilder(
      animation: _ctrl,
      child: widget.child,
      builder: (context, child) {
        final t = _ctrl.value * 2 - 0.5;
        return ShaderMask(
          blendMode: BlendMode.srcATop,
          shaderCallback: (rect) => LinearGradient(
            begin: Alignment.centerLeft,
            end: Alignment.centerRight,
            colors: [base, highlight, base],
            stops: [(t - 0.3).clamp(0.0, 1.0), t.clamp(0.0, 1.0), (t + 0.3).clamp(0.0, 1.0)],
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
        color: Theme.of(context).colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(radius),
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
  static const double minTileWidth = 280;

  /// Height of the text block below the thumbnail at the given text scale.
  static double textBlockHeight(TextScaler scaler) {
    final title = scaler.scale(14) * VideoCard.titleLineHeight * 2;
    final meta = scaler.scale(12) * VideoCard.metaLineHeight;
    return Insets.md + title + Insets.xs + meta + Insets.md + 4;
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
    mainAxisSpacing: spacing,
    crossAxisSpacing: spacing,
    mainAxisExtent: itemExtent,
  );
}

/// Thumbnail with duration badge and watch progress.
class VideoThumbnail extends StatelessWidget {
  const VideoThumbnail({super.key, required this.video, required this.headers, this.showOverlays = true});

  final VideoItem video;
  final Map<String, String> headers;
  final bool showOverlays;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final placeholder = ColoredBox(
      color: scheme.surfaceContainerHighest,
      child: Center(child: Icon(Icons.movie_outlined, color: scheme.onSurfaceVariant.withValues(alpha: 0.5))),
    );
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
            placeholder: (_, _) => ColoredBox(color: scheme.surfaceContainerHighest),
            errorWidget: (_, _, _) => placeholder,
          )
        else
          placeholder,
        if (showOverlays && video.duration.isNotEmpty)
          Positioned(
            right: Insets.sm,
            bottom: Insets.sm + (video.progressFraction > 0 ? 4 : 0),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              decoration: const BoxDecoration(color: NoemtTheme.videoScrimStrong, borderRadius: Radii.xsAll),
              child: Text(
                video.duration,
                style: const TextStyle(
                  color: NoemtTheme.onVideo,
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  fontFeatures: [FontFeature.tabularFigures()],
                ),
              ),
            ),
          ),
        if (showOverlays && video.progressFraction > 0)
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: LinearProgressIndicator(
              value: video.progressFraction,
              minHeight: 4,
              backgroundColor: NoemtTheme.videoTrack,
            ),
          ),
      ],
    );
  }
}

/// A video tile for grids: thumbnail, title (2 lines), meta line.
class VideoCard extends StatefulWidget {
  const VideoCard({
    super.key,
    required this.video,
    required this.headers,
    required this.heroTag,
    required this.onTap,
    this.menuItems = const [],
  });

  static const double titleLineHeight = 1.35;
  static const double metaLineHeight = 1.35;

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
    final v = widget.video;
    final meta = [v.channel, v.views, v.published].where((s) => s.isNotEmpty).join(' · ');
    return AnimatedScale(
      scale: _pressed ? 0.97 : 1,
      duration: Motion.fast,
      curve: Motion.standard,
      child: Card(
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: widget.onTap,
          onHighlightChanged: (h) => setState(() => _pressed = h),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              AspectRatio(
                aspectRatio: 16 / 9,
                child: Hero(
                  tag: widget.heroTag,
                  child: VideoThumbnail(video: v, headers: widget.headers),
                ),
              ),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(Insets.md, Insets.md, Insets.xs, Insets.md),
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
                                fontSize: 14,
                                height: VideoCard.titleLineHeight,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            const SizedBox(height: Insets.xs),
                            Text(
                              meta,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.bodySmall?.copyWith(
                                fontSize: 12,
                                height: VideoCard.metaLineHeight,
                                color: theme.colorScheme.onSurfaceVariant,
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
    );
  }
}

/// Placeholder tile mirroring [VideoCard].
class VideoCardSkeleton extends StatelessWidget {
  const VideoCardSkeleton({super.key});

  @override
  Widget build(BuildContext context) {
    return Card(
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const AspectRatio(aspectRatio: 16 / 9, child: SkeletonBox(radius: 0)),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.all(Insets.md),
              child: LayoutBuilder(
                builder: (_, box) => Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SkeletonBox(width: box.maxWidth * 0.92, height: 13),
                    const SizedBox(height: Insets.sm),
                    SkeletonBox(width: box.maxWidth * 0.6, height: 13),
                    const SizedBox(height: Insets.sm),
                    SkeletonBox(width: box.maxWidth * 0.4, height: 10),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
