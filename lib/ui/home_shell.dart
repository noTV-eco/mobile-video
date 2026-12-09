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
import 'home_widgets.dart';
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

class _VideoHomeShellState extends State<VideoHomeShell> with SingleTickerProviderStateMixin {
  static const _tabCount = 4;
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
  final _railKey = GlobalKey<ContinueRailState>();
  final _searchCtrl = TextEditingController();
  final _searchFocus = FocusNode();
  late final AnimationController _tabFade = AnimationController(vsync: this, duration: Motion.medium, value: 1);
  String _query = '';
  bool _signingOut = false;

  @override
  void dispose() {
    _searchCtrl.dispose();
    _searchFocus.dispose();
    _tabFade.dispose();
    super.dispose();
  }

  /// Closes sheets, dialogs and the player so the sign-in screen is not hidden behind them.
  void _popToShell() {
    if (!mounted) return;
    Navigator.of(context).popUntil((route) => route.isFirst);
  }

  Future<void> _handleUnauthorized() async {
    if (_signingOut) return;
    _signingOut = true;
    if (mounted) showAppSnack(context, AppStrings.of(context).tr('session_expired'));
    _popToShell();
    await widget.sso.logout();
    widget.onSignedOut();
  }

  Future<void> _signOut() async {
    _popToShell();
    await widget.sso.logout();
    widget.onSignedOut();
  }

  void _openAccount() {
    unawaited(AccountSheet.show(context, session: widget.session, onSignOut: _signOut));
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
    final reduceMotion = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (!reduceMotion) unawaited(_tabFade.forward(from: 0.35));
    // Continue Watching changes as you watch: refresh silently when shown.
    if (i == _continueTab) _continueKey.currentState?.refresh(silent: true);
  }

  Future<void> _openVideo(VideoItem v, String heroTag) async {
    HapticFeedback.lightImpact();
    FocusScope.of(context).unfocus();
    await Navigator.of(context).push(
      MaterialPageRoute(
        // The watch page is a dark "theater" in both themes.
        builder: (_) => Theme(
          data: NoemtTheme.dark(),
          child: PlayerScreen(
            api: widget.api,
            video: v,
            heroTag: heroTag,
            onUnauthorized: () => unawaited(_handleUnauthorized()),
          ),
        ),
      ),
    );
    if (!mounted) return;
    _continueKey.currentState?.refresh(silent: true);
    unawaited(_railKey.currentState?.reload());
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

  Widget get _accountButton => AccountButton(session: widget.session, onPressed: _openAccount);

  Widget _searchTabBody(AppStrings s) {
    final theme = Theme.of(context);
    final wide = MediaQuery.sizeOf(context).width >= 600;
    final pad = wide ? Insets.xl : Insets.lg;
    return Column(
      children: [
        SafeArea(
          bottom: false,
          child: Padding(
            padding: EdgeInsets.fromLTRB(pad, Insets.sm, pad - Insets.sm, 0),
            child: Row(
              children: [
                Expanded(
                  child: Semantics(
                    header: true,
                    child: Text(
                      s.tr('nav_search'),
                      style: theme.textTheme.headlineLarge?.copyWith(fontSize: 32),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ),
                _accountButton,
              ],
            ),
          ),
        ),
        Padding(
          padding: EdgeInsets.fromLTRB(pad, Insets.md, pad, Insets.sm),
          child: Align(
            alignment: Alignment.centerLeft,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 720),
              child: ValueListenableBuilder<TextEditingValue>(
                valueListenable: _searchCtrl,
                builder: (_, value, _) => TextField(
                  controller: _searchCtrl,
                  focusNode: _searchFocus,
                  textInputAction: TextInputAction.search,
                  style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w500),
                  decoration: InputDecoration(
                    hintText: s.tr('search_hint'),
                    prefixIcon: const Padding(
                      padding: EdgeInsets.only(left: Insets.xs),
                      child: Icon(Icons.search_rounded),
                    ),
                    border: const OutlineInputBorder(borderRadius: Radii.pillAll, borderSide: BorderSide.none),
                    enabledBorder: const OutlineInputBorder(borderRadius: Radii.pillAll, borderSide: BorderSide.none),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: Radii.pillAll,
                      borderSide: BorderSide(color: theme.colorScheme.primary, width: 1.6),
                    ),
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
                ? Padding(
                    key: const ValueKey('prompt'),
                    padding: EdgeInsets.only(bottom: MediaQuery.paddingOf(context).bottom),
                    child: StateMessage(
                      icon: Icons.manage_search_rounded,
                      title: s.tr('search_prompt_title'),
                      message: s.tr('search_prompt'),
                    ),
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
          loader: (refresh) {
            if (refresh) unawaited(_railKey.currentState?.reload());
            return widget.api.feed(refresh: refresh);
          },
          loadMore: widget.api.feedMore,
          onOpen: _openVideo,
          onUnauthorized: _handleUnauthorized,
          featureFirst: true,
          header: (context, featured, tag) => HomeHeroAppBar(
            featured: featured,
            headers: widget.api.authHeaders,
            heroTag: tag ?? '',
            onPlay: () {
              if (featured != null && tag != null) unawaited(_openVideo(featured, tag));
            },
            account: _accountButton,
          ),
          belowHeader: [
            SliverToBoxAdapter(
              child: ContinueRail(
                key: _railKey,
                api: widget.api,
                onOpen: _openVideo,
                onSeeAll: () => _selectTab(_continueTab),
              ),
            ),
          ],
          gridTitle: s.tr('section_for_you'),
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
          header: (_, _, _) => CinemaSliverHeader(
            title: s.tr('nav_subscriptions'),
            eyebrow: s.tr('section_latest'),
            actions: [_accountButton],
          ),
          emptyIcon: Icons.subscriptions_outlined,
          emptyTitle: s.tr('empty_subscriptions_title'),
          emptyMessage: s.tr('empty_subscriptions'),
        );
      case _searchTab:
        return _searchTabBody(s);
      default:
        return VideoFeedView(
          key: _continueKey,
          heroScope: 'continue',
          api: widget.api,
          loader: (_) => widget.api.continueWatching(),
          onOpen: _openVideo,
          onUnauthorized: _handleUnauthorized,
          onRemove: widget.api.removeContinueWatching,
          header: (_, _, _) => CinemaSliverHeader(title: s.tr('section_continue'), actions: [_accountButton]),
          emptyIcon: Icons.history_rounded,
          emptyTitle: s.tr('empty_continue_title'),
          emptyMessage: s.tr('empty_continue'),
          emptyActionLabel: s.tr('browse_videos'),
          onEmptyAction: () => _selectTab(_homeTab),
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = AppStrings.of(context);
    final theme = Theme.of(context);
    final isTablet = MediaQuery.sizeOf(context).width >= 600;
    final List<CinemaNavItem> navItems = [
      (icon: Icons.home_outlined, selectedIcon: Icons.home_rounded, label: s.tr('nav_home')),
      (icon: Icons.subscriptions_outlined, selectedIcon: Icons.subscriptions_rounded, label: s.tr('nav_subscriptions')),
      (icon: Icons.search_rounded, selectedIcon: Icons.saved_search_rounded, label: s.tr('nav_search')),
      (icon: Icons.history_rounded, selectedIcon: Icons.restore_rounded, label: s.tr('nav_continue')),
    ];

    final body = FadeTransition(
      opacity: CurvedAnimation(parent: _tabFade, curve: Motion.standard),
      child: IndexedStack(
        index: _tab,
        children: [for (var i = 0; i < _tabCount; i++) TickerMode(enabled: i == _tab, child: _tabBody(i, s))],
      ),
    );

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: NoemtTheme.overlayStyleFor(theme.brightness),
      child: Scaffold(
        extendBody: !isTablet,
        body: isTablet
            ? Row(
                children: [
                  SafeArea(
                    right: false,
                    child: NavigationRail(
                      selectedIndex: _tab,
                      labelType: NavigationRailLabelType.all,
                      groupAlignment: -0.7,
                      minWidth: 88,
                      leading: const Padding(
                        padding: EdgeInsets.only(top: Insets.md, bottom: Insets.lg),
                        child: AppLogo(size: 40),
                      ),
                      onDestinationSelected: _selectTab,
                      destinations: [
                        for (final item in navItems)
                          NavigationRailDestination(
                            icon: Icon(item.icon),
                            selectedIcon: Icon(item.selectedIcon),
                            label: Text(item.label),
                          ),
                      ],
                    ),
                  ),
                  Expanded(child: body),
                ],
              )
            : body,
        bottomNavigationBar: isTablet
            ? null
            : CinemaNavBar(items: navItems, selectedIndex: _tab, onSelected: _selectTab),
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
    this.header,
    this.featureFirst = false,
    this.belowHeader = const [],
    this.gridTitle,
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

  /// Top sliver (an app bar). Gets the featured video and its hero tag when
  /// [featureFirst] is set and the list is long enough.
  final Widget Function(BuildContext context, VideoItem? featured, String? heroTag)? header;

  /// Shows the first video as a banner instead of in the grid.
  final bool featureFirst;

  /// Slivers between the header and the grid (content state only).
  final List<Widget> belowHeader;

  /// Section title above the grid (content state only).
  final String? gridTitle;

  /// Minimum list length before the first video becomes the banner.
  static const int featureMinItems = 3;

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

  /// Cards built before this moment animate in (staggered); later ones don't.
  DateTime _entranceUntil = DateTime.fromMillisecondsSinceEpoch(0);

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
        if (!_loadedOnce) _entranceUntil = DateTime.now().add(const Duration(milliseconds: 700));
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
    final scheme = Theme.of(context).colorScheme;
    final view = CustomScrollView(
      controller: content ? _scroll : null,
      physics: const AlwaysScrollableScrollPhysics(),
      slivers: slivers,
    );
    return RefreshIndicator(
      key: content ? _refreshKey : null,
      color: scheme.primary,
      backgroundColor: scheme.surfaceContainerHigh,
      // Below the pinned header, not hidden behind it.
      edgeOffset: widget.header == null ? 0 : MediaQuery.paddingOf(context).top + 64,
      onRefresh: () => _load(refresh: true),
      child: content ? Scrollbar(controller: _scroll, child: view) : view,
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = AppStrings.of(context);
    final bottomInset = MediaQuery.paddingOf(context).bottom;
    return LayoutBuilder(
      builder: (context, constraints) {
        final layout = VideoGridLayout.of(context, constraints.maxWidth);
        final gridPadding = EdgeInsets.fromLTRB(layout.padding, Insets.sm, layout.padding, Insets.xl);
        final featured = widget.featureFirst && _items.length >= VideoFeedView.featureMinItems ? _items.first : null;
        final featuredTag = featured == null ? null : 'thumb-${widget.heroScope}-hero-${featured.id}';
        Widget? header(VideoItem? f, String? tag) => widget.header?.call(context, f, tag);

        final Widget child;
        final String stateKey;
        if (_items.isEmpty && _loading) {
          stateKey = 'loading';
          child = CustomScrollView(
            physics: const NeverScrollableScrollPhysics(),
            slivers: [
              ?header(null, null),
              SliverToBoxAdapter(
                child: Semantics(
                  label: s.tr('loading'),
                  child: Shimmer(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (widget.featureFirst) const HeroSkeleton(),
                        GridView.builder(
                          shrinkWrap: true,
                          physics: const NeverScrollableScrollPhysics(),
                          padding: gridPadding,
                          gridDelegate: layout.delegate,
                          itemCount: layout.columns * 3,
                          itemBuilder: (_, _) => const VideoCardSkeleton(),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          );
        } else if (_items.isEmpty && _error != null) {
          stateKey = 'error';
          child = _scrollable([
            ?header(null, null),
            SliverFillRemaining(
              hasScrollBody: false,
              child: Padding(
                padding: EdgeInsets.only(bottom: bottomInset),
                child: StateMessage(
                  isError: true,
                  icon: Icons.cloud_off_rounded,
                  title: s.tr('error_title'),
                  message: friendlyError(_error!, s),
                  actionLabel: s.tr('retry'),
                  onAction: () => _load(refresh: true),
                ),
              ),
            ),
          ]);
        } else if (_items.isEmpty) {
          stateKey = 'empty';
          child = _scrollable([
            ?header(null, null),
            SliverFillRemaining(
              hasScrollBody: false,
              child: Padding(
                padding: EdgeInsets.only(bottom: bottomInset),
                child: StateMessage(
                  icon: widget.emptyIcon,
                  title: widget.emptyTitle,
                  message: widget.emptyMessage,
                  actionLabel: widget.emptyActionLabel,
                  onAction: widget.onEmptyAction,
                ),
              ),
            ),
          ]);
        } else {
          stateKey = 'content';
          final grid = featured == null ? _items : _items.sublist(1);
          final animate = DateTime.now().isBefore(_entranceUntil);
          child = _scrollable([
            ?header(featured, featuredTag),
            ...widget.belowHeader,
            if (widget.gridTitle != null && grid.isNotEmpty)
              SliverPadding(
                padding: EdgeInsets.fromLTRB(layout.padding, Insets.xs, layout.padding - Insets.sm, Insets.xs),
                sliver: SliverToBoxAdapter(child: SectionHeader(title: widget.gridTitle!)),
              ),
            SliverPadding(
              padding: gridPadding.copyWith(bottom: widget.loadMore != null ? 0 : Insets.xl + bottomInset),
              sliver: SliverGrid.builder(
                gridDelegate: layout.delegate,
                itemCount: grid.length,
                itemBuilder: (ctx, i) {
                  final v = grid[i];
                  final tag = 'thumb-${widget.heroScope}-${v.id}';
                  final card = VideoCard(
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
                  return animate ? EntranceFade(index: i, child: card) : card;
                },
              ),
            ),
            if (widget.loadMore != null)
              SliverToBoxAdapter(
                child: Padding(
                  padding: EdgeInsets.fromLTRB(Insets.lg, Insets.lg, Insets.lg, Insets.xxl + bottomInset),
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
