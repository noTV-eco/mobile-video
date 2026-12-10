import 'dart:async';
import 'dart:io' show SocketException, HandshakeException;
import 'dart:math' as math;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';
import 'package:noemt_m3e/noemt_m3e.dart';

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

/// The noTV Video mark: a flat teal tile with a play glyph and a short
/// progress line. Drawn, so it stays crisp at every size.
class AppLogo extends StatelessWidget {
  const AppLogo({super.key, this.size = 56});

  final double size;

  @override
  Widget build(BuildContext context) {
    return ExcludeSemantics(
      child: SizedBox.square(
        dimension: size,
        child: CustomPaint(painter: _LogoPainter(Theme.of(context).colorScheme)),
      ),
    );
  }
}

class _LogoPainter extends CustomPainter {
  const _LogoPainter(this.scheme);

  final ColorScheme scheme;

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.shortestSide;
    canvas.drawRRect(
      RRect.fromRectAndRadius(Offset.zero & Size.square(s), Radius.circular(s * 0.24)),
      Paint()..color = scheme.primary,
    );
    final fg = Paint()..color = scheme.onPrimary;
    final play = Path()
      ..moveTo(s * 0.40, s * 0.27)
      ..lineTo(s * 0.68, s * 0.45)
      ..lineTo(s * 0.40, s * 0.63)
      ..close();
    canvas.drawPath(play, fg);
    final y = s * 0.77;
    final h = s * 0.05;
    canvas.drawRRect(
      RRect.fromLTRBR(s * 0.26, y - h / 2, s * 0.74, y + h / 2, Radius.circular(h / 2)),
      Paint()..color = scheme.onPrimary.withValues(alpha: 0.4),
    );
    canvas.drawRRect(RRect.fromLTRBR(s * 0.26, y - h / 2, s * 0.52, y + h / 2, Radius.circular(h / 2)), fg);
  }

  @override
  bool shouldRepaint(_LogoPainter oldDelegate) => oldDelegate.scheme != scheme;
}

/// Icon, title, one sentence and one action. Used for empty and error
/// states. Scrolls when the space is too small (large text, landscape).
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
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: Insets.xl, vertical: Insets.xxl),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 360),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ExcludeSemantics(
                child: M3eShapeAvatar(
                  spec: isError ? M3eShapeSpec.sunny : M3eShapeSpec.cookie9,
                  size: 88,
                  background: isError ? scheme.errorContainer : scheme.secondaryContainer,
                  child: Icon(icon, size: 36, color: isError ? scheme.onErrorContainer : scheme.onSecondaryContainer),
                ),
              ),
              const SizedBox(height: Insets.lg),
              Semantics(
                header: true,
                child: Text(title, textAlign: TextAlign.center, style: theme.textTheme.titleLarge),
              ),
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
                        icon: actionIcon == null ? null : Icon(actionIcon),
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

/// A flat placeholder block for skeletons. Static on purpose.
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
        color: Theme.of(context).colorScheme.surfaceContainer,
        borderRadius: BorderRadius.circular(radius),
      ),
    );
  }
}

/// Placeholder for videos without (or before) artwork: a flat panel.
class PosterPlaceholder extends StatelessWidget {
  const PosterPlaceholder({super.key, this.showIcon = true});

  final bool showIcon;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return ColoredBox(
      color: scheme.surfaceContainer,
      child: showIcon ? Center(child: Icon(Icons.smart_display_outlined, size: 28, color: scheme.outline)) : null,
    );
  }
}

/// 16:9 artwork with the running time in the corner and, once started, the
/// watch progress flush to the bottom edge.
class VideoThumbnail extends StatelessWidget {
  const VideoThumbnail({super.key, required this.video, required this.headers, this.showOverlays = true});

  final VideoItem video;
  final Map<String, String> headers;
  final bool showOverlays;

  @override
  Widget build(BuildContext context) {
    final progress = video.progressFraction;
    return Stack(
      fit: StackFit.expand,
      children: [
        if (video.bestThumbnail.isNotEmpty)
          CachedNetworkImage(
            imageUrl: video.bestThumbnail,
            // Only attach credentials to trusted platform hosts.
            httpHeaders: isTrustedPlaybackUrl(video.bestThumbnail) ? headers : null,
            fit: BoxFit.cover,
            fadeInDuration: Motion.fast,
            placeholder: (_, _) => const PosterPlaceholder(showIcon: false),
            errorWidget: (_, _, _) => const PosterPlaceholder(),
          )
        else
          const PosterPlaceholder(),
        if (showOverlays && video.duration.isNotEmpty)
          Positioned(
            right: Insets.xs + Insets.xxs,
            bottom: Insets.xs + Insets.xxs + (progress > 0 ? ArtProgressBar.thickness : 0),
            child: DurationBadge(text: video.duration),
          ),
        if (showOverlays && progress > 0)
          Positioned(left: 0, right: 0, bottom: 0, child: ArtProgressBar(value: progress)),
      ],
    );
  }
}

/// Running time in a small dark label, for use on artwork.
class DurationBadge extends StatelessWidget {
  const DurationBadge({super.key, required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    return MediaQuery.withClampedTextScaling(
      maxScaleFactor: 1.3,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
        decoration: const BoxDecoration(color: NoemtTheme.videoScrimStrong, borderRadius: Radii.xsAll),
        child: Text(
          text,
          style: const TextStyle(
            color: NoemtTheme.onVideo,
            fontSize: 12,
            fontWeight: FontWeight.w500,
            fontFeatures: [FontFeature.tabularFigures()],
          ),
        ),
      ),
    );
  }
}

/// Watch progress drawn flush to the bottom of artwork.
class ArtProgressBar extends StatelessWidget {
  const ArtProgressBar({super.key, required this.value, this.height = thickness});

  static const double thickness = 4;

  final double value;
  final double height;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: height,
      child: Stack(
        fit: StackFit.expand,
        children: [
          const ColoredBox(color: NoemtTheme.progressTrack),
          FractionallySizedBox(
            alignment: Alignment.centerLeft,
            widthFactor: value.clamp(0.0, 1.0),
            child: ColoredBox(color: Theme.of(context).colorScheme.primary),
          ),
        ],
      ),
    );
  }
}

/// Rounded 16:9 artwork with a shared-element tag for the watch page.
class ThumbFrame extends StatelessWidget {
  const ThumbFrame({super.key, required this.video, required this.headers, required this.heroTag, this.width});

  final VideoItem video;
  final Map<String, String> headers;
  final Object heroTag;
  final double? width;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: width,
      child: AspectRatio(
        aspectRatio: 16 / 9,
        child: ClipRRect(
          borderRadius: Radii.thumbAll,
          child: Hero(
            tag: heroTag,
            child: VideoThumbnail(video: video, headers: headers),
          ),
        ),
      ),
    );
  }
}

/// Overflow menu entry: (icon, label, action).
typedef VideoMenuItem = (IconData, String, VoidCallback);

class _VideoMenu extends StatelessWidget {
  const _VideoMenu({required this.items});

  final List<VideoMenuItem> items;

  @override
  Widget build(BuildContext context) {
    return PopupMenuButton<int>(
      tooltip: AppStrings.of(context).tr('more_actions'),
      icon: Icon(Icons.more_vert_rounded, size: 20, color: Theme.of(context).colorScheme.onSurfaceVariant),
      onSelected: (i) => items[i].$3(),
      itemBuilder: (_) => [
        for (var i = 0; i < items.length; i++)
          PopupMenuItem(
            value: i,
            child: Row(
              children: [
                Icon(items[i].$1, size: 20),
                const SizedBox(width: Insets.md),
                Flexible(child: Text(items[i].$2)),
              ],
            ),
          ),
      ],
    );
  }
}

/// A video in a channel strip: artwork, a two-line title and one detail line.
class StripTile extends StatelessWidget {
  const StripTile({
    super.key,
    required this.video,
    required this.headers,
    required this.heroTag,
    required this.onTap,
  });

  static const double titleLineHeight = 1.35;

  final VideoItem video;
  final Map<String, String> headers;
  final Object heroTag;
  final VoidCallback onTap;

  /// Height of a tile of the given width at the current text scale.
  static double heightFor(double width, TextScaler scaler) =>
      width * 9 / 16 +
      Insets.sm +
      scaler.scale(14) * titleLineHeight * 2 +
      Insets.xxs +
      scaler.scale(12) * 1.4 +
      Insets.xs;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Semantics(
      button: true,
      child: InkWell(
        onTap: onTap,
        borderRadius: Radii.thumbAll,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ThumbFrame(video: video, headers: headers, heroTag: heroTag),
            const SizedBox(height: Insets.sm),
            Text(
              video.title,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.titleSmall?.copyWith(height: titleLineHeight),
            ),
            if (video.published.isNotEmpty) ...[
              const SizedBox(height: Insets.xxs),
              Text(
                video.published,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// A list entry: artwork on the left; title, channel and one detail on the
/// right; for started videos the time left in the accent colour.
class VideoRow extends StatelessWidget {
  const VideoRow({
    super.key,
    required this.video,
    required this.headers,
    required this.heroTag,
    required this.onTap,
    this.menuItems = const [],
    this.large = false,
  });

  final VideoItem video;
  final Map<String, String> headers;
  final Object heroTag;
  final VoidCallback onTap;
  final List<VideoMenuItem> menuItems;

  /// Larger artwork and a timecode (the Continue page).
  final bool large;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final s = AppStrings.of(context);
    final left = remainingLabel(video, s);
    final timecode = large ? timecodeLabel(video, s) : null;
    final quiet = theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant);
    return LayoutBuilder(
      builder: (context, box) {
        final thumbWidth = math.min(large ? 200.0 : 160.0, box.maxWidth * (large ? 0.45 : 0.42));
        return Semantics(
          button: true,
          child: InkWell(
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: Insets.sm),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  ThumbFrame(video: video, headers: headers, heroTag: heroTag, width: thumbWidth),
                  const SizedBox(width: Insets.md),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          video.title,
                          maxLines: large ? 3 : 2,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.titleSmall,
                        ),
                        if (video.channel.isNotEmpty) ...[
                          const SizedBox(height: Insets.xxs),
                          Text(video.channel, maxLines: 1, overflow: TextOverflow.ellipsis, style: quiet),
                        ],
                        if (left != null) ...[
                          const SizedBox(height: Insets.xxs),
                          Text(
                            left,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: scheme.primary,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ] else if (video.published.isNotEmpty) ...[
                          const SizedBox(height: Insets.xxs),
                          Text(video.published, maxLines: 1, overflow: TextOverflow.ellipsis, style: quiet),
                        ],
                        if (timecode != null) Text(timecode, maxLines: 1, style: quiet),
                      ],
                    ),
                  ),
                  if (menuItems.isNotEmpty) _VideoMenu(items: menuItems),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

/// Static placeholder mirroring [VideoRow].
class VideoRowSkeleton extends StatelessWidget {
  const VideoRowSkeleton({super.key});

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, box) {
        final thumbWidth = math.min(160.0, box.maxWidth * 0.42);
        final rest = math.max(0.0, box.maxWidth - thumbWidth - Insets.md);
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: Insets.sm),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                width: thumbWidth,
                child: const AspectRatio(aspectRatio: 16 / 9, child: SkeletonBox(radius: Radii.thumb)),
              ),
              const SizedBox(width: Insets.md),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const SizedBox(height: Insets.xxs),
                  SkeletonBox(width: rest * 0.9, height: 12),
                  const SizedBox(height: Insets.sm),
                  SkeletonBox(width: rest * 0.6, height: 12),
                  const SizedBox(height: Insets.sm),
                  SkeletonBox(width: rest * 0.35, height: 10),
                ],
              ),
            ],
          ),
        );
      },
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

/// "Stopped at 8:20 of 20:34" for a started video with known timing, else null.
String? timecodeLabel(VideoItem v, AppStrings s) {
  if (v.durationSec <= 0 || v.positionSec <= 0) return null;
  return s.tr('stopped_at', {'pos': formatSeconds(v.positionSec), 'total': formatSeconds(v.durationSec)});
}

/// Plain section title with an optional text action on the right.
class SectionHeader extends StatelessWidget {
  const SectionHeader({super.key, required this.title, this.actionLabel, this.onAction});

  final String title;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 48),
      child: Row(
        children: [
          Expanded(
            child: Semantics(
              header: true,
              child: Text(title, style: theme.textTheme.titleLarge, maxLines: 1, overflow: TextOverflow.ellipsis),
            ),
          ),
          if (actionLabel != null && onAction != null)
            TextButton(onPressed: onAction, child: Text(actionLabel!)),
        ],
      ),
    );
  }
}
