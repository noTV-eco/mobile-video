import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:noemt_m3e/noemt_m3e.dart';

import '../api/video_api.dart';
import '../auth/sso_client.dart';
import '../l10n/app_strings.dart';
import '../models/video_models.dart';
import '../services/video_notifications.dart';
import '../theme.dart';
import 'common.dart';

/// Opens a video; gets the hero tag of the artwork that was tapped.
typedef OpenVideo = Future<void> Function(VideoItem video, String heroTag);

/// Widths at which the layout switches to the tablet arrangement.
const double kWideLayout = 720;

/// Horizontal page padding for a given width.
double pagePadding(double width) => width >= kWideLayout ? Insets.xl : Insets.lg;

/// Videos of one channel, in feed order.
class ChannelGroup {
  const ChannelGroup(this.channel, this.videos);

  final String channel;
  final List<VideoItem> videos;
}

/// Splits [items] into channels with at least [minVideos] videos (in order of
/// first appearance) and the remaining videos (in feed order).
({List<ChannelGroup> channels, List<VideoItem> rest}) groupByChannel(List<VideoItem> items, {int minVideos = 2}) {
  final byChannel = <String, List<VideoItem>>{};
  for (final v in items) {
    final key = v.channel.trim();
    if (key.isEmpty) continue;
    (byChannel[key] ??= []).add(v);
  }
  final channels = [
    for (final e in byChannel.entries)
      if (e.value.length >= minVideos) ChannelGroup(e.key, e.value),
  ];
  final grouped = {for (final c in channels) c.channel};
  final rest = [
    for (final v in items)
      if (!grouped.contains(v.channel.trim())) v,
  ];
  return (channels: channels, rest: rest);
}

/// The channel-led page body: one row per channel with a strip of its
/// videos, then the remaining videos as a list under [restTitle].
List<Widget> channelSlivers({
  required BuildContext context,
  required List<VideoItem> items,
  required Map<String, String> headers,
  required String heroScope,
  required OpenVideo onOpen,
  required String restTitle,
}) {
  final width = MediaQuery.sizeOf(context).width;
  final pad = pagePadding(width);
  final groups = groupByChannel(items);
  return [
    for (final (i, g) in groups.channels.indexed)
      SliverToBoxAdapter(
        child: ChannelRow(
          key: ValueKey('channel-${g.channel}'),
          group: g,
          headers: headers,
          heroScope: heroScope,
          onOpen: onOpen,
          showDivider: i > 0,
        ),
      ),
    if (groups.rest.isNotEmpty) ...[
      SliverPadding(
        padding: EdgeInsets.fromLTRB(pad, groups.channels.isEmpty ? Insets.xs : Insets.lg, pad, 0),
        sliver: SliverToBoxAdapter(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (groups.channels.isNotEmpty) const Divider(),
              if (groups.channels.isNotEmpty) const SizedBox(height: Insets.sm),
              SectionHeader(title: restTitle),
            ],
          ),
        ),
      ),
      SliverPadding(
        padding: EdgeInsets.symmetric(horizontal: pad),
        sliver: VideoRowList(items: groups.rest, headers: headers, heroScope: heroScope, onOpen: onOpen),
      ),
    ],
  ];
}

/// [VideoRow]s as a sliver: one column on phones, two side by side on tablets.
class VideoRowList extends StatelessWidget {
  const VideoRowList({
    super.key,
    required this.items,
    required this.headers,
    required this.heroScope,
    required this.onOpen,
    this.large = false,
    this.menuFor,
  });

  final List<VideoItem> items;
  final Map<String, String> headers;
  final String heroScope;
  final OpenVideo onOpen;
  final bool large;
  final List<VideoMenuItem> Function(VideoItem video)? menuFor;

  @override
  Widget build(BuildContext context) {
    final columns = MediaQuery.sizeOf(context).width >= kWideLayout ? 2 : 1;
    final rows = (items.length / columns).ceil();
    Widget row(VideoItem v) {
      final tag = 'thumb-$heroScope-${v.id}';
      return VideoRow(
        key: ValueKey(v.id),
        video: v,
        headers: headers,
        heroTag: tag,
        large: large,
        onTap: () => onOpen(v, tag),
        menuItems: menuFor?.call(v) ?? const [],
      );
    }

    return SliverList.builder(
      itemCount: rows,
      itemBuilder: (context, r) {
        if (columns == 1) return row(items[r]);
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (var c = 0; c < columns; c++) ...[
              if (c > 0) const SizedBox(width: Insets.xl),
              Expanded(child: r * columns + c < items.length ? row(items[r * columns + c]) : const SizedBox()),
            ],
          ],
        );
      },
    );
  }
}

/// One channel: its name, then a horizontal strip of its latest videos.
/// On tablets the name sits in a column to the left of the strip.
class ChannelRow extends StatelessWidget {
  const ChannelRow({
    super.key,
    required this.group,
    required this.headers,
    required this.heroScope,
    required this.onOpen,
    this.showDivider = true,
  });

  final ChannelGroup group;
  final Map<String, String> headers;
  final String heroScope;
  final OpenVideo onOpen;
  final bool showDivider;

  static const double nameColumn = 180;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final s = AppStrings.of(context);
    final width = MediaQuery.sizeOf(context).width;
    final wide = width >= kWideLayout;
    final pad = pagePadding(width);
    final tileWidth = wide ? 248.0 : (width * 0.62).clamp(200.0, 260.0);
    final stripHeight = StripTile.heightFor(tileWidth, MediaQuery.textScalerOf(context));

    final name = Semantics(
      header: true,
      child: Text(
        group.channel,
        maxLines: wide ? 3 : 1,
        overflow: TextOverflow.ellipsis,
        style: theme.textTheme.titleLarge,
      ),
    );
    final count = Text(
      s.tr('video_count', {'count': '${group.videos.length}'}),
      style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
    );
    final strip = SizedBox(
      height: stripHeight,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: EdgeInsets.only(left: wide ? 0 : pad, right: pad),
        itemCount: group.videos.length,
        separatorBuilder: (_, _) => const SizedBox(width: Insets.md),
        itemBuilder: (context, i) {
          final v = group.videos[i];
          final tag = 'thumb-$heroScope-${v.id}';
          return SizedBox(
            width: tileWidth,
            child: StripTile(video: v, headers: headers, heroTag: tag, onTap: () => onOpen(v, tag)),
          );
        },
      ),
    );

    return Padding(
      padding: const EdgeInsets.only(top: Insets.sm),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (showDivider) Padding(padding: EdgeInsets.symmetric(horizontal: pad), child: const Divider()),
          const SizedBox(height: Insets.md),
          if (wide)
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: EdgeInsets.only(left: pad, right: Insets.lg),
                  child: SizedBox(
                    width: nameColumn,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [name, const SizedBox(height: Insets.xs), count],
                    ),
                  ),
                ),
                Expanded(child: strip),
              ],
            )
          else ...[
            Padding(
              padding: EdgeInsets.fromLTRB(pad, 0, pad, Insets.md),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.baseline,
                textBaseline: TextBaseline.alphabetic,
                children: [
                  Flexible(child: name),
                  const SizedBox(width: Insets.sm),
                  count,
                ],
              ),
            ),
            strip,
          ],
          const SizedBox(height: Insets.md),
        ],
      ),
    );
  }
}

/// Static placeholder for a channel row.
class ChannelRowSkeleton extends StatelessWidget {
  const ChannelRowSkeleton({super.key});

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    final pad = pagePadding(width);
    final tileWidth = width >= kWideLayout ? 248.0 : (width * 0.62).clamp(200.0, 260.0);
    final visible = math.max(1, ((width - pad) / (tileWidth + Insets.md)).ceil());
    return Padding(
      padding: EdgeInsets.fromLTRB(pad, Insets.lg, 0, Insets.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SkeletonBox(width: 140, height: 18),
          const SizedBox(height: Insets.md),
          SizedBox(
            height: tileWidth * 9 / 16 + 44,
            child: OverflowBox(
              alignment: Alignment.topLeft,
              maxWidth: double.infinity,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (var i = 0; i < visible; i++)
                    Padding(
                      padding: const EdgeInsets.only(right: Insets.md),
                      child: SizedBox(
                        width: tileWidth,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const AspectRatio(aspectRatio: 16 / 9, child: SkeletonBox(radius: Radii.thumb)),
                            const SizedBox(height: Insets.sm + 2),
                            SkeletonBox(width: tileWidth * 0.9, height: 12),
                            const SizedBox(height: Insets.sm),
                            SkeletonBox(width: tileWidth * 0.5, height: 12),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// "Continue watching" at the top of Home: up to three started videos with
/// the time left. Loads on its own and hides itself when there is nothing to
/// continue or the list cannot be loaded.
class ContinueSection extends StatefulWidget {
  const ContinueSection({super.key, required this.api, required this.onOpen, required this.onSeeAll});

  final VideoApi api;
  final OpenVideo onOpen;
  final VoidCallback onSeeAll;

  @override
  State<ContinueSection> createState() => ContinueSectionState();
}

class ContinueSectionState extends State<ContinueSection> {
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
      // Optional section: stay as is; the Continue tab shows proper errors.
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = AppStrings.of(context);
    final width = MediaQuery.sizeOf(context).width;
    final pad = pagePadding(width);
    final max = width >= kWideLayout ? 4 : 3;
    final shown = _items.take(max).toList();
    return AnimatedSize(
      duration: Motion.medium,
      curve: Motion.standard,
      alignment: Alignment.topCenter,
      child: shown.isEmpty
          ? const SizedBox(width: double.infinity)
          : Padding(
              padding: EdgeInsets.fromLTRB(pad, Insets.xs, pad, Insets.md),
              child: CustomScrollView(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                slivers: [
                  SliverToBoxAdapter(
                    child: SectionHeader(
                      title: s.tr('section_continue'),
                      actionLabel: _items.length > max ? s.tr('see_all') : null,
                      onAction: widget.onSeeAll,
                    ),
                  ),
                  VideoRowList(
                    items: shown,
                    headers: widget.api.authHeaders,
                    heroScope: 'continue-home',
                    onOpen: widget.onOpen,
                  ),
                ],
              ),
            ),
    );
  }
}

/// Round account button with the account initial. Opens the account sheet.
class AccountButton extends StatelessWidget {
  const AccountButton({super.key, required this.session, required this.onPressed});

  final SessionInfo session;
  final VoidCallback onPressed;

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
      icon: AccountAvatar(initial: initialOf(session)),
    );
  }
}

class AccountAvatar extends StatelessWidget {
  const AccountAvatar({super.key, required this.initial, this.size = 32});

  final String initial;
  final double size;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return SizedBox.square(
      dimension: size,
      child: DecoratedBox(
        decoration: BoxDecoration(shape: BoxShape.circle, color: scheme.surfaceContainerHighest),
        child: Center(
          child: MediaQuery.withNoTextScaling(
            child: Text(
              initial,
              style: TextStyle(color: scheme.onSurface, fontWeight: FontWeight.w600, fontSize: size * 0.44, height: 1),
            ),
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
      padding: const EdgeInsets.only(bottom: Insets.lg),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(Insets.lg, 0, Insets.lg, Insets.lg),
            child: Row(
              children: [
                AccountAvatar(initial: AccountButton.initialOf(session), size: 48),
                const SizedBox(width: Insets.lg),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(name, style: theme.textTheme.titleMedium, maxLines: 1, overflow: TextOverflow.ellipsis),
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
          ),
          const Divider(),
          const AppearanceTile(),
          ListTile(
            leading: const Icon(Icons.notifications_none_rounded),
            title: Text(s.tr('test_notification')),
            onTap: () {
              HapticFeedback.selectionClick();
              VideoNotifications.instance.notifyEvent(s.tr('app_title'), s.tr('notifications_enabled'));
            },
          ),
          ListTile(
            leading: Icon(Icons.logout_rounded, color: scheme.error),
            title: Text(s.tr('sign_out'), style: TextStyle(color: scheme.error)),
            onTap: () => _confirmSignOut(context),
          ),
        ],
      ),
    );
  }
}
