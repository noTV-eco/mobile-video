import 'package:cached_network_image/cached_network_image.dart';
import 'package:material_ui/material_ui.dart';

import '../api/video_api.dart';
import '../auth/sso_client.dart';
import '../models/video_models.dart';
import '../services/video_notifications.dart';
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
  int _tab = 0;
  List<VideoItem> _feed = const [];
  List<VideoItem> _subs = const [];
  List<VideoItem> _continue = const [];
  List<VideoItem> _searchResults = const [];
  final _searchCtrl = TextEditingController();
  bool _loading = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _loadTab(0);
  }

  Future<void> _loadTab(int tab, {bool refreshSubs = false}) async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      if (tab == 0) {
        final items = await widget.api.feed();
        if (mounted) setState(() => _feed = items);
      } else if (tab == 1) {
        final items = await widget.api.subscriptions(refresh: refreshSubs);
        if (mounted) {
          if (refreshSubs && items.isNotEmpty) {
            await VideoNotifications.instance.notifyUpload(items.first);
          }
          setState(() => _subs = items);
        }
      } else if (tab == 3) {
        final items = await widget.api.continueWatching();
        if (mounted) setState(() => _continue = items);
      }
    } on UnauthorizedException {
      await widget.sso.logout();
      widget.onSignedOut();
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _runSearch() async {
    final q = _searchCtrl.text.trim();
    if (q.isEmpty) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final items = await widget.api.feed(query: q);
      if (mounted) setState(() => _searchResults = items);
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Widget _videoGrid(List<VideoItem> items, {VoidCallback? onRefresh, bool showMore = false}) {
    if (_loading && items.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_error != null && items.isEmpty) {
      return Center(child: Text(_error!));
    }
    return RefreshIndicator(
      onRefresh: () async => onRefresh?.call(),
      child: GridView.builder(
        padding: const EdgeInsets.all(14),
        gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
          maxCrossAxisExtent: 380,
          mainAxisSpacing: 14,
          crossAxisSpacing: 14,
          childAspectRatio: 16 / 12.2,
        ),
        itemCount: items.length + (showMore ? 1 : 0),
        itemBuilder: (ctx, i) {
          if (showMore && i == items.length) {
            return Center(
              child: OutlinedButton.icon(
                icon: const Icon(Icons.expand_more),
                label: const Text('Load more'),
                onPressed: () async {
                  final more = await widget.api.feedMore();
                  if (mounted) setState(() => _feed = more);
                },
              ),
            );
          }
          final v = items[i];
          return Card(
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: () async {
                await Navigator.of(context).push(
                  MaterialPageRoute(builder: (_) => PlayerScreen(api: widget.api, video: v)),
                );
                if (_tab == 3) _loadTab(3);
              },
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  AspectRatio(
                    aspectRatio: 16 / 9,
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        if (v.bestThumbnail.isNotEmpty)
                          CachedNetworkImage(
                            imageUrl: v.bestThumbnail,
                            httpHeaders: widget.api.authHeaders,
                            fit: BoxFit.cover,
                            errorWidget: (_, _, _) => const ColoredBox(color: Colors.black26),
                          ),
                        if (v.duration.isNotEmpty)
                          Positioned(
                            right: 8,
                            bottom: 8,
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                              decoration: BoxDecoration(color: Colors.black87, borderRadius: BorderRadius.circular(4)),
                              child: Text(v.duration, style: const TextStyle(color: Colors.white, fontSize: 11)),
                            ),
                          ),
                        if (v.progressFraction > 0)
                          Positioned(
                            left: 0,
                            right: 0,
                            bottom: 0,
                            child: LinearProgressIndicator(value: v.progressFraction, minHeight: 3),
                          ),
                      ],
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.all(10),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(v.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600)),
                        const SizedBox(height: 3),
                        Text(
                          [v.channel, v.views, v.published].where((s) => s.isNotEmpty).join(' · '),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _bodyForTab() {
    switch (_tab) {
      case 0:
        return _videoGrid(_feed, onRefresh: () => _loadTab(0), showMore: _feed.isNotEmpty);
      case 1:
        return _videoGrid(_subs, onRefresh: () => _loadTab(1, refreshSubs: true));
      case 2:
        return Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 12, 14, 4),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _searchCtrl,
                      decoration: const InputDecoration(hintText: 'Search YouTube…', prefixIcon: Icon(Icons.search), border: OutlineInputBorder()),
                      onSubmitted: (_) => _runSearch(),
                    ),
                  ),
                  const SizedBox(width: 8),
                  FilledButton(onPressed: _runSearch, child: const Text('Go')),
                ],
              ),
            ),
            Expanded(child: _videoGrid(_searchResults)),
          ],
        );
      case 3:
        return _videoGrid(_continue, onRefresh: () => _loadTab(3));
      default:
        return ListView(
          padding: const EdgeInsets.all(16),
          children: [
            ListTile(
              leading: const Icon(Icons.person_outline),
              title: Text(widget.session.displayName ?? widget.session.email ?? 'Signed in'),
              subtitle: Text(widget.session.email ?? ''),
            ),
            ListTile(
              leading: const Icon(Icons.notifications_active_outlined),
              title: const Text('Test notification'),
              onTap: () => VideoNotifications.instance.notifyEvent('noTV Video', 'Notifications are enabled'),
            ),
            ListTile(
              leading: const Icon(Icons.logout),
              title: const Text('Sign out'),
              onTap: () async {
                await widget.sso.logout();
                widget.onSignedOut();
              },
            ),
          ],
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final isTablet = MediaQuery.sizeOf(context).width >= 600;
    const navItems = [
      (Icons.home_outlined, Icons.home, 'Home'),
      (Icons.subscriptions_outlined, Icons.subscriptions, 'Subscriptions'),
      (Icons.search, Icons.search, 'Search'),
      (Icons.history, Icons.history, 'Continue'),
      (Icons.settings_outlined, Icons.settings, 'Account'),
    ];

    return Scaffold(
      appBar: AppBar(title: const Text('noTV Video')),
      body: isTablet
          ? Row(
              children: [
                NavigationRail(
                  selectedIndex: _tab,
                  labelType: NavigationRailLabelType.all,
                  onDestinationSelected: (i) {
                    setState(() => _tab = i);
                    _loadTab(i);
                  },
                  destinations: [
                    for (final item in navItems)
                      NavigationRailDestination(icon: Icon(item.$1), selectedIcon: Icon(item.$2), label: Text(item.$3)),
                  ],
                ),
                const VerticalDivider(width: 1),
                Expanded(child: _bodyForTab()),
              ],
            )
          : _bodyForTab(),
      bottomNavigationBar: isTablet
          ? null
          : NavigationBar(
              selectedIndex: _tab,
              onDestinationSelected: (i) {
                setState(() => _tab = i);
                _loadTab(i);
              },
              destinations: [
                for (final item in navItems)
                  NavigationDestination(icon: Icon(item.$1), selectedIcon: Icon(item.$2), label: item.$3),
              ],
            ),
    );
  }
}
