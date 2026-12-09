import 'dart:async';
import 'dart:ui' show ImageFilter;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../api/video_api.dart';
import '../auth/sso_client.dart';
import '../l10n/app_strings.dart';
import '../models/video_models.dart';
import '../services/video_notifications.dart';
import '../theme.dart';
import 'common.dart';

/// One destination of the [CinemaNavBar].
typedef CinemaNavItem = ({IconData icon, IconData selectedIcon, String label});

/// Floating, translucent bottom bar for phones. The selected destination
/// gets a gold pill; labels stay short and never wrap.
class CinemaNavBar extends StatelessWidget {
  const CinemaNavBar({super.key, required this.items, required this.selectedIndex, required this.onSelected});

  final List<CinemaNavItem> items;
  final int selectedIndex;
  final ValueChanged<int> onSelected;

  static const double height = 66;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    return MediaQuery.withClampedTextScaling(
      maxScaleFactor: 1.2,
      child: SafeArea(
        top: false,
        minimum: const EdgeInsets.only(bottom: Insets.sm),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(Insets.lg, 0, Insets.lg, Insets.xs),
          child: Center(
            heightFactor: 1,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 520),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(height / 2),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: isDark ? 0.35 : 0.08),
                      blurRadius: 18,
                      offset: const Offset(0, 4),
                    ),
                  ],
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(height / 2),
                  child: BackdropFilter(
                    filter: ImageFilter.blur(sigmaX: 22, sigmaY: 22),
                    child: Container(
                      height: height,
                      padding: const EdgeInsets.symmetric(horizontal: Insets.xs),
                      decoration: BoxDecoration(
                        color: (isDark ? Cinema.ink2 : Cinema.paper1).withValues(alpha: isDark ? 0.82 : 0.88),
                        borderRadius: BorderRadius.circular(height / 2),
                        border: Border.all(color: scheme.onSurface.withValues(alpha: isDark ? 0.08 : 0.06)),
                      ),
                      child: Row(
                        children: [
                          for (var i = 0; i < items.length; i++)
                            Expanded(
                              child: _NavButton(
                                item: items[i],
                                selected: i == selectedIndex,
                                onTap: () => onSelected(i),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _NavButton extends StatelessWidget {
  const _NavButton({required this.item, required this.selected, required this.onTap});

  final CinemaNavItem item;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final fg = selected ? scheme.primary : scheme.onSurfaceVariant;
    return Semantics(
      selected: selected,
      button: true,
      label: item.label,
      excludeSemantics: true,
      child: Tooltip(
        message: item.label,
        excludeFromSemantics: true,
        child: InkResponse(
          onTap: onTap,
          radius: 36,
          highlightShape: BoxShape.circle,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              AnimatedContainer(
                duration: Motion.medium,
                curve: Motion.emphasized,
                width: selected ? 52 : 36,
                height: 30,
                decoration: BoxDecoration(
                  color: selected ? scheme.primary.withValues(alpha: 0.16) : Colors.transparent,
                  borderRadius: Radii.pillAll,
                ),
                child: AnimatedSwitcher(
                  duration: Motion.fast,
                  child: Icon(selected ? item.selectedIcon : item.icon, key: ValueKey(selected), size: 23, color: fg),
                ),
              ),
              const SizedBox(height: 3),
              AnimatedDefaultTextStyle(
                duration: Motion.fast,
                style: (theme.textTheme.labelSmall ?? const TextStyle()).copyWith(
                  fontSize: 11,
                  height: 1.1,
                  fontWeight: selected ? FontWeight.w800 : FontWeight.w500,
                  color: selected ? scheme.onSurface : scheme.onSurfaceVariant,
                  letterSpacing: 0.2,
                ),
                child: Text(item.label, maxLines: 1, overflow: TextOverflow.ellipsis),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Round avatar with the account initial and a gold ring. Opens the account sheet.
class AccountButton extends StatelessWidget {
  const AccountButton({super.key, required this.session, required this.onPressed, this.size = 34});

  final SessionInfo session;
  final VoidCallback onPressed;
  final double size;

  static String initialOf(SessionInfo session) {
    final name = (session.displayName?.trim().isNotEmpty ?? false)
        ? session.displayName!.trim()
        : (session.email ?? '');
    return name.isNotEmpty ? name.characters.first.toUpperCase() : '?';
  }

  @override
  Widget build(BuildContext context) {
    final s = AppStrings.of(context);
    return IconButton(
      tooltip: s.tr('nav_account'),
      onPressed: onPressed,
      icon: AccountAvatar(initial: initialOf(session), size: size),
    );
  }
}

class AccountAvatar extends StatelessWidget {
  const AccountAvatar({super.key, required this.initial, this.size = 34});

  final String initial;
  final double size;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      padding: EdgeInsets.all(size * 0.06),
      decoration: const BoxDecoration(
        shape: BoxShape.circle,
        gradient: SweepGradient(colors: [Cinema.goldBright, Cinema.gold, Color(0xFFC77F0A), Cinema.goldBright]),
      ),
      child: DecoratedBox(
        decoration: const BoxDecoration(shape: BoxShape.circle, color: Cinema.ink3),
        child: Center(
          child: MediaQuery.withNoTextScaling(
            child: Text(
              initial,
              style: TextStyle(color: Cinema.goldBright, fontWeight: FontWeight.w800, fontSize: size * 0.42, height: 1),
            ),
          ),
        ),
      ),
    );
  }
}

/// Pinned header with a large condensed title that settles into the toolbar.
class CinemaSliverHeader extends StatelessWidget {
  const CinemaSliverHeader({super.key, required this.title, this.eyebrow, this.actions = const []});

  final String title;
  final String? eyebrow;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scaler = MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.3);
    final expanded = 64 + scaler.scale(eyebrow == null ? 44 : 60);
    return SliverAppBar(
      pinned: true,
      expandedHeight: expanded,
      toolbarHeight: 64,
      titleSpacing: Insets.lg,
      actions: [
        ...actions,
        const SizedBox(width: Insets.sm),
      ],
      flexibleSpace: LayoutBuilder(
        builder: (context, box) {
          final top = MediaQuery.paddingOf(context).top;
          final t = ((box.maxHeight - 64 - top) / (expanded - 64)).clamp(0.0, 1.0);
          return Stack(
            fit: StackFit.expand,
            children: [
              Positioned(
                left: Insets.lg,
                right: Insets.lg + 56.0 * actions.length * (1 - t),
                bottom: Insets.md + 2,
                child: MediaQuery(
                  data: MediaQuery.of(context).copyWith(textScaler: scaler),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (eyebrow != null)
                        ClipRect(
                          child: Align(
                            alignment: Alignment.bottomLeft,
                            heightFactor: t,
                            child: Opacity(
                              opacity: t,
                              child: Padding(
                                padding: const EdgeInsets.only(bottom: Insets.xs),
                                child: Text(eyebrow!.toUpperCase(), style: Cinema.eyebrow(context)),
                              ),
                            ),
                          ),
                        ),
                      Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.headlineLarge?.copyWith(fontSize: 22 + 10 * t),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

/// Height of the featured banner for a given width.
double heroHeightFor(BuildContext context, double width) {
  final top = MediaQuery.paddingOf(context).top;
  final scaler = MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.4);
  if (width >= 600) return (top + 420 + scaler.scale(20)).clamp(0.0, 560.0);
  return top + width * 9 / 16 + 120 + scaler.scale(96);
}

/// Home's collapsing header: the featured video fills it edge to edge, and
/// it settles into a solid toolbar with the wordmark and the account button.
class HomeHeroAppBar extends StatelessWidget {
  const HomeHeroAppBar({
    super.key,
    required this.featured,
    required this.headers,
    required this.heroTag,
    required this.onPlay,
    required this.account,
  });

  final VideoItem? featured;
  final Map<String, String> headers;
  final Object heroTag;
  final VoidCallback onPlay;
  final Widget account;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final width = MediaQuery.sizeOf(context).width;
    final v = featured;
    return SliverLayoutBuilder(
      builder: (context, constraints) {
        final heroHeight = v == null ? 0.0 : heroHeightFor(context, constraints.crossAxisExtent);
        final top = MediaQuery.paddingOf(context).top;
        final collapsed = v == null || constraints.scrollOffset > heroHeight - kToolbarHeight - top - 24;
        // While the dark banner is visible the status bar must stay light.
        final overlay = NoemtTheme.overlayStyleFor(collapsed ? theme.brightness : Brightness.dark);
        final fg = collapsed ? theme.colorScheme.onSurface : NoemtTheme.onVideo;
        return SliverAppBar(
          pinned: true,
          expandedHeight: v == null ? null : heroHeight,
          toolbarHeight: 64,
          titleSpacing: width >= 600 ? Insets.xl : Insets.lg,
          systemOverlayStyle: overlay,
          backgroundColor: theme.colorScheme.surface,
          foregroundColor: fg,
          title: AnimatedSwitcher(
            duration: Motion.fast,
            child: BrandWordmark(key: ValueKey(collapsed), color: fg),
          ),
          actions: [
            account,
            const SizedBox(width: Insets.sm),
          ],
          flexibleSpace: v == null
              ? null
              : FlexibleSpaceBar(
                  collapseMode: CollapseMode.parallax,
                  background: FeaturedHero(video: v, headers: headers, heroTag: heroTag, onPlay: onPlay),
                ),
        );
      },
    );
  }
}

/// The featured banner. Always a dark "screen", in light mode too; it fades
/// into the page at the bottom edge.
class FeaturedHero extends StatelessWidget {
  const FeaturedHero({
    super.key,
    required this.video,
    required this.headers,
    required this.heroTag,
    required this.onPlay,
  });

  final VideoItem video;
  final Map<String, String> headers;
  final Object heroTag;
  final VoidCallback onPlay;

  @override
  Widget build(BuildContext context) {
    final s = AppStrings.of(context);
    final page = Theme.of(context);
    final dark = NoemtTheme.dark();
    final v = video;
    final meta = [v.channel, v.views, v.published].where((x) => x.isNotEmpty).join(' · ');
    return LayoutBuilder(
      builder: (context, box) {
        final wide = box.maxWidth >= 600;
        final pad = wide ? Insets.xl : Insets.lg;
        // On phones the artwork keeps its 16:9 frame at the top; on tablets it fills.
        final top = MediaQuery.paddingOf(context).top;
        final artHeight = wide ? box.maxHeight : top + box.maxWidth * 9 / 16 + 72;
        final pageBg = page.colorScheme.surface;
        // On a light page the banner is a dark "screen" with rounded lower
        // corners; on a dark page it simply dissolves into the black.
        final lightPage = page.brightness == Brightness.light;
        return Theme(
          data: dark,
          child: ClipRRect(
            borderRadius: lightPage
                ? const BorderRadius.vertical(bottom: Radius.circular(Radii.xl))
                : BorderRadius.zero,
            child: ColoredBox(
              color: Cinema.black,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  Positioned(
                    left: 0,
                    right: 0,
                    top: 0,
                    height: artHeight,
                    child: Hero(
                      tag: heroTag,
                      child: VideoThumbnail(video: v, headers: headers, showOverlays: false),
                    ),
                  ),
                  // Status-bar scrim, then a long fade into black.
                  Positioned(
                    left: 0,
                    right: 0,
                    top: 0,
                    height: artHeight + 1,
                    child: const DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [Color(0x99000000), Color(0x00000000), Color(0x00000000), Cinema.black],
                          stops: [0, 0.28, 0.5, 1],
                        ),
                      ),
                    ),
                  ),
                  if (wide)
                    const Positioned.fill(
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.centerLeft,
                            end: Alignment.centerRight,
                            colors: [Color(0xE6000000), Color(0x00000000)],
                            stops: [0.05, 0.7],
                          ),
                        ),
                      ),
                    ),
                  if (!lightPage)
                    Positioned(
                      left: 0,
                      right: 0,
                      bottom: 0,
                      height: 28,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [pageBg.withValues(alpha: 0), pageBg],
                          ),
                        ),
                      ),
                    ),
                  Positioned(
                    left: pad,
                    right: pad,
                    bottom: Insets.xl + Insets.xs,
                    child: Align(
                      alignment: Alignment.bottomLeft,
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 560),
                        child: MediaQuery.withClampedTextScaling(
                          maxScaleFactor: 1.4,
                          child: _HeroText(video: v, meta: meta, onPlay: onPlay, s: s, wide: wide),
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

class _HeroText extends StatelessWidget {
  const _HeroText({required this.video, required this.meta, required this.onPlay, required this.s, required this.wide});

  final VideoItem video;
  final String meta;
  final VoidCallback onPlay;
  final AppStrings s;
  final bool wide;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final resume = video.progressFraction > 0;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const Icon(Icons.auto_awesome_rounded, size: 14, color: Cinema.gold),
            const SizedBox(width: Insets.xs + Insets.xxs),
            Text(s.tr('featured').toUpperCase(), style: Cinema.eyebrow(context, color: Cinema.gold)),
          ],
        ),
        const SizedBox(height: Insets.sm),
        Text(
          video.title,
          maxLines: wide ? 3 : 2,
          overflow: TextOverflow.ellipsis,
          style: (wide ? theme.textTheme.displaySmall : theme.textTheme.headlineMedium)?.copyWith(
            color: NoemtTheme.onVideo,
            shadows: const [Shadow(color: Color(0x80000000), blurRadius: 12)],
          ),
        ),
        if (meta.isNotEmpty) ...[
          const SizedBox(height: Insets.sm),
          Text(
            meta,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.bodyMedium?.copyWith(color: NoemtTheme.onVideoMuted),
          ),
        ],
        const SizedBox(height: Insets.lg),
        Wrap(
          spacing: Insets.md,
          runSpacing: Insets.sm,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            FilledButton.icon(
              onPressed: onPlay,
              icon: const Icon(Icons.play_arrow_rounded, size: 26),
              label: Text(resume ? s.tr('resume') : s.tr('play')),
              style: FilledButton.styleFrom(
                backgroundColor: Cinema.gold,
                foregroundColor: Cinema.onGold,
                padding: const EdgeInsets.fromLTRB(Insets.lg, 0, Insets.xl, 0),
              ),
            ),
            if (video.duration.isNotEmpty)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: Insets.md, vertical: Insets.xs + Insets.xxs),
                decoration: BoxDecoration(
                  borderRadius: Radii.pillAll,
                  border: Border.all(color: NoemtTheme.onVideo.withValues(alpha: 0.3)),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.schedule_rounded, size: 15, color: NoemtTheme.onVideoMuted),
                    const SizedBox(width: Insets.xs + Insets.xxs),
                    Text(
                      video.duration,
                      style: const TextStyle(
                        color: NoemtTheme.onVideo,
                        fontWeight: FontWeight.w600,
                        fontFeatures: [FontFeature.tabularFigures()],
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ],
    );
  }
}

/// Skeleton of the featured banner.
class HeroSkeleton extends StatelessWidget {
  const HeroSkeleton({super.key});

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, box) {
        final wide = box.maxWidth >= 600;
        final pad = wide ? Insets.xl : Insets.lg;
        return Padding(
          padding: EdgeInsets.fromLTRB(pad, Insets.xs, pad, Insets.xl),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              AspectRatio(
                aspectRatio: wide ? 21 / 9 : 16 / 10,
                child: const SkeletonBox(radius: Radii.lg),
              ),
              const SizedBox(height: Insets.lg),
              const SkeletonBox(width: 80, height: 10),
              const SizedBox(height: Insets.md),
              SkeletonBox(width: box.maxWidth * 0.7, height: 22, radius: Radii.sm),
              const SizedBox(height: Insets.lg),
              const SkeletonBox(width: 128, height: 48, radius: 24),
            ],
          ),
        );
      },
    );
  }
}

/// "Continue watching" rail for Home. Loads on its own and hides itself when
/// there is nothing to continue or the list cannot be loaded.
class ContinueRail extends StatefulWidget {
  const ContinueRail({super.key, required this.api, required this.onOpen, required this.onSeeAll});

  final VideoApi api;
  final Future<void> Function(VideoItem video, String heroTag) onOpen;
  final VoidCallback onSeeAll;

  @override
  State<ContinueRail> createState() => ContinueRailState();
}

class ContinueRailState extends State<ContinueRail> {
  List<VideoItem> _items = const [];
  int _generation = 0;

  @override
  void initState() {
    super.initState();
    unawaited(reload());
  }

  Future<void> reload() async {
    final gen = ++_generation;
    try {
      final items = await widget.api.continueWatching();
      if (!mounted || gen != _generation) return;
      final seen = <String>{};
      setState(
        () => _items = [
          for (final v in items)
            if (seen.add(v.id)) v,
        ],
      );
    } catch (_) {
      // Optional shelf: stay as is; the Continue tab shows proper errors.
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = AppStrings.of(context);
    final width = MediaQuery.sizeOf(context).width;
    final wide = width >= 600;
    final pad = wide ? Insets.xl : Insets.lg;
    final cardWidth = wide ? 300.0 : (width * 0.68).clamp(220.0, 300.0);
    final scaler = MediaQuery.textScalerOf(context);
    final railHeight = cardWidth * 9 / 16 + Insets.sm + 2 + scaler.scale(14) * 1.3 + scaler.scale(12) * 1.35 + 4 + 4;
    return AnimatedSize(
      duration: Motion.medium,
      curve: Motion.standard,
      alignment: Alignment.topCenter,
      child: _items.isEmpty
          ? const SizedBox(width: double.infinity)
          : Padding(
              padding: const EdgeInsets.only(bottom: Insets.xl),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: EdgeInsets.fromLTRB(pad, 0, pad - Insets.sm, Insets.sm),
                    child: SectionHeader(
                      title: s.tr('section_continue'),
                      actionLabel: s.tr('see_all'),
                      onAction: widget.onSeeAll,
                    ),
                  ),
                  SizedBox(
                    height: railHeight,
                    child: ListView.separated(
                      scrollDirection: Axis.horizontal,
                      padding: EdgeInsets.symmetric(horizontal: pad),
                      itemCount: _items.length,
                      separatorBuilder: (_, _) => const SizedBox(width: Insets.md),
                      itemBuilder: (context, i) {
                        final v = _items[i];
                        final tag = 'thumb-rail-${v.id}';
                        return EntranceFade(
                          index: i,
                          child: SizedBox(
                            width: cardWidth,
                            child: ContinueCard(
                              video: v,
                              headers: widget.api.authHeaders,
                              heroTag: tag,
                              onTap: () => widget.onOpen(v, tag),
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                ],
              ),
            ),
    );
  }
}

/// Landscape card for the continue rail: artwork with a gold progress line
/// and a play badge, then title and time left.
class ContinueCard extends StatefulWidget {
  const ContinueCard({
    super.key,
    required this.video,
    required this.headers,
    required this.heroTag,
    required this.onTap,
  });

  final VideoItem video;
  final Map<String, String> headers;
  final Object heroTag;
  final VoidCallback onTap;

  @override
  State<ContinueCard> createState() => _ContinueCardState();
}

class _ContinueCardState extends State<ContinueCard> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final s = AppStrings.of(context);
    final v = widget.video;
    final left = remainingLabel(v, s);
    return AnimatedScale(
      scale: _pressed ? 0.97 : 1,
      duration: Motion.fast,
      curve: Motion.standard,
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          onTap: widget.onTap,
          onHighlightChanged: (h) => setState(() => _pressed = h),
          borderRadius: Radii.posterAll,
          highlightColor: Colors.transparent,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              AspectRatio(
                aspectRatio: 16 / 9,
                child: ClipRRect(
                  borderRadius: Radii.posterAll,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      Hero(
                        tag: widget.heroTag,
                        child: VideoThumbnail(video: v, headers: widget.headers, showOverlays: false),
                      ),
                      const DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [Color(0x00000000), Color(0xB3000000)],
                            stops: [0.45, 1],
                          ),
                        ),
                      ),
                      Positioned(
                        left: Insets.sm + Insets.xxs,
                        bottom: Insets.md,
                        child: Container(
                          width: 34,
                          height: 34,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: Cinema.gold,
                            boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.35), blurRadius: 10)],
                          ),
                          child: const Icon(Icons.play_arrow_rounded, color: Cinema.onGold, size: 24),
                        ),
                      ),
                      if (v.duration.isNotEmpty)
                        Positioned(
                          right: Insets.sm - 2,
                          bottom: Insets.md,
                          child: DurationBadge(text: v.duration),
                        ),
                      Positioned(
                        left: 0,
                        right: 0,
                        bottom: 0,
                        child: ArtProgressBar(value: v.progressFraction, height: 4),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: Insets.sm + 2),
              Text(
                v.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.titleSmall?.copyWith(fontSize: 14, height: 1.3),
              ),
              Text(
                left ?? v.channel,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodySmall?.copyWith(
                  fontSize: 12,
                  height: 1.35,
                  color: left != null ? scheme.primary : scheme.onSurfaceVariant,
                  fontWeight: left != null ? FontWeight.w600 : null,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Account details and actions, shown as a bottom sheet.
class AccountSheet extends StatelessWidget {
  const AccountSheet({super.key, required this.session, required this.onSignOut});

  final SessionInfo session;
  final Future<void> Function() onSignOut;

  static Future<void> show(
    BuildContext context, {
    required SessionInfo session,
    required Future<void> Function() onSignOut,
  }) {
    HapticFeedback.selectionClick();
    return showModalBottomSheet<void>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      constraints: const BoxConstraints(maxWidth: 560),
      builder: (_) => AccountSheet(session: session, onSignOut: onSignOut),
    );
  }

  Future<void> _confirmSignOut(BuildContext context) async {
    final s = AppStrings.of(context);
    HapticFeedback.mediumImpact();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        icon: const Icon(Icons.logout_rounded),
        title: Text(s.tr('sign_out_confirm_title')),
        content: Text(s.tr('sign_out_confirm_body')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(s.tr('cancel'))),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(s.tr('sign_out'))),
        ],
      ),
    );
    if (ok == true) await onSignOut();
  }

  @override
  Widget build(BuildContext context) {
    final s = AppStrings.of(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final name = (session.displayName?.trim().isNotEmpty ?? false)
        ? session.displayName!.trim()
        : (session.email ?? s.tr('account_signed_in'));
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(Insets.lg, 0, Insets.lg, Insets.xl),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              AccountAvatar(initial: AccountButton.initialOf(session), size: 60),
              const SizedBox(width: Insets.lg),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(s.tr('signed_in_as').toUpperCase(), style: Cinema.eyebrow(context)),
                    const SizedBox(height: Insets.xs),
                    Text(name, style: theme.textTheme.headlineSmall, maxLines: 1, overflow: TextOverflow.ellipsis),
                    if (session.email != null && session.email != name)
                      Text(
                        session.email!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
                      ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: Insets.xl),
          Material(
            color: scheme.surfaceContainer,
            shape: const RoundedRectangleBorder(borderRadius: Radii.lgAll),
            clipBehavior: Clip.antiAlias,
            child: Column(
              children: [
                ListTile(
                  leading: const Icon(Icons.notifications_active_outlined),
                  title: Text(s.tr('test_notification')),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: () {
                    HapticFeedback.selectionClick();
                    VideoNotifications.instance.notifyEvent(s.tr('app_title'), s.tr('notifications_enabled'));
                  },
                ),
                Divider(indent: Insets.lg, endIndent: Insets.lg, color: scheme.outlineVariant),
                ListTile(
                  leading: Icon(Icons.logout_rounded, color: scheme.error),
                  title: Text(
                    s.tr('sign_out'),
                    style: TextStyle(color: scheme.error, fontWeight: FontWeight.w600),
                  ),
                  onTap: () => _confirmSignOut(context),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
