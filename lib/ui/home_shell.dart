import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../api/video_api.dart';
import '../auth/sso_client.dart';
import '../l10n/app_strings.dart';
import '../models/video_models.dart';
import '../services/video_notifications.dart';
import '../theme.dart';
import 'common.dart';
import 'player_screen.dart';

class VideoHomeShell extends StatefulWidget {
  const VideoHomeShell({
    super.key,
    required this.api,
    required this.sso,
    required this.session,
    required this.onSignedOut,
  });

  final VideoApi api;
  final SsoClient sso;
  final SessionInfo session;
  final VoidCallback onSignedOut;

  @override
  State<VideoHomeShell> createState() => _VideoHomeShellState();
}

class _VideoHomeShellState extends State<VideoHomeShell> {
  static const _tabCount = 5;
  static const _homeTab = 0;
  static const _subsTab = 1;
  static const _searchTab = 2;
  static const _continueTab = 3;

  int _tab = 0;
  final Set<int> _visited = {0};
  final _feedKey = GlobalKey<VideoFeedViewState>();
  final _subsKey = GlobalKey<VideoFeedViewState>();
  final _continueKey = GlobalKey<VideoFeedViewState>();
  final _searchResultsKey = GlobalKey<VideoFeedViewState>();
  final _searchCtrl = TextEditingController();
  final _searchFocus = FocusNode();
  String _query = '';
  bool _signingOut = false;

  @override
  void dispose() {
    _searchCtrl.dispose();
    _searchFocus.dispose();
    super.dispose();
  }

  Future<void> _handleUnauthorized() async {
    if (_signingOut) return;
    _signingOut = true;
    if (mounted) showAppSnack(context, AppStrings.of(context).tr('session_expired'));
    await widget.sso.logout();
    widget.onSignedOut();
  }

  void _selectTab(int i) {
    HapticFeedback.selectionClick();
    if (i == _tab) {
      // Re-selecting a tab scrolls to top and refreshes it.
      final key = switch (i) {
        _homeTab => _feedKey,
        _subsTab => _subsKey,
        _continueTab => _continueKey,
        _ => null,
      };
      key?.currentState?.scrollToTopAndRefresh();
      if (i == _searchTab) _searchFocus.requestFocus();
      return;
    }
    setState(() {
      _tab = i;
      _visited.add(i);
    });
    // Continue Watching changes as you watch: refresh silently when shown.
    if (i == _continueTab) _continueKey.currentState?.refresh(silent: true);
  }

  Future<void> _openVideo(VideoItem v, String heroTag) async {
    HapticFeedback.lightImpact();
    FocusScope.of(context).unfocus();
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => PlayerScreen(
          api: widget.api,
          video: v,
          heroTag: heroTag,
          onUnauthorized: () => unawaited(_handleUnauthorized()),
        ),
      ),
    );
    if (!mounted) return;
    _continueKey.currentState?.refresh(silent: true);
  }

  void _runSearch() {
    final q = _searchCtrl.text.trim();
    FocusScope.of(context).unfocus();
    if (q.isEmpty) return;
    if (q == _query) {
      _searchResultsKey.currentState?.refresh();
    } else {
      setState(() => _query = q);
    }
  }

  Widget _searchTabBody(AppStrings s) {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(Insets.lg, Insets.sm, Insets.lg, Insets.sm),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 720),
              child: ValueListenableBuilder<TextEditingValue>(
                valueListenable: _searchCtrl,
                builder: (_, value, _) => TextField(
                  controller: _searchCtrl,
                  focusNode: _searchFocus,
                  textInputAction: TextInputAction.search,
                  decoration: InputDecoration(
                    hintText: s.tr('search_hint'),
                    prefixIcon: const Icon(Icons.search_rounded),
                    suffixIcon: value.text.isEmpty
                        ? null
                        : IconButton(
                            tooltip: s.tr('clear_search'),
                            icon: const Icon(Icons.close_rounded),
                            onPressed: () {
                              _searchCtrl.clear();
                              _searchFocus.requestFocus();
                            },
                          ),
                  ),
                  onSubmitted: (_) => _runSearch(),
                ),
              ),
            ),
          ),
        ),
        Expanded(
          child: AnimatedSwitcher(
            duration: Motion.medium,
            child: _query.isEmpty
                ? StateMessage(
                    key: const ValueKey('prompt'),
                    icon: Icons.manage_search_rounded,
                    title: s.tr('search_prompt_title'),
                    message: s.tr('search_prompt'),
                  )
                : VideoFeedView(
                    key: _searchResultsKey,
                    heroScope: 'search-$_query',
                    api: widget.api,
                    loader: (_) => widget.api.feed(query: _query),
                    onOpen: _openVideo,
                    onUnauthorized: _handleUnauthorized,
                    emptyIcon: Icons.search_off_rounded,
                    emptyTitle: s.tr('empty_search_title'),
                    emptyMessage: s.tr('empty_search_hint'),
                  ),
          ),
        ),
      ],
    );
  }

  Widget _tabBody(int i, AppStrings s) {
    if (!_visited.contains(i)) return const SizedBox.shrink();
    switch (i) {
      case _homeTab:
        return VideoFeedView(
          key: _feedKey,
          heroScope: 'feed',
          api: widget.api,
          loader: (refresh) => widget.api.feed(refresh: refresh),
          loadMore: widget.api.feedMore,
          onOpen: _openVideo,
          onUnauthorized: _handleUnauthorized,
          emptyIcon: Icons.video_library_outlined,
          emptyTitle: s.tr('empty_feed_title'),
          emptyMessage: s.tr('empty_feed_hint'),
        );
      case _subsTab:
        return VideoFeedView(
          key: _subsKey,
          heroScope: 'subs',
          api: widget.api,
          loader: (refresh) async {
            final items = await widget.api.subscriptions(refresh: refresh);
            if (refresh && items.isNotEmpty) {
              await VideoNotifications.instance.notifyUpload(items.first);
            }
            return items;
          },
          onOpen: _openVideo,
          onUnauthorized: _handleUnauthorized,
          emptyIcon: Icons.subscriptions_outlined,
          emptyTitle: s.tr('empty_subscriptions_title'),
          emptyMessage: s.tr('empty_subscriptions'),
        );
      case _searchTab:
        return _searchTabBody(s);
      case _continueTab:
        return VideoFeedView(
          key: _continueKey,
          heroScope: 'continue',
          api: widget.api,
          loader: (_) => widget.api.continueWatching(),
          onOpen: _openVideo,
          onUnauthorized: _handleUnauthorized,
          onRemove: widget.api.removeContinueWatching,
          emptyIcon: Icons.history_rounded,
          emptyTitle: s.tr('empty_continue_title'),
          emptyMessage: s.tr('empty_continue'),
          emptyActionLabel: s.tr('browse_videos'),
          onEmptyAction: () => _selectTab(_homeTab),
        );
      default:
        return _AccountView(
          session: widget.session,
          onSignOut: () async {
            await widget.sso.logout();
            widget.onSignedOut();
          },
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = AppStrings.of(context);
    final isTablet = MediaQuery.sizeOf(context).width >= 600;
    final navItems = [
      (Icons.home_outlined, Icons.home_rounded, s.tr('nav_home')),
      (Icons.subscriptions_outlined, Icons.subscriptions_rounded, s.tr('nav_subscriptions')),
      (Icons.search_rounded, Icons.saved_search_rounded, s.tr('nav_search')),
      (Icons.history_rounded, Icons.restore_rounded, s.tr('nav_continue')),
      (Icons.person_outline_rounded, Icons.person_rounded, s.tr('nav_account')),
    ];

    final body = IndexedStack(
      index: _tab,
      children: [for (var i = 0; i < _tabCount; i++) TickerMode(enabled: i == _tab, child: _tabBody(i, s))],
    );

    return Scaffold(
      appBar: AppBar(
        titleSpacing: isTablet ? Insets.xl : Insets.lg,
        title: Row(
          children: [
            const AppLogo(size: 28),
            const SizedBox(width: Insets.sm + Insets.xxs),
            Flexible(child: Text(s.tr('app_title'), overflow: TextOverflow.ellipsis)),
          ],
        ),
      ),
      body: isTablet
          ? SafeArea(
              top: false,
              bottom: false,
              right: false,
              child: Row(
                children: [
                  NavigationRail(
                    selectedIndex: _tab,
                    labelType: NavigationRailLabelType.all,
                    groupAlignment: -0.85,
                    onDestinationSelected: _selectTab,
                    destinations: [
                      for (final item in navItems)
                        NavigationRailDestination(
                          icon: Icon(item.$1),
                          selectedIcon: Icon(item.$2),
                          label: Text(item.$3),
                        ),
                    ],
                  ),
                  const VerticalDivider(width: 1),
                  Expanded(child: body),
                ],
              ),
            )
          : body,
      bottomNavigationBar: isTablet
          ? null
          : NavigationBar(
              selectedIndex: _tab,
              labelBehavior: NavigationDestinationLabelBehavior.onlyShowSelected,
              onDestinationSelected: _selectTab,
              destinations: [
                for (final item in navItems)
                  NavigationDestination(
                    icon: Icon(item.$1),
                    selectedIcon: Icon(item.$2),
                    label: item.$3,
                    tooltip: item.$3,
                  ),
              ],
            ),
    );
  }
}

/// A remote video list with skeleton, empty, error and pull-to-refresh states.
class VideoFeedView extends StatefulWidget {
  const VideoFeedView({
    super.key,
    required this.api,
    required this.loader,
    required this.onOpen,
    required this.onUnauthorized,
    required this.heroScope,
    required this.emptyIcon,
    required this.emptyTitle,
    this.emptyMessage,
    this.emptyActionLabel,
    this.onEmptyAction,
    this.loadMore,
    this.onRemove,
  });

  final VideoApi api;

  /// Loads the list. `refresh` is true for pull-to-refresh / re-select.
  final Future<List<VideoItem>> Function(bool refresh) loader;
  final Future<void> Function(VideoItem video, String heroTag) onOpen;
  final Future<void> Function() onUnauthorized;
  final String heroScope;
  final IconData emptyIcon;
  final String emptyTitle;
  final String? emptyMessage;
  final String? emptyActionLabel;
  final VoidCallback? onEmptyAction;

  /// Returns the full, extended list.
  final Future<List<VideoItem>> Function()? loadMore;
  final Future<void> Function(String videoId)? onRemove;

  @override
  State<VideoFeedView> createState() => VideoFeedViewState();
}

class VideoFeedViewState extends State<VideoFeedView> {
  final _scroll = ScrollController();
  final _refreshKey = GlobalKey<RefreshIndicatorState>();
  List<VideoItem> _items = const [];
  bool _loading = true;
  bool _loadingMore = false;
  bool _loadedOnce = false;
  Object? _error;
  int _generation = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(VideoFeedView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.heroScope != widget.heroScope) {
      // Same slot, different source (e.g. a new search query): start over.
      _items = const [];
      _loadedOnce = false;
      _error = null;
      _loading = true;
      // Not during build: start the load right after this frame's update.
      unawaited(Future.microtask(() => mounted ? _load() : null));
    }
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  /// Unique-by-id so hero tags never collide within one list.
  static List<VideoItem> _dedupe(List<VideoItem> items) {
    final seen = <String>{};
    return [
      for (final v in items)
        if (seen.add(v.id)) v,
    ];
  }

  Future<void> _load({bool refresh = false, bool silent = false}) async {
    final gen = ++_generation;
    if (!silent || !_loadedOnce) {
      setState(() {
        _loading = true;
        if (!_loadedOnce) _error = null;
      });
    }
    try {
      final items = await widget.loader(refresh);
      if (!mounted || gen != _generation) return;
      setState(() {
        _items = _dedupe(items);
        _error = null;
        _loadedOnce = true;
      });
    } on UnauthorizedException {
      if (mounted) await widget.onUnauthorized();
    } catch (e) {
      if (!mounted || gen != _generation) return;
      if (_items.isEmpty) {
        setState(() => _error = e);
      } else if (!silent) {
        final s = AppStrings.of(context);
        showAppSnack(
          context,
          friendlyError(e, s),
          action: SnackBarAction(label: s.tr('retry'), onPressed: () => unawaited(_load(refresh: true))),
        );
      }
    } finally {
      if (mounted && gen == _generation) setState(() => _loading = false);
    }
  }

  /// Reloads the list. With [silent], keeps current items visible.
  Future<void> refresh({bool silent = false}) => _load(refresh: !silent, silent: silent);

  void scrollToTopAndRefresh() {
    if (_scroll.hasClients && _scroll.offset > 0) {
      _scroll.animateTo(0, duration: Motion.slow, curve: Motion.standard);
    } else if (_refreshKey.currentState != null) {
      _refreshKey.currentState!.show();
    } else if (!_loading) {
      unawaited(_load(refresh: true));
    }
  }

  Future<void> _loadMore() async {
    final more = widget.loadMore;
    if (more == null || _loadingMore) return;
    setState(() => _loadingMore = true);
    try {
      final items = await more();
      if (mounted) setState(() => _items = _dedupe(items));
    } on UnauthorizedException {
      if (mounted) await widget.onUnauthorized();
    } catch (_) {
      if (mounted) showAppSnack(context, AppStrings.of(context).tr('load_more_failed'));
    } finally {
      if (mounted) setState(() => _loadingMore = false);
    }
  }

  Future<void> _remove(VideoItem v) async {
    final remove = widget.onRemove;
    if (remove == null) return;
    final s = AppStrings.of(context);
    final before = _items;
    HapticFeedback.mediumImpact();
    setState(
      () => _items = [
        for (final x in _items)
          if (x.id != v.id) x,
      ],
    );
    try {
      await remove(v.id);
      if (mounted) showAppSnack(context, s.tr('removed_from_continue'));
    } on UnauthorizedException {
      if (mounted) await widget.onUnauthorized();
    } catch (e) {
      if (!mounted) return;
      setState(() => _items = before);
      showAppSnack(context, s.tr('remove_failed', {'error': friendlyError(e, s)}));
    }
  }

  /// Pull-to-refresh scroll view. Only the content state owns the shared
  /// scroll controller and refresh key, so cross-fading states never clash.
  Widget _scrollable(List<Widget> slivers, {bool content = false}) {
    final view = CustomScrollView(
      controller: content ? _scroll : null,
      physics: const AlwaysScrollableScrollPhysics(),
      slivers: slivers,
    );
    return RefreshIndicator(
      key: content ? _refreshKey : null,
      onRefresh: () => _load(refresh: true),
      child: content ? Scrollbar(controller: _scroll, child: view) : view,
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = AppStrings.of(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        final layout = VideoGridLayout.of(context, constraints.maxWidth);
        final gridPadding = EdgeInsets.fromLTRB(layout.padding, Insets.sm, layout.padding, Insets.xl);

        final Widget child;
        final String stateKey;
        if (_items.isEmpty && _loading) {
          stateKey = 'loading';
          child = Semantics(
            label: s.tr('loading'),
            child: Shimmer(
              child: GridView.builder(
                physics: const NeverScrollableScrollPhysics(),
                padding: gridPadding,
                gridDelegate: layout.delegate,
                itemCount: layout.columns * 4,
                itemBuilder: (_, _) => const VideoCardSkeleton(),
              ),
            ),
          );
        } else if (_items.isEmpty && _error != null) {
          stateKey = 'error';
          child = _scrollable([
            SliverFillRemaining(
              hasScrollBody: false,
              child: StateMessage(
                isError: true,
                icon: Icons.cloud_off_rounded,
                title: s.tr('error_title'),
                message: friendlyError(_error!, s),
                actionLabel: s.tr('retry'),
                onAction: () => _load(refresh: true),
              ),
            ),
          ]);
        } else if (_items.isEmpty) {
          stateKey = 'empty';
          child = _scrollable([
            SliverFillRemaining(
              hasScrollBody: false,
              child: StateMessage(
                icon: widget.emptyIcon,
                title: widget.emptyTitle,
                message: widget.emptyMessage,
                actionLabel: widget.emptyActionLabel,
                onAction: widget.onEmptyAction,
              ),
            ),
          ]);
        } else {
          stateKey = 'content';
          child = _scrollable([
            SliverPadding(
              padding: gridPadding.copyWith(bottom: widget.loadMore != null ? 0 : Insets.xl),
              sliver: SliverGrid.builder(
                gridDelegate: layout.delegate,
                itemCount: _items.length,
                itemBuilder: (ctx, i) {
                  final v = _items[i];
                  final tag = 'thumb-${widget.heroScope}-${v.id}';
                  return VideoCard(
                    key: ValueKey(v.id),
                    video: v,
                    headers: widget.api.authHeaders,
                    heroTag: tag,
                    onTap: () => widget.onOpen(v, tag),
                    menuItems: [
                      if (widget.onRemove != null)
                        (Icons.remove_circle_outline_rounded, s.tr('remove_from_continue'), () => _remove(v)),
                    ],
                  );
                },
              ),
            ),
            if (widget.loadMore != null)
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(Insets.lg, Insets.lg, Insets.lg, Insets.xxl),
                  child: Center(
                    child: AnimatedSwitcher(
                      duration: Motion.fast,
                      child: _loadingMore
                          ? Row(
                              key: const ValueKey('more-busy'),
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const SizedBox(
                                  width: 18,
                                  height: 18,
                                  child: CircularProgressIndicator(strokeWidth: 2.5),
                                ),
                                const SizedBox(width: Insets.md),
                                Text(s.tr('loading_more')),
                              ],
                            )
                          : OutlinedButton.icon(
                              key: const ValueKey('more'),
                              icon: const Icon(Icons.expand_more_rounded),
                              label: Text(s.tr('load_more')),
                              onPressed: _loadMore,
                            ),
                    ),
                  ),
                ),
              ),
          ], content: true);
        }
        return AnimatedSwitcher(
          duration: Motion.medium,
          switchInCurve: Motion.standard,
          child: KeyedSubtree(key: ValueKey(stateKey), child: child),
        );
      },
    );
  }
}

class _AccountView extends StatelessWidget {
  const _AccountView({required this.session, required this.onSignOut});

  final SessionInfo session;
  final Future<void> Function() onSignOut;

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
    final initial = name.isNotEmpty ? name.characters.first.toUpperCase() : '?';

    return ListView(
      padding: const EdgeInsets.fromLTRB(Insets.lg, Insets.sm, Insets.lg, Insets.xxl),
      children: [
        Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 640),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(Insets.lg),
                    child: Row(
                      children: [
                        CircleAvatar(
                          radius: 28,
                          backgroundColor: scheme.primary.withValues(alpha: 0.14),
                          foregroundColor: scheme.primary,
                          child: Text(initial, style: theme.textTheme.titleLarge?.copyWith(color: scheme.primary)),
                        ),
                        const SizedBox(width: Insets.lg),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                s.tr('signed_in_as'),
                                style: theme.textTheme.labelMedium?.copyWith(color: scheme.onSurfaceVariant),
                              ),
                              const SizedBox(height: Insets.xxs),
                              Text(
                                name,
                                style: theme.textTheme.titleMedium,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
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
                ),
                const SizedBox(height: Insets.xl),
                Padding(
                  padding: const EdgeInsets.only(left: Insets.xs, bottom: Insets.sm),
                  child: Text(
                    s.tr('section_general'),
                    style: theme.textTheme.labelLarge?.copyWith(color: scheme.primary),
                  ),
                ),
                Card(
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
                      const Divider(indent: Insets.lg, endIndent: Insets.lg),
                      ListTile(
                        leading: Icon(Icons.logout_rounded, color: scheme.error),
                        title: Text(s.tr('sign_out'), style: TextStyle(color: scheme.error)),
                        onTap: () => _confirmSignOut(context),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
