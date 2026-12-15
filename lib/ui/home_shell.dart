import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../api/video_api.dart';
import '../auth/sso_client.dart';
import '../l10n/app_strings.dart';
import '../models/video_models.dart';
import '../services/video_notifications.dart';
import '../services/video_continuity.dart';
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
  static const _homeTab = 0;
  static const _subsTab = 1;
  static const _continueTab = 2;

  late final TabController _tabs = TabController(length: 3, vsync: this)..addListener(_onTabChanged);
  final _feedKey = GlobalKey<VideoFeedViewState>();
  final _subsKey = GlobalKey<VideoFeedViewState>();
  final _continueKey = GlobalKey<VideoFeedViewState>();
  final _continueSectionKey = GlobalKey<ContinueSectionState>();
  int _indexAtPointerDown = 0;
  bool _signingOut = false;
  bool _playerOpen = false;
  VideoContinuity? _continuity;
  Future<void>? _ready;

  @override
  void initState() {
    super.initState();
    if (widget.sso.cookie == null) return;
    final service = _continuity = VideoContinuity(
      api: widget.api,
      onIncoming: (snapshot, handoffId) {
        if (!mounted || _playerOpen || _signingOut) return;
        unawaited(_openVideo(
          snapshot.videoAt(_continuity!.serverNow),
          null,
          incoming: snapshot,
          handoffId: handoffId,
        ));
      },
    );
    _ready = service.start(userKey: widget.session.userKey);
  }

  @override
  void dispose() {
    _continuity?.dispose();
    _tabs.dispose();
    super.dispose();
  }

  void _onTabChanged() {
    if (_tabs.indexIsChanging) return;
    // Continue Watching changes as you watch: refresh silently when shown.
    if (_tabs.index == _continueTab) _continueKey.currentState?.refresh(silent: true);
  }

  void _onTabTap(int i) {
    HapticFeedback.selectionClick();
    if (i != _indexAtPointerDown) return;
    // Tapping the open tab again scrolls to the top and refreshes it.
    final key = switch (i) {
      _homeTab => _feedKey,
      _subsTab => _subsKey,
      _ => _continueKey,
    };
    key.currentState?.scrollToTopAndRefresh();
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
    _signingOut = true;
    _popToShell();
    await widget.sso.logout();
    widget.onSignedOut();
  }

  void _openAccount() {
    unawaited(AccountSheet.show(context, session: widget.session, onSignOut: _signOut));
  }

  Future<void> _takeOver(ContinuitySnapshot snapshot) async {
    try {
      await _continuity?.takeOver(snapshot);
    } catch (_) {
      if (mounted) showAppSnack(context, AppStrings.of(context).tr('playback_failed'));
    }
  }

  Future<void> _openVideo(
    VideoItem v,
    String? heroTag, {
    ContinuitySnapshot? incoming,
    String? handoffId,
  }) async {
    if (_playerOpen || _signingOut) return;
    final current = _continuity?.remote.value;
    if (incoming == null && current != null && current.itemId == v.id) {
      await _takeOver(current);
      return;
    }
    _playerOpen = true;
    try {
      await _ready;
      if (!mounted || _signingOut) return;
      HapticFeedback.lightImpact();
      FocusManager.instance.primaryFocus?.unfocus();
      final route = MaterialPageRoute<void>(
        builder: (_) => Theme(
          data: NoemtTheme.dark(),
          child: PlayerScreen(
            api: widget.api,
            video: v,
            heroTag: heroTag,
            continuity: _continuity,
            incoming: incoming,
            handoffId: handoffId,
            userKey: widget.session.userKey ?? '',
            deviceId: _continuity?.deviceId ?? '',
            deviceName: _continuity?.deviceName ?? 'noTV Video',
            onUnauthorized: () => unawaited(_handleUnauthorized()),
          ),
        ),
      );
      await Navigator.of(context).push(route);
      // Do not let an outgoing route's dispose release a newer player.
      await route.completed;
    } finally {
      _playerOpen = false;
    }
    if (!mounted) return;
    unawaited(_continuity?.refresh());
    _continueKey.currentState?.refresh(silent: true);
    unawaited(_continueSectionKey.currentState?.reload());
  }

  Widget _remoteVideo(AppStrings s, double pad) => ValueListenableBuilder<ContinuitySnapshot?>(
    valueListenable: _continuity!.remote,
    builder: (context, snapshot, _) {
      if (snapshot == null) return const SizedBox.shrink();
      final label = s.tr('take_over_action');
      final device = s.tr(
        snapshot.paused ? 'paused_on_device' : 'take_over_from_tv',
        {'device': snapshot.sourceDeviceName},
      );
      return Material(
        color: Theme.of(context).colorScheme.secondaryContainer,
        child: InkWell(
          onTap: () => _takeOver(snapshot),
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: pad, vertical: Insets.xs),
            child: Row(
              children: [
                Tooltip(message: label, child: const Icon(Icons.play_circle_outline_rounded)),
                const SizedBox(width: Insets.sm),
                Expanded(
                  child: Text(
                    '${snapshot.title} · $device',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    semanticsLabel: '${snapshot.title}. $device. $label',
                  ),
                ),
                const SizedBox(width: Insets.sm),
                const Icon(Icons.chevron_right_rounded),
              ],
            ),
          ),
        ),
      );
    },
  );

  void _openSearch() {
    HapticFeedback.selectionClick();
    unawaited(
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => SearchScreen(api: widget.api, onOpen: _openVideo, onUnauthorized: _handleUnauthorized),
        ),
      ),
    );
  }

  Widget _home(AppStrings s) {
    return VideoFeedView(
      key: _feedKey,
      api: widget.api,
      loader: (refresh) {
        if (refresh) unawaited(_continueSectionKey.currentState?.reload());
        return widget.api.feed(refresh: refresh);
      },
      loadMore: widget.api.feedMore,
      onUnauthorized: _handleUnauthorized,
      skeleton: FeedSkeleton.channels,
      leading: [
        SliverToBoxAdapter(
          child: ContinueSection(
            key: _continueSectionKey,
            api: widget.api,
            onOpen: _openVideo,
            onSeeAll: () => _tabs.animateTo(_continueTab),
          ),
        ),
      ],
      content: (context, items, _) => channelSlivers(
        context: context,
        items: items,
        headers: widget.api.authHeaders,
        heroScope: 'feed',
        onOpen: _openVideo,
        restTitle: s.tr('section_more_videos'),
      ),
      emptyIcon: Icons.video_library_outlined,
      emptyTitle: s.tr('empty_feed_title'),
      emptyMessage: s.tr('empty_feed_hint'),
    );
  }

  Widget _subscriptions(AppStrings s) {
    return VideoFeedView(
      key: _subsKey,
      api: widget.api,
      loader: (refresh) async {
        final items = await widget.api.subscriptions(refresh: refresh);
        if (refresh && items.isNotEmpty) {
          await VideoNotifications.instance.notifyUpload(items.first);
        }
        return items;
      },
      onUnauthorized: _handleUnauthorized,
      skeleton: FeedSkeleton.channels,
      content: (context, items, _) => channelSlivers(
        context: context,
        items: items,
        headers: widget.api.authHeaders,
        heroScope: 'subs',
        onOpen: _openVideo,
        restTitle: s.tr('section_more_uploads'),
      ),
      emptyIcon: Icons.subscriptions_outlined,
      emptyTitle: s.tr('empty_subscriptions_title'),
      emptyMessage: s.tr('empty_subscriptions'),
    );
  }

  Widget _continue(AppStrings s) {
    return VideoFeedView(
      key: _continueKey,
      api: widget.api,
      loader: (_) => widget.api.continueWatching(),
      onUnauthorized: _handleUnauthorized,
      onRemove: widget.api.removeContinueWatching,
      skeleton: FeedSkeleton.rows,
      content: (context, items, remove) => [
        SliverPadding(
          padding: EdgeInsets.fromLTRB(
            pagePadding(MediaQuery.sizeOf(context).width),
            Insets.sm,
            pagePadding(MediaQuery.sizeOf(context).width) - Insets.sm,
            0,
          ),
          sliver: VideoRowList(
            items: items,
            headers: widget.api.authHeaders,
            heroScope: 'continue',
            onOpen: _openVideo,
            large: true,
            menuFor: (v) => [(Icons.remove_circle_outline_rounded, s.tr('remove_from_continue'), () => remove(v))],
          ),
        ),
      ],
      emptyIcon: Icons.history_rounded,
      emptyTitle: s.tr('empty_continue_title'),
      emptyMessage: s.tr('empty_continue'),
      emptyActionLabel: s.tr('browse_videos'),
      onEmptyAction: () => _tabs.animateTo(_homeTab),
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = AppStrings.of(context);
    final theme = Theme.of(context);
    final width = MediaQuery.sizeOf(context).width;
    final pad = pagePadding(width);
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: NoemtTheme.overlayStyleFor(theme.brightness),
      child: Scaffold(
        body: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SafeArea(
              bottom: false,
              child: Padding(
                padding: EdgeInsets.fromLTRB(pad, Insets.xs, pad - Insets.sm, 0),
                child: Row(
                  children: [
                    Expanded(
                      child: Semantics(
                        header: true,
                        child: Text(
                          s.tr('app_title'),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.titleLarge,
                        ),
                      ),
                    ),
                    IconButton(
                      tooltip: s.tr('nav_search'),
                      icon: const Icon(Icons.search_rounded),
                      onPressed: _openSearch,
                    ),
                    AccountButton(session: widget.session, onPressed: _openAccount),
                  ],
                ),
              ),
            ),
            if (_continuity != null) _remoteVideo(s, pad),
            Listener(
              onPointerDown: (_) => _indexAtPointerDown = _tabs.index,
              child: TabBar(
                controller: _tabs,
                isScrollable: true,
                tabAlignment: TabAlignment.start,
                padding: EdgeInsets.symmetric(horizontal: pad - Insets.md),
                labelPadding: const EdgeInsets.symmetric(horizontal: Insets.md),
                onTap: _onTabTap,
                tabs: [
                  Tab(text: s.tr('nav_home')),
                  Tab(text: s.tr('nav_subscriptions')),
                  Tab(text: s.tr('nav_continue')),
                ],
              ),
            ),
            Expanded(
              child: TabBarView(
                controller: _tabs,
                children: [_home(s), _subscriptions(s), _continue(s)],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Search as its own page: a field at the top, results as rows below.
class SearchScreen extends StatefulWidget {
  const SearchScreen({super.key, required this.api, required this.onOpen, required this.onUnauthorized});

  final VideoApi api;
  final OpenVideo onOpen;
  final Future<void> Function() onUnauthorized;

  @override
  State<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends State<SearchScreen> {
  final _ctrl = TextEditingController();
  final _focus = FocusNode();
  final _resultsKey = GlobalKey<VideoFeedViewState>();
  String _query = '';

  @override
  void dispose() {
    _ctrl.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _run() {
    final q = _ctrl.text.trim();
    _focus.unfocus();
    if (q.isEmpty) return;
    if (q == _query) {
      _resultsKey.currentState?.refresh();
    } else {
      setState(() => _query = q);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = AppStrings.of(context);
    final theme = Theme.of(context);
    final pad = pagePadding(MediaQuery.sizeOf(context).width);
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: NoemtTheme.overlayStyleFor(theme.brightness),
      child: Scaffold(
        body: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SafeArea(
              bottom: false,
              child: Padding(
                padding: EdgeInsets.fromLTRB(Insets.xs, Insets.sm, pad, Insets.sm),
                child: Row(
                  children: [
                    BackButton(onPressed: () => Navigator.of(context).maybePop()),
                    const SizedBox(width: Insets.xs),
                    Expanded(
                      child: ValueListenableBuilder<TextEditingValue>(
                        valueListenable: _ctrl,
                        builder: (_, value, _) => TextField(
                          controller: _ctrl,
                          focusNode: _focus,
                          autofocus: true,
                          textInputAction: TextInputAction.search,
                          decoration: InputDecoration(
                            hintText: s.tr('search_hint'),
                            prefixIcon: const Icon(Icons.search_rounded),
                            border: const OutlineInputBorder(borderRadius: Radii.pillAll, borderSide: BorderSide.none),
                            enabledBorder: const OutlineInputBorder(
                              borderRadius: Radii.pillAll,
                              borderSide: BorderSide.none,
                            ),
                            focusedBorder: OutlineInputBorder(
                              borderRadius: Radii.pillAll,
                              borderSide: BorderSide(color: theme.colorScheme.primary, width: 1.5),
                            ),
                            suffixIcon: value.text.isEmpty
                                ? null
                                : IconButton(
                                    tooltip: s.tr('clear_search'),
                                    icon: const Icon(Icons.close_rounded),
                                    onPressed: () {
                                      _ctrl.clear();
                                      _focus.requestFocus();
                                    },
                                  ),
                          ),
                          onSubmitted: (_) => _run(),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            Expanded(
              child: _query.isEmpty
                  ? StateMessage(
                      icon: Icons.search_rounded,
                      title: s.tr('search_prompt_title'),
                      message: s.tr('search_prompt'),
                    )
                  : VideoFeedView(
                      key: _resultsKey,
                      source: _query,
                      api: widget.api,
                      loader: (_) => widget.api.feed(query: _query),
                      onUnauthorized: widget.onUnauthorized,
                      skeleton: FeedSkeleton.rows,
                      content: (context, items, _) => [
                        SliverPadding(
                          padding: EdgeInsets.symmetric(horizontal: pad),
                          sliver: VideoRowList(
                            items: items,
                            headers: widget.api.authHeaders,
                            heroScope: 'search-$_query',
                            onOpen: widget.onOpen,
                          ),
                        ),
                      ],
                      emptyIcon: Icons.search_off_rounded,
                      emptyTitle: s.tr('empty_search_title'),
                      emptyMessage: s.tr('empty_search_hint'),
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Which placeholder a [VideoFeedView] shows while it loads.
enum FeedSkeleton { channels, rows }

/// Builds the content slivers of a loaded list. `remove` drops an item
/// (optimistically) when the view has an `onRemove`.
typedef FeedContentBuilder =
    List<Widget> Function(BuildContext context, List<VideoItem> items, void Function(VideoItem video) remove);

/// A remote video list with placeholder, empty, error and pull-to-refresh states.
class VideoFeedView extends StatefulWidget {
  const VideoFeedView({
    super.key,
    required this.api,
    required this.loader,
    required this.onUnauthorized,
    required this.content,
    required this.emptyIcon,
    required this.emptyTitle,
    this.skeleton = FeedSkeleton.rows,
    this.source = '',
    this.emptyMessage,
    this.emptyActionLabel,
    this.onEmptyAction,
    this.loadMore,
    this.onRemove,
    this.leading = const [],
  });

  final VideoApi api;

  /// Loads the list. `refresh` is true for pull-to-refresh / re-select.
  final Future<List<VideoItem>> Function(bool refresh) loader;
  final Future<void> Function() onUnauthorized;
  final FeedContentBuilder content;
  final FeedSkeleton skeleton;

  /// Identifies what is loaded (e.g. a search query); a change starts over.
  final String source;
  final IconData emptyIcon;
  final String emptyTitle;
  final String? emptyMessage;
  final String? emptyActionLabel;
  final VoidCallback? onEmptyAction;

  /// Returns the full, extended list.
  final Future<List<VideoItem>> Function()? loadMore;
  final Future<void> Function(String videoId)? onRemove;

  /// Slivers above the content (content state only).
  final List<Widget> leading;

  @override
  State<VideoFeedView> createState() => VideoFeedViewState();
}

class VideoFeedViewState extends State<VideoFeedView> with AutomaticKeepAliveClientMixin {
  final _scroll = ScrollController();
  final _refreshKey = GlobalKey<RefreshIndicatorState>();
  List<VideoItem> _items = const [];
  bool _loading = true;
  bool _loadingMore = false;
  bool _loadedOnce = false;
  Object? _error;
  int _generation = 0;

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(VideoFeedView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.source != widget.source) {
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
      elevation: 0,
      onRefresh: () => _load(refresh: true),
      child: content ? Scrollbar(controller: _scroll, child: view) : view,
    );
  }

  Widget _state(Widget message) {
    final bottomInset = MediaQuery.paddingOf(context).bottom;
    return _scrollable([
      SliverFillRemaining(
        hasScrollBody: false,
        child: Padding(padding: EdgeInsets.only(bottom: bottomInset), child: message),
      ),
    ]);
  }

  Widget _skeleton(AppStrings s) {
    final pad = pagePadding(MediaQuery.sizeOf(context).width);
    return Semantics(
      label: s.tr('loading'),
      child: ListView(
        physics: const NeverScrollableScrollPhysics(),
        padding: EdgeInsets.only(top: Insets.sm, left: widget.skeleton == FeedSkeleton.rows ? pad : 0, right: pad),
        children: [
          if (widget.skeleton == FeedSkeleton.channels)
            for (var i = 0; i < 3; i++) const ChannelRowSkeleton()
          else
            for (var i = 0; i < 6; i++) const VideoRowSkeleton(),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final s = AppStrings.of(context);
    final bottomInset = MediaQuery.paddingOf(context).bottom;

    final Widget child;
    final String stateKey;
    if (_items.isEmpty && _loading) {
      stateKey = 'loading';
      child = _skeleton(s);
    } else if (_items.isEmpty && _error != null) {
      stateKey = 'error';
      child = _state(
        StateMessage(
          isError: true,
          icon: Icons.cloud_off_rounded,
          title: s.tr('error_title'),
          message: friendlyError(_error!, s),
          actionLabel: s.tr('retry'),
          onAction: () => _load(refresh: true),
        ),
      );
    } else if (_items.isEmpty) {
      stateKey = 'empty';
      child = _state(
        StateMessage(
          icon: widget.emptyIcon,
          title: widget.emptyTitle,
          message: widget.emptyMessage,
          actionLabel: widget.emptyActionLabel,
          onAction: widget.onEmptyAction,
        ),
      );
    } else {
      stateKey = 'content';
      child = _scrollable([
        ...widget.leading,
        ...widget.content(context, _items, (v) => unawaited(_remove(v))),
        SliverToBoxAdapter(
          child: Padding(
            padding: EdgeInsets.fromLTRB(Insets.lg, Insets.lg, Insets.lg, Insets.xxl + bottomInset),
            child: widget.loadMore == null
                ? null
                : Center(
                    child: _loadingMore
                        ? Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)),
                              const SizedBox(width: Insets.md),
                              Text(s.tr('loading_more')),
                            ],
                          )
                        : OutlinedButton(onPressed: _loadMore, child: Text(s.tr('load_more'))),
                  ),
          ),
        ),
      ], content: true);
    }
    return AnimatedSwitcher(
      duration: Motion.fast,
      child: KeyedSubtree(key: ValueKey(stateKey), child: child),
    );
  }
}
